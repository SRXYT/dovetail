/**
 * Application host: runs a Dovetail widget tree on an open platform with a
 * renderer backend, translating platform events into runtime events and
 * presenting frames on demand.
 *
 * `App` is platform/renderer agnostic (inject any `Platform` + `Renderer`);
 * `runApp` is the convenience entry point that opens an SDL3 window, selects
 * a renderer backend from `RendererRegistry` (default `"cairo"`), and runs
 * until the user quits.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.app;

import core.time : Duration, MonoTime, msecs;
import dovetail.events : FocusPhase;
import dovetail.platform : CursorShape, Platform, PlatformEvent, PlatformEventKind, WindowSpec;
import dovetail.platform.sdl : SdlPlatform;
import dovetail.render.cairo : CairoRenderer;
import dovetail.render.renderer : LiveResizeRenderer, Renderer;
import dovetail.theme : Theme;
import dovetail.ui : UiRuntime, Widget;
import std.algorithm : sort;
import std.format : format;

version (DovetailWgpu) import dovetail.render.gpu : GpuRenderer;

/// Factory for a named renderer backend (experimental registration API).
alias RendererFactory = Renderer delegate(SdlPlatform platform, bool vsync);

/**
 * Experimental registry of named renderer backends used by {@link runApp}.
 *
 * Backends implement {@link dovetail.render.renderer.Renderer}; register a
 * factory before calling `runApp(..., rendererName)` or construct an
 * {@link App} directly with any platform and renderer. `"cairo"` is
 * registered by default, and `"wgpu"` in the DUB configuration `wgpu`.
 */
final class RendererRegistry
{
    private static RendererFactory[string] _factories;

    static this()
    {
        register("cairo", (SdlPlatform platform, bool vsync) => new CairoRenderer(platform, vsync));
        version (DovetailWgpu)
            register("wgpu", (SdlPlatform platform, bool vsync) => new GpuRenderer(platform, vsync));
    }

    /// Registers or replaces the factory for `name`. Both must be valid.
    static void register(string name, RendererFactory factory)
    {
        assert(name.length > 0, "dovetail.app: renderer backend name must not be empty");
        assert(factory !is null, "dovetail.app: renderer factory must not be null");
        _factories[name] = factory;
    }

    /// Creates the backend registered under `name`. Throws `Exception` when
    /// no backend with that name is registered.
    static Renderer create(string name, SdlPlatform platform, bool vsync = true)
    {
        auto factory = name in _factories;
        if (factory is null)
        {
            if (name == "wgpu")
                throw new Exception(
                        "the wgpu renderer is not built in; add "
                        ~ `"subConfigurations": { "dovetail": "wgpu" } to dub.json`);
            throw new Exception(format("unknown renderer backend '%s'", name));
        }
        return (*factory)(platform, vsync);
    }

    /// Sorted names of currently registered backends.
    static string[] backends()
    {
        auto names = _factories.keys;
        sort(names);
        return names;
    }
}

/**
 * Event loop and runtime host for a widget tree.
 *
 * Binds a `UiRuntime` to an already-open platform and a renderer. Rendering is
 * on demand: frames are presented only when the runtime needs a pump
 * (reactive state changed, input/focus/scroll handled, or the window
 * resized); otherwise the loop waits for platform events.
 */
final class App
{
    /// The UI runtime hosting the widget tree.
    UiRuntime runtime;
    private Platform _platform;
    private Renderer _renderer;
    private CursorShape _lastCursor = CursorShape.arrow;
    // Shortest time between two frames of the same size during a resize.
    package(dovetail) Duration liveFrameInterval = 8.msecs;
    // When animations last advanced, and when a frame was last presented.
    private MonoTime _lastTick;
    private MonoTime _lastFrame;
    private int _frames;
    // Whether the GPU could not present the last frame.
    private bool _frameSkipped;

    /// Creates an app for an already-open `platform` and `renderer`.
    this(Widget root, Theme theme, Platform platform, Renderer renderer, bool debugOverlay = false)
    {
        assert(root !is null, "dovetail.app: App requires a root widget");
        assert(platform !is null && platform.isOpen, "dovetail.app: App requires an open platform");
        assert(renderer !is null, "dovetail.app: App requires a renderer");
        _platform = platform;
        _renderer = renderer;
        runtime = new UiRuntime(root, theme, platform.logicalSize(), platform);
        runtime.renderer = renderer;
        runtime.setClipboardBackend(() => _platform.clipboardText(), (string text) {
            _platform.setClipboardText(text);
        });
        platform.setDragAreaTest(&runtime.isWindowDragArea);
        platform.setRedrawHandler(&redraw);
        _lastTick = MonoTime.currTime;
        if (debugOverlay)
            runtime.setDebugOverlay(true);
    }

    /// Draws at the current window size while the user is resizing it.
    private void redraw()
    {
        // One size change arrives as several events. Only the first needs a
        // frame; animations continue with the next one.
        if (_platform.logicalSize == runtime.viewportSize
                && MonoTime.currTime - _lastFrame < liveFrameInterval)
            return;
        runtime.setViewportSize(_platform.logicalSize);
        drawFrame(true);
    }

    /// Advances animations and presents a frame when something changed. Returns
    /// false when there was nothing to draw. `resizing` is true for frames drawn
    /// from inside a live resize.
    private bool drawFrame(bool resizing = false)
    {
        if (runtime.cursorShape != _lastCursor)
        {
            _lastCursor = runtime.cursorShape;
            _platform.setCursor(_lastCursor);
        }
        const auto now = MonoTime.currTime;
        const double dt = (now - _lastTick).total!"nsecs" / 1_000_000_000.0;
        _lastTick = now;
        if (runtime.animationsActive())
            runtime.advanceAnimations(dt);
        if (!runtime.needsPump)
            return false;
        runtime.pump();
        if (auto live = cast(LiveResizeRenderer) _renderer)
            live.setLiveResize(resizing);
        _renderer.beginFrame(_platform.pixelSize, _platform.devicePixelRatio);
        _renderer.draw(runtime.displayList);
        _renderer.endFrame();
        _frames++;
        _lastFrame = MonoTime.currTime;
        version (DovetailWgpu)
        {
            auto gpu = cast(GpuRenderer) _renderer;
            _frameSkipped = gpu !is null && gpu.frameSkipped;
        }
        // Surface not yet drawable or occluded: retry shortly.
        if (_frameSkipped)
            runtime.markNeedsPump();
        return true;
    }

    /**
     * Runs the event loop until a quit event arrives. Returns the number of
     * frames presented. Does not close the platform or renderer; callers own
     * their lifetimes (see `runApp`).
     */
    int run()
    {
        _frames = 0;
        bool running = true;
        _lastTick = MonoTime.currTime;
        while (running)
        {
            PlatformEvent event;
            while (_platform.pollEvent(event))
            {
                final switch (event.kind)
                {
                case PlatformEventKind.quit:
                    if (runtime.requestClose())
                        running = false;
                    break;
                case PlatformEventKind.resized:
                    runtime.setViewportSize(event.logicalSize);
                    break;
                case PlatformEventKind.pointer:
                    runtime.dispatchPointer(event.pointer);
                    break;
                case PlatformEventKind.wheel:
                    runtime.dispatchWheel(event.wheel);
                    break;
                case PlatformEventKind.key:
                    runtime.dispatchKey(event.key);
                    break;
                case PlatformEventKind.textInput:
                    runtime.dispatchTextInput(event.textInput.text);
                    break;
                case PlatformEventKind.textEditing:
                    runtime.dispatchTextEditing(event.textEditing.text,
                            event.textEditing.start, event.textEditing.length);
                    break;
                case PlatformEventKind.focus:
                    runtime.dispatchWindowFocus(event.focus.phase == FocusPhase.gained);
                    break;
                case PlatformEventKind.fileDrop:
                    runtime.dispatchFileDrop(event.drop.path);
                    break;
                case PlatformEventKind.systemThemeChanged:
                    runtime.dispatchSystemTheme(event.systemTheme);
                    break;
                }
                if (runtime.closeRequested)
                    running = false;
                if (!running)
                    break;
            }
            if (!running || runtime.closeRequested)
                break;
            if (!drawFrame() || _frameSkipped)
                _platform.waitEvents(16);
        }
        return _frames;
    }
}

/**
 * Convenience entry point: opens an SDL3 window described by `window`, selects
 * the renderer backend named `rendererName` from {@link RendererRegistry},
 * runs `root` with `theme` until quit, and returns the number of frames
 * presented. Cleans up the renderer and platform before returning.
 */
int runApp(Widget root, Theme theme, WindowSpec window = WindowSpec.init,
        string rendererName = "cairo", bool vsync = true, bool debugOverlay = false)
{
    auto platform = new SdlPlatform();
    if (rendererName == "wgpu")
        window.metal = true;
    platform.open(window);
    scope (exit)
        platform.close();
    auto renderer = RendererRegistry.create(rendererName, platform, vsync);
    scope (exit)
        renderer.close();
    auto app = new App(root, theme, platform, renderer, debugOverlay);
    // The renderer closes before the platform.
    scope (exit)
        platform.setRedrawHandler(null);
    return app.run();
}
