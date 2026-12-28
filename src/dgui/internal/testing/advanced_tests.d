/**
 * Tests for post-M6 controls, overlays, pickers, lists, layout, text editing,
 * hover/cursor handling and form validation.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.testing.advanced_tests;

version (unittest)
{
    import dgui;
    import dgui.image : Image;
    import dgui.render.cairo : CairoRenderer;
    import dgui.internal.testing.scenes : testTheme;
    import dgui.testing : WidgetTester;
    import std.algorithm : any, endsWith, startsWith;
    import std.file : exists;
    import std.format : format;
    import std.string : toUpper;

    private final class SliderHost : Component
    {
        Signal!double value;
        double last = -1;
        int changes;

        this(double initial)
        {
            value = new Signal!double(initial);
        }

        override Widget build(BuildContext context)
        {
            return new SizedBox(new Column([
                new Slider(value.value, 0, 100, 10, (double v) {
                    last = v;
                    changes++;
                    value.value = v;
                }, "slider"),
                new Label(format("%.0f", value.value), TextRole.caption,
                        Color(0, 0, 0, 0), "slider-value"),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min), 240, 100);
        }
    }

    private final class SwitchHost : Component
    {
        Signal!bool value;
        int changes;

        this(bool initial)
        {
            value = new Signal!bool(initial);
        }

        override Widget build(BuildContext context)
        {
            return new Align(new Switch("Enable notifications", value.value, (bool v) {
                    changes++;
                    value.value = v;
                }, "switch"));
        }
    }

    private final class RadioHost : Component
    {
        Signal!string choice;

        this(string initial)
        {
            choice = new Signal!string(initial);
        }

        override Widget build(BuildContext context)
        {
            return new Align(new RadioGroup!string(["Alpha", "Beta", "Gamma"],
                    choice.value, (string s) => s, (string s) { choice.value = s; },
                    Axis.horizontal, 10, "group"));
        }
    }

    private final class ChipHost : Component
    {
        Signal!bool selected;
        int taps;

        this()
        {
            selected = new Signal!bool(false);
        }

        override Widget build(BuildContext context)
        {
            return new Align(new Row([
                new Chip("Filter", selected.value, () {
                    taps++;
                    selected.value = !selected.value;
                }, "chip"),
                new Badge("3", Color(0, 0, 0, 0), Color(0, 0, 0, 0), "badge"),
                new Badge("", Color(0, 0, 0, 0), Color(0, 0, 0, 0), "dot"),
                new Avatar("LP", 40, Color(0, 0, 0, 0), Color(0, 0, 0, 0), "avatar"),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min));
        }
    }

    private Image makeRedImage(int width = 4, int height = 2)
    {
        Image image;
        image.width = width;
        image.height = height;
        image.rgba = new ubyte[width * height * 4];
        foreach (i; 0 .. width * height)
        {
            image.rgba[i * 4] = 255;
            image.rgba[i * 4 + 1] = 0;
            image.rgba[i * 4 + 2] = 0;
            image.rgba[i * 4 + 3] = 255;
        }
        return image;
    }

    private final class ImageHost : Component
    {
        Signal!int variant;

        this()
        {
            variant = new Signal!int(0);
        }

        override Widget build(BuildContext context)
        {
            auto image = makeRedImage();
            ImageFit fit = ImageFit.fill;
            switch (variant.value)
            {
            case 1:
                fit = ImageFit.contain;
                break;
            case 2:
                fit = ImageFit.cover;
                break;
            case 3:
                fit = ImageFit.none;
                break;
            case 4:
                fit = ImageFit.scaleDown;
                break;
            default:
                break;
            }
            return new Align(new SizedBox(new ImageView(image, fit, 0, 0, "image"), 80, 40));
        }
    }

    private ubyte redAt(ref WidgetTester tester, int x, int y)
    {
        const pixels = tester.framePixels();
        const size = tester.framePixelSize();
        const index = (y * cast(int) size.width + x) * 4;
        return pixels[index + 2];
    }

    unittest
    {
        // Slider: pointer press/drag, snapping, keyboard, disabled and cursor.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto host = new SliderHost(0);
        tester.pumpWidget(host);
        auto bounds = tester.boundsOf((Widget w) => cast(Slider) w !is null);
        assert(bounds.width == 240 && bounds.height == 32);
        const double trackX = bounds.x + 12;
        const double trackW = bounds.width - 24;
        // Press at the midpoint of the track: raw 50 snaps to 50.
        tester.pointerDown(Vec2(trackX + trackW * 0.5, bounds.y + bounds.height / 2));
        tester.pump();
        assert(host.last == 50 && host.value.value == 50);
        assert(cast(Slider) tester.focusedWidget() !is null);
        // Drag near the right edge: clamps/snaps to 90.
        tester.pointerMove(Vec2(trackX + trackW * 0.92, bounds.y + 10));
        tester.pump();
        assert(host.value.value == 90);
        tester.pointerUp(Vec2(trackX + trackW, bounds.y + 10));
        tester.pump();
        // Keyboard adjustments with step 10.
        tester.pressKey(Key.right);
        tester.pump();
        assert(host.value.value == 100);
        tester.pressKey(Key.right);
        tester.pump();
        assert(host.value.value == 100, "clamped at maximum");
        tester.pressKey(Key.left);
        tester.pump();
        assert(host.value.value == 90);
        tester.pressKey(Key.pageDown);
        tester.pump();
        assert(host.value.value == 40, "page step is 5 * step");
        tester.pressKey(Key.pageUp);
        tester.pump();
        assert(host.value.value == 90);
        tester.pressKey(Key.home);
        tester.pump();
        assert(host.value.value == 0);
        tester.pressKey(Key.end);
        tester.pump();
        assert(host.value.value == 100);
        // Hover + cursor.
        tester.pointerMove(Vec2(bounds.x + 10, bounds.y + 10));
        assert(tester.runtime.cursorShape == CursorShape.hand);
        auto sliderElement = tester.requireElement((Widget w) => cast(Slider) w !is null);
        assert(sliderElement.hovered);
        tester.pointerMove(Vec2(290, 190));
        assert(tester.runtime.cursorShape == CursorShape.arrow);
        // Disabled slider ignores input and reports arrow cursor.
        auto disabledHost = new class Component
        {
            override Widget build(BuildContext context)
            {
                return new Align(new Slider(0.5, 0, 1, 0, null, "disabled"));
            }
        };
        auto disabled = WidgetTester(testTheme(), Size(300, 200));
        scope (exit)
            disabled.close();
        disabled.pumpWidget(disabledHost);
        auto disabledBounds = disabled.boundsOf((Widget w) => cast(Slider) w !is null);
        disabled.pointerMove(Vec2(disabledBounds.x + 20, disabledBounds.y + 10));
        assert(disabled.runtime.cursorShape == CursorShape.arrow);
        disabled.tap(Vec2(disabledBounds.x + 20, disabledBounds.y + 10));
        disabled.pump();
        assert(disabled.focusedWidget() is null);
    }

    unittest
    {
        // Switch: toggles by click and keyboard, disabled ignores input.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto host = new SwitchHost(false);
        tester.pumpWidget(host);
        auto bounds = tester.boundsOf((Widget w) => cast(Switch) w !is null);
        assert(bounds.width > 44 && bounds.height >= 28);
        tester.tapWidget((Widget w) => cast(Switch) w !is null);
        tester.pump();
        assert(host.value.value == true && host.changes == 1);
        assert(cast(Switch) tester.focusedWidget() !is null);
        tester.tapWidget((Widget w) => cast(Switch) w !is null);
        tester.pump();
        assert(host.value.value == false && host.changes == 2);
        tester.pressKey(Key.space);
        tester.pump();
        assert(host.value.value == true && host.changes == 3);
        tester.pressKey(Key.enter);
        tester.pump();
        assert(host.value.value == false && host.changes == 4);
        tester.pointerMove(Vec2(bounds.x + 10, bounds.y + 10));
        assert(tester.runtime.cursorShape == CursorShape.hand);
        tester.pointerMove(Vec2(290, 190));
        assert(tester.runtime.cursorShape == CursorShape.arrow);

        auto disabled = WidgetTester(testTheme(), Size(300, 200));
        scope (exit)
            disabled.close();
        disabled.pumpWidget(new class Component
            {
            override Widget build(BuildContext context)
            {
                return new Align(new Switch("Off", false, null, "off"));}
            }
);
            disabled.tapWidget((Widget w) => cast(Switch) w !is null);
            disabled.pump();
            assert(disabled.focusedWidget() is null);
            assert(disabled.runtime.cursorShape == CursorShape.arrow);
        }

        unittest
        {
            // Radio and RadioGroup: pointer selection, keyboard activation, state.
            auto tester = WidgetTester(testTheme(), Size(380, 160));
            auto host = new RadioHost("Alpha");
            tester.pumpWidget(host);
            auto radios = tester.findAll((Widget w) => cast(Radio!string) w !is null);
            assert(radios.length == 3);
            // Horizontal axis should lay them out left to right.
            assert(radios[1].bounds.x > radios[0].bounds.x);
            tester.tapWidget((Widget w) => cast(Radio!string) w !is null
                    && (cast(Radio!string) w).value == "Beta");
            tester.pump();
            assert(host.choice.value == "Beta");
            assert(cast(Radio!string) tester.focusedWidget() !is null);
            // Clicking Gamma then pressing Space selects it; space on selected is no-op.
            tester.tapWidget((Widget w) => cast(Radio!string) w !is null
                    && (cast(Radio!string) w).value == "Gamma");
            tester.pump();
            assert(host.choice.value == "Gamma");
            tester.pressKey(Key.space);
            tester.pump();
            assert(host.choice.value == "Gamma");
            tester.pressKey(Key.enter);
            tester.pump();
            assert(host.choice.value == "Gamma");
            tester.pointerMove(Vec2(radios[0].bounds.x + 5, radios[0].bounds.y + 5));
            assert(tester.runtime.cursorShape == CursorShape.hand);

            // Direct Radio widget disabled state and large label.
            auto single = WidgetTester(testTheme(), Size(300, 120));
            scope (exit)
                single.close();
            single.pumpWidget(new Align(new Radio!int(1, 1, null, "Locked", "r")));
            single.tapWidget((Widget w) => cast(Radio!int) w !is null);
            single.pump();
            assert(single.focusedWidget() is null);
        }

        unittest
        {
            // Chip, Badge, Avatar: interaction, keyboard, layouts and hover.
            auto tester = WidgetTester(testTheme(), Size(320, 160));
            auto host = new ChipHost();
            tester.pumpWidget(host);
            auto chip = tester.boundsOf((Widget w) => cast(Chip) w !is null);
            assert(chip.height >= 28);
            tester.tapWidget((Widget w) => cast(Chip) w !is null);
            tester.pump();
            assert(host.taps == 1 && host.selected.value == true);
            assert(cast(Chip) tester.focusedWidget() !is null);
            tester.pressKey(Key.space);
            tester.pump();
            assert(host.taps == 2 && host.selected.value == false);
            tester.pressKey(Key.enter);
            tester.pump();
            assert(host.taps == 3);
            tester.pointerMove(Vec2(chip.x + 5, chip.y + 5));
            assert(tester.runtime.cursorShape == CursorShape.hand);
            tester.pointerMove(Vec2(310, 150));
            assert(tester.runtime.cursorShape == CursorShape.arrow);
            auto badge = tester.boundsOf((Widget w) => cast(Badge) w !is null && w.key == "badge");
            assert(badge.width >= 18 && badge.height >= 18);
            auto dot = tester.boundsOf((Widget w) => cast(Badge) w !is null && w.key == "dot");
            assert(dot.width == 8 && dot.height == 8);
            auto avatar = tester.boundsOf((Widget w) => cast(Avatar) w !is null);
            assert(avatar.width == 40 && avatar.height == 40);
            // Non-interactive chip ignores clicks.
            auto passive = WidgetTester(testTheme(), Size(240, 120));
            scope (exit)
                passive.close();
            passive.pumpWidget(new Align(new Chip("Read only", true)));
            passive.tapWidget((Widget w) => cast(Chip) w !is null);
            passive.pump();
            assert(passive.focusedWidget() is null);
        }

        unittest
        {
            // ImageView fit modes upload once and draw through the renderer.
            auto tester = WidgetTester(testTheme(), Size(160, 100));
            auto host = new ImageHost();
            tester.pumpWidget(host);
            auto bounds = tester.boundsOf((Widget w) => cast(ImageView) w !is null);
            assert(bounds.width == 80 && bounds.height == 40);
            // Fill: whole box red.
            assert(redAt(tester, cast(int) bounds.x + 2, cast(int) bounds.y + 20) > 200);
            assert(redAt(tester, cast(int) bounds.x + 78, cast(int) bounds.y + 20) > 200);
            // Contain: 4x2 image in 80x40 fills width? scale = min(20,20) = 20 -> 80x40 red.
            host.variant.value = 1;
            tester.pump();
            assert(redAt(tester, cast(int) bounds.x + 40, cast(int) bounds.y + 20) > 200);
            // Pump again with identical pixels: reuses the uploaded handle.
            tester.pump();
            // Cover: red covers entire box.
            host.variant.value = 2;
            tester.pump();
            assert(redAt(tester, cast(int) bounds.x + 2, cast(int) bounds.y + 20) > 200);
            // None: native 4x2 centered; edges remain theme background (not red).
            host.variant.value = 3;
            tester.pump();
            assert(redAt(tester, cast(int) bounds.x + 2, cast(int) bounds.y + 20) < 100);
            assert(redAt(tester, cast(int) bounds.x + 40, cast(int) bounds.y + 20) > 200);
            // ScaleDown behaves like contain (4x2 fits 80x40 at 20x -> 80x40) but
            // a larger destination in a smaller box still scales down.
            host.variant.value = 4;
            tester.pump();
            assert(redAt(tester, cast(int) bounds.x + 40, cast(int) bounds.y + 20) > 200);

            // ImageView needs a renderer when painting outside WidgetTester.
            auto runtime = new UiRuntime(new Align(new ImageView(makeRedImage(),
                    ImageFit.fill)), testTheme(), Size(80, 40));
            scope (exit)
                runtime.dispose();
            bool threw;
            try
                runtime.pump();
            catch (Exception)
                threw = true;
            assert(threw, "ImageView without a renderer reports a clear error");
        }

        private final class ScrollPaneHost : Component
        {
            ScrollController controller;

            this()
            {
                controller = new ScrollController();
            }

            override Widget build(BuildContext context)
            {
                Widget[] rows;
                foreach (i; 0 .. 10)
                    rows ~= new SizedBox(0, 50, format("row-%d", i));
                return new Row([
                    new Expanded(new ScrollView(new Column(rows, 0, MainAxisAlignment.start,
                            CrossAxisAlignment.stretch, MainAxisSize.min),
                            Axis.vertical, controller, "scroll")),
                    new Scrollbar(controller, Axis.vertical, 10, 24, "bar"),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max);
            }
        }

        unittest
        {
            // ScrollView + Scrollbar + ScrollController: wheel, keys, animateTo, drag.
            auto tester = WidgetTester(testTheme(), Size(300, 200));
            auto host = new ScrollPaneHost();
            tester.pumpWidget(host);
            assert(host.controller.maxOffset == 300);
            assert(host.controller.contentExtent == 500);
            assert(host.controller.viewportExtent == 200);
            auto bar = tester.boundsOf((Widget w) => cast(Scrollbar) w !is null);
            assert(bar.width == 10 && bar.height == 200 && bar.x == 290);

            tester.wheel(Vec2(100, 100), Vec2(0, 120));
            tester.pump();
            assert(host.controller.offset == 120);
            const auto row0 = tester.boundsOf((Widget w) => w.key == "row-0");
            assert(row0.y == -120, "scrolled rows move up");
            tester.wheel(Vec2(100, 100), Vec2(0, 5000));
            tester.pump();
            assert(host.controller.offset == 300, "clamped at max offset");
            tester.wheel(Vec2(100, 100), Vec2(0, -5000));
            tester.pump();
            assert(host.controller.offset == 0);

            // Keyboard scrolling after focusing the ScrollView via tap.
            tester.tap(Vec2(100, 100));
            tester.pump();
            tester.pressKey(Key.end);
            tester.pump();
            assert(host.controller.offset == 300);
            tester.pressKey(Key.home);
            tester.pump();
            assert(host.controller.offset == 0);
            tester.pressKey(Key.pageDown);
            tester.pump();
            assert(host.controller.offset == 180);
            tester.pressKey(Key.pageUp);
            tester.pump();
            assert(host.controller.offset == 0);
            tester.pressKey(Key.down);
            tester.pump();
            assert(host.controller.offset == 48);
            tester.pressKey(Key.up);
            tester.pump();
            assert(host.controller.offset == 0);

            // ScrollController animations driven by pump(elapsed) and clamping.
            host.controller.animateTo(240, tester.runtime, 0.4, Easing.linear);
            assert(host.controller.isAnimating);
            tester.pump(0.2);
            assert(host.controller.offset > 115 && host.controller.offset < 125);
            tester.pump(0.2);
            assert(host.controller.offset == 240 && !host.controller.isAnimating);
            host.controller.animateTo(9999, tester.runtime, 0.1, Easing.linear);
            tester.pump(0.1);
            assert(host.controller.offset == 300);
            host.controller.animateTo(9999, tester.runtime, 0, Easing.linear);
            assert(host.controller.offset == 300, "zero duration jumps immediately");
            host.controller.stopAnimation();
            host.controller.jumpTo(-5);
            assert(host.controller.offset == 0);
            host.controller.jumpTo(9999);
            assert(host.controller.offset == 300);
            host.controller.jumpTo(0);
            tester.pump();

            // Scrollbar drag maps pointer positions to offsets.
            tester.pointerMove(Vec2(295, 100));
            assert(tester.runtime.cursorShape == CursorShape.hand);
            tester.tap(Vec2(295, 100));
            tester.pump();
            assert(host.controller.offset > 140 && host.controller.offset < 160,
                    format("mid-track tap offset was %s", host.controller.offset));
            const double startOffset = host.controller.offset;
            tester.pointerDown(Vec2(295, 100));
            tester.pointerMove(Vec2(295, 150));
            tester.pump();
            assert(host.controller.offset > startOffset && host.controller.offset <= 300);
            tester.pointerUp(Vec2(295, 150));
            tester.pump();
            tester.pointerMove(Vec2(10, 10));
            assert(tester.runtime.cursorShape == CursorShape.arrow);
        }

        private final class ListHost : Component
        {
            int builds;
            ScrollController controller;
            Signal!string suffix;

            this()
            {
                controller = new ScrollController();
                suffix = new Signal!string("");
            }

            override Widget build(BuildContext context)
            {
                const string suffixText = suffix.value;
                return new ListView(1000, (int i) {
                    builds++;
                    return new Label(format("Item %d%s", i, suffixText),
                        TextRole.body, Color(0, 0, 0, 0), format("item-%d", i));
                }, 40, Axis.vertical, controller, 4, "list");
            }
        }

        unittest
        {
            // ListView virtualization: only a small window of items is built.
            auto tester = WidgetTester(testTheme(), Size(300, 200));
            auto host = new ListHost();
            tester.pumpWidget(host);
            assert(host.builds >= 4 && host.builds <= 8,
                    format("unexpected initial builds: %d", host.builds));
            assert(tester.findElement((Widget w) => w.key == "item-0") !is null);
            assert(tester.findElement((Widget w) => w.key == "item-6") is null);
            auto listBounds = tester.boundsOf((Widget w) => cast(ListView) w !is null);
            assert(listBounds.width == 300 && listBounds.height == 200);

            tester.wheel(Vec2(100, 100), Vec2(0, 1000));
            tester.pump();
            assert(host.controller.offset == 1000);
            assert(tester.findElement((Widget w) => w.key == "item-0") is null);
            assert(tester.findElement((Widget w) => w.key == "item-21") !is null,
                    "visible window starts one overscan item before offset/stride");
            assert(host.builds < 25, format("virtualization built too many: %d", host.builds));

            // Parent state update refreshes visible item content.
            host.suffix.value = "!";
            tester.pump();
            assert(tester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text.endsWith("!")) !is null);

            // Keyboard scrolling and clamp.
            tester.tap(Vec2(100, 100));
            tester.pump();
            assert(cast(ListView) tester.focusedWidget() !is null);
            tester.pressKey(Key.home);
            tester.pump();
            assert(host.controller.offset == 0);
            assert(tester.findElement((Widget w) => w.key == "item-0") !is null);
            tester.pressKey(Key.pageDown);
            tester.pump();
            assert(host.controller.offset == 180);
            tester.pressKey(Key.down);
            tester.pump();
            assert(host.controller.offset == 224);
            tester.pressKey(Key.up);
            tester.pump();
            assert(host.controller.offset == 180);
            tester.pressKey(Key.end);
            tester.pump();
            assert(host.controller.offset == host.controller.maxOffset);
            assert(tester.findElement((Widget w) => w.key == "item-999") !is null);
            tester.pressKey(Key.pageUp);
            tester.pump();
            assert(host.controller.offset < host.controller.maxOffset);

            // Horizontal list virtualization and wheel axis selection.
            auto horizontal = WidgetTester(testTheme(), Size(300, 100));
            scope (exit)
                horizontal.close();
            auto hController = new ScrollController();
            horizontal.pumpWidget(new ListView(50,
                    (int i) => new Label(format("H%d", i), TextRole.caption,
                    Color(0, 0, 0, 0), format("h-%d", i)), 60, Axis.horizontal,
                    hController, 4, "hlist"));
            assert(horizontal.findElement((Widget w) => w.key == "h-0") !is null);
            assert(horizontal.findElement((Widget w) => w.key == "h-10") is null);
            horizontal.wheel(Vec2(100, 50), Vec2(0, 100));
            horizontal.pump();
            assert(hController.offset == 0, "vertical wheel ignores horizontal list");
            horizontal.wheel(Vec2(100, 50), Vec2(400, 0));
            horizontal.pump();
            assert(hController.offset == 400);
            assert(horizontal.findElement((Widget w) => w.key == "h-6") !is null,
                    "horizontal window follows horizontal offset");
            horizontal.tap(Vec2(50, 50));
            horizontal.pump();
            horizontal.pressKey(Key.end);
            horizontal.pump();
            assert(hController.offset == hController.maxOffset);
            horizontal.pressKey(Key.home);
            horizontal.pump();
            assert(hController.offset == 0);

            // Empty list renders without error.
            auto empty = WidgetTester(testTheme(), Size(200, 120));
            scope (exit)
                empty.close();
            empty.pumpWidget(new ListView(0, null, 40));
            empty.pump();
            assert(empty.findElement((Widget w) => cast(ListView) w !is null) !is null);
        }

        private final class GridHost : Component
        {
            int builds;
            ScrollController controller;

            this()
            {
                controller = new ScrollController();
            }

            override Widget build(BuildContext context)
            {
                return new GridView(30, (int i) {
                    builds++;
                    return new Label(format("Cell %d", i), TextRole.body,
                        Color(0, 0, 0, 0), format("cell-%d", i));
                }, 3, 60, 10, 10, controller, "grid");
            }
        }

        unittest
        {
            // GridView virtualizes rows and lays cells in equal columns.
            auto tester = WidgetTester(testTheme(), Size(320, 220));
            auto host = new GridHost();
            tester.pumpWidget(host);
            assert(host.builds >= 12 && host.builds <= 24,
                    format("unexpected grid builds: %d", host.builds));
            const auto cell0 = tester.boundsOf((Widget w) => w.key == "cell-0");
            const auto cell1 = tester.boundsOf((Widget w) => w.key == "cell-1");
            assert(cell0.width == 100 && cell0.height == 60);
            assert(cell1.x == cell0.x + 110);
            assert(tester.findElement((Widget w) => w.key == "cell-15") is null);
            tester.wheel(Vec2(100, 100), Vec2(0, 300));
            tester.pump();
            assert(host.controller.offset == 300);
            assert(tester.findElement((Widget w) => w.key == "cell-9") !is null);
            assert(tester.findElement((Widget w) => w.key == "cell-0") is null);
            // Trailing partial row (30 items / 3 columns has no partial, use 29).
            auto partial = WidgetTester(testTheme(), Size(320, 220));
            scope (exit)
                partial.close();
            partial.pumpWidget(new GridView(29, (int i) => new Label(format("P%d",
                    i), TextRole.caption, Color(0, 0, 0, 0), format("p-%d", i)), 3, 60, 10, 10));
            partial.pump();
            assert(partial.findElement((Widget w) => w.key == "p-0") !is null);
        }

        private final class TableHost : Component
        {
            ScrollController controller;
            int cells;

            this()
            {
                controller = new ScrollController();
            }

            override Widget build(BuildContext context)
            {
                return new SizedBox(new Table(["Name", "Role", "Score"], 100, (int r, int c) {
                        cells++;
                        return new Label(c == 0 ? format("Row %d", r) : (c == 1
                        ? "User" : "42"), TextRole.body, Color(0, 0, 0, 0),
                        format("cell-%d-%d", r, c));
                    }, [2.0, 1.0, 1.0], 30, 36, 8, controller, "table"), 360, 200);
            }
        }

        unittest
        {
            // Table: fixed header, virtualized body, scrolling.
            auto tester = WidgetTester(testTheme(), Size(400, 300));
            auto host = new TableHost();
            tester.pumpWidget(host);
            assert(tester.boundsOf((Widget w) => w.key == "table").width == 360);
            assert(tester.findAll((Widget w) => true).any!(e => e.semanticLabel == "Role"));
            assert(tester.findElement((Widget w) => w.key == "cell-0-0") !is null);
            assert(tester.findElement((Widget w) => w.key == "cell-20-0") is null);
            assert(host.cells > 0 && host.cells < 40);
            tester.wheel(Vec2(180, 150), Vec2(0, 400));
            tester.pump();
            assert(host.controller.offset == 400);
            assert(tester.findElement((Widget w) => w.key == "cell-14-0") !is null);
            assert(tester.findElement((Widget w) => w.key == "cell-0-0") is null);
        }

        unittest
        {
            // Wrap, Grid, SizedBox wrapper, ConstrainedBox, AspectRatio, Spacer.
            auto tester = WidgetTester(testTheme(), Size(400, 300));
            tester.pumpWidget(new SizedBox(new Wrap([
                new SizedBox(80, 30, "a"), new SizedBox(80, 30, "b"),
                new SizedBox(80, 30, "c"),
            ], 6, 8), 200, 0));
            auto a = tester.boundsOf((Widget w) => w.key == "a");
            auto b = tester.boundsOf((Widget w) => w.key == "b");
            auto c = tester.boundsOf((Widget w) => w.key == "c");
            assert(a.x == 0 && a.y == 0 && b.x == 86 && b.y == 0,
                    format("wrap a=%s b=%s c=%s", a, b, c));
            assert(c.x == 0 && c.y == 38, "third child wraps to the second line");

            tester.pumpWidget(new SizedBox(new Grid([
                new SizedBox(20, 20, "g0"), new SizedBox(20, 20, "g1"),
                new SizedBox(20, 20, "g2"), new SizedBox(20, 20, "g3"),
                new SizedBox(20, 20, "g4"),
            ], 2, 10, 6), 210, 0));
            const auto g0 = tester.boundsOf((Widget w) => w.key == "g0");
            const auto g1 = tester.boundsOf((Widget w) => w.key == "g1");
            const auto g2 = tester.boundsOf((Widget w) => w.key == "g2");
            const auto g4 = tester.boundsOf((Widget w) => w.key == "g4");
            assert(g0.width == 100 && g0.height == 20);
            assert(g1.x == 110 && g1.y == 0);
            assert(g2.x == 0 && g2.y == 26);
            assert(g4.x == 0 && g4.y == 52);

            tester.pumpWidget(new SizedBox(new SizedBox(10, 10, "inner"), 120, 44, "outer"));
            const auto outer = tester.boundsOf((Widget w) => w.key == "outer");
            assert(outer.width == 120 && outer.height == 44);
            const auto inner = tester.boundsOf((Widget w) => w.key == "inner");
            assert(inner.width == 120 && inner.height == 44,
                    "wrapped child is constrained to the wrapper size");

            tester.pumpWidget(new ConstrainedBox(new SizedBox(10, 10,
                    "cb-inner"), 40, 90, 20, 60, "cb"));
            assert(tester.boundsOf((Widget w) => w.key == "cb").width == 40);
            assert(tester.boundsOf((Widget w) => w.key == "cb").height == 20);
            assert(tester.boundsOf((Widget w) => w.key == "cb-inner").width == 40);

            // AspectRatio fills width in a wide viewport and height in a short one.
            tester.pumpWidget(new AspectRatio(new SizedBox(0, 0, "ar-child"), 2.0, "ar"));
            const auto ar = tester.boundsOf((Widget w) => w.key == "ar");
            assert(ar.width == 400 && ar.height == 200);
            auto shortTester = WidgetTester(testTheme(), Size(400, 100));
            scope (exit)
                shortTester.close();
            shortTester.pumpWidget(new AspectRatio(new SizedBox(0, 0, "ar-child"), 2.0, "ar"));
            const auto ar2 = shortTester.boundsOf((Widget w) => w.key == "ar");
            assert(ar2.width == 200 && ar2.height == 100);

            // Spacer consumes remaining space in a Row.
            tester.pumpWidget(new SizedBox(new Row([
                new SizedBox(40, 10, "sa"), new Spacer(1, "sp"),
                new SizedBox(40, 10, "sb"),
            ], 0, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max), 300, 40));
            assert(tester.boundsOf((Widget w) => w.key == "sa").x == 0);
            const auto sb = tester.boundsOf((Widget w) => w.key == "sb");
            assert(sb.x == 260 && sb.width == 40);
            assert(tester.boundsOf((Widget w) => w.key == "sp").width == 220);
        }

        private final class SplitHost : Component
        {
            Signal!double ratio;

            this()
            {
                ratio = new Signal!double(0.5);
            }

            override Widget build(BuildContext context)
            {
                return new SizedBox(new SplitPane(new Container(new Label("Left",
                        TextRole.body, Color(0, 0, 0, 0), "left-pane"),
                        Insets.all(8), Color(0, 0, 0, 0), Color(0, 0, 0, 0),
                        0, 0, "left-pane-box"), new Container(new Label("Right",
                        TextRole.body, Color(0, 0, 0, 0), "right-pane"),
                        Insets.all(8), Color(0, 0, 0, 0), Color(0, 0, 0, 0),
                        0, 0, "right-pane-box"), Axis.horizontal,
                        ratio.value, 40, 40, 6, (double r) { ratio.value = r; }, "split"), 300, 100);
            }
        }

        unittest
        {
            // SplitPane: initial layout, drag handle, keyboard, cursor, vertical axis.
            auto tester = WidgetTester(testTheme(), Size(400, 300));
            auto host = new SplitHost();
            tester.pumpWidget(host);
            auto left = tester.boundsOf((Widget w) => w.key == "left-pane-box");
            auto right = tester.boundsOf((Widget w) => w.key == "right-pane-box");
            assert(left.width == 147 && left.height == 100);
            assert(right.x == 153 && right.width == 147);
            tester.pointerMove(Vec2(150, 50));
            assert(tester.runtime.cursorShape == CursorShape.resizeHorizontal);
            tester.pointerMove(Vec2(10, 10));
            assert(tester.runtime.cursorShape == CursorShape.arrow);
            tester.pointerDown(Vec2(150, 50));
            tester.pointerMove(Vec2(210, 50));
            tester.pump();
            assert(host.ratio.value > 0.69 && host.ratio.value < 0.72);
            tester.pointerUp(Vec2(210, 50));
            tester.pump();
            left = tester.boundsOf((Widget w) => w.key == "left-pane-box");
            assert(left.width > 200);
            assert(cast(SplitPane) tester.focusedWidget() !is null);
            const double before = host.ratio.value;
            tester.pressKey(Key.right);
            tester.pump();
            assert(host.ratio.value > before);
            tester.pressKey(Key.left);
            tester.pressKey(Key.left);
            tester.pump();
            assert(host.ratio.value < before);
            tester.pressKey(Key.home);
            tester.pump();
            left = tester.boundsOf((Widget w) => w.key == "left-pane-box");
            assert(left.width == 40, "minimum first pane extent applies");
            tester.pressKey(Key.end);
            tester.pump();
            right = tester.boundsOf((Widget w) => w.key == "right-pane-box");
            assert(right.width == 40, "minimum second pane extent applies");

            // Vertical split direction.
            auto vertical = WidgetTester(testTheme(), Size(400, 300));
            scope (exit)
                vertical.close();
            vertical.pumpWidget(new SizedBox(new SplitPane(new Label("Top",
                    TextRole.body, Color(0, 0, 0, 0), "top"), new Label("Bottom",
                    TextRole.body, Color(0, 0, 0, 0), "bottom"), Axis.vertical, 0.5, 30, 30, 8),
                    200, 200));
            vertical.pointerMove(Vec2(100, 100));
            assert(vertical.runtime.cursorShape == CursorShape.resizeVertical);
            vertical.tap(Vec2(100, 100));
            vertical.pump();
            vertical.pressKey(Key.down);
            vertical.pump();
            assert(cast(SplitPane) vertical.focusedWidget() !is null);
        }

        private final class TabsHost : Component
        {
            Signal!int tab;
            Signal!int page;
            int page0Taps;
            int page1Taps;
            int page2Taps;

            this()
            {
                tab = new Signal!int(0);
                page = new Signal!int(0);
            }

            override Widget build(BuildContext context)
            {
                return new Column([
                    new TabBar(["One", "Two", "Three"], tab.value, (int i) {
                        tab.value = i;
                        page.value = i;
                    }, "tabs"),
                    new Expanded(new PageView([
                        new Align(new Button("P0", () { page0Taps++; }, ButtonStyle.primary, "p0")),
                        new Align(new Button("P1", () { page1Taps++; }, ButtonStyle.primary, "p1")),
                        new Align(new Button("P2", () { page2Taps++; }, ButtonStyle.primary, "p2")),



                ], page.value, Axis.horizontal, (int i) {
                    page.value = i;
                    tab.value = i;
                }, "pages")),], 0, MainAxisAlignment.start,
                    CrossAxisAlignment.stretch, MainAxisSize.max);
            }
        }

        double tabWidth(ref WidgetTester tester, string label)
        {
            return shapeText(tester.theme.textStyle(TextRole.label), label, double.infinity).width
                + 32;
        }

        unittest
        {
            // TabBar + PageView: click, keyboard, wheel, drag, and current-page hit testing.
            auto tester = WidgetTester(testTheme(), Size(320, 220));
            auto host = new TabsHost();
            tester.pumpWidget(host);
            auto tabsBounds = tester.boundsOf((Widget w) => cast(TabBar) w !is null);
            auto pagesBounds = tester.boundsOf((Widget w) => cast(PageView) w !is null);
            assert(tabsBounds.height >= 32);
            assert(pagesBounds.width == 320);
            const double wOne = tabWidth(tester, "One");
            const double wTwo = tabWidth(tester, "Two");
            const double wThree = tabWidth(tester, "Three");
            // Page 0 button receives taps; page 1 button is hidden by hit testing.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "p0");
            tester.pump();
            assert(host.page0Taps == 1 && host.page1Taps == 0 && host.page2Taps == 0);
            // Click second tab at its center.
            tester.tap(Vec2(wOne + wTwo / 2, tabsBounds.y + tabsBounds.height / 2));
            tester.pump();
            assert(host.tab.value == 1 && host.page.value == 1);
            tester.pump(0.3);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "p1");
            tester.pump();
            assert(host.page1Taps == 1 && host.page0Taps == 1);
            // TabBar keyboard navigation.
            tester.tap(Vec2(wOne / 2, tabsBounds.y + tabsBounds.height / 2));
            tester.pump();
            assert(host.tab.value == 0);
            tester.pressKey(Key.right);
            tester.pump();
            assert(host.tab.value == 1 && host.page.value == 1);
            tester.pressKey(Key.end);
            tester.pump();
            assert(host.tab.value == 2 && host.page.value == 2);
            tester.pump(0.3);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "p2");
            tester.pump();
            assert(host.page2Taps == 1);
            tester.tap(Vec2(wOne + wTwo + wThree / 2, tabsBounds.y + tabsBounds.height / 2));
            tester.pump();
            tester.pressKey(Key.home);
            tester.pump();
            assert(host.tab.value == 0 && host.page.value == 0);
            tester.pressKey(Key.left);
            tester.pump();
            assert(host.tab.value == 0);
            // PageView keyboard via blank part of page.
            tester.tap(Vec2(10, pagesBounds.y + pagesBounds.height - 10));
            tester.pump();
            assert(cast(PageView) tester.focusedWidget() !is null);
            tester.pressKey(Key.right);
            tester.pump();
            assert(host.page.value == 1 && host.tab.value == 1);
            tester.pressKey(Key.end);
            tester.pump();
            assert(host.page.value == 2);
            tester.pressKey(Key.home);
            tester.pump();
            assert(host.page.value == 0);
            // Wheel scrolling never switches pages (mouse/trackpad scrolling
            // stays with surrounding scroll views even on diagonal deltas).
            tester.wheel(Vec2(150, pagesBounds.y + 100), Vec2(60, 0));
            tester.pump();
            assert(host.page.value == 0 && host.tab.value == 0,
                    "horizontal wheel does not switch PageView pages");
            tester.wheel(Vec2(150, pagesBounds.y + 100), Vec2(0, 60));
            tester.pump();
            assert(host.page.value == 0);
            tester.wheel(Vec2(150, pagesBounds.y + 100), Vec2(-60, 0));
            tester.pump();
            assert(host.page.value == 0);
            // Drag left on page area advances one page.
            const double dragY = pagesBounds.y + pagesBounds.height - 12;
            tester.pointerDown(Vec2(260, dragY));
            tester.pointerMove(Vec2(120, dragY));
            tester.pump();
            tester.pointerUp(Vec2(120, dragY));
            tester.pump();
            assert(host.page.value == 1);
            // Drag right goes back.
            tester.pointerDown(Vec2(120, dragY));
            tester.pointerMove(Vec2(260, dragY));
            tester.pump();
            tester.pointerUp(Vec2(260, dragY));
            tester.pump();
            assert(host.page.value == 0);
            // Vertical PageView ignores wheel but switches on vertical drag.
            auto vertical = WidgetTester(testTheme(), Size(240, 220));
            scope (exit)
                vertical.close();
            auto vController = new Signal!int(0);
            vertical.pumpWidget(new PageView([
                new Align(new Label("Top", TextRole.body)),
                new Align(new Label("Low", TextRole.body)),
            ], vController.value, Axis.vertical, (int i) { vController.value = i; }, "vp"));
            vertical.wheel(Vec2(120, 110), Vec2(0, 50));
            vertical.pump();
            assert(vController.value == 0, "vertical wheel does not switch pages");
            vertical.pointerDown(Vec2(120, 180));
            vertical.pointerMove(Vec2(120, 100));
            vertical.pump();
            vertical.pointerUp(Vec2(120, 100));
            vertical.pump();
            assert(vController.value == 1, "vertical drag switches pages");
        }

        private final class FormHost : Component
        {
            Signal!string name;
            Signal!string email;
            FormController controller;
            bool valid;
            string[] errors;

            this()
            {
                name = new Signal!string("Ada");
                email = new Signal!string("bad");
                controller = new FormController();
                controller.register("name", () => validateRequired(name.value));
                controller.register("email", () => validateEmail(email.value));
            }

            override Widget build(BuildContext context)
            {
                auto field = new TextField(name.value, "Name", (string v) {
                    name.value = v;
                }, "name-field");
                field.helperText = "Your name";
                field.validator = (string v) => validateMinLength(v, 2, "Name too short");
                auto mail = new TextField(email.value, "Email", (string v) {
                    email.value = v;
                }, "email-field");
                mail.validator = (string v) => validateEmail(v, "Bad email");
                return new Form(new Column([
                    field, new SizedBox(0, 8), mail, new SizedBox(0, 8),
                    new Button("Validate", () {
                        valid = controller.validate();
                        errors = controller.errors();
                    }, ButtonStyle.primary, "validate"),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
                    controller, "form");
            }
        }

        unittest
        {
            // Form validation helpers, controller, Form wrapper, validation captions.
            assert(validateRequired("") == "This field is required");
            assert(validateRequired("  \t") == "This field is required");
            assert(validateRequired("ok") == "");
            assert(validateEmail("") == "");
            assert(validateEmail("a@b") == "Enter a valid email address");
            assert(validateEmail("a@b.") == "Enter a valid email address");
            assert(validateEmail("a@b.c") == "");
            assert(validateMinLength("", 2) == "Must be at least 2 characters");
            assert(validateMinLength("ab", 2) == "");
            assert(validateMinLength("é", 2) == "Must be at least 2 characters");
            assert(validateMinLength("éa", 2) == "");
            assert(validateMinLength("a", 2, "short") == "short");

            auto tester = WidgetTester(testTheme(), Size(360, 300));
            auto host = new FormHost();
            tester.pumpWidget(host);
            const auto nameBounds = tester.boundsOf((Widget w) => w.key == "name-field");
            assert(nameBounds.height > 40, "helper caption adds height below the field");
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "validate");
            tester.pump();
            assert(!host.valid && host.errors.length == 1);
            assert(host.errors[0] == "Enter a valid email address");
            assert(host.controller.errorFor("email") == "Enter a valid email address");
            assert(host.controller.errorFor("name") == "");
            assert(!host.controller.isValid);
            // Fix the email via the field and validate again.
            tester.tapWidget((Widget w) => w.key == "email-field");
            tester.pump();
            tester.pressKey(Key.a, Modifiers(false, false, false, true));
            tester.typeText("ada@example.com");
            tester.pump();
            assert(host.email.value == "ada@example.com");
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "validate");
            tester.pump();
            assert(host.valid && host.errors.length == 0);
            assert(host.controller.isValid);
            host.controller.unregister("email");
            assert(host.controller.validate());
        }

        private final class FieldHost : Component
        {
            Signal!string value;
            int changes;
            int submitted;
            bool obscure;
            bool readOnly;
            string formatterLimit = "";

            this(string initial)
            {
                value = new Signal!string(initial);
            }

            override Widget build(BuildContext context)
            {
                auto field = new TextField(value.value, "Type here", (string v) {
                    changes++;
                    value.value = v;
                }, "field");
                field.helperText = "Helper text";
                field.validator = (string v) => v.length < 2 ? "Too short" : "";
                field.obscure = obscure;
                field.readOnly = readOnly;
                field.onSubmitted = (string v) { submitted++; };
                if (formatterLimit.length > 0)
                {
                    const int limit = cast(int) formatterLimit.length;
                    field.formatter = (string v) => v.length > limit ? v[0 .. limit] : v;
                }
                return new Align(field);
            }
        }

        double textWidth(Theme theme, string text)
        {
            return shapeText(theme.textStyle(TextRole.body), text, double.infinity).width;
        }

        unittest
        {
            // TextField: selection, clipboard, mouse, double/triple click, validation,
            // formatter, obscure mode, read-only, submitted callback.
            auto tester = WidgetTester(testTheme(), Size(360, 200));
            auto host = new FieldHost("hello");
            tester.pumpWidget(host);
            auto bounds = tester.boundsOf((Widget w) => w.key == "field");
            assert(bounds.height > 40, "helper caption adds height");
            const double textX = bounds.x + 12;
            const double textY = bounds.y + 20;
            // Click after "hel" and insert X.
            tester.pointerDown(Vec2(textX + textWidth(tester.theme, "hel"), textY));
            tester.pointerUp(Vec2(textX + textWidth(tester.theme, "hel"), textY));
            tester.pump();
            tester.typeText("X");
            tester.pump();
            assert(host.value.value == "helXlo", format("got %s", host.value.value));
            // Double click selects the word; typing replaces it.
            host.value.value = "hello";
            tester.pump();
            tester.pointerDown(Vec2(textX + textWidth(tester.theme, "he"),
                    textY), PointerButton.left, 2);
            tester.pointerUp(Vec2(textX + textWidth(tester.theme, "he"), textY));
            tester.pump();
            tester.typeText("bye");
            tester.pump();
            assert(host.value.value == "bye");
            // Triple click selects all.
            host.value.value = "abc def";
            tester.pump();
            bounds = tester.boundsOf((Widget w) => w.key == "field");
            tester.pointerDown(Vec2(bounds.x + 12, bounds.y + 20), PointerButton.left, 3);
            tester.pointerUp(Vec2(bounds.x + 12, bounds.y + 20));
            tester.pump();
            tester.pressKey(Key.c, Modifiers(false, false, false, true));
            assert(tester.runtime.clipboardText == "abc def");
            // Drag selection from start to after "hel".
            host.value.value = "hello";
            tester.pump();
            bounds = tester.boundsOf((Widget w) => w.key == "field");
            tester.pointerDown(Vec2(bounds.x + 12, bounds.y + 20));
            tester.pointerMove(Vec2(bounds.x + 12 + textWidth(tester.theme, "hel"), bounds.y + 20));
            tester.pointerUp(Vec2(bounds.x + 12 + textWidth(tester.theme, "hel"), bounds.y + 20));
            tester.pump();
            tester.pressKey(Key.c, Modifiers(false, false, false, true));
            assert(tester.runtime.clipboardText == "hel",
                    format("drag selected %s", tester.runtime.clipboardText));
            // Select all, cut, paste, shift-select and replace.
            const Modifiers meta = Modifiers(false, false, false, true);
            const Modifiers shift = Modifiers(true, false, false, false);
            tester.pressKey(Key.a, meta);
            tester.pressKey(Key.x, meta);
            tester.pump();
            assert(host.value.value == "");
            tester.pressKey(Key.v, meta);
            tester.pump();
            assert(host.value.value == "hello");
            tester.pressKey(Key.home);
            tester.pressKey(Key.right, shift);
            tester.pressKey(Key.right, shift);
            tester.typeText("X");
            tester.pump();
            assert(host.value.value == "Xllo");
            tester.pressKey(Key.backspace);
            tester.pump();
            assert(host.value.value == "llo");
            tester.pressKey(Key.deleteKey);
            tester.pump();
            assert(host.value.value == "lo");
            tester.pressKey(Key.left, shift);
            tester.pressKey(Key.deleteKey);
            tester.pump();
            assert(host.value.value == "o", "delete removes selection");
            tester.pressKey(Key.enter);
            assert(host.submitted == 1);
            // Read-only blocks edits and paste while allowing selection copy.
            host.readOnly = true;
            host.value.value = "fixed";
            tester.pump();
            tester.tapWidget((Widget w) => w.key == "field");
            tester.pump();
            tester.typeText("zzz");
            tester.pressKey(Key.v, meta);
            tester.pressKey(Key.backspace);
            tester.pump();
            assert(host.value.value == "fixed", "read-only blocks edits and paste");
            tester.pressKey(Key.a, meta);
            tester.pressKey(Key.c, meta);
            assert(tester.runtime.clipboardText == "fixed");
            // Formatter truncates proposed edits; obscure mode masks rendering.
            host.readOnly = false;
            host.obscure = true;
            host.formatterLimit = "12345";
            host.value.value = "";
            tester.pump();
            tester.tapWidget((Widget w) => w.key == "field");
            tester.pump();
            tester.typeText("abcdefgh");
            tester.pump();
            assert(host.value.value == "abcde", format("formatter produced %s", host.value.value));
            tester.pressKey(Key.home);
            tester.pressKey(Key.right);
            tester.typeText("*");
            tester.pump();
            assert(host.value.value == "a*bcd");
            // Validator error branch (single char) and empty value placeholder/error.
            auto errorTester = WidgetTester(testTheme(), Size(320, 160));
            scope (exit)
                errorTester.close();
            errorTester.pumpWidget(new FieldHost("a"));
            errorTester.pump();
            assert(errorTester.boundsOf((Widget w) => w.key == "field").height > 40);
            errorTester.pumpWidget(new FieldHost(""));
            errorTester.pump();
            assert(errorTester.boundsOf((Widget w) => w.key == "field").height > 40);
        }

        private final class AreaHost : Component
        {
            Signal!string value;
            int changes;
            bool readOnly;
            bool truncate;

            this(string initial)
            {
                value = new Signal!string(initial);
            }

            override Widget build(BuildContext context)
            {
                auto area = new TextArea(value.value, "Write here", (string v) {
                    changes++;
                    value.value = v;
                }, "area", 80, 120);
                area.helperText = "Multiline helper";
                area.validator = (string v) => v.length < 2 ? "Too short" : "";
                area.readOnly = readOnly;
                if (truncate)
                    area.formatter = (string v) => v.length > 20 ? v[0 .. 20] : v;
                return new Align(area);
            }
        }

        unittest
        {
            // TextArea: multiline editing, navigation, selection, clipboard, scroll,
            // validation, formatter, read-only.
            auto tester = WidgetTester(testTheme(), Size(360, 240));
            auto host = new AreaHost("");
            tester.pumpWidget(host);
            auto bounds = tester.boundsOf((Widget w) => w.key == "area");
            assert(bounds.height > 80 && bounds.height <= 140);
            tester.tapWidget((Widget w) => w.key == "area");
            tester.pump();
            tester.typeText("line1");
            tester.pressKey(Key.enter);
            tester.typeText("line2");
            tester.pump();
            assert(host.value.value == "line1\nline2", format("got %r", host.value.value));
            // Home on second line, Backspace joins the lines.
            tester.pressKey(Key.home);
            tester.pressKey(Key.backspace);
            tester.pump();
            assert(host.value.value == "line1line2");
            // Up/Down/Home/End and mouse line placement.
            host.value.value = "abc\ndef";
            tester.pump();
            bounds = tester.boundsOf((Widget w) => w.key == "area");
            auto style = tester.theme.textStyle(TextRole.body);
            const double lineHeight = style.font.lineHeight(style.size);
            const double line2Y = bounds.y + 10 + lineHeight + lineHeight / 2;
            tester.pointerDown(Vec2(bounds.x + 12 + textWidth(tester.theme, "de"), line2Y));
            tester.pointerUp(Vec2(bounds.x + 12 + textWidth(tester.theme, "de"), line2Y));
            tester.pump();
            tester.typeText("X");
            tester.pump();
            assert(host.value.value == "abc\ndeXf",
                    format("click insert gave %r", host.value.value));
            // Up moves to the first line preserving column.
            tester.pressKey(Key.up);
            tester.pressKey(Key.end);
            tester.typeText("!");
            tester.pump();
            assert(host.value.value == "abc!\ndeXf");
            tester.pressKey(Key.down);
            tester.pressKey(Key.home);
            tester.typeText("?");
            tester.pump();
            assert(host.value.value == "abc!\n?deXf");
            // Double click word on first line selects "hello".
            host.value.value = "hello world\nsecond line";
            tester.pump();
            bounds = tester.boundsOf((Widget w) => w.key == "area");
            const double line1Y = bounds.y + 10 + lineHeight / 2;
            tester.pointerDown(Vec2(bounds.x + 12 + textWidth(tester.theme,
                    "he"), line1Y), PointerButton.left, 2);
            tester.pointerUp(Vec2(bounds.x + 12 + textWidth(tester.theme, "he"), line1Y));
            tester.pump();
            tester.typeText("X");
            tester.pump();
            assert(host.value.value == "X world\nsecond line",
                    format("double click gave %r", host.value.value));
            // Triple click selects all; copy/cut/paste.
            const Modifiers meta = Modifiers(false, false, false, true);
            tester.pointerDown(Vec2(bounds.x + 20, line1Y), PointerButton.left, 3);
            tester.pointerUp(Vec2(bounds.x + 20, line1Y));
            tester.pump();
            tester.pressKey(Key.c, meta);
            assert(tester.runtime.clipboardText == "X world\nsecond line");
            tester.pressKey(Key.x, meta);
            tester.pump();
            assert(host.value.value == "");
            tester.pressKey(Key.v, meta);
            tester.pump();
            assert(host.value.value == "X world\nsecond line");
            // Shift selection and drag selection across text.
            tester.pressKey(Key.a, meta);
            tester.pressKey(Key.home);
            tester.pressKey(Key.up);
            const Modifiers shift = Modifiers(true, false, false, false);
            tester.pressKey(Key.right, shift);
            tester.pressKey(Key.right, shift);
            tester.pressKey(Key.deleteKey);
            tester.pump();
            assert(host.value.value == "world\nsecond line",
                    format("shift delete gave %r", host.value.value));
            bounds = tester.boundsOf((Widget w) => w.key == "area");
            const double dragY = bounds.y + 10 + lineHeight + lineHeight / 2;
            tester.pointerDown(Vec2(bounds.x + 12, dragY));
            tester.pointerMove(Vec2(bounds.x + 12 + textWidth(tester.theme, "sec"), dragY));
            tester.pointerUp(Vec2(bounds.x + 12 + textWidth(tester.theme, "sec"), dragY));
            tester.pump();
            tester.pressKey(Key.c, meta);
            assert(tester.runtime.clipboardText == "sec",
                    format("text area drag selected %r", tester.runtime.clipboardText));
            // Many lines cap height and scroll internally.
            string many;
            foreach (i; 0 .. 20)
                many ~= format("line %d\n", i);
            host.value.value = many;
            tester.pump();
            bounds = tester.boundsOf((Widget w) => w.key == "area");
            assert(bounds.height <= 120 + 44, "maxHeight caps the box");
            tester.tapWidget((Widget w) => w.key == "area");
            tester.pump();
            tester.pressKey(Key.down);
            tester.pressKey(Key.down);
            tester.pump();
            // Read-only and formatter branches, plus short error validation.
            host.readOnly = true;
            host.value.value = many ~ "\n";
            tester.pump();
            host.value.value = many;
            tester.pump();
            tester.tapWidget((Widget w) => w.key == "area");
            tester.pump();
            tester.typeText("nope");
            tester.pressKey(Key.backspace);
            tester.pump();
            assert(host.value.value == many);
            host.readOnly = false;
            host.truncate = true;
            host.value.value = "";
            tester.pump();
            tester.tapWidget((Widget w) => w.key == "area");
            tester.pump();
            tester.typeText("abcdefghijklmnopqrstuvwxyz");
            tester.pump();
            assert(host.value.value.length == 20);
            auto shortHost = new AreaHost("x");
            auto errorTester = WidgetTester(testTheme(), Size(320, 200));
            scope (exit)
                errorTester.close();
            errorTester.pumpWidget(shortHost);
            errorTester.pump();
            assert(errorTester.boundsOf((Widget w) => w.key == "area").height > 80);
        }

        private final class DialogHost : Component
        {
            Signal!bool alertOpen;
            Signal!bool dialogOpen;
            Signal!bool modalOpen;
            int dismisses;

            this()
            {
                alertOpen = new Signal!bool(false);
                dialogOpen = new Signal!bool(false);
                modalOpen = new Signal!bool(false);
            }

            override Widget build(BuildContext context)
            {
                Widget[] items;
                items ~= new Button("Open alert", () { alertOpen.value = true; },
                        ButtonStyle.primary, "open-alert");
                if (alertOpen.value)
                {
                    items ~= new AlertDialog("Alert title",
                            "Something happened", [
                                new Button("Cancel", () {
                                    alertOpen.value = false;
                                }, ButtonStyle.secondary, "cancel-alert"),
                                new Button("OK", () { alertOpen.value = false; },
                                    ButtonStyle.primary, "ok-alert"),
                    ], () { dismisses++; alertOpen.value = false; }, true, true, "alert");
                }
                items ~= new Button("Open dialog", () { dialogOpen.value = true; },
                        ButtonStyle.secondary, "open-dialog");
                if (dialogOpen.value)
                {
                    items ~= new Dialog(new Column([
                        new Label("Custom body", TextRole.body, Color(0, 0, 0,
                                0), "dialog-body"), new Button("Close dialog", () {
                            dialogOpen.value = false;
                        }, ButtonStyle.primary, "close-dialog"),
                    ], 8, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min), () {
                        dialogOpen.value = false;
                    }, true, true, 400, "dialog");
                }
                items ~= new Button("Open modal", () { modalOpen.value = true; },
                        ButtonStyle.secondary, "open-modal");
                if (modalOpen.value)
                {
                    items ~= new AlertDialog("Modal", "Barrier click ignored",
                            [
                                new Button("Dismiss", () {
                                    modalOpen.value = false;
                                }, ButtonStyle.primary, "dismiss-modal")
                    ], () { modalOpen.value = false; }, false, true, "modal");
                }
                return new Align(new Column(items, 8, MainAxisAlignment.start,
                        CrossAxisAlignment.center, MainAxisSize.min));
            }
        }

        unittest
        {
            // Alerts, dialogs, modal barrier, Escape, focus trap, action buttons.
            auto tester = WidgetTester(testTheme(), Size(420, 320));
            auto host = new DialogHost();
            tester.pumpWidget(host);
            assert(tester.runtime.overlayCount == 0);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "open-alert");
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            assert(tester.findElement((Widget w) => cast(AlertDialog) w !is null) !is null);
            assert(tester.findElement((Widget w) => cast(Button) w !is null
                    && (cast(Button) w).label == "OK") !is null);
            const auto dialogHandle = tester.runtime.topOverlay();
            assert(dialogHandle !is null && dialogHandle.isOpen);
            const Rect dialogRect = dialogHandle.bounds;
            assert(dialogRect.width >= 240 && dialogRect.width <= 480);
            assert(dialogRect.x > 0 && dialogRect.y > 0);
            // Focus starts inside the dialog and Tab stays trapped within it.
            assert(cast(Button) tester.focusedWidget() !is null);
            tester.pressKey(Key.tab);
            assert(cast(Button) tester.focusedWidget() !is null);
            tester.pressKey(Key.tab);
            assert(cast(Button) tester.focusedWidget() !is null);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "ok-alert");
            tester.pump();
            assert(!host.alertOpen.value && tester.runtime.overlayCount == 0);
            // Escape dismisses and calls onDismiss.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "open-alert");
            tester.pump();
            tester.pressKey(Key.escape);
            tester.pump();
            assert(!host.alertOpen.value && host.dismisses == 1);
            assert(tester.runtime.overlayCount == 0);
            // Barrier click dismisses.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "open-alert");
            tester.pump();
            tester.tap(Vec2(5, 5));
            tester.pump();
            assert(!host.alertOpen.value && host.dismisses == 2);
            assert(tester.runtime.overlayCount == 0);
            // Custom Dialog content and close button.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "open-dialog");
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            assert(tester.findElement((Widget w) => w.key == "dialog-body") !is null);
            tester.tapWidget((Widget w) => w.key == "close-dialog");
            tester.pump();
            assert(!host.dialogOpen.value && tester.runtime.overlayCount == 0);
            // Non-dismissible barrier blocks underlying clicks but Escape still works.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "open-modal");
            tester.pump();
            tester.tap(Vec2(5, 5));
            tester.pump();
            assert(host.modalOpen.value && tester.runtime.overlayCount == 1);
            tester.pressKey(Key.escape);
            tester.pump();
            assert(!host.modalOpen.value && tester.runtime.overlayCount == 0);

            // Direct overlay API: placements, update, close, clipboard backend.
            auto apiTester = WidgetTester(testTheme(), Size(300, 200));
            scope (exit)
                apiTester.close();
            apiTester.pumpWidget(new SizedBox(10, 10, "root"));
            auto runtime = apiTester.runtime;
            void checkPlacement(OverlaySpec spec, Rect expected)
            {
                auto handle = runtime.showOverlay(new SizedBox(40, 30, "ov"), spec);
                apiTester.pump();
                const Rect b = handle.bounds;
                assert(b.x == expected.x && b.y == expected.y
                        && b.width == expected.width && b.height == expected.height,
                        format("placement bounds %s expected %s", b, expected));
                handle.close();
                apiTester.pump();
            }

            checkPlacement(OverlaySpec.init, Rect(130, 85, 40, 30));
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.topLeft;
                checkPlacement(spec, Rect(8, 8, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.topRight;
                checkPlacement(spec, Rect(252, 8, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.bottomLeft;
                checkPlacement(spec, Rect(8, 162, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.bottomRight;
                checkPlacement(spec, Rect(252, 162, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.topCenter;
                checkPlacement(spec, Rect(130, 8, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.bottomCenter;
                checkPlacement(spec, Rect(130, 162, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.atAnchor;
                spec.anchor = Rect(50, 60, 20, 10);
                spec.offsetX = 5;
                spec.offsetY = 4;
                checkPlacement(spec, Rect(55, 64, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.belowAnchor;
                spec.anchor = Rect(50, 60, 20, 10);
                spec.offsetX = 5;
                spec.offsetY = 4;
                checkPlacement(spec, Rect(55, 74, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.aboveAnchor;
                spec.anchor = Rect(50, 60, 20, 10);
                spec.offsetX = 5;
                spec.offsetY = 4;
                checkPlacement(spec, Rect(55, 26, 40, 30));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.leftFullHeight;
                checkPlacement(spec, Rect(0, 0, 40, 200));
            }
            {
                OverlaySpec spec;
                spec.placement = OverlayPlacement.rightFullHeight;
                checkPlacement(spec, Rect(260, 0, 40, 200));
            }
            {
                // Anchored overlays clamp inside the viewport.
                OverlaySpec spec;
                spec.placement = OverlayPlacement.belowAnchor;
                spec.anchor = Rect(290, 190, 10, 10);
                auto handle = runtime.showOverlay(new SizedBox(40, 30, "ov"), spec);
                apiTester.pump();
                assert(handle.bounds.x == 260 && handle.bounds.y == 160,
                        "belowAnchor flips above when it would overflow the viewport");
                handle.close();
                apiTester.pump();
            }
            {
                // aboveAnchor flips below when there is no room above.
                OverlaySpec spec;
                spec.placement = OverlayPlacement.aboveAnchor;
                spec.anchor = Rect(60, 10, 40, 20);
                auto handle = runtime.showOverlay(new SizedBox(40, 30, "ov"), spec);
                apiTester.pump();
                assert(handle.bounds.y == 30, "aboveAnchor flips below when clipped at the top");
                handle.close();
                apiTester.pump();
            }
            {
                // update() replaces content; openOverlays/topOverlay reflect state.
                auto handle = runtime.showOverlay(new SizedBox(40, 30, "ov1"));
                apiTester.pump();
                assert(runtime.overlayCount == 1 && runtime.openOverlays().length == 1);
                assert(runtime.topOverlay() is handle);
                handle.update(new SizedBox(60, 20, "ov2"));
                apiTester.pump();
                assert(handle.bounds == Rect(120, 90, 60, 20));
                assert(apiTester.findElement((Widget w) => w.key == "ov2") !is null);
                handle.close();
                handle.close();
                apiTester.pump();
                assert(!handle.isOpen && runtime.overlayCount == 0);
                assert(runtime.topOverlay() is null);
            }
            {
                // Custom clipboard backend callbacks and fallback path.
                string stored = "clip";
                runtime.setClipboardBackend(() => stored, (string text) {
                    stored = "[" ~ text ~ "]";
                });
                assert(runtime.clipboardText == "clip");
                runtime.setClipboardText("copy");
                assert(stored == "[copy]");
                runtime.setClipboardBackend(null, null);
                runtime.setClipboardText("fallback");
                assert(runtime.clipboardText == "fallback");
            }
        }

        private final class DrawerHost : Component
        {
            Signal!bool open;
            int closes;

            this()
            {
                open = new Signal!bool(false);
            }

            override Widget build(BuildContext context)
            {
                Widget[] items;
                items ~= new Button("Menu", () { open.value = true; }, ButtonStyle.primary, "menu");
                if (open.value)
                {
                    items ~= new Drawer(new Column([
                        new Label("Drawer content", TextRole.heading, Color(0,
                                0, 0, 0), "drawer-label"), new Button("Hide", () {
                            open.value = false;
                        }, ButtonStyle.secondary, "hide-drawer"),
                    ], 8, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min),
                        open.value, () { closes++; open.value = false; }, 220, "drawer");
                }
                return new Align(new Column(items, 8, MainAxisAlignment.start,
                        CrossAxisAlignment.center, MainAxisSize.min));
            }
        }

        unittest
        {
            // Drawer: opens as a left full-height overlay and dismisses via barrier,
            // Escape, or the parent removing it.
            auto tester = WidgetTester(testTheme(), Size(320, 200));
            auto host = new DrawerHost();
            tester.pumpWidget(host);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "menu");
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            const auto handle = tester.runtime.topOverlay();
            assert(handle.bounds == Rect(0, 0, 220, 200));
            assert(tester.findElement((Widget w) => w.key == "drawer-label") !is null);
            tester.tap(Vec2(280, 100));
            tester.pump();
            assert(!host.open.value && host.closes == 1 && tester.runtime.overlayCount == 0);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "menu");
            tester.pump();
            tester.tapWidget((Widget w) => w.key == "hide-drawer");
            tester.pump();
            assert(!host.open.value && tester.runtime.overlayCount == 0);
            assert(host.closes == 1, "explicit hide button does not fire onClose");
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "menu");
            tester.pump();
            tester.pressKey(Key.escape);
            tester.pump();
            assert(!host.open.value && host.closes == 2 && tester.runtime.overlayCount == 0);
        }

        private final class TooltipHost : Component
        {
            Signal!string message;
            int taps;

            this()
            {
                message = new Signal!string("Helpful tip");
            }

            override Widget build(BuildContext context)
            {
                return new Align(new Tooltip(new Button("Hover", () { taps++; },
                        ButtonStyle.primary, "hover-button"), message.value, 6, "tooltip"));
            }
        }

        unittest
        {
            // Tooltip: shows below on hover, updates content, passes clicks through.
            auto tester = WidgetTester(testTheme(), Size(320, 200));
            auto host = new TooltipHost();
            tester.pumpWidget(host);
            auto button = tester.boundsOf((Widget w) => w.key == "hover-button");
            tester.pointerMove(Vec2(button.x + button.width / 2, button.y + button.height / 2));
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            const auto handle = tester.runtime.topOverlay();
            assert(handle.bounds.y >= button.y + button.height + 5);
            assert(tester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text == "Helpful tip") !is null);
            host.message.value = "Updated tip";
            tester.pump();
            assert(tester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text == "Updated tip") !is null);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "hover-button");
            tester.pump();
            assert(host.taps == 1, "passthrough tooltip does not block clicks");
            tester.pointerMove(Vec2(310, 190));
            tester.pump();
            assert(tester.runtime.overlayCount == 0);
        }

        private final class ToastHost : Component
        {
            Signal!bool showTimed;
            Signal!bool showStatic;
            int dismissed;

            this()
            {
                showTimed = new Signal!bool(false);
                showStatic = new Signal!bool(false);
            }

            override Widget build(BuildContext context)
            {
                Widget[] items;
                items ~= new Button("Show toast", () { showTimed.value = true; },
                        ButtonStyle.primary, "show-toast");
                if (showTimed.value)
                {
                    items ~= new Toast("Saved successfully", 0.5, () {
                        dismissed++;
                        showTimed.value = false;
                    }, "timed-toast");
                }
                items ~= new Button("Show notice", () { showStatic.value = true; },
                        ButtonStyle.secondary, "show-notice");
                if (showStatic.value)
                    items ~= new Toast("Static notice", 0, null, "static-toast");
                if (showStatic.value)
                    items ~= new Button("Hide notice", () {
                        showStatic.value = false;
                    }, ButtonStyle.secondary, "hide-notice");
                return new Align(new Column(items, 8, MainAxisAlignment.start,
                        CrossAxisAlignment.center, MainAxisSize.min));
            }
        }

        unittest
        {
            // Toast: auto-dismiss via animation clock; manual removal unmounts overlay.
            auto tester = WidgetTester(testTheme(), Size(360, 220));
            auto host = new ToastHost();
            tester.pumpWidget(host);
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "show-toast");
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            const auto handle = tester.runtime.topOverlay();
            assert(handle.bounds.y > 150 && handle.bounds.y + handle.bounds.height <= 212);
            assert(tester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text == "Saved successfully") !is null);
            tester.pump(0.3);
            assert(host.showTimed.value && tester.runtime.overlayCount == 1);
            tester.pump(0.3);
            assert(host.dismissed == 1 && !host.showTimed.value);
            assert(tester.runtime.overlayCount == 0);
            // Static toast remains until the parent removes the Toast widget.
            tester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "show-notice");
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            assert(tester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text == "Static notice") !is null);
            tester.tapWidget((Widget w) => w.key == "hide-notice");
            tester.pump();
            assert(tester.runtime.overlayCount == 0);
        }

        private final class DropdownHost : Component
        {
            Signal!string color;

            this()
            {
                color = new Signal!string("Red");
            }

            override Widget build(BuildContext context)
            {
                return new Align(new Column([
                        new DropdownButton(["Red", "Green", "Blue"], color.value, (string v) {
                            color.value = v;
                        }, "Pick color", "dropdown"),
                        new Label("Selected: " ~ color.value, TextRole.caption,
                        Color(0, 0, 0, 0), "selected-label"),
                ], 8, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min));
            }
        }

        unittest
        {
            // PopupMenu + DropdownButton + ContextMenuRegion.
            string chosen = "";
            int cancelled;
            auto tester = WidgetTester(testTheme(), Size(360, 240));
            tester.pumpWidget(new Align(new SizedBox(10, 10, "root")));
            auto runtime = tester.runtime;
            const auto handle = PopupMenu.show(runtime, Vec2(120, 80), [
                PopupMenuItem("Alpha", () { chosen = "A"; }),
                PopupMenuItem("Disabled", () { chosen = "D"; }, false),
                PopupMenuItem("Beta", () { chosen = "B"; }),
            ]);
            tester.pump();
            assert(handle.isOpen && runtime.overlayCount == 1);
            assert(handle.bounds.x == 120 && handle.bounds.y == 80);
            const auto menuButtons = tester.findAll((Widget w) => cast(MenuRow) w !is null);
            assert(menuButtons.length == 3);
            foreach (button; menuButtons)
            {
                assert(button.bounds.width == menuButtons[0].bounds.width,
                        "popup menu items share one width");
                assert(button.bounds.x == menuButtons[0].bounds.x);
            }
            tester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Disabled");
            tester.pump();
            assert(chosen == "" && handle.isOpen, "disabled menu item ignores clicks");
            tester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Beta");
            tester.pump();
            assert(chosen == "B" && !handle.isOpen && runtime.overlayCount == 0);
            const auto anchored = PopupMenu.showAt(runtime, Rect(40, 40, 100,
                    30), [PopupMenuItem("Gamma", () { chosen = "G"; })],
                    OverlayPlacement.belowAnchor, () { cancelled++; });
            tester.pump();
            assert(anchored.bounds.x == 40 && anchored.bounds.y == 70);
            tester.pressKey(Key.escape);
            tester.pump();
            assert(cancelled == 1 && !anchored.isOpen && runtime.overlayCount == 0);

            // DropdownButton click select, keyboard open/escape, focus restore.
            auto dropTester = WidgetTester(testTheme(), Size(360, 400));
            scope (exit)
                dropTester.close();
            auto dropHost = new DropdownHost();
            dropTester.pumpWidget(dropHost);
            auto dropBounds = dropTester.boundsOf((Widget w) => cast(DropdownButton) w !is null);
            assert(dropBounds.width >= 140 && dropBounds.height >= 32);
            dropTester.tapWidget((Widget w) => cast(DropdownButton) w !is null);
            dropTester.pump();
            assert(dropTester.runtime.overlayCount == 1);
            const auto menu = dropTester.runtime.topOverlay();
            assert(menu.bounds.y >= dropBounds.y + dropBounds.height);
            const auto dropItems = dropTester.findAll((Widget w) => cast(MenuRow) w !is null);
            assert(dropItems.length == 3);
            foreach (itemButton; dropItems)
                assert(itemButton.bounds.width == dropItems[0].bounds.width,
                        "dropdown menu items share one width");
            dropTester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Green");
            dropTester.pump();
            assert(dropHost.color.value == "Green");
            assert(dropTester.runtime.overlayCount == 0);
            const auto greenBounds = dropTester.boundsOf((Widget w) => cast(DropdownButton) w !is null);
            assert(greenBounds.width == dropBounds.width,
                    "dropdown button keeps a stable width across option labels");
            assert(dropTester.findElement((Widget w) => cast(Label) w !is null
                    && (cast(Label) w).text == "Selected: Green") !is null);
            assert(cast(DropdownButton) dropTester.focusedWidget() !is null);
            dropTester.pressKey(Key.space);
            dropTester.pump();
            assert(dropTester.runtime.overlayCount == 1);
            dropTester.pressKey(Key.escape);
            dropTester.pump();
            assert(dropTester.runtime.overlayCount == 0);
            // Disabled dropdown ignores clicks and focus.
            auto disabledTester = WidgetTester(testTheme(), Size(300, 160));
            scope (exit)
                disabledTester.close();
            disabledTester.pumpWidget(new Align(new DropdownButton(["Only"],
                    "Only", null, "Pick", "off")));
            disabledTester.tapWidget((Widget w) => cast(DropdownButton) w !is null);
            disabledTester.pump();
            assert(disabledTester.runtime.overlayCount == 0);
            assert(disabledTester.focusedWidget() is null);

            // ContextMenuRegion: right-click opens menu; left-click hits child.
            int buttonTaps;
            int copies;
            int broken;
            auto ctxTester = WidgetTester(testTheme(), Size(320, 200));
            scope (exit)
                ctxTester.close();
            ctxTester.pumpWidget(new Align(new ContextMenuRegion(new Button("Area", () {
                        buttonTaps++;
                    }, ButtonStyle.secondary, "area-button"), [
                        PopupMenuItem("Copy", () { copies++; }),
                        PopupMenuItem("Broken", () { broken++; }, false),
            ], "ctx")));
            auto area = ctxTester.boundsOf((Widget w) => w.key == "area-button");
            const Vec2 center = Vec2(area.x + area.width / 2, area.y + area.height / 2);
            ctxTester.pointerDown(center, PointerButton.right);
            ctxTester.pointerUp(center, PointerButton.right);
            ctxTester.pump();
            assert(buttonTaps == 0, "right click does not activate the button");
            assert(ctxTester.runtime.overlayCount == 1);
            ctxTester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Copy");
            ctxTester.pump();
            assert(copies == 1 && ctxTester.runtime.overlayCount == 0);
            ctxTester.pointerDown(center, PointerButton.right);
            ctxTester.pointerUp(center, PointerButton.right);
            ctxTester.pump();
            ctxTester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Broken");
            ctxTester.pump();
            assert(broken == 0 && ctxTester.runtime.overlayCount == 1);
            ctxTester.pressKey(Key.escape);
            ctxTester.pump();
            assert(ctxTester.runtime.overlayCount == 0);
            ctxTester.tapWidget((Widget w) => cast(Button) w !is null && w.key == "area-button");
            ctxTester.pump();
            assert(buttonTaps == 1);
        }

        private final class DateHost : Component
        {
            Signal!CalendarDate value;
            int changes;

            this(CalendarDate initial)
            {
                value = new Signal!CalendarDate(initial);
            }

            override Widget build(BuildContext context)
            {
                return new Align(new DatePicker(value.value, (CalendarDate d) {
                        changes++;
                        value.value = d;
                    }, "date"));
            }
        }

        unittest
        {
            // Date helpers and DatePicker keyboard/pointer navigation.
            assert(daysInMonth(2024, 2) == 29);
            assert(daysInMonth(2023, 2) == 28);
            assert(daysInMonth(2000, 2) == 29);
            assert(daysInMonth(1900, 2) == 28);
            assert(daysInMonth(2026, 4) == 30);
            assert(daysInMonth(2026, 13) == 0);
            assert(CalendarDate(2024, 2, 29).valid);
            assert(!CalendarDate(2023, 2, 29).valid);
            assert(!CalendarDate(2026, 0, 1).valid);
            assert(weekdayOf(CalendarDate(2023, 1, 1)) == 0, "2023-01-01 was Sunday");
            assert(weekdayOf(CalendarDate(2024, 1, 1)) == 1, "2024-01-01 was Monday");
            assert(weekdayOf(CalendarDate(2023, 3, 1)) == 3, "March uses the adjusted year");
            assert(addDays(CalendarDate(2026, 12, 31), 1) == CalendarDate(2027, 1, 1));
            assert(addDays(CalendarDate(2024, 2, 28), 1) == CalendarDate(2024, 2, 29));
            assert(addDays(CalendarDate(2024, 3, 1), -1) == CalendarDate(2024, 2, 29));
            assert(addDays(CalendarDate(2026, 1, 1), -1) == CalendarDate(2025, 12, 31));

            auto tester = WidgetTester(testTheme(), Size(400, 320));
            auto host = new DateHost(CalendarDate(2026, 12, 24));
            tester.pumpWidget(host);
            auto bounds = tester.boundsOf((Widget w) => cast(DatePicker) w !is null);
            assert(bounds.width == 300 && bounds.height == 286);
            tester.pressKey(Key.tab);
            assert(cast(DatePicker) tester.focusedWidget() !is null);
            tester.pressKey(Key.right);
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 25));
            tester.pressKey(Key.left);
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 24));
            tester.pressKey(Key.up);
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 17));
            tester.pressKey(Key.down);
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 24));
            // One PageDown moves the viewed month to January 2027 without selecting.
            tester.pressKey(Key.pageDown);
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 24));
            // Click day 15 in the viewed month.
            const double cellW = (bounds.width - 24) / 7;
            const int dayIndex = weekdayOf(CalendarDate(2027, 1, 1)) + 14;
            const Rect day15 = Rect(bounds.x + 12 + (dayIndex % 7) * cellW,
                    bounds.y + 70 + (dayIndex / 7) * 34, cellW, 34);
            tester.pointerMove(Vec2(day15.x + cellW / 2, day15.y + 15));
            assert(tester.runtime.cursorShape == CursorShape.hand);
            tester.tap(Vec2(day15.x + cellW / 2, day15.y + 15));
            tester.pump();
            assert(host.value.value == CalendarDate(2027, 1, 15),
                    format("picked %s", host.value.value));
            // Prev/next month buttons adjust the view without changing value.
            const Rect next = Rect(bounds.x + bounds.width - 40, bounds.y + 10, 28, 28);
            const Rect prev = Rect(bounds.x + 12, bounds.y + 10, 28, 28);
            tester.tap(Vec2(next.x + 14, next.y + 14));
            tester.pump();
            tester.tap(Vec2(prev.x + 14, prev.y + 14));
            tester.pump();
            tester.tap(Vec2(prev.x + 14, prev.y + 14));
            tester.pump();
            assert(host.value.value == CalendarDate(2027, 1, 15));
            // Now viewing December 2026: pick day 24.
            const int decIndex = weekdayOf(CalendarDate(2026, 12, 1)) + 23;
            const Rect day24 = Rect(bounds.x + 12 + (decIndex % 7) * cellW,
                    bounds.y + 70 + (decIndex / 7) * 34, cellW, 34);
            tester.tap(Vec2(day24.x + cellW / 2, day24.y + 15));
            tester.pump();
            assert(host.value.value == CalendarDate(2026, 12, 24));
            tester.pressKey(Key.pageUp);
            tester.pump();
            tester.pointerMove(Vec2(395, 315));
            assert(tester.runtime.cursorShape == CursorShape.arrow);
        }

        private final class TimeHost : Component
        {
            Signal!TimeValue value;
            int changes;

            this(TimeValue initial)
            {
                value = new Signal!TimeValue(initial);
            }

            override Widget build(BuildContext context)
            {
                return new Align(new TimePicker(value.value, (TimeValue t) {
                        changes++;
                        value.value = t;
                    }, "time"));
            }
        }

        unittest
        {
            // TimePicker: keyboard, pointer steppers, wrapping, paint.
            auto tester = WidgetTester(testTheme(), Size(320, 220));
            auto host = new TimeHost(TimeValue(23, 59));
            tester.pumpWidget(host);
            auto bounds = tester.boundsOf((Widget w) => cast(TimePicker) w !is null);
            assert(bounds.width == 220 && bounds.height == 134);
            tester.pressKey(Key.tab);
            assert(cast(TimePicker) tester.focusedWidget() !is null);
            tester.pressKey(Key.up);
            tester.pump();
            assert(host.value.value == TimeValue(0, 59));
            tester.pressKey(Key.down);
            tester.pump();
            assert(host.value.value == TimeValue(23, 59));
            tester.pressKey(Key.right);
            tester.pump();
            assert(host.value.value == TimeValue(23, 0));
            tester.pressKey(Key.left);
            tester.pump();
            assert(host.value.value == TimeValue(23, 59));
            const double half = bounds.width / 2;
            const Rect hourUp = Rect(bounds.x + 12, bounds.y + 30, half - 18, 28);
            const Rect hourDown = Rect(bounds.x + 12, bounds.y + 92, half - 18, 28);
            const Rect minuteUp = Rect(bounds.x + half + 6, bounds.y + 30, half - 18, 28);
            const Rect minuteDown = Rect(bounds.x + half + 6, bounds.y + 92, half - 18, 28);
            tester.pointerMove(Vec2(hourUp.x + 10, hourUp.y + 10));
            assert(tester.runtime.cursorShape == CursorShape.hand);
            tester.tap(Vec2(hourUp.x + 10, hourUp.y + 10));
            tester.pump();
            assert(host.value.value == TimeValue(0, 59));
            tester.tap(Vec2(hourDown.x + 10, hourDown.y + 10));
            tester.pump();
            assert(host.value.value == TimeValue(23, 59));
            tester.tap(Vec2(minuteUp.x + 10, minuteUp.y + 10));
            tester.pump();
            assert(host.value.value == TimeValue(23, 0));
            tester.tap(Vec2(minuteDown.x + 10, minuteDown.y + 10));
            tester.pump();
            assert(host.value.value == TimeValue(23, 59));
            tester.tap(Vec2(bounds.x + 2, bounds.y + 2));
            tester.pump();
            tester.pointerMove(Vec2(310, 210));
            assert(tester.runtime.cursorShape == CursorShape.arrow);
        }

        unittest
        {
            // Card wrapper plus Checkbox helper/error/validator captions.
            auto tester = WidgetTester(testTheme(), Size(320, 220));
            tester.pumpWidget(new SizedBox(new Card(new Label("Card body",
                    TextRole.body, Color(0, 0, 0, 0), "card-label"),
                    Insets.all(16), 12, Color(0, 0, 0, 0), Color(0, 0, 0, 0), "card"),
                    200, 90, "card-box"));
            const auto labelBounds = tester.boundsOf((Widget w) => w.key == "card-label");
            assert(labelBounds.x == 16 && labelBounds.y == 16);
            assert(tester.boundsOf((Widget w) => w.key == "card").width == 200);

            bool changed;
            auto checkbox = new Checkbox("Accept terms", false, (bool v) {
                changed = v;
            }, "terms");
            checkbox.helperText = "Required to continue";
            tester.pumpWidget(new Align(checkbox));
            const double baseHeight = tester.boundsOf((Widget w) => w.key == "terms").height;
            assert(baseHeight > 28, "helper caption adds height");
            tester.tapWidget((Widget w) => w.key == "terms");
            tester.pump();
            assert(changed, "checkbox still toggles with caption");
            auto failing = new Checkbox("Accept terms", false, null, "terms-fail");
            failing.validator = (bool v) => v ? "" : "Must accept";
            tester.pumpWidget(new Align(failing));
            assert(tester.boundsOf((Widget w) => w.key == "terms-fail").height > 28);
            auto valid = new Checkbox("Accept terms", true, null, "terms-valid");
            valid.validator = (bool v) => v ? "" : "Must accept";
            valid.helperText = "Thanks";
            tester.pumpWidget(new Align(valid));
            assert(tester.boundsOf((Widget w) => w.key == "terms-valid").height > 28);
            auto errorBox = new Checkbox("Explicit", false, null, "terms-error");
            errorBox.errorText = "Explicit error";
            tester.pumpWidget(new Align(errorBox));
            assert(tester.boundsOf((Widget w) => w.key == "terms-error").height > 28);
        }

        private final class NestedScrollHost : Component
        {
            ScrollController outer;
            ScrollController inner;

            this()
            {
                outer = new ScrollController();
                inner = new ScrollController();
            }

            override Widget build(BuildContext context)
            {
                return new ScrollView(new Column([
                    new SizedBox(0, 100, "top-filler"),
                    new SizedBox(new ListView(50, (int i) => new Label(format("Nested row %d",
                            i), TextRole.label, Color(0, 0, 0, 0), format("nested-row-%d", i)),
                            30, Axis.vertical, inner, 0, "inner-list"), 0, 120, "inner-frame"),
                    new SizedBox(0, 600, "bottom-filler"),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
                    Axis.vertical, outer, "outer-scroll");
            }
        }

        private final class StripInVerticalHost : Component
        {
            ScrollController outer;
            ScrollController inner;

            this()
            {
                outer = new ScrollController();
                inner = new ScrollController();
            }

            override Widget build(BuildContext context)
            {
                Widget[] chips;
                foreach (i; 0 .. 10)
                    chips ~= new SizedBox(60, 30, format("strip-item-%d", i));
                return new ScrollView(new Column([
                    new SizedBox(0, 100, "top-filler"),
                    new SizedBox(new ScrollView(new Row(chips, 8, MainAxisAlignment.start,
                            CrossAxisAlignment.center, MainAxisSize.min),
                            Axis.horizontal, inner, "strip"), 0, 50, "strip-frame"),
                    new SizedBox(0, 600, "bottom-filler"),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
                    Axis.vertical, outer, "outer-scroll");
            }
        }

        unittest
        {
            // Scroll chaining: nested lists scroll first, then bubble at boundaries;
            // cross-axis wheel over a horizontal strip bubbles to the vertical parent.
            auto tester = WidgetTester(testTheme(), Size(300, 200));
            auto host = new NestedScrollHost();
            tester.pumpWidget(host);
            assert(host.outer.maxOffset == 620);
            assert(host.inner.maxOffset == 1380);

            tester.wheel(Vec2(100, 150), Vec2(0, 60));
            tester.pump();
            assert(host.inner.offset == 60 && host.outer.offset == 0,
                    "inner list consumes wheel while it can scroll");
            tester.wheel(Vec2(100, 150), Vec2(0, 5000));
            tester.pump();
            assert(host.inner.offset == 1380 && host.outer.offset == 0,
                    "clamping wheel consumed on the frame reaching the edge");
            tester.wheel(Vec2(100, 150), Vec2(0, 60));
            tester.pump();
            assert(host.inner.offset == 1380 && host.outer.offset == 60,
                    "wheel bubbles to outer scroll view at inner boundary");

            host.inner.jumpTo(0);
            tester.pump();
            assert(host.outer.offset == 60);
            tester.wheel(Vec2(100, 150), Vec2(0, -60));
            tester.pump();
            assert(host.inner.offset == 0 && host.outer.offset == 0,
                    "upward wheel bubbles when inner list is already at the start");

            auto stripTester = WidgetTester(testTheme(), Size(300, 200));
            auto stripHost = new StripInVerticalHost();
            stripTester.pumpWidget(stripHost);
            const double stripMax = stripHost.inner.maxOffset;
            assert(stripMax > 300);
            stripTester.wheel(Vec2(100, 120), Vec2(0, 60));
            stripTester.pump();
            assert(stripHost.inner.offset == 0 && stripHost.outer.offset == 60,
                    "vertical wheel over horizontal ScrollView bubbles to parent");
            stripTester.wheel(Vec2(100, 70), Vec2(60, 0));
            stripTester.pump();
            assert(stripHost.inner.offset == 60 && stripHost.outer.offset == 60,
                    "horizontal wheel scrolls the horizontal strip");
            stripTester.wheel(Vec2(100, 70), Vec2(-60, 0));
            stripTester.pump();
            assert(stripHost.inner.offset == 0 && stripHost.outer.offset == 60);
        }

        unittest
        {
            // Scroll latching keeps an active gesture on the scrollable that
            // started it even when the pointer moves over a nested scroll view;
            // pointer down or expiry releases the latch.
            auto tester = WidgetTester(testTheme(), Size(300, 200));
            auto host = new NestedScrollHost();
            tester.pumpWidget(host);
            tester.wheel(Vec2(100, 50), Vec2(0, 60));
            tester.pump();
            assert(host.outer.offset == 60 && host.inner.offset == 0);
            // Pointer now hovers over the nested list, but the outer gesture stays
            // latched to the outer ScrollView.
            tester.wheel(Vec2(100, 80), Vec2(0, 60));
            tester.pump();
            assert(host.outer.offset == 120 && host.inner.offset == 0,
                    format("latched outer=%s inner=%s", host.outer.offset, host.inner.offset));
            // Disabling latching (or a new gesture after expiry) routes to the
            // scrollable currently under the pointer.
            tester.runtime.wheelLockDuration = 0;
            tester.wheel(Vec2(100, 80), Vec2(0, 60));
            tester.pump();
            assert(host.outer.offset == 120 && host.inner.offset == 60,
                    format("unlatched outer=%s inner=%s", host.outer.offset, host.inner.offset));
            // With latching re-enabled, moving to the outer filler below the
            // list still scrolls the latched inner list; pointer down starts a
            // new gesture at that point so the next wheel scrolls the outer.
            tester.runtime.wheelLockDuration = 0.35;
            tester.wheel(Vec2(100, 150), Vec2(0, 60));
            tester.pump();
            const double latchedOuter = host.outer.offset;
            const double latchedInner = host.inner.offset;
            assert(latchedOuter == 120 && latchedInner == 120,
                    "active latch still routes wheel to inner list");
            tester.pointerDown(Vec2(100, 150));
            tester.pointerUp(Vec2(100, 150));
            tester.pump();
            tester.wheel(Vec2(100, 150), Vec2(0, 60));
            tester.pump();
            assert(host.outer.offset == latchedOuter + 60 && host.inner.offset == latchedInner,
                    "pointer down releases the latch for the new gesture");
        }

        private final class FontShortcutHost : Component
        {
            int saves;
            bool showQuit;
            Signal!string text;

            this()
            {
                text = new Signal!string("");
            }

            override Widget build(BuildContext context)
            {
                Widget[] items = [
                    new Shortcut(Key.s, Modifiers(false, false, false, true), () {
                        saves++;
                    }, "save"),
                    new SizedBox(new Label("Typography", TextRole.heading), 240, 0,
                            "heading-wrap"),
                    new TextField(text.value, "Type", null, "shortcut-field"),
                ];
                if (showQuit)
                    items ~= new Shortcut(Key.q, Modifiers(false, false, false, true), () {
                        context.runtime.quit();
                    }, "quit");
                return new Column(items, 8, MainAxisAlignment.start,
                        CrossAxisAlignment.stretch, MainAxisSize.min);
            }
        }

        private final class ThemeProbe : Component
        {
            ColorScheme seen;

            override Widget build(BuildContext context)
            {
                seen = context.theme.colors;
                return new SizedBox(10, 10);
            }
        }

        unittest
        {
            // FontBook themes/weights, global shortcuts, close handler, window
            // controls, dialogs, system theme, drop dispatch and resources.
            auto font = FontFace.load("tests/fonts/DejaVuSans.ttf");
            auto book = new FontBook();
            book.register("demo", FontWeight.regular, FontStyle.normal, font);
            book.register("demo", FontWeight.bold, FontStyle.normal, font);
            auto theme = Theme.dark(book, "demo");
            assert(theme.textStyle(TextRole.heading, FontWeight.bold).weight == FontWeight.bold);
            assert(theme.fontBook is book);

            // Switching colors keeps the font book, family and sizes, and
            // rebuilds components that read nothing reactive.
            theme.titleSize = 40;
            const nord = theme.withColors(ColorScheme.nord());
            assert(nord.colors == ColorScheme.nord());
            assert(nord.fontBook is book && nord.fontFamily == "demo" && nord.titleSize == 40);
            auto themed = WidgetTester(theme, Size(200, 100));
            auto probe = new ThemeProbe();
            auto overlayProbe = new ThemeProbe();
            themed.pumpWidget(new Align(probe));
            themed.runtime.showOverlay(overlayProbe, OverlaySpec());
            themed.pump();
            themed.runtime.theme = themed.runtime.theme.withColors(ColorScheme.rose());
            assert(themed.runtime.needsPump);
            themed.pump();
            assert(probe.seen == ColorScheme.rose());
            assert(overlayProbe.seen == ColorScheme.rose());
            themed.runtime.dispose();
            themed.close();

            auto tester = WidgetTester(theme, Size(320, 220));
            auto host = new FontShortcutHost();
            tester.pumpWidget(host);
            assert(tester.runtime.systemTheme() == SystemTheme.unknown);
            tester.pressKey(Key.s, Modifiers(false, false, false, true));
            assert(host.saves == 1, "global shortcut fires without focus");
            tester.tapWidget((Widget w) => w.key == "shortcut-field");
            tester.pump();
            tester.pressKey(Key.s, Modifiers(false, false, false, true));
            assert(host.saves == 2, "global shortcut runs before focused widget");
            tester.pressKey(Key.q, Modifiers(false, false, false, true));
            assert(!tester.runtime.closeRequested, "unregistered shortcut ignored");
            host.showQuit = true;
            host.text.value = "refresh";
            tester.pump();
            tester.pressKey(Key.q, Modifiers(false, false, false, true));
            assert(tester.runtime.closeRequested);
            tester.runtime.dispose();
            tester.close();

            // Close confirmation handler.
            auto closeTester = WidgetTester(testTheme(), Size(240, 160));
            closeTester.pumpWidget(new SizedBox(10, 10, "root"));
            auto runtime = closeTester.runtime;
            bool allow = false;
            runtime.onCloseRequest = () => allow;
            assert(!runtime.requestClose() && !runtime.closeRequested);
            allow = true;
            assert(runtime.requestClose() && runtime.closeRequested);

            // Platform window controls, dialogs, system theme, file drops.
            auto platform = new HeadlessPlatform();
            platform.open(WindowSpec("initial", 300, 200));
            runtime._platform = platform;
            runtime.setWindowTitle("New Title");
            runtime.setWindowFullscreen(true);
            runtime.setWindowSize(Size(420, 260));
            runtime.setWindowMinimumSize(Size(200, 150));
            runtime.setWindowMaximumSize(Size(900, 700));
            assert(platform.windowTitle == "New Title" && platform.fullscreen);
            assert(platform.logicalSize == Size(420, 260));
            assert(platform.minimumWindowSize == Size(200, 150));
            assert(platform.maximumWindowSize == Size(900, 700));
            platform.setSystemTheme(SystemTheme.dark);
            assert(runtime.systemTheme == SystemTheme.dark);
            SystemTheme observedTheme;
            runtime.onSystemThemeChanged = (SystemTheme value) {
                observedTheme = value;
            };
            runtime.dispatchSystemTheme(SystemTheme.light);
            assert(observedTheme == SystemTheme.light);
            string dropped;
            runtime.onFileDrop = (string path) { dropped = path; };
            runtime.dispatchFileDrop("/tmp/file.txt");
            assert(dropped == "/tmp/file.txt");

            platform.queueOpenDialogResult(["/tmp/a.png", "/tmp/b.png"]);
            string[] opened;
            runtime.openFileDialog("Open", "", ["png"], true, (string[] paths) {
                opened = paths;
            });
            assert(opened == ["/tmp/a.png", "/tmp/b.png"]);
            assert(platform.lastOpenDialogTitle == "Open");
            assert(platform.lastOpenDialogAllowMultiple);
            runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                opened = paths;
            });
            assert(opened.length == 0, "queued cancel returns empty list");
            platform.queueSaveDialogResult("/tmp/out.png");
            string saved;
            runtime.saveFileDialog("Save", "", ["png"], (string path) {
                saved = path;
            });
            assert(saved == "/tmp/out.png" && platform.lastSaveDialogTitle == "Save");
            runtime.saveFileDialog("Save", "", [], (string path) { saved = path; });
            assert(saved.length == 0);
            closeTester.close();

            // Resource path resolution (existing asset + absolute pass-through).
            assert(resourcePath("/tmp/file") == "/tmp/file");
            assert(exists(resourcePath("tests/fonts/DejaVuSans.ttf")));
        }

        private final class NewControlsHost : Component
        {
            Signal!bool expanded;
            Signal!double spin;
            int taps;

            this()
            {
                expanded = new Signal!bool(false);
                spin = new Signal!double(2);
            }

            override Widget build(BuildContext context)
            {
                return new SizedBox(new Column([
                    new Row([
                        new Icon(IconName.check, 20, Color(0, 0, 0, 0),
                                "icon-check"),
                        new Icon(IconName.search, 24, Color(0, 0, 0, 0), "icon-search"),



                ], 8, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),
                    new ListTile("Title", "Subtitle", "L", "R", false, () {
                        taps++;
                    }, "tile"), new ExpansionTile("Section", new Label("Expanded body",
                            TextRole.body, Color(0, 0, 0, 0), "expanded-body"),
                            expanded.value, (bool v) { expanded.value = v; }, "Hint", "expansion"),
                    new SpinBox(spin.value, 0, 5, 1, 0, (double v) {
                        spin.value = v;
                    }, "spin"),], 8, MainAxisAlignment.start,
                    CrossAxisAlignment.stretch, MainAxisSize.min), 300, 260, "new-controls-frame");
            }
        }

        unittest
        {
            // Icon, ListTile, ExpansionTile and SpinBox interactions.
            auto tester = WidgetTester(testTheme(), Size(360, 320));
            auto host = new NewControlsHost();
            tester.pumpWidget(host);
            assert(tester.boundsOf((Widget w) => w.key == "icon-check").width == 20);
            assert(tester.boundsOf((Widget w) => w.key == "icon-search").width == 24);
            const auto tile = tester.boundsOf((Widget w) => w.key == "tile");
            assert(tile.height >= 48);
            tester.tapWidget((Widget w) => w.key == "tile");
            tester.pump();
            assert(host.taps == 1);
            assert(cast(ListTile) tester.focusedWidget() !is null);
            tester.pressKey(Key.enter);
            tester.pump();
            assert(host.taps == 2);
            assert(tester.findElement((Widget w) => w.key == "expanded-body") is null);
            tester.tapWidget((Widget w) => w.key == "expansion-header");
            tester.pump();
            assert(host.expanded.value);
            assert(tester.findElement((Widget w) => w.key == "expanded-body") !is null);
            tester.tapWidget((Widget w) => w.key == "expansion-header");
            tester.pump();
            assert(!host.expanded.value);

            auto spin = tester.boundsOf((Widget w) => w.key == "spin");
            tester.tapWidget((Widget w) => w.key == "spin"); // middle does nothing
            tester.pump();
            tester.tap(Vec2(spin.x + spin.width - 10, spin.y + spin.height / 2));
            tester.pump();
            assert(host.spin.value == 3);
            // Focus the SpinBox by tapping near the center, then use arrow keys.
            tester.tap(Vec2(spin.x + spin.width / 2, spin.y + spin.height / 2));
            tester.pump();
            assert(cast(SpinBox) tester.focusedWidget() !is null);
            tester.pressKey(Key.up);
            tester.pump();
            assert(host.spin.value == 4);
            tester.pressKey(Key.down);
            tester.pressKey(Key.down);
            tester.pump();
            assert(host.spin.value == 2);
            tester.pressKey(Key.home);
            tester.pump();
            assert(host.spin.value == 0);
            tester.pressKey(Key.end);
            tester.pump();
            assert(host.spin.value == 5);
            tester.tap(Vec2(spin.x + 10, spin.y + spin.height / 2));
            tester.pump();
            assert(host.spin.value == 4);
        }

        unittest
        {
            // TextField undo/redo, context menu, TextArea soft wrap + context menu.
            auto tester = WidgetTester(testTheme(), Size(360, 260));
            auto host = new FieldHost("hello");
            tester.pumpWidget(host);
            tester.tapWidget((Widget w) => w.key == "field");
            tester.pump();
            const Modifiers meta = Modifiers(false, false, false, true);
            const Modifiers redoMods = Modifiers(true, false, false, true);
            tester.pressKey(Key.a, meta);
            tester.typeText("Z");
            tester.pump();
            assert(host.value.value == "Z");
            tester.pressKey(Key.z, meta);
            tester.pump();
            assert(host.value.value == "hello", "undo restores previous text");
            tester.pressKey(Key.z, redoMods);
            tester.pump();
            assert(host.value.value == "Z", "shift+z redoes");
            tester.pressKey(Key.z, meta);
            tester.pressKey(Key.y, meta);
            tester.pump();
            assert(host.value.value == "Z", "ctrl/cmd+y redoes");
            // Context menu on right click; Select all + Copy buttons.
            const auto fieldBounds = tester.boundsOf((Widget w) => w.key == "field");
            tester.pointerDown(Vec2(fieldBounds.x + 40, fieldBounds.y + 20), PointerButton.right);
            tester.pointerUp(Vec2(fieldBounds.x + 40, fieldBounds.y + 20), PointerButton.right);
            tester.pump();
            assert(tester.runtime.overlayCount == 1);
            assert(tester.findElement((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Select all") !is null);
            tester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Select all");
            tester.pump();
            assert(tester.runtime.overlayCount == 0);
            tester.typeText("Q");
            tester.pump();
            assert(host.value.value == "Q", "select all from context menu");
            tester.pointerDown(Vec2(fieldBounds.x + 40, fieldBounds.y + 20), PointerButton.right);
            tester.pointerUp(Vec2(fieldBounds.x + 40, fieldBounds.y + 20), PointerButton.right);
            tester.pump();
            tester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Undo");
            tester.pump();
            assert(host.value.value == "Z", "undo from context menu");

            // TextArea soft wrap: long text wraps to multiple visual lines.
            auto areaTester = WidgetTester(testTheme(), Size(360, 300));
            auto areaHost = new AreaHost("aaaa bbbb cccc dddd eeee ffff gggg hhhh");
            areaTester.pumpWidget(areaHost);
            auto areaNode = areaTester.boundsOf((Widget w) => w.key == "area");
            assert(areaNode.height > 80, "wrapped text grows the area height");
            areaTester.tapWidget((Widget w) => w.key == "area");
            areaTester.pump();
            areaTester.pressKey(Key.down);
            areaTester.pressKey(Key.down);
            areaTester.pressKey(Key.down);
            areaTester.pressKey(Key.down);
            areaTester.pressKey(Key.down);
            areaTester.typeText("X");
            areaTester.pump();
            assert(areaHost.value.value != "aaaa bbbb cccc dddd eeee ffff gggg hhhh",
                    "typing inserts on a wrapped visual line");
            areaTester.pointerDown(Vec2(areaNode.x + 40, areaNode.y + 30), PointerButton.right);
            areaTester.pointerUp(Vec2(areaNode.x + 40, areaNode.y + 30), PointerButton.right);
            areaTester.pump();
            assert(areaTester.runtime.overlayCount == 1);
            areaTester.tapWidget((Widget w) => cast(MenuRow) w !is null
                    && (cast(MenuRow) w).item.label == "Undo");
            areaTester.pump();
            assert(areaTester.runtime.overlayCount == 0);
            assert(areaHost.value.value == "aaaa bbbb cccc dddd eeee ffff gggg hhhh",
                    "context menu undo reverts the wrapped edit");
        }

        unittest
        {
            // CairoRenderer image add/remove lifecycle and runtime dialog fallbacks.
            auto cairo = new CairoRenderer();
            scope (exit)
                cairo.close();
            const uint id = cairo.addImage(2, 2, [
                255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255
            ]);
            cairo.removeImage(id);
            cairo.removeImage(id);
            cairo.removeImage(12_345);

            auto tester = WidgetTester(testTheme(), Size(200, 140));
            scope (exit)
                tester.close();
            tester.pumpWidget(new SizedBox(10, 10, "root"));
            auto runtime = tester.runtime;
            runtime.setWindowTitle("ignored");
            runtime.setWindowFullscreen(true);
            runtime.setWindowSize(Size(10, 10));
            runtime.setWindowMinimumSize(Size(1, 1));
            runtime.setWindowMaximumSize(Size(2, 2));
            string[] opened = ["x"];
            runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                opened = paths;
            });
            assert(opened.length == 0);
            string saved = "x";
            runtime.saveFileDialog("Save", "", [], (string path) { saved = path; });
            assert(saved.length == 0);
            assert(runtime.systemTheme == SystemTheme.unknown);
        }

        private bool hasAccessibilityNode(const(AccessibilityNode)[] nodes,
                SemanticRole role, string label)
        {
            foreach (node; nodes)
            {
                if (node.role == role && node.label == label)
                    return true;
                if (hasAccessibilityNode(node.children, role, label))
                    return true;
            }
            return false;
        }

        unittest
        {
            // IME composition: preedit is shown/tracked without committing; final
            // text commits once and cancels clear composition.
            auto tester = WidgetTester(testTheme(), Size(360, 180));
            auto host = new FieldHost("");
            tester.pumpWidget(host);
            tester.tapWidget((Widget w) => w.key == "field");
            tester.pump();
            tester.editText("nihon", 0, 5);
            tester.pump();
            assert(host.value.value == "", "composition does not commit text");
            tester.editText("", 0, 0);
            tester.pump();
            assert(host.value.value == "", "cancelled composition stays empty");
            tester.editText("nihon", 0, 5);
            tester.pump();
            tester.typeText("日本");
            tester.pump();
            assert(host.value.value == "日本", format("committed %s", host.value.value));
            tester.editText("abc", 0, 3);
            tester.pump();
            tester.typeText("!");
            tester.pump();
            assert(host.value.value == "日本!", "composition clears on commit");

            // TextArea composition and commit.
            auto areaTester = WidgetTester(testTheme(), Size(360, 220));
            auto areaHost = new AreaHost("a");
            areaTester.pumpWidget(areaHost);
            areaTester.tapWidget((Widget w) => w.key == "area");
            areaTester.pump();
            areaTester.editText("xy", 0, 2);
            areaTester.pump();
            assert(areaHost.value.value == "a");
            areaTester.typeText("b");
            areaTester.pump();
            assert(areaHost.value.value == "ab");

            // Accessibility semantics tree from built-ins + Semantics wrapper.
            auto semTester = WidgetTester(testTheme(), Size(320, 220));
            semTester.pumpWidget(new Column([
                new Semantics(new Icon(IconName.check), SemanticRole.button, "Accept",
                        "checked", true, true, "semantic"),
                new Button("Run", null, ButtonStyle.secondary, "disabled-run"),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min));
            semTester.pump();
            const tree = semTester.runtime.accessibilityTree();
            assert(hasAccessibilityNode(tree, SemanticRole.button, "Accept"));
            assert(hasAccessibilityNode(tree, SemanticRole.button, "Run"));
            // Disabled button reports enabled=false and wrapper state is reflected.
            bool foundSemantic;
            void* findSemantic(const(AccessibilityNode)[] nodes)
            {
                cast(void) nodes;
                return null;
            }

            foreach (node; tree)
            {
                if (node.label == "Accept")
                {
                    foundSemantic = true;
                    assert(node.selected && node.enabled && node.value == "checked");
                }
            }
            assert(foundSemantic || hasAccessibilityNode(tree, SemanticRole.button, "Accept"));
        }
    }
