/**
 * Renderer demo: an animated scene rendered by the Dovetail display list through
 * either the Cairo reference backend or the wgpu-native GPU backend, and
 * presented in an SDL3 window.
 *
 * Usage:
 *   dub run --compiler=ldc2
 *   dub run --compiler=ldc2 -- --backend=wgpu
 *   dub run --compiler=ldc2 -- --frames=60
 *   dub run --compiler=ldc2 -- --screenshot=out.png   # Cairo offscreen @2x
 *
 * Press Esc or close the window to exit.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import core.time : MonoTime;
import dovetail.color : Color, GradientStop, Paint;
import dovetail.events : Key;
import dovetail.geometry : Mat2D, Rect, Size, Vec2;
import dovetail.platform : PlatformEvent, PlatformEventKind, WindowSpec;
import dovetail.platform.sdl : SdlPlatform;
import dovetail.render.cairo : CairoRenderer;
import dovetail.render.displaylist : DisplayList;
import dovetail.render.gpu : GpuRenderer;
import dovetail.render.renderer : Renderer;
import dovetail.text : FontFace, ShapedText, TextStyle, shapeText;
import std.conv : to;
import std.file : exists;
import std.math : PI, cos, sin;
import std.stdio : stderr, writeln;
import std.string : startsWith;

private enum double width = 760;
private enum double height = 460;

private string findTestFont()
{
    foreach (candidate; [
        "tests/fonts/DejaVuSans.ttf", "../../tests/fonts/DejaVuSans.ttf"
    ])
    {
        if (exists(candidate))
            return candidate;
    }
    return null;
}

int main(string[] args)
{
    int maxFrames;
    string screenshotPath;
    string backend = "cairo";
    foreach (arg; args[1 .. $])
    {
        if (arg.startsWith("--frames="))
        {
            maxFrames = to!int(arg["--frames=".length .. $]);
        }
        else if (arg.startsWith("--screenshot="))
        {
            screenshotPath = arg["--screenshot=".length .. $];
        }
        else if (arg.startsWith("--backend="))
        {
            backend = arg["--backend=".length .. $];
        }
        else if (arg == "--help" || arg == "-h")
        {
            writeln(
                    "usage: render_demo [--backend=cairo|wgpu] [--frames=N] "
                    ~ "[--screenshot=FILE.png]");
            return 0;
        }
        else
        {
            stderr.writeln("unknown argument: ", arg);
            return 2;
        }
    }

    if (backend != "cairo" && backend != "wgpu")
    {
        stderr.writeln("render_demo: unknown backend: ", backend, " (expected cairo or wgpu)");
        return 2;
    }

    const string fontPath = findTestFont();
    if (fontPath is null)
    {
        stderr.writeln("render_demo: could not find tests/fonts/DejaVuSans.ttf "
                ~ "(run from the repository root or examples/render_demo)");
        return 1;
    }
    auto font = FontFace.load(fontPath);

    // Shape every static text run once; only geometry animates per frame.
    const ShapedText title = shapeText(TextStyle.make(font, 44), "dovetail");
    const ShapedText subtitle = shapeText(TextStyle.make(font, 15),
            "M4 renderer demo — Cairo · FreeType · HarfBuzz");
    const ShapedText caption = shapeText(TextStyle.make(font, 11),
            "display list · logical pixels · DPR-aware · vsync presentation");
    const ShapedText footer = shapeText(TextStyle.make(font, 11),
            "software rasterization, native presentation — GPU backend lands in M6");
    const string[] chipLabels = [
        "Shapes & clips", "Gradients & images", "Shaped text"
    ];
    ShapedText[] chipTexts;
    foreach (label; chipLabels)
        chipTexts ~= shapeText(TextStyle.make(font, 13), label);

    // Content column: 38px insets inside the 680-wide card, aligned with the
    // progress bar and the three-chip row.
    const double contentLeft = 78;
    const double contentWidth = 604;
    const double chipTop = 232;
    const double chipHeight = 92;
    const double chipWidth = 190;
    const double chipGap = (contentWidth - 3 * chipWidth) / 2;
    const Color[3] accents = [
        Color(0.49f, 0.36f, 1.0f), Color(0.13f, 0.83f, 0.93f),
        Color(0.98f, 0.74f, 0.24f)
    ];

    void recordScene(ref DisplayList list, double t, Size logicalSize)
    {
        // Backdrop fills the whole logical window; the scene stays at 1:1
        // logical scale and is centered when the window is resized larger.
        list.fillRect(Rect(0, 0, logicalSize.width, logicalSize.height),
                Paint.linearGradient(Vec2(0, 0), Vec2(logicalSize.width,
                    logicalSize.height), [
                    GradientStop(0, Color(0.07f, 0.08f, 0.13f)),
                    GradientStop(1, Color(0.025f, 0.03f, 0.05f))
        ]));
        const double offsetX = logicalSize.width > width ? (logicalSize.width - width) / 2 : 0;
        const double offsetY = logicalSize.height > height ? (logicalSize.height - height) / 2 : 0;
        list.pushTransform(Mat2D.translation(offsetX, offsetY));

        // Main card.
        list.fillRoundedRect(Rect(40, 40, 680, 380), 28,
                Paint.linearGradient(Vec2(40, 40), Vec2(720, 420),
                    [
                        GradientStop(0, Color(0.13f, 0.15f, 0.23f)),
                        GradientStop(1, Color(0.065f, 0.075f, 0.115f))
        ]));
        list.strokeRoundedRect(Rect(40, 40, 680, 380), 28,
                Paint.solid(Color(1, 1, 1, 0.10f)), 1.5);

        // Header.
        list.drawText(title, Vec2(76, 58), Paint.solid(Color.white));
        list.drawText(subtitle, Vec2(contentLeft, 122), Paint.solid(Color(0.72f, 0.80f, 0.96f)));
        list.drawText(caption, Vec2(contentLeft, 150), Paint.solid(Color(0.55f, 0.60f, 0.72f)));

        // Animated progress bar.
        list.fillRoundedRect(Rect(contentLeft, 186, contentWidth, 14), 7,
                Paint.solid(Color(1, 1, 1, 0.08f)));
        const double progress = 0.5 - 0.5 * cos(t * 1.4);
        const double barWidth = 70 + 520 * progress;
        list.fillRoundedRect(Rect(contentLeft, 186, barWidth, 14), 7,
                Paint.linearGradient(Vec2(contentLeft, 186), Vec2(contentLeft + barWidth,
                    200), [
                    GradientStop(0, Color(0.49f, 0.36f, 1.0f)),
                    GradientStop(1, Color(0.13f, 0.83f, 0.93f))
        ]));
        const double knobX = contentLeft + barWidth;
        list.fillRoundedRect(Rect(knobX - 10, 184, 20, 20), 10,
                Paint.solid(Color(1, 1, 1, 0.92f)));
        list.fillRoundedRect(Rect(knobX - 6, 188, 12, 12), 6,
                Paint.solid(Color(0.49f, 0.36f, 1.0f)));

        // Feature chips: dots and labels share the chip's vertical center;
        // the row spans the same width as the progress bar.
        const double chipCenterY = chipTop + chipHeight / 2;
        foreach (i; 0 .. 3)
        {
            const double x = contentLeft + i * (chipWidth + chipGap);
            list.fillRoundedRect(Rect(x, chipTop, chipWidth, chipHeight), 14,
                    Paint.solid(Color(1, 1, 1, 0.05f)));
            list.strokeRoundedRect(Rect(x, chipTop, chipWidth, chipHeight), 14,
                    Paint.solid(Color(1, 1, 1, 0.10f)), 1);

            // 20px accent dot centered on the chip's midline.
            list.fillRoundedRect(Rect(x + 18, chipCenterY - 10, 20, 20), 10,
                    Paint.solid(accents[i]));

            // Center the shaped text box on the same midline.
            const double labelY = chipCenterY - chipTexts[i].height / 2;
            list.drawText(chipTexts[i], Vec2(x + 48, labelY),
                    Paint.solid(Color(0.92f, 0.94f, 1.0f)));
        }

        // Footer + orbiting dots.
        list.drawText(footer, Vec2(contentLeft, 362), Paint.solid(Color(0.52f, 0.57f, 0.70f)));
        const Vec2 orbitCenter = Vec2(652, 366);
        foreach (i; 0 .. 5)
        {
            const double angle = t * 0.9 + i * (2 * PI / 5);
            const Mat2D placement = Mat2D.translation(orbitCenter.x + 24 * cos(angle),
                    orbitCenter.y + 24 * sin(angle));
            list.pushTransform(placement);
            list.fillRoundedRect(Rect(-4, -4, 8, 8), 4, Paint.solid(accents[i % 3]));
            list.popTransform();
        }
        list.fillRoundedRect(Rect(orbitCenter.x - 4, orbitCenter.y - 4, 8, 8), 4,
                Paint.solid(Color(1, 1, 1, 0.85f)));
        list.popTransform();
    }

    if (screenshotPath.length > 0)
    {
        if (backend != "cairo")
        {
            stderr.writeln("render_demo: --screenshot is only supported by cairo");
            return 2;
        }
        auto renderer = new CairoRenderer();
        scope (exit)
            renderer.close();
        DisplayList list;
        recordScene(list, 1.0, Size(width, height));
        renderer.beginFrame(Size(width * 2, height * 2), 2.0);
        renderer.draw(list);
        renderer.endFrame();
        if (!renderer.savePng(screenshotPath))
        {
            stderr.writeln("failed to write screenshot: ", screenshotPath);
            return 1;
        }
        writeln("screenshot saved: ", screenshotPath);
        return 0;
    }

    auto platform = new SdlPlatform();
    auto spec = WindowSpec("Dovetail — GPU render demo", width, height);
    if (backend == "wgpu")
        spec.metal = true;
    platform.open(spec);
    scope (exit)
        platform.close();
    Renderer renderer;
    if (backend == "wgpu")
        renderer = new GpuRenderer(platform, true);
    else
        renderer = new CairoRenderer(platform, true);
    scope (exit)
        renderer.close();

    DisplayList list;
    const MonoTime start = MonoTime.currTime;
    int frames;
    bool running = true;
    while (running)
    {
        PlatformEvent event;
        while (platform.pollEvent(event))
        {
            if (event.kind == PlatformEventKind.quit
                    || (event.kind == PlatformEventKind.key && event.key.key == Key.escape))
            {
                running = false;
                break;
            }
        }
        if (!running)
            break;
        if (maxFrames > 0 && frames >= maxFrames)
            break;

        const double t = cast(double)(MonoTime.currTime - start).total!"nsecs" / 1_000_000_000.0;
        list.clear();
        recordScene(list, t, platform.logicalSize());

        renderer.beginFrame(platform.pixelSize, platform.devicePixelRatio);
        renderer.draw(list);
        renderer.endFrame();
        auto gpu = cast(GpuRenderer) renderer;
        if (gpu !is null && gpu.frameSkipped)
        {
            // Surface occluded (e.g. just appearing): wait and retry.
            platform.waitEvents(16);
            continue;
        }
        frames++;
    }

    writeln("render_demo: presented ", frames, " frame(s) at ", platform.pixelSize.width, "x",
            platform.pixelSize.height, " pixels (dpr ", platform.devicePixelRatio, ")");
    return 0;
}
