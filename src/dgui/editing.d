/**
 * Text editing shared by `TextField` and `TextArea`: selection, undo,
 * clipboard, keyboard and IME input, and the common look of input boxes.
 *
 * A subclass of `EditableElement` adds layout and painting. It maps pointer
 * positions to text with `indexAt` and handles its own keys in `handleKey`.
 *
 * Text positions are byte offsets into UTF-8 text, always at the start of a
 * code point.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.editing;

import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dgui.geometry : Rect, Vec2;
import dgui.menus : PopupMenuItem, showMenu;
import dgui.render.displaylist : DisplayList;
import dgui.text : FontWeight, ShapedText, shapeText, TextStyle;
import dgui.theme : TextRole, Theme;
import dgui.ui : Element, OverlayHandle, OverlayPlacement, RenderElement, UiRuntime, Widget;

/// Properties shared by `TextField` and `TextArea`.
abstract class TextInput : Widget
{
    /// Current text value.
    string value;
    /// Placeholder shown while `value` is empty.
    string placeholder;
    /// Called with the new text when the user edits it. Without it the text
    /// cannot be edited.
    void delegate(string) onChanged;
    /// When true editing is disabled but selection and copying still work.
    bool readOnly;
    /// Helper caption shown below the box when there is no error.
    string helperText;
    /// Explicit error text shown below the box (overrides validator).
    string errorText;
    /// Optional validator returning an error message or an empty string.
    string delegate(string) validator;
    /// Optional transform applied to proposed text before `onChanged`.
    string delegate(string) formatter;
    /// Optional caption above the box.
    string label;

    /// Creates the shared part of a text input.
    protected this(string value, string placeholder, void delegate(string) onChanged, string key)
    {
        super(key);
        this.value = value;
        this.placeholder = placeholder;
        this.onChanged = onChanged;
    }

    /// Error to show for the current value, or an empty string.
    package(dgui) string currentError()
    {
        if (errorText.length > 0)
            return errorText;
        return validator !is null ? validator(value) : "";
    }
}

// ---------------------------------------------------------------------------
// Positions in UTF-8 text
// ---------------------------------------------------------------------------

private bool isContinuationByte(char c) @safe pure nothrow @nogc
{
    return (c & 0xC0) == 0x80;
}

/// Start of the code point before `index`.
package(dgui) size_t previousCodepoint(string text, size_t index) @safe pure nothrow @nogc
{
    if (index == 0)
        return 0;
    index--;
    while (index > 0 && isContinuationByte(text[index]))
        index--;
    return index;
}

/// Start of the code point after `index`, or the end of `text`.
package(dgui) size_t nextCodepoint(string text, size_t index) @safe pure nothrow @nogc
{
    if (index >= text.length)
        return text.length;
    index++;
    while (index < text.length && isContinuationByte(text[index]))
        index++;
    return index;
}

/// Moves `index` back into `text` and to the start of a code point.
package(dgui) size_t clampCodepoint(string text, size_t index) @safe pure nothrow @nogc
{
    if (index >= text.length)
        return text.length;
    while (index > 0 && isContinuationByte(text[index]))
        index--;
    return index;
}

/// Letters, digits, underscores and everything outside ASCII.
private bool isWordChar(char c) @safe pure nothrow @nogc
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0'
            && c <= '9') || c == '_' || c >= 0x80;
}

/// Finds the word at `index`. A position on other characters selects one of
/// them; the end of the text selects the word before it.
package(dgui) void wordRangeAt(string text, size_t index, out size_t start, out size_t end) @safe pure nothrow @nogc
{
    index = clampCodepoint(text, index);
    start = end = index;
    if (index < text.length && !isWordChar(text[index]))
    {
        end = nextCodepoint(text, index);
        return;
    }
    while (start > 0 && isWordChar(text[start - 1]))
        start = previousCodepoint(text, start);
    while (end < text.length && isWordChar(text[end]))
        end = nextCodepoint(text, end);
}

// ---------------------------------------------------------------------------
// Measuring a single line
// ---------------------------------------------------------------------------

/// Width of the first `bytes` bytes of `line`.
package(dgui) double prefixWidth(TextStyle style, string line, size_t bytes) @trusted
{
    bytes = clampCodepoint(line, bytes);
    return bytes == 0 ? 0 : shapeText(style, line[0 .. bytes], double.infinity).width;
}

/// Longest prefix of `line` that is not wider than `width`, in bytes. Tries
/// few lengths, since each one has to be shaped.
package(dgui) size_t fittingPrefix(TextStyle style, string line, double width) @trusted
{
    size_t fits = 0;
    size_t tooLong = line.length + 1;
    // Grow first, so that one very long line is not shaped as a whole.
    size_t probe = clampCodepoint(line, 32);
    while (fits < line.length)
    {
        if (probe <= fits)
            probe = nextCodepoint(line, fits);
        if (probe >= tooLong)
            return fits;
        if (prefixWidth(style, line, probe) <= width)
            fits = probe;
        else
            tooLong = probe;
        probe = clampCodepoint(line, tooLong > line.length ? 2 * fits : (fits + tooLong) / 2);
    }
    return fits;
}

/// Position in `line` whose caret is closest to `x`.
package(dgui) size_t indexForX(TextStyle style, string line, double x) @safe
{
    if (x <= 0)
        return 0;
    const size_t before = fittingPrefix(style, line, x);
    const size_t after = nextCodepoint(line, before);
    const double toBefore = x - prefixWidth(style, line, before);
    const double toAfter = prefixWidth(style, line, after) - x;
    return toAfter < toBefore ? after : before;
}

// ---------------------------------------------------------------------------
// Painting
// ---------------------------------------------------------------------------

/// Space between a caption and its input box.
private enum double captionGap = 4;
/// Space between the label and the input box.
private enum double labelGap = 6;

/// Label above and helper or error text below an input box.
package(dgui) struct InputCaptions
{
    private ShapedText _label;
    private ShapedText _caption;
    private bool _isError;

    /// Shapes the texts of `input` for a box of `width`.
    this(TextInput input, Theme theme, double width)
    {
        const string error = input.currentError();
        _isError = error.length > 0;
        const string caption = _isError ? error : input.helperText;
        if (caption.length > 0)
            _caption = shapeText(theme.textStyle(TextRole.caption), caption,
                    width > 8 ? width - 8 : width);
        if (input.label.length > 0)
            _label = shapeText(theme.textStyle(TextRole.label,
                    FontWeight.medium), input.label, width);
    }

    /// True when the caption reports an error.
    @property bool isError() const
    {
        return _isError;
    }

    /// Space needed above the box.
    @property double above() const
    {
        return _label.empty ? 0 : _label.height + labelGap;
    }

    /// Space needed below the box.
    @property double below() const
    {
        return _caption.empty ? 0 : _caption.height + captionGap;
    }

    /// Paints both texts around `box`.
    void paint(ref DisplayList list, Theme theme, Rect box) const
    {
        if (!_label.empty)
            list.drawText(_label, Vec2(box.x, box.y - above), Paint.solid(theme.colors.onSurface));
        if (!_caption.empty)
            list.drawText(_caption, Vec2(box.x + 4,
                    box.y + box.height + captionGap), Paint.solid(_isError
                    ? theme.colors.error : theme.colors.onSurfaceVariant));
    }
}

/// Paints the background and border of an input box.
package(dgui) void paintInputBox(ref DisplayList list, Theme theme, Rect rect,
        bool readOnly, bool hasError, bool focused, double hover)
{
    const colors = theme.colors;
    const Color border = hasError ? colors.error : (focused ? colors.primary
            : colors.outline.mix(colors.onSurfaceVariant, 0.6 * hover));
    list.fillRoundedRect(rect, theme.radius, Paint.solid(readOnly
            ? colors.surfaceVariant : colors.surface));
    list.strokeRoundedRect(rect, theme.radius, Paint.solid(border), focused ? 2 : 1);
}

/// Color behind selected text.
package(dgui) Color selectionColor(Theme theme)
{
    return theme.colors.primary.withAlpha(0.32f);
}

/// Blinking of a text caret; stays on while typing or moving.
private struct CaretBlink
{
    private enum double period = 0.53;
    // Start of the current blink cycle, and the text state it belongs to.
    private double _since = 0;
    private size_t _cursor;
    private size_t _length;

    /// Whether to paint the caret in this frame. Call only while focused.
    bool visible(UiRuntime runtime, size_t cursor, size_t length)
    {
        if (runtime.reducedMotion)
            return true;
        if (cursor != _cursor || length != _length)
        {
            _cursor = cursor;
            _length = length;
            _since = runtime.clock;
        }
        const long phase = cast(long)((runtime.clock - _since) / period);
        runtime.requestFrameAt(_since + (phase + 1) * period);
        return phase % 2 == 0;
    }
}

// ---------------------------------------------------------------------------
// Editing
// ---------------------------------------------------------------------------

/// Text and selection to return to with undo or redo.
private struct EditSnapshot
{
    string text;
    size_t cursor;
    size_t anchor;
}

/// Most undo steps kept per input.
private enum size_t undoLimit = 100;

/// Element of a `TextInput`: everything about editing that does not depend on
/// how the text is laid out.
package(dgui) abstract class EditableElement : RenderElement
{
    // The selection runs between these two; the caret is at `_cursor`.
    private size_t _cursor;
    private size_t _anchor;
    // Text being edited. Ahead of the widget's value until the next rebuild.
    private string _text = "";
    private string _composing = "";
    private bool _focused;
    private bool _selecting;
    private EditSnapshot[] _undo;
    private EditSnapshot[] _redo;
    private OverlayHandle _editMenu;
    private CaretBlink _blink;

    this(TextInput widget)
    {
        super(widget);
    }

    // What a subclass provides.

    /// Text position closest to a point in the window.
    protected abstract size_t indexAt(Vec2 position);

    /// Handles keys that depend on the layout, such as moving between lines.
    protected bool handleKey(KeyEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Handles a press on something other than the text.
    protected bool handlePress(PointerEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Adapts typed or pasted text, for example to remove line breaks.
    protected string normalizeInput(string input)
    {
        return input;
    }

    /// Whether the text may leave the input through the clipboard.
    protected @property bool exposesText() const
    {
        return true;
    }

    // State for subclasses.

    /// The configuration of this element.
    protected final @property TextInput input() const @trusted
    {
        return cast(TextInput) widget;
    }

    /// Text being edited.
    protected final @property string text() const
    {
        return _text;
    }

    /// Caret position.
    protected final @property size_t cursor() const
    {
        return _cursor;
    }

    /// Text of an unfinished IME composition, shown at the caret.
    protected final @property string composing() const
    {
        return _composing;
    }

    /// True while this input has the keyboard focus.
    protected final @property bool focused() const
    {
        return _focused;
    }

    /// First selected position.
    protected final @property size_t selectionStart() const
    {
        return _cursor < _anchor ? _cursor : _anchor;
    }

    /// Position after the last selected one.
    protected final @property size_t selectionEnd() const
    {
        return _cursor < _anchor ? _anchor : _cursor;
    }

    /// True when any text is selected.
    protected final @property bool hasSelection() const
    {
        return _cursor != _anchor;
    }

    /// True when the user may change the text.
    protected final @property bool editable() const
    {
        return !input.readOnly && input.onChanged !is null;
    }

    /// Whether to paint the caret in this frame.
    protected final bool caretVisible()
    {
        return _focused && _blink.visible(runtime, _cursor, _text.length);
    }

    // Changing text and selection.

    /// Moves the caret, extending the selection when `extend` is true.
    protected final void moveTo(size_t index, bool extend)
    {
        _cursor = clampCodepoint(_text, index);
        if (!extend)
            _anchor = _cursor;
        requestPump();
    }

    /// Selects from `anchor` to `cursor`, where the caret goes.
    protected final void select(size_t anchor, size_t cursor)
    {
        _anchor = clampCodepoint(_text, anchor);
        moveTo(cursor, true);
    }

    /// Replaces the text between two positions and puts the caret after it.
    protected final void replaceRange(size_t start, size_t end, string replacement)
    {
        string proposed = _text[0 .. start] ~ replacement ~ _text[end .. $];
        if (input.formatter !is null)
            proposed = input.formatter(proposed);
        if (proposed != _text)
        {
            _undo ~= snapshot();
            if (_undo.length > undoLimit)
                _undo = _undo[1 .. $];
            _redo = null;
        }
        const size_t caret = start + replacement.length;
        setText(EditSnapshot(proposed, caret, caret));
    }

    /// Replaces the selection, or inserts at the caret.
    protected final void replaceSelection(string replacement)
    {
        replaceRange(selectionStart, selectionEnd, replacement);
    }

    private EditSnapshot snapshot() const
    {
        return EditSnapshot(_text, _cursor, _anchor);
    }

    private void setText(EditSnapshot next)
    {
        _text = next.text;
        select(next.anchor, next.cursor);
        if (input.onChanged !is null)
            input.onChanged(_text);
    }

    /// Goes one step back in `from`, remembering the current state in `to`.
    private void restore(ref EditSnapshot[] from, ref EditSnapshot[] to)
    {
        if (!editable || from.length == 0)
            return;
        to ~= snapshot();
        const next = from[$ - 1];
        from = from[0 .. $ - 1];
        setText(next);
    }

    private void undo()
    {
        restore(_undo, _redo);
    }

    private void redo()
    {
        restore(_redo, _undo);
    }

    private void selectAll()
    {
        select(0, _text.length);
    }

    private @property bool canCopy() const
    {
        return hasSelection && exposesText;
    }

    private void copy()
    {
        if (canCopy)
            runtime.setClipboardText(_text[selectionStart .. selectionEnd]);
    }

    private void cut()
    {
        if (!editable || !canCopy)
            return;
        copy();
        replaceSelection("");
    }

    private void paste()
    {
        if (!editable)
            return;
        const string clip = normalizeInput(runtime.clipboardText());
        if (clip.length > 0)
            replaceSelection(clip);
    }

    /// Deletes the selection, or the text between the caret and `target`.
    private void deleteTo(size_t target)
    {
        if (hasSelection)
            replaceSelection("");
        else if (target < _cursor)
            replaceRange(target, _cursor, "");
        else if (target > _cursor)
            replaceRange(_cursor, target, "");
    }

    private void showEditMenu(Vec2 position)
    {
        version (OSX)
        {
            enum string command = "Cmd+";
            enum string redoKeys = "Shift+Cmd+Z";
        }
        else
        {
            enum string command = "Ctrl+";
            enum string redoKeys = "Ctrl+Y";
        }
        const bool canPaste = editable && runtime.clipboardText().length > 0;
        if (_editMenu !is null)
            _editMenu.close();
        _editMenu = showMenu(runtime, [
            PopupMenuItem("Undo", &undo, _undo.length > 0, command ~ "Z"),
            PopupMenuItem("Redo", &redo, _redo.length > 0, redoKeys),
            PopupMenuItem.separator(),
            PopupMenuItem("Cut", &cut, editable && canCopy, command ~ "X"),
            PopupMenuItem("Copy", &copy, canCopy, command ~ "C"),
            PopupMenuItem("Paste", &paste, canPaste, command ~ "V"),
            PopupMenuItem.separator(),
            PopupMenuItem("Select all", &selectAll, _text.length > 0, command ~ "A"),
        ], Rect(position.x, position.y, 0, 0), OverlayPlacement.atAnchor);
    }

    // Element life cycle.

    @property override bool canFocus() const
    {
        return true;
    }

    @property override string semanticLabel() const
    {
        return input.label;
    }

    @property override string semanticValue() const
    {
        return _text;
    }

    @property override bool semanticEnabled() const
    {
        return !input.readOnly;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _text = input.value;
        _cursor = _anchor = _text.length;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        const string next = input.value;
        _composing = "";
        if (next == _text)
            return;
        // The application replaced the text, so the history no longer fits.
        // A caret at the end stays there.
        _undo = null;
        _redo = null;
        if (_cursor == _text.length && !hasSelection)
            _cursor = _anchor = next.length;
        _text = next;
        _cursor = clampCodepoint(_text, _cursor);
        _anchor = clampCodepoint(_text, _anchor);
    }

    override void unmount()
    {
        if (_editMenu !is null)
            _editMenu.close();
        _editMenu = null;
        super.unmount();
    }

    // Input.

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        if (!focused)
        {
            _selecting = false;
            _composing = "";
        }
        requestPump();
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position))
            return false;
        if (ev.button != PointerButton.left && ev.button != PointerButton.right)
            return false;
        runtime.focus.requestFocus(this);
        if (ev.button == PointerButton.right)
        {
            showEditMenu(ev.position);
            return true;
        }
        if (handlePress(ev))
            return true;
        moveTo(indexAt(ev.position), ev.modifiers.shift);
        if (ev.clickCount == 2)
        {
            size_t start, end;
            wordRangeAt(_text, _cursor, start, end);
            select(start, end);
        }
        else if (ev.clickCount >= 3)
            selectAll();
        _selecting = true;
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_selecting)
            return false;
        moveTo(indexAt(ev.position), true);
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        const bool handled = _selecting;
        _selecting = false;
        return handled;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _selecting = false;
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        if ((ev.modifiers.meta || ev.modifiers.ctrl) && handleCommand(ev))
            return true;
        if (handleKey(ev))
            return true;
        const bool extend = ev.modifiers.shift;
        switch (ev.key)
        {
        case Key.backspace:
        case Key.deleteKey:
            if (!editable)
                return false;
            deleteTo(ev.key == Key.backspace ? previousCodepoint(_text,
                    _cursor) : nextCodepoint(_text, _cursor));
            return true;
        case Key.left:
            // Without Shift, a selection collapses to the side of the key.
            moveTo(hasSelection && !extend ? selectionStart
                    : previousCodepoint(_text, _cursor), extend);
            return true;
        case Key.right:
            moveTo(hasSelection && !extend ? selectionEnd
                    : nextCodepoint(_text, _cursor), extend);
            return true;
        default:
            return false;
        }
    }

    /// Handles a key pressed together with Command or Control.
    private bool handleCommand(KeyEvent ev)
    {
        switch (ev.key)
        {
        case Key.a:
            selectAll();
            return true;
        case Key.c:
            copy();
            return true;
        case Key.x:
            cut();
            return true;
        case Key.v:
            paste();
            return true;
        case Key.z:
            if (ev.modifiers.shift)
                redo();
            else
                undo();
            return true;
        case Key.y:
            redo();
            return true;
        default:
            return false;
        }
    }

    override bool onTextEditing(string text, int start, int length)
    {
        cast(void) start;
        cast(void) length;
        if (!editable)
            return false;
        _composing = text;
        requestPump();
        return true;
    }

    override bool onTextInput(string text)
    {
        if (text.length == 0 || !editable)
            return false;
        _composing = "";
        replaceSelection(normalizeInput(text));
        return true;
    }

    /// Paints the unfinished IME composition with an underline.
    protected final void paintComposing(ref DisplayList list, Theme theme,
            TextStyle style, Vec2 origin, double lineHeight)
    {
        if (_composing.length == 0)
            return;
        const shaped = shapeText(style, _composing, double.infinity);
        auto paint = Paint.solid(theme.colors.primary);
        list.drawText(shaped, origin, paint);
        list.fillRect(Rect(origin.x, origin.y + lineHeight - 2, shaped.width, 1.5), paint);
    }
}

unittest
{
    import dgui.text : FontFace;

    const text = "aé_b, c";
    assert(nextCodepoint(text, 1) == 3 && previousCodepoint(text, 3) == 1);
    assert(clampCodepoint(text, 2) == 1 && clampCodepoint(text, 99) == text.length);
    assert(previousCodepoint(text, 0) == 0 && nextCodepoint(text, 99) == text.length);

    size_t start, end;
    wordRangeAt(text, 3, start, end);
    assert(start == 0 && end == 5);
    wordRangeAt(text, 5, start, end);
    assert(start == 5 && end == 6, "punctuation is selected alone");
    wordRangeAt(text, text.length, start, end);
    assert(start + 1 == text.length && end == text.length);

    // The searches agree with trying every position.
    auto style = TextStyle.make(FontFace.load("tests/fonts/DejaVuSans.ttf"), 14);
    string line;
    foreach (i; 0 .. 30)
        line ~= "wörd i";
    const double total = prefixWidth(style, line, line.length);
    foreach (width; [0.0, 1.0, 40.0, 333.3, total, total + 10])
    {
        size_t longest = 0;
        for (size_t i = 0; i < line.length && prefixWidth(style, line,
                nextCodepoint(line, i)) <= width; i = nextCodepoint(line, i))
            longest = nextCodepoint(line, i);
        assert(fittingPrefix(style, line, width) == longest);
    }
    assert(fittingPrefix(style, "", 10) == 0);
    assert(indexForX(style, "ab", -5) == 0 && indexForX(style, "ab", 500) == 2);
    const double a = prefixWidth(style, "ab", 1);
    assert(indexForX(style, "ab", a * 0.4) == 0 && indexForX(style, "ab", a * 0.6) == 1);
}
