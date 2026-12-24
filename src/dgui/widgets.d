/**
 * Built-in widgets for dgui.
 *
 * Widgets are lightweight descriptions created by component `build`
 * functions and reconciled by the UI runtime. Layout widgets map to the
 * `dgui.layout` nodes; visual widgets resolve colors, typography, and metrics
 * from the active `Theme`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.widgets;

import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerEvent, WheelEvent;
import dgui.geometry : Constraints, Insets, Mat2D, Rect, Size, Vec2;
import dgui.render.displaylist : DisplayList;
import dgui.text : ShapedText, shapeText;
import dgui.theme : TextRole, Theme;
import dgui.ui : Element, RenderElement, UiRuntime, Widget;
import std.math : PI;

import layout = dgui.layout;
import dgui.layout : LayoutNode;
public import dgui.layout : Alignment, Axis, CrossAxisAlignment,
    MainAxisAlignment, MainAxisSize, StackFit;

/// Visual variants for {@link Button}.
enum ButtonStyle
{
    /// Filled accent button for the primary action.
    primary,
    /// Secondary/tonal button outlined against the surface.
    secondary,
}

/**
 * Horizontal flex container (maps to `dgui.layout.Row`).
 */
final class Row : Widget
{
    /// Child widgets in left-to-right order.
    Widget[] children;
    /// Fixed gap in logical pixels between children.
    double gap;
    /// Distribution of free horizontal space.
    MainAxisAlignment mainAxisAlignment;
    /// Vertical placement of each child.
    CrossAxisAlignment crossAxisAlignment;
    /// Whether the row fills available width or shrink-wraps.
    MainAxisSize mainAxisSize;

    /// Creates a row of `children`.
    this(Widget[] children = null, double gap = 0, MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start,
            CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.start,
            MainAxisSize mainAxisSize = MainAxisSize.max, string key = "")
    {
        super(key);
        this.children = children.dup;
        this.gap = gap;
        this.mainAxisAlignment = mainAxisAlignment;
        this.crossAxisAlignment = crossAxisAlignment;
        this.mainAxisSize = mainAxisSize;
    }

    /// Creates the row element.
    override Element createElement()
    {
        return new FlexElement(this, Axis.horizontal);
    }
}

/**
 * Vertical flex container (maps to `dgui.layout.Column`).
 */
final class Column : Widget
{
    /// Child widgets in top-to-bottom order.
    Widget[] children;
    /// Fixed gap in logical pixels between children.
    double gap;
    /// Distribution of free vertical space.
    MainAxisAlignment mainAxisAlignment;
    /// Horizontal placement of each child.
    CrossAxisAlignment crossAxisAlignment;
    /// Whether the column fills available height or shrink-wraps.
    MainAxisSize mainAxisSize;

    /// Creates a column of `children`.
    this(Widget[] children = null, double gap = 0, MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start,
            CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.start,
            MainAxisSize mainAxisSize = MainAxisSize.max, string key = "")
    {
        super(key);
        this.children = children.dup;
        this.gap = gap;
        this.mainAxisAlignment = mainAxisAlignment;
        this.crossAxisAlignment = crossAxisAlignment;
        this.mainAxisSize = mainAxisSize;
    }

    /// Creates the column element.
    override Element createElement()
    {
        return new FlexElement(this, Axis.vertical);
    }
}

/**
 * Adds space around a single child.
 */
final class Padding : Widget
{
    /// The wrapped child.
    Widget child;
    /// Space added on each side.
    Insets insets;

    /// Wraps `child` with `insets`.
    this(Widget child, Insets insets, string key = "")
    {
        assert(child !is null, "dgui.widgets: Padding requires a child");
        super(key);
        this.child = child;
        this.insets = insets;
    }

    /// Creates the padding element.
    override Element createElement()
    {
        return new PaddingElement(this);
    }
}

/**
 * Positions a single child within the available space.
 */
final class Align : Widget
{
    /// The wrapped child.
    Widget child;
    /// Where to place the child inside the available bounds.
    Alignment alignment;

    /// Wraps `child`; centers it by default.
    this(Widget child, Alignment alignment = Alignment.center, string key = "")
    {
        assert(child !is null, "dgui.widgets: Align requires a child");
        super(key);
        this.child = child;
        this.alignment = alignment;
    }

    /// Creates the align element.
    override Element createElement()
    {
        return new AlignElement(this);
    }
}

/**
 * An empty fixed-size spacer leaf.
 */
final class SizedBox : Widget
{
    /// Spacer width in logical pixels.
    double width;
    /// Spacer height in logical pixels.
    double height;

    /// Creates a spacer requesting `width` x `height` logical pixels.
    this(double width = 0, double height = 0, string key = "")
    {
        super(key);
        this.width = width;
        this.height = height;
    }

    /// Creates the spacer element.
    override Element createElement()
    {
        return new SizedBoxElement(this);
    }
}

/**
 * Makes its child flexible inside a {@link Row} or {@link Column}.
 */
final class Expanded : Widget
{
    /// The flexible child.
    Widget child;
    /// Share of remaining main-axis space; must be positive.
    double flex;

    /// Wraps `child` with a flex factor.
    this(Widget child, double flex = 1, string key = "")
    {
        assert(child !is null, "dgui.widgets: Expanded requires a child");
        assert(flex > 0, "dgui.widgets: Expanded flex must be positive");
        super(key);
        this.child = child;
        this.flex = flex;
    }

    /// Creates the expanded element.
    override Element createElement()
    {
        return new ExpandedElement(this);
    }
}

/**
 * Overlays children on top of each other.
 */
final class Stack : Widget
{
    /// Children in paint order (first at the bottom).
    Widget[] children;
    /// Placement of loose children.
    Alignment alignment;
    /// Whether children keep their size or fill the stack.
    StackFit fit;

    /// Creates a stack of `children`.
    this(Widget[] children = null, Alignment alignment = Alignment.topLeft,
            StackFit fit = StackFit.loose, string key = "")
    {
        super(key);
        this.children = children.dup;
        this.alignment = alignment;
        this.fit = fit;
    }

    /// Creates the stack element.
    override Element createElement()
    {
        return new StackElement(this);
    }
}

/**
 * Scroll offset state for a {@link ScrollView}.
 */
final class ScrollController
{
    /// Current scroll offset in logical pixels along the scroll axis.
    double offset = 0;
}

/**
 * Single-child scrollable viewport. Mouse wheel events scroll content along
 * the chosen axis; children are clipped to the viewport bounds.
 */
final class ScrollView : Widget
{
    /// The scrollable child.
    Widget child;
    /// Scroll direction.
    Axis axis;
    /// Optional external controller; when null the element keeps its own offset.
    ScrollController controller;

    /// Wraps `child` in a scroll viewport along `axis`.
    this(Widget child, Axis axis = Axis.vertical, ScrollController controller = null, string key = "")
    {
        assert(child !is null, "dgui.widgets: ScrollView requires a child");
        super(key);
        this.child = child;
        this.axis = axis;
        this.controller = controller;
    }

    /// Creates the scroll view element.
    override Element createElement()
    {
        return new ScrollViewElement(this);
    }
}

/**
 * Decorated single-child box: optional background fill, border stroke,
 * corner radius, and padding. Layout matches `Padding` around the child.
 */
final class Container : Widget
{
    /// The wrapped child.
    Widget child;
    /// Space between the border and the child.
    Insets padding;
    /// Background fill color; fully transparent (alpha 0) means no fill.
    Color background;
    /// Border color; fully transparent (alpha 0) means no border.
    Color border;
    /// Border stroke width in logical pixels.
    double borderWidth;
    /// Corner radius; a negative value uses `Theme.radius`.
    double radius;

    /// Wraps `child` in a decorated box.
    this(Widget child, Insets padding = Insets.init, Color background = Color(0, 0,
            0, 0), Color border = Color(0, 0, 0, 0), double borderWidth = 1,
            double radius = -1, string key = "")
    {
        assert(child !is null, "dgui.widgets: Container requires a child");
        super(key);
        this.child = child;
        this.padding = padding;
        this.background = background;
        this.border = border;
        this.borderWidth = borderWidth;
        this.radius = radius;
    }

    /// Creates the container element.
    override Element createElement()
    {
        return new ContainerElement(this);
    }
}

/**
 * Text label resolved from the active theme.
 */
final class Label : Widget
{
    /// Text to shape and draw.
    string text;
    /// Typography role (size and default color).
    TextRole role;
    /// Optional explicit text color. The default fully transparent color
    /// means "use the role's theme color".
    Color color;

    /// Creates a label with `text`.
    this(string text, TextRole role = TextRole.body, Color color = Color(0, 0, 0, 0), string key = "")
    {
        super(key);
        this.text = text;
        this.role = role;
        this.color = color;
    }

    /// Creates the label element.
    override Element createElement()
    {
        return new LabelElement(this);
    }
}

/**
 * Clickable button with a text label. Focusable via Tab and activatable with
 * Enter/Space. A null `onClick` renders the disabled state.
 */
final class Button : Widget
{
    /// Button text.
    string label;
    /// Callback invoked on click or keyboard activation.
    void delegate() onClick;
    /// Visual style variant.
    ButtonStyle style;

    /// Creates a button labeled `label`.
    this(string label, void delegate() onClick = null,
            ButtonStyle style = ButtonStyle.primary, string key = "")
    {
        super(key);
        this.label = label;
        this.onClick = onClick;
        this.style = style;
    }

    /// Creates the button element.
    override Element createElement()
    {
        return new ButtonElement(this);
    }
}

/**
 * Checkbox with an optional text label. Focusable via Tab; toggled by click
 * or Space. `value` is controlled by the parent (via `onChanged` + rebuild).
 */
final class Checkbox : Widget
{
    /// Label text; may be empty for a bare checkbox.
    string label;
    /// Whether the checkbox is checked.
    bool value;
    /// Called with the new value when the user toggles the checkbox.
    void delegate(bool) onChanged;

    /// Creates a checkbox in state `value` with optional `label`.
    this(string label, bool value, void delegate(bool) onChanged = null, string key = "")
    {
        super(key);
        this.label = label;
        this.value = value;
        this.onChanged = onChanged;
    }

    /// Creates the checkbox element.
    override Element createElement()
    {
        return new CheckboxElement(this);
    }
}

/// Horizontal divider line.
final class Divider : Widget
{
    /// Line thickness in logical pixels.
    double thickness;
    /// Optional explicit color; the default transparent color uses
    /// `ColorScheme.outline`.
    Color color;

    /// Creates a divider with `thickness` logical pixels.
    this(double thickness = 1, Color color = Color(0, 0, 0, 0), string key = "")
    {
        super(key);
        this.thickness = thickness;
        this.color = color;
    }

    /// Creates the divider element.
    override Element createElement()
    {
        return new DividerElement(this);
    }
}

/// Horizontal progress bar showing a value between 0 and 1.
final class ProgressBar : Widget
{
    /// Progress in the range 0..1 (clamped when painted).
    double value;
    /// Bar height in logical pixels.
    double height;

    /// Creates a progress bar with `value`.
    this(double value = 0, double height = 8, string key = "")
    {
        super(key);
        this.value = value;
        this.height = height;
    }

    /// Creates the progress bar element.
    override Element createElement()
    {
        return new ProgressBarElement(this);
    }
}

/**
 * Single-line editable text field with an optional placeholder.
 *
 * Controlled: `value` is rendered; edits (typing, Backspace/Delete, cursor
 * movement with arrows/Home/End) call `onChanged` with the proposed new
 * string. Update the parent state in `onChanged` to see the edit. Focusable
 * via click or Tab; a caret is drawn while focused.
 */
final class TextField : Widget
{
    /// Current text value.
    string value;
    /// Placeholder shown while `value` is empty.
    string placeholder;
    /// Called with the new text when the user edits the field.
    void delegate(string) onChanged;

    /// Creates a text field showing `value`.
    this(string value = "", string placeholder = "",
            void delegate(string) onChanged = null, string key = "")
    {
        super(key);
        this.value = value;
        this.placeholder = placeholder;
        this.onChanged = onChanged;
    }

    /// Creates the text field element.
    override Element createElement()
    {
        return new TextFieldElement(this);
    }
}

// ---------------------------------------------------------------------------
// Runtime elements and layout nodes
// ---------------------------------------------------------------------------

private abstract class MultiChildElement : RenderElement
{
    protected Element[] _children;

    this(Widget widget)
    {
        super(widget);
    }

    protected abstract Widget[] widgetChildren();

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _children = runtime.reconcileChildren(null, widgetChildren(), this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _children = runtime.reconcileChildren(_children, widgetChildren(), this);
    }

    override void unmount()
    {
        if (_children !is null)
        {
            foreach (child; _children)
            {
                if (child !is null)
                    child.unmount();
            }
            _children = null;
        }
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _children;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_children is null)
            return;
        foreach (child; _children)
        {
            if (child !is null)
                child.paint(list, theme);
        }
    }

    protected LayoutNode[] buildChildLayouts()
    {
        LayoutNode[] nodes;
        nodes.reserve(_children.length);
        foreach (child; _children)
        {
            auto node = child !is null ? child.buildLayout() : null;
            nodes ~= node !is null ? node : new layout.SizedBox(0, 0);
        }
        return nodes;
    }
}

private abstract class SingleChildElement : RenderElement
{
    protected Element _child;

    this(Widget widget)
    {
        super(widget);
    }

    protected abstract Widget childWidget();

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild(childWidget(), this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, childWidget(), this);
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

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }

    protected LayoutNode childLayout()
    {
        auto node = _child !is null ? _child.buildLayout() : null;
        return node !is null ? node : new layout.SizedBox(0, 0);
    }
}

private final class FlexElement : MultiChildElement
{
    private Axis _axis;

    this(Widget widget, Axis axis)
    {
        super(widget);
        _axis = axis;
    }

    override protected Widget[] widgetChildren()
    {
        if (auto row = cast(Row) widget)
            return row.children;
        return (cast(Column) widget).children;
    }

    override LayoutNode buildLayout()
    {
        auto nodes = buildChildLayouts();
        if (_axis == Axis.horizontal)
        {
            const w = cast(Row) widget;
            auto row = new layout.Row(nodes, w.gap);
            row.mainAxisAlignment = w.mainAxisAlignment;
            row.crossAxisAlignment = w.crossAxisAlignment;
            row.mainAxisSize = w.mainAxisSize;
            _layoutNode = row;
        }
        else
        {
            const w = cast(Column) widget;
            auto column = new layout.Column(nodes, w.gap);
            column.mainAxisAlignment = w.mainAxisAlignment;
            column.crossAxisAlignment = w.crossAxisAlignment;
            column.mainAxisSize = w.mainAxisSize;
            _layoutNode = column;
        }
        return _layoutNode;
    }
}

private final class StackElement : MultiChildElement
{
    this(Stack widget)
    {
        super(widget);
    }

    override protected Widget[] widgetChildren()
    {
        return (cast(Stack) widget).children;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Stack) widget;
        auto stack = new layout.Stack(buildChildLayouts());
        stack.alignment = w.alignment;
        stack.fit = w.fit;
        _layoutNode = stack;
        return _layoutNode;
    }
}

private final class PaddingElement : SingleChildElement
{
    this(Padding widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Padding) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Padding) widget;
        _layoutNode = new layout.Padding(childLayout(), w.insets);
        return _layoutNode;
    }
}

private final class AlignElement : SingleChildElement
{
    this(Align widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Align) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Align) widget;
        _layoutNode = new layout.Align(childLayout(), w.alignment);
        return _layoutNode;
    }
}

private final class ExpandedElement : SingleChildElement
{
    this(Expanded widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Expanded) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Expanded) widget;
        _layoutNode = new layout.Expanded(childLayout(), w.flex);
        return _layoutNode;
    }
}

private final class SizedBoxElement : RenderElement
{
    this(SizedBox widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        const w = cast(SizedBox) widget;
        _layoutNode = new layout.SizedBox(w.width, w.height);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
    }
}

private final class ContainerElement : SingleChildElement
{
    this(Container widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Container) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Container) widget;
        _layoutNode = new layout.Padding(childLayout(), w.padding);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Container) widget;
        const double radius = w.radius >= 0 ? w.radius : theme.radius;
        const rect = bounds;
        if (w.background.a > 0)
            list.fillRoundedRect(rect, radius, Paint.solid(w.background));
        if (w.border.a > 0 && w.borderWidth > 0)
            list.strokeRoundedRect(rect, radius, Paint.solid(w.border), w.borderWidth);
        super.paint(list, theme);
    }
}

private final class ScrollViewElement : SingleChildElement
{
    private layout.Scroll _scrollNode;
    private double _offset = 0;

    this(ScrollView widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(ScrollView) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(ScrollView) widget;
        _scrollNode = new layout.Scroll(childLayout(), w.axis);
        _scrollNode.scrollOffset = w.controller !is null ? w.controller.offset : _offset;
        _layoutNode = _scrollNode;
        return _layoutNode;
    }

    override Element hitTest(Vec2 point)
    {
        if (_layoutNode is null || !bounds.contains(point))
            return null;
        if (_child !is null)
        {
            auto hit = _child.hitTest(point);
            if (hit !is null)
                return hit;
        }
        return this;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        list.pushClipRect(bounds);
        super.paint(list, theme);
        list.popClip();
    }

    override bool onWheel(WheelEvent ev)
    {
        if (_scrollNode is null)
            return false;
        auto w = cast(ScrollView) widget;
        const bool vertical = w.axis == Axis.vertical;
        const double viewportMain = vertical ? bounds.height : bounds.width;
        const content = _scrollNode.contentSize;
        const double contentMain = vertical ? content.height : content.width;
        const double maxOffset = contentMain > viewportMain ? contentMain - viewportMain : 0;
        const double current = w.controller !is null ? w.controller.offset : _offset;
        const double delta = vertical ? ev.delta.y : ev.delta.x;
        double next = current + delta;
        if (next < 0)
            next = 0;
        if (next > maxOffset)
            next = maxOffset;
        if (next != current)
        {
            if (w.controller !is null)
                w.controller.offset = next;
            else
                _offset = next;
            requestPump();
        }
        return maxOffset > 0;
    }
}

private Color labelColor(Theme theme, TextRole role, Color custom)
{
    if (custom.a > 0)
        return custom;
    return role == TextRole.caption ? theme.colors.onSurfaceVariant : theme.colors.onSurface;
}

private final class LabelNode : layout.LayoutNode
{
    private LabelElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(LabelElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(Label) _owner.widget;
        const double maxWidth = constraints.maxWidth > 0 ? constraints.maxWidth : 1;
        shaped = shapeText(_theme.textStyle(w.role), w.text, maxWidth);
        return constraints.constrain(Size(shaped.width, shaped.height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }

}

private final class LabelElement : RenderElement
{
    this(Label widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new LabelNode(this, runtime.theme);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(LabelNode) _layoutNode;
        if (node is null || node.shaped.empty)
            return;
        const w = cast(Label) widget;
        list.drawText(node.shaped, Vec2(bounds.x, bounds.y),
                Paint.solid(labelColor(theme, w.role, w.color)));
    }
}

private final class ButtonNode : layout.LayoutNode
{
    private ButtonElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(ButtonElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(Button) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        double width = shaped.width + 32;
        double height = shaped.height + 20;
        if (height < _theme.controlHeight)
            height = _theme.controlHeight;
        if (width < 72)
            width = 72;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class ButtonElement : RenderElement
{
    private bool _pressed;
    private bool _focused;

    this(Button widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Button) widget).onClick !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ButtonNode(this, runtime.theme);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(ButtonNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Button) widget;
        const colors = theme.colors;
        const bool enabled = w.onClick !is null;
        Color fillColor;
        Color textColor;
        if (w.style == ButtonStyle.primary)
        {
            fillColor = enabled ? colors.primary : colors.surfaceVariant;
            textColor = enabled ? colors.onPrimary : colors.onSurfaceVariant.withAlpha(0.5f);
        }
        else
        {
            fillColor = colors.surfaceVariant;
            textColor = enabled ? colors.onSurface : colors.onSurfaceVariant.withAlpha(0.5f);
        }
        const rect = bounds;
        const double radius = theme.radius;
        list.fillRoundedRect(rect, radius, Paint.solid(fillColor));
        if (w.style == ButtonStyle.secondary)
            list.strokeRoundedRect(rect, radius, Paint.solid(colors.outline.withAlpha(0.7f)), 1);
        if (_pressed && enabled)
            list.fillRoundedRect(rect, radius, Paint.solid(Color(0, 0, 0, 0.08f)));
        if (_focused && enabled)
        {
            const Color ring = w.style == ButtonStyle.primary
                ? colors.onPrimary.withAlpha(0.85f) : colors.primary;
            list.strokeRoundedRect(Rect(rect.x + 2, rect.y + 2, rect.width - 4,
                    rect.height - 4), radius > 2 ? radius - 1 : radius, Paint.solid(ring), 2);
        }
        if (!node.shaped.empty)
        {
            const double textX = rect.x + (rect.width - node.shaped.width) / 2;
            const double textY = rect.y + (rect.height - node.shaped.height) / 2;
            list.drawText(node.shaped, Vec2(textX, textY), Paint.solid(textColor));
        }
    }

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        requestPump();
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if ((cast(Button) widget).onClick is null || !bounds.contains(ev.position))
            return false;
        _pressed = true;
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        if (!_pressed)
            return false;
        _pressed = false;
        requestPump();
        const w = cast(Button) widget;
        if (bounds.contains(ev.position) && w.onClick !is null)
            w.onClick();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        if (!_pressed)
            return false;
        _pressed = false;
        requestPump();
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        const w = cast(Button) widget;
        if (ev.action == KeyAction.press && (ev.key == Key.enter
                || ev.key == Key.space) && w.onClick !is null)
        {
            w.onClick();
            return true;
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.enter || ev.key == Key.space;
    }
}

private final class CheckboxNode : layout.LayoutNode
{
    private CheckboxElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(CheckboxElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(Checkbox) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        double width = 20;
        double height = 20;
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

private final class CheckboxElement : RenderElement
{
    private bool _pressed;
    private bool _focused;

    this(Checkbox widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Checkbox) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new CheckboxNode(this, runtime.theme);
        return _layoutNode;
    }

    private void toggle()
    {
        const w = cast(Checkbox) widget;
        if (w.onChanged !is null)
            w.onChanged(!w.value);
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(CheckboxNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Checkbox) widget;
        const colors = theme.colors;
        const rect = bounds;
        const double boxX = rect.x;
        const double boxY = rect.y + (rect.height - 20) / 2;
        const double cx = boxX + 10;
        const double cy = boxY + 10;
        if (w.value)
        {
            list.fillRoundedRect(Rect(boxX, boxY, 20, 20), 4, Paint.solid(colors.primary));
            // Check mark: short "\" stroke on the left and a longer "/" stroke
            // on the right meeting at the bottom vertex.
            list.pushTransform(Mat2D.translation(cx - 3.0, cy + 1.4) * Mat2D.rotation(-PI / 4));
            list.fillRoundedRect(Rect(-1.5, -4, 3, 8), 1.5, Paint.solid(colors.onPrimary));
            list.popTransform();
            list.pushTransform(Mat2D.translation(cx + 3.7, cy + 0.3) * Mat2D.rotation(PI / 4));
            list.fillRoundedRect(Rect(-1.5, -5.5, 3, 11), 1.5, Paint.solid(colors.onPrimary));
            list.popTransform();
        }
        else
        {
            list.fillRoundedRect(Rect(boxX, boxY, 20, 20), 4, Paint.solid(colors.surface));
            list.strokeRoundedRect(Rect(boxX, boxY, 20, 20), 4,
                    Paint.solid(_focused ? colors.primary : colors.outline), 1.5);
        }
        if (_focused)
            list.strokeRoundedRect(Rect(boxX - 2, boxY - 2, 24, 24), 6,
                    Paint.solid(colors.primary), 2);
        if (!node.shaped.empty)
        {
            const double textX = boxX + 30;
            const double textY = rect.y + (rect.height - node.shaped.height) / 2;
            list.drawText(node.shaped, Vec2(textX, textY), Paint.solid(colors.onSurface));
        }
    }

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        requestPump();
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if ((cast(Checkbox) widget).onChanged is null || !bounds.contains(ev.position))
            return false;
        _pressed = true;
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        if (!_pressed)
            return false;
        _pressed = false;
        if (bounds.contains(ev.position))
            toggle();
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        _pressed = false;
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.press && ev.key == Key.space
                && (cast(Checkbox) widget).onChanged !is null)
        {
            toggle();
            return true;
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.space;
    }
}

private final class DividerNode : layout.LayoutNode
{
    private DividerElement _owner;

    this(DividerElement owner)
    {
        _owner = owner;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(Divider) _owner.widget;
        const double width = constraints.maxWidth != double.infinity
            ? constraints.maxWidth : constraints.minWidth;
        return constraints.constrain(Size(width, w.thickness));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class DividerElement : RenderElement
{
    this(Divider widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new DividerNode(this);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Divider) widget;
        const colors = theme.colors;
        const Color color = w.color.a > 0 ? w.color : colors.outline.withAlpha(0.6f);
        const rect = bounds;
        list.fillRect(Rect(rect.x, rect.y, rect.width, rect.height), Paint.solid(color));
    }
}

private final class ProgressBarNode : layout.LayoutNode
{
    private ProgressBarElement _owner;

    this(ProgressBarElement owner)
    {
        _owner = owner;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(ProgressBar) _owner.widget;
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 120;
        return constraints.constrain(Size(width, w.height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class ProgressBarElement : RenderElement
{
    this(ProgressBar widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new ProgressBarNode(this);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(ProgressBar) widget;
        const colors = theme.colors;
        const rect = bounds;
        if (rect.width <= 0 || rect.height <= 0)
            return;
        const double radius = rect.height / 2;
        list.fillRoundedRect(rect, radius, Paint.solid(colors.outline.withAlpha(0.45f)));
        double value = w.value;
        if (value < 0)
            value = 0;
        if (value > 1)
            value = 1;
        if (value > 0)
        {
            const double fillWidth = rect.width * value;
            const double fillRadius = fillWidth < rect.height ? fillWidth / 2 : radius;
            list.fillRoundedRect(Rect(rect.x, rect.y, fillWidth, rect.height),
                    fillRadius, Paint.solid(colors.primary));
        }
    }
}

private final class TextFieldNode : layout.LayoutNode
{
    private TextFieldElement _owner;
    private Theme _theme;
    ShapedText shaped;
    ShapedText placeholder;

    this(TextFieldElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const w = cast(TextField) _owner.widget;
        auto style = _theme.textStyle(TextRole.body);
        shaped = shapeText(style, w.value, double.infinity);
        placeholder = shapeText(style, w.placeholder, double.infinity);
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 220;
        double height = _theme.controlHeight;
        if (height < shaped.height + 16)
            height = shaped.height + 16;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private size_t previousCodepoint(string text, size_t index)
{
    if (index == 0)
        return 0;
    size_t i = index - 1;
    while (i > 0 && (cast(ubyte) text[i] & 0xC0) == 0x80)
        i--;
    return i;
}

private size_t nextCodepoint(string text, size_t index)
{
    if (index >= text.length)
        return text.length;
    size_t i = index + 1;
    while (i < text.length && (cast(ubyte) text[i] & 0xC0) == 0x80)
        i++;
    return i;
}

private size_t clampCodepoint(string text, size_t index)
{
    if (index > text.length)
        index = text.length;
    while (index > 0 && index < text.length && (cast(ubyte) text[index] & 0xC0) == 0x80)
        index--;
    return index;
}

private final class TextFieldElement : RenderElement
{
    private size_t _cursor;
    private bool _focused;

    this(TextField widget)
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
        _cursor = (cast(TextField) widget).value.length;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _cursor = clampCodepoint((cast(TextField) widget).value, _cursor);
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TextFieldNode(this, runtime.theme);
        return _layoutNode;
    }

    private void emitChanged(string newText)
    {
        const w = cast(TextField) widget;
        if (w.onChanged !is null)
            w.onChanged(newText);
        requestPump();
    }

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        if (focused)
            _cursor = (cast(TextField) widget).value.length;
        requestPump();
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position))
            return false;
        runtime.focus.requestFocus(this);
        _cursor = (cast(TextField) widget).value.length;
        requestPump();
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        const w = cast(TextField) widget;
        const string text = w.value;
        switch (ev.key)
        {
        case Key.backspace:
            if (w.onChanged is null)
                return false;
            if (_cursor == 0)
                return true;
            {
                const size_t previous = previousCodepoint(text, _cursor);
                const string updated = text[0 .. previous] ~ text[_cursor .. $];
                _cursor = previous;
                emitChanged(updated);
            }
            return true;
        case Key.deleteKey:
            if (w.onChanged is null)
                return false;
            if (_cursor >= text.length)
                return true;
            {
                const size_t next = nextCodepoint(text, _cursor);
                const string updated = text[0 .. _cursor] ~ text[next .. $];
                emitChanged(updated);
            }
            return true;
        case Key.left:
            if (_cursor > 0)
            {
                _cursor = previousCodepoint(text, _cursor);
                requestPump();
            }
            return true;
        case Key.right:
            if (_cursor < text.length)
            {
                _cursor = nextCodepoint(text, _cursor);
                requestPump();
            }
            return true;
        case Key.home:
            _cursor = 0;
            requestPump();
            return true;
        case Key.end:
            _cursor = text.length;
            requestPump();
            return true;
        default:
            return false;
        }
    }

    override bool onTextInput(string text)
    {
        if (text.length == 0)
            return false;
        const w = cast(TextField) widget;
        if (w.onChanged is null)
            return false;
        const size_t cursor = clampCodepoint(w.value, _cursor);
        const string updated = w.value[0 .. cursor] ~ text ~ w.value[cursor .. $];
        _cursor = cursor + text.length;
        emitChanged(updated);
        return true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(TextFieldNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(TextField) widget;
        const colors = theme.colors;
        const rect = bounds;
        const double radius = theme.radius;
        list.fillRoundedRect(rect, radius, Paint.solid(colors.surface));
        list.strokeRoundedRect(rect, radius, Paint.solid(_focused
                ? colors.primary : colors.outline), _focused ? 2.0 : 1.0);

        const double padX = 12;
        const double innerX = rect.x + padX;
        const double innerWidth = rect.width - 2 * padX;
        if (innerWidth <= 0)
            return;
        list.pushClipRect(Rect(innerX, rect.y + 2, innerWidth, rect.height - 4));
        if (w.value.length == 0)
        {
            if (!node.placeholder.empty)
            {
                const double placeholderY = rect.y + (rect.height - node.placeholder.height) / 2;
                list.drawText(node.placeholder, Vec2(innerX, placeholderY),
                        Paint.solid(colors.onSurfaceVariant.withAlpha(0.7f)));
            }
        }
        else if (!node.shaped.empty)
        {
            const double textY = rect.y + (rect.height - node.shaped.height) / 2;
            list.drawText(node.shaped, Vec2(innerX, textY), Paint.solid(colors.onSurface));
        }
        if (_focused)
        {
            const size_t cursor = clampCodepoint(w.value, _cursor);
            auto style = theme.textStyle(TextRole.body);
            const prefix = shapeText(style, w.value[0 .. cursor], double.infinity);
            const double caretX = innerX + prefix.width;
            const double lineHeight = style.font.lineHeight(style.size);
            const double caretTop = rect.y + (rect.height - lineHeight) / 2;
            list.fillRect(Rect(caretX, caretTop, 1.5, lineHeight), Paint.solid(colors.primary));
        }
        list.popClip();
    }
}
