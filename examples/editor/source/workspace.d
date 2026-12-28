/**
 * State and commands of the editor: open documents, files, search and
 * settings. The views in `views` only show it and call its commands.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module workspace;

import dovetail;
import document : Document;
import search : findAll, matchAfter, matchBefore, replaceMatches;
import std.algorithm : canFind, clamp, countUntil, filter, startsWith;
import std.array : array;
import std.conv : to;
import std.path : baseName;

/// Smallest, default and largest font size of the text.
private enum int smallestFont = 8;
/// ditto
private enum int defaultFont = 14;
/// ditto
private enum int largestFont = 40;

/// Everything the window shows.
final class Workspace
{
    /// Open documents in the order of their tabs; at least one.
    Signal!(Document[]) documents;
    /// The document on screen.
    Signal!Document active;
    /// Document whose changes the user is asked about, or null.
    Signal!Document confirming;
    /// Problem to report, or an empty string.
    Signal!string problem;

    /// Whether the search bar is shown.
    Signal!bool searching;
    /// Text to find.
    Signal!string query;
    /// Text to put in its place.
    Signal!string replacement;
    /// Whether upper and lower case differ in a search.
    Signal!bool matchCase;
    /// Gives the search bar's field the focus.
    TextController queryController;

    /// Font size of the text.
    Signal!int fontSize;
    /// Whether lines are numbered.
    Signal!bool lineNumbers;
    /// Name of the theme preset in use.
    Signal!string themeName;

    private UiRuntime _runtime;
    // Matches of the latest search, and what they were found in.
    private Computed!(TextRange[]) _matches;
    // Documents still to be closed, the next one first.
    private Document[] _closing;
    // Whether the application ends once those are closed.
    private bool _quitting;

    /// Creates the state with one empty document.
    this(UiRuntime runtime, string themeName)
    {
        _runtime = runtime;
        auto first = new Document();
        documents = new Signal!(Document[])([first]);
        active = new Signal!Document(first);
        confirming = new Signal!Document(null);
        problem = new Signal!string("");
        searching = new Signal!bool(false);
        query = new Signal!string("");
        replacement = new Signal!string("");
        matchCase = new Signal!bool(false);
        queryController = new TextController();
        fontSize = new Signal!int(defaultFont);
        lineNumbers = new Signal!bool(true);
        this.themeName = new Signal!string(themeName);
        _matches = new Computed!(TextRange[])(() => searching.value
                ? findAll(active.value.text.value, query.value, matchCase.value) : null);
        first.controller.focus();
        runtime.onCloseRequest = &requestQuit;
        runtime.onFileDrop = (string path) { open(path); };
    }

    // Documents.

    /// Shows `document` and puts the caret into it.
    void activate(Document document)
    {
        active.value = document;
        document.controller.focus();
    }

    /// Shows the document `step` tabs further, starting over at the end.
    void activateNext(int step)
    {
        const ptrdiff_t count = documents.value.length;
        const ptrdiff_t index = documents.value.countUntil!(d => d is active.value);
        activate(documents.value[(index + step + count) % count]);
    }

    /// Adds an empty document.
    void create()
    {
        add(new Document());
    }

    private void add(Document document)
    {
        // An empty document that nobody used makes room.
        documents.value = documents.value.filter!(d => !(document.path.value.length > 0
                && d is active.value && d.untouched)).array ~ document;
        activate(document);
    }

    /// Opens the file at `path`, or shows it when it is open already.
    void open(string path)
    {
        foreach (document; documents.value)
        {
            if (document.path.value == path)
            {
                activate(document);
                return;
            }
        }
        attempt("Could not open " ~ baseName(path), () {
            add(Document.load(path));
        });
    }

    /// Lets the user choose files to open.
    void chooseFiles()
    {
        _runtime.openFileDialog("Open", "", [], true, (string[] paths) {
            foreach (path; paths)
                open(path);
        });
    }

    /// Saves the document on screen, asking for a file if it has none.
    void save()
    {
        saveThen(active.value, null);
    }

    /// Saves the document on screen to a file of the user's choice.
    void saveAs()
    {
        chooseFileFor(active.value, null);
    }

    /// Saves `document` and calls `next` if that worked.
    private void saveThen(Document document, void delegate() next)
    {
        if (document.path.value.length == 0)
            chooseFileFor(document, next);
        else
            write(document, document.path.value, next);
    }

    private void chooseFileFor(Document document, void delegate() next)
    {
        const string suggestion = document.path.value.length > 0
            ? document.path.value : "Untitled.txt";
        _runtime.saveFileDialog("Save", suggestion, [], (string path) {
            if (path.length > 0)
                write(document, path, next);
            else
                cancelClosing();
        });
    }

    private void write(Document document, string path, void delegate() next)
    {
        const bool saved = attempt("Could not save " ~ baseName(path), () {
            document.save(path);
        });
        if (!saved)
            cancelClosing();
        else if (next !is null)
            next();
    }

    /// Runs `action` and reports its failure. Returns true if it succeeded.
    private bool attempt(string failure, void delegate() action)
    {
        try
        {
            action();
            return true;
        }
        catch (Exception e)
        {
            problem.value = failure ~ ": " ~ e.msg;
            return false;
        }
    }

    // Closing. Documents with changes are closed one after the other, each
    // after a question that is answered with the three commands below.

    /// Closes `document`, asking first when it has changes.
    void close(Document document)
    {
        _closing = [document];
        closeNext();
    }

    /// Closes everything and ends the application. Returns true if that can
    /// happen right away.
    private bool requestQuit()
    {
        _closing = documents.value.filter!(d => d.modified).array;
        if (_closing.length == 0)
            return true;
        _quitting = true;
        closeNext();
        return false;
    }

    private void closeNext()
    {
        confirming.value = null;
        if (_closing.length > 0 && _closing[0].modified)
        {
            activate(_closing[0]);
            confirming.value = _closing[0];
        }
        else if (_closing.length > 0)
            finishClosing();
        else if (_quitting)
            _runtime.quit();
    }

    /// Removes the first document to be closed and goes on with the next one.
    private void finishClosing()
    {
        const document = _closing[0];
        _closing = _closing[1 .. $];
        auto open = documents.value;
        const ptrdiff_t index = open.countUntil!(d => d is document);
        auto rest = open[0 .. index] ~ open[index + 1 .. $];
        if (rest.length == 0)
            rest = [new Document()];
        documents.value = rest;
        if (document is active.value)
            activate(rest[index < rest.length ? index : $ - 1]);
        closeNext();
    }

    /// Answers the question about changes: save them.
    void saveAndClose()
    {
        auto document = confirming.value;
        confirming.value = null;
        saveThen(document, &finishClosing);
    }

    /// Answers the question about changes: drop them.
    void discardAndClose()
    {
        confirming.value = null;
        finishClosing();
    }

    /// Answers the question about changes: keep the document open.
    void cancelClosing()
    {
        confirming.value = null;
        _closing = null;
        _quitting = false;
    }

    // Search.

    /// Matches of the query in the document on screen.
    @property TextRange[] matches()
    {
        return _matches.value;
    }

    /// Opens the search bar with the selected text, if that is one line.
    void startSearch()
    {
        auto document = active.value;
        const selection = document.controller.selection;
        const string selected = document.text.value[selection.start .. selection.end];
        if (selected.length > 0 && !selected.canFind('\n'))
            query.value = selected;
        searching.value = true;
        queryController.select(0, query.value.length);
        queryController.focus();
    }

    /// Closes the search bar.
    void endSearch()
    {
        searching.value = false;
        active.value.controller.focus();
    }

    /// Selects the next match after the caret.
    void findNext()
    {
        if (matches.length > 0)
            selectMatch(matchAfter(matches, active.value.controller.selection.end));
    }

    /// Selects the match before the caret.
    void findPrevious()
    {
        if (matches.length > 0)
            selectMatch(matchBefore(matches, active.value.controller.selection.start));
    }

    private void selectMatch(size_t index)
    {
        const match = matches[index];
        active.value.controller.select(match.start, match.end);
    }

    /// Number of the selected match, counted from 1, or 0.
    size_t selectedMatch(TextSelection selection)
    {
        return 1 + matches.countUntil(TextRange(selection.start, selection.end));
    }

    /// Replaces the selected match and goes to the next one.
    void replaceNext()
    {
        auto controller = active.value.controller;
        if (selectedMatch(controller.selection) > 0)
            controller.replaceSelection(replacement.value);
        findNext();
    }

    /// Replaces every match, as one step for undo.
    void replaceAll()
    {
        if (matches.length == 0)
            return;
        auto controller = active.value.controller;
        const size_t caret = controller.selection.start;
        const string replaced = replaceMatches(active.value.text.value, matches, replacement.value);
        controller.selectAll();
        controller.replaceSelection(replaced);
        controller.select(caret, caret);
    }

    // Appearance.

    /// Makes the text larger or smaller by `steps`.
    void zoom(int steps)
    {
        fontSize.value = clamp(fontSize.value + steps, smallestFont, largestFont);
    }

    /// Returns to the default font size.
    void resetZoom()
    {
        fontSize.value = defaultFont;
    }

    /// Switches to a theme preset.
    void useTheme(ThemePreset preset)
    {
        themeName.value = preset.name;
        _runtime.theme = _runtime.theme.withColors(preset.colors);
    }
}

version (unittest)
{
    import dovetail.testing : WidgetTester;
    import std.file : deleteme, exists, readText, remove;

    private Theme testTheme()
    {
        return Theme.dark(FontFace.load("../../tests/fonts/DejaVuSans.ttf"));
    }

    /// Gives a workspace the input that its views would show.
    private final class Host : Component
    {
        Workspace workspace;

        override Widget build(BuildContext context)
        {
            if (workspace is null)
                workspace = new Workspace(context.runtime, "Dark");
            auto document = workspace.active.value;
            auto area = new TextArea(document.text.value, "", (string text) {
                document.text.value = text;
            });
            area.controller = document.controller;
            return area;
        }
    }
}

unittest
{
    // Search and replace act on the document on screen.
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto host = new Host();
    tester.pumpWidget(host);
    auto workspace = host.workspace;
    auto document = workspace.active.value;
    document.text.value = "cat dog Cat";
    tester.pump();
    document.controller.select(0, 3);
    workspace.startSearch();
    assert(workspace.query.value == "cat" && workspace.matches.length == 2);
    workspace.findNext();
    assert(document.selection.value == TextSelection(8, 11));
    assert(workspace.selectedMatch(document.selection.value) == 2);
    workspace.findNext();
    assert(document.selection.value == TextSelection(0, 3), "starts over");
    workspace.findPrevious();
    assert(document.selection.value == TextSelection(8, 11));
    workspace.replacement.value = "bird";
    workspace.replaceNext();
    assert(document.text.value == "cat dog bird");
    workspace.replacement.value = "cat cat";
    workspace.replaceAll();
    assert(document.text.value == "cat cat dog bird");
    document.controller.undo();
    assert(document.text.value == "cat dog bird");
    workspace.endSearch();
    assert(workspace.matches.length == 0);
}

unittest
{
    // Closing asks about changes, for one document or for all of them.
    const string file = deleteme ~ "-workspace.txt";
    scope (exit)
        if (exists(file))
            remove(file);
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto host = new Host();
    tester.pumpWidget(host);
    auto workspace = host.workspace;
    auto first = workspace.active.value;
    first.save(file);
    workspace.create();
    auto second = workspace.active.value;
    assert(workspace.documents.value == [first, second]);
    workspace.activateNext(1);
    assert(workspace.active.value is first);

    workspace.close(second);
    assert(workspace.documents.value == [first] && workspace.confirming.value is null);
    first.text.value = "changed";
    workspace.close(first);
    assert(workspace.confirming.value is first);
    workspace.cancelClosing();
    assert(workspace.confirming.value is null && workspace.documents.value == [
        first
    ]);

    workspace.create();
    workspace.active.value.text.value = "draft";
    assert(!tester.runtime.requestClose() && workspace.confirming.value is first);
    workspace.saveAndClose();
    assert(readText(file) == "changed" && workspace.confirming.value !is null);
    assert(!tester.runtime.closeRequested);
    // The save dialog of a headless runtime is cancelled, which stops closing.
    workspace.saveAndClose();
    assert(!tester.runtime.closeRequested && workspace.confirming.value is null);
    assert(!tester.runtime.requestClose());
    workspace.discardAndClose();
    assert(tester.runtime.closeRequested);
}

unittest
{
    // Opening replaces an unused document, finds open files, reports problems.
    const string file = deleteme ~ "-open.txt";
    auto saved = new Document();
    saved.text.value = "content";
    saved.save(file);
    scope (exit)
        remove(file);
    auto tester = WidgetTester(testTheme(), Size(300, 200));
    auto host = new Host();
    tester.pumpWidget(host);
    auto workspace = host.workspace;
    workspace.open(file);
    assert(workspace.documents.value.length == 1 && workspace.active.value.text.value == "content");
    workspace.create();
    workspace.open(file);
    assert(workspace.documents.value.length == 2 && workspace.active.value.path.value == file);
    workspace.open(file ~ "-missing");
    assert(workspace.problem.value.startsWith("Could not open"));

    workspace.zoom(100);
    assert(workspace.fontSize.value == largestFont);
    workspace.resetZoom();
    workspace.useTheme(themePresets()[1]);
    assert(workspace.themeName.value == themePresets()[1].name);
}
