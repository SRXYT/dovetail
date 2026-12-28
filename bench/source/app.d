/**
 * Layout microbenchmark: measures + arranges a moderately large nested tree
 * repeatedly and reports the average time per layout pass.
 *
 * Run with:
 *   cd bench && dub run -b release --compiler=ldc2
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dovetail.geometry : Constraints, Insets, Rect, Size, Vec2;
import dovetail.layout : Column, Expanded, LayoutNode, Padding, Row, SizedBox;
import dovetail.color : Color, GradientStop, Paint;
import dovetail.geometry : Rect, Size, Vec2;
import dovetail.render.cairo : CairoRenderer;
import dovetail.render.gpu : GpuRenderer;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontFace, TextStyle, shapeText;
import std.datetime.stopwatch : AutoStart, StopWatch;
import std.stdio : writefln;

private enum int columns = 4;
private enum int rows = 120;
private enum int iterations = 2000;

private int nodeCount;

private LayoutNode padded(LayoutNode child)
{
    nodeCount++;
    return new Padding(child, Insets(4, 2, 4, 2));
}

private LayoutNode buildTree()
{
    auto cols = new LayoutNode[](columns);
    foreach (c; 0 .. columns)
    {
        auto children = new LayoutNode[](rows);
        foreach (r; 0 .. rows)
        {
            if (r % 5 == 0)
            {
                nodeCount++;
                children[r] = new Expanded(padded(new SizedBox(10, 18)));
            }
            else
            {
                children[r] = padded(new SizedBox(40 + (r % 7) * 10, 18));
            }
        }
        nodeCount++;
        cols[c] = new Expanded(new Column(children, 4));
    }
    nodeCount += 2;
    auto row = new Row(cols, 12);
    return new Padding(row, Insets.all(16));
}

void main()
{
    auto root = buildTree();
    const constraints = Constraints.tight(Size(1280, 720));
    double checksum = 0;

    // Warm up.
    foreach (_; 0 .. 100)
    {
        const size = root.measure(constraints);
        root.arrange(Rect(0, 0, size.width, size.height));
        checksum += size.width;
    }

    auto watch = StopWatch(AutoStart.yes);
    foreach (_; 0 .. iterations)
    {
        const size = root.measure(constraints);
        root.arrange(Rect(0, 0, size.width, size.height));
        checksum += size.width + size.height;
    }
    watch.stop();

    const long totalNanos = watch.peek.total!"nsecs";
    const double avgMicros = cast(double) totalNanos / iterations / 1000.0;
    writefln("layout_bench: ~%d nodes, %d passes, %.2f ms total, %.1f us/pass (checksum %.0f)",
        nodeCount, iterations, totalNanos / 1_000_000.0, avgMicros, checksum);

    runRenderBench();
}

private void runRenderBench()
{
    auto font = FontFace.load("../tests/fonts/DejaVuSans.ttf");
    const title = shapeText(TextStyle.make(font, 32), "Dovetail render benchmark — 1280x720");
    const body = shapeText(TextStyle.make(font, 16),
        "Cairo rasterization with FreeType glyphs and HarfBuzz shaping.", 520);

    DisplayList list;
    list.fillRect(Rect(0, 0, 640, 360), Paint.linearGradient(Vec2(0, 0), Vec2(640, 360),
        [GradientStop(0, Color(0.08f, 0.09f, 0.14f)),
         GradientStop(1, Color(0.03f, 0.04f, 0.07f))]));
    list.fillRoundedRect(Rect(24, 24, 592, 312), 24, Paint.solid(Color(0.12f, 0.15f, 0.24f)));
    list.strokeRoundedRect(Rect(24, 24, 592, 312), 24, Paint.solid(Color(1, 1, 1, 0.10f)), 1.5);
    foreach (i; 0 .. 12)
    {
        list.fillRoundedRect(Rect(56 + i * 44, 72, 32, 32), 10,
            Paint.solid(Color(0.30f + i * 0.05f, 0.40f, 0.90f - i * 0.04f)));
    }
    list.drawText(title, Vec2(56, 128), Paint.solid(Color.white));
    list.drawText(body, Vec2(56, 184), Paint.solid(Color(0.80f, 0.84f, 0.92f)));
    list.pushClipRect(Rect(40, 250, 560, 56));
    list.fillRect(Rect(30, 240, 580, 80), Paint.linearGradient(Vec2(30, 240), Vec2(610, 320),
        [GradientStop(0, Color(0.49f, 0.36f, 1.0f)),
         GradientStop(1, Color(0.13f, 0.83f, 0.93f))]));
    list.popClip();

    auto renderer = new CairoRenderer();
    scope (exit)
        renderer.close();
    const pixelSize = Size(1280, 720);
    const double dpr = 2.0;
    enum int renderIterations = 300;
    foreach (_; 0 .. 10)
    {
        renderer.beginFrame(pixelSize, dpr);
        renderer.draw(list);
        renderer.endFrame();
    }
    auto watch = StopWatch(AutoStart.yes);
    foreach (_; 0 .. renderIterations)
    {
        renderer.beginFrame(pixelSize, dpr);
        renderer.draw(list);
        renderer.endFrame();
    }
    watch.stop();
    const long nanos = watch.peek.total!"nsecs";
    const double avgMs = cast(double) nanos / renderIterations / 1_000_000.0;
    writefln("render_bench: %d frames at 1280x720 physical (640x360 logical @2x), %.1f ms total, %.2f ms/frame",
        renderIterations, nanos / 1_000_000.0, avgMs);

    // GPU offscreen benchmark (includes readback copy + map for golden-style inspection).
    auto gpu = new GpuRenderer();
    scope (exit)
        gpu.close();
    enum int gpuIterations = 120;
    foreach (_; 0 .. 10)
    {
        gpu.beginFrame(pixelSize, dpr);
        gpu.draw(list);
        gpu.endFrame();
    }
    auto gpuWatch = StopWatch(AutoStart.yes);
    foreach (_; 0 .. gpuIterations)
    {
        gpu.beginFrame(pixelSize, dpr);
        gpu.draw(list);
        gpu.endFrame();
    }
    gpuWatch.stop();
    const long gpuNanos = gpuWatch.peek.total!"nsecs";
    const double gpuAvgMs = cast(double) gpuNanos / gpuIterations / 1_000_000.0;
    writefln("gpu_bench: %d frames at 1280x720 physical (offscreen + readback), %.1f ms total, %.2f ms/frame",
        gpuIterations, gpuNanos / 1_000_000.0, gpuAvgMs);
}
