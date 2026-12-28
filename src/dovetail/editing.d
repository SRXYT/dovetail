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
module dovetail.editing;

import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dovetail.geometry : Rect, Vec2;
import dovetail.menus : PopupMenuItem, showMenu;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontWeight, ShapedText, shapeText, TextStyle;
import dovetail.theme : TextRole, Theme;
import dovetail.ui : Element, OverlayHandle, OverlayPlacement, RenderElement, UiRuntime, Widget;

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
    /// Optional access to the selection and history of this input.
    TextController controller;

    /// Creates the shared part of a text input.
    protected this(string value, string placeholder, void delegate(string) onChanged, string key)
    {
        super(key);
        this.value = value;
        this.placeholder = placeholder;
        this.onChanged = onChanged;
    }

    /// Error to show for the current value, or an empty string.
    package(dovetail) string currentError()
    {
        if (errorText.length > 0)
            return errorText;
        return validator !is null ? validator(value) : "";
    }
}

/// Text positions that are selected; the caret is at `cursor`.
struct TextSelection
{
    /// Where the selection was started.
    size_t anchor;
    /// Position of the caret.
    size_t cursor;

    /// First selected position.
    @property size_t start() const @safe pure nothrow @nogc
    {
        return cursor < anchor ? cursor : anchor;
    }

    /// Position after the last selected one.
    @property size_t end() const @safe pure nothrow @nogc
    {
        return cursor < anchor ? anchor : cursor;
    }

    /// True when nothing is selected.
    @property bool empty() const @safe pure nothrow @nogc
    {
        return cursor == anchor;
    }
}

/**
 * Selection, history and editing commands of a `TextField` or `TextArea`, for
 * menus, search and status bars.
 *
 * Keep one per text and assign it to `TextInput.controller`. It remembers the
 * selection and the undo history while the input is not on screen, so a text
 * in a background tab comes back as it was left. Attach it to one input at a
 * time. The commands do nothing while no input is attached, except for
 * `select` and `focus`, which apply as soon as there is one.
 */
final class TextController
{
    /// Called after the caret or the selection has moved.
    void delegate() onSelectionChanged;

    private EditableElement _element;
    // State while no input is attached.
    private EditState _saved;
    private bool _focusRequested;

    /// Current selection.
    @property TextSelection selection() const
    {
        return state.selection;
    }

    /// Selects from `anchor` to `cursor`, where the caret goes.
    void select(size_t anchor, size_t cursor)
    {
        if (_element !is null)
        {
            _element.select(anchor, cursor);
            return;
        }
        _saved.selection = TextSelection(anchor, cursor);
        if (onSelectionChanged !is null)
            onSelectionChanged();
    }

    /// Selects the whole text.
    void selectAll()
    {
        if (_element !is null)
            _element.selectAll();
    }

    /// Replaces the selection as if `text` had been typed.
    void replaceSelection(string text)
    {
        if (_element !is null && _element.editable)
            _element.replaceSelection(text);
    }

    /// True when `undo` has something to take back.
    @property bool canUndo() const
    {
        return state.undo.length > 0;
    }

    /// True when `redo` has something to repeat.
    @property bool canRedo() const
    {
        return state.redo.length > 0;
    }

    /// Takes back the last edit.
    void undo()
    {
        if (_element !is null)
            _element.undo();
    }

    /// Repeats the edit that was last taken back.
    void redo()
    {
        if (_element !is null)
            _element.redo();
    }

    /// Copies the selection to the clipboard.
    void copy()
    {
        if (_element !is null)
            _element.copy();
    }

    /// Moves the selection to the clipboard.
    void cut()
    {
        if (_element !is null)
            _element.cut();
    }

    /// Replaces the selection with the clipboard text.
    void paste()
    {
        if (_element !is null)
            _element.paste();
    }

    /// Gives the input the keyboard focus.
    void focus()
    {
        if (_element !is null)
            _element.runtime.focus.requestFocus(_element);
        else
            _focusRequested = true;
    }

    private ref const(EditState) state() const
    {
        return _element !is null ? _element._state : _saved;
    }

    /// Takes over the state of `element`, or gives it the saved one.
    private void attach(EditableElement element)
    {
        assert(_element is null || _element is element,
                "dovetail.editing: a TextController belongs to one input at a time");
        _element = element;
        element.restoreState(_saved);
        _saved = EditState.init;
        if (_focusRequested)
            element.runtime.focus.requestFocus(element);
        _focusRequested = false;
    }

    private void detach()
    {
        _saved = _element._state;
        _element = null;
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
package(dovetail) size_t previousCodepoint(string text, size_t index) @safe pure nothrow @nogc
{
    if (index == 0)
        return 0;
    index--;
    while (index > 0 && isContinuationByte(text[index]))
        index--;
    return index;
}

/// Start of the code point after `index`, or the end of `text`.
package(dovetail) size_t nextCodepoint(string text, size_t index) @safe pure nothrow @nogc
{
    if (index >= text.length)
        return text.length;
    index++;
    while (index < text.length && isContinuationByte(text[index]))
        index++;
    return index;
}

/// Moves `index` back into `text` and to the start of a code point.
package(dovetail) size_t clampCodepoint(string text, size_t index) @safe pure nothrow @nogc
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
package(dovetail) void wordRangeAt(string text, size_t index, out size_t start, out size_t end) @safe pure nothrow @nogc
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

/// Start of the word before `index`.
package(dovetail) size_t previousWord(string text, size_t index) @safe pure nothrow @nogc
{
    while (index > 0 && !isWordChar(text[index - 1]))
        index--;
    while (index > 0 && isWordChar(text[index - 1]))
        index--;
    return index;
}

/// End of the word after `index`.
package(dovetail) size_t nextWord(string text, size_t index) @safe pure nothrow @nogc
{
    while (index < text.length && !isWordChar(text[index]))
        index++;
    while (index < text.length && isWordChar(text[index]))
        index++;
    return index;
}

/// Start of the paragraph, the text between two line breaks, at `index`.
package(dovetail) size_t paragraphStart(string text, size_t index) @safe pure nothrow @nogc
{
    while (index > 0 && text[index - 1] != '\n')
        index--;
    return index;
}

/// End of the paragraph at `index`, before its line break.
package(dovetail) size_t paragraphEnd(string text, size_t index) @safe pure nothrow @nogc
{
    while (index < text.length && text[index] != '\n')
        index++;
    return index;
}

// ---------------------------------------------------------------------------
// Measuring a single line
// ---------------------------------------------------------------------------

/// Width of the first `bytes` bytes of `line`.
package(dovetail) double prefixWidth(TextStyle style, string line, size_t bytes) @trusted
{
    bytes = clampCodepoint(line, bytes);
    return bytes == 0 ? 0 : shapeText(style, line[0 .. bytes], double.infinity).width;
}

/// Longest prefix of `line` that is not wider than `width`, in bytes. Tries
/// few lengths, since each one has to be shaped.
package(dovetail) size_t fittingPrefix(TextStyle style, string line, double width) @trusted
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
package(dovetail) size_t indexForX(TextStyle style, string line, double x) @safe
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
package(dovetail) struct InputCaptions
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
package(dovetail) void paintInputBox(ref DisplayList list, Theme theme, Rect rect,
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
package(dovetail) Color selectionColor(Theme theme)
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

/// One change of the text that can be taken back and repeated. Only the
/// changed part is kept, so that a long history of a long text stays small.
private struct EditStep
{
    /// Where the change starts.
    size_t start;
    /// Text that was there before.
    string removed;
    /// Text that is there now.
    string inserted;
    /// Selection before the change.
    TextSelection before;
    /// Caret after the change.
    size_t cursorAfter;
    /// Whether typing may still add to this step.
    bool open;

    /// Adds `next` when both are part of typing the same word.
    bool merge(EditStep next)
    {
        if (!open || !next.open || next.start != start + inserted.length)
            return false;
        if (inserted[$ - 1] == ' ' && next.inserted != " ")
            return false;
        inserted ~= next.inserted;
        cursorAfter = next.cursorAfter;
        return true;
    }
}

/// Most undo steps kept per input.
private enum size_t undoLimit = 1000;

/// Everything about an input that outlives its element with a `TextController`.
private struct EditState
{
    /// Text being edited. Ahead of the widget's value until the next rebuild.
    string text = "";
    TextSelection selection;
    EditStep[] undo;
    EditStep[] redo;
}

/// Element of a `TextInput`: everything about editing that does not depend on
/// how the text is laid out.
package(dovetail) abstract class EditableElement : RenderElement
{
    private EditState _state;
    // Controller this element is attached to.
    private TextController _controller;
    private string _composing = "";
    private bool _focused;
    private bool _selecting;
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

    /// Start of the line on screen that contains the caret.
    protected size_t lineStart()
    {
        return 0;
    }

    /// End of the line on screen that contains the caret.
    protected size_t lineEnd()
    {
        return text.length;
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
        return _state.text;
    }

    /// Caret position.
    protected final @property size_t cursor() const
    {
        return _state.selection.cursor;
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
        return _state.selection.start;
    }

    /// Position after the last selected one.
    protected final @property size_t selectionEnd() const
    {
        return _state.selection.end;
    }

    /// True when any text is selected.
    protected final @property bool hasSelection() const
    {
        return !_state.selection.empty;
    }

    /// True when the user may change the text.
    protected final @property bool editable() const
    {
        return !input.readOnly && input.onChanged !is null;
    }

    /// Whether to paint the caret in this frame.
    protected final bool caretVisible()
    {
        return _focused && _blink.visible(runtime, cursor, text.length);
    }

    // Changing text and selection.

    /// Moves the caret, extending the selection when `extend` is true.
    protected final void moveTo(size_t index, bool extend)
    {
        const size_t target = clampCodepoint(text, index);
        setSelection(TextSelection(extend ? _state.selection.anchor : target, target));
    }

    /// Selects from `anchor` to `cursor`, where the caret goes.
    protected final void select(size_t anchor, size_t cursor)
    {
        setSelection(TextSelection(clampCodepoint(text, anchor), clampCodepoint(text, cursor)));
    }

    private void setSelection(TextSelection selection)
    {
        // Typing after moving the caret is a new undo step.
        if (_state.undo.length > 0)
            _state.undo[$ - 1].open = false;
        _state.selection = selection;
        requestPump();
        if (_controller !is null && _controller.onSelectionChanged !is null)
            _controller.onSelectionChanged();
    }

    /// Replaces the text between two positions and puts the caret after it.
    protected final void replaceRange(size_t start, size_t end, string replacement)
    {
        auto step = EditStep(start, text[start .. end].idup, replacement,
                _state.selection, start + replacement.length);
        step.open = start == end && replacement.length > 0 && replacement != "\n"
            && nextCodepoint(replacement, 0) == replacement.length;
        string proposed = text[0 .. start] ~ replacement ~ text[end .. $];
        if (input.formatter !is null)
        {
            const string formatted = input.formatter(proposed);
            if (formatted != proposed)
                step = EditStep(0, text, formatted, _state.selection, step.cursorAfter);
            proposed = formatted;
        }
        if (proposed == text)
        {
            setText(proposed, TextSelection(step.cursorAfter, step.cursorAfter));
            return;
        }
        auto steps = _state.undo;
        const bool merged = steps.length > 0 && steps[$ - 1].merge(step);
        if (!merged)
            steps ~= step;
        const bool open = steps[$ - 1].open;
        _state.undo = steps.length > undoLimit ? steps[1 .. $] : steps;
        _state.redo = null;
        setText(proposed, TextSelection(step.cursorAfter, step.cursorAfter));
        // Moving the caret has ended the step, but this was part of typing.
        if (_state.undo.length > 0)
            _state.undo[$ - 1].open = open;
    }

    /// Replaces the selection, or inserts at the caret.
    protected final void replaceSelection(string replacement)
    {
        replaceRange(selectionStart, selectionEnd, replacement);
    }

    private void setText(string next, TextSelection selection)
    {
        _state.text = next;
        select(selection.anchor, selection.cursor);
        if (input.onChanged !is null)
            input.onChanged(next);
    }

    private void undo()
    {
        if (!editable || _state.undo.length == 0)
            return;
        const step = _state.undo[$ - 1];
        _state.undo = _state.undo[0 .. $ - 1];
        _state.redo ~= step;
        setText(text[0 .. step.start] ~ step.removed ~ text[step.start + step.inserted.length .. $],
                step.before);
    }

    private void redo()
    {
        if (!editable || _state.redo.length == 0)
            return;
        const step = _state.redo[$ - 1];
        _state.redo = _state.redo[0 .. $ - 1];
        _state.undo ~= step;
        setText(text[0 .. step.start] ~ step.inserted ~ text[step.start + step.removed.length .. $],
                TextSelection(step.cursorAfter, step.cursorAfter));
    }

    private void selectAll()
    {
        select(0, text.length);
    }

    private @property bool canCopy() const
    {
        return hasSelection && exposesText;
    }

    private void copy()
    {
        if (canCopy)
            runtime.setClipboardText(text[selectionStart .. selectionEnd]);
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
        else if (target < cursor)
            replaceRange(target, cursor, "");
        else if (target > cursor)
            replaceRange(cursor, target, "");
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
            PopupMenuItem("Undo", &undo, _state.undo.length > 0, command ~ "Z"),
            PopupMenuItem("Redo", &redo, _state.redo.length > 0, redoKeys),
            PopupMenuItem.separator(),
            PopupMenuItem("Cut", &cut, editable && canCopy, command ~ "X"),
            PopupMenuItem("Copy", &copy, canCopy, command ~ "C"),
            PopupMenuItem("Paste", &paste, canPaste, command ~ "V"),
            PopupMenuItem.separator(),
            PopupMenuItem("Select all", &selectAll, text.length > 0, command ~ "A"),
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
        return text;
    }

    @property override bool semanticEnabled() const
    {
        return !input.readOnly;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        startOver();
        updateController();
    }

    /// Begins with the widget's text, no history, and the caret at the end.
    private void startOver()
    {
        _state = EditState(input.value);
        _state.selection = TextSelection(text.length, text.length);
    }

    /// Attaches to the controller of the current widget.
    private void updateController()
    {
        auto next = (cast(TextInput) widget).controller;
        if (next is _controller)
            return;
        if (_controller !is null)
        {
            // It keeps the state; this element goes on with another text.
            _controller.detach();
            startOver();
        }
        _controller = next;
        if (next !is null)
            next.attach(this);
    }

    /// Continues with a saved selection, and with its history if it belongs to
    /// the current text.
    private void restoreState(EditState saved)
    {
        if (saved.text == text)
            _state = saved;
        _state.selection = TextSelection(clampCodepoint(text,
                saved.selection.anchor), clampCodepoint(text, saved.selection.cursor));
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _composing = "";
        if (input.controller !is _controller)
            updateController();
        else if (input.value != text)
            replaceValue(input.value);
    }

    /// Takes over a text from the application. The history no longer fits it.
    /// A caret at the end stays there.
    private void replaceValue(string next)
    {
        const bool atEnd = cursor == text.length && !hasSelection;
        const old = atEnd ? TextSelection(next.length, next.length) : _state.selection;
        _state = EditState(next);
        select(old.anchor, old.cursor);
    }

    override void unmount()
    {
        if (_editMenu !is null)
            _editMenu.close();
        _editMenu = null;
        if (_controller !is null)
            _controller.detach();
        _controller = null;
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
            wordRangeAt(text, cursor, start, end);
            select(start, end);
        }
        else if (ev.clickCount >= 3)
            select(paragraphStart(text, cursor), paragraphEnd(text, cursor));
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
        const bool plain = !(ev.modifiers.meta || ev.modifiers.alt || ev.modifiers.ctrl);
        switch (ev.key)
        {
        case Key.backspace:
        case Key.deleteKey:
            if (!editable)
                return false;
            deleteTo(horizontalTarget(ev.key == Key.deleteKey, ev));
            return true;
        case Key.left:
        case Key.right:
            const bool forward = ev.key == Key.right;
            // Without Shift, a selection collapses to the side of the key.
            if (hasSelection && !extend && plain)
                moveTo(forward ? selectionEnd : selectionStart, false);
            else
                moveTo(horizontalTarget(forward, ev), extend);
            return true;
        case Key.home:
            moveTo(ev.modifiers.ctrl ? 0 : lineStart(), extend);
            return true;
        case Key.end:
            moveTo(ev.modifiers.ctrl ? text.length : lineEnd(), extend);
            return true;
        default:
            return false;
        }
    }

    /// Where a horizontal key leads: one character on, one word with Option or
    /// Control, or to the end of the line with Command.
    private size_t horizontalTarget(bool forward, KeyEvent ev)
    {
        if (ev.modifiers.meta)
            return forward ? lineEnd() : lineStart();
        if (ev.modifiers.alt || ev.modifiers.ctrl)
            return forward ? nextWord(text, cursor) : previousWord(text, cursor);
        return forward ? nextCodepoint(text, cursor) : previousCodepoint(text, cursor);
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
        case Key.up:
            if (!ev.modifiers.meta)
                return false;
            moveTo(0, ev.modifiers.shift);
            return true;
        case Key.down:
            if (!ev.modifiers.meta)
                return false;
            moveTo(text.length, ev.modifiers.shift);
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
    import dovetail.text : FontFace;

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

    assert(previousWord("ab, cd", 6) == 4 && previousWord("ab, cd", 4) == 0);
    assert(nextWord("ab, cd", 0) == 2 && nextWord("ab, cd", 2) == 6);
    assert(paragraphStart("a\nbc\nd", 3) == 2 && paragraphEnd("a\nbc\nd", 3) == 4);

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
