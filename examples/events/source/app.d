/**
 * M3 event-log demo.
 *
 * Opens a native window through `SdlPlatform` and prints every translated
 * platform event (pointer, wheel, key, text input, focus), plus logical,
 * physical, and DPR metrics on resize. Resize the window or move between
 * displays to see DPR changes; press Esc, close the window, or use the quit
 * shortcut to exit.
 *
 * Usage:
 *   dub run --compiler=ldc2
 *   dub run --compiler=ldc2 -- --timeout-ms=1000   # bounded smoke run
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import core.time : MonoTime, msecs;
import dovetail.events : FocusPhase, Key, KeyAction, Modifiers, PointerPhase;
import dovetail.platform : PlatformEvent, PlatformEventKind, WindowSpec;
import dovetail.platform.sdl : SdlPlatform;
import std.conv : to;
import std.stdio : stderr, writeln;
import std.string : startsWith;

private string modifiersText(const Modifiers modifiers)
{
    string result;
    if (modifiers.ctrl)
        result ~= "ctrl+";
    if (modifiers.alt)
        result ~= "alt+";
    if (modifiers.shift)
        result ~= "shift+";
    if (modifiers.meta)
        result ~= "meta+";
    return result.length == 0 ? "-" : result[0 .. $ - 1];
}

private void logEvent(const PlatformEvent event)
{
    final switch (event.kind)
    {
    case PlatformEventKind.quit:
        writeln("quit");
        break;
    case PlatformEventKind.resized:
        writeln("resized: logical ", event.logicalSize.width, "x",
                event.logicalSize.height, ", pixels ", event.pixelSize.width,
                "x", event.pixelSize.height, ", dpr ", event.devicePixelRatio);
        break;
    case PlatformEventKind.pointer:
        writeln("pointer ", event.pointer.phase,
                " button=", event.pointer.button, " pos=(", event.pointer.position.x,
                ", ", event.pointer.position.y, ") delta=(", event.pointer.delta.x,
                ", ", event.pointer.delta.y, ") clicks=", event.pointer.clickCount,
                " mods=", modifiersText(event.pointer.modifiers));
        break;
    case PlatformEventKind.wheel:
        writeln("wheel pos=(", event.wheel.position.x,
                ", ", event.wheel.position.y, ") delta=(", event.wheel.delta.x,
                ", ", event.wheel.delta.y, ") mods=", modifiersText(event.wheel.modifiers));
        break;
    case PlatformEventKind.key:
        writeln("key ", event.key.key, " ",
                event.key.action, " mods=", modifiersText(event.key.modifiers));
        break;
    case PlatformEventKind.textInput:
        writeln("textInput: \"", event.textInput.text, "\"");
        break;
    case PlatformEventKind.focus:
        writeln(event.focus.phase == FocusPhase.gained
                ? "focus: gained" : "focus: lost");
        break;
    case PlatformEventKind.textEditing:
        writeln("textEditing: \"", event.textEditing.text,
                "\" start=", event.textEditing.start, " length=", event.textEditing.length);
        break;
    case PlatformEventKind.fileDrop:
        writeln("fileDrop: ", event.drop.path);
        break;
    case PlatformEventKind.systemThemeChanged:
        writeln("systemTheme: ", event.systemTheme);
        break;
    }
}

int main(string[] args)
{
    long timeoutMs = -1;
    foreach (arg; args[1 .. $])
    {
        if (arg.startsWith("--timeout-ms="))
        {
            timeoutMs = to!long(arg["--timeout-ms=".length .. $]);
        }
        else if (arg == "--help" || arg == "-h")
        {
            writeln("usage: events [--timeout-ms=N]");
            return 0;
        }
        else
        {
            stderr.writeln("unknown argument: ", arg);
            return 2;
        }
    }

    auto platform = new SdlPlatform();
    try
    {
        platform.open(WindowSpec("Dovetail — events", 720, 440));
    }
    catch (Exception error)
    {
        stderr.writeln("failed to open window: ", error.msg);
        return 1;
    }
    scope (exit)
        platform.close();

    writeln("opened: logical ", platform.logicalSize.width, "x", platform.logicalSize.height,
            ", pixels ", platform.pixelSize.width, "x",
            platform.pixelSize.height, ", dpr ", platform.devicePixelRatio);

    const MonoTime deadline = timeoutMs >= 0 ? MonoTime.currTime + timeoutMs.msecs : MonoTime.init;
    bool running = true;
    while (running)
    {
        PlatformEvent event;
        while (platform.pollEvent(event))
        {
            logEvent(event);
            if (event.kind == PlatformEventKind.quit || (event.kind == PlatformEventKind.key
                    && event.key.key == Key.escape && event.key.action == KeyAction.press))
            {
                running = false;
                break;
            }
        }
        if (!running)
            break;
        if (timeoutMs >= 0 && MonoTime.currTime >= deadline)
        {
            writeln("timeout reached");
            break;
        }
        platform.waitEvents(16);
    }
    return 0;
}
