/**
 * M5 counter example.
 *
 * Shows a declarative Dovetail app: a `Component` whose persistent state holds a
 * `Signal!int`, built from theme-aware widgets. Clicking +/−/Reset (or focusing a button and
 * pressing Enter/Space) updates the signal; only the component rebuilds on
 * the next frame.
 *
 * Run: cd examples/counter && dub run --compiler=ldc2
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dovetail;
import std.conv : to;
import std.file : exists;
import std.stdio : stderr, writeln;
import std.string : startsWith;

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

private final class CounterState
{
    Signal!int count;

    this()
    {
        count = new Signal!int(0);
    }
}

private final class CounterApp : Component
{
    override Widget build(BuildContext context)
    {
        auto count = context.state(() => new CounterState()).count;
        const colors = context.theme.colors;
        return new Align(new Container(new Column([
            new Label("Counter", TextRole.heading),
            new Label(count.value.to!string, TextRole.title, Color(0, 0, 0,
                    0), "count"),
            new Label("declarative state · dirty-subtree rebuilds",
                    TextRole.caption), new SizedBox(0, 4),
            new Row([
                new Button("−", () { count.value = count.value - 1; },
                        ButtonStyle.secondary, "dec"), new Button("Reset", () {
                    count.value = 0;
                }, ButtonStyle.secondary, "reset"), new Button("+", () {
                    count.value = count.value + 1;
                }, ButtonStyle.primary, "inc"),
            ], 10, MainAxisAlignment.center, CrossAxisAlignment.center,
            MainAxisSize.min),
        ], 10, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min),
            Insets.all(32), colors.surface, colors.outline, 1, 20), Alignment.center);
    }
}

int main(string[] args)
{
    string backend = "cairo";
    bool showDebug;
    foreach (arg; args[1 .. $])
    {
        if (arg == "--debug")
            showDebug = true;
        else if (arg.startsWith("--backend="))
            backend = arg["--backend=".length .. $];
        else if (arg == "--help" || arg == "-h")
        {
            writeln("usage: counter [--backend=cairo|wgpu] [--debug]");
            return 0;
        }
        else
        {
            stderr.writeln("unknown argument: ", arg);
            return 2;
        }
    }
    const fontPath = findTestFont();
    if (fontPath is null)
    {
        stderr.writeln("counter: could not find tests/fonts/DejaVuSans.ttf");
        return 1;
    }
    auto font = FontFace.load(fontPath);
    runApp(new CounterApp(), Theme.dark(font),
            WindowSpec("Dovetail — counter", 520, 380), backend, true, showDebug);
    return 0;
}
