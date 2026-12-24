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

import dgui;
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
}
