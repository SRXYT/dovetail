/**
 * Built-in widgets for Dovetail.
 *
 * Widgets are lightweight descriptions created by component `build`
 * functions and reconciled by the UI runtime. Layout widgets map to the
 * `dovetail.layout` nodes; visual widgets resolve colors, typography, and metrics
 * from the active `Theme`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.widgets;

import dovetail.animation : AnimationController, Easing, Transition;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerEvent, PointerButton, WheelEvent;
import dovetail.geometry : Constraints, Insets, Rect, Size, Vec2;
import dovetail.icons : drawIcon, drawSpinner, IconName;
import dovetail.menus : paintFloating;
import dovetail.platform : CursorShape;
import dovetail.reactive : Subscription;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontStyle, FontWeight, ShapedText, shapeText;
import dovetail.theme : Elevation, TextRole, Theme;
import dovetail.ui : Element, RenderElement, SemanticRole, SingleChildElement, UiRuntime, Widget;
import std.conv : to;
import std.format : format;

import layout = dovetail.layout;
import dovetail.layout : LayoutNode;
public import dovetail.textfield;
public import dovetail.layout : Alignment, Axis, CrossAxisAlignment,
    MainAxisAlignment, MainAxisSize, StackFit;

/// Visual variants for {@link Button}.
enum ButtonStyle
{
    /// Filled accent button for the primary action.
    primary,
    /// Secondary/tonal button outlined against the surface.
    secondary,
    /// Text without a background until hovered.
    ghost,
    /// Like `ghost` in the normal text color, for menus and toolbars.
    plain,
    /// Filled button for destructive actions.
    danger,
}

/// Size variants for {@link Button}.
enum ButtonSize
{
    /// Compact, for toolbars and toasts.
    small,
    /// Default height, `Theme.controlHeight`.
    medium,
    /// Prominent, for a page's main action.
    large,
}

/**
 * Horizontal flex container (maps to `dovetail.layout.Row`).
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
 * Vertical flex container (maps to `dovetail.layout.Column`).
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
        assert(child !is null, "dovetail.widgets: Padding requires a child");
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
        assert(child !is null, "dovetail.widgets: Align requires a child");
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
 * Fixed-size box: an empty spacer when `child` is null, or a wrapper that
 * constrains its child where `width`/`height` are positive.
 */
final class SizedBox : Widget
{
    /// Requested width in logical pixels (0 leaves width unconstrained).
    double width;
    /// Requested height in logical pixels (0 leaves height unconstrained).
    double height;
    /// Optional wrapped child; null makes this an empty spacer.
    Widget child;

    /// Creates a spacer requesting `width` x `height` logical pixels.
    this(double width = 0, double height = 0, string key = "")
    {
        super(key);
        this.width = width;
        this.height = height;
    }

    /// Creates a fixed-size wrapper around `child`.
    this(Widget child, double width, double height, string key = "")
    {
        assert(child !is null, "dovetail.widgets: SizedBox wrapper requires a child");
        super(key);
        this.child = child;
        this.width = width;
        this.height = height;
    }

    /// Creates the box element.
    override Element createElement()
    {
        return new SizedBoxElement(this);
    }
}

/// Flexible empty space inside a Row or Column (equivalent to an Expanded spacer).
final class Spacer : Widget
{
    /// Share of remaining main-axis space; must be positive.
    double flex;

    /// Creates a spacer with flex factor `flex`.
    this(double flex = 1, string key = "")
    {
        assert(flex > 0, "dovetail.widgets: Spacer.flex must be positive");
        super(key);
        this.flex = flex;
    }

    /// Creates the spacer element.
    override Element createElement()
    {
        return new SpacerElement(this);
    }
}

/**
 * Flow layout: places children left to right and wraps to new lines when the
 * next child would exceed the available width.
 */
final class Wrap : Widget
{
    /// Children in flow order.
    Widget[] children;
    /// Horizontal gap between items on a line.
    double spacing;
    /// Vertical gap between lines.
    double runSpacing;

    /// Creates a wrapping layout around `children`.
    this(Widget[] children = null, double spacing = 8, double runSpacing = 8, string key = "")
    {
        super(key);
        this.children = children.dup;
        this.spacing = spacing;
        this.runSpacing = runSpacing;
    }

    /// Creates the wrap element.
    override Element createElement()
    {
        return new WrapElement(this);
    }
}

/**
 * Uniform-column grid layout: columns share the available width and rows take
 * the height of their tallest child.
 */
final class Grid : Widget
{
    /// Children in row-major order.
    Widget[] children;
    /// Number of columns; must be positive.
    int columns;
    /// Gap between columns.
    double columnGap;
    /// Gap between rows.
    double rowGap;

    /// Creates a grid with `columns` columns around `children`.
    this(Widget[] children = null, int columns = 2, double columnGap = 12,
            double rowGap = 12, string key = "")
    {
        assert(columns > 0, "dovetail.widgets: Grid.columns must be positive");
        super(key);
        this.children = children.dup;
        this.columns = columns;
        this.columnGap = columnGap;
        this.rowGap = rowGap;
    }

    /// Creates the grid element.
    override Element createElement()
    {
        return new GridElement(this);
    }
}

/// Applies extra minimum/maximum size constraints around a child widget.
final class ConstrainedBox : Widget
{
    /// Wrapped child.
    Widget child;
    /// Minimum width in logical pixels.
    double minWidth;
    /// Maximum width in logical pixels.
    double maxWidth;
    /// Minimum height in logical pixels.
    double minHeight;
    /// Maximum height in logical pixels.
    double maxHeight;

    /// Wraps `child` with the given constraint bounds.
    this(Widget child, double minWidth = 0, double maxWidth = double.infinity,
            double minHeight = 0, double maxHeight = double.infinity, string key = "")
    {
        assert(child !is null, "dovetail.widgets: ConstrainedBox requires a child");
        assert(minWidth >= 0 && maxWidth >= minWidth, "dovetail.widgets: invalid width constraints");
        assert(minHeight >= 0 && maxHeight >= minHeight,
                "dovetail.widgets: invalid height constraints");
        super(key);
        this.child = child;
        this.minWidth = minWidth;
        this.maxWidth = maxWidth;
        this.minHeight = minHeight;
        this.maxHeight = maxHeight;
    }

    /// Creates the constrained box element.
    override Element createElement()
    {
        return new ConstrainedBoxElement(this);
    }
}

/// Sizes its child to a fixed width/height `ratio` fitting inside constraints.
final class AspectRatio : Widget
{
    /// Wrapped child.
    Widget child;
    /// Width divided by height; must be positive.
    double ratio;

    /// Wraps `child` at `ratio`.
    this(Widget child, double ratio, string key = "")
    {
        assert(child !is null, "dovetail.widgets: AspectRatio requires a child");
        assert(ratio > 0, "dovetail.widgets: AspectRatio.ratio must be positive");
        super(key);
        this.child = child;
        this.ratio = ratio;
    }

    /// Creates the aspect-ratio element.
    override Element createElement()
    {
        return new AspectRatioElement(this);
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
        assert(child !is null, "dovetail.widgets: Expanded requires a child");
        assert(flex > 0, "dovetail.widgets: Expanded flex must be positive");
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
 * Scroll offset state for a {@link ScrollView} or {@link ListView}. Supports
 * direct jumps and eased programmatic animations driven by the UI runtime.
 */
final class ScrollController
{
    /// Current scroll offset in logical pixels along the scroll axis.
    double offset = 0;
    /// Maximum offset reported by the attached scrollable in the latest layout.
    double maxOffset = 0;
    /// Scrollable content extent along the scroll axis (latest layout).
    double contentExtent = 0;
    /// Viewport extent along the scroll axis (latest layout).
    double viewportExtent = 0;

    private AnimationController _animation;
    private Subscription _animationSubscription;

    /// True while an `animateTo` transition is running.
    @property bool isAnimating() const
    {
        return _animation !is null && _animation.isAnimating;
    }

    /// Stops any programmatic scroll animation without changing the offset.
    void stopAnimation()
    {
        if (_animation !is null)
            _animation.stop();
        if (_animationSubscription !is null)
        {
            _animationSubscription.dispose();
            _animationSubscription = null;
        }
        _animation = null;
    }

    /// Immediately sets the scroll offset (clamped to `[0, maxOffset]` when known).
    void jumpTo(double target)
    {
        stopAnimation();
        if (target < 0)
            target = 0;
        if (maxOffset > 0 && target > maxOffset)
            target = maxOffset;
        offset = target;
    }

    /**
     * Animates the scroll offset to `target` over `durationSeconds`, using
     * `easing`. The controller is registered with `runtime` so `App` and
     * `WidgetTester.pump(elapsedSeconds)` drive it.
     */
    void animateTo(double target, UiRuntime runtime, double durationSeconds = 0.25,
            Easing easing = Easing.easeOutCubic)
    {
        assert(runtime !is null, "dovetail.widgets: ScrollController.animateTo requires a runtime");
        stopAnimation();
        if (target < 0)
            target = 0;
        if (maxOffset > 0 && target > maxOffset)
            target = maxOffset;
        const double from = offset;
        if (!(durationSeconds > 0) || from == target)
        {
            offset = target;
            return;
        }
        auto animation = new AnimationController(durationSeconds, easing);
        _animation = animation;
        _animationSubscription = animation.value.listen((double t) {
            offset = from + (target - from) * t;
        });
        runtime.animateOnce(animation);
        animation.forward();
    }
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
        assert(child !is null, "dovetail.widgets: ScrollView requires a child");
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
        assert(child !is null, "dovetail.widgets: Container requires a child");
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
 * Raised panel around a child: theme background, hairline border and the
 * shadow of its elevation. Dialogs, drawers and toasts are built on it.
 */
final class Surface : Widget
{
    /// The wrapped child.
    Widget child;
    /// Space between the edge and the child.
    Insets padding;
    /// Corner radius; a negative value uses `Theme.radius`.
    double radius;
    /// Selects the shadow.
    Elevation elevation;

    /// Wraps `child` in a raised panel.
    this(Widget child, Insets padding = Insets.all(16), double radius = -1,
            Elevation elevation = Elevation.low, string key = "")
    {
        assert(child !is null, "dovetail.widgets: Surface requires a child");
        super(key);
        this.child = child;
        this.padding = padding;
        this.radius = radius;
        this.elevation = elevation;
    }

    /// Creates the surface element.
    override Element createElement()
    {
        return new SurfaceElement(this);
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
    /// Requested weight variant resolved through the theme's font book.
    FontWeight weight;
    /// Requested slant variant resolved through the theme's font book.
    FontStyle fontStyle;

    /// Creates a label with `text`.
    this(string text, TextRole role = TextRole.body, Color color = Color(0, 0, 0, 0), string key = "")
    {
        super(key);
        this.text = text;
        this.role = role;
        this.color = color;
        weight = FontWeight.regular;
        fontStyle = FontStyle.normal;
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
    /// Height and padding variant.
    ButtonSize size = ButtonSize.medium;
    /// Optional icon before the label; alone when the label is empty.
    IconName icon;
    /// Shows a spinner instead of the icon and ignores clicks.
    bool loading;
    /// Leaves the focus where it is when clicked. For toolbars and menus, whose
    /// commands apply to what has the focus.
    bool keepsFocus;
    /// Gets the focus when the dialog it is in opens, so Enter activates it.
    bool autofocus;
    /// Requested label weight resolved through the theme's font book.
    FontWeight weight;
    /// Requested label slant resolved through the theme's font book.
    FontStyle fontStyle;

    /// Creates a button labeled `label`.
    this(string label, void delegate() onClick = null,
            ButtonStyle style = ButtonStyle.primary, string key = "")
    {
        super(key);
        this.label = label;
        this.onClick = onClick;
        this.style = style;
        weight = FontWeight.medium;
        fontStyle = FontStyle.normal;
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
    /// Helper caption shown below the checkbox when there is no error.
    string helperText;
    /// Explicit error caption shown below the checkbox.
    string errorText;
    /// Optional validator returning an error message or an empty string.
    string delegate(bool) validator;
    /// Shows a dash for "partly selected"; the next toggle checks the box.
    bool indeterminate;

    /// Creates a checkbox in state `value` with optional `label`.
    this(string label, bool value, void delegate(bool) onChanged = null, string key = "")
    {
        super(key);
        this.label = label;
        this.value = value;
        this.onChanged = onChanged;
        helperText = "";
        errorText = "";
        validator = null;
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
    /// Shows ongoing work of unknown length instead of `value`.
    bool indeterminate;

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
    private Element _child;

    this(SizedBox widget)
    {
        super(widget);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        auto w = cast(SizedBox) widget;
        if (w.child !is null)
            _child = runtime.mountChild(w.child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        auto w = cast(SizedBox) widget;
        if (w.child !is null)
            _child = runtime.reconcileChild(_child, w.child, this);
        else if (_child !is null)
        {
            _child.unmount();
            _child = null;
        }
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
        auto w = cast(SizedBox) widget;
        if (w.child !is null)
        {
            auto node = _child !is null ? _child.buildLayout() : null;
            _layoutNode = new layout.SizedBox(node !is null ? node
                    : new layout.SizedBox(0, 0), w.width, w.height);
        }
        else
            _layoutNode = new layout.SizedBox(w.width, w.height);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }
}

private final class SpacerElement : RenderElement
{
    this(Spacer widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Spacer) widget;
        _layoutNode = new layout.Expanded(new layout.SizedBox(0, 0), w.flex);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        cast(void) list;
        cast(void) theme;
    }
}

private final class WrapElement : MultiChildElement
{
    this(Wrap widget)
    {
        super(widget);
    }

    override protected Widget[] widgetChildren()
    {
        return (cast(Wrap) widget).children;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Wrap) widget;
        auto wrap = new layout.Wrap(buildChildLayouts(), w.spacing, w.runSpacing);
        _layoutNode = wrap;
        return _layoutNode;
    }
}

private final class GridElement : MultiChildElement
{
    this(Grid widget)
    {
        super(widget);
    }

    override protected Widget[] widgetChildren()
    {
        return (cast(Grid) widget).children;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Grid) widget;
        auto grid = new layout.Grid(buildChildLayouts(), w.columns, w.columnGap, w.rowGap);
        _layoutNode = grid;
        return _layoutNode;
    }
}

private final class ConstrainedBoxElement : SingleChildElement
{
    this(ConstrainedBox widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(ConstrainedBox) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(ConstrainedBox) widget;
        _layoutNode = new layout.ConstrainedBox(childLayout(), w.minWidth,
                w.maxWidth, w.minHeight, w.maxHeight);
        return _layoutNode;
    }
}

private final class AspectRatioElement : SingleChildElement
{
    this(AspectRatio widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(AspectRatio) widget).child;
    }

    override LayoutNode buildLayout()
    {
        const w = cast(AspectRatio) widget;
        _layoutNode = new layout.AspectRatio(childLayout(), w.ratio);
        return _layoutNode;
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

private final class SurfaceElement : SingleChildElement
{
    this(Surface widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Surface) widget).child;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new layout.Padding(childLayout(), (cast(Surface) widget).padding);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Surface) widget;
        paintFloating(list, theme, bounds, w.radius >= 0 ? w.radius : theme.radius, w.elevation);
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

    @property override bool canFocus() const
    {
        return true;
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

    private double currentOffset()
    {
        const w = cast(ScrollView) widget;
        return w.controller !is null ? w.controller.offset : _offset;
    }

    private void setOffset(double value)
    {
        auto w = cast(ScrollView) widget;
        if (value < 0)
            value = 0;
        if (_scrollNode !is null && value > _scrollNode.maxOffset)
            value = _scrollNode.maxOffset;
        if (w.controller !is null)
            w.controller.offset = value;
        else
            _offset = value;
        requestPump();
    }

    private double maxOffset()
    {
        return _scrollNode !is null ? _scrollNode.maxOffset : 0;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        const double page = _scrollNode !is null ? _scrollNode.viewportExtent * 0.9 : 100;
        const double step = 48;
        double delta;
        switch (ev.key)
        {
        case Key.pageUp:
            delta = -page;
            break;
        case Key.pageDown:
            delta = page;
            break;
        case Key.up:
            delta = -step;
            break;
        case Key.down:
            delta = step;
            break;
        case Key.home:
            setOffset(0);
            return true;
        case Key.end:
            setOffset(maxOffset());
            return true;
        default:
            return false;
        }
        setOffset(currentOffset() + delta);
        return true;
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
        auto w = cast(ScrollView) widget;
        if (w.controller !is null && _scrollNode !is null)
        {
            const content = _scrollNode.contentSize;
            const bool vertical = w.axis == Axis.vertical;
            w.controller.contentExtent = vertical ? content.height : content.width;
            w.controller.viewportExtent = vertical ? bounds.height : bounds.width;
            w.controller.maxOffset = _scrollNode.maxOffset;
        }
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
        if (next == current)
            return false;
        if (w.controller !is null)
            w.controller.offset = next;
        else
            _offset = next;
        requestPump();
        return true;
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
        shaped = shapeText(_theme.textStyle(w.role, w.weight, w.fontStyle), w.text, maxWidth);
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
    double iconSize = 0;
    double gap = 0;

    this(ButtonElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Button) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label, w.weight,
                w.fontStyle), w.label, double.infinity);
        double height = _theme.controlHeight;
        double padding = 16;
        double minWidth = 72;
        iconSize = 18;
        if (w.size == ButtonSize.small)
        {
            height -= 10;
            padding = 10;
            minWidth = 0;
            iconSize = 16;
        }
        else if (w.size == ButtonSize.large)
        {
            height += 8;
            padding = 22;
            iconSize = 20;
        }
        if (height < shaped.height + 8)
            height = shaped.height + 8;
        if (w.icon == IconName.none && !w.loading)
            iconSize = 0;
        gap = iconSize > 0 && !shaped.empty ? 8 : 0;
        double width = shaped.width + iconSize + gap + 2 * padding;
        if (shaped.empty)
            width = height;
        else if (width < minWidth)
            width = minWidth;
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

    this(Button widget)
    {
        super(widget);
    }

    @property override bool focusesOnPress() const
    {
        return !(cast(Button) widget).keepsFocus;
    }

    @property override bool autofocus() const
    {
        return (cast(Button) widget).autofocus;
    }

    @property override bool canFocus() const
    {
        return (cast(Button) widget).onClick !is null;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.button;
    }

    @property override string semanticLabel() const
    {
        const w = cast(Button) widget;
        return w.label.length > 0 || w.icon == IconName.none ? w.label : w.icon.to!string;
    }

    @property override bool semanticEnabled() const
    {
        return active;
    }

    /// False while disabled or loading.
    private @property bool active() const
    {
        const w = cast(Button) widget;
        return w.onClick !is null && !w.loading;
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
        const rect = bounds;
        const double radius = theme.radius;
        const bool filled = w.style == ButtonStyle.primary || w.style == ButtonStyle.danger;
        Color textColor = enabled ? colors.onSurface : colors.disabled;
        const double hover = active ? hoverAmount : 0;
        if (filled)
        {
            Color fill = colors.surfaceVariant;
            if (enabled)
            {
                fill = w.style == ButtonStyle.danger ? colors.error : colors.primary;
                textColor = w.style == ButtonStyle.danger ? colors.onError : colors.onPrimary;
                fill = fill.mix(textColor, _pressed ? 0.2 : 0.1 * hover);
            }
            list.fillRoundedRect(rect, radius, Paint.solid(fill));
        }
        else
        {
            if (w.style == ButtonStyle.secondary)
            {
                list.fillRoundedRect(rect, radius, Paint.solid(colors.surfaceVariant));
                list.strokeRoundedRect(rect, radius,
                        Paint.solid(colors.outline.withAlpha(0.7f)), 1);
            }
            else if (enabled && w.style == ButtonStyle.ghost)
                textColor = colors.primary;
            if (active)
                paintHover(list, theme, rect, radius);
            if (_pressed)
                list.fillRoundedRect(rect, radius, Paint.solid(colors.pressedTint));
        }
        paintFocusRing(list, theme, rect, radius);
        double x = rect.x + (rect.width - node.iconSize - node.gap - node.shaped.width) / 2;
        const icon = Rect(x, rect.y + (rect.height - node.iconSize) / 2,
                node.iconSize, node.iconSize);
        if (w.loading)
        {
            drawSpinner(list, icon, textColor, runtime.clock);
            runtime.requestFrameAt(runtime.clock);
        }
        else
            drawIcon(list, w.icon, icon, textColor);
        x += node.iconSize + node.gap;
        if (!node.shaped.empty)
            list.drawText(node.shaped, Vec2(x,
                    rect.y + (rect.height - node.shaped.height) / 2), Paint.solid(textColor));
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        return active && bounds.contains(point) ? CursorShape.hand : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!active || !bounds.contains(ev.position) || ev.button != PointerButton.left)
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
        if (bounds.contains(ev.position) && active)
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
        if (ev.action == KeyAction.press && (ev.key == Key.enter || ev.key == Key.space) && active)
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

private @trusted string checkboxError(const Checkbox w)
{
    if (w.errorText.length > 0)
        return w.errorText;
    if (w.validator !is null)
        return w.validator(w.value);
    return "";
}

private final class CheckboxNode : layout.LayoutNode
{
    private CheckboxElement _owner;
    private Theme _theme;
    ShapedText shaped;
    ShapedText helperShaped;
    string error = "";
    double rowHeight = 28;

    this(CheckboxElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(Checkbox) _owner.widget;
        shaped = shapeText(_theme.textStyle(TextRole.label), w.label, double.infinity);
        double width = 20;
        rowHeight = 20;
        if (w.label.length > 0)
            width += 10 + shaped.width;
        if (shaped.height > rowHeight)
            rowHeight = shaped.height;
        if (rowHeight < 28)
            rowHeight = 28;
        error = checkboxError(w);
        const string caption = error.length > 0 ? error : w.helperText;
        double captionHeight = 0;
        helperShaped = ShapedText.init;
        if (caption.length > 0)
        {
            auto captionStyle = _theme.textStyle(TextRole.caption);
            const double maxCaption = constraints.maxWidth != double.infinity
                ? constraints.maxWidth : width;
            helperShaped = shapeText(captionStyle, caption, maxCaption);
            captionHeight = helperShaped.height + 4;
        }
        return constraints.constrain(Size(width, rowHeight + captionHeight));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class CheckboxElement : RenderElement
{
    private bool _pressed;
    private Transition _mark;

    this(Checkbox widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(Checkbox) widget).onChanged !is null;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.checkbox;
    }

    @property override string semanticLabel() const
    {
        return (cast(Checkbox) widget).label;
    }

    @property override bool semanticEnabled() const
    {
        return (cast(Checkbox) widget).onChanged !is null;
    }

    @property override bool semanticSelected() const
    {
        return (cast(Checkbox) widget).value;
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
            w.onChanged(w.indeterminate || !w.value);
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(CheckboxNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(Checkbox) widget;
        const colors = theme.colors;
        const rect = bounds;
        const bool enabled = w.onChanged !is null;
        const box = Rect(rect.x, rect.y + (node.rowHeight - 20) / 2, 20, 20);
        const double radius = theme.radiusSmall;
        const double mark = runtime.transition(_mark, w.value
                || w.indeterminate ? 1 : 0, theme.motionFast);
        const Color accent = enabled ? colors.primary : colors.disabled;
        if (mark < 1)
        {
            const double hover = enabled ? hoverAmount : 0;
            list.fillRoundedRect(box, radius, Paint.solid(enabled
                    ? colors.surface : colors.surfaceVariant));
            list.strokeRoundedRect(box, radius, Paint.solid(enabled
                    ? colors.outline.mix(colors.primary, hover) : colors.outline.withAlpha(0.6f)),
                    1.5);
        }
        if (mark > 0)
        {
            list.pushOpacity(mark);
            list.fillRoundedRect(box, radius, Paint.solid(accent));
            const double size = 16 * (0.6 + 0.4 * mark);
            drawIcon(list, w.indeterminate ? IconName.remove : IconName.check,
                    Rect(box.x + 10 - size / 2, box.y + 10 - size / 2, size, size),
                    enabled ? colors.onPrimary : colors.surface);
            list.popOpacity();
        }
        paintFocusRing(list, theme, box, radius);
        if (!node.shaped.empty)
            list.drawText(node.shaped, Vec2(box.x + 30,
                    rect.y + (node.rowHeight - node.shaped.height) / 2),
                    Paint.solid(enabled ? colors.onSurface : colors.disabled));
        if (!node.helperShaped.empty)
        {
            const Color captionColor = node.error.length > 0 ? colors.error
                : colors.onSurfaceVariant;
            list.drawText(node.helperShaped, Vec2(rect.x + 4,
                    rect.y + node.rowHeight + 4), Paint.solid(captionColor));
        }
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(Checkbox) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if ((cast(Checkbox) widget).onChanged is null
                || !bounds.contains(ev.position) || ev.button != PointerButton.left)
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
    private Transition _value;

    this(ProgressBar widget)
    {
        super(widget);
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.progress;
    }

    @property override string semanticValue() const
    {
        const w = cast(ProgressBar) widget;
        return w.indeterminate ? "" : format("%.0f%%", 100 * w.value);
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
        if (w.indeterminate)
        {
            // A segment travels across, entering and leaving at the ends.
            const double phase = runtime.clock / 1.4 % 1;
            const double from = rect.width * (1.4 * phase - 0.4);
            const double left = from < 0 ? 0 : from;
            const double right = from + 0.4 * rect.width > rect.width ? rect.width
                : from + 0.4 * rect.width;
            if (right > left)
                list.fillRoundedRect(Rect(rect.x + left, rect.y, right - left,
                        rect.height), right - left < rect.height
                        ? (right - left) / 2 : radius, Paint.solid(colors.primary));
            runtime.requestFrameAt(runtime.clock);
            return;
        }
        double value = w.value;
        if (value < 0)
            value = 0;
        if (value > 1)
            value = 1;
        value = runtime.transition(_value, value, theme.motion);
        if (value > 0)
        {
            const double fillWidth = rect.width * value;
            const double fillRadius = fillWidth < rect.height ? fillWidth / 2 : radius;
            list.fillRoundedRect(Rect(rect.x, rect.y, fillWidth, rect.height),
                    fillRadius, Paint.solid(colors.primary));
        }
    }
}
