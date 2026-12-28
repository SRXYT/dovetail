/**
 * Headless widget and UI-runtime tests (M5) driven through `dovetail.testing`.
 *
 * These tests are compiled only in unittest builds and require
 * `tests/fonts/DejaVuSans.ttf` from the repository root.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.widget_tests;

version (unittest)
{
    import dovetail.animation : AnimationController, Easing;
    import dovetail.color : Color, Paint;
    import dovetail.events : Key, Modifiers;
    import dovetail.geometry : Constraints, Insets, Rect, Size, Vec2;
    import dovetail.reactive : Computed, Signal;
    import dovetail.render.displaylist : DisplayList;
    import dovetail.internal.testing.scenes : buildGallery, Swatch, testTheme;
    import dovetail.testing : WidgetTester;
    import dovetail.text : FontFace;
    import dovetail.theme : TextRole, Theme;
    import dovetail.ui : BuildContext, Component, CustomWidget, UiException, Widget;
    import dovetail.widgets : Align, Alignment, Axis, Button, ButtonStyle, Checkbox, Column, Container,
        CrossAxisAlignment, Divider, Expanded, Label, MainAxisAlignment, MainAxisSize, Padding, ProgressBar,
        Row, ScrollController, ScrollView, SizedBox, Stack, StackFit, TextField;
    import std.conv : to;
    import std.file : exists;
    import std.string : indexOf;

    private bool isButtonWithLabel(Widget w, string label)
    {
        auto button = cast(Button) w;
        return button !is null && button.label == label;
    }

    private bool isLabelWithText(Widget w, string text)
    {
        auto label = cast(Label) w;
        return label !is null && label.text == text;
    }

    private string labelTextStartingWith(WidgetTester* tester, string prefix)
    {
        foreach (element; tester.findAll((Widget w) => cast(Label) w !is null))
        {
            const label = cast(Label) element.widget;
            if (label.text.length >= prefix.length && label.text[0 .. prefix.length] == prefix)
                return label.text;
        }
        return null;
    }

    private final class CounterApp : Component
    {
        Signal!int count;

        this()
        {
            count = new Signal!int(0);
        }

        override Widget build(BuildContext context)
        {
            return new Align(new Container(new Column([
                new Label("Counter", TextRole.heading),
                new Label("Count: " ~ count.value.to!string, TextRole.title),
                new Row([
                    new Button("-", () { count.value = count.value - 1; },
                            ButtonStyle.secondary, "dec"), new Button("Reset", () {
                        count.value = 0;
                    }, ButtonStyle.secondary, "reset"), new Button("+", () {
                        count.value = count.value + 1;
                    }, ButtonStyle.primary, "inc"),
                ], 8, MainAxisAlignment.center, CrossAxisAlignment.center,
                MainAxisSize.min),
            ], 12, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min), Insets.all(24),
                context.theme.colors.surface, context.theme.colors.outline, 1, 16),
                Alignment.center);
        }
    }

    private final class DisabledHost : Component
    {
        bool clicked;

        override Widget build(BuildContext context)
        {
            return new Align(new Column([
                new Button("Disabled", null, ButtonStyle.primary, "disabled"),
                new Button("Enabled", () { clicked = true; }, ButtonStyle.secondary, "enabled"),
            ], 8, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private final class CheckboxHost : Component
    {
        Signal!bool checked;

        this()
        {
            checked = new Signal!bool(false);
        }

        override Widget build(BuildContext context)
        {
            return new Align(new Column([
                new Checkbox("Accept terms", checked.value, (bool value) {
                    checked.value = value;
                }, "check"), new Label(checked.value ? "on" : "off"),
            ], 8, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private final class TextFieldHost : Component
    {
        Signal!string text;

        this()
        {
            text = new Signal!string("");
        }

        override Widget build(BuildContext context)
        {
            return new Align(new Column([
                new TextField(text.value, "Type here", (string value) {
                    text.value = value;
                }, "field"), new Label("Value: " ~ text.value),
            ], 8, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private final class ScrollHost : Component
    {
        ScrollController controller;
        Axis axis = Axis.vertical;

        this()
        {
            controller = new ScrollController();
        }

        override Widget build(BuildContext context)
        {
            Widget[] children;
            if (axis == Axis.vertical)
            {
                foreach (i; 0 .. 20)
                    children ~= new SizedBox(300, 40, "item" ~ i.to!string);
            }
            else
            {
                foreach (i; 0 .. 20)
                    children ~= new SizedBox(40, 200, "item" ~ i.to!string);
            }
            return new Align(new ScrollView(axis == Axis.vertical
                    ? new Column(children) : new Row(children), axis, controller, "scroll"));
        }
    }

    private final class CountingLabel : Component
    {
        Signal!int value;
        int* counter;
        string prefix;

        this(Signal!int value, int* counter, string prefix, string key = "")
        {
            super(key);
            this.value = value;
            this.counter = counter;
            this.prefix = prefix;
        }

        override Widget build(BuildContext context)
        {
            (*counter)++;
            return new Label(prefix ~ value.value.to!string);
        }
    }

    private final class DirtyParent : Component
    {
        Signal!int a;
        Signal!int b;
        int parentBuilds;
        int childABuilds;
        int childBBuilds;

        this()
        {
            a = new Signal!int(0);
            b = new Signal!int(0);
        }

        override Widget build(BuildContext context)
        {
            parentBuilds++;
            return new Align(new Column([
                new CountingLabel(a, &childABuilds, "A:", "a"),
                new CountingLabel(b, &childBBuilds, "B:", "b"),
            ], 4, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private final class ComputedHost : Component
    {
        Signal!int base;
        Computed!int doubled;
        int builds;

        this()
        {
            base = new Signal!int(2);
            doubled = new Computed!int(() => base.value * 2);
        }

        override Widget build(BuildContext context)
        {
            builds++;
            return new Align(new Label("Doubled: " ~ doubled.value.to!string));
        }
    }

    private final class KeyedHost : Component
    {
        Signal!bool reversed;

        this()
        {
            reversed = new Signal!bool(false);
        }

        override Widget build(BuildContext context)
        {
            Widget a = new TextField("first", "A", null, "a");
            Widget b = new TextField("second", "B", null, "b");
            Widget[] children = reversed.value ? [b, a] : [a, b];
            return new Align(new Column(children, 4, MainAxisAlignment.center,
                    CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private struct Task
    {
        string text;
        bool done;
    }

    private final class ListHost : Component
    {
        Signal!(Task[]) tasks;

        this()
        {
            tasks = new Signal!(Task[])([
                Task("one", false), Task("two", false), Task("three", false)
            ]);
        }

        private void setDone(size_t index, bool done)
        {
            auto next = tasks.value.dup;
            if (index < next.length)
            {
                next[index].done = done;
                tasks.value = next;
            }
        }

        private Widget buildRow(size_t index, Task task)
        {
            return new Container(new Row([
                new Checkbox("", task.done, (bool done) { setDone(index, done); },
                        "done-" ~ index.to!string),
                new Label(task.text, TextRole.body, Color(0, 0, 0, 0),
                        "text-" ~ index.to!string),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
                Insets.all(4), Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 0, "row-" ~ task.text);
        }

        override Widget build(BuildContext context)
        {
            Widget[] rows;
            foreach (i, task; tasks.value)
                rows ~= buildRow(i, task);
            return new Align(new Column(rows, 6, MainAxisAlignment.start,
                    CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private final class AnimatedHost : Component
    {
        AnimationController pulse;
        int builds;

        this()
        {
            pulse = new AnimationController(1.0, Easing.linear);
        }

        override Widget build(BuildContext context)
        {
            builds++;
            context.runtime.animate(pulse);
            return new Align(new Column([
                new ProgressBar(pulse.value.value, 8, "pulse"), new Button("Go", () {
                    pulse.reset();
                    pulse.forward();
                }, ButtonStyle.primary, "go"),
            ], 10, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    unittest
    {
        // Layout widgets: bounds, gaps, stretch, padding, expanded split.
        auto theme = testTheme();
        auto tester = WidgetTester(theme, Size(300, 220));
        tester.pumpWidget(new Column([
            new Label("Title", TextRole.heading, Color(0, 0, 0, 0), "title"),
            new SizedBox(10, 20, "gap"),
            new Padding(new Label("Padded"), Insets.all(4), "padded"),
            new Divider(1, Color(0, 0, 0, 0), "divider"),
            new ProgressBar(0.5, 8, "progress"),
            new Row([
                new Expanded(new Label("left"), 1, "left"),
                new Expanded(new Label("right"), 1, "right"),
            ], 0, MainAxisAlignment.start, CrossAxisAlignment.start,
            MainAxisSize.max, "row"),
        ], 10, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min, "root"));

        auto title = tester.requireElement((Widget w) => isLabelWithText(w, "Title"));
        assert(title.bounds.width == 300);
        assert(title.bounds.height > 20 && title.bounds.height < 30);

        auto gap = tester.requireElement((Widget w) => cast(SizedBox) w !is null);
        assert(gap.bounds == Rect(0, title.bounds.height + 10, 300, 20));

        auto padded = tester.requireElement((Widget w) => cast(Padding) w !is null);
        const paddedLabelBounds = tester.boundsOf((Widget w) => isLabelWithText(w, "Padded"));
        assert(padded.bounds.width == 300);
        assert(paddedLabelBounds == Rect(4, padded.bounds.y + 4, 292, padded.bounds.height - 8));

        auto divider = tester.requireElement((Widget w) => cast(Divider) w !is null);
        assert(divider.bounds.width == 300 && divider.bounds.height == 1);

        auto progress = tester.requireElement((Widget w) => cast(ProgressBar) w !is null);
        assert(progress.bounds.width == 300 && progress.bounds.height == 8);

        auto row = tester.requireElement((Widget w) => cast(Row) w !is null);
        assert(row.bounds.width == 300);
        const left = tester.boundsOf((Widget w) => isLabelWithText(w, "left"));
        const right = tester.boundsOf((Widget w) => isLabelWithText(w, "right"));
        assert(left.x == 0 && left.width == 150);
        assert(right.x == 150 && right.width == 150);
        assert(left.y == row.bounds.y && right.y == row.bounds.y);

        // WidgetTester query basics.
        assert(tester.findElement((Widget w) => cast(ScrollView) w !is null) is null);
        assert(tester.findAll((Widget w) => cast(Label) w !is null).length == 4);
        assert(tester.focusedWidget() is null);
        assert(tester.framePixelSize() == Size(300, 220));
        assert(tester.framePixels().length == 300 * 220 * 4);
        bool threw;
        try
            tester.requireElement((Widget w) => cast(ScrollView) w !is null);
        catch (UiException)
            threw = true;
        assert(threw);
    }

    unittest
    {
        // Buttons: click, keyboard activation, focus, Tab/Shift+Tab, background blur.
        auto theme = testTheme();
        auto tester = WidgetTester(theme, Size(420, 320));
        auto app = new CounterApp();
        tester.pumpWidget(app);
        assert(labelTextStartingWith(&tester, "Count: ") == "Count: 0");

        tester.tapWidget((Widget w) => isButtonWithLabel(w, "+"));
        tester.pump();
        assert(app.count.value == 1);
        assert(labelTextStartingWith(&tester, "Count: ") == "Count: 1");

        tester.tapWidget((Widget w) => isButtonWithLabel(w, "-"));
        tester.pump();
        assert(app.count.value == 0);

        tester.tapWidget((Widget w) => isButtonWithLabel(w, "+"));
        tester.pump();
        assert(app.count.value == 1);
        assert(isButtonWithLabel(tester.focusedWidget(), "+"));

        tester.pressKey(Key.enter);
        tester.pump();
        assert(app.count.value == 2);
        tester.pressKey(Key.space);
        tester.pump();
        assert(app.count.value == 3);

        tester.pressKey(Key.tab);
        tester.pump();
        assert(isButtonWithLabel(tester.focusedWidget(), "-"));
        tester.pressKey(Key.enter);
        tester.pump();
        assert(app.count.value == 2);

        auto shift = Modifiers();
        shift.shift = true;
        tester.pressKey(Key.tab, shift);
        tester.pump();
        assert(isButtonWithLabel(tester.focusedWidget(), "+"));

        tester.tapWidget((Widget w) => isButtonWithLabel(w, "Reset"));
        tester.pump();
        assert(app.count.value == 0);
        assert(isButtonWithLabel(tester.focusedWidget(), "Reset"));

        // Clicking the non-focusable background clears focus.
        tester.tap(Vec2(5, 5));
        tester.pump();
        assert(tester.focusedWidget() is null);
    }

    unittest
    {
        // Disabled buttons ignore clicks and are skipped by Tab traversal.
        auto tester = WidgetTester(testTheme(), Size(320, 200));
        auto host = new DisabledHost();
        tester.pumpWidget(host);
        tester.tapWidget((Widget w) => isButtonWithLabel(w, "Disabled"));
        tester.pump();
        assert(!host.clicked);
        assert(tester.focusedWidget() is null);

        tester.pressKey(Key.tab);
        tester.pump();
        assert(isButtonWithLabel(tester.focusedWidget(), "Enabled"));
        tester.pressKey(Key.enter);
        tester.pump();
        assert(host.clicked);
    }

    unittest
    {
        // Checkbox: pointer toggle, Space toggle, controlled state.
        auto tester = WidgetTester(testTheme(), Size(320, 180));
        auto host = new CheckboxHost();
        tester.pumpWidget(host);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "off")) !is null);

        tester.tapWidget((Widget w) => cast(Checkbox) w !is null);
        tester.pump();
        assert(host.checked.value);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "on")) !is null);
        assert(cast(Checkbox) tester.focusedWidget() !is null);

        tester.pressKey(Key.space);
        tester.pump();
        assert(!host.checked.value);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "off")) !is null);

        tester.pressKey(Key.space);
        tester.pump();
        assert(host.checked.value);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "on")) !is null);
    }

    unittest
    {
        // TextField: focus, typing, cursor movement, Backspace/Delete, Unicode, blur.
        auto tester = WidgetTester(testTheme(), Size(360, 220));
        auto host = new TextFieldHost();
        tester.pumpWidget(host);
        assert(labelTextStartingWith(&tester, "Value: ") == "Value: ");

        tester.pressKey(Key.tab);
        tester.pump();
        assert(cast(TextField) tester.focusedWidget() !is null);

        tester.typeText("abc");
        tester.pump();
        assert(host.text.value == "abc");
        assert(labelTextStartingWith(&tester, "Value: ") == "Value: abc");

        tester.pressKey(Key.left);
        tester.pump();
        tester.pressKey(Key.backspace);
        tester.pump();
        assert(host.text.value == "ac");

        tester.pressKey(Key.home);
        tester.typeText("X");
        tester.pump();
        assert(host.text.value == "Xac");

        tester.pressKey(Key.end);
        tester.typeText("!");
        tester.pump();
        assert(host.text.value == "Xac!");

        // Home, Right, Delete removes the character after the cursor.
        tester.pressKey(Key.home);
        tester.pressKey(Key.right);
        tester.pressKey(Key.deleteKey);
        tester.pump();
        assert(host.text.value == "Xc!");

        // Unicode insertion and deletion remove one whole code point.
        tester.pressKey(Key.end);
        tester.typeText("é");
        tester.pump();
        assert(host.text.value == "Xc!é");
        tester.pressKey(Key.backspace);
        tester.pump();
        assert(host.text.value == "Xc!");

        // Backspace at the start and Delete at the end are harmless no-ops.
        tester.pressKey(Key.home);
        tester.pressKey(Key.backspace);
        tester.pressKey(Key.end);
        tester.pressKey(Key.deleteKey);
        tester.pump();
        assert(host.text.value == "Xc!");

        // Background tap blurs; typing is then ignored.
        tester.tap(Vec2(5, 5));
        tester.pump();
        assert(tester.focusedWidget() is null);
        tester.typeText("z");
        tester.pump();
        assert(host.text.value == "Xc!");

        // Clicking the field focuses it with the cursor at the end.
        tester.tapWidget((Widget w) => cast(TextField) w !is null);
        tester.pump();
        assert(cast(TextField) tester.focusedWidget() !is null);
        tester.typeText("?");
        tester.pump();
        assert(host.text.value == "Xc!?");
    }

    unittest
    {
        // ScrollView: wheel scrolling, clamping, and per-axis handling.
        auto theme = testTheme();
        auto host = new ScrollHost();
        auto tester = WidgetTester(theme, Size(300, 200));
        tester.pumpWidget(host);
        assert(host.controller.offset == 0);

        auto scrollElement = tester.requireElement((Widget w) => cast(ScrollView) w !is null);
        assert(scrollElement.bounds == Rect(0, 0, 300, 200));
        auto firstItem = tester.requireElement((Widget w) => cast(SizedBox) w !is null
                && w.key == "item0");
        assert(firstItem.bounds.y == 0);

        tester.wheel(Vec2(150, 100), Vec2(0, 120));
        tester.pump();
        assert(host.controller.offset == 120);
        assert(firstItem.bounds.y == -120);

        tester.wheel(Vec2(150, 100), Vec2(0, -500));
        tester.pump();
        assert(host.controller.offset == 0);
        assert(firstItem.bounds.y == 0);

        tester.wheel(Vec2(150, 100), Vec2(0, 5000));
        tester.pump();
        assert(host.controller.offset == 600, "clamped to content height minus viewport");
        assert(firstItem.bounds.y == -600);

        auto horizontal = new ScrollHost();
        horizontal.axis = Axis.horizontal;
        auto hTester = WidgetTester(theme, Size(300, 200));
        hTester.pumpWidget(horizontal);
        hTester.wheel(Vec2(150, 100), Vec2(80, 0));
        hTester.pump();
        assert(horizontal.controller.offset == 80);
        hTester.wheel(Vec2(150, 100), Vec2(0, 500));
        hTester.pump();
        assert(horizontal.controller.offset == 80, "vertical wheel ignores horizontal view");
        hTester.wheel(Vec2(150, 100), Vec2(5000, 0));
        hTester.pump();
        assert(horizontal.controller.offset == 500, "horizontal max offset");
    }

    unittest
    {
        // Regression: a ScrollView without a controller must start at offset 0
        // (uninitialized double fields are NaN in D, which hid all content).
        auto tester = WidgetTester(testTheme(), Size(200, 100));
        tester.pumpWidget(new Align(new ScrollView(new Column([
            new SizedBox(200, 60, "a"), new SizedBox(200, 60, "b"),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min))));
        auto first = tester.requireElement((Widget w) => cast(SizedBox) w !is null && w.key == "a");
        assert(first.bounds == Rect(0, 0, 200, 60));
        tester.wheel(Vec2(100, 50), Vec2(0, 50));
        tester.pump();
        auto second = tester.requireElement((Widget w) => cast(SizedBox) w !is null && w.key == "b");
        assert(second.bounds == Rect(0, 40, 200, 60), "internal scroll offset clamps to 20");
    }

    unittest
    {
        // ProgressBar pixels: fill color up to value, track after it; Divider.
        auto theme = testTheme();
        auto tester = WidgetTester(theme, Size(200, 100));
        tester.pumpWidget(new Align(new Column([
            new ProgressBar(0.5, 8, "bar"),
            new Divider(1, Color(0, 0, 0, 0), "div"),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
            Alignment.topLeft));
        auto bar = tester.requireElement((Widget w) => cast(ProgressBar) w !is null);
        auto divider = tester.requireElement((Widget w) => cast(Divider) w !is null);
        assert(bar.bounds == Rect(0, 0, 200, 8));
        assert(divider.bounds == Rect(0, 8, 200, 1));

        const pixels = tester.framePixels();
        const fillIndex = (4 * 200 + 40) * 4; // 20% across the bar
        const emptyIndex = (4 * 200 + 160) * 4; // 80% across the bar
        assert(pixels[fillIndex + 3] == 255);
        assert(pixels[fillIndex] > 230); // blue channel near 1.0
        assert(pixels[fillIndex + 1] > 80 && pixels[fillIndex + 1] < 105); // green ~0.36
        assert(pixels[fillIndex + 2] > 110 && pixels[fillIndex + 2] < 140); // red ~0.49
        assert(pixels[emptyIndex + 2] < 80, "track is dark");

        // Out-of-range values clamp; height default and custom are honored.
        auto tester2 = WidgetTester(theme, Size(100, 40));
        tester2.pumpWidget(new Align(new Column([
            new ProgressBar(-1, 8), new ProgressBar(2, 8),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
            Alignment.topLeft));
        const pixels2 = tester2.framePixels();
        const row0 = (4 * 100 + 50) * 4;
        const row1 = (12 * 100 + 50) * 4;
        assert(pixels2[row0 + 2] < 80, "negative progress draws no fill");
        assert(pixels2[row1] > 230, "progress above 1 fills the whole bar");
    }

    unittest
    {
        // Stack alignment and StackFit.expand.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        tester.pumpWidget(new Align(new Stack([
            new SizedBox(100, 60, "base"), new SizedBox(20, 20, "badge"),
        ], Alignment.bottomRight, StackFit.loose, "stack"), Alignment.center));
        auto stack = tester.requireElement((Widget w) => cast(Stack) w !is null);
        assert(stack.bounds == Rect(100, 70, 100, 60));
        auto base = tester.requireElement((Widget w) => cast(SizedBox) w !is null && w.key == "base");
        auto badge = tester.requireElement((Widget w) => cast(SizedBox) w !is null
                && w.key == "badge");
        assert(base.bounds == Rect(100, 70, 100, 60));
        assert(badge.bounds == Rect(180, 110, 20, 20));

        auto expandTester = WidgetTester(testTheme(), Size(200, 100));
        expandTester.pumpWidget(new Stack([
            new SizedBox(10, 10, "a"), new SizedBox(20, 20, "b"),
        ], Alignment.topLeft, StackFit.expand, "expand"));
        auto expanded = expandTester.requireElement((Widget w) => cast(Stack) w !is null);
        assert(expanded.bounds == Rect(0, 0, 200, 100));
        assert(expandTester.requireElement((Widget w) => w.key == "a").bounds == Rect(0,
                0, 200, 100));
    }

    unittest
    {
        // CustomWidget measure/arrange/paint hooks and Container/Align/Padding.
        auto theme = testTheme();
        auto tester = WidgetTester(theme, Size(300, 200));
        int measures;
        int arranges;
        int paints;
        auto swatch = new Swatch(Color(1, 0, 0, 1), &measures, &arranges, &paints, "swatch");
        tester.pumpWidget(new Align(new Padding(swatch, Insets.all(10), "pad"), Alignment.center));
        assert(measures == 1 && arranges == 1 && paints == 1);
        auto pad = tester.requireElement((Widget w) => cast(Padding) w !is null);
        auto swatchElement = tester.requireElement((Widget w) => cast(Swatch) w !is null);
        assert(pad.bounds == Rect(100, 75, 100, 50));
        assert(swatchElement.bounds == Rect(110, 85, 80, 30));
        assert(swatch.arranged == swatchElement.bounds);

        // Painting is red at the swatch center (BGRA bytes).
        const idx = (100 * 300 + 150) * 4;
        const pixels = tester.framePixels();
        assert(pixels[idx] == 0 && pixels[idx + 1] == 0
                && pixels[idx + 2] == 255 && pixels[idx + 3] == 255);

        tester.pump();
        assert(measures == 2 && arranges == 2 && paints == 2);

        // Container paints a background and border behind its child.
        auto containerTester = WidgetTester(theme, Size(120, 80));
        containerTester.pumpWidget(new Align(new Container(new SizedBox(40, 20,
                "inner"), Insets.all(10), Color(0, 1, 0, 1), Color(0, 0, 1, 1), 1, 6, "card"),
                Alignment.center));
        auto card = containerTester.requireElement((Widget w) => cast(Container) w !is null);
        assert(card.bounds == Rect(30, 20, 60, 40));
        const inner = containerTester.boundsOf((Widget w) => w.key == "inner");
        assert(inner == Rect(40, 30, 40, 20));
        const cardPixels = containerTester.framePixels();
        const insideCard = (24 * 120 + 34) * 4; // inside card background, outside inner
        assert(cardPixels[insideCard + 3] == 255);
        assert(cardPixels[insideCard + 1] > 230 && cardPixels[insideCard] < 20
                && cardPixels[insideCard + 2] < 20);
    }

    unittest
    {
        // Dirty-subtree rebuilds: only the component reading a changed signal rebuilds.
        auto tester = WidgetTester(testTheme(), Size(320, 200));
        auto parent = new DirtyParent();
        tester.pumpWidget(parent);
        assert(parent.parentBuilds == 1);
        assert(parent.childABuilds == 1);
        assert(parent.childBBuilds == 1);

        parent.a.value = 5;
        assert(tester.runtime.needsPump);
        tester.pump();
        assert(parent.parentBuilds == 1, "parent did not read the signal");
        assert(parent.childABuilds == 2, "only the observing child rebuilt");
        assert(parent.childBBuilds == 1);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "A:5")) !is null);
        assert(tester.findElement((Widget w) => isLabelWithText(w, "B:0")) !is null);

        parent.b.value = 7;
        tester.pump();
        assert(parent.childABuilds == 2);
        assert(parent.childBBuilds == 2);

        // Components track computed values transitively.
        auto computedHost = new ComputedHost();
        auto computedTester = WidgetTester(testTheme(), Size(320, 160));
        computedTester.pumpWidget(computedHost);
        assert(computedHost.builds == 1);
        assert(computedTester.findElement((Widget w) => isLabelWithText(w, "Doubled: 4")) !is null);
        computedHost.base.value = 10;
        computedTester.pump();
        assert(computedHost.builds == 2);
        assert(computedTester.findElement((Widget w) => isLabelWithText(w, "Doubled: 20")) !is null);
    }

    unittest
    {
        // Keyed reconciliation preserves element identity, order changes, and focus.
        auto tester = WidgetTester(testTheme(), Size(320, 200));
        auto host = new KeyedHost();
        tester.pumpWidget(host);
        tester.pressKey(Key.tab);
        tester.pump();
        assert(cast(TextField) tester.focusedWidget() !is null);
        assert(tester.focusedWidget().key == "a");

        auto elementA = tester.requireElement((Widget w) => cast(TextField) w !is null
                && w.key == "a");
        auto elementB = tester.requireElement((Widget w) => cast(TextField) w !is null
                && w.key == "b");
        assert(elementA.bounds.y < elementB.bounds.y);

        host.reversed.value = true;
        tester.pump();
        auto elementAAfter = tester.requireElement((Widget w) => cast(TextField) w !is null
                && w.key == "a");
        auto elementBAfter = tester.requireElement((Widget w) => cast(TextField) w !is null
                && w.key == "b");
        assert(elementAAfter is elementA, "keyed element preserved across reorder");
        assert(elementBAfter is elementB);
        assert(elementAAfter.bounds.y > elementBAfter.bounds.y, "order updated");
        assert(cast(TextField) tester.focusedWidget() !is null);
        assert(tester.focusedWidget().key == "a");
        assert(tester.focusedWidget() is elementAAfter.widget);
    }

    unittest
    {
        // List callbacks must capture distinct indices per row (D closures in
        // loops share the captured variable unless bound through a call).
        auto tester = WidgetTester(testTheme(), Size(320, 220));
        auto host = new ListHost();
        tester.pumpWidget(host);
        assert(host.tasks.value.length == 3);

        // Toggle the middle row only.
        tester.tapWidget((Widget w) => cast(Checkbox) w !is null && w.key == "done-1");
        tester.pump();
        assert(!host.tasks.value[0].done);
        assert(host.tasks.value[1].done);
        assert(!host.tasks.value[2].done);
        assert((cast(Checkbox) tester.requireElement((Widget w) => cast(Checkbox) w !is null
                && w.key == "done-1").widget).value);
        assert(!(cast(Checkbox) tester.requireElement((Widget w) => cast(Checkbox) w !is null
                && w.key == "done-0").widget).value);

        // Toggle the first and third rows independently.
        tester.tapWidget((Widget w) => cast(Checkbox) w !is null && w.key == "done-0");
        tester.pump();
        assert(host.tasks.value[0].done && host.tasks.value[1].done && !host.tasks.value[2].done);
        tester.tapWidget((Widget w) => cast(Checkbox) w !is null && w.key == "done-2");
        tester.pump();
        assert(host.tasks.value[0].done && host.tasks.value[1].done && host.tasks.value[2].done);

        // Toggle the middle row back off.
        tester.tapWidget((Widget w) => cast(Checkbox) w !is null && w.key == "done-1");
        tester.pump();
        assert(host.tasks.value[0].done && !host.tasks.value[1].done && host.tasks.value[2].done);
    }

    unittest
    {
        // Animation controller driven by the runtime and WidgetTester.pump(dt).
        auto tester = WidgetTester(testTheme(), Size(320, 220));
        auto host = new AnimatedHost();
        tester.pumpWidget(host);
        assert(host.builds == 1);
        assert(!tester.runtime.animationsActive);
        tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "go");
        tester.pump();
        assert(host.pulse.isAnimating);
        assert(host.pulse.value.value == 0);
        assert(tester.runtime.animationsActive);

        tester.pump(0.25);
        assert(host.pulse.value.value == 0.25);
        auto progress = cast(ProgressBar) tester.requireElement(
                (Widget w) => cast(ProgressBar) w !is null).widget;
        assert(progress.value == 0.25);
        assert(host.builds >= 2);

        tester.pump(0.5);
        assert(host.pulse.value.value == 0.75);
        tester.pump(0.5);
        assert(host.pulse.value.value == 1);
        assert(!host.pulse.isAnimating);
        assert(!tester.runtime.animationsActive);

        // Finished animation does not rebuild on further pumps.
        const buildsAfterDone = host.builds;
        tester.pump(0.5);
        assert(host.builds == buildsAfterDone);

        // Reverse animation and completion.
        host.pulse.reverse();
        tester.pump(0.4);
        assert(host.pulse.value.value > 0.59 && host.pulse.value.value < 0.61);
        tester.pump(0.7);
        assert(host.pulse.value.value == 0);
        assert(!tester.runtime.animationsActive);
    }

    unittest
    {
        // Debug overlay and tree description.
        auto tester = WidgetTester(testTheme(), Size(320, 260));
        tester.pumpWidget(new CounterApp());
        auto runtime = tester.runtime;
        assert(!runtime.debugOverlay);
        const baseCommands = runtime.displayList.length;
        const tree = runtime.describeTree();
        assert(tree.indexOf("dovetail.widgets.Button") >= 0);
        assert(tree.indexOf("dovetail.widgets.Label") >= 0);
        assert(tree.indexOf("bounds=(") >= 0);
        assert(runtime.elementCount > 5);
        assert(runtime.componentBuilds >= 1);

        runtime.setDebugOverlay(true);
        assert(runtime.debugOverlay);
        assert(runtime.needsPump);
        tester.pump();
        assert(runtime.displayList.length >= baseCommands + 3,
                "overlay adds background, border, and text commands");
        assert(!runtime.needsPump);

        runtime.setDebugOverlay(false);
        tester.pump();
        assert(runtime.displayList.length == baseCommands);
    }

    unittest
    {
        // Widget gallery rendered through the reference backend (golden image).
        auto theme = testTheme();
        auto tester = WidgetTester(theme, Size(420, 400));
        tester.pumpWidget(buildGallery(theme));
        tester.expectGolden("widgets");

        // WidgetTester API edge cases: resize, pumpWidget replacement, errors, close.
        bool threw;
        auto emptyTester = WidgetTester(theme, Size(100, 80));
        try
            emptyTester.pump();
        catch (UiException)
            threw = true;
        assert(threw, "pump before pumpWidget throws");

        threw = false;
        try
        {
            assert(emptyTester.runtime !is null);
        }
        catch (UiException)
        {
            threw = true;
        }
        assert(threw);

        emptyTester.pumpWidget(new Align(new SizedBox(20, 10)));
        assert(emptyTester.mounted);
        assert(emptyTester.findElement((Widget w) => cast(Label) w !is null) is null);
        assert(emptyTester.framePixelSize() == Size(100, 80));
        emptyTester.resize(Size(200, 120));
        emptyTester.pump();
        assert(emptyTester.framePixelSize() == Size(200, 120));
        assert(emptyTester.framePixels().length == 200 * 120 * 4);

        // Replace the root tree with pumpWidget again.
        emptyTester.pumpWidget(new Align(new Label("replaced")));
        assert(emptyTester.findElement((Widget w) => isLabelWithText(w, "replaced")) !is null);

        emptyTester.close();
        emptyTester.close(); // idempotent
        threw = false;
        try
            emptyTester.pump();
        catch (UiException)
            threw = true;
        assert(threw, "using a closed tester throws");
    }
}
