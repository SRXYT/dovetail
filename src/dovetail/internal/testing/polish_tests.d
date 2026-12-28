/**
 * Headless tests for motion, keyboard focus, menus, input decorations, table
 * sorting and the feedback widgets.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.polish_tests;

version (unittest)
{
    import dovetail;
    import dovetail.internal.testing.scenes : testTheme;
    import std.algorithm : any, canFind, count, filter, map;
    import std.array : array;

    /// Rebuilds its content whenever `tick` changes.
    private final class Host : Component
    {
        Signal!int tick;
        Widget delegate() content;

        this(Widget delegate() content)
        {
            this.content = content;
            tick = new Signal!int(0);
        }

        void rebuild()
        {
            tick.value = tick.value + 1;
        }

        override Widget build(BuildContext context)
        {
            cast(void) context;
            cast(void) tick.value;
            return new Align(content(), Alignment.topLeft);
        }
    }

    private bool strokes(ref WidgetTester tester, Color color, double width)
    {
        return tester.runtime.displayList.commands.any!(c => c.kind == CommandKind.strokeRoundedRect
                && c.paint.color == color && c.lineWidth == width);
    }

    private bool showsRing(ref WidgetTester tester)
    {
        return strokes(tester, testTheme().colors.focusRing, 2);
    }

    private MenuRow[] menuRows(ref WidgetTester tester)
    {
        return tester.findAll((Widget w) => cast(MenuRow) w !is null).map!(
                e => cast(MenuRow) e.widget).array;
    }

    private string focusedRow(ref WidgetTester tester)
    {
        auto row = cast(MenuRow) tester.focusedWidget;
        return row is null ? "" : row.item.label;
    }

    private Vec2 centerOf(Rect r)
    {
        return Vec2(r.x + r.width / 2, r.y + r.height / 2);
    }

    unittest
    {
        // Focus rings follow the keyboard, not the pointer.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        tester.pumpWidget(new Align(new Button("Go", () {})));
        tester.tapWidget((Widget w) => cast(Button) w !is null);
        tester.pump();
        assert(tester.focusedWidget !is null && !showsRing(tester));
        tester.pressKey(Key.tab);
        tester.pump();
        assert(tester.runtime.focusVisible && showsRing(tester));
        tester.tap(Vec2(1, 1));
        tester.pump();
        assert(!tester.runtime.focusVisible && !showsRing(tester));
    }

    unittest
    {
        // Transitions run on the animation clock and stop asking for frames.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        bool on;
        auto host = new Host(() => new Switch("", on, (bool v) { on = v; }));
        tester.pumpWidget(host);
        double thumb()
        {
            // The thumb is the last 18 px wide shape.
            double x;
            foreach (c; tester.runtime.displayList.commands)
                if (c.kind == CommandKind.fillRoundedRect && c.rect.width == 18)
                    x = c.rect.x;
            return x;
        }

        assert(tester.runtime.reducedMotion, "no platform means no motion");
        assert(thumb == 3);
        tester.runtime.reducedMotion = false;
        on = true;
        host.rebuild();
        tester.pump();
        assert(thumb == 3 && tester.runtime.animationsActive);
        tester.pump(0.09);
        assert(thumb > 3 && thumb < 23);
        tester.pump(0.2);
        assert(thumb == 23 && !tester.runtime.animationsActive);
        // Reduced motion jumps to the end.
        tester.runtime.reducedMotion = true;
        on = false;
        host.rebuild();
        tester.pump();
        assert(thumb == 3 && !tester.runtime.animationsActive);
    }

    unittest
    {
        // Overlays fade in, and out again after they are closed.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        tester.pumpWidget(new SizedBox(10, 10));
        tester.runtime.reducedMotion = false;
        double barrier()
        {
            foreach (c; tester.runtime.displayList.commands[1 .. $])
                if (c.kind == CommandKind.fillRect && c.rect.width == 300)
                    return c.paint.color.a;
            return 0;
        }

        foreach (motion; [
            OverlayMotion.fade, OverlayMotion.rise, OverlayMotion.slide
        ])
        {
            OverlaySpec spec;
            spec.motion = motion;
            if (motion == OverlayMotion.slide)
                spec.placement = OverlayPlacement.rightFullHeight;
            auto handle = tester.runtime.showOverlay(new Label("Hi"), spec);
            tester.pump();
            assert(barrier == 0);
            tester.pump(1);
            assert(barrier > 0.44);
            handle.close();
            tester.pump();
            assert(tester.runtime.overlayCount == 0 && barrier > 0.44, "still visible, but gone");
            tester.pump(0.06);
            assert(barrier > 0 && barrier < 0.44);
            tester.pump(1);
            assert(barrier == 0 && !tester.runtime.animationsActive);
        }
    }

    unittest
    {
        // Menu keyboard control skips separators and disabled rows, and wraps.
        auto tester = WidgetTester(testTheme(), Size(300, 300));
        tester.pumpWidget(new SizedBox(10, 10));
        string chosen;
        auto items = [
            PopupMenuItem("Copy", () { chosen = "Copy"; }, true, "Cmd+C", IconName.copy),
            PopupMenuItem.separator(), PopupMenuItem("Locked", () {
                chosen = "Locked";
            }, false), PopupMenuItem("Delete", () { chosen = "Delete"; }, true,
                    "", IconName.trash, true),
        ];
        const handle = PopupMenu.show(tester.runtime, Vec2(20, 20), items);
        tester.pump();
        assert(focusedRow(tester) == "Delete", "starts on the checked item");
        tester.pressKey(Key.down);
        assert(focusedRow(tester) == "Copy");
        tester.pressKey(Key.up);
        assert(focusedRow(tester) == "Delete");
        tester.pressKey(Key.home);
        assert(focusedRow(tester) == "Copy");
        tester.pressKey(Key.end);
        assert(focusedRow(tester) == "Delete");
        tester.pressKey(Key.x);
        tester.pump();
        tester.pressKey(Key.enter);
        assert(chosen == "Delete" && !handle.isOpen);

        // Releasing the button elsewhere does not choose.
        chosen = "";
        PopupMenu.show(tester.runtime, Vec2(20, 20), items);
        tester.pump();
        auto row = tester.boundsOf((Widget w) => cast(MenuRow) w !is null);
        assert(row.x >= 20 && row.height > 20);
        tester.pointerMove(centerOf(row));
        assert(tester.runtime.cursorShape == CursorShape.hand);
        tester.pointerDown(centerOf(row));
        tester.pump();
        tester.pointerUp(Vec2(290, 290));
        assert(chosen == "");
        tester.tap(centerOf(row));
        assert(chosen == "Copy");
    }

    unittest
    {
        // A menu taller than the window scrolls, following the keyboard.
        auto tester = WidgetTester(testTheme(), Size(300, 150));
        tester.pumpWidget(new SizedBox(10, 10));
        PopupMenuItem[] items;
        foreach (i; 0 .. 20)
            items ~= PopupMenuItem("Item", () {});
        const handle = PopupMenu.show(tester.runtime, Vec2(0, 0), items);
        tester.pump();
        assert(handle.bounds.height == 134 && handle.bounds.y == 8);
        tester.pressKey(Key.end);
        tester.pump();
        const last = tester.runtime.focus.focused.bounds;
        assert(last.y + last.height <= 150);
        tester.pressKey(Key.home);
        tester.pump();
        assert(tester.runtime.focus.focused.bounds.y >= 0);
        tester.wheel(Vec2(20, 50), Vec2(0, -40));
        tester.pump();
        const double after = tester.runtime.focus.focused.bounds.y;
        tester.wheel(Vec2(20, 50), Vec2(0, 40));
        tester.pump();
        assert(after != tester.runtime.focus.focused.bounds.y);
    }

    unittest
    {
        // Dropdown: the list is as wide as the button and starts on the value.
        auto tester = WidgetTester(testTheme(), Size(400, 300));
        tester.pumpWidget(new Align(new SizedBox(new DropdownButton([
            "One", "Two", "Three"
        ], "Two", (string) {}), 260, 40)));
        tester.tapWidget((Widget w) => cast(DropdownButton) w !is null);
        tester.pump();
        assert(tester.runtime.topOverlay.bounds.width == 260);
        assert(focusedRow(tester) == "Two");
        assert(menuRows(tester).filter!(r => r.item.checked)
                .map!(r => r.item.label)
                .array == ["Two"]);
    }

    unittest
    {
        // The drawer leaves room for native window buttons in overlay mode.
        foreach (style; [TitleBarStyle.system, TitleBarStyle.overlay])
        {
            auto platform = new HeadlessPlatform();
            WindowSpec window;
            window.titleBar = style;
            platform.open(window);
            platform.setTitleBarMetrics(TitleBarMetrics(28, 78));
            auto content = new Label("Menu", TextRole.body, Color.transparent, "content");
            auto runtime = new UiRuntime(new Drawer(content, true), testTheme(),
                    Size(400, 300), platform);
            assert(runtime.reducedMotion, "headless platforms do not animate");
            runtime.pump();
            double y = -1;
            void visit(Element e)
            {
                if (e.widget is content)
                    y = e.bounds.y;
                foreach (child; e.directChildren)
                    visit(child);
            }

            visit(runtime.topOverlay.contentElement);
            assert(y == (style == TitleBarStyle.overlay ? 48 : 20));
            runtime.dispose();
            platform.close();
        }
    }

    unittest
    {
        // Toasts pile up, take a kind and offer an action.
        auto tester = WidgetTester(testTheme(), Size(400, 400));
        int undone;
        int dismissed;
        tester.pumpWidget(new Column([
            cast(Widget) new Toast("First", 0, () { dismissed++; }, "",
                    ToastKind.success, "Undo", () { undone++; }),
            new Toast("Second", 0, null, "", ToastKind.error),
            new Toast("Third", 0, null, "", ToastKind.warning),
            new Toast("Fourth", 0, null, "", ToastKind.info),
        ]));
        auto open = tester.runtime.openOverlays;
        assert(open.length == 4);
        foreach (i; 1 .. open.length)
            assert(open[i].bounds.y + open[i].bounds.height + 8 == open[i - 1].bounds.y);
        assert(open[0].bounds.y + open[0].bounds.height == 400 - 16);
        tester.tapWidget((Widget w) => w.key == "toast-action");
        tester.pump();
        assert(undone == 1 && dismissed == 1 && tester.runtime.overlayCount == 3);
    }

    unittest
    {
        // Button variants: size, icon only, danger, ghost and loading.
        auto tester = WidgetTester(testTheme(), Size(600, 200));
        int clicks;
        Button make(string label, ButtonStyle style, ButtonSize size, IconName icon, bool loading)
        {
            auto b = new Button(label, () { clicks++; }, style, label ~ "-key");
            b.size = size;
            b.icon = icon;
            b.loading = loading;
            return b;
        }

        tester.pumpWidget(new Row([
            cast(Widget) make("Small", ButtonStyle.ghost, ButtonSize.small,
                    IconName.add, false),
            make("", ButtonStyle.secondary, ButtonSize.medium, IconName.trash,
                    false),
            make("Large", ButtonStyle.danger, ButtonSize.large, IconName.none,
                    false),
            make("Busy", ButtonStyle.primary, ButtonSize.medium, IconName.none, true),
        ], 8, MainAxisAlignment.start, CrossAxisAlignment.start));
        Rect at(string label)
        {
            return tester.boundsOf((Widget w) => w.key == label ~ "-key");
        }

        assert(at("Small").height < at("").height && at("").height < at("Large").height);
        assert(at("").width == at("").height, "an icon alone is square");
        const iconOnly = tester.requireElement((Widget w) => w.key == "-key");
        assert(iconOnly.semanticLabel == "trash");
        tester.tapWidget((Widget w) => w.key == "Busy-key");
        assert(clicks == 0 && tester.runtime.animationsActive, "loading spins and ignores clicks");
        foreach (label; ["Small", "", "Large"])
        {
            const center = centerOf(at(label));
            tester.pointerMove(center);
            tester.pointerDown(center);
            tester.pump();
            tester.pointerUp(center);
        }
        assert(clicks == 3);
    }

    unittest
    {
        // Partly selected checkbox becomes checked; disabled controls paint.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        bool result;
        auto box = new Checkbox("Some", true, (bool v) { result = v; });
        box.indeterminate = true;
        tester.pumpWidget(new Column([
            cast(Widget) box, new Checkbox("Off", true), new Switch("Off", true),
            new Slider(0.5), new Radio!int(1, 1, null, "Off"),
        ]));
        tester.tapWidget((Widget w) => w is box);
        assert(result);
    }

    unittest
    {
        // Slider: the value bubble shows only while dragging.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto slider = new Slider(5, 0, 10, 1, (double) {});
        slider.formatValue = (double v) => v == 5 ? "five" : "";
        tester.pumpWidget(new Align(slider));
        size_t texts()
        {
            return tester.runtime.displayList.commands.count!(c => c.kind == CommandKind.drawText);
        }

        assert(texts == 0);
        const center = centerOf(tester.boundsOf((Widget w) => w is slider));
        tester.pointerDown(center);
        tester.pump();
        assert(texts == 1);
        tester.pointerUp(center);
        tester.pump();
        assert(texts == 0);
        slider.formatValue = null;
        tester.pointerDown(center);
        tester.pump();
        assert(texts == 1);
    }

    unittest
    {
        // Text field: label, clear button, reveal button and caret blinking.
        auto tester = WidgetTester(testTheme(), Size(300, 300));
        string text = "hello";
        Host host;
        host = new Host(() {
            auto field = new TextField(text, "", (string v) {
                text = v;
                host.rebuild();
            });
            field.label = "Name";
            field.icon = IconName.user;
            field.clearable = true;
            auto secret = new TextField("abc", "", (string) {}, "secret");
            secret.obscure = true;
            secret.revealable = true;
            auto area = new TextArea("x", "", (string) {}, "area");
            area.label = "Notes";
            return new Column([cast(Widget) field, secret, area]);
        });
        tester.pumpWidget(host);
        auto bounds = tester.boundsOf((Widget w) => w.key == "" && cast(TextField) w !is null);
        const clear = Vec2(bounds.x + bounds.width - 20, bounds.y + bounds.height - 20);
        tester.pointerMove(clear);
        tester.pump();
        assert(tester.runtime.cursorShape == CursorShape.hand);
        tester.tap(Vec2(bounds.x + 5, bounds.y + 2));
        assert(text == "hello", "the caption is not a button");
        tester.tap(clear);
        tester.pump();
        assert(text == "" && tester.focusedWidget !is null);
        assert(tester.findAll((Widget w) => true).any!(e => e.semanticLabel == "Name"));
        assert(tester.findAll((Widget w) => true).any!(e => e.semanticLabel == "Notes"));

        bounds = tester.boundsOf((Widget w) => w.key == "secret");
        const double plain = shapeText(testTheme().textStyle(TextRole.body), "abc").width;
        bool revealed()
        {
            return tester.runtime.displayList.commands.any!(c => c.kind == CommandKind.drawText
                    && c.text.width == plain);
        }

        assert(!revealed);
        tester.tap(Vec2(bounds.x + bounds.width - 20, bounds.y + bounds.height / 2));
        tester.pump();
        assert(revealed);

        tester.runtime.reducedMotion = false;
        size_t carets()
        {
            return tester.runtime.displayList.commands.count!(c => c.kind == CommandKind.fillRect
                    && c.rect.width == 1.5);
        }

        tester.pump();
        assert(carets == 1);
        assert(tester.runtime.animationsActive);
        tester.pump(0.6);
        assert(carets == 0);
        tester.pump(0.6);
        assert(carets == 1);
    }

    unittest
    {
        // Table titles request a sort order; numbers are aligned right.
        auto tester = WidgetTester(testTheme(), Size(400, 200));
        int column = -1;
        bool ascending;
        Host host;
        host = new Host(() {
            auto table = new Table(["Name", "Score"], 3, (int r,
                int c) => new Label("42", TextRole.body, Color.transparent,
                c == 1 && r == 0 ? "cell" : ""));
            table.numericColumns = [false, true];
            table.sortColumn = column;
            table.sortAscending = ascending;
            table.onSort = (int c, bool up) {
                column = c;
                ascending = up;
                host.rebuild();
            };
            return new SizedBox(table, 400, 200);
        });
        tester.pumpWidget(host);
        const cell = tester.boundsOf((Widget w) => w.key == "cell");
        assert(cell.x + cell.width == 388);
        auto title = tester.findAll((Widget _) => true).filter!(
                e => e.semanticLabel == "Score").front;
        const center = centerOf(title.bounds);
        tester.pointerMove(center);
        assert(tester.runtime.cursorShape == CursorShape.hand);
        tester.tap(center);
        tester.pump();
        assert(column == 1 && ascending && title.semanticValue == "ascending");
        tester.pressKey(Key.enter);
        tester.pump();
        assert(!ascending && title.semanticValue == "descending");
    }

    unittest
    {
        // Tabs: the selection slides, segmented tabs only take their own width.
        auto tester = WidgetTester(testTheme(), Size(600, 200));
        int selected;
        Host host;
        host = new Host(() => new Column([
                cast(Widget) new TabBar(["One", "Two", "Three"], selected, (int i) {
                    selected = i;
                    host.rebuild();
                }, "line"), new TabBar(["One", "Two"], selected, (int) {},
                "segments", TabStyle.segmented),
        ]));
        tester.pumpWidget(host);
        assert(tester.boundsOf((Widget w) => w.key == "segments").width < 300);
        double line()
        {
            foreach (c; tester.runtime.displayList.commands)
                if (c.kind == CommandKind.fillRoundedRect && c.rect.height == 3)
                    return c.rect.x;
            assert(false);
        }

        const double start = line;
        tester.runtime.reducedMotion = false;
        const second = Vec2(100, 20);
        tester.pointerMove(second);
        tester.tap(second);
        tester.pump();
        assert(selected == 1 && line == start);
        tester.pump(0.05);
        const double middle = line;
        tester.pump(1);
        assert(middle > start && middle < line);
        tester.pointerMove(Vec2(590, 190));
    }

    unittest
    {
        // The scrollbar fades out when idle and returns when scrolling.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto controller = new ScrollController();
        tester.pumpWidget(new Row([
            cast(Widget) new Expanded(new ScrollView(new SizedBox(100, 900),
                    Axis.vertical, controller)), new Scrollbar(controller),
        ]));
        size_t thumbs()
        {
            return tester.runtime.displayList.commands.count!(
                    c => c.kind == CommandKind.fillRoundedRect && c.paint.color.a > 0);
        }

        tester.pump();
        assert(thumbs == 1);
        tester.runtime.reducedMotion = false;
        tester.pump();
        tester.pump(1.1);
        tester.pump(1);
        assert(thumbs == 0 && !tester.runtime.animationsActive);
        tester.wheel(Vec2(50, 50), Vec2(0, 30));
        tester.pump();
        tester.pump(0.5);
        assert(thumbs == 1);
    }

    unittest
    {
        // Progress glides to its value; an indeterminate bar keeps moving.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        double value = 0;
        bool busy;
        auto host = new Host(() {
            auto bar = new ProgressBar(value);
            bar.indeterminate = busy;
            return bar;
        });
        tester.pumpWidget(host);
        double filled()
        {
            const last = tester.runtime.displayList.commands[$ - 1];
            return last.paint.color == testTheme().colors.primary ? last.rect.width : 0;
        }

        tester.runtime.reducedMotion = false;
        value = 1;
        host.rebuild();
        tester.pump();
        tester.pump(0.05);
        assert(filled > 0 && filled < 300);
        tester.pump(1);
        assert(filled == 300);
        busy = true;
        host.rebuild();
        tester.pump(0.5);
        assert(tester.runtime.animationsActive && filled > 0 && filled <= 120.001);
        assert(tester.runtime.accessibilityTree[0].role == SemanticRole.progress);
    }

    unittest
    {
        // Hovering parts of composite controls.
        auto tester = WidgetTester(testTheme(), Size(700, 700));
        const double split = 0.5;
        auto picker = new DatePicker(CalendarDate(2026, 5, 4), (CalendarDate) {});
        picker.today = CalendarDate(2026, 5, 20);
        auto tile = new ListTile("Title", "Sub", "", "3", false, () {}, "tile");
        tile.icon = IconName.folder;
        tester.pumpWidget(new Column([
            cast(Widget) picker, new TimePicker(TimeValue(9, 30), (TimeValue) {}),
            new SpinBox(1, 0, 5, 1, 0, (double) {}, "spin"), tile,
            new ExpansionTile("More", new Label("Body"), true, (bool) {}),
            new SizedBox(new SplitPane(new SizedBox(1, 1), new SizedBox(1, 1),
                    Axis.horizontal, split, 80, 80, 6, (double) {}, "split"), 300, 60),
        ]));
        assert(strokes(tester, testTheme().colors.primary, 1.5), "today is outlined");
        size_t tints()
        {
            return tester.runtime.displayList.commands.count!(c => c.paint.color == testTheme()
                    .colors.hoverTint);
        }

        const date = tester.boundsOf((Widget w) => w is picker);
        const time = tester.boundsOf((Widget w) => cast(TimePicker) w !is null);
        const spin = tester.boundsOf((Widget w) => w.key == "spin");
        const row = tester.boundsOf((Widget w) => w.key == "tile");
        foreach (point; [
            Vec2(date.x + 20, date.y + 20), Vec2(date.x + 150, date.y + 150),
            Vec2(time.x + 60, time.y + 40), Vec2(spin.x + 10, spin.y + 20),
            Vec2(spin.x + spin.width - 10, spin.y + 20), centerOf(row)
        ])
        {
            tester.pointerMove(point);
            tester.pump();
            assert(tints == 1);
        }
        const pane = tester.boundsOf((Widget w) => w.key == "split");
        tester.pointerMove(centerOf(pane));
        tester.pump();
        assert(tints == 0 && tester.runtime.cursorShape == CursorShape.resizeHorizontal);
        assert(tester.runtime.displayList.commands[$ - 1].paint.color == testTheme().colors.primary);
    }

    unittest
    {
        // Search box: filters while typing, keyboard and pointer accept.
        auto tester = WidgetTester(testTheme(), Size(400, 300));
        string text;
        string[] submitted;
        Host host;
        host = new Host(() => new SearchBox(text, ["Apple", "Apricot", "Banana"], (string v) {
                text = v;
                host.rebuild();
            }, (string v) { submitted ~= v; }));
        tester.pumpWidget(host);
        string[] shown()
        {
            tester.pump();
            return menuRows(tester).map!(r => r.item.label).array;
        }

        auto field = tester.boundsOf((Widget w) => cast(TextField) w !is null);
        tester.tap(centerOf(field));
        assert(shown.length == 0);
        tester.typeText("ap");
        assert(shown == ["Apple", "Apricot"]);
        assert(tester.runtime.topOverlay.bounds.width == field.width);
        tester.pressKey(Key.down);
        tester.pressKey(Key.down);
        tester.pressKey(Key.up);
        tester.pressKey(Key.up);
        tester.pressKey(Key.enter);
        assert(shown.length == 0 && text == "Apricot" && submitted == [
            "Apricot"
        ]);

        // Escape hides the list until the text changes.
        tester.pressKey(Key.backspace);
        assert(shown == ["Apricot"]);
        tester.pressKey(Key.escape);
        assert(shown.length == 0 && text == "Aprico");
        tester.pressKey(Key.backspace);
        assert(shown == ["Apricot"]);

        // A click accepts and returns the focus to the field.
        tester.tapWidget((Widget w) => cast(MenuRow) w !is null);
        assert(shown.length == 0 && text == "Apricot" && submitted.length == 2);
        assert(cast(TextField) tester.focusedWidget !is null);

        // Leaving the field closes the list; Enter without a choice submits.
        tester.pressKey(Key.backspace);
        assert(shown.length == 1);
        tester.pressKey(Key.enter);
        assert(submitted[$ - 1] == "Aprico" && shown.length == 0);
        tester.pressKey(Key.backspace);
        assert(shown.length == 1);
        tester.tap(Vec2(300, 290));
        assert(shown.length == 0);
        tester.pumpWidget(new SizedBox(1, 1));
    }

    unittest
    {
        // Spinner, skeleton and empty state.
        auto tester = WidgetTester(testTheme(), Size(400, 400));
        bool tapped;
        tester.pumpWidget(new Column([
            cast(Widget) new Spinner(30, Color.red, "spinner"),
            new Skeleton(120, 14, -1, "skeleton"),
            new Surface(new EmptyState(IconName.folder, "Nothing here",
                    "Add something", new Button("Add", () { tapped = true; }))),
        ]));
        assert(tester.boundsOf((Widget w) => w.key == "spinner").width == 30);
        assert(tester.boundsOf((Widget w) => w.key == "skeleton").height == 14);
        assert(tester.runtime.animationsActive);
        tester.runtime.reducedMotion = false;
        tester.pump(0.1);
        tester.tapWidget((Widget w) => cast(Button) w !is null);
        assert(tapped);
    }
}
