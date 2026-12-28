/**
 * Testing toolkit for Dovetail applications and custom widgets.
 *
 * `WidgetTester` hosts a widget tree in an offscreen `UiRuntime` backed by the
 * Cairo reference renderer. Tests pump widget trees, inject synthetic
 * pointer/key/text/wheel events, query elements and bounds, inspect focus and
 * reactive rebuilds, and compare frames against golden PNGs — all headlessly
 * without a display server.
 *
 * Example:
 * ```d
 * auto tester = WidgetTester(Theme.dark(font), Size(400, 300));
 * tester.pumpWidget(new CounterApp());
 * tester.tapWidget((Widget w) => w is Button && (cast(Button) w).label == "+");
 * tester.pump();
 * ```
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.testing;

import dovetail.events : Key, KeyAction, KeyEvent, Modifiers, PointerButton,
    PointerEvent, PointerPhase, WheelEvent;
import dovetail.geometry : Rect, Size, Vec2;
import dovetail.internal.testing.golden : goldExpect = expectGolden;
import dovetail.render.cairo : CairoRenderer;
import dovetail.theme : Theme;
import dovetail.ui : Element, UiException, UiRuntime, Widget;

/**
 * Headless test harness for Dovetail widget trees.
 *
 * Construct with a theme and viewport, call {@link pumpWidget} to mount the
 * root, then use the event helpers and {@link pump} to drive the UI. The
 * tester owns an offscreen Cairo renderer; `close` (or leaving its scope)
 * releases resources.
 */
struct WidgetTester
{
    private Theme _theme;
    private Size _viewport;
    private double _dpr;
    private UiRuntime _runtime;
    private CairoRenderer _renderer;
    private bool _closed;

    /// Creates a tester with an offscreen renderer for `theme`, `viewport`
    /// logical pixels, and `devicePixelRatio` physical pixels per logical.
    this(Theme theme, Size viewport = Size(800, 600), double devicePixelRatio = 1.0)
    {
        assert(viewport.width > 0 && viewport.height > 0,
                "dovetail.testing: viewport must be positive");
        assert(devicePixelRatio > 0, "dovetail.testing: DPR must be positive");
        _theme = theme;
        _viewport = viewport;
        _dpr = devicePixelRatio;
        _renderer = new CairoRenderer();
        _closed = false;
    }

    @disable this(this);

    ~this()
    {
        close();
    }

    /// Releases the runtime and renderer. Idempotent.
    void close()
    {
        if (_closed)
            return;
        _closed = true;
        if (_runtime !is null)
        {
            _runtime.dispose();
            _runtime = null;
        }
        if (_renderer !is null)
        {
            _renderer.close();
            _renderer = null;
        }
    }

    /// Active theme.
    @property Theme theme()
    {
        return _theme;
    }

    /// Logical viewport size.
    @property Size viewportSize() const
    {
        return _viewport;
    }

    /// Underlying UI runtime. Requires `pumpWidget` to have been called.
    @property UiRuntime runtime()
    {
        ensureMounted();
        return _runtime;
    }

    /// Root element. Requires `pumpWidget` to have been called.
    @property Element root()
    {
        ensureMounted();
        return _runtime.root;
    }

    /// True when a runtime is currently mounted.
    @property bool mounted() const
    {
        return _runtime !is null;
    }

    /**
     * Mounts `root` (replacing any previous tree) and pumps one frame.
     */
    void pumpWidget(Widget root)
    {
        assert(root !is null, "dovetail.testing: pumpWidget requires a root widget");
        if (_runtime !is null)
            _runtime.dispose();
        _runtime = new UiRuntime(root, _theme, _viewport);
        _runtime.renderer = _renderer;
        pump();
    }

    /// Flushes dirty components, relayouts, repaints, and renders a frame.
    /// When `elapsedSeconds` is positive, running animations are advanced by
    /// that amount before the frame is built.
    void pump(double elapsedSeconds = 0)
    {
        ensureMounted();
        if (elapsedSeconds > 0)
            _runtime.advanceAnimations(elapsedSeconds);
        _runtime.pump();
        _renderer.beginFrame(Size(_viewport.width * _dpr, _viewport.height * _dpr), _dpr);
        _renderer.draw(_runtime.displayList);
        _renderer.endFrame();
    }

    /// Changes the logical viewport size; the next pump relayouts.
    void resize(Size logicalSize)
    {
        assert(logicalSize.width > 0 && logicalSize.height > 0,
                "dovetail.testing: viewport must be positive");
        _viewport = logicalSize;
        if (_runtime !is null)
            _runtime.setViewportSize(logicalSize);
    }

    /// Returns the first element (pre-order) whose widget matches `predicate`,
    /// or null when none matches.
    Element findElement(bool delegate(Widget) predicate)
    {
        ensureMounted();
        if (predicate is null)
            return null;
        Element[] list;
        collectAllElements(list);
        foreach (element; list)
        {
            if (predicate(element.widget))
                return element;
        }
        return null;
    }

    /// Returns all elements (pre-order) whose widget matches `predicate`.
    Element[] findAll(bool delegate(Widget) predicate)
    {
        ensureMounted();
        Element[] result;
        if (predicate is null)
            return result;
        Element[] list;
        collectAllElements(list);
        foreach (element; list)
            if (predicate(element.widget))
                result ~= element;
        return result;
    }

    /// Like {@link findElement} but throws {@link UiException} when missing.
    Element requireElement(bool delegate(Widget) predicate)
    {
        auto element = findElement(predicate);
        if (element is null)
            throw new UiException("WidgetTester: no widget matched the predicate");
        return element;
    }

    /// Arranged logical bounds of the first matching widget.
    Rect boundsOf(bool delegate(Widget) predicate)
    {
        return requireElement(predicate).bounds;
    }

    /// Currently focused widget, or null when nothing is focused.
    Widget focusedWidget()
    {
        ensureMounted();
        auto focused = _runtime.focus.focused;
        return focused is null ? null : focused.widget;
    }

    /// Synthesizes a pointer press at `position`.
    void pointerDown(Vec2 position, PointerButton button = PointerButton.left,
            int clickCount = 1, Modifiers modifiers = Modifiers.init)
    {
        ensureMounted();
        PointerEvent ev;
        ev.position = position;
        ev.phase = PointerPhase.down;
        ev.button = button;
        ev.clickCount = clickCount;
        ev.modifiers = modifiers;
        _runtime.dispatchPointer(ev);
    }

    /// Synthesizes a pointer movement to `position`.
    void pointerMove(Vec2 position, Vec2 delta = Vec2(0, 0))
    {
        ensureMounted();
        PointerEvent ev;
        ev.position = position;
        ev.delta = delta;
        ev.phase = PointerPhase.move;
        _runtime.dispatchPointer(ev);
    }

    /// Synthesizes a pointer release at `position`.
    void pointerUp(Vec2 position, PointerButton button = PointerButton.left)
    {
        ensureMounted();
        PointerEvent ev;
        ev.position = position;
        ev.phase = PointerPhase.up;
        ev.button = button;
        ev.clickCount = 1;
        _runtime.dispatchPointer(ev);
    }

    /// Synthesizes a press + release at `position`.
    void tap(Vec2 position)
    {
        pointerDown(position);
        pointerUp(position);
    }

    /// Taps the center of the first widget matching `predicate`.
    void tapWidget(bool delegate(Widget) predicate)
    {
        const rect = boundsOf(predicate);
        tap(Vec2(rect.x + rect.width / 2, rect.y + rect.height / 2));
    }

    /// Synthesizes a wheel event at `position` with logical-pixel `delta`.
    void wheel(Vec2 position, Vec2 delta)
    {
        ensureMounted();
        WheelEvent ev;
        ev.position = position;
        ev.delta = delta;
        _runtime.dispatchWheel(ev);
    }

    /// Synthesizes a key press.
    void keyDown(Key key, Modifiers modifiers = Modifiers.init)
    {
        ensureMounted();
        KeyEvent ev;
        ev.key = key;
        ev.action = KeyAction.press;
        ev.modifiers = modifiers;
        _runtime.dispatchKey(ev);
    }

    /// Synthesizes a key release.
    void keyUp(Key key, Modifiers modifiers = Modifiers.init)
    {
        ensureMounted();
        KeyEvent ev;
        ev.key = key;
        ev.action = KeyAction.release;
        ev.modifiers = modifiers;
        _runtime.dispatchKey(ev);
    }

    /// Synthesizes a full key press + release.
    void pressKey(Key key, Modifiers modifiers = Modifiers.init)
    {
        keyDown(key, modifiers);
        keyUp(key, modifiers);
    }

    /// Synthesizes an IME composition update to the focused widget.
    void editText(string text, int start = 0, int length = 0)
    {
        ensureMounted();
        _runtime.dispatchTextEditing(text, start, length);
    }

    /// Synthesizes committed UTF-8 text input to the focused widget.
    void typeText(string text)
    {
        ensureMounted();
        _runtime.dispatchTextInput(text);
    }

    /**
     * Compares the last pumped frame against `tests/golden/<name>.png` (or
     * updates it when `DOVETAIL_UPDATE_GOLDENS` is set; see
     * `scripts/update-goldens.sh`).
     */
    void expectGolden(string name)
    {
        assert(_renderer !is null, "WidgetTester is closed");
        goldExpect(name, _renderer);
    }

    /// Current rendered pixel buffer (Cairo ARGB32 bytes).
    const(ubyte)[] framePixels()
    {
        assert(_renderer !is null, "WidgetTester is closed");
        return _renderer.framePixels();
    }

    /// Physical pixel size of the last rendered frame.
    Size framePixelSize()
    {
        assert(_renderer !is null, "WidgetTester is closed");
        return _renderer.framePixelSize();
    }

    private void ensureMounted()
    {
        if (_closed)
            throw new UiException("WidgetTester has been closed");
        if (_runtime is null)
            throw new UiException("WidgetTester.pumpWidget must be called before use");
    }

    private void collectElements(Element element, ref Element[] list)
    {
        if (element is null)
            return;
        list ~= element;
        auto children = element.directChildren();
        if (children !is null)
        {
            foreach (child; children)
                collectElements(child, list);
        }
    }

    private void collectAllElements(ref Element[] list)
    {
        collectElements(_runtime.root, list);
        foreach (handle; _runtime.openOverlays())
        {
            if (handle.contentElement() !is null)
                collectElements(handle.contentElement(), list);
        }
    }
}
