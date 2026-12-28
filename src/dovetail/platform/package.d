/**
 * Platform abstraction: windows, OS events, clipboard, cursors, and frame
 * scheduling.
 *
 * `Platform` is the boundary between Dovetail and the operating system. The
 * production implementation for Tier 1 is {@link dovetail.platform.sdl.SdlPlatform}
 * (SDL3); {@link HeadlessPlatform} is an in-memory implementation for tests
 * and CI that never opens an OS window.
 *
 * Threading contract: a platform instance must be opened, polled, and closed
 * on the main (UI) thread.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.platform;

import dovetail.events : FocusEvent, KeyEvent, PointerEvent, TextEditingEvent,
    TextInputEvent, WheelEvent;
import dovetail.geometry : Size, Vec2;

@safe:

/// Mouse cursor shapes that applications can request.
enum CursorShape
{
    /// Standard arrow pointer.
    arrow,
    /// I-beam used for text selection.
    text,
    /// Pointing hand used for links and buttons.
    hand,
    /// Crosshair for precise selection.
    crosshair,
    /// Busy/wait indicator.
    wait,
    /// Four-way move cursor.
    move,
    /// Horizontal resize arrows.
    resizeHorizontal,
    /// Vertical resize arrows.
    resizeVertical,
    /// Diagonal north-west / south-east resize arrows.
    resizeNwse,
    /// Diagonal north-east / south-west resize arrows.
    resizeNesw,
    /// Forbidden / not-allowed indicator.
    notAllowed,
}

/// Operating-system appearance preference reported by `Platform.systemTheme`.
enum SystemTheme
{
    /// The platform could not determine an appearance.
    unknown,
    /// Light appearance.
    light,
    /// Dark appearance.
    dark,
}

/// Who draws the window title bar.
enum TitleBarStyle
{
    /// The operating system draws a standard title bar above the content.
    system,
    /// Content extends under a transparent title bar and the native window
    /// buttons stay visible. Without native support (other than macOS) this
    /// behaves like `none`.
    overlay,
    /// No native title bar or buttons; the application draws everything.
    none,
}

/// Space that native window buttons occupy over the content. All zero unless
/// the style is `TitleBarStyle.overlay` and the window is not fullscreen.
struct TitleBarMetrics
{
    /// Height of the native title bar in logical pixels.
    double height = 0;
    /// Width to keep free at the leading (left) edge in logical pixels.
    double leadingInset = 0;
}

/// Draws a frame at the current window size.
alias RedrawHandler = void delegate() @system;

/// Decides whether pressing at a logical window position drags the window.
alias DragAreaTest = bool delegate(Vec2 position) @system;

/// Payload for a file dropped on the window.
struct DropEvent
{
    /// Dropped file path (UTF-8).
    string path;
}

/// Description of the window to open.
struct WindowSpec
{
    /// Window title (UTF-8).
    string title = "Dovetail";
    /// Initial window width in logical pixels. Must be positive.
    double width = 800;
    /// Initial window height in logical pixels. Must be positive.
    double height = 600;
    /// Whether the user may resize the window.
    bool resizable = true;
    /// Whether to request a high pixel density (HiDPI/Retina) back buffer.
    bool highPixelDensity = true;
    /// Whether to request a Metal-capable window (macOS). Required by the
    /// wgpu GPU backend window presentation; harmless for Cairo.
    bool metal = false;
    /// Minimum logical window width (0 disables the constraint). Choose the
    /// smallest size at which the content still fits.
    double minWidth = 320;
    /// Minimum logical window height (0 disables the constraint).
    double minHeight = 240;
    /// Maximum logical window width (0 disables the constraint).
    double maxWidth = 0;
    /// Maximum logical window height (0 disables the constraint).
    double maxHeight = 0;
    /// Whether to open the window in fullscreen mode.
    bool fullscreen = false;
    /// Who draws the title bar. With `overlay` and `none`, put a
    /// `dovetail.titlebar.TitleBar` at the top so the window can be moved.
    TitleBarStyle titleBar = TitleBarStyle.system;
    /// Whether Cmd+W closes the window (macOS). Turn it off to use the shortcut
    /// for something else, such as closing a tab.
    bool closeShortcut = true;

    /// Minimum size to apply: never larger than the initial or maximum size.
    Size minimumSize() const @safe pure nothrow @nogc
    {
        static double limit(double minimum, double initial, double maximum)
        {
            if (minimum > initial)
                minimum = initial;
            return maximum > 0 && minimum > maximum ? maximum : minimum;
        }

        return Size(limit(minWidth, width, maxWidth), limit(minHeight, height, maxHeight));
    }
}

/// Error raised by platform operations, such as a failed window creation.
final class PlatformException : Exception
{
    /// Creates a platform exception with `message`.
    this(string message, string file = __FILE__, size_t line = __LINE__, Throwable next = null) @safe
    {
        super(message, file, line, next);
    }
}

/// Kind of a translated event produced by a {@link Platform}.
enum PlatformEventKind
{
    /// The user or window manager requested that the application close.
    quit,
    /// The window size, pixel size, or display scale changed.
    resized,
    /// Pointer press, movement, release, or cancellation.
    pointer,
    /// Scroll wheel / trackpad scroll.
    wheel,
    /// Non-text keyboard press, release, or repeat.
    key,
    /// Committed text input (UTF-8, IME aware).
    textInput,
    /// Window gained or lost keyboard focus.
    focus,
    /// IME composition text changed.
    textEditing,
    /// A file was dropped on the window.
    fileDrop,
    /// The operating system appearance changed.
    systemThemeChanged,
}

/**
 * A translated platform event.
 *
 * `kind` selects which payload field is meaningful:
 *
 * | Kind        | Payload fields                                      |
 * | ----------- | --------------------------------------------------- |
 * | `quit`      | none                                                |
 * | `resized`   | `logicalSize`, `pixelSize`, `devicePixelRatio`      |
 * | `pointer`   | `pointer`                                           |
 * | `wheel`     | `wheel`                                             |
 * | `key`       | `key`                                               |
 * | `textInput` | `textInput`                                         |
 * | `textEditing` | `textEditing`                                     |
 * | `focus`     | `focus`                                             |
 * | `fileDrop`  | `drop`                                              |
 * | `systemThemeChanged` | `systemTheme`                              |
 */
struct PlatformEvent
{
    /// Which payload is active.
    PlatformEventKind kind = PlatformEventKind.quit;
    /// Pointer payload (logical pixels).
    PointerEvent pointer;
    /// Wheel payload (logical pixels).
    WheelEvent wheel;
    /// Keyboard payload.
    KeyEvent key;
    /// Text input payload.
    TextInputEvent textInput;
    /// IME composition payload.
    TextEditingEvent textEditing;
    /// Focus payload.
    FocusEvent focus;
    /// Dropped-file payload.
    DropEvent drop;
    /// New operating-system appearance for `systemThemeChanged`.
    SystemTheme systemTheme;
    /// New logical window size for `resized`.
    Size logicalSize;
    /// New physical drawable size for `resized`.
    Size pixelSize;
    /// New physical pixels per logical pixel for `resized`.
    double devicePixelRatio = 1.0;
}

/**
 * Operating-system window and event source.
 *
 * Events flow: the caller polls with {@link pollEvent} until it returns false;
 * when idle, {@link waitEvents} blocks until an event may be available.
 *
 * Coordinate model: events and window dimensions are provided in both
 * logical pixels (what layout and input APIs use) and physical pixels (the
 * drawable buffer size); `devicePixelRatio` is the ratio between them.
 */
interface Platform
{
    /// Opens the window and begins receiving events. Opening an already-open
    /// platform has no effect. Throws {@link PlatformException} on failure.
    void open(WindowSpec spec = WindowSpec.init);

    /// Closes the window and releases native resources. Idempotent; after
    /// closing, methods treat the platform as having no window.
    void close();

    /// True while the window is open.
    @property bool isOpen() const;

    /// Current logical window size (physical size divided by DPR).
    @property Size logicalSize() const;

    /// Current drawable size in physical pixels.
    @property Size pixelSize() const;

    /// Physical pixels per logical pixel (for example 2.0 on a Retina display).
    @property double devicePixelRatio() const;

    /**
     * Pumps the native event queue and translates the next event into
     * `event`. Returns false when no events are currently available.
     */
    bool pollEvent(ref PlatformEvent event);

    /**
     * Waits until an event may be available or `timeoutMs` elapses.
     * `timeoutMs < 0` waits indefinitely. Returns true when an event is (or
     * may be) available, false on timeout or when the platform is closed.
     * Does not remove events; call {@link pollEvent} afterwards.
     */
    bool waitEvents(int timeoutMs);

    /// Current clipboard text, or null when unavailable/empty/closed.
    string clipboardText();

    /// Replaces clipboard contents with `text`. Returns false when closed or
    /// the platform rejects the request.
    bool setClipboardText(string text);

    /// Changes the mouse cursor shape while the window is open.
    void setCursor(CursorShape shape);

    /// Updates the window title.
    void setWindowTitle(string title);

    /// Enters or leaves fullscreen mode.
    void setFullscreen(bool fullscreen);

    /// Resizes the window to `size` logical pixels.
    void setWindowSize(Size size);

    /// Sets the minimum window size in logical pixels (0 disables an axis).
    void setWindowMinimumSize(Size size);

    /// Sets the maximum window size in logical pixels (0 disables an axis).
    void setWindowMaximumSize(Size size);

    /// Effective title bar style of the open window.
    TitleBarStyle titleBarStyle() const;

    /// Space currently occupied by native window buttons.
    TitleBarMetrics titleBarMetrics();

    /**
     * Installs the test deciding where a press drags the window; null removes
     * it. Only used when {@link titleBarStyle} is not `system`. The platform
     * handles the drag, and a double press maximizes or restores the window,
     * so those presses are not reported as pointer events.
     */
    void setDragAreaTest(DragAreaTest test);

    /**
     * Installs a handler that draws a frame while the user resizes the window;
     * null removes it. Some systems, such as macOS, do not return from
     * {@link pollEvent} or {@link waitEvents} until the mouse button is
     * released, so the handler is called from inside them. Sizes handled this
     * way are not reported again as `resized` events.
     */
    void setRedrawHandler(RedrawHandler handler);

    /// Minimizes the window.
    void minimizeWindow();

    /// Maximizes the window, or restores it when already maximized. Does
    /// nothing for windows that are not resizable. May take effect with the
    /// next {@link pollEvent}, so that the redraw handler can draw the
    /// system's animation.
    void toggleMaximizeWindow();

    /// True while the window is maximized.
    bool windowMaximized() const;

    /// Current operating-system appearance (best effort).
    SystemTheme systemTheme() const;

    /// True when the user asked the system to minimize animations.
    bool reducedMotion() const;

    /**
     * Opens a native file-open dialog. `extensions` are file extensions
     * without dots (for example `["png", "jpg"]`); empty allows all files.
     * `onResult` receives selected paths (empty on cancel or error).
     */
    void openFileDialog(string title, string defaultLocation, string[] extensions,
            bool allowMultiple, void delegate(string[]) onResult);

    /**
     * Opens a native save dialog. `onResult` receives the chosen path or an
     * empty string on cancel/error.
     */
    void saveFileDialog(string title, string defaultLocation, string[] extensions,
            void delegate(string) onResult);
}

/**
 * On-demand frame scheduling.
 *
 * The runtime renders only when a frame is requested (state changed, input
 * handled) or when continuous animation mode is enabled. Requesting a frame
 * multiple times before the next {@link beginFrame} coalesces into one frame.
 * In continuous mode every `beginFrame` returns true, and presentation
 * synchronization (vsync) paces the loop.
 */
final class FrameScheduler
{
    private bool _requested;
    private bool _continuous;
    private ulong _rendered;

    /// Requests one frame on the next cycle. Coalesces with earlier requests.
    void requestFrame()
    {
        _requested = true;
    }

    /// Enables or disables continuous animation frames.
    void setContinuous(bool enabled)
    {
        _continuous = enabled;
    }

    /// True while continuous animation mode is enabled.
    @property bool continuous() const
    {
        return _continuous;
    }

    /// True when {@link beginFrame} would currently start a frame.
    @property bool framePending() const
    {
        return _requested || _continuous;
    }

    /**
     * Consumes a pending request and returns true when the caller should
     * render a frame now. Returns false when idle (nothing requested and not
     * in continuous mode).
     */
    bool beginFrame()
    {
        if (!_requested && !_continuous)
            return false;
        _requested = false;
        _rendered++;
        return true;
    }

    /// Total number of frames started through this scheduler.
    @property ulong renderedFrames() const
    {
        return _rendered;
    }
}

/**
 * In-memory {@link Platform} for deterministic tests and CI.
 *
 * It never opens an OS window. Tests inject translated events with
 * {@link pushEvent} and simulate resize/DPR changes with {@link resize}.
 * `waitEvents` never blocks and returns whether events are queued.
 */
final class HeadlessPlatform : Platform
{
    private bool _open;
    private double _initialDpr;
    private Size _logical;
    private Size _pixel;
    private double _dpr = 1.0;
    private PlatformEvent[] _queue;
    private string _clipboard;
    private CursorShape _cursor = CursorShape.arrow;
    private string _title = "";
    private bool _fullscreen;
    private Size _minimumSize = Size(0, 0);
    private RedrawHandler _redrawHandler;
    private Size _maximumSize = Size(0, 0);
    private SystemTheme _systemTheme = SystemTheme.light;
    private string[][] _openDialogResults;
    private string[] _saveDialogResults;
    private string _lastOpenDialogTitle = "";
    private string _lastSaveDialogTitle = "";
    private bool _lastOpenAllowMultiple;
    private TitleBarStyle _titleBarStyle = TitleBarStyle.system;
    private TitleBarMetrics _titleBarMetrics;
    private DragAreaTest _dragAreaTest;
    private bool _resizable = true;
    private bool _minimized;
    private bool _maximized;

    /**
     * Creates a headless platform that opens with the given initial device
     * pixel ratio (used for both logical-to-physical conversion and
     * `devicePixelRatio`). Must be positive.
     */
    this(double initialDevicePixelRatio = 1.0)
    {
        assert(initialDevicePixelRatio > 0,
                "dovetail.platform: initialDevicePixelRatio must be positive");
        _initialDpr = initialDevicePixelRatio;
    }

    /// Opens a virtual window at `spec.width` x `spec.height` logical pixels.
    /// Throws {@link PlatformException} for non-positive dimensions.
    void open(WindowSpec spec = WindowSpec.init)
    {
        if (_open)
            return;
        if (!(spec.width > 0) || !(spec.height > 0))
            throw new PlatformException("headless window dimensions must be positive");
        _open = true;
        _logical = Size(spec.width, spec.height);
        _dpr = _initialDpr;
        _pixel = Size(spec.width * _dpr, spec.height * _dpr);
        _queue = null;
        _title = spec.title;
        _fullscreen = spec.fullscreen;
        _minimumSize = spec.minimumSize;
        _maximumSize = Size(spec.maxWidth, spec.maxHeight);
        _titleBarStyle = spec.titleBar;
        _resizable = spec.resizable;
    }

    /// Closes the virtual window and drops queued events. Idempotent.
    void close()
    {
        if (!_open)
            return;
        _open = false;
        _logical = Size.init;
        _pixel = Size.init;
        _dpr = 1.0;
        _queue = null;
        _clipboard = null;
        _cursor = CursorShape.arrow;
        _title = "";
        _fullscreen = false;
        _minimumSize = Size(0, 0);
        _maximumSize = Size(0, 0);
        _openDialogResults = null;
        _saveDialogResults = null;
        _titleBarStyle = TitleBarStyle.system;
        _titleBarMetrics = TitleBarMetrics.init;
        _dragAreaTest = null;
        _minimized = false;
        _maximized = false;
    }

    /// True while open.
    @property bool isOpen() const
    {
        return _open;
    }

    /// Logical window size, or zero when closed.
    @property Size logicalSize() const
    {
        return _logical;
    }

    /// Physical pixel size, or zero when closed.
    @property Size pixelSize() const
    {
        return _pixel;
    }

    /// Current device pixel ratio.
    @property double devicePixelRatio() const
    {
        return _dpr;
    }

    /// Removes and returns the next queued event. False when closed or empty.
    bool pollEvent(ref PlatformEvent event)
    {
        if (!_open || _queue.length == 0)
            return false;
        event = _queue[0];
        _queue = _queue[1 .. $];
        return true;
    }

    /// Never blocks: returns true when at least one event is queued. The
    /// timeout argument is accepted for interface compatibility and ignored.
    bool waitEvents(int timeoutMs)
    {
        cast(void) timeoutMs;
        return _open && _queue.length > 0;
    }

    /// In-memory clipboard contents, or null when empty or closed.
    string clipboardText()
    {
        return _open ? _clipboard : null;
    }

    /// Stores `text` as the clipboard contents. False when closed.
    bool setClipboardText(string text)
    {
        if (!_open)
            return false;
        _clipboard = text;
        return true;
    }

    /// Records the requested cursor shape while open.
    void setCursor(CursorShape shape)
    {
        if (_open)
            _cursor = shape;
    }

    /// Records the window title while open.
    void setWindowTitle(string title)
    {
        if (_open)
            _title = title;
    }

    /// Records fullscreen state while open.
    void setFullscreen(bool fullscreen)
    {
        if (_open)
            _fullscreen = fullscreen;
    }

    /// Updates the virtual window size and queues a `resized` event.
    void setWindowSize(Size size)
    {
        if (!_open || !(size.width > 0) || !(size.height > 0))
            return;
        _logical = size;
        _pixel = Size(size.width * _dpr, size.height * _dpr);
        PlatformEvent event;
        event.kind = PlatformEventKind.resized;
        event.logicalSize = _logical;
        event.pixelSize = _pixel;
        event.devicePixelRatio = _dpr;
        _queue ~= event;
    }

    /// Records the minimum window size constraint.
    void setWindowMinimumSize(Size size)
    {
        if (_open)
            _minimumSize = size;
    }

    /// Records the maximum window size constraint.
    void setWindowMaximumSize(Size size)
    {
        if (_open)
            _maximumSize = size;
    }

    /// Title bar style the window was opened with.
    TitleBarStyle titleBarStyle() const
    {
        return _titleBarStyle;
    }

    /// Metrics from {@link setTitleBarMetrics}; zero while fullscreen or when
    /// the style is not `overlay`.
    TitleBarMetrics titleBarMetrics()
    {
        return _titleBarStyle == TitleBarStyle.overlay && !_fullscreen
            ? _titleBarMetrics : TitleBarMetrics.init;
    }

    /// Records the handler used by {@link resizeLive}.
    void setRedrawHandler(RedrawHandler handler)
    {
        _redrawHandler = handler;
    }

    /// Test support: resizes like a user dragging the window edge, drawing at
    /// once instead of queueing a `resized` event.
    @trusted void resizeLive(Size logical)
    {
        resize(logical, _dpr);
        if (!_open || _redrawHandler is null)
            return;
        _queue = _queue[0 .. $ - 1];
        _redrawHandler();
    }

    /// Records the drag area test while open.
    void setDragAreaTest(DragAreaTest test)
    {
        if (_open)
            _dragAreaTest = test;
    }

    /// Records that the window was minimized.
    void minimizeWindow()
    {
        if (_open)
            _minimized = true;
    }

    /// Flips the recorded maximized state of a resizable window.
    void toggleMaximizeWindow()
    {
        if (_open && _resizable)
            _maximized = !_maximized;
    }

    /// Recorded maximized state.
    bool windowMaximized() const
    {
        return _maximized;
    }

    /// Test support: sets the metrics reported for `TitleBarStyle.overlay`.
    void setTitleBarMetrics(TitleBarMetrics metrics)
    {
        _titleBarMetrics = metrics;
    }

    /// Test support: whether a press at `position` would drag the window.
    @trusted bool dragsWindowAt(Vec2 position)
    {
        return _titleBarStyle != TitleBarStyle.system && _dragAreaTest !is null
            && _dragAreaTest(position);
    }

    /// Test support: whether the window was minimized.
    bool minimized() const
    {
        return _minimized;
    }

    /// Returns the simulated system appearance.
    SystemTheme systemTheme() const
    {
        return _systemTheme;
    }

    /// Always true, so headless frames show the final state of transitions.
    bool reducedMotion() const
    {
        return true;
    }

    /// Test support: sets the simulated system appearance.
    void setSystemTheme(SystemTheme theme)
    {
        _systemTheme = theme;
        PlatformEvent event;
        event.kind = PlatformEventKind.systemThemeChanged;
        event.systemTheme = theme;
        _queue ~= event;
    }

    /// Test support: queues a file-open dialog result for the next dialog.
    void queueOpenDialogResult(string[] paths)
    {
        _openDialogResults ~= paths.dup;
    }

    /// Test support: queues a save dialog path for the next dialog.
    void queueSaveDialogResult(string path)
    {
        _saveDialogResults ~= path;
    }

    /// Test support: path of the last SDL file drop event queued.
    string lastOpenDialogTitle() const
    {
        return _lastOpenDialogTitle;
    }

    /// Test support: title passed to the last save dialog.
    string lastSaveDialogTitle() const
    {
        return _lastSaveDialogTitle;
    }

    /// Test support: whether the last open dialog allowed multiple files.
    bool lastOpenDialogAllowMultiple() const
    {
        return _lastOpenAllowMultiple;
    }

    /// Resolves the next queued open-dialog result (or cancel) to `onResult`.
    @trusted void openFileDialog(string title, string defaultLocation,
            string[] extensions, bool allowMultiple, void delegate(string[]) onResult)
    {
        cast(void) defaultLocation;
        cast(void) extensions;
        _lastOpenDialogTitle = title;
        _lastOpenAllowMultiple = allowMultiple;
        string[] result;
        if (_openDialogResults.length > 0)
        {
            result = _openDialogResults[0];
            _openDialogResults = _openDialogResults[1 .. $];
        }
        if (onResult !is null)
            onResult(result);
    }

    /// Resolves the next queued save-dialog result (or cancel) to `onResult`.
    @trusted void saveFileDialog(string title, string defaultLocation,
            string[] extensions, void delegate(string) onResult)
    {
        cast(void) defaultLocation;
        cast(void) extensions;
        _lastSaveDialogTitle = title;
        string result = "";
        if (_saveDialogResults.length > 0)
        {
            result = _saveDialogResults[0];
            _saveDialogResults = _saveDialogResults[1 .. $];
        }
        if (onResult !is null)
            onResult(result);
    }

    /// Test support: window title last set while open.
    string windowTitle() const
    {
        return _title;
    }

    /// Test support: fullscreen state while open.
    bool fullscreen() const
    {
        return _fullscreen;
    }

    /// Test support: minimum window size constraint.
    Size minimumWindowSize() const
    {
        return _minimumSize;
    }

    /// Test support: maximum window size constraint.
    Size maximumWindowSize() const
    {
        return _maximumSize;
    }

    /// Test support: appends a translated event to the queue. Requires open.
    void pushEvent(PlatformEvent event)
    {
        assert(_open, "dovetail.platform: HeadlessPlatform.pushEvent requires an open platform");
        _queue ~= event;
    }

    /// Test support: true when events are queued.
    @property bool hasEvents() const
    {
        return _queue.length > 0;
    }

    /// Test support: cursor shape last passed to {@link setCursor}.
    @property CursorShape cursor() const
    {
        return _cursor;
    }

    /**
     * Test support: changes logical size and DPR, recomputes the physical size
     * (logical * DPR), and queues a `resized` event. Does nothing when closed.
     */
    void resize(Size logical, double devicePixelRatio)
    {
        if (!_open)
            return;
        assert(logical.width > 0 && logical.height > 0 && devicePixelRatio > 0,
                "dovetail.platform: resize dimensions and DPR must be positive");
        _logical = logical;
        _dpr = devicePixelRatio;
        _pixel = Size(logical.width * devicePixelRatio, logical.height * devicePixelRatio);
        PlatformEvent event;
        event.kind = PlatformEventKind.resized;
        event.logicalSize = _logical;
        event.pixelSize = _pixel;
        event.devicePixelRatio = _dpr;
        _queue ~= event;
    }
}

unittest
{
    // FrameScheduler: on-demand requests coalesce and continuous mode always renders.
    auto scheduler = new FrameScheduler();
    assert(!scheduler.framePending);
    assert(!scheduler.beginFrame());
    assert(scheduler.renderedFrames == 0);

    scheduler.requestFrame();
    scheduler.requestFrame();
    assert(scheduler.framePending);
    assert(scheduler.beginFrame());
    assert(!scheduler.framePending);
    assert(!scheduler.beginFrame(), "request coalescing consumes one frame");
    assert(scheduler.renderedFrames == 1);

    scheduler.setContinuous(true);
    assert(scheduler.continuous);
    assert(scheduler.framePending);
    assert(scheduler.beginFrame());
    assert(scheduler.beginFrame());
    assert(scheduler.beginFrame());
    assert(scheduler.renderedFrames == 4);

    // A request made while continuous stays pending after continuous ends.
    scheduler.requestFrame();
    scheduler.setContinuous(false);
    assert(scheduler.framePending);
    assert(scheduler.beginFrame());
    assert(!scheduler.beginFrame());
    assert(scheduler.renderedFrames == 5);
}

unittest
{
    import dovetail.events : FocusPhase, Key, KeyAction, Modifiers, PointerButton, PointerPhase;
    import dovetail.geometry : Vec2;

    // HeadlessPlatform before opening behaves as a closed window.
    auto platform = new HeadlessPlatform();
    PlatformEvent event;
    assert(!platform.isOpen);
    assert(platform.logicalSize == Size(0, 0));
    assert(platform.pixelSize == Size(0, 0));
    assert(platform.devicePixelRatio == 1.0);
    assert(!platform.pollEvent(event));
    assert(!platform.waitEvents(0));
    assert(platform.clipboardText is null);
    assert(!platform.setClipboardText("nope"));
    assert(!platform.hasEvents);
    assert(platform.cursor == CursorShape.arrow);
    platform.resize(Size(100, 100), 2.0); // no-op while closed
    platform.close(); // idempotent

    // Invalid dimensions are rejected and leave the platform closed.
    bool rejected;
    try
    {
        platform.open(WindowSpec("bad", 0, 100));
    }
    catch (PlatformException)
    {
        rejected = true;
    }
    assert(rejected);
    assert(!platform.isOpen);

    // Default DPR is 1.0; logical and physical sizes match.
    platform.open(WindowSpec("test", 320, 200));
    assert(platform.isOpen);
    assert(platform.logicalSize == Size(320, 200));
    assert(platform.pixelSize == Size(320, 200));
    assert(platform.devicePixelRatio == 1.0);
    platform.open(WindowSpec("ignored", 999, 999));
    assert(platform.logicalSize == Size(320, 200), "re-opening is a no-op");

    // Clipboard and cursor state.
    assert(platform.clipboardText is null);
    assert(platform.setClipboardText("hello"));
    assert(platform.clipboardText == "hello");
    assert(platform.setClipboardText("world"));
    assert(platform.clipboardText == "world");
    platform.setCursor(CursorShape.text);
    assert(platform.cursor == CursorShape.text);

    // Injected events are delivered in order.
    PlatformEvent pointer;
    pointer.kind = PlatformEventKind.pointer;
    pointer.pointer = PointerEvent(Vec2(12.5, 30.25), Vec2(1, -2),
            PointerButton.left, PointerPhase.down, Modifiers.init, 2);
    PlatformEvent focus;
    focus.kind = PlatformEventKind.focus;
    focus.focus = FocusEvent(FocusPhase.lost);
    PlatformEvent keyEvent;
    keyEvent.kind = PlatformEventKind.key;
    keyEvent.key = KeyEvent(Key.escape, KeyAction.press, Modifiers.init);

    platform.pushEvent(pointer);
    platform.pushEvent(focus);
    platform.pushEvent(keyEvent);
    assert(platform.hasEvents);
    assert(platform.waitEvents(0));
    assert(platform.waitEvents(-1), "headless wait does not block");

    PlatformEvent got;
    assert(platform.pollEvent(got));
    assert(got.kind == PlatformEventKind.pointer);
    assert(got.pointer.position == Vec2(12.5, 30.25));
    assert(got.pointer.delta == Vec2(1, -2));
    assert(got.pointer.button == PointerButton.left);
    assert(got.pointer.phase == PointerPhase.down);
    assert(got.pointer.clickCount == 2);

    assert(platform.pollEvent(got));
    assert(got.kind == PlatformEventKind.focus);
    assert(got.focus.phase == FocusPhase.lost);

    assert(platform.pollEvent(got));
    assert(got.kind == PlatformEventKind.key);
    assert(got.key.key == Key.escape);

    assert(!platform.pollEvent(got));
    assert(!platform.hasEvents);
    assert(!platform.waitEvents(10));

    // Resize updates metrics and enqueues a translated resized event.
    platform.resize(Size(640, 400), 2.0);
    assert(platform.logicalSize == Size(640, 400));
    assert(platform.pixelSize == Size(1280, 800));
    assert(platform.devicePixelRatio == 2.0);
    assert(platform.pollEvent(got));
    assert(got.kind == PlatformEventKind.resized);
    assert(got.logicalSize == Size(640, 400));
    assert(got.pixelSize == Size(1280, 800));
    assert(got.devicePixelRatio == 2.0);

    platform.resize(Size(500, 300), 1.5);
    assert(platform.pixelSize == Size(750, 450));
    assert(platform.pollEvent(got));
    assert(got.devicePixelRatio == 1.5);

    // Closing drops queued events and resets state; the platform can reopen.
    platform.pushEvent(pointer);
    platform.close();
    assert(!platform.isOpen);
    assert(!platform.pollEvent(got));
    assert(platform.clipboardText is null);
    assert(platform.cursor == CursorShape.arrow);
    assert(platform.logicalSize == Size(0, 0));

    platform.open(WindowSpec("reopen", 100, 50));
    assert(platform.isOpen);
    assert(platform.logicalSize == Size(100, 50));
    assert(!platform.hasEvents);
    platform.close();
}

unittest
{
    // Initial device pixel ratio scales the window's physical size.
    auto platform = new HeadlessPlatform(2.0);
    platform.open(WindowSpec("hidpi", 400, 300));
    assert(platform.logicalSize == Size(400, 300));
    assert(platform.pixelSize == Size(800, 600));
    assert(platform.devicePixelRatio == 2.0);
    platform.resize(Size(400, 300), 1.0);
    assert(platform.pixelSize == Size(400, 300));
    assert(platform.devicePixelRatio == 1.0);
    platform.close();
    platform.open(WindowSpec("again", 10, 20));
    assert(platform.devicePixelRatio == 2.0, "reopen restores the initial DPR");
    assert(platform.pixelSize == Size(20, 40));
    platform.close();
}

unittest
{
    // HeadlessPlatform: window controls, dialogs, system theme, drop events.
    auto platform = new HeadlessPlatform();
    platform.open(WindowSpec("T", 320, 200, true, true, false, 120, 90, 800, 600, true));
    assert(platform.windowTitle == "T" && platform.fullscreen);
    platform.setWindowTitle("Renamed");
    assert(platform.windowTitle == "Renamed");
    platform.setFullscreen(false);
    assert(!platform.fullscreen);
    platform.setWindowMinimumSize(Size(100, 80));
    platform.setWindowMaximumSize(Size(900, 700));
    assert(platform.minimumWindowSize == Size(100, 80));
    assert(platform.maximumWindowSize == Size(900, 700));
    platform.setWindowSize(Size(400, 240));
    assert(platform.logicalSize == Size(400, 240));
    PlatformEvent event;
    assert(platform.pollEvent(event) && event.kind == PlatformEventKind.resized);
    platform.setSystemTheme(SystemTheme.dark);
    assert(platform.systemTheme == SystemTheme.dark);
    assert(platform.pollEvent(event) && event.kind == PlatformEventKind.systemThemeChanged
            && event.systemTheme == SystemTheme.dark);
    platform.openFileDialog("Open", "", ["png"], true, (string[] paths) {});
    assert(platform.lastOpenDialogTitle == "Open");
    assert(platform.lastOpenDialogAllowMultiple);
    platform.queueOpenDialogResult(["/a", "/b"]);
    string[] opened;
    platform.openFileDialog("Open", "", ["png"], true, (string[] paths) {
        opened = paths;
    });
    assert(opened == ["/a", "/b"]);
    platform.queueSaveDialogResult("/out.txt");
    string saved;
    platform.saveFileDialog("Save", "", [], (string path) { saved = path; });
    assert(saved == "/out.txt" && platform.lastSaveDialogTitle == "Save");
    platform.close();
    platform.setWindowTitle("ignored");
    platform.setFullscreen(true);
    platform.setWindowSize(Size(10, 10));
    platform.setWindowMinimumSize(Size(1, 1));
    platform.setWindowMaximumSize(Size(2, 2));
    platform.openFileDialog("Open", "", [], false, (string[] paths) {
        opened = paths;
    });
    assert(opened.length == 0);
    platform.saveFileDialog("Save", "", [], (string path) { saved = path; });
    assert(saved.length == 0);
}

unittest
{
    // Windows have a minimum size, but it never enlarges the requested window.
    WindowSpec spec;
    assert(spec.minimumSize == Size(320, 240));
    spec.width = 100;
    spec.maxHeight = 200;
    assert(spec.minimumSize == Size(100, 200));
    spec.minWidth = spec.minHeight = 0;
    assert(spec.minimumSize == Size(0, 0));

    // A live resize draws at once and is not reported again.
    auto platform = new HeadlessPlatform();
    platform.open();
    platform.resizeLive(Size(500, 400));
    PlatformEvent event;
    assert(platform.pollEvent(event) && event.kind == PlatformEventKind.resized);
    Size drawn;
    platform.setRedrawHandler(() { drawn = platform.logicalSize; });
    platform.resizeLive(Size(600, 300));
    assert(drawn == Size(600, 300) && !platform.pollEvent(event));
    platform.close();
    drawn = Size.init;
    platform.resizeLive(Size(700, 300));
    assert(drawn == Size.init);
}
