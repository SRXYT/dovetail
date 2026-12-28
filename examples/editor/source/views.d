/**
 * What the editor window shows: title bar with menus, tabs, search bar, text
 * and status bar. Each part is a component that rebuilds only when the state
 * it reads changes.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module views;

import dovetail;
import document : Document, locationOf;
import std.algorithm : map, splitter;
import std.array : array;
import std.format : format;
import std.range : walkLength;
import workspace : Workspace;

version (OSX)
{
    private enum string commandName = "Cmd+";
    private enum Modifiers command = Modifiers(false, false, false, true);
    private enum Modifiers shiftCommand = Modifiers(true, false, false, true);
}
else
{
    private enum string commandName = "Ctrl+";
    private enum Modifiers command = Modifiers(false, true, false, false);
    private enum Modifiers shiftCommand = Modifiers(true, true, false, false);
}

private enum Color transparent = Color(0, 0, 0, 0);

private Button iconButton(IconName icon, void delegate() action, string key = "")
{
    auto button = new Button("", action, ButtonStyle.plain, key);
    button.icon = icon;
    button.size = ButtonSize.small;
    button.keepsFocus = true;
    return button;
}

private Button smallButton(string label, void delegate() action, string key = "")
{
    auto button = new Button(label, action, ButtonStyle.secondary, key);
    button.size = ButtonSize.small;
    button.keepsFocus = true;
    return button;
}

/// A row that fills the width with vertically centered children.
private Row bar(Widget[] children, double gap)
{
    return new Row(children, gap, MainAxisAlignment.start,
            CrossAxisAlignment.center, MainAxisSize.max);
}

/// The whole window.
final class EditorApp : Component
{
    private string _themeName;
    private FontFace _font;
    private string[] _files;

    /// Creates the application, which opens `files` when it starts. `font` is
    /// for the text; null uses that of the theme.
    this(string themeName, FontFace font, string[] files)
    {
        _themeName = themeName;
        _font = font;
        _files = files;
    }

    override Widget build(BuildContext context)
    {
        auto workspace = context.state(() {
            auto created = new Workspace(context.runtime, _themeName);
            foreach (file; _files)
                created.open(file);
            return created;
        });
        Widget[] parts = shortcuts(workspace);
        parts ~= new WindowBar(workspace);
        parts ~= new DocumentTabs(workspace);
        if (workspace.searching.value)
        {
            parts ~= new Shortcut(Key.escape, Modifiers.init, &workspace.endSearch, "escape");
            parts ~= new SearchBar(workspace);
        }
        parts ~= new Expanded(new TextPane(workspace, _font));
        parts ~= new StatusBar(workspace);
        parts ~= new Messages(workspace);
        return new Column(parts, 0, MainAxisAlignment.start,
                CrossAxisAlignment.stretch, MainAxisSize.max);
    }

    private static Widget[] shortcuts(Workspace workspace)
    {
        Widget[] result;
        void add(Key key, Modifiers modifiers, void delegate() action, string name)
        {
            result ~= new Shortcut(key, modifiers, () {
                // A question has to be answered first.
                if (workspace.confirming.value is null)
                    action();
            }, name);
        }

        add(Key.n, command, &workspace.create, "new");
        add(Key.t, command, &workspace.create, "new-tab");
        add(Key.o, command, &workspace.chooseFiles, "open");
        add(Key.s, command, &workspace.save, "save");
        add(Key.s, shiftCommand, &workspace.saveAs, "save-as");
        add(Key.w, command, () { workspace.close(workspace.active.value); }, "close");
        add(Key.f, command, &workspace.startSearch, "find");
        add(Key.g, command, &workspace.findNext, "find-next");
        add(Key.g, shiftCommand, &workspace.findPrevious, "find-previous");
        add(Key.equal, command, () { workspace.zoom(1); }, "zoom-in");
        add(Key.equal, shiftCommand, () { workspace.zoom(1); }, "zoom-in-shift");
        add(Key.minus, command, () { workspace.zoom(-1); }, "zoom-out");
        add(Key.digit0, command, &workspace.resetZoom, "zoom-reset");
        enum control = Modifiers(false, true, false, false);
        enum shiftControl = Modifiers(true, true, false, false);
        add(Key.tab, control, () { workspace.activateNext(1); }, "next-tab");
        add(Key.tab, shiftControl, () { workspace.activateNext(-1); }, "previous-tab");
        return result;
    }
}

/// Title bar with the menus and the name of the document.
private final class WindowBar : Component
{
    private Workspace _workspace;

    this(Workspace workspace)
    {
        super("window-bar");
        _workspace = workspace;
    }

    override Widget build(BuildContext context)
    {
        const string name = _workspace.active.value.name ~ (_workspace.active.value.modified
                ? " — Edited" : "");
        context.runtime.setWindowTitle(name);
        return new TitleBar(bar([
            new MenuButton("File", &fileMenu, "file-menu"),
            new MenuButton("Edit", &editMenu, "edit-menu"),
            new MenuButton("View", &viewMenu, "view-menu"),
            new Expanded(new Align(new Label(name, TextRole.caption))),
            new WindowControls(),
        ], 2));
    }

    private PopupMenuItem[] fileMenu()
    {
        auto workspace = _workspace;
        return [
            PopupMenuItem("New", &workspace.create, true, commandName ~ "N", IconName.add),
            PopupMenuItem("Open…", &workspace.chooseFiles, true, commandName ~ "O",
                    IconName.folder), PopupMenuItem.separator(),
            PopupMenuItem("Save", &workspace.save, true, commandName ~ "S",
                    IconName.download),
            PopupMenuItem("Save as…", &workspace.saveAs, true, "Shift+" ~ commandName ~ "S"),
            PopupMenuItem.separator(), PopupMenuItem("Close", () {
                workspace.close(workspace.active.value);
            }, true, commandName ~ "W", IconName.close),
        ];
    }

    private PopupMenuItem[] editMenu()
    {
        auto controller = _workspace.active.value.controller;
        const bool selected = !controller.selection.empty;
        version (OSX)
            enum string redoKeys = "Shift+Cmd+Z";
        else
            enum string redoKeys = "Ctrl+Y";
        return [
            PopupMenuItem("Undo", &controller.undo, controller.canUndo, commandName ~ "Z"),
            PopupMenuItem("Redo", &controller.redo, controller.canRedo, redoKeys),
            PopupMenuItem.separator(),
            PopupMenuItem("Cut", &controller.cut, selected, commandName ~ "X"),
            PopupMenuItem("Copy", &controller.copy, selected, commandName ~ "C"),
            PopupMenuItem("Paste", &controller.paste, true, commandName ~ "V"),
            PopupMenuItem("Select all", &controller.selectAll, true, commandName ~ "A"),
            PopupMenuItem.separator(),
            PopupMenuItem("Find and replace…", &_workspace.startSearch,
                    true, commandName ~ "F", IconName.search),
        ];
    }

    private PopupMenuItem[] viewMenu()
    {
        auto workspace = _workspace;
        PopupMenuItem[] items = [
            PopupMenuItem("Line numbers", () {
                workspace.lineNumbers.value = !workspace.lineNumbers.value;
            }, true, "", IconName.none, workspace.lineNumbers.value),
            PopupMenuItem.separator(), PopupMenuItem("Larger text", () {
                workspace.zoom(1);
            }, true, commandName ~ "+"), PopupMenuItem("Smaller text", () {
                workspace.zoom(-1);
            }, true, commandName ~ "-"),
            PopupMenuItem("Default size", &workspace.resetZoom, true,
                    commandName ~ "0"), PopupMenuItem.separator(),
        ];
        return items ~ themePresets().map!(preset => themeItem(preset)).array;
    }

    private PopupMenuItem themeItem(ThemePreset preset)
    {
        return PopupMenuItem(preset.name, () { _workspace.useTheme(preset); },
                true, "", IconName.none, preset.name == _workspace.themeName.value);
    }
}

/// One tab for each open document.
private final class DocumentTabs : Component
{
    private Workspace _workspace;

    this(Workspace workspace)
    {
        super("tabs");
        _workspace = workspace;
    }

    override Widget build(BuildContext context)
    {
        Widget[] tabs = _workspace.documents.value.map!(document => tab(document,
                context.theme)).array;
        tabs ~= iconButton(IconName.add, &_workspace.create, "new-tab");
        auto row = new Row(tabs, 4, MainAxisAlignment.start,
                CrossAxisAlignment.center, MainAxisSize.min);
        return new SizedBox(new Padding(new ScrollView(row, Axis.horizontal),
                Insets(8, 2, 8, 4)), 0, 40);
    }

    private Widget tab(Document document, Theme theme)
    {
        const bool selected = document is _workspace.active.value;
        auto name = new Button((document.modified ? "• " : "") ~ document.name, () {
            _workspace.activate(document);
        }, ButtonStyle.plain);
        name.size = ButtonSize.small;
        name.keepsFocus = true;
        return new Container(new Row([
            name, iconButton(IconName.close, () { _workspace.close(document); })
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min), Insets.init, selected
            ? theme.colors.surfaceVariant : transparent, transparent, 0, theme.radiusSmall);
    }
}

/// Fields and buttons for find and replace.
private final class SearchBar : Component
{
    private Workspace _workspace;

    this(Workspace workspace)
    {
        super("search-bar");
        _workspace = workspace;
    }

    override Widget build(BuildContext context)
    {
        auto workspace = _workspace;
        auto find = new TextField(workspace.query.value, "Find", (string text) {
            workspace.query.value = text;
        }, "find");
        find.icon = IconName.search;
        find.controller = workspace.queryController;
        find.onSubmitted = (string) { workspace.findNext(); };
        auto replace = new TextField(workspace.replacement.value, "Replace with", (string text) {
            workspace.replacement.value = text;
        }, "replace");
        replace.onSubmitted = (string) { workspace.replaceNext(); };
        return new Container(bar([
            new Expanded(find),
            new SizedBox(new Align(new Label(progress(), TextRole.caption)), 72,
                    24),
            iconButton(IconName.chevronUp, &workspace.findPrevious, "previous"),
            iconButton(IconName.chevronDown, &workspace.findNext, "next"),
            new Checkbox("Match case", workspace.matchCase.value, (bool on) {
                workspace.matchCase.value = on;
            }), new Expanded(replace),
            smallButton("Replace", &workspace.replaceNext, "replace-one"),
            smallButton("All", &workspace.replaceAll, "replace-all"),
            iconButton(IconName.close, &workspace.endSearch, "end-search"),
        ], 6), Insets(12, 6, 12, 6), context.theme.colors.surface, transparent, 0, 0);
    }

    /// Which match is selected, such as "2 of 7".
    private string progress()
    {
        const size_t total = _workspace.matches.length;
        const size_t selected = _workspace.selectedMatch(_workspace.active.value.selection.value);
        if (total == 0)
            return _workspace.query.value.length > 0 ? "No results" : "";
        return selected > 0 ? format("%d of %d", selected, total) : format("%d found", total);
    }
}

/// The text of the document on screen.
private final class TextPane : Component
{
    private Workspace _workspace;
    private FontFace _font;

    this(Workspace workspace, FontFace font)
    {
        super("text-pane");
        _workspace = workspace;
        _font = font;
    }

    override Widget build(BuildContext context)
    {
        cast(void) context;
        auto document = _workspace.active.value;
        auto area = new TextArea(document.text.value,
                "Start typing, or open a file with " ~ commandName ~ "O", (string text) {
            document.text.value = text;
        }, "text");
        area.controller = document.controller;
        area.scrollController = document.scroll;
        area.fillHeight = true;
        area.framed = false;
        area.lineNumbers = _workspace.lineNumbers.value;
        area.tabText = "    ";
        area.autoIndent = true;
        area.font = _font;
        area.fontSize = _workspace.fontSize.value;
        area.highlights = _workspace.matches;
        return new Row([new Expanded(area), new Scrollbar(document.scroll)], 0,
                MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max);
    }
}

/// Caret position, size of the text and format of the file.
private final class StatusBar : Component
{
    private Workspace _workspace;

    this(Workspace workspace)
    {
        super("status-bar");
        _workspace = workspace;
    }

    override Widget build(BuildContext context)
    {
        auto document = _workspace.active.value;
        const string text = document.text.value;
        const selection = document.selection.value;
        const location = locationOf(text, selection.cursor);
        string place = format("Line %d, column %d", location.line, location.column);
        if (!selection.empty)
            place ~= format("  ·  %d selected", text[selection.start .. selection.end].walkLength);
        return new Container(bar([
            new Label(place, TextRole.caption), new Spacer(),
            new Label(format("%d words", text.splitter.walkLength), TextRole.caption),
            new Label(document.windowsLineEndings ? "CRLF" : "LF",
                    TextRole.caption), new Label("UTF-8", TextRole.caption),
        ], 16), Insets(12, 5, 12, 6), context.theme.colors.surface, transparent, 0, 0);
    }
}

/// Question about unsaved changes and reports of problems.
private final class Messages : Component
{
    private Workspace _workspace;

    this(Workspace workspace)
    {
        super("messages");
        _workspace = workspace;
    }

    override Widget build(BuildContext context)
    {
        cast(void) context;
        auto workspace = _workspace;
        Widget[] shown;
        if (auto document = workspace.confirming.value)
        {
            auto save = new Button("Save", &workspace.saveAndClose, ButtonStyle.primary, "save");
            save.autofocus = true;
            shown ~= new AlertDialog("Save changes to " ~ document.name ~ "?",
                    "Your changes are lost if you don't save them.",
                    [
                        new Button("Don't save", &workspace.discardAndClose,
                            ButtonStyle.ghost, "discard"),
                        new Button("Cancel", &workspace.cancelClosing,
                            ButtonStyle.secondary, "cancel"), save,
            ], &workspace.cancelClosing, false, true, "confirm");
        }
        if (workspace.problem.value.length > 0)
        {
            auto toast = new Toast(workspace.problem.value, 6, () {
                workspace.problem.value = "";
            });
            toast.kind = ToastKind.error;
            shown ~= toast;
        }
        return new Column(shown, 0, MainAxisAlignment.start,
                CrossAxisAlignment.start, MainAxisSize.min);
    }
}

unittest
{
    // The whole window: typing, searching, tabs, menus and closing.
    import dovetail.testing : WidgetTester;
    import std.algorithm : canFind;

    auto font = FontFace.load("../../tests/fonts/DejaVuSans.ttf");
    auto tester = WidgetTester(Theme.dark(font), Size(960, 600));
    tester.pumpWidget(new EditorApp("Dark", font, null));
    bool shows(string text)
    {
        return tester.findAll((Widget w) {
            auto label = cast(Label) w;
            auto button = cast(Button) w;
            return (label !is null && label.text == text) || (button !is null && button.label
                == text);
        }).length > 0;
    }

    void press(Key key, Modifiers modifiers = Modifiers.init)
    {
        tester.pressKey(key, modifiers);
        tester.pump();
    }

    tester.typeText("one two");
    press(Key.enter);
    tester.typeText("two");
    tester.pump();
    assert(shows("Line 2, column 4") && shows("3 words") && shows("• Untitled"));

    press(Key.f, command);
    tester.typeText("two");
    tester.pump();
    assert(shows("2 found"));
    press(Key.enter);
    assert(shows("1 of 2") && shows("Line 1, column 8  ·  3 selected"));
    press(Key.escape);
    assert(tester.findAll((Widget w) => cast(SearchBar) w !is null).length == 0);
    tester.typeText("2");
    tester.pump();
    assert(shows("Line 1, column 6"), "Escape returns to the text");

    press(Key.n, command);
    assert(shows("Line 1, column 1") && shows("Untitled") && shows("• Untitled"));
    press(Key.w, command);
    press(Key.w, command);
    assert(shows("Don't save") && tester.focusedWidget.key == "save");
    tester.tapWidget((Widget w) => w.key == "discard");
    tester.pump();
    assert(!shows("Don't save") && shows("0 words"));

    tester.tapWidget((Widget w) => w.key == "view-menu");
    tester.pump();
    assert(tester.findAll((Widget w) => cast(MenuRow) w !is null).length > 4);

    // Commands from a menu leave the caret where it was.
    press(Key.escape);
    tester.typeText("x");
    tester.pump();
    assert(shows("Line 1, column 2"));
    double fontSize()
    {
        return (cast(TextArea) tester.requireElement((Widget w) => w.key == "text").widget)
            .fontSize;
    }

    press(Key.equal, command);
    press(Key.equal, command);
    assert(fontSize == 16);
    press(Key.digit0, command);
    press(Key.minus, command);
    assert(fontSize == 13);
}
