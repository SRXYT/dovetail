/**
 * Shared headless rendering scenes used by Cairo and GPU golden tests.
 *
 * Compiled only in unittest builds.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.scenes;

version (unittest)
{
    import dovetail.color : Color, GradientStop, Paint;
    import dovetail.geometry : Constraints, Insets, Mat2D, Rect, Size, Vec2;
    import dovetail.render.displaylist : DisplayList;
    import dovetail.text : FontFace, TextStyle, shapeText;
    import dovetail.theme : TextRole, Theme;
    import dovetail.ui : CustomWidget, Widget;
    import dovetail.widgets : Align, Alignment, Button, ButtonStyle, Checkbox, Column, Container, CrossAxisAlignment,
        Divider, Label, MainAxisAlignment, MainAxisSize, Padding, ProgressBar, Row, TextField;
    import std.file : exists;
    import std.math : PI;

    /// Shared test theme backed by the repo's DejaVu Sans test font.
    Theme testTheme()
    {
        static FontFace font;
        const string path = "tests/fonts/DejaVuSans.ttf";
        assert(exists(path), "widget tests require tests/fonts/DejaVuSans.ttf from the repo root");
        if (font is null)
            font = FontFace.load(path);
        return Theme.dark(font);
    }

    /// CustomWidget used by the gallery and custom-widget tests.
    final class Swatch : CustomWidget
    {
        Color color;
        int* measureCalls;
        int* arrangeCalls;
        int* paintCalls;
        Rect arranged;

        this(Color color, int* measureCalls = null, int* arrangeCalls = null,
                int* paintCalls = null, string key = "")
        {
            super(key);
            this.color = color;
            this.measureCalls = measureCalls;
            this.arrangeCalls = arrangeCalls;
            this.paintCalls = paintCalls;
        }

        override Size measure(Constraints constraints, Theme theme)
        {
            if (measureCalls !is null)
                (*measureCalls)++;
            return constraints.constrain(Size(80, 30));
        }

        override void arrange(Rect bounds, Theme theme)
        {
            if (arrangeCalls !is null)
                (*arrangeCalls)++;
            arranged = bounds;
        }

        override void paint(ref DisplayList list, Rect bounds, Theme theme)
        {
            if (paintCalls !is null)
                (*paintCalls)++;
            list.fillRoundedRect(bounds, 8, Paint.solid(color));
        }
    }

    /// Shapes, gradients, clips, transforms, and image drawImage scene (220x140).
    DisplayList buildShapesScene(R)(ref R renderer)
    {
        DisplayList list;

        // Background: diagonal dark gradient.
        list.fillRect(Rect(0, 0, 220, 140), Paint.linearGradient(Vec2(0, 0),
                Vec2(220, 140), [
                    GradientStop(0, Color(0.08f, 0.09f, 0.14f)),
                    GradientStop(1, Color(0.03f, 0.04f, 0.07f))
        ]));

        // Card with gradient fill and hairline rounded stroke.
        list.fillRoundedRect(Rect(12, 12, 96, 116), 16,
                Paint.linearGradient(Vec2(12, 12), Vec2(108, 128),
                    [
                        GradientStop(0, Color(0.17f, 0.21f, 0.33f)),
                        GradientStop(1, Color(0.08f, 0.10f, 0.17f))
        ]));
        list.strokeRoundedRect(Rect(12, 12, 96, 116), 16, Paint.solid(Color(1, 1, 1, 0.14f)), 1.5);

        // Solid circles (rounded rects with full radius) and bars.
        list.fillRoundedRect(Rect(26, 28, 30, 30), 15, Paint.solid(Color(0.49f, 0.36f, 1.0f)));
        list.fillRoundedRect(Rect(62, 28, 22, 22), 11, Paint.solid(Color(0.13f, 0.83f, 0.93f)));
        list.strokeRect(Rect(26, 74, 64, 16), Paint.solid(Color(1, 1, 1, 0.40f)), 2);
        list.fillRect(Rect(29, 77, 34, 10), Paint.solid(Color(1, 1, 1, 0.25f)));
        list.fillRect(Rect(69, 77, 12, 10), Paint.solid(Color(0.98f, 0.74f, 0.24f, 0.9f)));

        // Clipped gradient panel with a rotated square inside.
        list.pushClipRect(Rect(122, 14, 84, 84));
        list.fillRect(Rect(112, 4, 104, 104), Paint.linearGradient(Vec2(122,
                14), Vec2(206, 98), [
                GradientStop(0, Color(0.95f, 0.35f, 0.35f)),
                GradientStop(1, Color(0.98f, 0.74f, 0.24f))
        ]));
        list.pushTransform(Mat2D.translation(164, 56) * Mat2D.rotation(PI / 6));
        list.fillRoundedRect(Rect(-16, -16, 32, 32), 6,
                Paint.solid(Color(0.08f, 0.10f, 0.16f, 0.88f)));
        list.popTransform();
        list.popClip();

        // Image: 4x4 pixel pattern drawn scaled with padding.
        const ubyte[64] pixels = [
            255, 70, 70, 255, 255, 200, 70, 255, 70, 220, 120, 255, 70, 190,
            255, 255, 70, 220, 120, 255, 255, 255, 255, 255, 255, 120, 220,
            255, 120, 130, 255, 255, 90, 140, 255, 255, 255, 120, 220, 255,
            220, 120, 255, 255, 255, 255, 255, 255, 255, 120, 180, 255, 80,
            220, 180, 255, 80, 220, 180, 255, 255, 120, 180, 255,
        ];
        const uint imageId = renderer.addImage(4, 4, pixels[]);
        list.drawImage(imageId, Rect(0, 0, 4, 4), Rect(130, 106, 28, 24));
        list.drawImage(imageId, Rect(1, 1, 2, 2), Rect(166, 106, 28, 24));

        return list;
    }

    /// Shaped/wrapped text scene (260x124); also useful at DPR 2 (520x248).
    DisplayList buildTextScene()
    {
        const string fontPath = "tests/fonts/DejaVuSans.ttf";
        assert(exists(fontPath), "missing test font tests/fonts/DejaVuSans.ttf");
        auto font = FontFace.load(fontPath);

        DisplayList list;
        list.fillRect(Rect(0, 0, 260, 124), Paint.linearGradient(Vec2(0, 0),
                Vec2(260, 124), [
                    GradientStop(0, Color(0.10f, 0.12f, 0.18f)),
                    GradientStop(1, Color(0.04f, 0.05f, 0.08f))
        ]));
        list.fillRoundedRect(Rect(8, 8, 244, 108), 12, Paint.solid(Color(1, 1, 1, 0.06f)));
        list.strokeRoundedRect(Rect(8, 8, 244, 108), 12, Paint.solid(Color(1, 1, 1, 0.12f)), 1);

        auto titleStyle = TextStyle.make(font, 24);
        const title = shapeText(titleStyle, "Dovetail — ✓", 230);
        list.drawText(title, Vec2(18, 14), Paint.solid(Color.white));

        auto bodyStyle = TextStyle.make(font, 13);
        const subtitle = shapeText(bodyStyle, "Cairo + FreeType + HarfBuzz", 230);
        list.drawText(subtitle, Vec2(18, 46), Paint.solid(Color(0.72f, 0.78f, 0.92f)));

        const wrapped = shapeText(bodyStyle,
                "Greedy word wrapping keeps lines inside the width and breaks long words.", 226);
        list.drawText(wrapped, Vec2(18, 66), Paint.solid(Color(0.86f, 0.88f, 0.94f)));

        return list;
    }

    /// Widget gallery scene (420x400) covering built-ins and the custom Swatch.
    Widget buildGallery(Theme theme)
    {
        return new Align(new Padding(new Container(new Column([
            new Label("Widget gallery", TextRole.heading),
            new Label("Buttons", TextRole.caption),
            new Row([
                new Button("Primary", () {}, ButtonStyle.primary, "g-primary"),
                new Button("Secondary", () {}, ButtonStyle.secondary, "g-secondary"),
                new Button("Disabled", null, ButtonStyle.primary, "g-disabled"),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.center,
            MainAxisSize.min), new Row([
                new Checkbox("Checked", true, (bool value) { cast(void) value; }, "g-checked"),
                new Checkbox("Unchecked", false, (bool value) { cast(void) value; }, "g-unchecked"),



        ], 14, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),
            new TextField("Hello, Dovetail", "Placeholder", null,
                    "g-text"), new TextField("", "Empty field placeholder", null, "g-text-empty"),
            new ProgressBar(0.65, 8, "g-progress"), new Divider(1, Color(0, 0,
                    0, 0), "g-divider"), new Row([
                new Swatch(Color(0.49f, 0.36f, 1.0f), null, null, null, "g-swatch"),
                new Label("CustomWidget swatch", TextRole.caption),
        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),], 10,
            MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
            Insets.all(20), theme.colors.surface, theme.colors.outline, 1, 16), Insets.all(20)),
            Alignment.topCenter);
    }
}
