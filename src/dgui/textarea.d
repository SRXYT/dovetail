/**
 * Multiline text area and the line layout behind it.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.textarea;

import dgui.color : Paint;
import dgui.editing;
import dgui.events : Key, KeyEvent, WheelEvent;
import dgui.geometry : Constraints, Rect, Size, Vec2;
import dgui.layout : LayoutNode;
import dgui.platform : CursorShape;
import dgui.render.displaylist : DisplayList;
import dgui.text : shapeText, TextStyle;
import dgui.theme : TextRole, Theme;
import dgui.ui : Element, SemanticRole;
import dgui.widgets : ScrollController;
import std.algorithm : clamp, max, min;
import std.array : replace;
import std.string : indexOf, lastIndexOf;

/**
 * Multiline editable text with selection, clipboard shortcuts, undo, and
 * validation error/helper captions. Enter starts a new line and long lines
 * wrap. Text taller than `maxHeight` scrolls with the wheel and follows the
 * caret.
 */
final class TextArea : TextInput
{
    /// Minimum box height in logical pixels.
    double minHeight;
    /// Maximum box height in logical pixels (content scrolls inside).
    double maxHeight;
    /// Optional external scroll state, for example for a `Scrollbar`.
    ScrollController controller;

    /// Creates a text area.
    this(string value = "", string placeholder = "", void delegate(string) onChanged = null,
            string key = "", double minHeight = 96, double maxHeight = 260)
    {
        assert(minHeight > 0 && maxHeight >= minHeight,
                "dgui.textarea: TextArea height bounds are invalid");
        super(value, placeholder, onChanged, key);
        this.minHeight = minHeight;
        this.maxHeight = maxHeight;
    }

    /// Creates the text area element.
    override Element createElement()
    {
        return new TextAreaElement(this);
    }
}

/// One line on screen: a range of the text without its line break.
private struct VisualLine
{
    size_t start;
    size_t end;
}

/**
 * Splits text into lines on screen, wrapping at spaces where possible.
 *
 * Wrapping has to shape the text, so the result is kept until the text, the
 * width or the font changes. After an edit only the paragraphs it touched are
 * wrapped again, which keeps typing fast in long texts.
 */
private struct LineLayout
{
    private string _text;
    private double _width = -1;
    private TextStyle _style;
    private VisualLine[] _lines;

    /// Lines from top to bottom; at least one.
    @property const(VisualLine)[] lines() const @safe
    {
        return _lines;
    }

    /// Index of the last line.
    @property ptrdiff_t lastLine() const @safe
    {
        return cast(ptrdiff_t) _lines.length - 1;
    }

    /// Brings the lines up to date.
    void update(string text, TextStyle style, double width) @safe
    {
        const bool sameFormat = _lines.length > 0 && width == _width
            && style.font is _style.font && style.size == _style.size;
        if (sameFormat && text == _text)
            return;
        _style = style;
        _width = width;
        if (sameFormat)
            rewrapChange(text);
        else
        {
            _text = text;
            _lines = wrap(0, text.length);
        }
    }

    /// Index of the line that contains `offset`. A position where a line wraps
    /// belongs to the end of the upper line.
    size_t lineAt(size_t offset) const @safe
    {
        size_t low = 0;
        size_t high = lastLine;
        while (low < high)
        {
            const size_t middle = (low + high) / 2;
            if (_lines[middle].end < offset)
                low = middle + 1;
            else
                high = middle;
        }
        return low;
    }

    /// Text of line `index`.
    string textOf(size_t index) const @safe
    {
        return _text[_lines[index].start .. _lines[index].end];
    }

    /// Replaces the lines of the paragraphs that differ from the current text.
    private void rewrapChange(string text) @safe
    {
        const string old = _text;
        const size_t shorter = min(old.length, text.length);
        size_t same = 0;
        while (same < shorter && old[same] == text[same])
            same++;
        size_t sameEnd = 0;
        while (sameEnd < shorter - same && old[$ - 1 - sameEnd] == text[$ - 1 - sameEnd])
            sameEnd++;

        // Widen to whole paragraphs, which look the same in both texts.
        const size_t start = text[0 .. same].lastIndexOf('\n') + 1;
        const ptrdiff_t lineBreak = text[$ - sameEnd .. $].indexOf('\n');
        const size_t unchanged = lineBreak < 0 ? 0 : sameEnd - lineBreak;
        const size_t oldEnd = old.length - unchanged;

        size_t first = 0;
        while (first < _lines.length && _lines[first].start < start)
            first++;
        size_t last = first;
        while (last < _lines.length && _lines[last].start <= oldEnd)
            last++;

        _text = text;
        auto after = _lines[last .. $].dup;
        const ptrdiff_t shift = cast(ptrdiff_t) text.length - cast(ptrdiff_t) old.length;
        foreach (ref line; after)
        {
            line.start += shift;
            line.end += shift;
        }
        _lines = _lines[0 .. first] ~ wrap(start, text.length - unchanged) ~ after;
    }

    /// Wraps the paragraphs between two paragraph boundaries.
    private VisualLine[] wrap(size_t start, size_t end) @safe
    {
        VisualLine[] result;
        while (true)
        {
            const ptrdiff_t lineBreak = _text[start .. end].indexOf('\n');
            const size_t paragraphEnd = lineBreak < 0 ? end : start + lineBreak;
            wrapParagraph(start, paragraphEnd, result);
            if (lineBreak < 0)
                return result;
            start = paragraphEnd + 1;
        }
    }

    private void wrapParagraph(size_t start, size_t end, ref VisualLine[] result) @safe
    {
        do
        {
            const string rest = _text[start .. end];
            size_t length = fittingPrefix(_style, rest, _width);
            if (length < rest.length)
            {
                // Prefer the last space; a line has one character at least.
                const size_t afterSpace = rest[0 .. length].lastIndexOf(' ') + 1;
                length = afterSpace > 0 ? afterSpace : max(length, nextCodepoint(rest, 0));
            }
            result ~= VisualLine(start, start + length);
            start += length;
        }
        while (start < end);
    }
}

/// Space between the edge of the box and the text.
private enum double insetX = 12;
/// ditto
private enum double insetY = 10;

private final class TextAreaNode : LayoutNode
{
    private TextAreaElement _owner;
    private Theme _theme;
    InputCaptions captions;
    double boxHeight = 0;

    this(TextAreaElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const area = _owner.area;
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 260;
        captions = InputCaptions(_owner.area, _theme, width);
        _owner.updateLines(width);
        boxHeight = clamp(_owner.contentHeight + 2 * insetY + 4, area.minHeight, area.maxHeight);
        return constraints.constrain(Size(width, captions.above + boxHeight + captions.below));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }

    /// The input box between the label and the caption.
    Rect box() const
    {
        return Rect(bounds.x, bounds.y + captions.above, bounds.width, boxHeight);
    }
}

private final class TextAreaElement : EditableElement
{
    private LineLayout _layout;
    private double _lineHeight = 0;
    // Used unless the widget brings a controller.
    private ScrollController _ownScroll;
    // Caret and text length for which the view was last scrolled to the caret.
    private size_t _shownCursor = size_t.max;
    private size_t _shownLength;

    this(TextArea widget)
    {
        super(widget);
        _ownScroll = new ScrollController();
    }

    private @property TextArea area() const @trusted
    {
        return cast(TextArea) widget;
    }

    private @property TextAreaNode node() @trusted
    {
        return cast(TextAreaNode) _layoutNode;
    }

    private @property ScrollController scroll()
    {
        return area.controller !is null ? area.controller : _ownScroll;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.textArea;
    }

    override protected string normalizeInput(string input)
    {
        return input.replace("\r\n", "\n").replace("\r", "\n");
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TextAreaNode(this, runtime.theme);
        return _layoutNode;
    }

    // Geometry.

    private TextStyle textStyle()
    {
        return runtime.theme.textStyle(TextRole.body);
    }

    /// Wraps the text for a box of `width`.
    private void updateLines(double width)
    {
        auto style = textStyle();
        _lineHeight = style.font.lineHeight(style.size);
        _layout.update(text, style, max(1, width - 2 * insetX));
    }

    private @property double contentHeight() const
    {
        return _layout.lines.length * _lineHeight;
    }

    /// Visible part of the text.
    private Rect textRect()
    {
        const box = node.box;
        return Rect(box.x + insetX, box.y + insetY, box.width - 2 * insetX, box.height - 2 * insetY);
    }

    /// Lines that belong to the current text, which may be newer than the layout.
    private ref LineLayout currentLines()
    {
        updateLines(bounds.width);
        return _layout;
    }

    override protected size_t indexAt(Vec2 position)
    {
        const lines = currentLines().lines;
        const rect = textRect();
        const double line = (position.y - rect.y + scroll.offset) / _lineHeight;
        const size_t index = cast(size_t) clamp(line, 0, _layout.lastLine);
        return lines[index].start + indexForX(textStyle(),
                _layout.textOf(index), position.x - rect.x);
    }

    // Input.

    override CursorShape cursorAt(Vec2 point) const
    {
        return bounds.contains(point) ? CursorShape.text : CursorShape.arrow;
    }

    override protected bool handleKey(KeyEvent ev)
    {
        const bool extend = ev.modifiers.shift;
        switch (ev.key)
        {
        case Key.enter:
            if (editable)
                replaceSelection("\n");
            return true;
        case Key.up:
            moveLines(-1, extend);
            return true;
        case Key.down:
            moveLines(1, extend);
            return true;
        case Key.pageUp:
            moveLines(-linesPerPage, extend);
            return true;
        case Key.pageDown:
            moveLines(linesPerPage, extend);
            return true;
        case Key.home:
            moveTo(currentLine().start, extend);
            return true;
        case Key.end:
            moveTo(currentLine().end, extend);
            return true;
        default:
            return false;
        }
    }

    private VisualLine currentLine()
    {
        auto layout = &currentLines();
        return layout.lines[layout.lineAt(cursor)];
    }

    private @property ptrdiff_t linesPerPage()
    {
        return max(1, cast(ptrdiff_t)(textRect().height / _lineHeight) - 1);
    }

    /// Moves the caret up or down, keeping its column where possible.
    private void moveLines(ptrdiff_t delta, bool extend)
    {
        auto layout = &currentLines();
        const size_t from = layout.lineAt(cursor);
        const size_t to = clamp(cast(ptrdiff_t) from + delta, 0, layout.lastLine);
        const target = layout.lines[to];
        const size_t column = cursor - layout.lines[from].start;
        moveTo(min(target.start + column, target.end), extend);
    }

    override bool onWheel(WheelEvent ev)
    {
        const double next = clamp(scroll.offset + ev.delta.y, 0, scroll.maxOffset);
        if (next == scroll.offset)
            return false;
        scroll.offset = next;
        requestPump();
        return true;
    }

    /// Reports the extents and scrolls to the caret when it has moved.
    private void updateScroll(double viewHeight)
    {
        auto state = scroll;
        state.contentExtent = contentHeight;
        state.viewportExtent = viewHeight;
        state.maxOffset = max(0, contentHeight - viewHeight);
        if (cursor != _shownCursor || text.length != _shownLength)
        {
            _shownCursor = cursor;
            _shownLength = text.length;
            const double top = _layout.lineAt(cursor) * _lineHeight;
            state.offset = max(min(state.offset, top), top + _lineHeight - viewHeight);
        }
        state.offset = clamp(state.offset, 0, state.maxOffset);
    }

    // Painting.

    override void paint(ref DisplayList list, Theme theme)
    {
        const box = node.box;
        node.captions.paint(list, theme, box);
        paintInputBox(list, theme, box, area.readOnly, node.captions.isError,
                focused, hoverAmount);
        const rect = textRect();
        if (rect.width <= 0 || rect.height <= 0)
            return;
        updateLines(bounds.width);
        updateScroll(rect.height);
        list.pushClipRect(rect);
        paintLines(list, theme, rect);
        paintCaret(list, theme, rect);
        list.popClip();
    }

    private double lineY(size_t index, Rect rect)
    {
        return rect.y + index * _lineHeight - scroll.offset;
    }

    /// Paints the visible lines with their selection, or the placeholder.
    private void paintLines(ref DisplayList list, Theme theme, Rect rect)
    {
        auto style = textStyle();
        if (text.length == 0 && area.placeholder.length > 0)
            list.drawText(shapeText(style, area.placeholder, rect.width),
                    Vec2(rect.x, rect.y),
                    Paint.solid(theme.colors.onSurfaceVariant.withAlpha(0.7f)));
        const size_t first = cast(size_t)(scroll.offset / _lineHeight);
        const size_t last = min(_layout.lines.length,
                cast(size_t)((scroll.offset + rect.height) / _lineHeight) + 1);
        foreach (i; first .. last)
        {
            const double y = lineY(i, rect);
            const string content = _layout.textOf(i);
            if (focused && hasSelection)
                paintSelection(list, theme, i, Vec2(rect.x, y));
            if (content.length > 0)
                list.drawText(shapeText(style, content), Vec2(rect.x, y),
                        Paint.solid(theme.colors.onSurface));
        }
    }

    /// Paints the selected part of line `index`, whose top-left is `origin`.
    private void paintSelection(ref DisplayList list, Theme theme, size_t index, Vec2 origin)
    {
        const line = _layout.lines[index];
        const size_t start = max(selectionStart, line.start);
        const size_t end = min(selectionEnd, line.end);
        if (start >= end)
            return;
        auto style = textStyle();
        const string content = _layout.textOf(index);
        const double left = prefixWidth(style, content, start - line.start);
        const double right = prefixWidth(style, content, end - line.start);
        list.fillRect(Rect(origin.x + left, origin.y, right - left, _lineHeight),
                Paint.solid(selectionColor(theme)));
    }

    /// Paints the caret and an unfinished IME composition.
    private void paintCaret(ref DisplayList list, Theme theme, Rect rect)
    {
        auto style = textStyle();
        const size_t index = _layout.lineAt(cursor);
        const position = Vec2(rect.x + prefixWidth(style, _layout.textOf(index),
                cursor - _layout.lines[index].start), lineY(index, rect));
        if (caretVisible)
            list.fillRect(Rect(position.x, position.y, 1.5, _lineHeight),
                    Paint.solid(theme.colors.primary));
        paintComposing(list, theme, style, position, _lineHeight);
    }
}

unittest
{
    import dgui.text : FontFace;

    auto style = TextStyle.make(FontFace.load("tests/fonts/DejaVuSans.ttf"), 14);

    LineLayout layout;
    layout.update("", style, 100);
    assert(layout.lines == [VisualLine(0, 0)]);
    layout.update("a\n\nb", style, 100);
    assert(layout.lines == [
        VisualLine(0, 1), VisualLine(2, 2), VisualLine(3, 4)
    ]);
    assert(layout.lineAt(1) == 0 && layout.lineAt(2) == 1 && layout.lineAt(4) == 2);

    // Wraps after spaces, or inside a word that is too long.
    layout.update("one two three", style, prefixWidth(style, "one two", 7) + 1);
    assert(layout.textOf(0) == "one two" || layout.textOf(0) == "one ");
    layout.update("mmmmmm", style, prefixWidth(style, "mm", 2) + 1);
    assert(layout.textOf(0) == "mm" && layout.lines.length == 3);
    layout.update("mé", style, 1);
    assert(layout.lines.length == 2, "one character per line at least");

    // Updating after an edit gives the same lines as starting again.
    const width = prefixWidth(style, "some words here", 15);
    const base = "first line\nsome words here to wrap\n\nlast one\n";
    foreach (edited; [
            base, "", "x" ~ base, base ~ "x", base[0 .. 14] ~ "\n" ~ base[14 .. $],
            base[0 .. 10] ~ base[11 .. $], base[0 .. 20] ~ "abc" ~ base[24 .. $],
            base[0 .. 5], base[5 .. $], base ~ base, "\n" ~ base
        ])
    {
        LineLayout changed;
        changed.update(base, style, width);
        changed.update(edited, style, width);
        LineLayout fresh;
        fresh.update(edited, style, width);
        assert(changed.lines == fresh.lines, edited);
        changed.update(base, style, width);
        fresh.update(base, style, width);
        assert(changed.lines == fresh.lines, edited);
    }
}
