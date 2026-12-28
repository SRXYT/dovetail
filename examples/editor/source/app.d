/**
 * Text editor example.
 *
 * Shows how Dovetail parts work together in an application with files: tabs that
 * keep their undo history, find and replace, menus with shortcuts, native file
 * dialogs, a question before losing changes, themes and a custom title bar.
 *
 * - `document`: a text and its file
 * - `search`: find and replace
 * - `workspace`: state and commands
 * - `views`: the window
 *
 * Run: cd examples/editor && dub run --compiler=ldc2 -- [FILE...]
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dovetail;
import std.algorithm : find, map;
import std.path : absolutePath, buildNormalizedPath;
import std.stdio : stderr, writefln;
import std.string : startsWith;
import std.uni : icmp;
import views : EditorApp;

int main(string[] args)
{
    string backend = "cairo";
    string themeName = "Dark";
    string[] files;
    foreach (arg; args[1 .. $])
    {
        if (arg.startsWith("--backend="))
            backend = arg["--backend=".length .. $];
        else if (arg.startsWith("--theme="))
            themeName = arg["--theme=".length .. $];
        else if (arg == "--help" || arg == "-h")
        {
            writefln("usage: editor [--backend=cairo|wgpu] [--theme=NAME] [FILE...]");
            return 0;
        }
        else if (arg.startsWith("--"))
        {
            stderr.writeln("editor: unknown option: ", arg);
            return 2;
        }
        else
            files ~= buildNormalizedPath(absolutePath(arg));
    }
    if (backend != "cairo" && backend != "wgpu")
    {
        stderr.writeln("editor: unknown backend: ", backend, " (expected cairo or wgpu)");
        return 2;
    }
    const preset = themePresets().find!(p => icmp(p.name, themeName) == 0);
    if (preset.length == 0)
    {
        stderr.writefln("editor: unknown theme: %s (expected one of: %-(%s, %))",
                themeName, themePresets().map!(p => p.name));
        return 2;
    }

    auto book = FontBook.system();
    Theme theme = book.hasFamily("system") ? Theme.dark(book, "system") : Theme.dark(
            FontFace.load(resourcePath("../../tests/fonts/DejaVuSans.ttf")));
    FontFace textFont = book.hasFamily("Menlo") ? book.resolve("Menlo") : null;

    auto window = WindowSpec("Untitled", 960, 680);
    window.minWidth = 720;
    window.minHeight = 320;
    window.titleBar = TitleBarStyle.overlay;
    // Cmd+W closes a tab.
    window.closeShortcut = false;
    return runApp(new EditorApp(preset[0].name, textFont, files),
            theme.withColors(preset[0].colors), window, backend);
}
