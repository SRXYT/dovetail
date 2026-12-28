/**
 * Headless tests for custom window title bars.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.titlebar_tests;

version (unittest)
{
    import dovetail;
    import dovetail.internal.testing.scenes : testTheme;
    import dovetail.render.cairo : CairoRenderer;

    private WindowSpec specWith(TitleBarStyle style, bool resizable = true)
    {
        WindowSpec spec;
        spec.width = 400;
        spec.height = 300;
        spec.titleBar = style;
        spec.resizable = resizable;
        return spec;
    }

    /// Window-sized app hosted on a headless platform.
    private struct Window
    {
        HeadlessPlatform platform;
        CairoRenderer renderer;
        App app;

        this(TitleBarStyle style, Widget root, bool resizable = true)
        {
            platform = new HeadlessPlatform();
            platform.open(specWith(style, resizable));
            platform.setTitleBarMetrics(TitleBarMetrics(28, 78));
            renderer = new CairoRenderer();
            app = new App(root, testTheme(), platform, renderer);
            app.runtime.pump();
        }

        void press(Vec2 position)
        {
            PointerEvent ev;
            ev.position = position;
            ev.button = PointerButton.left;
            ev.phase = PointerPhase.down;
            app.runtime.dispatchPointer(ev);
            ev.phase = PointerPhase.up;
            app.runtime.dispatchPointer(ev);
            app.runtime.pump();
        }

        void close()
        {
            app.runtime.dispose();
            renderer.close();
            platform.close();
        }
    }

    private Element find(Element element, bool delegate(Element) match)
    {
        if (match(element))
            return element;
        foreach (child; element.directChildren())
        {
            auto hit = find(child, match);
            if (hit !is null)
                return hit;
        }
        return null;
    }

    private Vec2 centerOf(Element element)
    {
        const b = element.bounds;
        return Vec2(b.x + b.width / 2, b.y + b.height / 2);
    }

    private Widget frame(Widget barContent, double height = 0)
    {
        return new Column([
            new TitleBar(barContent, height, Insets(8, 0, 8, 0), Color.white),
            new Expanded(new SizedBox(0, 0))
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max);
    }
}

unittest
{
    // The background drags; interactive content, disabled or not, behaves.
    int clicks;
    auto window = Window(TitleBarStyle.overlay, frame(new Row([
        new Button("Go", () { clicks++; }, ButtonStyle.primary, "go"),
        new Label("Title")
    ]), 40));
    scope (exit)
        window.close();
    auto root = window.app.runtime.root;
    auto button = find(root, (Element e) => e.widget.key == "go");
    auto label = find(root, (Element e) => cast(Label) e.widget !is null);
    assert(!window.platform.dragsWindowAt(centerOf(button)));
    assert(window.platform.dragsWindowAt(centerOf(label)));
    assert(window.platform.dragsWindowAt(Vec2(390, 20)));
    assert(!window.platform.dragsWindowAt(Vec2(200, 200)), "content below does not drag");
    window.press(centerOf(button));
    assert(clicks == 1);

    // Overlays above the bar block dragging.
    auto menu = window.app.runtime.showOverlay(new SizedBox(50, 50));
    window.app.runtime.pump();
    assert(!window.platform.dragsWindowAt(Vec2(390, 20)));
    menu.close();
    assert(window.platform.dragsWindowAt(Vec2(390, 20)));
}

unittest
{
    // The bar leaves room for native buttons only while they are shown.
    auto window = Window(TitleBarStyle.overlay, frame(new Label("Title")));
    scope (exit)
        window.close();
    auto runtime = window.app.runtime;
    auto bar = find(runtime.root, (Element e) => cast(TitleBar) e.widget !is null);
    auto label = find(runtime.root, (Element e) => cast(Label) e.widget !is null);
    assert(bar.bounds == Rect(0, 0, 400, 28), "auto height follows the native title bar");
    assert(label.bounds.x == 86);

    runtime.setWindowFullscreen(true);
    runtime.markNeedsPump();
    runtime.pump();
    assert(label.bounds.x == 8);
    assert(bar.bounds.height == 32);
}

unittest
{
    // A standard window keeps native behavior with the same widget tree.
    auto window = Window(TitleBarStyle.system, frame(new Row([
        new Label("Title"), new WindowControls()
    ])));
    scope (exit)
        window.close();
    assert(!window.platform.dragsWindowAt(Vec2(390, 10)));
    assert(find(window.app.runtime.root, (Element e) => e.canFocus) is null);
    assert(window.app.runtime.titleBarMetrics() == TitleBarMetrics.init);
}

unittest
{
    // Window buttons work by pointer and keyboard, and closing can be refused.
    auto window = Window(TitleBarStyle.none, frame(new WindowControls()));
    scope (exit)
        window.close();
    auto runtime = window.app.runtime;
    Element button(string label) => find(runtime.root,
            (Element e) => e.semanticLabel == label && e.canFocus);

    window.press(centerOf(button("Minimize window")));
    assert(window.platform.minimized);

    assert(!window.platform.dragsWindowAt(centerOf(button("Maximize window"))));
    window.press(centerOf(button("Maximize window")));
    assert(runtime.windowMaximized);
    // The restore icon is one outline and two extra edges.
    size_t edges;
    const icon = button("Restore window").bounds;
    foreach (ref command; runtime.displayList.commands)
        if (command.kind == CommandKind.fillRect
                && icon.contains(Vec2(command.rect.centerX, command.rect.centerY)))
            edges++;
    assert(edges == 2);
    runtime.focus.requestFocus(button("Restore window"));
    runtime.dispatchKey(KeyEvent(Key.enter, KeyAction.press));
    runtime.dispatchKey(KeyEvent(Key.enter, KeyAction.repeat));
    assert(!runtime.windowMaximized);

    // Releasing outside, or cancelling, does nothing.
    PointerEvent ev;
    ev.button = PointerButton.left;
    ev.position = centerOf(button("Close window"));
    ev.phase = PointerPhase.down;
    runtime.dispatchPointer(ev);
    ev.position = Vec2(200, 200);
    ev.phase = PointerPhase.up;
    runtime.dispatchPointer(ev);
    assert(!runtime.closeRequested);
    ev.position = centerOf(button("Close window"));
    ev.phase = PointerPhase.down;
    runtime.dispatchPointer(ev);
    ev.phase = PointerPhase.cancel;
    runtime.dispatchPointer(ev);
    assert(!runtime.closeRequested);

    runtime.onCloseRequest = () => false;
    window.press(centerOf(button("Close window")));
    assert(!runtime.closeRequested);
    runtime.onCloseRequest = null;
    window.press(centerOf(button("Close window")));
    assert(runtime.closeRequested);
}

unittest
{
    // Fixed-size windows do not maximize, and closing resets the state.
    auto platform = new HeadlessPlatform();
    platform.open(specWith(TitleBarStyle.none, false));
    platform.toggleMaximizeWindow();
    assert(!platform.windowMaximized);
    assert(platform.titleBarStyle == TitleBarStyle.none);
    platform.close();
    assert(platform.titleBarStyle == TitleBarStyle.system);
    platform.minimizeWindow();
    assert(!platform.minimized);

    // Without a platform the runtime falls back to a standard window.
    auto runtime = new UiRuntime(new TitleBar(new Label("x")), testTheme(), Size(100, 100));
    scope (exit)
        runtime.dispose();
    runtime.minimizeWindow();
    runtime.toggleMaximizeWindow();
    assert(!runtime.windowMaximized);
    assert(runtime.titleBarStyle == TitleBarStyle.system);
}
