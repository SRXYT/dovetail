/**
 * wgpu-native GPU backend tests (M6): parity with Cairo golden images plus
 * offscreen lifecycle/error edge cases.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.gpu_tests;

version (unittest)
{
    import dovetail.color : Color, GradientStop, Paint;
    import dovetail.geometry : Mat2D, Rect, Size, Vec2;
    import dovetail.image : loadImage;
    import dovetail.internal.testing.golden : expectGolden;
    import dovetail.internal.testing.scenes : buildGallery, buildShapesScene,
        buildTextScene, testTheme;
    import dovetail.render.displaylist : DisplayList;
    import dovetail.render.gpu : GpuRenderer;
    import dovetail.render.renderer : RenderException;
    import dovetail.ui : UiRuntime;

    unittest
    {
        // Shapes, gradients, clipping, transforms and images match the Cairo golden.
        auto gpu = new GpuRenderer();
        scope (exit)
            gpu.close();
        assert(!gpu.onScreen);
        auto list = buildShapesScene(gpu);
        gpu.beginFrame(Size(220, 140), 1.0);
        gpu.draw(list);
        gpu.endFrame();
        assert(gpu.hasFrame);
        assert(gpu.framePixelSize() == Size(220, 140));
        expectGolden("shapes", gpu);
    }

    unittest
    {
        // Shaped text at DPR 1 and DPR 2 matches the Cairo goldens.
        auto list = buildTextScene();
        auto gpu = new GpuRenderer();
        scope (exit)
            gpu.close();
        gpu.beginFrame(Size(260, 124), 1.0);
        gpu.draw(list);
        gpu.endFrame();
        expectGolden("text", gpu);

        gpu.beginFrame(Size(520, 248), 2.0);
        gpu.draw(list);
        gpu.endFrame();
        expectGolden("text_hidpi", gpu);
    }

    unittest
    {
        // Decode a PNG with stb_image and draw it 1:1 through the GPU backend;
        // the result must match the source golden image.
        const auto decoded = loadImage("tests/golden/text.png");
        assert(decoded.width == 260 && decoded.height == 124);
        auto gpu = new GpuRenderer();
        scope (exit)
            gpu.close();
        const auto id = gpu.addImage(decoded.width, decoded.height, decoded.rgba);
        DisplayList list;
        list.drawImage(id, Rect(0, 0, decoded.width, decoded.height), Rect(0,
                0, decoded.width, decoded.height));
        gpu.beginFrame(Size(decoded.width, decoded.height), 1.0);
        gpu.draw(list);
        gpu.endFrame();
        expectGolden("text", gpu);
    }

    unittest
    {
        // Full widget gallery rendered by the GPU backend matches the Cairo golden.
        auto theme = testTheme();
        auto runtime = new UiRuntime(buildGallery(theme), theme, Size(420, 400));
        scope (exit)
            runtime.dispose();
        runtime.pump();
        auto gpu = new GpuRenderer();
        scope (exit)
            gpu.close();
        gpu.beginFrame(Size(420, 400), 1.0);
        gpu.draw(runtime.displayList);
        gpu.endFrame();
        expectGolden("widgets", gpu);
    }

    unittest
    {
        // Offscreen pixel checks: solid colors, gradients, resizing, retargeting.
        auto gpu = new GpuRenderer();
        scope (exit)
            gpu.close();
        DisplayList list;
        list.fillRect(Rect(0, 0, 8, 8), Paint.solid(Color(1, 0, 0, 1)));
        gpu.beginFrame(Size(8, 8), 1.0);
        gpu.draw(list);
        gpu.endFrame();
        const pixels = gpu.framePixels();
        assert(pixels.length == 8 * 8 * 4);
        assert(pixels[0] == 0 && pixels[1] == 0 && pixels[2] == 255 && pixels[3] == 255);

        // Resize recreates the offscreen target.
        gpu.beginFrame(Size(12, 6), 2.0);
        gpu.draw(list);
        gpu.endFrame();
        assert(gpu.framePixelSize() == Size(12, 6));

        // Empty frames are cleared to transparent black.
        DisplayList empty;
        gpu.beginFrame(Size(4, 4), 1.0);
        gpu.draw(empty);
        gpu.endFrame();
        foreach (b; gpu.framePixels())
            assert(b == 0);

        // Invalid image registration and frame lifecycle errors.
        bool threw;
        try
            gpu.addImage(0, 2, []);
        catch (RenderException)
            threw = true;
        assert(threw);
        threw = false;
        try
            gpu.addImage(2, 2, new ubyte[3]);
        catch (RenderException)
            threw = true;
        assert(threw);

        threw = false;
        try
            gpu.endFrame();
        catch (RenderException)
            threw = true;
        assert(threw);
        gpu.beginFrame(Size(4, 4), 1.0);
        threw = false;
        try
            gpu.beginFrame(Size(4, 4), 1.0);
        catch (RenderException)
            threw = true;
        assert(threw);
        gpu.endFrame();
        threw = false;
        try
            gpu.draw(empty);
        catch (RenderException)
            threw = true;
        assert(threw);

        // Clip/transform push-pop and unknown image IDs are tolerated.
        DisplayList mixed;
        mixed.fillRect(Rect(0, 0, 4, 4), Paint.solid(Color(0, 1, 0, 1)));
        mixed.pushClipRect(Rect(0, 0, 2, 4));
        mixed.pushTransform(Mat2D.translation(1, 1));
        mixed.fillRect(Rect(0, 0, 1, 1), Paint.solid(Color(0, 0, 1, 1)));
        mixed.popTransform();
        mixed.popClip();
        mixed.popClip(); // unmatched pop is ignored
        mixed.drawImage(9999, Rect(0, 0, 1, 1), Rect(0, 0, 1, 1));
        mixed.fillRect(Rect(0, 0, 0, 0), Paint.solid(Color.white));
        gpu.beginFrame(Size(4, 4), 1.0);
        gpu.draw(mixed);
        gpu.endFrame();
        assert(gpu.hasFrame);

        // Image removal (idempotent) and glyph atlas reset with re-rendering.
        const uint imageId = gpu.addImage(2, 2, [
            255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255
        ]);
        gpu.removeImage(imageId);
        gpu.removeImage(imageId);
        gpu.removeImage(999_999);
        auto textList = buildTextScene();
        gpu.beginFrame(Size(260, 124), 1.0);
        gpu.draw(textList);
        gpu.endFrame();
        assert(gpu.atlasResetCount == 0);
        gpu.resetGlyphAtlas();
        assert(gpu.atlasResetCount == 1);
        gpu.beginFrame(Size(260, 124), 1.0);
        gpu.draw(textList);
        gpu.endFrame();
        expectGolden("text", gpu);
    }
}
