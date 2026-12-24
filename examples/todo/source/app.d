/**
 * M5 todo example.
 *
 * Exercises the M5 widget set together: controlled TextField + Add button,
 * keyed list reconciliation, Checkbox completion toggles, Delete buttons,
 * ScrollView for long lists, and theme tokens.
 *
 * Run: cd examples/todo && dub run --compiler=ldc2
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dgui;
import std.conv : to;
import std.file : exists;
import std.stdio : stderr, writeln;
import std.string : startsWith;
import std.string : strip;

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

private struct TodoItem
{
    string text;
    bool done;
}

private final class TodoApp : Component
{
    private Signal!(TodoItem[]) items;
    private Signal!string draft;

    this()
    {
        items = new Signal!(TodoItem[])([]);
        draft = new Signal!string("");
    }

    private void addItem()
    {
        const text = draft.value.strip;
        if (text.length == 0)
            return;
        auto next = items.value.dup;
        next ~= TodoItem(text, false);
        items.value = next;
        draft.value = "";
    }

    private void setDone(size_t index, bool done)
    {
        auto next = items.value.dup;
        if (index < next.length)
        {
            next[index].done = done;
            items.value = next;
        }
    }

    private void removeAt(size_t index)
    {
        auto current = items.value;
        if (index < current.length)
            items.value = current[0 .. index] ~ current[index + 1 .. $];
    }

    private Widget buildRow(size_t index, TodoItem item, ColorScheme colors)
    {
        // Build each row in its own function call so the callbacks capture a
        // distinct `index` parameter. Closures created directly in a loop
        // would all share the same captured variable (D closure rule).
        return new Container(new Row([
            new Checkbox("", item.done, (bool done) { setDone(index, done); }),
            new Expanded(new Label(item.text, item.done ? TextRole.caption
                    : TextRole.body)), new Button("Delete", () {
                removeAt(index);
            }, ButtonStyle.secondary),
        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max), Insets(12,
                6, 12, 6), colors.surfaceVariant.withAlpha(0.55f), Color(0, 0,
                0, 0), 0, 10, "todo-" ~ item.text);
    }

    override Widget build(BuildContext context)
    {
        const theme = context.theme;
        const colors = theme.colors;
        const list = items.value;
        size_t completed;
        foreach (item; list)
        {
            if (item.done)
                completed++;
        }

        Widget[] rows;
        foreach (i, item; list)
            rows ~= buildRow(i, item, colors);

        Widget listContent;
        if (rows.length == 0)
        {
            listContent = new Padding(new Label("Nothing to do yet — add a task above.",
                    TextRole.caption), Insets(4, 12, 4, 12));
        }
        else
        {
            listContent = new Column(rows, 8, MainAxisAlignment.start,
                    CrossAxisAlignment.stretch, MainAxisSize.min);
        }

        return new Padding(new Column([
            new Label("Todo", TextRole.title),
            new Label(completed.to!string ~ " of " ~ list.length.to!string ~ " done",
                    TextRole.caption),
            new Row([
                new Expanded(new TextField(draft.value, "What needs doing?", (string value) {
                        draft.value = value;
                    }, "draft")), new Button("Add", () { addItem(); }, ButtonStyle.primary, "add"),

            

        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max), new Divider(1, Color(0, 0,
                0, 0)), new Expanded(new ScrollView(listContent, Axis.vertical, null, "list")),
            new Label("M5 widgets · controlled TextField · keyed list · ScrollView",
                    TextRole.caption),], 10, MainAxisAlignment.start,
            CrossAxisAlignment.stretch, MainAxisSize.max), Insets.all(24));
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
            writeln("usage: todo [--backend=cairo|wgpu] [--debug]");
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
        stderr.writeln("todo: could not find tests/fonts/DejaVuSans.ttf");
        return 1;
    }
    auto font = FontFace.load(fontPath);
    runApp(new TodoApp(), Theme.dark(font), WindowSpec("dgui — todo", 640,
            520), backend, true, showDebug);
    return 0;
}
