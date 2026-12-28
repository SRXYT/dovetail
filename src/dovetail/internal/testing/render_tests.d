module dovetail.internal.testing.render_tests;

version (unittest)
{
    import dovetail.geometry : Size;
    import dovetail.internal.testing.golden : expectGolden;
    import dovetail.internal.testing.scenes : buildShapesScene, buildTextScene;
    import dovetail.render.cairo : CairoRenderer;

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
