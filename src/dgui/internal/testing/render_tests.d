module dgui.internal.testing.render_tests;

version (unittest)
{
    import dgui.geometry : Size;
    import dgui.internal.testing.golden : expectGolden;
    import dgui.internal.testing.scenes : buildShapesScene, buildTextScene;
    import dgui.render.cairo : CairoRenderer;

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
