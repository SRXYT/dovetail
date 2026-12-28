/**
 * Interactive controls: selection inputs (slider, switch, radio), cards, chips,
 * badges, avatars, images, icons, list tiles, spin boxes, shortcuts and
 * semantics.
 *
 * Lists, navigation, forms and `TextArea` have modules of their own and are
 * re-exported here.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.controls;

public import dovetail.forms;
public import dovetail.lists;
public import dovetail.navigation;
public import dovetail.textarea;

import dovetail.animation : Transition;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, Modifiers, PointerButton, PointerEvent;
import dovetail.geometry : Constraints, Insets, Mat2D, Rect, Size, Vec2;
import dovetail.icons : drawIcon, IconName;
import dovetail.image : Image;
import dovetail.layout : Axis, CrossAxisAlignment, LayoutNode, MainAxisAlignment, MainAxisSize;
import layout = dovetail.layout;
import dovetail.menus : paintFloating;
import dovetail.platform : CursorShape;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : ShapedText, shapeText;
import dovetail.theme : Elevation, TextRole, Theme;
import dovetail.ui : BuildContext, Component, Element, RenderElement,
    SemanticRole, SingleChildElement, UiRuntime, Widget;
import dovetail.widgets : Column, Container, Padding, Row;
import std.format : format;
import std.math : PI;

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
        assert(maxValue > minValue, "dovetail.controls: Slider requires maxValue > minValue");
        assert(step >= 0, "dovetail.controls: Slider.step must be non-negative");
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
        assert(child !is null, "dovetail.controls: Card requires a child");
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
        assert(diameter > 0, "dovetail.controls: Avatar diameter must be positive");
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
 * Displays a decoded {@link dovetail.image.Image} through the runtime's renderer.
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
                "dovetail.controls: ImageView requires a decoded image");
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
            throw new Exception("dovetail.controls: ImageView requires a renderer on the runtime");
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
        assert(onPressed !is null, "dovetail.controls: Shortcut requires an action");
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
        assert(child !is null, "dovetail.controls: Semantics requires a child");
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

private final class SemanticsElement : SingleChildElement
{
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

    override protected Widget childWidget()
    {
        return (cast(Semantics) widget).child;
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
        assert(size > 0, "dovetail.controls: Icon.size must be positive");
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
        assert(child !is null, "dovetail.controls: ExpansionTile requires a child");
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
        assert(maxValue > minValue, "dovetail.controls: SpinBox requires maxValue > minValue");
        assert(step > 0, "dovetail.controls: SpinBox.step must be positive");
        assert(decimals >= 0 && decimals <= 6,
                "dovetail.controls: SpinBox.decimals must be in 0..6");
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
