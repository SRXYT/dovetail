/**
 * Extended interactive controls: selection inputs (slider, switch, radio),
 * chips/badges/avatars, image views, scrollbars, virtualized lists/grids,
 * tables, split panes, tabs/page views, form validation, and multiline text.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.controls;

import dgui.animation : AnimationController, Easing, lerp, Transition;
import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, Modifiers, PointerButton,
    PointerEvent, PointerPhase, WheelEvent;
import dgui.geometry : Constraints, Insets, Mat2D, Rect, Size, Vec2;
import dgui.image : Image;
import layout = dgui.layout;
import dgui.layout : Axis, CrossAxisAlignment, LayoutNode, MainAxisAlignment, MainAxisSize;
import dgui.icons : drawIcon, IconName;
import dgui.menus : paintFloating;
import dgui.platform : CursorShape;
import dgui.reactive : Signal;
import dgui.render.displaylist : DisplayList;
import dgui.text : FontWeight, ShapedText, shapeText;
import dgui.theme : Elevation, TextRole, Theme;
import dgui.ui : BuildContext, Component, Element, OverlayHandle, RenderElement,
    SemanticRole, UiRuntime, Widget;
import dgui.widgets : Align, Alignment, CaretBlink, Column, Container, EditSnapshot, Expanded, Label, Padding,
    paintInputBox, Row, ScrollController, showEditContextMenu, SingleChildElement, SizedBox;
import std.format : format;
import std.math : PI, sin;
import std.string : indexOf;

// ---------------------------------------------------------------------------
// Slider
// ---------------------------------------------------------------------------

/// Controlled horizontal slider for numeric values.
final class Slider : Widget
{
    /// Current value (clamped to `[minValue, maxValue]` when painted).
    double value;
    /// Minimum value.
    double minValue;
    /// Maximum value.
    double maxValue;
    /// Optional step for snapping keyboard/pointer changes (0 = continuous).
    double step;
    /// Called with the proposed new value when the user drags or presses keys.
    void delegate(double) onChanged;

    /// Text of the bubble shown while dragging; null uses the plain number.
    string delegate(double) formatValue;

    /// Creates a slider with value bounds and an optional snap step.
    this(double value = 0, double minValue = 0, double maxValue = 1, double step = 0,
            void delegate(double) onChanged = null, string key = "")
    {
        assert(maxValue > minValue, "dgui.controls: Slider requires maxValue > minValue");
        assert(step >= 0, "dgui.controls: Slider.step must be non-negative");
        super(key);
        this.value = value;
        this.minValue = minValue;
        this.maxValue = maxValue;
        this.step = step;
        this.onChanged = onChanged;
    }

    /// Creates the slider element.
    override Element createElement()
    {
        return new SliderElement(this);
    }
}

private double sliderFraction(double value, double minValue, double maxValue)
{
    const double span = maxValue - minValue;
    if (!(span > 0))
        return 0;
    double fraction = (value - minValue) / span;
    if (fraction < 0)
        fraction = 0;
    if (fraction > 1)
        fraction = 1;
    return fraction;
}

private double snapSliderValue(Slider w, double raw)
{
    if (raw < w.minValue)
        raw = w.minValue;
    if (raw > w.maxValue)
        raw = w.maxValue;
    if (w.step > 0)
    {
        const double steps = (raw - w.minValue) / w.step;
        const long nearest = cast(long)(steps + 0.5);
        double snapped = w.minValue + cast(double) nearest * w.step;
        if (snapped > w.maxValue)
            snapped = w.maxValue;
        if (snapped < w.minValue)
            snapped = w.minValue;
        return snapped;
    }
    return raw;
}

private final class SliderNode : LayoutNode
{
    this()
    {
    }

    override Size measure(Constraints constraints)
    {
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 200;
        return constraints.constrain(Size(width, 32));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class SliderElement : RenderElement
{
    private bool _dragging;
    private Transition _bubble;

    this(Slider widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Slider) widget).onChanged !is null;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.slider;
    }

    @property override string semanticValue() const
    {
        return format("%.2f", (cast(Slider) widget).value);
    }

    @property override bool semanticEnabled() const
    {
        return (cast(Slider) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new SliderNode();
        return _layoutNode;
    }

    private double trackX()
    {
        return bounds.x + 12;
    }

    private double trackWidth()
    {
        const double width = bounds.width - 24;
        return width > 0 ? width : 0;
    }

    private void emit(double raw)
    {
        auto w = cast(Slider) widget;
        const double snapped = snapSliderValue(w, raw);
        if (snapped != w.value && w.onChanged !is null)
            w.onChanged(snapped);
    }

    private void emitFromX(double x)
    {
        auto w = cast(Slider) widget;
        const double width = trackWidth();
        if (width <= 0)
            return;
        double fraction = (x - trackX()) / width;
        if (fraction < 0)
            fraction = 0;
        if (fraction > 1)
            fraction = 1;
        emit(w.minValue + fraction * (w.maxValue - w.minValue));
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Slider) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(Slider) widget;
        if (w.onChanged is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        _dragging = true;
        emitFromX(ev.position.x);
        requestPump();
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_dragging)
            return false;
        emitFromX(ev.position.x);
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        if (!_dragging)
            return false;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(Slider) widget;
        if (w.onChanged is null)
            return false;
        const double span = w.maxValue - w.minValue;
        const double small = w.step > 0 ? w.step : span / 20.0;
        const double large = w.step > 0 ? w.step * 5 : span / 5.0;
        switch (ev.key)
        {
        case Key.left:
        case Key.down:
            emit(w.value - small);
            return true;
        case Key.right:
        case Key.up:
            emit(w.value + small);
            return true;
        case Key.pageUp:
            emit(w.value + large);
            return true;
        case Key.pageDown:
            emit(w.value - large);
            return true;
        case Key.home:
            emit(w.minValue);
            return true;
        case Key.end:
            emit(w.maxValue);
            return true;
        default:
            return false;
        }
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Slider) widget;
        const colors = theme.colors;
        const rect = bounds;
        const double width = trackWidth();
        if (rect.width <= 0 || width <= 0)
            return;
        const double y = rect.y + rect.height / 2;
        const double fraction = sliderFraction(w.value, w.minValue, w.maxValue);
        const bool enabled = w.onChanged !is null;
        const double x = trackX();
        list.fillRoundedRect(Rect(x, y - 2, width, 4), 2,
                Paint.solid(colors.outline.withAlpha(enabled ? 0.65f : 0.35f)));
        if (fraction > 0)
            list.fillRoundedRect(Rect(x, y - 2, width * fraction, 4), 2,
                    Paint.solid(enabled ? colors.primary : colors.onSurfaceVariant.withAlpha(0.4f)));
        const double thumbX = x + width * fraction;
        const thumb = Rect(thumbX - 9, y - 9, 18, 18);
        const double halo = enabled ? (_dragging ? 1 : hoverAmount) : 0;
        if (halo > 0)
            list.fillRoundedRect(Rect(thumbX - 14, y - 14, 28, 28), 14,
                    Paint.solid(colors.primary.withAlpha(0.18f * halo)));
        paintThumb(list, theme, thumb, enabled);
        paintFocusRing(list, theme, thumb, 9);
        const double shown = runtime.transition(_bubble, _dragging ? 1 : 0, theme.motionFast);
        if (shown > 0)
        {
            list.pushOpacity(shown);
            paintBubble(list, theme, thumbX, thumb.y - 8);
            list.popOpacity();
        }
    }

    /// Paints the current value above the thumb, centered on `centerX`.
    private void paintBubble(ref DisplayList list, Theme theme, double centerX, double bottom)
    {
        auto w = cast(Slider) widget;
        const string text = w.formatValue !is null
            ? w.formatValue(w.value) : format(w.step >= 1 ? "%.0f" : "%.2f", w.value);
        const shaped = shapeText(theme.textStyle(TextRole.caption), text, double.infinity);
        const double width = shaped.width + 16;
        const double height = shaped.height + 8;
        const box = Rect(centerX - width / 2, bottom - height, width, height);
        paintFloating(list, theme, box, theme.radiusSmall);
        list.drawText(shaped, Vec2(box.x + 8, box.y + 4), Paint.solid(theme.colors.onSurface));
    }
}

/// Paints the round thumb shared by sliders and switches.
private void paintThumb(ref DisplayList list, Theme theme, Rect rect, bool enabled)
{
    const colors = theme.colors;
    const double radius = rect.height / 2;
    if (enabled)
    {
        const shadow = theme.shadow(Elevation.low);
        list.drawShadow(rect, radius, shadow.blur, shadow.offsetY, shadow.color);
    }
    list.fillRoundedRect(rect, radius, Paint.solid(enabled ? colors.thumb : colors.disabled));
}

// ---------------------------------------------------------------------------
// Switch
// ---------------------------------------------------------------------------

/// Controlled on/off toggle switch with an optional text label.
final class Switch : Widget
{
    /// Label rendered to the right of the switch track; may be empty.
    string label;
    /// Current checked state.
    bool value;
    /// Called with the proposed new state when toggled.
    void delegate(bool) onChanged;

    /// Creates a switch in state `value`.
    this(string label, bool value, void delegate(bool) onChanged = null, string key = "")
    {
        super(key);
        this.label = label;
        this.value = value;
        this.onChanged = onChanged;
    }

    /// Creates the switch element.
    override Element createElement()
    {
        return new SwitchElement(this);
    }
}

private final class SwitchNode : LayoutNode
{
    private SwitchElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(SwitchElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Switch) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        double width = 44;
        double height = 24;
        if (w.label.length > 0)
            width += 10 + shaped.width;
        if (shaped.height > height)
            height = shaped.height;
        if (height < 28)
            height = 28;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class SwitchElement : RenderElement
{
    private Transition _on;

    this(Switch widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Switch) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new SwitchNode(this, runtime.theme);
        return _layoutNode;
    }

    private void toggle()
    {
        auto w = cast(Switch) widget;
        if (w.onChanged !is null)
            w.onChanged(!w.value);
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Switch) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(Switch) widget;
        if (w.onChanged is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        toggle();
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        if (ev.key == Key.space || ev.key == Key.enter)
        {
            if ((cast(Switch) widget).onChanged !is null)
            {
                toggle();
                return true;
            }
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.space || ev.key == Key.enter;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(SwitchNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Switch) widget;
        const colors = theme.colors;
        const bool enabled = w.onChanged !is null;
        const Rect rect = bounds;
        const Rect track = Rect(rect.x, rect.y + (rect.height - 24) / 2, 44, 24);
        const double on = runtime.transition(_on, w.value ? 1 : 0, theme.motion);
        // The "off" track needs to stand out behind a near-white thumb.
        const Color off = colors.surfaceVariant.mix(colors.onSurfaceVariant, 0.35);
        const Color fill = off.mix(colors.primary, on);
        list.fillRoundedRect(track, 12, Paint.solid(enabled ? fill
                : colors.surface.mix(fill, 0.45)));
        if (enabled)
            paintHover(list, theme, track, 12);
        paintThumb(list, theme, Rect(track.x + 3 + 20 * on, track.y + 3, 18, 18), enabled);
        paintFocusRing(list, theme, track, 12);
        if (!node.shaped.empty)
            list.drawText(node.shaped, Vec2(rect.x + 54,
                    rect.y + (rect.height - node.shaped.height) / 2),
                    Paint.solid(enabled ? colors.onSurface : colors.disabled));
    }
}

// ---------------------------------------------------------------------------
// Radio & RadioGroup
// ---------------------------------------------------------------------------

/// Controlled radio button for a value of type `T`.
final class Radio(T) : Widget
{
    /// Value represented by this radio option.
    T value;
    /// Currently selected value of the group.
    T groupValue;
    /// Called with `value` when this radio is selected.
    void delegate(T) onChanged;
    /// Optional label shown next to the circle.
    string label;

    /// Creates a radio option comparing `value` against `groupValue`.
    this(T value, T groupValue, void delegate(T) onChanged = null, string label = "", string key = "")
    {
        super(key);
        this.value = value;
        this.groupValue = groupValue;
        this.onChanged = onChanged;
        this.label = label;
    }

    /// Creates the radio element.
    override Element createElement()
    {
        return new RadioElement!T(this);
    }
}

private final class RadioNode(T) : LayoutNode
{
    private RadioElement!T _owner;
    private Theme _theme;
    ShapedText shaped;

    this(RadioElement!T owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Radio!T) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        double width = 22;
        double height = 22;
        if (w.label.length > 0)
            width += 10 + shaped.width;
        if (shaped.height > height)
            height = shaped.height;
        if (height < 28)
            height = 28;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class RadioElement(T) : RenderElement
{
    private Transition _dot;

    this(Radio!T widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Radio!T) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new RadioNode!T(this, runtime.theme);
        return _layoutNode;
    }

    private void select()
    {
        auto w = cast(Radio!T) widget;
        if (w.onChanged !is null && w.value != w.groupValue)
            w.onChanged(w.value);
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Radio!T) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(Radio!T) widget;
        if (w.onChanged is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        select();
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        if (ev.key == Key.space || ev.key == Key.enter)
        {
            if ((cast(Radio!T) widget).onChanged !is null)
            {
                select();
                return true;
            }
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.space || ev.key == Key.enter;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(RadioNode!T) _layoutNode;
        if (node is null)
            return;
        const w = cast(Radio!T) widget;
        const colors = theme.colors;
        const bool enabled = w.onChanged !is null;
        const Rect rect = bounds;
        const Rect circle = Rect(rect.x, rect.y + rect.height / 2 - 10, 20, 20);
        const double dot = runtime.transition(_dot, w.value == w.groupValue
                ? 1 : 0, theme.motionFast);
        const Color accent = enabled ? colors.primary : colors.disabled;
        const double hover = enabled ? hoverAmount : 0;
        const Color ring = enabled ? colors.outline.mix(colors.primary,
                hover) : colors.outline.withAlpha(0.6f);
        list.fillRoundedRect(circle, 10, Paint.solid(enabled ? colors.surface
                : colors.surfaceVariant));
        list.strokeRoundedRect(circle, 10, Paint.solid(ring.mix(accent, dot)), 1.5 + 0.5 * dot);
        if (dot > 0)
            list.fillRoundedRect(Rect(circle.x + 10 - 5 * dot,
                    circle.y + 10 - 5 * dot, 10 * dot, 10 * dot), 5 * dot, Paint.solid(accent));
        paintFocusRing(list, theme, circle, 10);
        if (!node.shaped.empty)
            list.drawText(node.shaped, Vec2(rect.x + 30,
                    rect.y + (rect.height - node.shaped.height) / 2),
                    Paint.solid(enabled ? colors.onSurface : colors.disabled));
    }
}

/**
 * Convenience single-select group of {@link Radio} buttons laid out in a
 * column or row.
 */
final class RadioGroup(T) : Component
{
    /// Option values in display order.
    T[] options;
    /// Currently selected value.
    T value;
    /// Produces a display label for each option.
    string delegate(T) labelFor;
    /// Called with the newly selected option.
    void delegate(T) onChanged;
    /// Layout direction of the options.
    Axis axis;
    /// Gap between options.
    double spacing;

    /// Creates a radio group.
    this(T[] options, T value, string delegate(T) labelFor,
            void delegate(T) onChanged = null, Axis axis = Axis.vertical,
            double spacing = 6, string key = "")
    {
        super(key);
        this.options = options.dup;
        this.value = value;
        this.labelFor = labelFor;
        this.onChanged = onChanged;
        this.axis = axis;
        this.spacing = spacing;
    }

    private Widget optionWidget(T option)
    {
        return new Radio!T(option, value, onChanged, labelFor !is null
                ? labelFor(option) : format("%s", option));
    }

    override Widget build(BuildContext context)
    {
        cast(void) context;
        Widget[] widgets;
        foreach (option; options)
            widgets ~= optionWidget(option);
        if (axis == Axis.horizontal)
            return new Row(widgets, spacing, layout.MainAxisAlignment.start,
                    layout.CrossAxisAlignment.center, layout.MainAxisSize.min);
        return new Column(widgets, spacing, layout.MainAxisAlignment.start,
                layout.CrossAxisAlignment.start, layout.MainAxisSize.min);
    }
}

// ---------------------------------------------------------------------------
// ---------------------------------------------------------------------------
// Card
// ---------------------------------------------------------------------------

/**
 * Convenience surface card around a child widget. Uses theme surface/outline
 * colors unless explicit colors are supplied.
 */
final class Card : Component
{
    /// Card content.
    Widget child;
    /// Inner padding.
    Insets padding;
    /// Corner radius; negative uses `Theme.radius`.
    double radius;
    /// Background color; transparent uses `Theme.colors.surface`.
    Color background;
    /// Border color; transparent uses `Theme.colors.outline` with alpha.
    Color border;

    /// Creates a card around `child`.
    this(Widget child, Insets padding = Insets.all(16), double radius = -1,
            Color background = Color(0, 0, 0, 0), Color border = Color(0, 0, 0, 0), string key = "")
    {
        assert(child !is null, "dgui.controls: Card requires a child");
        super(key);
        this.child = child;
        this.padding = padding;
        this.radius = radius;
        this.background = background;
        this.border = border;
    }

    override Widget build(BuildContext context)
    {
        const colors = context.theme.colors;
        const Color bg = background.a > 0 ? background : colors.surface;
        const Color edge = border.a > 0 ? border : colors.outline.withAlpha(0.65f);
        return new Container(child, padding, bg, edge, 1, radius);
    }
}

// ---------------------------------------------------------------------------
// Chip, Badge, Avatar
// ---------------------------------------------------------------------------

/// Selectable pill-shaped chip with an optional click callback.
final class Chip : Widget
{
    /// Chip label text.
    string label;
    /// Whether the chip is shown in the selected state.
    bool selected;
    /// Optional click callback; null renders a non-interactive chip.
    void delegate() onTap;

    /// Creates a chip.
    this(string label, bool selected = false, void delegate() onTap = null, string key = "")
    {
        super(key);
        this.label = label;
        this.selected = selected;
        this.onTap = onTap;
    }

    /// Creates the chip element.
    override Element createElement()
    {
        return new ChipElement(this);
    }
}

private final class ChipNode : LayoutNode
{
    private ChipElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(ChipElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Chip) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        const double height = shaped.height + 12 > 28 ? shaped.height + 12 : 28;
        return constraints.constrain(Size(shaped.width + 24, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class ChipElement : RenderElement
{

    this(Chip widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Chip) widget).onTap !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ChipNode(this, runtime.theme);
        return _layoutNode;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Chip) widget;
        return w.onTap !is null && bounds.contains(point) ? CursorShape.hand : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(Chip) widget;
        if (w.onTap is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        w.onTap();
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(Chip) widget;
        if ((ev.key == Key.enter || ev.key == Key.space) && w.onTap !is null)
        {
            w.onTap();
            return true;
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.enter || ev.key == Key.space;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(ChipNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Chip) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const double radius = rect.height / 2;
        const Color fill = w.selected ? colors.primary.withAlpha(0.24f) : colors.surfaceVariant;
        const Color border = w.selected ? colors.primary : colors.outline.withAlpha(0.7f);
        list.fillRoundedRect(rect, radius, Paint.solid(fill));
        if (w.onTap !is null)
            paintHover(list, theme, rect, radius);
        list.strokeRoundedRect(rect, radius, Paint.solid(border), 1);
        paintFocusRing(list, theme, rect, radius);
        if (!node.shaped.empty)
        {
            const Vec2 origin = Vec2(rect.x + (rect.width - node.shaped.width) / 2,
                    rect.y + (rect.height - node.shaped.height) / 2);
            list.drawText(node.shaped, origin, Paint.solid(w.selected
                    ? colors.onSurface : colors.onSurfaceVariant));
        }
    }
}

/// Small pill/counter badge. An empty label paints a compact dot.
final class Badge : Widget
{
    /// Badge text; empty renders a dot.
    string label;
    /// Background color; transparent uses `Theme.colors.error`.
    Color background;
    /// Text color; transparent uses `Theme.colors.onError`.
    Color foreground;

    /// Creates a badge.
    this(string label = "", Color background = Color(0, 0, 0, 0),
            Color foreground = Color(0, 0, 0, 0), string key = "")
    {
        super(key);
        this.label = label;
        this.background = background;
        this.foreground = foreground;
    }

    /// Creates the badge element.
    override Element createElement()
    {
        return new BadgeElement(this);
    }
}

private final class BadgeNode : LayoutNode
{
    private BadgeElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(BadgeElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Badge) _owner.widget;
        if (w.label.length == 0)
        {
            shaped = ShapedText.init;
            return constraints.constrain(Size(8, 8));
        }
        shaped = shapeText(_theme.textStyle(TextRole.caption), w.label, double.infinity);
        const double width = shaped.width + 12 > 18 ? shaped.width + 12 : 18;
        const double height = shaped.height + 4 > 18 ? shaped.height + 4 : 18;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class BadgeElement : RenderElement
{
    this(Badge widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new BadgeNode(this, runtime.theme);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(BadgeNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Badge) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const Color bg = w.background.a > 0 ? w.background : colors.error;
        const Color fg = w.foreground.a > 0 ? w.foreground : colors.onError;
        const double radius = rect.width < rect.height ? rect.width / 2 : rect.height / 2;
        list.fillRoundedRect(rect, radius, Paint.solid(bg));
        if (w.label.length > 0 && !node.shaped.empty)
        {
            const Vec2 origin = Vec2(rect.x + (rect.width - node.shaped.width) / 2,
                    rect.y + (rect.height - node.shaped.height) / 2);
            list.drawText(node.shaped, origin, Paint.solid(fg));
        }
    }
}

/// Circular initials avatar.
final class Avatar : Widget
{
    /// Short initials rendered centered in the circle.
    string initials;
    /// Diameter in logical pixels.
    double diameter;
    /// Background color; transparent uses `Theme.colors.primary`.
    Color background;
    /// Text color; transparent uses `Theme.colors.onPrimary`.
    Color foreground;

    /// Creates an avatar with `initials`.
    this(string initials = "", double diameter = 36, Color background = Color(0, 0,
            0, 0), Color foreground = Color(0, 0, 0, 0), string key = "")
    {
        assert(diameter > 0, "dgui.controls: Avatar diameter must be positive");
        super(key);
        this.initials = initials;
        this.diameter = diameter;
        this.background = background;
        this.foreground = foreground;
    }

    /// Creates the avatar element.
    override Element createElement()
    {
        return new AvatarElement(this);
    }
}

private final class AvatarNode : LayoutNode
{
    private AvatarElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(AvatarElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Avatar) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.initials, double.infinity);
        return constraints.constrain(Size(w.diameter, w.diameter));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class AvatarElement : RenderElement
{
    this(Avatar widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new AvatarNode(this, runtime.theme);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(AvatarNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Avatar) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const double radius = rect.width < rect.height ? rect.width / 2 : rect.height / 2;
        const Color bg = w.background.a > 0 ? w.background : colors.primary;
        const Color fg = w.foreground.a > 0 ? w.foreground : colors.onPrimary;
        list.fillRoundedRect(rect, radius, Paint.solid(bg));
        if (!node.shaped.empty)
        {
            const Vec2 origin = Vec2(rect.x + (rect.width - node.shaped.width) / 2,
                    rect.y + (rect.height - node.shaped.height) / 2);
            list.drawText(node.shaped, origin, Paint.solid(fg));
        }
    }
}

// ---------------------------------------------------------------------------
// ImageView
// ---------------------------------------------------------------------------

/// How an {@link ImageView} fits an image inside its bounds.
enum ImageFit
{
    /// Scale to fit entirely (letterbox) while preserving aspect ratio.
    contain,
    /// Scale to cover the box (cropping overflow) while preserving aspect ratio.
    cover,
    /// Stretch to fill both dimensions.
    fill,
    /// Draw at native pixel size, centered.
    none,
    /// Like `contain` but never scales up beyond native size.
    scaleDown,
}

/**
 * Displays a decoded {@link dgui.image.Image} through the runtime's renderer.
 * The first paint uploads the image and reuses the handle while the pixel
 * slice identity and image reference are unchanged.
 */
final class ImageView : Widget
{
    /// Decoded RGBA8 image.
    Image image;
    /// Fit policy inside the arranged bounds.
    ImageFit fit;
    /// Optional requested width (0 uses image width / constraints).
    double width;
    /// Optional requested height (0 uses image height / constraints).
    double height;

    /// Creates an image view.
    this(Image image, ImageFit fit = ImageFit.contain, double width = 0,
            double height = 0, string key = "")
    {
        assert(image.width > 0 && image.height > 0,
                "dgui.controls: ImageView requires a decoded image");
        super(key);
        this.image = image;
        this.fit = fit;
        this.width = width;
        this.height = height;
    }

    /// Creates the image view element.
    override Element createElement()
    {
        return new ImageViewElement(this);
    }
}

private final class ImageViewLayoutNode : LayoutNode
{
    private double _width;
    private double _height;

    this(double width, double height)
    {
        _width = width;
        _height = height;
    }

    override Size measure(Constraints constraints)
    {
        return constraints.constrain(Size(_width, _height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class ImageViewElement : RenderElement
{
    private uint _handle;
    private bool _uploaded;
    private const(ubyte)[] _source;

    this(ImageView widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        auto w = cast(ImageView) widget;
        const double desiredWidth = w.width > 0 ? w.width : w.image.width;
        const double desiredHeight = w.height > 0 ? w.height : w.image.height;
        _layoutNode = new ImageViewLayoutNode(desiredWidth, desiredHeight);
        return _layoutNode;
    }

    private void releaseHandle()
    {
        if (_uploaded && runtime !is null && runtime.renderer !is null)
            runtime.renderer.removeImage(_handle);
        _uploaded = false;
        _handle = 0;
        _source = null;
    }

    override void unmount()
    {
        releaseHandle();
        super.unmount();
    }

    private void ensureUploaded()
    {
        auto w = cast(ImageView) widget;
        if (_uploaded && _source.ptr is w.image.rgba.ptr && _source.length == w.image.rgba.length)
            return;
        releaseHandle();
        if (runtime.renderer is null)
            throw new Exception("dgui.controls: ImageView requires a renderer on the runtime");
        _handle = runtime.renderer.addImage(w.image.width, w.image.height, w.image.rgba);
        _source = w.image.rgba;
        _uploaded = true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        cast(void) theme;
        if (bounds.width <= 0 || bounds.height <= 0)
            return;
        ensureUploaded();
        auto w = cast(ImageView) widget;
        const double imageW = w.image.width;
        const double imageH = w.image.height;
        const Rect dst = bounds;
        double drawW, drawH;
        switch (w.fit)
        {
        case ImageFit.fill:
            drawW = dst.width;
            drawH = dst.height;
            break;
        case ImageFit.none:
            drawW = imageW;
            drawH = imageH;
            break;
        case ImageFit.contain:
        case ImageFit.scaleDown:
            double scale = dst.width / imageW < dst.height / imageH
                ? dst.width / imageW : dst.height / imageH;
            if (w.fit == ImageFit.scaleDown && scale > 1)
                scale = 1;
            drawW = imageW * scale;
            drawH = imageH * scale;
            break;
        case ImageFit.cover:
            {
                const double scale = dst.width / imageW > dst.height / imageH
                    ? dst.width / imageW : dst.height / imageH;
                drawW = imageW * scale;
                drawH = imageH * scale;
            }
            break;
        default:
            assert(false);
        }
        const Rect destination = Rect(dst.x + (dst.width - drawW) / 2,
                dst.y + (dst.height - drawH) / 2, drawW, drawH);
        const bool clip = w.fit == ImageFit.cover || (w.fit == ImageFit.none
                && (drawW > dst.width || drawH > dst.height));
        if (clip)
            list.pushClipRect(dst);
        list.drawImage(_handle, Rect(0, 0, imageW, imageH), destination);
        if (clip)
            list.popClip();
    }
}

// ---------------------------------------------------------------------------
// Scrollbar
// ---------------------------------------------------------------------------

/**
 * Thin draggable scrollbar that fades out when idle, bound to a {@link ScrollController}. Place it beside a
 * `ScrollView` or `ListView` that uses the same controller; the scrollable
 * reports its metrics during layout/paint.
 */
final class Scrollbar : Widget
{
    /// Controller whose offset and metrics this bar mirrors and updates.
    ScrollController controller;
    /// Axis of the scrollbar (`vertical` or `horizontal`).
    Axis axis;
    /// Thickness of the bar in logical pixels.
    double thickness;
    /// Minimum thumb extent in logical pixels.
    double minThumbExtent;

    /// Creates a scrollbar for `controller`.
    this(ScrollController controller, Axis axis = Axis.vertical,
            double thickness = 10, double minThumbExtent = 24, string key = "")
    {
        assert(controller !is null, "dgui.controls: Scrollbar requires a controller");
        assert(thickness > 0, "dgui.controls: Scrollbar.thickness must be positive");
        assert(minThumbExtent > 0, "dgui.controls: Scrollbar.minThumbExtent must be positive");
        super(key);
        this.controller = controller;
        this.axis = axis;
        this.thickness = thickness;
        this.minThumbExtent = minThumbExtent;
    }

    /// Creates the scrollbar element.
    override Element createElement()
    {
        return new ScrollbarElement(this);
    }
}

private final class ScrollbarNode : LayoutNode
{
    private ScrollbarElement _owner;

    this(ScrollbarElement owner)
    {
        _owner = owner;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(Scrollbar) _owner.widget;
        if (w.axis == Axis.vertical)
        {
            const double height = constraints.maxHeight != double.infinity
                ? constraints.maxHeight : 200;
            return constraints.constrain(Size(w.thickness, height));
        }
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 200;
        return constraints.constrain(Size(width, w.thickness));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private struct ScrollbarMetrics
{
    double trackStart = 0;
    double trackExtent = 0;
    double thumbExtent = 0;
    double thumbStart = 0;
}

private final class ScrollbarElement : RenderElement
{
    private bool _dragging;
    private double _grabOffset = 0;
    private double _lastOffset = 0;
    // Animation time at which the bar starts to fade; shown at first.
    private double _activeUntil = 1;
    private Transition _visible;

    this(Scrollbar widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ScrollbarNode(this);
        return _layoutNode;
    }

    private ScrollbarMetrics geometry() const
    {
        auto w = cast(Scrollbar) widget;
        const bool vertical = w.axis == Axis.vertical;
        ScrollbarMetrics m;
        m.trackStart = vertical ? bounds.y : bounds.x;
        m.trackExtent = vertical ? bounds.height : bounds.width;
        const double content = w.controller.contentExtent;
        const double viewport = w.controller.viewportExtent;
        if (!(content > 0) || !(m.trackExtent > 0))
        {
            m.thumbExtent = 0;
            m.thumbStart = m.trackStart;
            return m;
        }
        double ratio = viewport > 0 && viewport < content ? viewport / content : 1;
        if (ratio > 1)
            ratio = 1;
        m.thumbExtent = m.trackExtent * ratio;
        if (m.thumbExtent < w.minThumbExtent)
            m.thumbExtent = w.minThumbExtent;
        if (m.thumbExtent > m.trackExtent)
            m.thumbExtent = m.trackExtent;
        const double range = m.trackExtent - m.thumbExtent;
        double fraction = w.controller.maxOffset > 0 ? w.controller.offset / w.controller.maxOffset
            : 0;
        if (fraction < 0)
            fraction = 0;
        if (fraction > 1)
            fraction = 1;
        m.thumbStart = m.trackStart + range * fraction;
        return m;
    }

    private void updateFromPointer(Vec2 position)
    {
        auto w = cast(Scrollbar) widget;
        if (!(w.controller.maxOffset > 0))
            return;
        const auto m = geometry();
        const double range = m.trackExtent - m.thumbExtent;
        if (range <= 0)
            return;
        const double pointer = w.axis == Axis.vertical ? position.y : position.x;
        double target = pointer - m.trackStart - _grabOffset;
        if (target < 0)
            target = 0;
        if (target > range)
            target = range;
        w.controller.offset = (target / range) * w.controller.maxOffset;
        requestPump();
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        requestPump();
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Scrollbar) widget;
        if (w.controller.maxOffset <= 0 || !bounds.contains(point))
            return CursorShape.arrow;
        return CursorShape.hand;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(Scrollbar) widget;
        if (!bounds.contains(ev.position) || ev.button != PointerButton.left
                || w.controller.maxOffset <= 0)
            return false;
        const auto m = geometry();
        const double pointer = w.axis == Axis.vertical ? ev.position.y : ev.position.x;
        if (pointer >= m.thumbStart && pointer <= m.thumbStart + m.thumbExtent)
            _grabOffset = pointer - m.thumbStart;
        else
        {
            _grabOffset = m.thumbExtent / 2;
            updateFromPointer(ev.position);
        }
        _dragging = true;
        requestPump();
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_dragging)
            return false;
        updateFromPointer(ev.position);
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        if (!_dragging)
            return false;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _dragging = false;
        requestPump();
        return true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto w = cast(Scrollbar) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        if (rect.width <= 0 || rect.height <= 0)
            return;
        const bool vertical = w.axis == Axis.vertical;
        const auto m = geometry();
        if (m.thumbExtent <= 0 || w.controller.maxOffset <= 0)
            return;
        const bool active = _dragging || hovered;
        if (active || w.controller.offset != _lastOffset)
            _activeUntil = runtime.clock + 1;
        _lastOffset = w.controller.offset;
        // With reduced motion there is no fading, so it stays visible.
        const bool show = runtime.reducedMotion || runtime.clock < _activeUntil;
        const double visible = runtime.transition(_visible, show ? 1 : 0, theme.motion);
        if (show && !runtime.reducedMotion)
            runtime.requestFrameAt(_activeUntil);
        if (!(visible > 0))
            return;
        // Widens from a thin line when the pointer is near.
        const double full = w.thickness - 2;
        const double thin = full * (0.6 + 0.4 * (_dragging ? 1 : hoverAmount));
        const Rect thumb = vertical ? Rect(rect.x + rect.width - thin - 1,
                m.thumbStart, thin, m.thumbExtent) : Rect(m.thumbStart,
                rect.y + rect.height - thin - 1, m.thumbExtent, thin);
        const Color color = colors.onSurfaceVariant.withAlpha(_dragging
                ? 0.9f : (hovered ? 0.75f : 0.5f));
        list.pushOpacity(visible);
        list.fillRoundedRect(thumb, thin / 2, Paint.solid(color));
        list.popOpacity();
    }
}

// ---------------------------------------------------------------------------
// ListView (fixed-extent virtualized list)
// ---------------------------------------------------------------------------

/**
 * Virtualized scrollable list that builds and mounts only visible rows plus one
 * overscan row on each side. Rows have a fixed `itemExtent`; `gap` separates
 * rows. Works vertically or horizontally and can share a
 * {@link ScrollController} with a {@link Scrollbar}.
 */
final class ListView : Widget
{
    /// Total number of logical items.
    int itemCount;
    /// Builds the widget for item `index` (called for visible items only).
    Widget delegate(int index) itemBuilder;
    /// Fixed main-axis extent of each row in logical pixels.
    double itemExtent;
    /// Scroll direction.
    Axis axis;
    /// Optional external scroll controller; null creates an internal one.
    ScrollController controller;
    /// Gap between rows in logical pixels.
    double gap;

    /// Creates a fixed-extent virtualized list.
    this(int itemCount, Widget delegate(int index) itemBuilder, double itemExtent = 40,
            Axis axis = Axis.vertical, ScrollController controller = null,
            double gap = 0, string key = "")
    {
        assert(itemCount >= 0, "dgui.controls: ListView.itemCount must be non-negative");
        assert(itemExtent > 0, "dgui.controls: ListView.itemExtent must be positive");
        assert(gap >= 0, "dgui.controls: ListView.gap must be non-negative");
        assert(itemCount == 0 || itemBuilder !is null,
                "dgui.controls: ListView requires an itemBuilder when itemCount > 0");
        super(key);
        this.itemCount = itemCount;
        this.itemBuilder = itemBuilder;
        this.itemExtent = itemExtent;
        this.axis = axis;
        this.controller = controller;
        this.gap = gap;
    }

    /// Creates the list element.
    override Element createElement()
    {
        return new ListViewElement(this);
    }
}

private struct ListMeasureResult
{
    LayoutNode[] rows;
    Size own;
    double stride;
    double maxOffset;
    double contentExtent;
    double viewportExtent;
}

private final class ListViewNode : LayoutNode
{
    private ListViewElement _owner;
    private Theme _theme;
    private ListMeasureResult _result;

    this(ListViewElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        _result = _owner.prepareRows(constraints, _theme);
        return _result.own;
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
        _owner.arrangeRows(rect, _result.rows, _result.stride);
    }
}

private final class ListViewElement : RenderElement
{
    private ScrollController _controller;
    private bool _ownsController;
    private size_t[] _indices;
    private Element[] _elements;
    private bool _widgetsDirty = true;
    private double _lastMaxOffset = 0;
    private double _lastContentExtent = 0;
    private double _lastViewportExtent = 0;
    private double _lastStride = 0;

    this(ListView widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    private ScrollController ensureController()
    {
        auto w = cast(ListView) widget;
        if (w.controller !is null)
        {
            if (_controller !is w.controller)
            {
                if (_ownsController && _controller !is null)
                    _controller.stopAnimation();
                _controller = w.controller;
                _ownsController = false;
            }
            return _controller;
        }
        if (_controller is null)
        {
            _controller = new ScrollController();
            _ownsController = true;
        }
        return _controller;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _widgetsDirty = true;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _widgetsDirty = true;
        requestPump();
    }

    override void unmount()
    {
        foreach (element; _elements)
            if (element !is null)
                element.unmount();
        _elements = null;
        _indices = null;
        if (_ownsController && _controller !is null)
            _controller.stopAnimation();
        _controller = null;
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _elements;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ListViewNode(this, runtime.theme);
        return _layoutNode;
    }

    package ListMeasureResult prepareRows(Constraints constraints, Theme theme)
    {
        cast(void) theme;
        auto w = cast(ListView) widget;
        auto controller = ensureController();
        const bool vertical = w.axis == Axis.vertical;
        const double maxMain = vertical ? constraints.maxHeight : constraints.maxWidth;
        const double maxCross = vertical ? constraints.maxWidth : constraints.maxHeight;
        const double minCross = vertical ? constraints.minWidth : constraints.minHeight;
        const double stride = w.itemExtent + w.gap;
        const double total = w.itemCount > 0
            ? cast(double) w.itemCount * w.itemExtent + cast(double)(w.itemCount - 1) * w.gap : 0;
        const double viewport = maxMain != double.infinity ? maxMain : (total > 0
                ? total : w.itemExtent);
        const double maxOffset = total > viewport ? total - viewport : 0;
        controller.maxOffset = maxOffset;
        controller.contentExtent = total;
        controller.viewportExtent = viewport;
        double offset = controller.offset;
        if (!(offset >= 0))
            offset = 0;
        if (offset > maxOffset)
            offset = maxOffset;
        controller.offset = offset;

        const double visibleStart = offset;
        const double visibleEnd = offset + viewport;
        size_t start = cast(size_t)(visibleStart / stride);
        if (start > cast(size_t) w.itemCount)
            start = cast(size_t) w.itemCount;
        if (start > 0)
            start--;
        size_t end = cast(size_t)(visibleEnd / stride) + 2;
        if (end > cast(size_t) w.itemCount)
            end = cast(size_t) w.itemCount;
        if (end < start)
            end = start;
        size_t[] desired = new size_t[](end - start);
        foreach (i; 0 .. end - start)
            desired[i] = start + i;

        bool same = desired.length == _indices.length;
        if (same)
        {
            foreach (i; 0 .. desired.length)
                if (desired[i] != _indices[i])
                {
                    same = false;
                    break;
                }
        }
        if (!same)
        {
            auto oldUsed = new bool[_indices.length];
            Element[] newElements;
            size_t[] newIndices;
            newElements.reserve(desired.length);
            newIndices.reserve(desired.length);
            foreach (index; desired)
            {
                bool found = false;
                foreach (j; 0 .. _indices.length)
                {
                    if (!oldUsed[j] && _indices[j] == index)
                    {
                        oldUsed[j] = true;
                        auto element = _elements[j];
                        if (_widgetsDirty)
                            element = runtime.reconcileChild(element,
                                    w.itemBuilder(cast(int) index), this);
                        newElements ~= element;
                        newIndices ~= index;
                        found = true;
                        break;
                    }
                }
                if (!found)
                {
                    auto element = runtime.mountChild(w.itemBuilder(cast(int) index), this);
                    newElements ~= element;
                    newIndices ~= index;
                }
            }
            foreach (j; 0 .. _elements.length)
            {
                if (!oldUsed[j] && _elements[j]!is null)
                    _elements[j].unmount();
            }
            _elements = newElements;
            _indices = newIndices;
            _widgetsDirty = false;
        }
        else if (_widgetsDirty)
        {
            foreach (i; 0 .. _elements.length)
            {
                _elements[i] = runtime.reconcileChild(_elements[i],
                        w.itemBuilder(cast(int) _indices[i]), this);
            }
            _widgetsDirty = false;
        }

        LayoutNode[] rowLayouts;
        double maxRowCross = 0;
        const bool crossBounded = maxCross != double.infinity;
        double tightCrossMin;
        double tightCrossMax;
        if (crossBounded)
        {
            tightCrossMin = maxCross;
            tightCrossMax = maxCross;
        }
        else
        {
            tightCrossMin = minCross;
            tightCrossMax = maxCross;
        }
        const Constraints rowConstraints = vertical ? Constraints(tightCrossMin,
                tightCrossMax, w.itemExtent, w.itemExtent) : Constraints(w.itemExtent,
                w.itemExtent, tightCrossMin, tightCrossMax);
        foreach (element; _elements)
        {
            auto node = element !is null ? element.buildLayout() : null;
            if (node is null)
                node = new layout.SizedBox(0, 0);
            const rowSize = node.measure(rowConstraints);
            const double cross = vertical ? rowSize.width : rowSize.height;
            if (cross > maxRowCross)
                maxRowCross = cross;
            rowLayouts ~= node;
        }
        const double ownCross = crossBounded ? maxCross : maxRowCross;
        const Size own = vertical ? constraints.constrain(Size(ownCross,
                viewport)) : constraints.constrain(Size(viewport, ownCross));
        _lastStride = stride;
        _lastMaxOffset = maxOffset;
        _lastContentExtent = total;
        _lastViewportExtent = viewport;
        return ListMeasureResult(rowLayouts, own, stride, maxOffset, total, viewport);
    }

    @trusted package void arrangeRows(Rect rect, LayoutNode[] rows, double stride)
    {
        cast(void) stride;
        auto w = cast(ListView) widget;
        const bool vertical = w.axis == Axis.vertical;
        const double offset = _controller !is null ? _controller.offset : 0;
        foreach (i, node; rows)
        {
            if (i >= _indices.length)
                break;
            const double mainPos = cast(double) _indices[i] * (w.itemExtent + w.gap) - offset;
            if (vertical)
                node.arrange(Rect(rect.x, rect.y + mainPos, rect.width, w.itemExtent));
            else
                node.arrange(Rect(rect.x + mainPos, rect.y, w.itemExtent, rect.height));
        }
    }

    override Element hitTest(Vec2 point)
    {
        if (_layoutNode is null || !bounds.contains(point))
            return null;
        foreach_reverse (element; _elements)
        {
            if (element !is null)
            {
                auto hit = element.hitTest(point);
                if (hit !is null)
                    return hit;
            }
        }
        return this;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_controller !is null)
        {
            _controller.maxOffset = _lastMaxOffset;
            _controller.contentExtent = _lastContentExtent;
            _controller.viewportExtent = _lastViewportExtent;
        }
        list.pushClipRect(bounds);
        foreach (element; _elements)
            if (element !is null)
                element.paint(list, theme);
        list.popClip();
    }

    private bool scrollBy(double delta)
    {
        if (_controller is null)
            ensureController();
        double next = _controller.offset + delta;
        if (next < 0)
            next = 0;
        if (next > _lastMaxOffset)
            next = _lastMaxOffset;
        if (next == _controller.offset)
            return false;
        _controller.offset = next;
        requestPump();
        return true;
    }

    override bool onWheel(WheelEvent ev)
    {
        auto w = cast(ListView) widget;
        const double delta = w.axis == Axis.vertical ? ev.delta.y : ev.delta.x;
        return scrollBy(delta);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        const double page = _lastViewportExtent * 0.9;
        switch (ev.key)
        {
        case Key.pageUp:
            scrollBy(-page);
            return true;
        case Key.pageDown:
            scrollBy(page);
            return true;
        case Key.up:
            scrollBy(-_lastStride);
            return true;
        case Key.down:
            scrollBy(_lastStride);
            return true;
        case Key.home:
            if (_controller !is null)
            {
                _controller.offset = 0;
                requestPump();
            }
            return true;
        case Key.end:
            if (_controller !is null)
            {
                _controller.offset = _lastMaxOffset;
                requestPump();
            }
            return true;
        default:
            return false;
        }
    }
}

// ---------------------------------------------------------------------------
// GridView (virtualized grid built on ListView rows)
// ---------------------------------------------------------------------------

/**
 * Virtualized grid with a fixed number of columns and fixed row height. Each
 * row is realized through {@link ListView}, so only visible rows mount.
 */
final class GridView : Component
{
    /// Total number of items.
    int itemCount;
    /// Builds the widget for item `index`; called for visible items only.
    Widget delegate(int index) itemBuilder;
    /// Number of columns; must be positive.
    int columns;
    /// Cell/row height in logical pixels.
    double cellHeight;
    /// Horizontal gap between cells.
    double columnGap;
    /// Vertical gap between rows.
    double rowGap;
    /// Optional external scroll controller.
    ScrollController controller;

    /// Creates a virtualized grid.
    this(int itemCount, Widget delegate(int index) itemBuilder, int columns = 2,
            double cellHeight = 120, double columnGap = 12, double rowGap = 12,
            ScrollController controller = null, string key = "")
    {
        assert(itemCount >= 0, "dgui.controls: GridView.itemCount must be non-negative");
        assert(columns > 0, "dgui.controls: GridView.columns must be positive");
        assert(cellHeight > 0, "dgui.controls: GridView.cellHeight must be positive");
        assert(itemCount == 0 || itemBuilder !is null,
                "dgui.controls: GridView requires an itemBuilder when itemCount > 0");
        super(key);
        this.itemCount = itemCount;
        this.itemBuilder = itemBuilder;
        this.columns = columns;
        this.cellHeight = cellHeight;
        this.columnGap = columnGap;
        this.rowGap = rowGap;
        this.controller = controller;
    }

    private Widget buildCell(int index)
    {
        if (index >= itemCount)
            return new SizedBox(0, 0);
        return itemBuilder(index);
    }

    override Widget build(BuildContext context)
    {
        cast(void) context;
        const int rowCount = itemCount <= 0 ? 0 : (itemCount + columns - 1) / columns;
        return new ListView(rowCount, (int row) {
            Widget[] cells;
            for (int c = 0; c < columns; c++)
                cells ~= new Expanded(buildCell(row * columns + c), 1);
            return new Row(cells, columnGap, layout.MainAxisAlignment.start,
                layout.CrossAxisAlignment.stretch, layout.MainAxisSize.max);
        }, cellHeight, Axis.vertical, controller, rowGap);
    }
}

// ---------------------------------------------------------------------------
// Table (header + virtualized body)
// ---------------------------------------------------------------------------

/// One table row: hover tint and a dividing line below its cells.
private final class TableRow : Widget
{
    Widget child;

    this(Widget child)
    {
        super("");
        this.child = child;
    }

    override Element createElement()
    {
        return new TableRowElement(this);
    }
}

private final class TableRowElement : SingleChildElement
{
    this(TableRow widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(TableRow) widget).child;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new layout.Padding(childLayout(), Insets(12, 0, 12, 0));
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const rect = bounds;
        paintHover(list, theme, rect, theme.radiusSmall);
        super.paint(list, theme);
        list.fillRect(Rect(rect.x, rect.y + rect.height - 1, rect.width, 1),
                Paint.solid(theme.colors.outline.withAlpha(0.5f)));
    }
}

/// Column title; sortable ones are clickable and show the direction.
private final class TableHeaderCell : Widget
{
    string title;
    bool numeric;
    bool sorted;
    bool ascending;
    void delegate() onTap;

    this(string title, bool numeric, bool sorted, bool ascending, void delegate() onTap)
    {
        super("");
        this.title = title;
        this.numeric = numeric;
        this.sorted = sorted;
        this.ascending = ascending;
        this.onTap = onTap;
    }

    override Element createElement()
    {
        return new TableHeaderElement(this);
    }
}

private final class TableHeaderNode : LayoutNode
{
    private TableHeaderElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(TableHeaderElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        shaped = shapeText(_theme.textStyle(TextRole.caption, FontWeight.semibold),
                (cast(TableHeaderCell) _owner.widget).title, double.infinity);
        const double width = constraints.maxWidth != double.infinity
            ? constraints.maxWidth : shaped.width + 20;
        const double height = constraints.maxHeight != double.infinity
            ? constraints.maxHeight : shaped.height + 8;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class TableHeaderElement : RenderElement
{
    this(TableHeaderCell widget)
    {
        super(widget);
    }

    private TableHeaderCell cell() const
    {
        return cast(TableHeaderCell) widget;
    }

    @property override bool canFocus() const
    {
        return cell.onTap !is null;
    }

    @property override SemanticRole semanticRole() const
    {
        return cell.onTap !is null ? SemanticRole.button : SemanticRole.heading;
    }

    @property override string semanticLabel() const
    {
        return cell.title;
    }

    @property override string semanticValue() const
    {
        return cell.sorted ? (cell.ascending ? "ascending" : "descending") : "";
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TableHeaderNode(this, runtime.theme);
        return _layoutNode;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        return canFocus && bounds.contains(point) ? CursorShape.hand : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!canFocus || ev.button != PointerButton.left)
            return false;
        cell.onTap();
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (!canFocus || ev.action != KeyAction.press || (ev.key != Key.enter && ev.key != Key
                .space))
            return false;
        cell.onTap();
        return true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(TableHeaderNode) _layoutNode;
        const colors = theme.colors;
        const rect = bounds;
        const Color color = cell.sorted || (hovered && canFocus)
            ? colors.onSurface : colors.onSurfaceVariant;
        const double textX = cell.numeric ? rect.x + rect.width - node.shaped.width : rect.x;
        list.drawText(node.shaped, Vec2(textX,
                rect.y + (rect.height - node.shaped.height) / 2), Paint.solid(color));
        if (cell.sorted)
            drawIcon(list, cell.ascending ? IconName.chevronUp : IconName.chevronDown,
                    Rect(cell.numeric ? textX - 18 : textX + node.shaped.width + 4,
                        rect.y + (rect.height - 14) / 2, 14, 14), color);
        paintFocusRing(list, theme, Rect(rect.x, rect.y + 4, rect.width,
                rect.height - 8), theme.radiusSmall);
    }
}

/**
 * Data table with a fixed header row and a virtualized body of cells. Place
 * the table inside a bounded-height parent (for example `Expanded` or a
 * `SizedBox` wrapper) so the body can scroll.
 */
final class Table : Component
{
    /// Column header labels; also determines the column count.
    string[] headers;
    /// Optional flex factor per column (missing/zero entries default to 1).
    double[] columnFlex;
    /// Number of data rows.
    int rowCount;
    /// Builds the cell at `(row, column)`.
    Widget delegate(int row, int col) cellBuilder;
    /// Height of each data row in logical pixels.
    double rowHeight;
    /// Height of the header row in logical pixels.
    double headerHeight;
    /// Gap between columns.
    double cellGap;
    /// Optional external scroll controller for the body.
    ScrollController controller;
    /// Columns whose title and cells are aligned to the right, for numbers.
    bool[] numericColumns;
    /// Column the rows are sorted by, or -1. The caller sorts the data.
    int sortColumn = -1;
    /// Whether `sortColumn` runs from small to large.
    bool sortAscending = true;
    /// Makes the titles clickable; called with the requested order.
    void delegate(int column, bool ascending) onSort;

    /// Creates a table.
    this(string[] headers, int rowCount, Widget delegate(int row,
            int col) cellBuilder, double[] columnFlex = null, double rowHeight = 36, double headerHeight = 40,
            double cellGap = 8, ScrollController controller = null, string key = "")
    {
        assert(headers.length > 0, "dgui.controls: Table requires at least one column");
        assert(rowCount >= 0, "dgui.controls: Table.rowCount must be non-negative");
        assert(rowHeight > 0 && headerHeight > 0,
                "dgui.controls: Table row heights must be positive");
        assert(rowCount == 0 || cellBuilder !is null,
                "dgui.controls: Table requires a cellBuilder when rowCount > 0");
        super(key);
        this.headers = headers.dup;
        this.columnFlex = columnFlex.dup;
        this.rowCount = rowCount;
        this.cellBuilder = cellBuilder;
        this.rowHeight = rowHeight;
        this.headerHeight = headerHeight;
        this.cellGap = cellGap;
        this.controller = controller;
    }

    private double flexFor(int col) const
    {
        return col < columnFlex.length && columnFlex[col] > 0 ? columnFlex[col] : 1;
    }

    private bool isNumeric(int col) const
    {
        return col < numericColumns.length && numericColumns[col];
    }

    private Widget cellWidget(int row, int col)
    {
        auto cell = cellBuilder(row, col);
        return isNumeric(col) ? new Align(cell, Alignment.centerRight) : cell;
    }

    private Widget headerCell(int col)
    {
        const bool sorted = col == sortColumn;
        const bool next = !sorted || !sortAscending;
        void delegate() tap;
        if (onSort !is null)
            tap = () { onSort(col, next); };
        return new TableHeaderCell(headers[col], isNumeric(col), sorted, sortAscending, tap);
    }

    private Widget rowOf(Widget delegate(int col) cell)
    {
        Widget[] cells;
        foreach (c; 0 .. cast(int) headers.length)
            cells ~= new Expanded(cell(c), flexFor(c));
        return new TableRow(new Row(cells, cellGap, MainAxisAlignment.start,
                CrossAxisAlignment.center, MainAxisSize.max));
    }

    override Widget build(BuildContext context)
    {
        cast(void) context;
        Widget header = new SizedBox(rowOf((int col) => headerCell(col)), 0, headerHeight);
        Widget body = new ListView(rowCount, (int row) => rowOf((int col) => cellWidget(row,
                col)), rowHeight, Axis.vertical, controller);
        return new Column([header, new Expanded(body)], 0, layout.MainAxisAlignment.start,
                layout.CrossAxisAlignment.stretch, layout.MainAxisSize.max);
    }
}

// ---------------------------------------------------------------------------
// SplitPane
// ---------------------------------------------------------------------------

/// Resizable two-pane split view with a draggable handle.
final class SplitPane : Widget
{
    /// First (left/top) child.
    Widget first;
    /// Second (right/bottom) child.
    Widget second;
    /// Split direction: `horizontal` places panes side by side.
    Axis axis;
    /// Controlled split ratio of the first pane in `[0, 1]`.
    double split;
    /// Minimum extent of the first pane in logical pixels.
    double minFirst;
    /// Minimum extent of the second pane in logical pixels.
    double minSecond;
    /// Thickness of the draggable divider handle.
    double handleThickness;
    /// Called with the proposed new ratio when dragged or adjusted by keys.
    void delegate(double) onSplitChanged;

    /// Creates a split pane.
    this(Widget first, Widget second, Axis axis = Axis.horizontal, double split = 0.5,
            double minFirst = 80, double minSecond = 80, double handleThickness = 6,
            void delegate(double) onSplitChanged = null, string key = "")
    {
        assert(first !is null && second !is null, "dgui.controls: SplitPane requires both children");
        assert(split >= 0 && split <= 1, "dgui.controls: SplitPane.split must be in [0, 1]");
        assert(minFirst >= 0 && minSecond >= 0,
                "dgui.controls: SplitPane minimum extents must be non-negative");
        assert(handleThickness > 0, "dgui.controls: SplitPane.handleThickness must be positive");
        super(key);
        this.first = first;
        this.second = second;
        this.axis = axis;
        this.split = split;
        this.minFirst = minFirst;
        this.minSecond = minSecond;
        this.handleThickness = handleThickness;
        this.onSplitChanged = onSplitChanged;
    }

    /// Creates the split pane element.
    override Element createElement()
    {
        return new SplitPaneElement(this);
    }
}

private final class SplitPaneNode : LayoutNode
{
    private SplitPaneElement _owner;
    private LayoutNode _firstNode;
    private LayoutNode _secondNode;
    private Rect _firstRect;
    private Rect _secondRect;

    this(SplitPaneElement owner, LayoutNode firstNode, LayoutNode secondNode)
    {
        _owner = owner;
        _firstNode = firstNode;
        _secondNode = secondNode;
    }

    private void computeSplit(double mainExtent, double ratio,
            out double firstExtent, out double secondExtent)
    {
        auto w = cast(SplitPane) _owner.widget;
        double usable = mainExtent - w.handleThickness;
        if (usable < 0)
            usable = 0;
        double minFirst = w.minFirst;
        double minSecond = w.minSecond;
        if (minFirst + minSecond > usable)
        {
            const double factor = minFirst + minSecond > 0 ? usable / (minFirst + minSecond) : 0;
            minFirst *= factor;
            minSecond *= factor;
        }
        double first = ratio * usable;
        if (first < minFirst)
            first = minFirst;
        if (first > usable - minSecond)
            first = usable - minSecond;
        if (first < 0)
            first = 0;
        firstExtent = first;
        secondExtent = usable - first;
    }

    @trusted override Size measure(Constraints constraints)
    {
        auto w = cast(SplitPane) _owner.widget;
        const bool horizontal = w.axis == Axis.horizontal;
        const double maxMain = horizontal ? constraints.maxWidth : constraints.maxHeight;
        const double maxCross = horizontal ? constraints.maxHeight : constraints.maxWidth;
        const double mainExtent = maxMain != double.infinity ? maxMain : 400;
        double firstExtent, secondExtent;
        computeSplit(mainExtent, w.split, firstExtent, secondExtent);
        if (horizontal)
        {
            const firstSize = _firstNode.measure(Constraints(firstExtent,
                    firstExtent, constraints.minHeight, maxCross));
            const secondSize = _secondNode.measure(Constraints(secondExtent,
                    secondExtent, constraints.minHeight, maxCross));
            const double height = maxCross != double.infinity ? maxCross
                : (firstSize.height > secondSize.height ? firstSize.height : secondSize.height);
            return constraints.constrain(Size(mainExtent, height));
        }
        const firstSize = _firstNode.measure(Constraints(constraints.minWidth,
                maxCross, firstExtent, firstExtent));
        const secondSize = _secondNode.measure(Constraints(constraints.minWidth,
                maxCross, secondExtent, secondExtent));
        const double width = maxCross != double.infinity ? maxCross
            : (firstSize.width > secondSize.width ? firstSize.width : secondSize.width);
        return constraints.constrain(Size(width, mainExtent));
    }

    @trusted override void arrange(Rect rect)
    {
        setBounds(rect);
        auto w = cast(SplitPane) _owner.widget;
        const bool horizontal = w.axis == Axis.horizontal;
        const double mainExtent = horizontal ? rect.width : rect.height;
        double firstExtent, secondExtent;
        computeSplit(mainExtent, _owner.currentRatio(), firstExtent, secondExtent);
        if (horizontal)
        {
            _firstRect = Rect(rect.x, rect.y, firstExtent, rect.height);
            _secondRect = Rect(rect.x + firstExtent + w.handleThickness, rect.y,
                    secondExtent, rect.height);
        }
        else
        {
            _firstRect = Rect(rect.x, rect.y, rect.width, firstExtent);
            _secondRect = Rect(rect.x, rect.y + firstExtent + w.handleThickness,
                    rect.width, secondExtent);
        }
        _firstNode.arrange(_firstRect);
        _secondNode.arrange(_secondRect);
        _owner._handleRect = horizontal ? Rect(rect.x + firstExtent, rect.y,
                w.handleThickness, rect.height) : Rect(rect.x,
                rect.y + firstExtent, rect.width, w.handleThickness);
        _owner._usableMain = mainExtent - w.handleThickness;
        _owner._paneOrigin = horizontal ? rect.x : rect.y;
    }
}

private final class SplitPaneElement : RenderElement
{
    private Element _first;
    private Element _second;
    private double _ratio = 0.5;
    private bool _dragging;
    private bool _overHandle;
    private Transition _grip;
    private SplitPaneNode _splitNode;
    package(dgui) Rect _handleRect = Rect(0, 0, 0, 0);
    package(dgui) double _usableMain = 0;
    package(dgui) double _paneOrigin = 0;

    this(SplitPane widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    package(dgui) double currentRatio()
    {
        return _ratio;
    }

    private void syncRatio()
    {
        const w = cast(SplitPane) widget;
        if (!_dragging)
            _ratio = w.split < 0 ? 0 : (w.split > 1 ? 1 : w.split);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        syncRatio();
        auto w = cast(SplitPane) widget;
        _first = runtime.mountChild(w.first, this);
        _second = runtime.mountChild(w.second, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        auto w = cast(SplitPane) widget;
        _first = runtime.reconcileChild(_first, w.first, this);
        _second = runtime.reconcileChild(_second, w.second, this);
        syncRatio();
    }

    override void unmount()
    {
        if (_first !is null)
        {
            _first.unmount();
            _first = null;
        }
        if (_second !is null)
        {
            _second.unmount();
            _second = null;
        }
        super.unmount();
    }

    override Element[] directChildren()
    {
        Element[] children;
        if (_first !is null)
            children ~= _first;
        if (_second !is null)
            children ~= _second;
        return children;
    }

    override LayoutNode buildLayout()
    {
        auto firstNode = _first !is null ? _first.buildLayout() : null;
        auto secondNode = _second !is null ? _second.buildLayout() : null;
        if (firstNode is null)
            firstNode = new layout.SizedBox(0, 0);
        if (secondNode is null)
            secondNode = new layout.SizedBox(0, 0);
        _splitNode = new SplitPaneNode(this, firstNode, secondNode);
        _layoutNode = _splitNode;
        return _layoutNode;
    }

    override Element hitTest(Vec2 point)
    {
        if (_layoutNode is null || !bounds.contains(point))
            return null;
        if (_handleRect.contains(point))
            return this;
        if (_second !is null)
        {
            auto hit = _second.hitTest(point);
            if (hit !is null)
                return hit;
        }
        if (_first !is null)
        {
            auto hit = _first.hitTest(point);
            if (hit !is null)
                return hit;
        }
        return this;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        if (!_handleRect.contains(point))
            return CursorShape.arrow;
        const w = cast(SplitPane) widget;
        return w.axis == Axis.horizontal ? CursorShape.resizeHorizontal : CursorShape
            .resizeVertical;
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        _overHandle = false;
    }

    override bool onHoverMoved(Vec2 point)
    {
        const bool over = _handleRect.contains(point);
        const bool changed = over != _overHandle;
        _overHandle = over;
        return changed;
    }

    private void updateFromPointer(Vec2 position)
    {
        auto w = cast(SplitPane) widget;
        if (!(_usableMain > 0))
            return;
        const bool horizontal = w.axis == Axis.horizontal;
        const double pointer = horizontal ? position.x : position.y;
        const double target = pointer - _paneOrigin - w.handleThickness / 2;
        double ratio = target / _usableMain;
        if (ratio < 0)
            ratio = 0;
        if (ratio > 1)
            ratio = 1;
        _ratio = ratio;
        if (w.onSplitChanged !is null)
            w.onSplitChanged(ratio);
        requestPump();
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!_handleRect.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        _dragging = true;
        requestPump();
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_dragging)
            return false;
        updateFromPointer(ev.position);
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        if (!_dragging)
            return false;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(SplitPane) widget;
        const double step = 0.03;
        double next = _ratio;
        switch (ev.key)
        {
        case Key.left:
        case Key.up:
            next -= step;
            break;
        case Key.right:
        case Key.down:
            next += step;
            break;
        case Key.home:
            next = 0;
            break;
        case Key.end:
            next = 1;
            break;
        default:
            return false;
        }
        if (next < 0)
            next = 0;
        if (next > 1)
            next = 1;
        _ratio = next;
        if (w.onSplitChanged !is null)
            w.onSplitChanged(next);
        requestPump();
        return true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_first !is null)
            _first.paint(list, theme);
        if (_second !is null)
            _second.paint(list, theme);
        if (_handleRect.width <= 0 || _handleRect.height <= 0)
            return;
        const colors = theme.colors;
        const double active = _dragging ? 1 : runtime.transition(_grip,
                _overHandle ? 1 : 0, theme.motionFast);
        const Color color = colors.outline.mix(colors.primary, active);
        const Rect rect = _handleRect;
        const bool horizontal = rect.width <= rect.height;
        const double cx = rect.x + rect.width / 2;
        const double cy = rect.y + rect.height / 2;
        // A line along the whole edge with a grip in the middle.
        const line = horizontal ? Rect(cx - 0.5, rect.y, 1, rect.height) : Rect(rect.x,
                cy - 0.5, rect.width, 1);
        const grip = horizontal ? Rect(cx - 2.5, cy - 18, 5, 36) : Rect(cx - 18, cy - 2.5, 36, 5);
        list.fillRect(line, Paint.solid(color));
        list.fillRoundedRect(grip, 2.5,
                Paint.solid(colors.onSurfaceVariant.mix(colors.primary, active)));
        paintFocusRing(list, theme, grip, 2.5);
    }
}

// ---------------------------------------------------------------------------
// TabBar & PageView
// ---------------------------------------------------------------------------

/// Visual variants for {@link TabBar}.
enum TabStyle
{
    /// Text tabs with a sliding line below the selected one.
    underline,
    /// Tabs share a rounded track; the selected one is raised.
    segmented,
}

/// Horizontal tab strip with a sliding selection and keyboard navigation.
final class TabBar : Widget
{
    /// Tab labels.
    string[] tabs;
    /// Index of the selected tab.
    int selectedIndex;
    /// Called with the proposed new index when the user selects a tab.
    void delegate(int) onSelected;
    /// Visual style variant.
    TabStyle style;

    /// Creates a tab bar.
    this(string[] tabs, int selectedIndex = 0, void delegate(int) onSelected = null,
            string key = "", TabStyle style = TabStyle.underline)
    {
        super(key);
        this.tabs = tabs.dup;
        this.selectedIndex = selectedIndex;
        this.onSelected = onSelected;
        this.style = style;
    }

    /// Creates the tab bar element.
    override Element createElement()
    {
        return new TabBarElement(this);
    }
}

private final class TabBarNode : LayoutNode
{
    private TabBarElement _owner;
    private Theme _theme;
    ShapedText[] shaped;
    double[] naturalWidths;
    Rect[] tabRects;

    this(TabBarElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(TabBar) _owner.widget;
        shaped = new ShapedText[w.tabs.length];
        naturalWidths = new double[w.tabs.length];
        double total = 0;
        double labelHeight = 0;
        foreach (i, title; w.tabs)
        {
            shaped[i] = shapeText(_theme.textStyle(TextRole.label,
                    FontWeight.medium), title, double.infinity);
            naturalWidths[i] = shaped[i].width + 32;
            total += naturalWidths[i];
            if (shaped[i].height > labelHeight)
                labelHeight = shaped[i].height;
        }
        const double height = labelHeight + 20 > _theme.controlHeight
            ? labelHeight + 20 : _theme.controlHeight;
        const bool fill = w.style == TabStyle.underline && constraints.maxWidth != double.infinity;
        return constraints.constrain(Size(fill ? constraints.maxWidth : total, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
        const w = cast(TabBar) _owner.widget;
        tabRects = new Rect[w.tabs.length];
        if (w.tabs.length == 0)
            return;
        double total = 0;
        foreach (width; naturalWidths)
            total += width;
        double x = rect.x;
        if (total <= rect.width)
        {
            foreach (i; 0 .. w.tabs.length)
            {
                tabRects[i] = Rect(x, rect.y, naturalWidths[i], rect.height);
                x += naturalWidths[i];
            }
        }
        else
        {
            const double each = rect.width / w.tabs.length;
            foreach (i; 0 .. w.tabs.length)
                tabRects[i] = Rect(rect.x + i * each, rect.y, each, rect.height);
        }
    }
}

private final class TabBarElement : RenderElement
{
    private int _hoverIndex = -1;
    private Transition _position;

    this(TabBar widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(TabBar) widget).onSelected !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TabBarNode(this, runtime.theme);
        return _layoutNode;
    }

    private int indexAt(Vec2 point)
    {
        auto node = cast(TabBarNode) _layoutNode;
        if (node is null)
            return -1;
        foreach (i, r; node.tabRects)
            if (r.contains(point))
                return cast(int) i;
        return -1;
    }

    override void onHoverChanged(bool hovered)
    {
        if (!hovered)
            _hoverIndex = -1;
    }

    override bool onHoverMoved(Vec2 point)
    {
        const int index = indexAt(point);
        const bool changed = index != _hoverIndex;
        _hoverIndex = index;
        return changed;
    }

    /// Rectangle of the selection, between two tabs while it slides.
    private Rect selectionRect(Rect[] tabs, int selected)
    {
        const double position = runtime.transition(_position, selected, runtime.theme.motion);
        size_t from = cast(size_t) position;
        if (from + 1 > tabs.length)
            from = selected;
        const size_t to = from + 1 < tabs.length ? from + 1 : from;
        const double t = position - from;
        const a = tabs[from];
        const b = tabs[to];
        return Rect(lerp(a.x, b.x, t), a.y, lerp(a.width, b.width, t), a.height);
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(TabBar) widget;
        return w.onSelected !is null && bounds.contains(point) ? CursorShape.hand
            : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(TabBar) widget;
        if (w.onSelected is null || ev.button != PointerButton.left
                || !bounds.contains(ev.position))
            return false;
        const index = indexAt(ev.position);
        if (index < 0)
            return false;
        if (index != w.selectedIndex)
            w.onSelected(index);
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    private void selectRelative(int delta)
    {
        auto w = cast(TabBar) widget;
        if (w.tabs.length == 0 || w.onSelected is null)
            return;
        int current = w.selectedIndex;
        if (current < 0)
            current = 0;
        if (current >= cast(int) w.tabs.length)
            current = cast(int) w.tabs.length - 1;
        int next = current + delta;
        if (next < 0)
            next = 0;
        if (next >= cast(int) w.tabs.length)
            next = cast(int) w.tabs.length - 1;
        if (next != w.selectedIndex)
            w.onSelected(next);
        requestPump();
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(TabBar) widget;
        switch (ev.key)
        {
        case Key.left:
            selectRelative(-1);
            return true;
        case Key.right:
            selectRelative(1);
            return true;
        case Key.home:
            if (w.tabs.length > 0 && w.onSelected !is null
                    && w.selectedIndex != 0)
                w.onSelected(0);
            return true;
        case Key.end:
            if (w.tabs.length > 0 && w.onSelected !is null
                    && w.selectedIndex != cast(int) w.tabs.length - 1)
                w.onSelected(cast(int) w.tabs.length - 1);
            return true;
        case Key.enter:
        case Key.space:
            return true;
        default:
            return false;
        }
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.enter || ev.key == Key.space;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(TabBarNode) _layoutNode;
        if (node is null || node.tabRects.length == 0)
            return;
        auto w = cast(TabBar) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const bool segmented = w.style == TabStyle.segmented;
        const bool valid = w.selectedIndex >= 0 && w.selectedIndex < cast(int) w.tabs.length;
        const selection = valid ? selectionRect(node.tabRects, w.selectedIndex) : Rect.init;
        if (segmented)
        {
            list.fillRoundedRect(rect, theme.radius, Paint.solid(colors.surfaceVariant));
            if (valid)
            {
                const raised = Rect(selection.x + 3, selection.y + 3,
                        selection.width - 6, selection.height - 6);
                const shadow = theme.shadow(Elevation.low);
                const double radius = theme.radius > 3 ? theme.radius - 3 : theme.radius;
                list.drawShadow(raised, radius, shadow.blur, shadow.offsetY, shadow.color);
                list.fillRoundedRect(raised, radius,
                        Paint.solid(colors.surface.mix(colors.onSurface, colors.isDark ? 0.16 : 0)));
            }
        }
        else
            list.fillRect(Rect(rect.x, rect.y + rect.height - 1, rect.width, 1),
                    Paint.solid(colors.outline.withAlpha(0.6f)));
        foreach (i, tabRect; node.tabRects)
        {
            const bool selected = cast(int) i == w.selectedIndex;
            const bool lit = selected || (cast(int) i == _hoverIndex && w.onSelected !is null);
            if (!node.shaped[i].empty)
                list.drawText(node.shaped[i],
                        Vec2(tabRect.x + (tabRect.width - node.shaped[i].width) / 2,
                            tabRect.y + (tabRect.height - node.shaped[i].height) / 2),
                        Paint.solid(lit ? colors.onSurface : colors.onSurfaceVariant));
            if (selected)
                paintFocusRing(list, theme, Rect(tabRect.x + 4, tabRect.y + 6,
                        tabRect.width - 8, tabRect.height - 12), theme.radiusSmall);
        }
        if (!segmented && valid)
            list.fillRoundedRect(Rect(selection.x + 12,
                    selection.y + selection.height - 3, selection.width - 24, 3),
                    1.5, Paint.solid(colors.primary));
    }
}

/**
 * Swipeable page container showing one child page at a time. Controlled by
 * `index`; clicking the page focuses it and horizontal drag, wheel, or arrow
 * keys request a page change through `onPageChanged`.
 */
final class PageView : Widget
{
    /// Pages in order.
    Widget[] children;
    /// Currently visible page index.
    int index;
    /// Navigation axis; `horizontal` pages left/right.
    Axis axis;
    /// Called with the proposed new page index.
    void delegate(int) onPageChanged;

    /// Creates a page view.
    this(Widget[] children, int index = 0, Axis axis = Axis.horizontal,
            void delegate(int) onPageChanged = null, string key = "")
    {
        super(key);
        this.children = children.dup;
        this.index = index;
        this.axis = axis;
        this.onPageChanged = onPageChanged;
    }

    /// Creates the page view element.
    override Element createElement()
    {
        return new PageViewElement(this);
    }
}

private final class PageViewNode : LayoutNode
{
    private PageViewElement _owner;
    private LayoutNode[] _pages;
    private Rect _viewport;

    this(PageViewElement owner, LayoutNode[] pages)
    {
        _owner = owner;
        _pages = pages;
    }

    @trusted override Size measure(Constraints constraints)
    {
        double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 400;
        double height = constraints.maxHeight != double.infinity ? constraints.maxHeight : 240;
        if (constraints.maxWidth == double.infinity && _pages.length > 0)
        {
            const natural = _pages[0].measure(Constraints.loose(Size(width, height)));
            width = natural.width;
            if (constraints.maxHeight == double.infinity)
                height = natural.height;
        }
        const Size own = constraints.constrain(Size(width, height));
        const Constraints pageConstraints = Constraints.tight(own);
        foreach (page; _pages)
            page.measure(pageConstraints);
        return own;
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
        _viewport = rect;
        auto w = cast(PageView) _owner.widget;
        const double current = _owner.visualPage();
        foreach (i, page; _pages)
        {
            const double delta = cast(double) i - current;
            if (w.axis == Axis.horizontal)
                page.arrange(Rect(rect.x + delta * rect.width, rect.y, rect.width, rect.height));
            else
                page.arrange(Rect(rect.x, rect.y + delta * rect.height, rect.width, rect.height));
        }
    }
}

private final class PageViewElement : RenderElement
{
    private Element[] _pages;
    private bool _dragging;
    private Vec2 _dragStart = Vec2(0, 0);
    private Vec2 _dragCurrent = Vec2(0, 0);
    private AnimationController _transition;
    private double _fromPage = 0;
    private double _toPage = 0;
    private int _shownIndex = 0;

    this(PageView widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        auto w = cast(PageView) widget;
        _pages = runtime.reconcileChildren(null, w.children, this);
        _shownIndex = currentIndex();
        _fromPage = _shownIndex;
        _toPage = _shownIndex;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        auto w = cast(PageView) widget;
        _pages = runtime.reconcileChildren(_pages, w.children, this);
        const int next = currentIndex();
        if (next != _shownIndex)
        {
            if (_transition !is null)
                _transition.stop();
            _fromPage = _shownIndex;
            _toPage = next;
            _shownIndex = next;
            _transition = new AnimationController(0.22, Easing.easeOutCubic);
            runtime.animateOnce(_transition);
            _transition.forward();
        }
    }

    @trusted private double visualPage()
    {
        if (_transition is null)
            return _toPage;
        return _fromPage + (_toPage - _fromPage) * _transition.value.value;
    }

    override void unmount()
    {
        if (_transition !is null)
        {
            _transition.stop();
            _transition = null;
        }
        if (_pages !is null)
        {
            foreach (page; _pages)
                if (page !is null)
                    page.unmount();
            _pages = null;
        }
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _pages;
    }

    override LayoutNode buildLayout()
    {
        LayoutNode[] nodes;
        foreach (page; _pages)
        {
            auto node = page !is null ? page.buildLayout() : null;
            nodes ~= node !is null ? node : new layout.SizedBox(0, 0);
        }
        _layoutNode = new PageViewNode(this, nodes);
        return _layoutNode;
    }

    private int pageCount()
    {
        return cast(int)(cast(PageView) widget).children.length;
    }

    private int currentIndex()
    {
        auto w = cast(PageView) widget;
        if (w.children.length == 0)
            return 0;
        if (w.index < 0)
            return 0;
        if (w.index >= cast(int) w.children.length)
            return cast(int) w.children.length - 1;
        return w.index;
    }

    override Element hitTest(Vec2 point)
    {
        if (_layoutNode is null || !bounds.contains(point))
            return null;
        const int current = currentIndex();
        if (current < _pages.length && _pages[current]!is null)
        {
            auto hit = _pages[current].hitTest(point);
            if (hit !is null)
                return hit;
        }
        return this;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        return bounds.contains(point) ? CursorShape.arrow : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        _dragging = true;
        _dragStart = ev.position;
        _dragCurrent = ev.position;
        requestPump();
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_dragging)
            return false;
        _dragCurrent = ev.position;
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        if (!_dragging)
            return false;
        _dragging = false;
        auto w = cast(PageView) widget;
        const double delta = w.axis == Axis.horizontal
            ? _dragCurrent.x - _dragStart.x : _dragCurrent.y - _dragStart.y;
        const double extent = w.axis == Axis.horizontal ? bounds.width : bounds.height;
        const double threshold = extent > 0 ? (extent * 0.15 > 24 ? extent * 0.15 : 24) : 24;
        if (delta < -threshold)
            requestPage(currentIndex() + 1);
        else if (delta > threshold)
            requestPage(currentIndex() - 1);
        requestPump();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _dragging = false;
        requestPump();
        return true;
    }

    private bool requestPage(int next)
    {
        auto w = cast(PageView) widget;
        if (w.children.length == 0 || w.onPageChanged is null)
            return false;
        if (next < 0)
            next = 0;
        if (next >= cast(int) w.children.length)
            next = cast(int) w.children.length - 1;
        if (next == currentIndex())
            return false;
        w.onPageChanged(next);
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(PageView) widget;
        switch (ev.key)
        {
        case Key.left:
        case Key.pageUp:
            requestPage(currentIndex() - 1);
            return true;
        case Key.right:
        case Key.pageDown:
            requestPage(currentIndex() + 1);
            return true;
        case Key.home:
            requestPage(0);
            return true;
        case Key.end:
            requestPage(cast(int) w.children.length - 1);
            return true;
        default:
            return false;
        }
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_pages is null || _pages.length == 0)
            return;
        const Rect rect = bounds;
        list.pushClipRect(rect);
        auto node = cast(PageViewNode) _layoutNode;
        const Rect viewport = node !is null ? node._viewport : rect;
        list.pushClipRect(viewport);
        foreach (page; _pages)
            if (page !is null)
                page.paint(list, theme);
        list.popClip();
        list.popClip();
        list.pushClipRect(rect);
        if (_dragging)
        {
            const auto w = cast(PageView) widget;
            const double raw = w.axis == Axis.horizontal
                ? _dragCurrent.x - _dragStart.x : _dragCurrent.y - _dragStart.y;
            const double extent = w.axis == Axis.horizontal ? viewport.width : viewport.height;
            if (extent > 0)
            {
                double fraction = raw / extent;
                if (fraction < -1)
                    fraction = -1;
                if (fraction > 1)
                    fraction = 1;
                const double len = extent * 0.25;
                const double center = (w.axis == Axis.horizontal
                        ? viewport.x + viewport.width / 2 : viewport.y + viewport.height / 2)
                    + fraction * extent * 0.25;
                const Color color = theme.colors.primary.withAlpha(0.55f);
                if (w.axis == Axis.horizontal)
                    list.fillRoundedRect(Rect(center - len / 2,
                            viewport.y + viewport.height - 8, len, 4), 2, Paint.solid(color));
                else
                    list.fillRoundedRect(Rect(viewport.x + viewport.width - 8,
                            center - len / 2, 4, len), 2, Paint.solid(color));
            }
        }
        list.popClip();
    }
}

// ---------------------------------------------------------------------------
// Shortcut
// ---------------------------------------------------------------------------

/**
 * Declarative global keyboard shortcut. Mounting registers with the runtime
 * and unmounting unregisters; key and modifiers changes re-register.
 */
final class Shortcut : Widget
{
    /// Key that triggers the shortcut.
    Key shortcutKey;
    /// Exact modifier state required for the shortcut.
    Modifiers modifiers;
    /// Action invoked on key press/repeat.
    void delegate() onPressed;

    /// Creates a shortcut.
    this(Key shortcutKey, Modifiers modifiers, void delegate() onPressed, string key = "")
    {
        assert(onPressed !is null, "dgui.controls: Shortcut requires an action");
        super(key);
        this.shortcutKey = shortcutKey;
        this.modifiers = modifiers;
        this.onPressed = onPressed;
    }

    /// Creates the shortcut element.
    override Element createElement()
    {
        return new ShortcutElement(this);
    }
}

private final class ShortcutElement : Element
{
    private int _token = -1;

    this(Shortcut widget)
    {
        super(widget);
    }

    private void register()
    {
        auto w = cast(Shortcut) widget;
        _token = runtime.registerShortcut(w.shortcutKey, w.modifiers, () {
            auto current = cast(Shortcut) widget;
            if (current.onPressed !is null)
                current.onPressed();
        });
    }

    private void unregister()
    {
        if (_token >= 0 && runtime !is null)
            runtime.unregisterShortcut(_token);
        _token = -1;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        register();
    }

    override void update(Widget newWidget)
    {
        const auto oldShortcut = cast(Shortcut) widget;
        const auto nextShortcut = cast(Shortcut) newWidget;
        const bool changed = oldShortcut.shortcutKey != nextShortcut.shortcutKey
            || oldShortcut.modifiers != nextShortcut.modifiers;
        super.update(newWidget);
        if (changed)
        {
            unregister();
            register();
        }
    }

    override void unmount()
    {
        unregister();
        super.unmount();
    }
}

// ---------------------------------------------------------------------------
// Form validation
// ---------------------------------------------------------------------------

/// Returns `message` when `value` is empty or whitespace-only.
string validateRequired(string value, string message = "This field is required")
{
    foreach (c; value)
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r')
            return "";
    return message;
}

/// Returns `message` unless `value` (when non-empty) looks like an email address.
string validateEmail(string value, string message = "Enter a valid email address")
{
    if (value.length == 0)
        return "";
    const at = value.indexOf("@");
    if (at <= 0 || at + 1 >= value.length)
        return message;
    const dot = value.indexOf(".", at + 1);
    if (dot <= at + 1 || dot + 1 >= value.length)
        return message;
    return "";
}

/// Returns `message` when `value` has fewer than `minLength` code points.
string validateMinLength(string value, int minLength, string message = "")
{
    size_t count = 0;
    size_t i = 0;
    while (i < value.length)
    {
        i++;
        while (i < value.length && (cast(ubyte) value[i] & 0xC0) == 0x80)
            i++;
        count++;
    }
    if (count >= cast(size_t) minLength)
        return "";
    return message.length > 0 ? message : format("Must be at least %d characters", minLength);
}

/**
 * Collects named validators for a form, validates them together, and exposes
 * the latest error message per field.
 */
final class FormController
{
    private string delegate()[string] _validators;
    private string[string] _errors;

    /// Registers or replaces the validator for `field`.
    void register(string field, string delegate() validator)
    {
        assert(field.length > 0, "dgui.controls: FormController field name must not be empty");
        assert(validator !is null, "dgui.controls: FormController validator must not be null");
        _validators[field] = validator;
    }

    /// Removes the validator and stored error for `field`.
    void unregister(string field)
    {
        _validators.remove(field);
        _errors.remove(field);
    }

    /// Runs every registered validator, stores non-empty errors, and returns
    /// true when there are none.
    bool validate()
    {
        _errors = null;
        foreach (field, validator; _validators)
        {
            const message = validator();
            if (message.length > 0)
                _errors[field] = message;
        }
        return _errors.length == 0;
    }

    /// True when the last {@link validate} call produced no errors.
    @property bool isValid() const
    {
        return _errors is null || _errors.length == 0;
    }

    /// Latest error message for `field`, or an empty string.
    string errorFor(string field) const
    {
        auto message = field in _errors;
        return message !is null ? *message : "";
    }

    /// All non-empty error messages from the last validation.
    string[] errors() const
    {
        string[] result;
        if (_errors !is null)
            foreach (message; _errors)
                result ~= message;
        return result;
    }
}

/**
 * Lightweight structural wrapper for form content. Pair with a
 * {@link FormController} (register validators against component signals) and
 * call `controller.validate()` from submit handlers/buttons.
 */
final class Form : Widget
{
    /// Form content.
    Widget child;
    /// Optional associated validation controller.
    FormController controller;

    /// Wraps `child` as a form.
    this(Widget child, FormController controller = null, string key = "")
    {
        assert(child !is null, "dgui.controls: Form requires a child");
        super(key);
        this.child = child;
        this.controller = controller;
    }

    /// Creates the form element.
    override Element createElement()
    {
        return new FormElement(this);
    }
}

private final class FormElement : RenderElement
{
    private Element _child;

    this(Form widget)
    {
        super(widget);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild((cast(Form) widget).child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, (cast(Form) widget).child, this);
    }

    override void unmount()
    {
        if (_child !is null)
        {
            _child.unmount();
            _child = null;
        }
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _child !is null ? [_child] : null;
    }

    override LayoutNode buildLayout()
    {
        auto node = _child !is null ? _child.buildLayout() : null;
        if (node is null)
            node = new layout.SizedBox(0, 0);
        _layoutNode = node;
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }
}

// ---------------------------------------------------------------------------
// TextArea
// ---------------------------------------------------------------------------

/**
 * Multiline editable text area with selection, clipboard shortcuts, internal
 * vertical scrolling, validation error/helper captions, and Enter for
 * newlines. Lines are separated by explicit `\n`; long lines are clipped
 * horizontally.
 */
final class TextArea : Widget
{
    /// Current text value.
    string value;
    /// Placeholder shown while `value` is empty.
    string placeholder;
    /// Called with the proposed new text when edited.
    void delegate(string) onChanged;
    /// When true editing is disabled (selection/copy still work).
    bool readOnly;
    /// Minimum box height in logical pixels.
    double minHeight;
    /// Maximum box height in logical pixels (content scrolls inside).
    double maxHeight;
    /// Helper caption shown below the box when there is no error.
    string helperText;
    /// Explicit error text shown below the box (overrides validator).
    string errorText;
    /// Optional validator returning an error message or empty string.
    string delegate(string) validator;
    /// Optional transform applied to proposed text before `onChanged`.
    string delegate(string) formatter;
    /// Optional caption above the box.
    string label;

    /// Creates a text area.
    this(string value = "", string placeholder = "", void delegate(string) onChanged = null,
            string key = "", double minHeight = 96, double maxHeight = 260)
    {
        assert(minHeight > 0 && maxHeight >= minHeight,
                "dgui.controls: TextArea height bounds are invalid");
        super(key);
        this.value = value;
        this.placeholder = placeholder;
        this.onChanged = onChanged;
        this.minHeight = minHeight;
        this.maxHeight = maxHeight;
        readOnly = false;
        helperText = "";
        errorText = "";
        validator = null;
        formatter = null;
    }

    /// Creates the text area element.
    override Element createElement()
    {
        return new TextAreaElement(this);
    }
}

private size_t taPrevious(string text, size_t index)
{
    if (index == 0)
        return 0;
    size_t i = index - 1;
    while (i > 0 && (cast(ubyte) text[i] & 0xC0) == 0x80)
        i--;
    return i;
}

private size_t taNext(string text, size_t index)
{
    if (index >= text.length)
        return text.length;
    size_t i = index + 1;
    while (i < text.length && (cast(ubyte) text[i] & 0xC0) == 0x80)
        i++;
    return i;
}

private size_t taClamp(string text, size_t index)
{
    if (index > text.length)
        index = text.length;
    while (index > 0 && index < text.length && (cast(ubyte) text[index] & 0xC0) == 0x80)
        index--;
    return index;
}

private string[] taSplitLines(string text)
{
    string[] lines;
    size_t start = 0;
    foreach (i, c; text)
    {
        if (c == '\n')
        {
            lines ~= text[start .. i];
            start = i + 1;
        }
    }
    lines ~= text[start .. $];
    return lines;
}

private size_t taLineIndex(string text, size_t offset)
{
    offset = taClamp(text, offset);
    size_t line = 0;
    foreach (i; 0 .. offset)
        if (text[i] == '\n')
            line++;
    return line;
}

private size_t taLineStart(string text, size_t line)
{
    if (line == 0)
        return 0;
    size_t current = 0;
    size_t i = 0;
    while (i < text.length)
    {
        if (text[i] == '\n')
        {
            if (current == line)
                return i + 1;
            current++;
            if (current == line)
                return i + 1;
        }
        i++;
    }
    return text.length;
}

private size_t taLineEnd(string text, size_t start)
{
    size_t i = start;
    while (i < text.length && text[i] != '\n')
        i++;
    return i;
}

private @trusted double taPrefixWidth(Theme theme, string line, size_t bytes)
{
    if (bytes == 0)
        return 0;
    bytes = taClamp(line, bytes);
    auto style = theme.textStyle(TextRole.body);
    return shapeText(style, line[0 .. bytes], double.infinity).width;
}

private @trusted size_t taDisplayIndexForX(Theme theme, string line, double x)
{
    if (x <= 0)
        return 0;
    auto style = theme.textStyle(TextRole.body);
    size_t best = 0;
    double bestDistance = x;
    size_t i = 0;
    while (i < line.length)
    {
        i = taNext(line, i);
        const double width = shapeText(style, line[0 .. i], double.infinity).width;
        const double distance = x > width ? x - width : width - x;
        if (distance < bestDistance)
        {
            bestDistance = distance;
            best = i;
        }
        if (x < width)
            break;
    }
    return best;
}

private struct TextVisualLine
{
    size_t start;
    size_t end;
}

private @trusted void taAppendWrappedLine(string text, size_t start, size_t end,
        Theme theme, double maxWidth, ref TextVisualLine[] result)
{
    if (start >= end)
    {
        result ~= TextVisualLine(start, start);
        return;
    }
    auto style = theme.textStyle(TextRole.body);
    const double limit = maxWidth > 1 ? maxWidth : 1;
    size_t current = start;
    while (current < end)
    {
        const double remaining = shapeText(style, text[current .. end], double.infinity).width;
        if (remaining <= limit)
        {
            result ~= TextVisualLine(current, end);
            return;
        }
        size_t fit = current;
        size_t lastBreak = 0;
        size_t i = current;
        while (i < end)
        {
            const size_t next = taNext(text, i);
            const double width = shapeText(style, text[current .. next], double.infinity).width;
            if (width > limit && next > current + 1)
                break;
            fit = next;
            if (text[i] == ' ')
                lastBreak = next;
            if (width > limit)
                break;
            i = next;
        }
        size_t cut = fit;
        if (cut == current)
            cut = taNext(text, current);
        else if (lastBreak > current && lastBreak < cut)
            cut = lastBreak;
        result ~= TextVisualLine(current, cut);
        current = cut;
    }
}

private @trusted TextVisualLine[] taVisualLines(string text, Theme theme, double maxWidth)
{
    TextVisualLine[] result;
    size_t lineStart = 0;
    while (true)
    {
        const size_t lineEnd = taLineEnd(text, lineStart);
        taAppendWrappedLine(text, lineStart, lineEnd, theme, maxWidth, result);
        if (lineEnd >= text.length)
            break;
        lineStart = lineEnd + 1;
    }
    if (result.length == 0)
        result ~= TextVisualLine(0, 0);
    return result;
}

private size_t taVisualLineIndex(const(TextVisualLine)[] lines, size_t offset)
{
    if (lines.length == 0)
        return 0;
    foreach (i, line; lines)
        if (offset >= line.start && offset <= line.end)
            return i;
    size_t last = 0;
    foreach (i; 0 .. lines.length)
        last = i;
    return last;
}

private string taError(TextArea w)
{
    if (w.errorText.length > 0)
        return w.errorText;
    if (w.validator !is null)
        return w.validator(w.value);
    return "";
}

private bool taIsWordChar(char c)
{
    const ubyte b = cast(ubyte) c;
    return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0'
            && b <= '9') || b == '_' || b >= 0x80;
}

private void wordRangeAtControls(string text, size_t index, out size_t start, out size_t end)
{
    index = taClamp(text, index);
    start = index;
    end = index;
    if (index >= text.length)
    {
        while (start > 0 && taIsWordChar(text[start - 1]))
            start = taPrevious(text, start);
        return;
    }
    if (!taIsWordChar(text[index]))
    {
        end = taNext(text, index);
        return;
    }
    while (start > 0 && taIsWordChar(text[start - 1]))
        start = taPrevious(text, start);
    while (end < text.length && taIsWordChar(text[end]))
        end = taNext(text, end);
}

private final class TextAreaNode : LayoutNode
{
    private TextAreaElement _owner;
    private Theme _theme;
    ShapedText[] lineShaped;
    TextVisualLine[] visualLines;
    string error = "";
    ShapedText helperShaped;
    ShapedText label;
    double lineHeight = 0;
    double boxHeight = 0;
    double boxTop = 0;
    double captionHeight = 0;

    this(TextAreaElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        auto w = cast(TextArea) _owner.widget;
        auto style = _theme.textStyle(TextRole.body);
        lineHeight = style.font.lineHeight(style.size);
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 260;
        const double contentWidth = width - 24 > 1 ? width - 24 : 1;
        visualLines = taVisualLines(w.value, _theme, contentWidth);
        lineShaped = new ShapedText[visualLines.length];
        foreach (i, line; visualLines)
            lineShaped[i] = shapeText(style, w.value[line.start .. line.end], double.infinity);
        error = taError(w);
        const string caption = error.length > 0 ? error : w.helperText;
        captionHeight = 0;
        helperShaped = ShapedText.init;
        if (caption.length > 0)
        {
            auto captionStyle = _theme.textStyle(TextRole.caption);
            helperShaped = shapeText(captionStyle, caption, width > 8 ? width - 8 : width);
            captionHeight = helperShaped.height + 4;
        }
        const double content = cast(double) visualLines.length * lineHeight + 24;
        boxHeight = content < w.minHeight ? w.minHeight : (content > w.maxHeight
                ? w.maxHeight : content);
        boxTop = 0;
        label = ShapedText.init;
        if (w.label.length > 0)
        {
            label = shapeText(_theme.textStyle(TextRole.label, FontWeight.medium), w.label, width);
            boxTop = label.height + 6;
        }
        return constraints.constrain(Size(width, boxTop + boxHeight + captionHeight));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class TextAreaElement : RenderElement
{
    private size_t _cursor;
    private size_t _anchor;
    private bool _focused;
    private bool _dragging;
    private CaretBlink _blink;
    private double _scroll = 0;
    private string _text = "";
    private EditSnapshot[] _undo;
    private EditSnapshot[] _redo;
    private OverlayHandle _editMenu;
    private string _composing = "";

    this(TextArea widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.textArea;
    }

    @property override string semanticLabel() const
    {
        return (cast(TextArea) widget).label;
    }

    @property override string semanticValue() const
    {
        return _text;
    }

    @property override bool semanticEnabled() const
    {
        return !(cast(TextArea) widget).readOnly;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _text = (cast(TextArea) widget).value;
        _cursor = _text.length;
        _anchor = _cursor;
        _undo = null;
        _redo = null;
        _editMenu = null;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        const string nextText = (cast(TextArea) widget).value;
        if (nextText != _text)
        {
            _undo = null;
            _redo = null;
        }
        _composing = "";
        _text = nextText;
        _cursor = taClamp(_text, _cursor);
        _anchor = taClamp(_text, _anchor);
    }

    override void unmount()
    {
        if (_editMenu !is null)
        {
            _editMenu.close();
            _editMenu = null;
        }
        super.unmount();
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TextAreaNode(this, runtime.theme);
        return _layoutNode;
    }

    private void selectionRange(out size_t start, out size_t end) const
    {
        start = _cursor < _anchor ? _cursor : _anchor;
        end = _cursor < _anchor ? _anchor : _cursor;
    }

    private bool hasSelection() const
    {
        return _cursor != _anchor;
    }

    private bool editingAllowed()
    {
        auto w = cast(TextArea) widget;
        return !w.readOnly && w.onChanged !is null;
    }

    private void emitChanged(string proposed, size_t cursor, size_t anchor)
    {
        auto w = cast(TextArea) widget;
        if (w.formatter !is null)
            proposed = w.formatter(proposed);
        if (proposed != _text)
        {
            _undo ~= EditSnapshot(_text, _cursor, _anchor);
            if (_undo.length > 100)
                _undo = _undo[1 .. $];
            _redo = null;
        }
        _text = proposed;
        _cursor = taClamp(proposed, cursor);
        _anchor = taClamp(proposed, anchor);
        if (w.onChanged !is null)
            w.onChanged(proposed);
        requestPump();
    }

    private void applySnapshot(EditSnapshot snapshot)
    {
        _text = snapshot.text;
        _cursor = taClamp(_text, snapshot.cursor);
        _anchor = taClamp(_text, snapshot.anchor);
        auto w = cast(TextArea) widget;
        if (w.onChanged !is null)
            w.onChanged(_text);
        requestPump();
    }

    private bool undoEdit()
    {
        if (!editingAllowed() || _undo.length == 0)
            return false;
        _redo ~= EditSnapshot(_text, _cursor, _anchor);
        auto snapshot = _undo[$ - 1];
        _undo = _undo[0 .. $ - 1];
        applySnapshot(snapshot);
        return true;
    }

    private bool redoEdit()
    {
        if (!editingAllowed() || _redo.length == 0)
            return false;
        _undo ~= EditSnapshot(_text, _cursor, _anchor);
        auto snapshot = _redo[$ - 1];
        _redo = _redo[0 .. $ - 1];
        applySnapshot(snapshot);
        return true;
    }

    private void selectAll()
    {
        _anchor = 0;
        _cursor = _text.length;
        requestPump();
    }

    private void showContextMenu(Vec2 position)
    {
        const string[] labels = [
            "Undo", "Redo", "Cut", "Copy", "Paste", "Select all"
        ];
        bool[] enabled = [
            _undo.length > 0, _redo.length > 0, editingAllowed() && hasSelection(),
            hasSelection(), editingAllowed() && runtime.clipboardText().length > 0,
            _text.length > 0
        ];
        void delegate()[] actions = [
            () { undoEdit(); }, () { redoEdit(); }, () { cutSelection(); }, () {
                copySelection();
            }, () { pasteClipboard(); }, () { selectAll(); }
        ];
        if (_editMenu !is null && _editMenu.isOpen)
            _editMenu.close();
        _editMenu = showEditContextMenu(runtime, position, labels.dup, enabled, actions);
    }

    private void copySelection()
    {
        if (!hasSelection())
            return;
        size_t start, end;
        selectionRange(start, end);
        runtime.setClipboardText(_text[start .. end]);
    }

    private void cutSelection()
    {
        if (!editingAllowed() || !hasSelection())
            return;
        copySelection();
        size_t start, end;
        selectionRange(start, end);
        emitChanged(_text[0 .. start] ~ _text[end .. $], start, start);
    }

    private void pasteClipboard()
    {
        if (!editingAllowed())
            return;
        const string clip = runtime.clipboardText();
        if (clip.length == 0)
            return;
        size_t start = _cursor;
        size_t end = _cursor;
        if (hasSelection())
            selectionRange(start, end);
        emitChanged(_text[0 .. start] ~ clip ~ _text[end .. $],
                start + clip.length, start + clip.length);
    }

    private bool deleteBackward()
    {
        if (!editingAllowed())
            return false;
        if (hasSelection())
        {
            size_t start, end;
            selectionRange(start, end);
            emitChanged(_text[0 .. start] ~ _text[end .. $], start, start);
            return true;
        }
        if (_cursor == 0)
            return true;
        const size_t previous = taPrevious(_text, _cursor);
        emitChanged(_text[0 .. previous] ~ _text[_cursor .. $], previous, previous);
        return true;
    }

    private bool deleteForward()
    {
        if (!editingAllowed())
            return false;
        if (hasSelection())
        {
            size_t start, end;
            selectionRange(start, end);
            emitChanged(_text[0 .. start] ~ _text[end .. $], start, start);
            return true;
        }
        if (_cursor >= _text.length)
            return true;
        const size_t next = taNext(_text, _cursor);
        emitChanged(_text[0 .. _cursor] ~ _text[next .. $], _cursor, _cursor);
        return true;
    }

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        if (!focused)
        {
            _dragging = false;
            _composing = "";
        }
        requestPump();
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        return bounds.contains(point) ? CursorShape.text : CursorShape.arrow;
    }

    private void updateCursorFromPointer(Vec2 position, bool extendSelection)
    {
        auto node = cast(TextAreaNode) _layoutNode;
        if (node is null)
            return;
        const double padY = 10;
        const double localY = position.y - (bounds.y + node.boxTop + padY) + _scroll;
        const double viewWidth = bounds.width - 24 > 1 ? bounds.width - 24 : 1;
        const auto lines = taVisualLines(_text, runtime.theme, viewWidth);
        ptrdiff_t lineIndex = node.lineHeight > 0 ? cast(ptrdiff_t)(localY / node.lineHeight) : 0;
        if (lineIndex < 0)
            lineIndex = 0;
        if (lineIndex >= cast(ptrdiff_t) lines.length)
            lineIndex = cast(ptrdiff_t) lines.length - 1;
        const auto line = lines[cast(size_t) lineIndex];
        const double localX = position.x - (bounds.x + 12);
        const size_t column = taDisplayIndexForX(runtime.theme,
                _text[line.start .. line.end], localX);
        _cursor = taClamp(_text, line.start + column);
        if (!extendSelection)
            _anchor = _cursor;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position))
            return false;
        if (ev.button == PointerButton.right)
        {
            runtime.focus.requestFocus(this);
            showContextMenu(ev.position);
            requestPump();
            return true;
        }
        if (ev.button != PointerButton.left)
            return false;
        runtime.focus.requestFocus(this);
        updateCursorFromPointer(ev.position, ev.modifiers.shift);
        if (ev.clickCount >= 3)
        {
            _anchor = 0;
            _cursor = _text.length;
        }
        else if (ev.clickCount == 2)
        {
            const double viewWidth = bounds.width - 24 > 1 ? bounds.width - 24 : 1;
            const auto lines = taVisualLines(_text, runtime.theme, viewWidth);
            const size_t lineIndex = taVisualLineIndex(lines, _cursor);
            const auto line = lines[lineIndex];
            const string lineText = _text[line.start .. line.end];
            const size_t local = _cursor >= line.start ? _cursor - line.start : 0;
            size_t cs, ce;
            wordRangeAtControls(lineText, local, cs, ce);
            _anchor = line.start + cs;
            _cursor = line.start + ce;
        }
        _dragging = true;
        requestPump();
        return true;
    }

    override bool onPointerMove(PointerEvent ev)
    {
        if (!_dragging)
            return false;
        updateCursorFromPointer(ev.position, true);
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        if (!_dragging)
            return false;
        _dragging = false;
        requestPump();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _dragging = false;
        requestPump();
        return true;
    }

    private TextVisualLine[] currentVisualLines()
    {
        const double viewWidth = bounds.width - 24 > 1 ? bounds.width - 24 : 1;
        return taVisualLines(_text, runtime.theme, viewWidth);
    }

    private void moveVertical(int delta, bool extend)
    {
        const auto lines = currentVisualLines();
        const size_t lineIndex = taVisualLineIndex(lines, _cursor);
        const auto line = lines[lineIndex];
        const size_t column = _cursor >= line.start ? _cursor - line.start : 0;
        ptrdiff_t targetIndex = cast(ptrdiff_t) lineIndex + delta;
        if (targetIndex < 0)
            targetIndex = 0;
        if (targetIndex >= cast(ptrdiff_t) lines.length)
            targetIndex = cast(ptrdiff_t) lines.length - 1;
        const auto target = lines[cast(size_t) targetIndex];
        const size_t available = target.end > target.start ? target.end - target.start : 0;
        const size_t targetOffset = target.start + (column < available ? column : available);
        _cursor = taClamp(_text, targetOffset);
        if (!extend)
            _anchor = _cursor;
        requestPump();
    }

    private void moveLineEdge(bool toEnd, bool extend)
    {
        const auto lines = currentVisualLines();
        const size_t lineIndex = taVisualLineIndex(lines, _cursor);
        const auto line = lines[lineIndex];
        _cursor = toEnd ? line.end : line.start;
        if (!extend)
            _anchor = _cursor;
        requestPump();
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        const bool shortcut = ev.modifiers.meta || ev.modifiers.ctrl;
        if (shortcut)
        {
            switch (ev.key)
            {
            case Key.a:
                _anchor = 0;
                _cursor = _text.length;
                requestPump();
                return true;
            case Key.c:
                copySelection();
                return true;
            case Key.x:
                cutSelection();
                return true;
            case Key.v:
                pasteClipboard();
                return true;
            case Key.z:
                if (ev.modifiers.shift)
                    redoEdit();
                else
                    undoEdit();
                return true;
            case Key.y:
                redoEdit();
                return true;
            default:
                break;
            }
        }
        switch (ev.key)
        {
        case Key.enter:
            if (editingAllowed())
            {
                size_t start = _cursor;
                size_t end = _cursor;
                if (hasSelection())
                    selectionRange(start, end);
                emitChanged(_text[0 .. start] ~ "\n" ~ _text[end .. $], start + 1, start + 1);
            }
            return true;
        case Key.backspace:
            return deleteBackward();
        case Key.deleteKey:
            return deleteForward();
        case Key.left:
            if (hasSelection() && !ev.modifiers.shift)
            {
                size_t start, end;
                selectionRange(start, end);
                _cursor = start;
                _anchor = start;
            }
            else if (_cursor > 0)
            {
                _cursor = taPrevious(_text, _cursor);
                if (!ev.modifiers.shift)
                    _anchor = _cursor;
            }
            requestPump();
            return true;
        case Key.right:
            if (hasSelection() && !ev.modifiers.shift)
            {
                size_t start, end;
                selectionRange(start, end);
                _cursor = end;
                _anchor = end;
            }
            else if (_cursor < _text.length)
            {
                _cursor = taNext(_text, _cursor);
                if (!ev.modifiers.shift)
                    _anchor = _cursor;
            }
            requestPump();
            return true;
        case Key.up:
            moveVertical(-1, ev.modifiers.shift);
            return true;
        case Key.down:
            moveVertical(1, ev.modifiers.shift);
            return true;
        case Key.home:
            moveLineEdge(false, ev.modifiers.shift);
            return true;
        case Key.end:
            moveLineEdge(true, ev.modifiers.shift);
            return true;
        default:
            return false;
        }
    }

    override bool onTextEditing(string text, int start, int length)
    {
        cast(void) start;
        cast(void) length;
        if (!editingAllowed())
            return false;
        _composing = text;
        requestPump();
        return true;
    }

    override bool onTextInput(string text)
    {
        if (text.length == 0 || !editingAllowed())
            return false;
        _composing = "";
        size_t start = _cursor;
        size_t end = _cursor;
        if (hasSelection())
            selectionRange(start, end);
        emitChanged(_text[0 .. start] ~ text ~ _text[end .. $],
                start + text.length, start + text.length);
        return true;
    }

    private void ensureCaretVisible(TextAreaNode node)
    {
        const double padY = 10;
        const double viewHeight = node.boxHeight - 2 * padY;
        const auto lines = currentVisualLines();
        const size_t line = taVisualLineIndex(lines, _cursor);
        const double caretTop = cast(double) line * node.lineHeight;
        const double caretBottom = caretTop + node.lineHeight;
        if (caretTop - _scroll < 0)
            _scroll = caretTop;
        if (caretBottom - _scroll > viewHeight)
            _scroll = caretBottom - viewHeight;
        const double total = cast(double) lines.length * node.lineHeight;
        const double maxScroll = total > viewHeight ? total - viewHeight : 0;
        if (_scroll > maxScroll)
            _scroll = maxScroll;
        if (_scroll < 0)
            _scroll = 0;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(TextAreaNode) _layoutNode;
        if (node is null)
            return;
        auto w = cast(TextArea) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const Rect boxRect = Rect(rect.x, rect.y + node.boxTop, rect.width, node.boxHeight);
        const bool hasError = node.error.length > 0;
        if (!node.label.empty)
            list.drawText(node.label, Vec2(rect.x, rect.y), Paint.solid(colors.onSurface));
        paintInputBox(list, theme, boxRect, w.readOnly, hasError, _focused, hoverAmount);
        const double padX = 12;
        const double padY = 10;
        const Rect inner = Rect(boxRect.x + padX, boxRect.y + padY,
                boxRect.width - 2 * padX, boxRect.height - 2 * padY);
        if (inner.width <= 0 || inner.height <= 0)
            return;
        ensureCaretVisible(node);
        list.pushClipRect(inner);
        const auto lines = node.visualLines;
        if (_text.length == 0)
        {
            auto style = theme.textStyle(TextRole.body);
            const shaped = shapeText(style, w.placeholder, inner.width);
            if (shaped.width > 0)
                list.drawText(shaped, Vec2(inner.x, inner.y),
                        Paint.solid(colors.onSurfaceVariant.withAlpha(0.7f)));
        }
        else
        {
            if (_focused && hasSelection())
            {
                size_t selStart, selEnd;
                selectionRange(selStart, selEnd);
                foreach (i, line; lines)
                {
                    const string lineText = _text[line.start .. line.end];
                    const size_t a = selStart > line.start ? selStart : line.start;
                    const size_t b = selEnd < line.end ? selEnd : line.end;
                    if (a < b)
                    {
                        const double x1 = taPrefixWidth(theme, lineText, a - line.start);
                        const double x2 = taPrefixWidth(theme, lineText, b - line.start);
                        const double y = inner.y + cast(double) i * node.lineHeight - _scroll;
                        list.fillRect(Rect(inner.x + x1, y, x2 - x1,
                                node.lineHeight), Paint.solid(colors.primary.withAlpha(0.32f)));
                    }
                }
            }
            foreach (i, line; lines)
            {
                cast(void) line;
                const double y = inner.y + cast(double) i * node.lineHeight - _scroll;
                if (i < node.lineShaped.length && !node.lineShaped[i].empty)
                    list.drawText(node.lineShaped[i], Vec2(inner.x, y),
                            Paint.solid(colors.onSurface));
            }
        }
        if (_focused && _blink.visible(runtime, _cursor, _text.length))
        {
            const size_t lineIndex = taVisualLineIndex(lines, _cursor);
            const auto line = lines[lineIndex];
            const string lineText = _text[line.start .. line.end];
            const size_t col = _cursor >= line.start && _cursor <= line.end ? _cursor - line.start
                : 0;
            const double x = inner.x + taPrefixWidth(theme, lineText, col);
            const double y = inner.y + cast(double) lineIndex * node.lineHeight - _scroll;
            list.fillRect(Rect(x, y, 1.5, node.lineHeight), Paint.solid(colors.primary));
        }
        if (_composing.length > 0)
        {
            const size_t lineIndex = taVisualLineIndex(lines, _cursor);
            const auto line = lines[lineIndex];
            const string lineText = _text[line.start .. line.end];
            const size_t col = _cursor >= line.start && _cursor <= line.end ? _cursor - line.start
                : 0;
            const double x = inner.x + taPrefixWidth(theme, lineText, col);
            const double y = inner.y + cast(double) lineIndex * node.lineHeight - _scroll;
            auto composeStyle = theme.textStyle(TextRole.body);
            const shaped = shapeText(composeStyle, _composing, double.infinity);
            list.drawText(shaped, Vec2(x, y), Paint.solid(colors.primary));
            list.fillRect(Rect(x, y + node.lineHeight - 2, shaped.width, 1.5),
                    Paint.solid(colors.primary));
        }
        list.popClip();
        if (!node.helperShaped.empty)
        {
            const Color captionColor = hasError ? colors.error : colors.onSurfaceVariant;
            list.drawText(node.helperShaped, Vec2(rect.x + 4,
                    boxRect.y + boxRect.height + 4), Paint.solid(captionColor));
        }
    }

}

// ---------------------------------------------------------------------------
// Semantics
// ---------------------------------------------------------------------------

/**
 * Wraps a child with explicit accessibility semantics (role, label, value,
 * enabled, selected). Without a wrapper some built-ins expose semantics too.
 */
final class Semantics : Widget
{
    /// Wrapped child widget.
    Widget child;
    /// Role reported in the accessibility tree.
    SemanticRole role;
    /// Accessible label.
    string label;
    /// Accessible value text.
    string value;
    /// Whether the control is reported as enabled.
    bool enabled;
    /// Whether the control is reported as selected.
    bool selected;

    /// Creates a semantic wrapper around `child`.
    this(Widget child, SemanticRole role = SemanticRole.generic, string label = "",
            string value = "", bool enabled = true, bool selected = false, string key = "")
    {
        assert(child !is null, "dgui.controls: Semantics requires a child");
        super(key);
        this.child = child;
        this.role = role;
        this.label = label;
        this.value = value;
        this.enabled = enabled;
        this.selected = selected;
    }

    /// Creates the semantics element.
    override Element createElement()
    {
        return new SemanticsElement(this);
    }
}

private final class SemanticsElement : RenderElement
{
    private Element _child;

    this(Semantics widget)
    {
        super(widget);
    }

    @property override SemanticRole semanticRole() const
    {
        return (cast(Semantics) widget).role;
    }

    @property override string semanticLabel() const
    {
        return (cast(Semantics) widget).label;
    }

    @property override string semanticValue() const
    {
        return (cast(Semantics) widget).value;
    }

    @property override bool semanticEnabled() const
    {
        return (cast(Semantics) widget).enabled;
    }

    @property override bool semanticSelected() const
    {
        return (cast(Semantics) widget).selected;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild((cast(Semantics) widget).child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, (cast(Semantics) widget).child, this);
    }

    override void unmount()
    {
        if (_child !is null)
        {
            _child.unmount();
            _child = null;
        }
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _child !is null ? [_child] : null;
    }

    override LayoutNode buildLayout()
    {
        auto node = _child !is null ? _child.buildLayout() : null;
        if (node is null)
            node = new layout.SizedBox(0, 0);
        _layoutNode = node;
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }
}

// ---------------------------------------------------------------------------
// Icon, ListTile, ExpansionTile, SpinBox
// ---------------------------------------------------------------------------

/// Theme-colored vector icon.
final class Icon : Widget
{
    /// Which icon glyph to draw.
    IconName icon;
    /// Square size in logical pixels.
    double size;
    /// Optional explicit color; transparent uses `onSurface`.
    Color color;

    /// Creates an icon.
    this(IconName icon, double size = 20, Color color = Color(0, 0, 0, 0), string key = "")
    {
        assert(size > 0, "dgui.controls: Icon.size must be positive");
        super(key);
        this.icon = icon;
        this.size = size;
        this.color = color;
    }

    /// Creates the icon element.
    override Element createElement()
    {
        return new IconElement(this);
    }
}

private final class IconLayoutNode : LayoutNode
{
    private double _size;

    this(double size)
    {
        _size = size;
    }

    override Size measure(Constraints constraints)
    {
        return constraints.constrain(Size(_size, _size));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class IconElement : RenderElement
{
    this(Icon widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new IconLayoutNode((cast(Icon) widget).size);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Icon) widget;
        drawIcon(list, w.icon, bounds, w.color.a > 0 ? w.color : theme.colors.onSurface);
    }
}

/// Selectable one or two line list row with optional icons and texts at its ends.
final class ListTile : Widget
{
    /// Primary text.
    string title;
    /// Optional secondary caption.
    string subtitle;
    /// Optional icon at the start.
    IconName icon;
    /// Optional icon at the end.
    IconName trailingIcon;
    /// Quarter turns of `trailingIcon`; changes are animated.
    double trailingTurns = 0;
    /// Optional short leading text.
    string leading;
    /// Optional trailing text.
    string trailing;
    /// Highlights the row as selected.
    bool selected;
    /// Click callback; null renders a non-interactive row.
    void delegate() onTap;

    /// Creates a list tile.
    this(string title, string subtitle = "", string leading = "",
            string trailing = "", bool selected = false, void delegate() onTap = null,
            string key = "")
    {
        super(key);
        this.title = title;
        this.subtitle = subtitle;
        this.leading = leading;
        this.trailing = trailing;
        this.selected = selected;
        this.onTap = onTap;
    }

    /// Creates the list tile element.
    override Element createElement()
    {
        return new ListTileElement(this);
    }
}

private final class ListTileNode : LayoutNode
{
    private ListTileElement _owner;
    private Theme _theme;
    ShapedText titleShaped;
    ShapedText subtitleShaped;
    ShapedText leadingShaped;
    ShapedText trailingShaped;
    double contentHeight = 28;

    this(ListTileElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(ListTile) _owner.widget;
        titleShaped = shapeText(_theme.textStyle(TextRole.body), w.title, double.infinity);
        subtitleShaped = w.subtitle.length > 0 ? shapeText(_theme.textStyle(TextRole.caption),
                w.subtitle, double.infinity) : ShapedText.init;
        leadingShaped = w.leading.length > 0 ? shapeText(_theme.textStyle(TextRole.label),
                w.leading, double.infinity) : ShapedText.init;
        trailingShaped = w.trailing.length > 0 ? shapeText(_theme.textStyle(TextRole.caption),
                w.trailing, double.infinity) : ShapedText.init;
        const double iconSpace = (w.icon != IconName.none ? 32 : 0) + (
                w.trailingIcon != IconName.none ? 28 : 0);
        contentHeight = titleShaped.height + (subtitleShaped.empty ? 0 : subtitleShaped.height + 2);
        double width = 24 + iconSpace;
        if (!leadingShaped.empty)
            width += leadingShaped.width + 12;
        width += titleShaped.width;
        if (subtitleShaped.width > titleShaped.width)
            width = 24 + iconSpace + (leadingShaped.empty
                    ? 0 : leadingShaped.width + 12) + subtitleShaped.width;
        if (!trailingShaped.empty)
            width += trailingShaped.width + 12;
        double height = contentHeight + 20;
        if (height < 48)
            height = 48;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class ListTileElement : RenderElement
{
    private Transition _turns;

    this(ListTile widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(ListTile) widget).onTap !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ListTileNode(this, runtime.theme);
        return _layoutNode;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(ListTile) widget;
        return w.onTap !is null && bounds.contains(point) ? CursorShape.hand : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(ListTile) widget;
        if (w.onTap is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        w.onTap();
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(ListTile) widget;
        if ((ev.key == Key.enter || ev.key == Key.space) && w.onTap !is null)
        {
            w.onTap();
            return true;
        }
        return false;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(ListTileNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(ListTile) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        if (w.selected)
            list.fillRoundedRect(rect, theme.radius, Paint.solid(colors.primary.withAlpha(0.16f)));
        else if (w.onTap !is null)
            paintHover(list, theme, rect, theme.radius);
        paintFocusRing(list, theme, Rect(rect.x + 3, rect.y + 3, rect.width - 6,
                rect.height - 6), theme.radius > 3 ? theme.radius - 3 : 0);
        double x = rect.x + 12;
        double right = rect.x + rect.width - 12;
        if (w.icon != IconName.none)
        {
            drawIcon(list, w.icon, Rect(x, rect.y + (rect.height - 20) / 2, 20,
                    20), w.selected ? colors.primary : colors.onSurfaceVariant);
            x += 32;
        }
        if (!node.leadingShaped.empty)
        {
            list.drawText(node.leadingShaped, Vec2(x,
                    rect.y + (rect.height - node.leadingShaped.height) / 2),
                    Paint.solid(colors.onSurfaceVariant));
            x += node.leadingShaped.width + 12;
        }
        const double contentTop = rect.y + (rect.height - node.contentHeight) / 2;
        list.drawText(node.titleShaped, Vec2(x, contentTop), Paint.solid(colors.onSurface));
        if (!node.subtitleShaped.empty)
            list.drawText(node.subtitleShaped, Vec2(x,
                    contentTop + node.titleShaped.height + 2), Paint.solid(colors.onSurfaceVariant));
        if (w.trailingIcon != IconName.none)
        {
            const double turns = runtime.transition(_turns, w.trailingTurns, theme.motion);
            list.pushTransform(Mat2D.translation(right - 9,
                    rect.y + rect.height / 2) * Mat2D.rotation(turns * PI / 2));
            drawIcon(list, w.trailingIcon, Rect(-9, -9, 18, 18), colors.onSurfaceVariant);
            list.popTransform();
            right -= 28;
        }
        if (!node.trailingShaped.empty)
            list.drawText(node.trailingShaped, Vec2(right - node.trailingShaped.width,
                    rect.y + (rect.height - node.trailingShaped.height) / 2),
                    Paint.solid(colors.onSurfaceVariant));
    }
}

/// Controlled collapsible section built from a ListTile header and child body.
final class ExpansionTile : Component
{
    /// Header title.
    string title;
    /// Optional header subtitle.
    string subtitle;
    /// Body shown while expanded.
    Widget child;
    /// Whether the section is expanded.
    bool expanded;
    /// Called with the proposed new expanded state when the header is clicked.
    void delegate(bool) onChanged;

    /// Creates an expansion tile.
    this(string title, Widget child, bool expanded = false,
            void delegate(bool) onChanged = null, string subtitle = "", string key = "")
    {
        assert(child !is null, "dgui.controls: ExpansionTile requires a child");
        super(key);
        this.title = title;
        this.subtitle = subtitle;
        this.child = child;
        this.expanded = expanded;
        this.onChanged = onChanged;
    }

    override Widget build(BuildContext context)
    {
        void delegate() toggle = null;
        if (onChanged !is null)
        {
            const bool next = !expanded;
            toggle = () { onChanged(next); };
        }
        auto header = new ListTile(title, subtitle, "", "", false, toggle, "expansion-header");
        header.trailingIcon = IconName.chevronRight;
        header.trailingTurns = expanded ? 1 : 0;
        Widget[] items = [header];
        if (expanded)
            items ~= new Padding(child, Insets(12, 4, 12, 10));
        return new Column(items, 0, MainAxisAlignment.start,
                CrossAxisAlignment.stretch, MainAxisSize.min);
    }
}

/// Numeric spin box with decrement/increment hit zones and arrow-key editing.
final class SpinBox : Widget
{
    /// Current value.
    double value;
    /// Minimum allowed value.
    double minValue;
    /// Maximum allowed value.
    double maxValue;
    /// Increment for buttons/keys.
    double step;
    /// Decimal places displayed.
    int decimals;
    /// Called with the clamped proposed value.
    void delegate(double) onChanged;

    /// Creates a numeric spinner.
    this(double value = 0, double minValue = 0, double maxValue = 100, double step = 1,
            int decimals = 0, void delegate(double) onChanged = null, string key = "")
    {
        assert(maxValue > minValue, "dgui.controls: SpinBox requires maxValue > minValue");
        assert(step > 0, "dgui.controls: SpinBox.step must be positive");
        assert(decimals >= 0 && decimals <= 6, "dgui.controls: SpinBox.decimals must be in 0..6");
        super(key);
        this.value = value;
        this.minValue = minValue;
        this.maxValue = maxValue;
        this.step = step;
        this.decimals = decimals;
        this.onChanged = onChanged;
    }

    /// Creates the spin box element.
    override Element createElement()
    {
        return new SpinBoxElement(this);
    }
}

private final class SpinBoxNode : LayoutNode
{
    private Theme _theme;

    this(Theme theme)
    {
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 132;
        return constraints.constrain(Size(width < 110 ? 110 : width, _theme.controlHeight));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class SpinBoxElement : RenderElement
{
    private double _value = 0;
    // Button under the pointer: -1 for minus, 1 for plus, 0 for neither.
    private int _hoverSide;

    this(SpinBox widget)
    {
        super(widget);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _value = (cast(SpinBox) widget).value;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _value = (cast(SpinBox) widget).value;
    }

    @property override bool canFocus() const
    {
        return (cast(SpinBox) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new SpinBoxNode(runtime.theme);
        return _layoutNode;
    }

    private bool onDecrement(Vec2 point)
    {
        return point.x < bounds.x + 34;
    }

    private bool onIncrement(Vec2 point)
    {
        return point.x >= bounds.x + bounds.width - 34;
    }

    private void emit(double next)
    {
        auto w = cast(SpinBox) widget;
        if (next < w.minValue)
            next = w.minValue;
        if (next > w.maxValue)
            next = w.maxValue;
        if (next == _value)
            return;
        _value = next;
        if (w.onChanged !is null)
            w.onChanged(next);
        requestPump();
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(SpinBox) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(SpinBox) widget;
        if (w.onChanged is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        if (onDecrement(ev.position))
            emit(_value - w.step);
        else if (onIncrement(ev.position))
            emit(_value + w.step);
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return bounds.contains(ev.position);
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(SpinBox) widget;
        if (w.onChanged is null)
            return false;
        switch (ev.key)
        {
        case Key.up:
        case Key.right:
            emit(_value + w.step);
            return true;
        case Key.down:
        case Key.left:
            emit(_value - w.step);
            return true;
        case Key.home:
            emit(w.minValue);
            return true;
        case Key.end:
            emit(w.maxValue);
            return true;
        default:
            return false;
        }
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(SpinBoxNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(SpinBox) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        const bool enabled = w.onChanged !is null;
        list.fillRoundedRect(rect, theme.radius, Paint.solid(enabled
                ? colors.surfaceVariant : colors.surfaceVariant.withAlpha(0.5f)));
        list.strokeRoundedRect(rect, theme.radius, Paint.solid(colors.outline), 1);
        paintFocusRing(list, theme, rect, theme.radius);
        paintStep(list, theme, -1, enabled && _value > w.minValue);
        paintStep(list, theme, 1, enabled && _value < w.maxValue);
        const shaped = shapeText(theme.textStyle(TextRole.label),
                format("%.*f", w.decimals, _value), double.infinity);
        list.drawText(shaped, Vec2(rect.x + (rect.width - shaped.width) / 2,
                rect.y + (rect.height - shaped.height) / 2),
                Paint.solid(enabled ? colors.onSurface : colors.disabled));
    }

    /// Paints the minus (`side` -1) or plus (`side` 1) button.
    private void paintStep(ref DisplayList list, Theme theme, int side, bool enabled)
    {
        const zone = Rect(side < 0 ? bounds.x + 3 : bounds.x + bounds.width - 33,
                bounds.y + 3, 30, bounds.height - 6);
        if (enabled && _hoverSide == side)
            list.fillRoundedRect(zone, theme.radiusSmall, Paint.solid(theme.colors.hoverTint));
        drawIcon(list, side < 0 ? IconName.remove : IconName.add, Rect(zone.x + 7,
                zone.y + (zone.height - 16) / 2, 16, 16), enabled
                ? theme.colors.onSurface : theme.colors.disabled);
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        _hoverSide = 0;
    }

    override bool onHoverMoved(Vec2 point)
    {
        const int side = onDecrement(point) ? -1 : (onIncrement(point) ? 1 : 0);
        const bool changed = side != _hoverSide;
        _hoverSide = side;
        return changed;
    }
}
