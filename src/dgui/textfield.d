/**
 * Single-line text field.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.textfield;

import dgui.color : Paint;
import dgui.editing;
import dgui.events : Key, KeyEvent, PointerEvent;
import dgui.geometry : Constraints, Rect, Size, Vec2;
import dgui.icons : drawIcon, IconName;
import dgui.layout : LayoutNode;
import dgui.platform : CursorShape;
import dgui.render.displaylist : DisplayList;
import dgui.text : shapeText;
import dgui.theme : TextRole, Theme;
import dgui.ui : Element, SemanticRole;
import std.algorithm : max;
import std.array : replace, replicate;

/**
 * Single-line editable text field with selection, clipboard shortcuts,
 * obscured (password) mode, input formatting, and validation display.
 *
 * Controlled: `value` is rendered and edits call `onChanged` with the proposed
 * string. Optional `formatter` transforms proposed text before it is emitted;
 * `validator` returns an error message (empty when valid) and `helperText`
 * appears below the field when there is no error. Focusable via click or Tab;
 * Cmd/Ctrl+A/C/X/V select-all, copy, cut, and paste; Enter calls `onSubmitted`.
 */
final class TextField : TextInput
{
    /// When true the text is rendered as asterisks, and copy, cut and the
    /// accessibility value never expose the plain text.
    bool obscure;
    /// Called when Enter is pressed with the current text.
    void delegate(string) onSubmitted;
    /// Optional icon at the start of the field.
    IconName icon;
    /// Shows a button that clears the text while there is any.
    bool clearable;
    /// Shows a button that reveals the text of an `obscure` field.
    bool revealable;
    /// Sees key presses before the field does; true consumes them.
    package(dgui) bool delegate(KeyEvent) keyFilter;
    /// Called when the field gains or loses the focus.
    package(dgui) void delegate(bool) onFocus;

    /// Creates a text field showing `value`.
    this(string value = "", string placeholder = "",
            void delegate(string) onChanged = null, string key = "")
    {
        super(value, placeholder, onChanged, key);
    }

    /// Creates the text field element.
    override Element createElement()
    {
        return new TextFieldElement(this);
    }
}

/// Space between the edge of the box and the text.
private enum double textInset = 12;
/// The same where an icon or a button takes up the end of the box.
private enum double iconInset = 38;

private size_t countCodepoints(string text) @safe pure nothrow @nogc
{
    size_t count;
    for (size_t i = 0; i < text.length; i = nextCodepoint(text, i))
        count++;
    return count;
}

private final class TextFieldNode : LayoutNode
{
    private TextFieldElement _owner;
    private Theme _theme;
    InputCaptions captions;
    double boxHeight = 0;
    double lineHeight = 0;

    this(TextFieldElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const style = _theme.textStyle(TextRole.body);
        lineHeight = style.font.lineHeight(style.size);
        boxHeight = max(_theme.controlHeight, lineHeight + 16);
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 220;
        captions = InputCaptions(_owner.field, _theme, width);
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

private final class TextFieldElement : EditableElement
{
    // Whether the user chose to see the text of an `obscure` field.
    private bool _revealed;
    // Whether the pointer is over the button at the end of the field.
    private bool _overButton;
    // How far the text is moved to the left to keep the caret visible.
    private double _scroll = 0;

    this(TextField widget)
    {
        super(widget);
    }

    private @property TextField field() const @trusted
    {
        return cast(TextField) widget;
    }

    private @property TextFieldNode node() @trusted
    {
        return cast(TextFieldNode) _layoutNode;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.textField;
    }

    @property override string semanticValue() const
    {
        return field.obscure ? stars(text) : text;
    }

    override protected @property bool exposesText() const
    {
        return !field.obscure;
    }

    override protected string normalizeInput(string input)
    {
        return input.replace("\r\n", " ").replace("\n", " ").replace("\r", " ");
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TextFieldNode(this, runtime.theme);
        return _layoutNode;
    }

    // Obscured text: positions in the text and in the shown asterisks differ.

    /// True while the text is shown as asterisks.
    private @property bool obscured() const
    {
        return field.obscure && !_revealed;
    }

    private static string stars(string text)
    {
        return "*".replicate(countCodepoints(text));
    }

    /// The text as it appears on screen.
    private @property string shownText() const
    {
        return obscured ? stars(text) : text;
    }

    private size_t shownIndex(size_t index) const
    {
        return obscured ? countCodepoints(text[0 .. index]) : index;
    }

    private size_t textIndex(size_t shown) const
    {
        if (!obscured)
            return shown;
        size_t index;
        foreach (_; 0 .. shown)
            index = nextCodepoint(text, index);
        return index;
    }

    // Geometry.

    /// Icon of the button at the end of the field.
    private @property IconName buttonIcon()
    {
        if (field.obscure && field.revealable)
            return _revealed ? IconName.eyeOff : IconName.eye;
        return field.clearable && text.length > 0 && editable ? IconName.close : IconName.none;
    }

    private Rect buttonRect()
    {
        const box = node.box;
        return Rect(box.x + box.width - 34, box.y + (box.height - 28) / 2, 28, 28);
    }

    private bool isOverButton(Vec2 point)
    {
        return node !is null && buttonIcon != IconName.none && buttonRect().contains(point);
    }

    /// Area of the text itself.
    private Rect textRect()
    {
        const box = node.box;
        const double left = field.icon == IconName.none ? textInset : iconInset;
        const double right = buttonIcon == IconName.none ? textInset : iconInset;
        return Rect(box.x + left, box.y, box.width - left - right, box.height);
    }

    override protected size_t indexAt(Vec2 position)
    {
        const double x = position.x - textRect().x + _scroll;
        return textIndex(indexForX(runtime.theme.textStyle(TextRole.body), shownText, x));
    }

    private void scrollToCaret(double caretX, double visibleWidth)
    {
        if (caretX - _scroll > visibleWidth - 2)
            _scroll = caretX - visibleWidth + 2;
        if (caretX < _scroll)
            _scroll = caretX;
    }

    // Input.

    override void onFocusChanged(bool focused)
    {
        super.onFocusChanged(focused);
        if (field.onFocus !is null)
            field.onFocus(focused);
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        _overButton = false;
    }

    override bool onHoverMoved(Vec2 point)
    {
        const bool over = isOverButton(point);
        const bool changed = over != _overButton;
        _overButton = over;
        return changed;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        if (!bounds.contains(point))
            return CursorShape.arrow;
        return _overButton ? CursorShape.hand : CursorShape.text;
    }

    override protected bool handlePress(PointerEvent ev)
    {
        if (isOverButton(ev.position))
        {
            if (field.obscure)
                _revealed = !_revealed;
            else
                replaceRange(0, text.length, "");
            requestPump();
            return true;
        }
        // The label and the caption only give the field the focus.
        return !node.box.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (field.keyFilter !is null && field.keyFilter(ev))
            return true;
        return super.onKeyDown(ev);
    }

    override protected bool handleKey(KeyEvent ev)
    {
        switch (ev.key)
        {
        case Key.enter:
            if (field.onSubmitted !is null)
                field.onSubmitted(text);
            return true;
        case Key.home:
            moveTo(0, ev.modifiers.shift);
            return true;
        case Key.end:
            moveTo(text.length, ev.modifiers.shift);
            return true;
        default:
            return false;
        }
    }

    // Painting.

    override void paint(ref DisplayList list, Theme theme)
    {
        const colors = theme.colors;
        const box = node.box;
        node.captions.paint(list, theme, box);
        paintInputBox(list, theme, box, field.readOnly,
                node.captions.isError, focused, hoverAmount);
        drawIcon(list, field.icon, Rect(box.x + 12, box.y + (box.height - 18) / 2,
                18, 18), focused ? colors.primary : colors.onSurfaceVariant);
        paintButton(list, theme);

        const area = textRect();
        if (area.width <= 0)
            return;
        list.pushClipRect(Rect(area.x, box.y + 2, area.width, box.height - 4));
        paintText(list, theme, area);
        list.popClip();
    }

    private void paintButton(ref DisplayList list, Theme theme)
    {
        if (buttonIcon == IconName.none)
            return;
        const button = buttonRect();
        if (_overButton)
            list.fillRoundedRect(button, theme.radiusSmall, Paint.solid(theme.colors.hoverTint));
        drawIcon(list, buttonIcon, Rect(button.x + 6, button.y + 6, 16, 16),
                theme.colors.onSurfaceVariant);
    }

    /// Paints the text or placeholder, the selection and the caret.
    private void paintText(ref DisplayList list, Theme theme, Rect area)
    {
        const colors = theme.colors;
        auto style = theme.textStyle(TextRole.body);
        const string shown = shownText;
        const double caretX = prefixWidth(style, shown, shownIndex(cursor));
        scrollToCaret(caretX, area.width);
        const double x = area.x - _scroll;
        const double y = area.y + (area.height - node.lineHeight) / 2;
        if (shown.length == 0 && field.placeholder.length > 0)
            list.drawText(shapeText(style, field.placeholder), Vec2(area.x, y),
                    Paint.solid(colors.onSurfaceVariant.withAlpha(0.7f)));
        if (focused && hasSelection)
        {
            const double from = prefixWidth(style, shown, shownIndex(selectionStart));
            const double to = prefixWidth(style, shown, shownIndex(selectionEnd));
            list.fillRect(Rect(x + from, area.y + 4, to - from, area.height - 8),
                    Paint.solid(selectionColor(theme)));
        }
        if (shown.length > 0)
            list.drawText(shapeText(style, shown), Vec2(x, y), Paint.solid(colors.onSurface));
        if (caretVisible)
            list.fillRect(Rect(x + caretX, y, 1.5, node.lineHeight), Paint.solid(colors.primary));
        paintComposing(list, theme, style, Vec2(x + caretX, y), node.lineHeight);
    }
}
