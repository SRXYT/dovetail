/**
 * An open text with its file, selection and scroll position.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module document;

import dovetail : ScrollController, Signal, TextController, TextSelection;
import std.algorithm : canFind, startsWith;
import std.array : replace;
import std.file : read, write;
import std.path : baseName;
import std.utf : byDchar, UTFException, validate;

/// Reports a file that is not text the editor can show.
final class DocumentException : Exception
{
    /// Creates the exception.
    this(string message)
    {
        super(message);
    }
}

/// Marks a file as UTF-8. Kept when saving, but not part of the text.
private enum string byteOrderMark = "\uFEFF";

/// One open text.
final class Document
{
    /// Current text. Lines end with `\n`, whatever the file uses.
    Signal!string text;
    /// Selection, for the parts of the window that show it.
    Signal!TextSelection selection;
    /// File this text belongs to; empty until it is saved for the first time.
    Signal!string path;
    /// Selection and undo history.
    TextController controller;
    /// Scroll position.
    ScrollController scroll;
    /// Whether the lines of the file end with `\r\n`.
    bool windowsLineEndings;

    private bool _hasByteOrderMark;
    // Text in the file, to tell whether there are changes.
    private Signal!string _savedText;

    /// Creates an empty document without a file.
    this()
    {
        text = new Signal!string("");
        _savedText = new Signal!string("");
        path = new Signal!string("");
        selection = new Signal!TextSelection(TextSelection.init);
        scroll = new ScrollController();
        controller = new TextController();
        controller.onSelectionChanged = () {
            selection.value = controller.selection;
        };
    }

    /// Reads the file at `path`. Throws when it cannot be read or is not UTF-8
    /// text.
    static Document load(string path)
    {
        auto content = cast(string) read(path);
        if (content.canFind('\0'))
            throw new DocumentException(baseName(path) ~ " is not a text file.");
        try
            validate(content);
        catch (UTFException)
            throw new DocumentException(baseName(path) ~ " is not encoded as UTF-8.");

        auto document = new Document();
        document.path.value = path;
        if (content.startsWith(byteOrderMark))
        {
            document._hasByteOrderMark = true;
            content = content[byteOrderMark.length .. $];
        }
        document.windowsLineEndings = content.canFind("\r\n");
        document.text.value = content.replace("\r\n", "\n");
        document._savedText.value = document.text.value;
        return document;
    }

    /// Writes the text to the file at `path`, which becomes its file. Throws
    /// when that fails.
    void save(string path)
    {
        string content = text.value;
        if (windowsLineEndings)
            content = content.replace("\n", "\r\n");
        write(path, _hasByteOrderMark ? byteOrderMark ~ content : content);
        this.path.value = path;
        _savedText.value = text.value;
    }

    /// Name for tabs and titles.
    @property string name()
    {
        return path.value.length > 0 ? baseName(path.value) : "Untitled";
    }

    /// True when the text differs from the file.
    @property bool modified()
    {
        return text.value != _savedText.value;
    }

    /// True for a new document that nothing was written to.
    @property bool untouched()
    {
        return path.value.length == 0 && text.value.length == 0;
    }
}

/// Line and column of a position, both counted from 1. Columns count
/// characters.
struct Location
{
    /// Number of the line.
    size_t line = 1;
    /// Number of the character in the line.
    size_t column = 1;
}

/// Finds the line and column of `position` in `text`.
Location locationOf(string text, size_t position)
{
    Location location;
    foreach (c; text[0 .. position < text.length ? position : text.length].byDchar)
    {
        location.column++;
        if (c == '\n')
            location = Location(location.line + 1, 1);
    }
    return location;
}

unittest
{
    import std.exception : assertThrown;
    import std.file : deleteme, exists, remove;

    const string file = deleteme ~ "-editor.txt";
    scope (exit)
        if (exists(file))
            remove(file);

    auto fresh = new Document();
    assert(fresh.untouched && !fresh.modified && fresh.name == "Untitled");

    // The line endings and byte order mark of a file survive editing.
    write(file, "\uFEFFone\r\ntwo\r\n");
    auto document = Document.load(file);
    assert(document.text.value == "one\ntwo\n" && !document.modified && !document.untouched);
    document.text.value = "one\n";
    assert(document.modified);
    document.save(file);
    assert(!document.modified && cast(string) read(file) == "\uFEFFone\r\n");

    write(file, "a\0b");
    assertThrown!DocumentException(Document.load(file));
    write(file, [cast(ubyte) 0xFF, cast(ubyte) 0x20]);
    assertThrown!DocumentException(Document.load(file));
    assertThrown(Document.load(file ~ "-missing"));

    assert(locationOf("ab\ncä d", 0) == Location(1, 1));
    assert(locationOf("ab\ncä d", 6) == Location(2, 3));
    assert(locationOf("ab\n", 3) == Location(2, 1));
}
