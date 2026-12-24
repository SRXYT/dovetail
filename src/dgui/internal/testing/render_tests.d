/**
 * Rendering and text golden-image tests (M4).
 *
 * Renders deterministic scenes through the Cairo backend offscreen and
 * compares them with PNG goldens under `tests/golden/`. The scenes exercise
 * solid and gradient paints, rounded rectangles, strokes, clipping, affine
 * transforms, images, shaped text with line wrapping, and HiDPI scaling.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.testing.render_tests;

version (unittest)
{
    import dgui.color : Color, GradientStop, Paint;
    import dgui.geometry : Mat2D, Rect, Size, Vec2;
    import dgui.internal.testing.golden : expectGolden;
    import dgui.render.cairo : CairoRenderer;
    import dgui.render.displaylist : DisplayList;
    import dgui.text : FontFace, TextStyle, shapeText;
    import std.file : exists;
    import std.math : PI;

    private DisplayList buildShapesScene(ref CairoRenderer renderer)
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

    private DisplayList buildTextScene()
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
        const title = shapeText(titleStyle, "dgui — M4: text ✓", 230);
        list.drawText(title, Vec2(18, 14), Paint.solid(Color.white));

        auto bodyStyle = TextStyle.make(font, 13);
        const subtitle = shapeText(bodyStyle, "Cairo + FreeType + HarfBuzz", 230);
        list.drawText(subtitle, Vec2(18, 46), Paint.solid(Color(0.72f, 0.78f, 0.92f)));

        const wrapped = shapeText(bodyStyle,
                "Greedy word wrapping keeps lines inside the width and breaks long words.", 226);
        list.drawText(wrapped, Vec2(18, 66), Paint.solid(Color(0.86f, 0.88f, 0.94f)));

        return list;
    }

    unittest
    {
        // Shapes, gradients, clips, transforms, and images.
        auto renderer = new CairoRenderer();
        scope (exit)
            renderer.close();
        auto list = buildShapesScene(renderer);
        renderer.beginFrame(Size(220, 140), 1.0);
        renderer.draw(list);
        renderer.endFrame();
        expectGolden("shapes", renderer);
    }

    unittest
    {
        // Shaped text, wrapping, and HiDPI (DPR 2) physical output.
        auto list = buildTextScene();

        auto renderer = new CairoRenderer();
        scope (exit)
            renderer.close();
        renderer.beginFrame(Size(260, 124), 1.0);
        renderer.draw(list);
        renderer.endFrame();
        expectGolden("text", renderer);

        renderer.beginFrame(Size(520, 248), 2.0);
        renderer.draw(list);
        renderer.endFrame();
        expectGolden("text_hidpi", renderer);
    }
}
