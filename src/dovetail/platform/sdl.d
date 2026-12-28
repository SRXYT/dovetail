/**
 * SDL3 implementation of the Dovetail platform layer.
 *
 * This module is the only non-test code that imports `dovetail.internal.c.sdl`
 * besides renderer backends. It translates SDL3 windows and events into
 * Dovetail's platform-independent {@link dovetail.platform.Platform} contract:
 * logical-pixel coordinates for input, physical pixel sizes and DPR for
 * rendering, and a single unified event stream.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.platform.sdl;

import dovetail.events : FocusEvent, FocusPhase, Key, KeyAction, KeyEvent, Modifiers,
    PointerButton, PointerPhase, TextEditingEvent, TextInputEvent, WheelEvent;
import dovetail.geometry : Size, Vec2;
import dovetail.internal.c.sdl;
import dovetail.platform : CursorShape, DragAreaTest, RedrawHandler, Platform, PlatformEvent,
    PlatformEventKind, PlatformException, SystemTheme, TitleBarMetrics, TitleBarStyle, WindowSpec;
import core.stdc.stdlib : free, malloc;
import core.stdc.string : memcpy;
import std.exception : collectException;
import std.string : fromStringz, toStringz;

version (OSX) static import cocoa = dovetail.internal.c.cocoa;

version (OSX)
    private enum bool supportsOverlayTitleBar = true;
else
    private enum bool supportsOverlayTitleBar = false;

/**
 * SDL3-backed {@link Platform} for macOS arm64 (Tier 1).
 *
 * Must be opened, polled, and closed on the main thread. The SDL video
 * subsystem is initialized on {@link open} and shut down on {@link close};
 * call `close` before process exit. Event-log example:
 * `examples/events`.
 */
final class SdlPlatform : Platform
{
    private SDL_Window* _window;
    private bool _open;
    private Size _logical;
    private Size _pixel;
    private double _dpr = 1.0;
    private SDL_Cursor*[CursorShape.max + 1] _cursors;
    private SdlDialogRequest[] _dialogRequests;
    private TitleBarStyle _titleBarStyle = TitleBarStyle.system;
    private DragAreaTest _dragAreaTest;
    private bool _resizable;
    // A zoom was requested and runs with the next poll.
    private bool _maximizePending;
    private RedrawHandler _redrawHandler;
    // Whether SDL is processing native events, so no widget code is running.
    private bool _pumping;
    // Thrown by the redraw handler, waiting until SDL has returned.
    private Throwable _redrawError;

    /// Creates a closed SDL platform. Call {@link open} to create the window.
    this()
    {
    }

    /// True while the SDL window is open.
    @property bool isOpen() const
    {
        return _open;
    }

    /// Current logical window size.
    @property Size logicalSize() const
    {
        return _logical;
    }

    /// Current drawable size in physical pixels.
    @property Size pixelSize() const
    {
        return _pixel;
    }

    /// Physical pixels per logical pixel (pixels / logical size).
    @property double devicePixelRatio() const
    {
        return _dpr;
    }

    /// Creates the window and initializes SDL video. Throws
    /// {@link PlatformException} when SDL fails to initialize or create the
    /// window.
    @trusted void open(WindowSpec spec = WindowSpec.init)
    {
        if (_open)
            return;
        if (!(spec.width > 0) || !(spec.height > 0))
            throw new PlatformException("window dimensions must be positive");

        if (!SDL_Init(SDL_INIT_VIDEO))
            throw new PlatformException("SDL_Init failed: " ~ sdlError());

        // SDL otherwise follows the close request of the last window with a
        // quit event, which would run the close confirmation twice.
        SDL_SetHint("SDL_QUIT_ON_LAST_WINDOW_CLOSE", "0");

        SDL_WindowFlags flags = 0;
        if (spec.resizable)
            flags |= dovetailWindowResizable;
        if (spec.highPixelDensity)
            flags |= dovetailWindowHighPixelDensity;
        version (OSX)
        {
            if (spec.metal)
                flags |= dovetailWindowMetal;
        }
        TitleBarStyle titleBar = spec.titleBar;
        if (!supportsOverlayTitleBar && titleBar == TitleBarStyle.overlay)
            titleBar = TitleBarStyle.none;
        if (titleBar == TitleBarStyle.none)
            flags |= dovetailWindowBorderless;

        const int width = cast(int)(spec.width + 0.5);
        const int height = cast(int)(spec.height + 0.5);
        _window = SDL_CreateWindow(toStringz(spec.title), width, height, flags);
        if (_window is null)
        {
            const string message = "SDL_CreateWindow failed: " ~ sdlError();
            SDL_Quit();
            throw new PlatformException(message);
        }

        version (OSX)
        {
            if (!spec.closeShortcut)
                cocoa.removeCloseShortcut();
        }
        _open = true;
        _titleBarStyle = titleBar;
        _resizable = spec.resizable;
        applyTitleBarStyle(false);
        if (titleBar != TitleBarStyle.system)
            SDL_SetWindowHitTest(_window, &sdlHitTest, cast(void*) this);
        updateMetrics();
        const minimum = spec.minimumSize;
        if (minimum.width > 0 || minimum.height > 0)
            SDL_SetWindowMinimumSize(_window, cast(int)(minimum.width + 0.5),
                    cast(int)(minimum.height + 0.5));
        SDL_AddEventWatch(&sdlEventWatch, cast(void*) this);
        if (spec.maxWidth > 0 || spec.maxHeight > 0)
            SDL_SetWindowMaximumSize(_window, cast(int)(spec.maxWidth + 0.5),
                    cast(int)(spec.maxHeight + 0.5));
        if (spec.fullscreen)
            SDL_SetWindowFullscreen(_window, true);
        // Best effort: enables committed text input (SDL_EVENT_TEXT_INPUT),
        // including IME composition results, while the window has focus.
        SDL_StartTextInput(_window);
    }

    /// Stops text input, destroys cached cursors and the window, and shuts
    /// down SDL video. Idempotent.
    @trusted void close()
    {
        if (!_open)
            return;
        SDL_RemoveEventWatch(&sdlEventWatch, cast(void*) this);
        if (_window !is null)
        {
            SDL_StopTextInput(_window);
            foreach (i, cursor; _cursors)
            {
                if (cursor !is null)
                {
                    SDL_DestroyCursor(cursor);
                    _cursors[i] = null;
                }
            }
            SDL_DestroyWindow(_window);
            _window = null;
        }
        SDL_Quit();
        _open = false;
        _titleBarStyle = TitleBarStyle.system;
        _dragAreaTest = null;
        _redrawHandler = null;
        _maximizePending = false;
        _logical = Size.init;
        _pixel = Size.init;
        _dpr = 1.0;
    }

    /// Polls SDL and translates the next relevant event. Unrelated SDL events
    /// are skipped; redundant resize notifications are coalesced.
    @trusted bool pollEvent(ref PlatformEvent event)
    {
        if (!_open || _window is null)
            return false;

        SDL_Event raw;
        while (nextNativeEvent(raw))
        {
            switch (raw.type)
            {
            case SDL_EVENT_QUIT:
            case SDL_EVENT_WINDOW_CLOSE_REQUESTED:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.quit;
                return true;

            case SDL_EVENT_WINDOW_RESIZED:
            case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
            case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED:
                {
                    const Size oldLogical = _logical;
                    const Size oldPixel = _pixel;
                    const double oldDpr = _dpr;
                    updateMetrics();
                    if (_logical != oldLogical || _pixel != oldPixel || _dpr != oldDpr)
                    {
                        event = PlatformEvent.init;
                        event.kind = PlatformEventKind.resized;
                        event.logicalSize = _logical;
                        event.pixelSize = _pixel;
                        event.devicePixelRatio = _dpr;
                        return true;
                    }
                    break;
                }

            case SDL_EVENT_WINDOW_LEAVE_FULLSCREEN:
                applyTitleBarStyle(true);
                break;

            case SDL_EVENT_WINDOW_FOCUS_GAINED:
            case SDL_EVENT_WINDOW_FOCUS_LOST:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.focus;
                event.focus = FocusEvent(raw.type == SDL_EVENT_WINDOW_FOCUS_GAINED
                        ? FocusPhase.gained : FocusPhase.lost);
                return true;

            case SDL_EVENT_MOUSE_MOTION:
            case SDL_EVENT_MOUSE_BUTTON_DOWN:
            case SDL_EVENT_MOUSE_BUTTON_UP:
                event = translatePointer(raw);
                return true;

            case SDL_EVENT_MOUSE_WHEEL:
                event = translateWheel(raw);
                return true;

            case SDL_EVENT_KEY_DOWN:
            case SDL_EVENT_KEY_UP:
                event = translateKey(raw);
                return true;

            case SDL_EVENT_TEXT_INPUT:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.textInput;
                {
                    const auto textPtr = raw.text.text;
                    event.textInput = TextInputEvent(textPtr is null ? "" : fromStringz(textPtr)
                            .idup);
                }
                return true;

            case SDL_EVENT_TEXT_EDITING:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.textEditing;
                event.textEditing = TextEditingEvent(raw.edit.text is null
                        ? "" : fromStringz(raw.edit.text).idup, raw.edit.start, raw.edit.length);
                return true;

            case SDL_EVENT_DROP_FILE:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.fileDrop;
                event.drop.path = raw.drop.data is null ? "" : fromStringz(raw.drop.data).idup;
                return true;

            case SDL_EVENT_SYSTEM_THEME_CHANGED:
                event = PlatformEvent.init;
                event.kind = PlatformEventKind.systemThemeChanged;
                event.systemTheme = systemTheme();
                return true;

            default:
                break;
            }
        }
        return false;
    }

    /// Waits for an SDL event without removing it; `timeoutMs < 0` waits
    /// indefinitely. Returns false when closed or timed out.
    @trusted bool waitEvents(int timeoutMs)
    {
        if (!_open)
            return false;
        if (_maximizePending)
            return true;
        return pumpNative(() => timeoutMs < 0
                ? SDL_WaitEvent(null) : SDL_WaitEventTimeout(null, timeoutMs));
    }

    /// Takes the next SDL event. A requested zoom runs first: macOS animates it
    /// before returning, and the redraw handler may draw the steps from here.
    private bool nextNativeEvent(ref SDL_Event raw)
    {
        if (_maximizePending)
        {
            _maximizePending = false;
            pumpNative({
                if (hasFlag(dovetailWindowMaximized))
                    SDL_RestoreWindow(_window);
                else
                    SDL_MaximizeWindow(_window);
                return true;
            });
        }
        return pumpNative(() => SDL_PollEvent(&raw));
    }

    /// Runs an SDL call that processes native events. Errors of the redraw
    /// handler must not unwind through SDL, so they are thrown afterwards.
    private bool pumpNative(scope bool delegate() call)
    {
        bool result;
        {
            _pumping = true;
            scope (exit)
                _pumping = false;
            result = call();
        }
        if (_redrawError !is null)
        {
            scope (exit)
                _redrawError = null;
            throw _redrawError;
        }
        return result;
    }

    /// Installs the handler that draws while the window is being resized.
    void setRedrawHandler(RedrawHandler handler)
    {
        _redrawHandler = handler;
    }

    /// Reads SDL's clipboard as UTF-8, or null when unavailable.
    @trusted string clipboardText()
    {
        if (!_open)
            return null;
        auto raw = SDL_GetClipboardText();
        if (raw is null)
            return null;
        scope (exit)
            SDL_free(raw);
        return fromStringz(raw).idup;
    }

    /// Writes `text` to SDL's clipboard as UTF-8.
    @trusted bool setClipboardText(string text)
    {
        if (!_open)
            return false;
        return SDL_SetClipboardText(toStringz(text));
    }

    /// Creates (lazily) and selects the SDL system cursor for `shape`.
    @trusted void setCursor(CursorShape shape)
    {
        if (!_open || _window is null)
            return;
        const ulong index = cast(ulong) shape;
        if (_cursors[index] is null)
        {
            _cursors[index] = SDL_CreateSystemCursor(sdlCursorFor(shape));
            if (_cursors[index] is null)
                return;
        }
        SDL_SetCursor(_cursors[index]);
    }

    /// Updates the window title while open.
    @trusted void setWindowTitle(string title)
    {
        if (!_open || _window is null)
            return;
        SDL_SetWindowTitle(_window, toStringz(title));
    }

    /// Enters or leaves fullscreen mode while open.
    @trusted void setFullscreen(bool fullscreen)
    {
        if (!_open || _window is null)
            return;
        SDL_SetWindowFullscreen(_window, fullscreen);
    }

    /// Resizes the window to `size` logical pixels while open.
    @trusted void setWindowSize(Size size)
    {
        if (!_open || _window is null || !(size.width > 0) || !(size.height > 0))
            return;
        SDL_SetWindowSize(_window, cast(int)(size.width + 0.5), cast(int)(size.height + 0.5));
        updateMetrics();
    }

    /// Sets the minimum window size in logical pixels.
    @trusted void setWindowMinimumSize(Size size)
    {
        if (!_open || _window is null)
            return;
        SDL_SetWindowMinimumSize(_window, cast(int)(size.width + 0.5), cast(int)(size.height + 0.5));
    }

    /// Sets the maximum window size in logical pixels.
    @trusted void setWindowMaximumSize(Size size)
    {
        if (!_open || _window is null)
            return;
        SDL_SetWindowMaximumSize(_window, cast(int)(size.width + 0.5), cast(int)(size.height + 0.5));
    }

    /// Effective title bar style of the open window.
    TitleBarStyle titleBarStyle() const
    {
        return _titleBarStyle;
    }

    /// Space occupied by the native window buttons.
    @trusted TitleBarMetrics titleBarMetrics()
    {
        TitleBarMetrics metrics;
        if (!_open || _titleBarStyle != TitleBarStyle.overlay || hasFlag(dovetailWindowFullscreen))
            return metrics;
        version (OSX)
        {
            const native = cocoa.titleBarMetrics(cocoaWindow());
            metrics.height = native.height;
            metrics.leadingInset = native.leadingInset;
        }
        return metrics;
    }

    /// Installs the test deciding where a press drags the window.
    void setDragAreaTest(DragAreaTest test)
    {
        if (_open)
            _dragAreaTest = test;
    }

    /// Minimizes the window while open.
    @trusted void minimizeWindow()
    {
        if (_open && _window !is null)
            SDL_MinimizeWindow(_window);
    }

    /// Maximizes or restores a resizable window while open.
    @trusted void toggleMaximizeWindow()
    {
        // Callers may be inside an event handler, where drawing the animation
        // is not safe. A second request before the next poll cancels the first.
        if (_open && _resizable)
            _maximizePending = !_maximizePending;
    }

    /// True while the window is maximized.
    bool windowMaximized() const
    {
        return hasFlag(dovetailWindowMaximized);
    }

    /// True when "Reduce motion" is on in the macOS accessibility settings.
    @trusted bool reducedMotion() const
    {
        version (OSX)
            return cocoa.reducesMotion();
        else
            return false;
    }

    /// Current macOS appearance mapped to {@link SystemTheme}.
    @trusted SystemTheme systemTheme() const
    {
        final switch (SDL_GetSystemTheme())
        {
        case SDL_SYSTEM_THEME_UNKNOWN:
            return SystemTheme.unknown;
        case SDL_SYSTEM_THEME_LIGHT:
            return SystemTheme.light;
        case SDL_SYSTEM_THEME_DARK:
            return SystemTheme.dark;
        }
    }

    /// Opens a native file-open dialog through SDL3.
    @trusted void openFileDialog(string title, string defaultLocation,
            string[] extensions, bool allowMultiple, void delegate(string[]) onResult)
    {
        if (!_open || _window is null)
        {
            if (onResult !is null)
                onResult([]);
            return;
        }
        auto request = new SdlDialogRequest(this, onResult);
        SDL_DialogFileFilter* filters = null;
        int filterCount = 0;
        char* location = null;
        if (extensions.length > 0)
        {
            auto name = allocCString("Files");
            auto pattern = allocCString(buildFilterPattern(extensions));
            if (name !is null && pattern !is null)
            {
                request.allocations ~= name;
                request.allocations ~= pattern;
                SDL_DialogFileFilter filter;
                filter.name = name;
                filter.pattern = pattern;
                request.filters = [filter];
                filters = request.filters.ptr;
                filterCount = 1;
            }
        }
        if (defaultLocation.length > 0)
        {
            location = allocCString(defaultLocation);
            if (location !is null)
                request.allocations ~= location;
        }
        _dialogRequests ~= request;
        SDL_ShowOpenFileDialog(&sdlDialogCallback, cast(void*) request,
                _window, filters, filterCount, location, allowMultiple);
        cast(void) title;
    }

    /// Opens a native save dialog through SDL3.
    @trusted void saveFileDialog(string title, string defaultLocation,
            string[] extensions, void delegate(string) onResult)
    {
        if (!_open || _window is null)
        {
            if (onResult !is null)
                onResult("");
            return;
        }
        auto request = new SdlDialogRequest(this, (string[] paths) {
            if (onResult !is null)
                onResult(paths.length > 0 ? paths[0] : "");
        });
        SDL_DialogFileFilter* filters = null;
        int filterCount = 0;
        char* location = null;
        if (extensions.length > 0)
        {
            auto name = allocCString("Files");
            auto pattern = allocCString(buildFilterPattern(extensions));
            if (name !is null && pattern !is null)
            {
                request.allocations ~= name;
                request.allocations ~= pattern;
                SDL_DialogFileFilter filter;
                filter.name = name;
                filter.pattern = pattern;
                request.filters = [filter];
                filters = request.filters.ptr;
                filterCount = 1;
            }
        }
        if (defaultLocation.length > 0)
        {
            location = allocCString(defaultLocation);
            if (location !is null)
                request.allocations ~= location;
        }
        _dialogRequests ~= request;
        SDL_ShowSaveFileDialog(&sdlDialogCallback, cast(void*) request,
                _window, filters, filterCount, location);
        cast(void) title;
    }

    /**
     * Internal: the underlying SDL window pointer, for renderer backends and
     * platform tests. Not part of the public API.
     */
    package(dovetail) SDL_Window* sdlWindow()
    {
        return _window;
    }

    private @trusted bool hasFlag(SDL_WindowFlags flag) const
    {
        return _open && _window !is null
            && (SDL_GetWindowFlags(cast(SDL_Window*) _window) & flag) != 0;
    }

    version (OSX) private void* cocoaWindow()
    {
        return SDL_GetPointerProperty(SDL_GetWindowProperties(_window),
                "SDL.window.cocoa.window", null);
    }

    private void applyTitleBarStyle(bool keepFrame)
    {
        version (OSX)
        {
            if (_titleBarStyle == TitleBarStyle.overlay && !hasFlag(dovetailWindowFullscreen))
                cocoa.applyOverlayTitleBar(cocoaWindow(), keepFrame);
        }
    }

    private void updateMetrics()
    {
        int logicalW, logicalH, pixelW, pixelH;
        SDL_GetWindowSize(_window, &logicalW, &logicalH);
        SDL_GetWindowSizeInPixels(_window, &pixelW, &pixelH);
        _logical = Size(logicalW, logicalH);
        _pixel = Size(pixelW, pixelH);
        _dpr = logicalW > 0 ? cast(double) pixelW / logicalW : 1.0;
    }
}

/// Sees events as SDL creates them, also while the system resizes the window
/// and `SDL_PollEvent` does not return.
private extern (C) bool sdlEventWatch(void* data, SDL_Event* event)
{
    auto platform = cast(SdlPlatform) data;
    if (!platform._pumping || platform._redrawHandler is null || platform._redrawError !is null)
        return true;
    if (event.type != SDL_EVENT_WINDOW_EXPOSED && event.type != SDL_EVENT_WINDOW_RESIZED
            && event.type != SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED)
        return true;
    // Drawing may create events itself.
    platform._pumping = false;
    scope (exit)
        platform._pumping = true;
    platform.updateMetrics();
    platform._redrawError = collectException!Throwable(platform._redrawHandler());
    return true;
}

private extern (C) SDL_HitTestResult sdlHitTest(SDL_Window* window,
        const(SDL_Point)* area, void* data)
{
    cast(void) window;
    auto platform = cast(SdlPlatform) data;
    if (platform is null || platform._dragAreaTest is null || area is null)
        return SDL_HITTEST_NORMAL;
    const bool drags = platform._dragAreaTest(Vec2(area.x, area.y));
    version (OSX)
    {
        // AppKit drags the window from anywhere in the native title bar, so
        // controls placed there must switch that off. SDL also runs this test
        // on pointer movement, which makes it effective before the press.
        if (platform._titleBarStyle == TitleBarStyle.overlay)
            cocoa.setMovable(platform.cocoaWindow(), drags
                    || area.y >= platform.titleBarMetrics().height);
    }
    if (!drags)
        return SDL_HITTEST_NORMAL;
    // SDL reports these presses without a click count, and for the release
    // too. The window must not change size inside this callback, so
    // `pollEvent` finishes the job. Setting the flag again for the same press
    // changes nothing.
    version (OSX)
        if (platform._resizable && cocoa.isDoublePress())
            platform._maximizePending = true;
    return SDL_HITTEST_DRAGGABLE;
}

private final class SdlDialogRequest
{
    SdlPlatform platform;
    void delegate(string[]) callback;
    char*[] allocations;
    SDL_DialogFileFilter[] filters;

    this(SdlPlatform platform, void delegate(string[]) callback)
    {
        this.platform = platform;
        this.callback = callback;
    }

    ~this()
    {
        foreach (ptr; allocations)
            if (ptr !is null)
                free(ptr);
    }
}

private char* allocCString(string value)
{
    auto ptr = cast(char*) malloc(value.length + 1);
    if (ptr is null)
        return null;
    if (value.length > 0)
        memcpy(ptr, value.ptr, value.length);
    ptr[value.length] = 0;
    return ptr;
}

private string buildFilterPattern(string[] extensions)
{
    string pattern;
    foreach (i, extension; extensions)
    {
        if (extension.length == 0)
            continue;
        if (pattern.length > 0)
            pattern ~= ";";
        string cleaned = extension[0] == '.' ? extension[1 .. $] : extension;
        pattern ~= cleaned;
    }
    return pattern;
}

private extern (C) void sdlDialogCallback(void* userdata, const(char*)* filelist, int filter)
{
    cast(void) filter;
    if (userdata is null)
        return;
    auto request = cast(SdlDialogRequest) userdata;
    string[] paths;
    if (filelist !is null)
    {
        for (ulong i = 0; filelist[i]!is null; i++)
            paths ~= fromStringz(filelist[i]).idup;
    }
    auto platform = request.platform;
    auto callback = request.callback;
    if (platform !is null)
    {
        foreach (i, entry; platform._dialogRequests)
        {
            if (entry is request)
            {
                platform._dialogRequests = platform._dialogRequests[0 .. i]
                    ~ platform._dialogRequests[i + 1 .. $];
                break;
            }
        }
    }
    if (callback !is null)
        callback(paths);
}

private string sdlError()
{
    const auto err = SDL_GetError();
    if (err is null)
        return "unknown SDL error";
    return fromStringz(err).idup;
}

private SDL_SystemCursor sdlCursorFor(CursorShape shape)
{
    final switch (shape)
    {
    case CursorShape.arrow:
        return SDL_SYSTEM_CURSOR_DEFAULT;
    case CursorShape.text:
        return SDL_SYSTEM_CURSOR_TEXT;
    case CursorShape.hand:
        return SDL_SYSTEM_CURSOR_POINTER;
    case CursorShape.crosshair:
        return SDL_SYSTEM_CURSOR_CROSSHAIR;
    case CursorShape.wait:
        return SDL_SYSTEM_CURSOR_WAIT;
    case CursorShape.move:
        return SDL_SYSTEM_CURSOR_MOVE;
    case CursorShape.resizeHorizontal:
        return SDL_SYSTEM_CURSOR_EW_RESIZE;
    case CursorShape.resizeVertical:
        return SDL_SYSTEM_CURSOR_NS_RESIZE;
    case CursorShape.resizeNwse:
        return SDL_SYSTEM_CURSOR_NWSE_RESIZE;
    case CursorShape.resizeNesw:
        return SDL_SYSTEM_CURSOR_NESW_RESIZE;
    case CursorShape.notAllowed:
        return SDL_SYSTEM_CURSOR_NOT_ALLOWED;
    }
}

private Modifiers modifiersFrom(SDL_Keymod mod)
{
    Modifiers result;
    result.shift = (mod & (SDL_KMOD_LSHIFT | SDL_KMOD_RSHIFT)) != 0;
    result.ctrl = (mod & (SDL_KMOD_LCTRL | SDL_KMOD_RCTRL)) != 0;
    result.alt = (mod & (SDL_KMOD_LALT | SDL_KMOD_RALT)) != 0;
    result.meta = (mod & (SDL_KMOD_LGUI | SDL_KMOD_RGUI)) != 0;
    return result;
}

private Key keyFrom(SDL_Keycode code)
{
    if (code == SDLK_ESCAPE)
        return Key.escape;
    if (code == SDLK_RETURN || code == SDLK_KP_ENTER)
        return Key.enter;
    if (code == SDLK_TAB)
        return Key.tab;
    if (code == SDLK_BACKSPACE)
        return Key.backspace;
    if (code == SDLK_DELETE)
        return Key.deleteKey;
    if (code == SDLK_INSERT)
        return Key.insert;
    if (code == SDLK_HOME)
        return Key.home;
    if (code == SDLK_END)
        return Key.end;
    if (code == SDLK_PAGEUP)
        return Key.pageUp;
    if (code == SDLK_PAGEDOWN)
        return Key.pageDown;
    if (code == SDLK_LEFT)
        return Key.left;
    if (code == SDLK_RIGHT)
        return Key.right;
    if (code == SDLK_UP)
        return Key.up;
    if (code == SDLK_DOWN)
        return Key.down;
    if (code == SDLK_SPACE)
        return Key.space;
    if (code >= SDLK_F1 && code <= SDLK_F12)
    {
        const int offset = cast(int)(code - SDLK_F1);
        return cast(Key)(cast(int) Key.f1 + offset);
    }
    if (code == SDLK_0 || code == SDLK_KP_0)
        return Key.digit0;
    if (code == SDLK_MINUS || code == SDLK_KP_MINUS)
        return Key.minus;
    // Keyboards with plus on a key of its own report that instead.
    if (code == SDLK_EQUALS || code == SDLK_PLUS || code == SDLK_KP_PLUS || code == SDLK_KP_EQUALS)
        return Key.equal;
    if (code >= SDLK_A && code <= SDLK_Z)
    {
        const int offset = cast(int)(code - SDLK_A);
        return cast(Key)(cast(int) Key.a + offset);
    }
    return Key.unknown;
}

private PointerButton buttonFrom(uint button)
{
    switch (button)
    {
    case SDL_BUTTON_LEFT:
        return PointerButton.left;
    case SDL_BUTTON_MIDDLE:
        return PointerButton.middle;
    case SDL_BUTTON_RIGHT:
        return PointerButton.right;
    case SDL_BUTTON_X1:
        return PointerButton.back;
    case SDL_BUTTON_X2:
        return PointerButton.forward;
    default:
        return PointerButton.unknown;
    }
}

private PlatformEvent translatePointer(SDL_Event raw)
{
    PlatformEvent event;
    event.kind = PlatformEventKind.pointer;
    event.pointer.modifiers = modifiersFrom(SDL_GetModState());
    if (raw.type == SDL_EVENT_MOUSE_MOTION)
    {
        event.pointer.position = Vec2(raw.motion.x, raw.motion.y);
        event.pointer.delta = Vec2(raw.motion.xrel, raw.motion.yrel);
        event.pointer.button = PointerButton.none;
        event.pointer.phase = PointerPhase.move;
        event.pointer.clickCount = 1;
    }
    else
    {
        event.pointer.position = Vec2(raw.button.x, raw.button.y);
        event.pointer.delta = Vec2(0, 0);
        event.pointer.button = buttonFrom(raw.button.button);
        event.pointer.phase = raw.type == SDL_EVENT_MOUSE_BUTTON_DOWN
            ? PointerPhase.down : PointerPhase.up;
        event.pointer.clickCount = raw.button.clicks > 0 ? raw.button.clicks : 1;
    }
    return event;
}

/// Logical pixels scrolled per SDL wheel unit (one conventional wheel notch).
private enum double wheelPixelsPerUnit = 48;

private PlatformEvent translateWheel(SDL_Event raw)
{
    PlatformEvent event;
    event.kind = PlatformEventKind.wheel;
    // SDL reports positive y as "away from the user" (scroll up); Dovetail's
    // WheelEvent uses positive y for scrolling down. SDL wheel values are
    // scroll units (about 1 per mouse notch, fractional for trackpads), so
    // convert them to logical pixels for the WheelEvent contract.
    event.wheel = WheelEvent(Vec2(raw.wheel.mouse_x, raw.wheel.mouse_y),
            Vec2(raw.wheel.x * wheelPixelsPerUnit, -raw.wheel.y * wheelPixelsPerUnit),
            modifiersFrom(SDL_GetModState()));
    return event;
}

private PlatformEvent translateKey(SDL_Event raw)
{
    PlatformEvent event;
    event.kind = PlatformEventKind.key;
    KeyAction action;
    if (raw.type == SDL_EVENT_KEY_UP)
        action = KeyAction.release;
    else if (raw.key.repeat)
        action = KeyAction.repeat;
    else
        action = KeyAction.press;
    event.key = KeyEvent(keyFrom(raw.key.key), action, modifiersFrom(raw.key.mod));
    return event;
}

version (unittest)
{
    // Tests run headlessly under SDL's dummy video driver, which creates a
    // real SDL window/event queue without touching the display server.
    private void configureDummyVideoDriverForTests()
    {
        version (Posix)
        {
            import core.sys.posix.stdlib : setenv;

            setenv("SDL_VIDEO_DRIVER", "dummy", 1);
        }
    }
}

unittest
{
    configureDummyVideoDriverForTests();

    auto platform = new SdlPlatform();
    PlatformEvent event;
    assert(!platform.isOpen);
    assert(platform.sdlWindow() is null);
    assert(!platform.pollEvent(event));
    assert(!platform.waitEvents(0));
    assert(platform.clipboardText() is null);
    assert(!platform.setClipboardText("closed"));

    // Invalid dimensions are rejected before SDL is initialized.
    bool rejected;
    try
    {
        platform.open(WindowSpec("bad", -1, 10));
    }
    catch (PlatformException)
    {
        rejected = true;
    }
    assert(rejected);
    assert(!platform.isOpen);

    // Open a headless (dummy-driver) window.
    platform.open(WindowSpec("Dovetail platform test", 320, 200));
    assert(platform.isOpen);
    assert(platform.sdlWindow() !is null);
    assert(platform.logicalSize() == Size(320, 200));
    assert(platform.pixelSize() == Size(320, 200));
    assert(platform.devicePixelRatio() == 1.0);
    platform.open(WindowSpec("ignored", 999, 999));
    assert(platform.logicalSize() == Size(320, 200), "re-opening is a no-op");

    // Closing the window must not produce a second quit event.
    assert(!SDL_GetHintBoolean("SDL_QUIT_ON_LAST_WINDOW_CLOSE", true));

    // Drain any window-lifecycle events generated by opening the dummy window.
    while (platform.pollEvent(event))
    {
    }

    // Clipboard round-trips UTF-8 text.
    assert(platform.setClipboardText("Dovetail clipboard ✓"));
    assert(platform.clipboardText() == "Dovetail clipboard ✓");
    assert(platform.setClipboardText(""));
    assert(platform.clipboardText() == "");

    // Every cursor shape creates lazily without error.
    foreach (shape; [
        CursorShape.arrow, CursorShape.text, CursorShape.hand,
        CursorShape.crosshair, CursorShape.wait, CursorShape.move,
        CursorShape.resizeHorizontal, CursorShape.resizeVertical,
        CursorShape.resizeNwse, CursorShape.resizeNesw, CursorShape.notAllowed
    ])
    {
        platform.setCursor(shape);
        platform.setCursor(shape); // cached cursor is reused
    }

    // Inject raw SDL events and verify translation into Dovetail events.
    SDL_Event raw;

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_MOUSE_MOTION;
    raw.motion.x = 12.5f;
    raw.motion.y = 34.5f;
    raw.motion.xrel = 1.5f;
    raw.motion.yrel = -2.0f;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_MOUSE_BUTTON_DOWN;
    raw.button.button = SDL_BUTTON_LEFT;
    raw.button.down = true;
    raw.button.clicks = 2;
    raw.button.x = 40.0f;
    raw.button.y = 50.5f;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_MOUSE_BUTTON_UP;
    raw.button.button = SDL_BUTTON_RIGHT;
    raw.button.x = 41.0f;
    raw.button.y = 51.0f;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_MOUSE_WHEEL;
    raw.wheel.x = 1.5f;
    raw.wheel.y = -2.5f;
    raw.wheel.mouse_x = 10.0f;
    raw.wheel.mouse_y = 20.0f;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_KEY_DOWN;
    raw.key.key = SDLK_ESCAPE;
    raw.key.down = true;
    raw.key.mod = SDL_KMOD_LSHIFT | SDL_KMOD_LCTRL;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_KEY_DOWN;
    raw.key.key = SDLK_F5;
    raw.key.down = true;
    raw.key.repeat = true;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_KEY_UP;
    raw.key.key = SDLK_RETURN;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_KEY_DOWN;
    raw.key.key = SDLK_A;
    raw.key.down = true;
    assert(SDL_PushEvent(&raw));

    const textZ = toStringz("héllo wörld");
    raw = SDL_Event.init;
    raw.type = SDL_EVENT_TEXT_INPUT;
    raw.text.text = textZ;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_WINDOW_FOCUS_GAINED;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_WINDOW_FOCUS_LOST;
    assert(SDL_PushEvent(&raw));

    raw = SDL_Event.init;
    raw.type = SDL_EVENT_QUIT;
    assert(SDL_PushEvent(&raw));

    assert(platform.waitEvents(0));
    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.pointer);
    assert(event.pointer.phase == PointerPhase.move);
    assert(event.pointer.position.x == 12.5 && event.pointer.position.y == 34.5);
    assert(event.pointer.delta.x == 1.5 && event.pointer.delta.y == -2.0);
    assert(event.pointer.button == PointerButton.none);

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.pointer);
    assert(event.pointer.phase == PointerPhase.down);
    assert(event.pointer.button == PointerButton.left);
    assert(event.pointer.clickCount == 2);
    assert(event.pointer.position.x == 40.0 && event.pointer.position.y == 50.5);

    assert(platform.pollEvent(event));
    assert(event.pointer.phase == PointerPhase.up);
    assert(event.pointer.button == PointerButton.right);
    assert(event.pointer.clickCount == 1, "zero clicks defaults to 1");

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.wheel);
    assert(event.wheel.position.x == 10.0 && event.wheel.position.y == 20.0);
    assert(event.wheel.delta.x == 72.0 && event.wheel.delta.y == 120.0,
            "SDL wheel units convert to logical pixels and y is inverted to positive-is-down");

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.key);
    assert(event.key.key == Key.escape);
    assert(event.key.action == KeyAction.press);
    assert(event.key.modifiers.shift && event.key.modifiers.ctrl);
    assert(!event.key.modifiers.alt && !event.key.modifiers.meta);

    assert(platform.pollEvent(event));
    assert(event.key.key == Key.f5);
    assert(event.key.action == KeyAction.repeat);

    assert(platform.pollEvent(event));
    assert(event.key.key == Key.enter);
    assert(event.key.action == KeyAction.release);

    assert(platform.pollEvent(event));
    assert(event.key.key == Key.a,
            "letter keys are reported for shortcuts; text arrives via text input");

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.textInput);
    assert(event.textInput.text == "héllo wörld");

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.focus);
    assert(event.focus.phase == FocusPhase.gained);

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.focus);
    assert(event.focus.phase == FocusPhase.lost);

    assert(platform.pollEvent(event));
    assert(event.kind == PlatformEventKind.quit);

    assert(!platform.pollEvent(event));
    assert(!platform.waitEvents(0));

    // Resizing (even under the dummy driver) produces a normalized resized
    // event with matching logical/physical sizes.
    SDL_SetWindowSize(platform.sdlWindow(), 400, 250);
    raw = SDL_Event.init;
    raw.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
    assert(SDL_PushEvent(&raw));

    bool sawResize;
    foreach (_; 0 .. 10)
    {
        if (platform.pollEvent(event) && event.kind == PlatformEventKind.resized)
        {
            sawResize = true;
            break;
        }
    }
    assert(sawResize);
    assert(event.logicalSize == Size(400, 250));
    assert(event.pixelSize == Size(400, 250));
    assert(event.devicePixelRatio == 1.0);
    assert(platform.logicalSize() == Size(400, 250));
    assert(platform.pixelSize() == Size(400, 250));

    // Close releases resources, is idempotent, and operations become safe.
    platform.close();
    assert(!platform.isOpen);
    assert(platform.sdlWindow() is null);
    platform.close();
    assert(!platform.pollEvent(event));
    assert(!platform.waitEvents(0));
    assert(platform.clipboardText() is null);
    assert(!platform.setClipboardText("closed"));
    platform.setCursor(CursorShape.hand);

    // Reopening works after close.
    platform.open(WindowSpec("reopened", 160, 120));
    assert(platform.isOpen);
    assert(platform.logicalSize() == Size(160, 120));
    platform.close();
}

unittest
{
    // Window methods, composition/drop/theme composeEvent translation, closed guards.
    auto platform = new SdlPlatform();
    platform.open(WindowSpec("controls", 240, 160));
    scope (exit)
        platform.close();
    platform.setWindowTitle("renamed");
    platform.setWindowMinimumSize(Size(120, 90));
    platform.setWindowMaximumSize(Size(800, 600));
    platform.setWindowSize(Size(300, 200));
    assert(platform.logicalSize.width > 0);
    platform.setFullscreen(false);
    const auto theme = platform.systemTheme();
    assert(theme == SystemTheme.unknown || theme == SystemTheme.light || theme == SystemTheme.dark);

    SDL_Event composeRaw = SDL_Event.init;
    composeRaw.type = SDL_EVENT_TEXT_EDITING;
    const textZ = toStringz("nihon");
    composeRaw.edit.text = textZ;
    composeRaw.edit.start = 1;
    composeRaw.edit.length = 2;
    assert(SDL_PushEvent(&composeRaw));
    PlatformEvent composeEvent;
    bool sawEditing;
    foreach (_; 0 .. 20)
    {
        if (platform.pollEvent(composeEvent) && composeEvent.kind == PlatformEventKind.textEditing)
        {
            sawEditing = true;
            assert(composeEvent.textEditing.text == "nihon");
            assert(composeEvent.textEditing.start == 1 && composeEvent.textEditing.length == 2);
            break;
        }
    }
    assert(sawEditing);

    composeRaw = SDL_Event.init;
    composeRaw.type = SDL_EVENT_DROP_FILE;
    composeRaw.drop.data = toStringz("/tmp/dropped.txt");
    assert(SDL_PushEvent(&composeRaw));
    bool sawDrop;
    foreach (_; 0 .. 20)
    {
        if (platform.pollEvent(composeEvent) && composeEvent.kind == PlatformEventKind.fileDrop)
        {
            sawDrop = composeEvent.drop.path == "/tmp/dropped.txt";
            break;
        }
    }
    assert(sawDrop);

    composeRaw = SDL_Event.init;
    composeRaw.type = SDL_EVENT_SYSTEM_THEME_CHANGED;
    assert(SDL_PushEvent(&composeRaw));
    bool sawTheme;
    foreach (_; 0 .. 20)
    {
        if (platform.pollEvent(composeEvent)
                && composeEvent.kind == PlatformEventKind.systemThemeChanged)
        {
            sawTheme = true;
            break;
        }
    }
    assert(sawTheme);

    platform.close();
    platform.setWindowTitle("ignored");
    platform.setWindowMinimumSize(Size(1, 1));
    platform.setWindowMaximumSize(Size(2, 2));
    platform.setWindowSize(Size(3, 3));
    platform.setFullscreen(true);
    string[] opened = ["x"];
    platform.openFileDialog("Open", "", [], false, (string[] paths) {
        opened = paths;
    });
    assert(opened.length == 0);
    string saved = "x";
    platform.saveFileDialog("Save", "", [], (string path) { saved = path; });
    assert(saved.length == 0);
}

unittest
{
    configureDummyVideoDriverForTests();

    // Title bar styles map to SDL window flags and the drag hit test.
    auto platform = new SdlPlatform();
    assert(platform.titleBarMetrics() == TitleBarMetrics.init);
    WindowSpec spec;
    spec.titleBar = TitleBarStyle.none;
    platform.open(spec);
    assert(platform.titleBarStyle() == TitleBarStyle.none);
    assert(platform.hasFlag(dovetailWindowBorderless));
    assert(platform.titleBarMetrics() == TitleBarMetrics.init);

    SDL_Point point;
    point.x = 10;
    point.y = 5;
    auto data = cast(void*) platform;
    assert(sdlHitTest(platform.sdlWindow(), &point, data) == SDL_HITTEST_NORMAL);
    platform.setDragAreaTest((Vec2 position) => position.y < 20);
    assert(sdlHitTest(platform.sdlWindow(), &point, data) == SDL_HITTEST_DRAGGABLE);
    point.y = 50;
    assert(sdlHitTest(platform.sdlWindow(), &point, data) == SDL_HITTEST_NORMAL);

    // A drag press is dropped; a pending double press maximizes exactly once.
    PlatformEvent event;
    while (platform.pollEvent(event))
    {
    }
    SDL_Event raw;
    raw.type = SDL_EVENT_WINDOW_HIT_TEST;
    assert(SDL_PushEvent(&raw));
    assert(!platform.pollEvent(event));

    // Zooming waits until no application code runs, but not for an event.
    platform.toggleMaximizeWindow();
    assert(platform._maximizePending && platform.waitEvents(-1));
    while (platform.pollEvent(event))
    {
    }
    assert(!platform._maximizePending);
    platform.toggleMaximizeWindow();
    platform.toggleMaximizeWindow();
    assert(!platform._maximizePending, "twice changes nothing");
    platform.minimizeWindow();
    platform.close();
    assert(!platform.windowMaximized());

    platform.open(WindowSpec("standard", 100, 100));
    assert(!platform.hasFlag(dovetailWindowBorderless));
    assert(platform.titleBarStyle() == TitleBarStyle.system);
    platform.close();
}

unittest
{
    configureDummyVideoDriverForTests();

    // The redraw handler runs from inside event processing, at the new size.
    auto platform = new SdlPlatform();
    WindowSpec spec;
    spec.width = 200;
    spec.height = 150;
    platform.open(spec);
    scope (exit)
        platform.close();
    PlatformEvent event;
    while (platform.pollEvent(event))
    {
    }
    Size[] drawn;
    platform.setRedrawHandler(() { drawn ~= platform.logicalSize; });

    SDL_Event raw;
    raw.type = SDL_EVENT_WINDOW_EXPOSED;
    void* self = cast(void*) platform;
    assert(sdlEventWatch(self, &raw));
    assert(drawn.length == 0, "not while application code may be running");

    SDL_SetWindowSize(platform.sdlWindow(), 400, 250);
    platform.pumpNative(() => sdlEventWatch(self, &raw));
    assert(drawn[$ - 1] == Size(400, 250));
    const ulong count = drawn.length;
    raw.type = SDL_EVENT_MOUSE_MOTION;
    platform.pumpNative(() => sdlEventWatch(self, &raw));
    assert(drawn.length == count);

    // Errors surface after SDL returned.
    raw.type = SDL_EVENT_WINDOW_RESIZED;
    platform.setRedrawHandler(() { throw new Exception("draw failed"); });
    bool returned;
    try
    {
        platform.pumpNative({ returned = sdlEventWatch(self, &raw); return true; });
        assert(false);
    }
    catch (Exception error)
        assert(returned && error.msg == "draw failed");
    platform.setRedrawHandler(null);
    assert(platform.pumpNative(() => sdlEventWatch(self, &raw)));
}
