/**
 * Regression tests for runtime, focus, overlay and text-field bugs, and tests
 * for persistent component state.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.regression_tests;

version (unittest)
{
    import dovetail;
    import dovetail.internal.testing.scenes : testTheme;
    import dovetail.render.cairo : CairoRenderer;
    import dovetail.testing : WidgetTester;
    import core.time : Duration, hours;
    import std.algorithm : canFind;
    import std.conv : to;
    import std.format : format;

    /// Component whose `build` is supplied by the test.
    private final class Host : Component
    {
        Widget delegate() builder;

        this(Widget delegate() builder)
        {
            this.builder = builder;
        }

        override Widget build(BuildContext context)
        {
            cast(void) context;
            return builder();
        }
    }

    /// Leaf that changes a signal the first time it is arranged.
    private final class ArrangeSetter : CustomWidget
    {
        Signal!int target;

        this(Signal!int target)
        {
            this.target = target;
        }

        override Size measure(Constraints constraints, Theme theme)
        {
            return constraints.constrain(Size(10, 10));
        }

        override void arrange(Rect bounds, Theme theme)
        {
            target.value = 1;
        }

        override void paint(ref DisplayList list, Rect bounds, Theme theme)
        {
        }
    }

    private bool isField(Widget widget)
    {
        return cast(TextField) widget !is null;
    }

    private bool hasLabel(ref WidgetTester tester, string text)
    {
        return tester.findElement((Widget w) => cast(Label) w !is null
                && (cast(Label) w).text == text) !is null;
    }

    private Modifiers ctrl()
    {
        Modifiers modifiers;
        modifiers.ctrl = true;
        return modifiers;
    }
}

unittest
{
    // A failed build is retried, and other queued components still rebuild.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto state = new Signal!int(0);
    tester.pumpWidget(new Column([
        cast(Widget) new Host(() {
            if (state.value == 1)
                throw new Exception("build failed");
            return cast(Widget) new Label("a" ~ state.value.to!string);
        }), new Host(() => cast(Widget) new Label("b" ~ state.value.to!string)),
    ]));

    state.value = 1;
    bool caught;
    try
        tester.pump();
    catch (Exception e)
        caught = e.msg == "build failed";
    assert(caught);
    assert(tester.runtime.needsPump, "the failed component is still pending");

    state.value = 2;
    tester.pump();
    assert(hasLabel(tester, "a2") && hasLabel(tester, "b2"));
    assert(!tester.runtime.needsPump);
}

unittest
{
    // A child that fails while mounting is retried through its parent.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto show = new Signal!bool(false);
    bool broken = true;
    int siblingBuilds;
    auto siblingState = new Signal!int(0);
    tester.pumpWidget(new Host(() {
            if (!show.value)
                return cast(Widget) new Label("empty");
            return new Column([
                cast(Widget) new Host(() {
                    siblingState.value;
                    siblingBuilds++;
                    return cast(Widget) new Label("sibling");
                }), new Host(() {
                    if (broken)
                        throw new Exception("mount failed");
                    return cast(Widget) new Label("mounted");
                }),
            ]);
        }));

    show.value = true;
    bool caught;
    try
        tester.pump();
    catch (Exception)
        caught = true;
    assert(caught);

    broken = false;
    tester.pump();
    assert(hasLabel(tester, "mounted"));
    siblingBuilds = 0;
    siblingState.value = 1;
    tester.pump();
    assert(siblingBuilds == 1, "the sibling from the failed mount is gone");
}

unittest
{
    // State changed during layout requests, and gets, another frame.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto state = new Signal!int(0);
    tester.pumpWidget(new Host(
            () => cast(Widget) new Column([
            cast(Widget) new Label("s" ~ state.value.to!string),
            new ArrangeSetter(state)
    ])));
    assert(tester.runtime.needsPump);
    tester.pump();
    assert(hasLabel(tester, "s1"));
    assert(!tester.runtime.needsPump, "the tree settles");
}

unittest
{
    // Escape stops at a modal that ignores it, but passes a non-modal one.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    tester.pumpWidget(new Label("root"));
    const lower = tester.runtime.showOverlay(new Label("lower"));
    OverlaySpec locked;
    locked.dismissOnEscape = false;
    auto upper = tester.runtime.showOverlay(new Label("upper"), locked);
    tester.pressKey(Key.escape);
    assert(lower.isOpen && upper.isOpen);

    upper.close();
    locked.modal = false;
    upper = tester.runtime.showOverlay(new Label("toast"), locked);
    tester.pressKey(Key.escape);
    assert(!lower.isOpen && upper.isOpen);
}

unittest
{
    // A second mouse button does not interrupt a captured drag.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    double value = 0;
    tester.pumpWidget(new SizedBox(new Slider(0, 0, 1, 0, (double v) { value = v; }), 200, 40));
    const bounds = tester.boundsOf((Widget w) => cast(Slider) w !is null);
    const double y = bounds.y + bounds.height / 2;
    tester.pointerDown(Vec2(bounds.x + 50, y));
    tester.pointerDown(Vec2(bounds.x + 60, y), PointerButton.right);
    tester.pointerUp(Vec2(bounds.x + 60, y), PointerButton.right);
    tester.pointerMove(Vec2(bounds.x + 150, y));
    assert(value > 0.6, "the drag continues");
    tester.pointerUp(Vec2(bounds.x + 150, y));
    const double released = value;
    tester.pointerMove(Vec2(bounds.x + 50, y));
    assert(value == released, "the left button still ends the drag");
}

unittest
{
    // A modal without focusable content blocks typing behind it.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    string value;
    tester.pumpWidget(new TextField("", "", (string v) { value = v; }));
    tester.tapWidget((Widget w) => isField(w));
    auto modal = tester.runtime.showOverlay(new Label("Please wait"));
    assert(tester.focusedWidget() is null);

    // Even when the field is focused again programmatically.
    tester.runtime.focus.requestFocus(tester.requireElement((Widget w) => isField(w)));
    tester.typeText("x");
    tester.editText("y");
    tester.pressKey(Key.v, ctrl());
    assert(value == "");

    modal.close();
    assert(isField(tester.focusedWidget()), "focus returns to the field");
    tester.typeText("x");
    assert(value == "x");
}

unittest
{
    // Focus survives switching to another window and back.
    auto platform = new HeadlessPlatform(1.0);
    platform.open();
    auto renderer = new CairoRenderer();
    scope (exit)
        renderer.close();
    auto app = new App(new TextField(), testTheme(), platform, renderer);
    app.runtime.pump();
    app.runtime.focus.focusNext(app.runtime.root);
    const field = app.runtime.focus.focused;
    assert(field !is null);

    PlatformEvent event;
    event.kind = PlatformEventKind.focus;
    event.focus = FocusEvent(FocusPhase.lost);
    platform.pushEvent(event);
    event.focus = FocusEvent(FocusPhase.gained);
    platform.pushEvent(event);
    PlatformEvent quit;
    quit.kind = PlatformEventKind.quit;
    platform.pushEvent(quit);
    app.run();
    assert(app.runtime.focus.focused is field);

    // Losing the window clears focus until it returns.
    app.runtime.dispatchWindowFocus(false);
    assert(app.runtime.focus.focused is null);
    // A modal opened meanwhile keeps the field unfocused until it closes.
    auto modal = app.runtime.showOverlay(new Label("Update ready"));
    app.runtime.dispatchWindowFocus(true);
    assert(app.runtime.focus.focused is null);
    modal.close();
    assert(app.runtime.focus.focused is field);
}

unittest
{
    // Losing the window cancels a drag in progress.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    double value = 0;
    tester.pumpWidget(new SizedBox(new Slider(0, 0, 1, 0, (double v) { value = v; }), 200, 40));
    const bounds = tester.boundsOf((Widget w) => cast(Slider) w !is null);
    const double y = bounds.y + bounds.height / 2;
    tester.pointerDown(Vec2(bounds.x + 50, y));
    tester.runtime.dispatchWindowFocus(false);
    const double before = value;
    tester.pointerMove(Vec2(bounds.x + 150, y));
    assert(value == before);
}

unittest
{
    // Per-transition controllers are dropped once finished; user controllers
    // stay registered so they can restart.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    tester.pumpWidget(new Label("root"));
    auto kept = new AnimationController(0.01);
    tester.runtime.animate(kept);
    auto scroll = new ScrollController();
    foreach (i; 0 .. 20)
    {
        scroll.animateTo(i % 2 == 0 ? 100 : 0, tester.runtime, 0.01);
        tester.pump(0.02);
        assert(!scroll.isAnimating);
    }
    assert(tester.runtime.registeredAnimations == 1);
    kept.forward();
    tester.pump(0.02);
    assert(kept.value.value == 1);
}

unittest
{
    // Obscured fields never expose their text through copy, cut or semantics.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    string value = "hunter2";
    auto field = new TextField(value, "", (string v) { value = v; });
    field.obscure = true;
    tester.pumpWidget(field);
    tester.tapWidget((Widget w) => isField(w));
    tester.runtime.setClipboardText("before");
    tester.pressKey(Key.a, ctrl());
    tester.pressKey(Key.c, ctrl());
    tester.pressKey(Key.x, ctrl());
    assert(tester.runtime.clipboardText() == "before");
    assert(value == "hunter2");
    assert(tester.runtime.accessibilityTree()[0].value == "*******");

    // The context menu offers neither action.
    const bounds = tester.boundsOf((Widget w) => isField(w));
    const center = Vec2(bounds.x + 30, bounds.y + 15);
    tester.pointerDown(center, PointerButton.right);
    tester.pointerUp(center, PointerButton.right);
    tester.pump();
    foreach (label; ["Copy", "Cut"])
    {
        auto item = tester.requireElement((Widget w) => cast(MenuRow) w !is null
                && (cast(MenuRow) w).item.label == label);
        assert(!(cast(MenuRow) item.widget).item.selectable);
    }
}

unittest
{
    // A single-line field turns pasted and typed line breaks into spaces.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    string value;
    tester.pumpWidget(new TextField("", "", (string v) { value = v; }));
    tester.tapWidget((Widget w) => isField(w));
    tester.runtime.setClipboardText("a\r\nb\nc\rd");
    tester.pressKey(Key.v, ctrl());
    assert(value == "a b c d", value);
    tester.typeText("\ne");
    assert(value == "a b c d e", value);
}

version (unittest)
{
    private final class TallyState
    {
        static int created;
        Signal!int count;

        this()
        {
            created++;
            count = new Signal!int(0);
        }
    }

    /// Button that counts its own clicks in persistent state.
    private final class Tally : Component
    {
        string prefix;

        this(string prefix, string key = "")
        {
            super(key);
            this.prefix = prefix;
        }

        override Widget build(BuildContext context)
        {
            auto count = context.state(() => new TallyState()).count;
            return new Button(prefix ~ count.value.to!string, () {
                count.value = count.value + 1;
            });
        }
    }

    private bool isButton(Widget widget, string label)
    {
        auto button = cast(Button) widget;
        return button !is null && button.label == label;
    }

    private bool hasButton(ref WidgetTester tester, string label)
    {
        return tester.findElement((Widget w) => isButton(w, label)) !is null;
    }

    private string stateError(scope void delegate(BuildContext) use)
    {
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        string message;
        tester.pumpWidget(new ContextProbe((BuildContext context) {
                try
                    use(context);
                catch (UiException e)
                    message = e.msg;
            }));
        return message;
    }

    private final class ContextProbe : Component
    {
        void delegate(BuildContext) use;

        this(void delegate(BuildContext) use)
        {
            this.use = use;
        }

        override Widget build(BuildContext context)
        {
            use(context);
            return new Label("probe");
        }
    }
}

unittest
{
    // State survives parent rebuilds while configuration still updates.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto prefix = new Signal!string("a");
    TallyState.created = 0;
    tester.pumpWidget(new Host(() => cast(Widget) new Tally(prefix.value)));
    tester.tapWidget((Widget w) => isButton(w, "a0"));
    tester.pump();
    assert(hasButton(tester, "a1"));
    prefix.value = "b";
    tester.pump();
    assert(hasButton(tester, "b1"));
    tester.tapWidget((Widget w) => isButton(w, "b1"));
    tester.pump();
    assert(hasButton(tester, "b2"));
    assert(TallyState.created == 1);
}

unittest
{
    // Siblings have separate state, which follows their key on reorder.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto order = new Signal!(string[])(["x", "y"]);
    tester.pumpWidget(new Host(() {
            Widget[] rows;
            foreach (name; order.value)
                rows ~= new Tally(name, name);
            return cast(Widget) new Column(rows);
        }));
    tester.tapWidget((Widget w) => isButton(w, "x0"));
    tester.pump();
    assert(hasButton(tester, "x1") && hasButton(tester, "y0"));
    order.value = ["y", "x"];
    tester.pump();
    assert(hasButton(tester, "x1") && hasButton(tester, "y0"));

    // Leaving the tree drops the state.
    order.value = ["y"];
    tester.pump();
    order.value = ["y", "x"];
    tester.pump();
    assert(hasButton(tester, "x0"));
}

unittest
{
    // A changed key starts fresh.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto key = new Signal!string("one");
    tester.pumpWidget(new Host(() => cast(Widget) new Tally("n", key.value)));
    tester.tapWidget((Widget w) => isButton(w, "n0"));
    tester.pump();
    assert(hasButton(tester, "n1"));
    key.value = "two";
    tester.pump();
    assert(hasButton(tester, "n0"));
}

unittest
{
    // Misuse is reported, and the factory's reads are not tracked.
    assert(stateError((BuildContext c) { c.state(() => new TallyState()); }) == "");
    assert(stateError((BuildContext c) { c.state(() => cast(TallyState) null); }).length > 0);
    assert(stateError((BuildContext c) {
            c.state(() => new TallyState());
            c.state(() => new Object());
        }) == "", "a base class view of the same object is allowed");
    assert(stateError((BuildContext c) {
            c.state(() => new TallyState());
            c.state(() => new ScrollController());
        }).length > 0);

    bool rejected;
    try
        BuildContext.init.state(() => new TallyState());
    catch (UiException)
        rejected = true;
    assert(rejected);

    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto initial = new Signal!int(5);
    int builds;
    tester.pumpWidget(new ContextProbe((BuildContext context) {
            builds++;
            context.state(() { initial.value; return new TallyState(); });
        }));
    initial.value = 6;
    tester.pump();
    assert(builds == 1);
}

unittest
{
    static final class SizeRenderer : Renderer, LiveResizeRenderer
    {
        Size[] frames;
        bool live;
        void delegate() @safe onFrame;

        void setLiveResize(bool active)
        {
            live = active;
        }

        void beginFrame(Size pixelSize, double devicePixelRatio)
        {
            assert(devicePixelRatio == 2);
            frames ~= pixelSize;
        }

        void draw(const DisplayList list)
        {
            assert(list.commands.length > 0);
        }

        void endFrame()
        {
            if (onFrame !is null)
                onFrame();
        }

        uint addImage(int, int, const(ubyte)[])
        {
            return 0;
        }

        void removeImage(uint)
        {
        }

        void close()
        {
        }
    }

    // While the user drags a window edge, every size is laid out and drawn.
    auto platform = new HeadlessPlatform(2.0);
    platform.open();
    auto renderer = new SizeRenderer();
    auto app = new App(new SizedBox(new Label("Hi"), 40, 20), testTheme(), platform, renderer);
    app.runtime.pump();
    foreach (size; [Size(500, 400), Size(340, 260)])
    {
        platform.resizeLive(size);
        assert(app.runtime.viewportSize == size && !app.runtime.needsPump);
        assert(renderer.frames[$ - 1] == Size(size.width * 2, size.height * 2));
        assert(renderer.live);
    }

    // The same size reported again does not cost another frame at once.
    app.liveFrameInterval = 1.hours;
    app.runtime.markNeedsPump();
    platform.resizeLive(Size(340, 260));
    assert(renderer.frames.length == 2 && app.runtime.needsPump);
    app.liveFrameInterval = Duration.zero;
    platform.resizeLive(Size(340, 260));
    assert(renderer.frames.length == 3 && !app.runtime.needsPump);

    // Frames of the event loop wait for the display again.
    app.runtime.markNeedsPump();
    renderer.onFrame = () @trusted { app.runtime.quit(); };
    app.run();
    assert(renderer.frames.length == 4 && !renderer.live);
}

unittest
{
    // A text area scrolls with the wheel and returns to the caret on input.
    string text;
    foreach (i; 0 .. 50)
        text ~= format("line %d\n", i);
    auto scroll = new ScrollController();
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    string changed;
    auto area = new TextArea(text, "", (string value) { changed = value; }, "area", 96, 150);
    area.scrollController = scroll;
    tester.pumpWidget(area);
    assert(scroll.offset == scroll.maxOffset && scroll.maxOffset > 0, "the caret is at the end");
    tester.wheel(Vec2(50, 50), Vec2(0, -100));
    tester.pump();
    assert(scroll.offset == scroll.maxOffset - 100);
    tester.tap(Vec2(20, 20));
    const double before = scroll.offset;
    tester.pressKey(Key.pageUp);
    tester.pump();
    assert(scroll.offset < before);
    tester.wheel(Vec2(50, 50), Vec2(0, 1000));
    tester.pump();
    assert(scroll.offset == scroll.maxOffset);
    tester.runtime.setClipboardText("a\r\nb\rc");
    tester.pressKey(Key.v, Modifiers(false, false, false, true));
    tester.pump();
    assert(changed.canFind("a\nb\nc") && !changed.canFind('\r'));
    assert(scroll.offset < before, "the caret is visible again");
}
