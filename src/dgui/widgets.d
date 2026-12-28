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

import dgui.animation : AnimationController, Easing, Transition;
import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, Modifiers, PointerEvent,
    PointerButton, PointerPhase, WheelEvent;
import dgui.geometry : Constraints, Insets, Rect, Size, Vec2;
import dgui.icons : drawIcon, drawSpinner, IconName;
import dgui.menus : paintFloating, PopupMenuItem, showMenu;
import dgui.platform : CursorShape;
import dgui.reactive : Subscription;
import dgui.render.displaylist : DisplayList;
import dgui.text : FontStyle, FontWeight, ShapedText, shapeText;
import dgui.theme : Elevation, TextRole, Theme;
import dgui.ui : Element, OverlayHandle, OverlayPlacement, OverlaySpec,
    RenderElement, SemanticRole, UiRuntime, Widget;
import std.array : replace;
import std.conv : to;
import std.format : format;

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
    /// Text without a background until hovered.
    ghost,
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
        assert(child !is null, "dgui.widgets: SizedBox wrapper requires a child");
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
        assert(flex > 0, "dgui.widgets: Spacer.flex must be positive");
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
        assert(columns > 0, "dgui.widgets: Grid.columns must be positive");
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
        assert(child !is null, "dgui.widgets: ConstrainedBox requires a child");
        assert(minWidth >= 0 && maxWidth >= minWidth, "dgui.widgets: invalid width constraints");
        assert(minHeight >= 0 && maxHeight >= minHeight, "dgui.widgets: invalid height constraints");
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
        assert(child !is null, "dgui.widgets: AspectRatio requires a child");
        assert(ratio > 0, "dgui.widgets: AspectRatio.ratio must be positive");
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
        assert(runtime !is null, "dgui.widgets: ScrollController.animateTo requires a runtime");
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
        assert(child !is null, "dgui.widgets: Surface requires a child");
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
final class TextField : Widget
{
    /// Current text value.
    string value;
    /// Placeholder shown while `value` is empty.
    string placeholder;
    /// Called with the new text when the user edits the field.
    void delegate(string) onChanged;
    /// When true the text is rendered as asterisks, and copy, cut and the
    /// accessibility value never expose the plain text.
    bool obscure;
    /// When true editing is disabled but selection and copying still work.
    bool readOnly;
    /// Helper caption shown below the field when there is no error.
    string helperText;
    /// Explicit error text shown below the field (overrides validator).
    string errorText;
    /// Optional validator returning an error message or an empty string.
    string delegate(string) validator;
    /// Optional transform applied to proposed text before `onChanged`.
    string delegate(string) formatter;
    /// Called when Enter is pressed with the current text.
    void delegate(string) onSubmitted;
    /// Optional caption above the field.
    string label;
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
        super(key);
        this.value = value;
        this.placeholder = placeholder;
        this.onChanged = onChanged;
        obscure = false;
        readOnly = false;
        helperText = "";
        errorText = "";
        validator = null;
        formatter = null;
        onSubmitted = null;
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

package(dgui) abstract class SingleChildElement : RenderElement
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
            else if (enabled)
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

/// Internal text-edit undo snapshot.
package(dgui) struct EditSnapshot
{
    string text;
    size_t cursor;
    size_t anchor;
}

/// Blinking of a text caret; stays on while typing or moving.
package(dgui) struct CaretBlink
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

/// Paints the box shared by text fields and text areas.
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

// Internal shared edit context menu builder.
package(dgui) OverlayHandle showEditContextMenu(UiRuntime runtime, Vec2 position,
        string[] labels, bool[] enabled, void delegate()[] actions)
{
    PopupMenuItem[] items;
    foreach (i, label; labels)
    {
        // Undo and redo, clipboard, selection.
        if (i == 2 || i == 5)
            items ~= PopupMenuItem.separator();
        items ~= PopupMenuItem(label, actions[i], enabled[i], editShortcut(label));
    }
    return showMenu(runtime, items, Rect(position.x, position.y, 0, 0), OverlayPlacement.atAnchor);
}

/// Platform shortcut shown beside an entry of the edit menu.
private string editShortcut(string label)
{
    version (OSX)
        enum string prefix = "Cmd+";
    else
        enum string prefix = "Ctrl+";
    switch (label)
    {
    case "Undo":
        return prefix ~ "Z";
    case "Redo":
        version (OSX)
            return "Shift+" ~ prefix ~ "Z";
        else
            return prefix ~ "Y";
    case "Cut":
        return prefix ~ "X";
    case "Copy":
        return prefix ~ "C";
    case "Paste":
        return prefix ~ "V";
    case "Select all":
        return prefix ~ "A";
    default:
        return "";
    }
}

private final class TextFieldNode : layout.LayoutNode
{
    private TextFieldElement _owner;
    private Theme _theme;
    ShapedText shaped;
    ShapedText placeholder;
    ShapedText helperShaped;
    ShapedText label;
    string error = "";
    double boxHeight = 0;
    double boxTop = 0;
    double lineHeight = 0;
    double captionHeight = 0;

    this(TextFieldElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        auto w = cast(TextField) _owner.widget;
        auto style = _theme.textStyle(TextRole.body);
        lineHeight = style.font.lineHeight(style.size);
        const string display = _owner.obscured ? obscureText(w.value) : w.value;
        shaped = shapeText(style, display, double.infinity);
        placeholder = shapeText(style, w.placeholder, double.infinity);
        error = textFieldError(w);
        const string caption = error.length > 0 ? error : w.helperText;
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 220;
        captionHeight = 0;
        helperShaped = ShapedText.init;
        if (caption.length > 0)
        {
            auto captionStyle = _theme.textStyle(TextRole.caption);
            helperShaped = shapeText(captionStyle, caption, width > 8 ? width - 8 : width);
            captionHeight = helperShaped.height + 4;
        }
        boxHeight = _theme.controlHeight;
        if (boxHeight < lineHeight + 16)
            boxHeight = lineHeight + 16;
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

@trusted private string textFieldError(TextField w)
{
    if (w.errorText.length > 0)
        return w.errorText;
    if (w.validator !is null)
        return w.validator(w.value);
    return "";
}

@trusted private size_t countCodepoints(string text)
{
    size_t count = 0;
    size_t i = 0;
    while (i < text.length)
    {
        i = nextCodepoint(text, i);
        count++;
    }
    return count;
}

@trusted private size_t byteOffsetAtCodepoint(string text, size_t target)
{
    size_t i = 0;
    size_t seen = 0;
    while (i < text.length && seen < target)
    {
        i = nextCodepoint(text, i);
        seen++;
    }
    return i;
}

@trusted private string obscureText(string text)
{
    string result;
    const size_t count = countCodepoints(text);
    result.reserve(count);
    foreach (_; 0 .. count)
        result ~= '*';
    return result;
}

// Replaces line breaks with spaces: a TextField holds a single line.
@trusted private string singleLine(string text)
{
    return text.replace("\r\n", " ").replace("\n", " ").replace("\r", " ");
}

@trusted private size_t displayIndexForX(Theme theme, string display, double x)
{
    auto style = theme.textStyle(TextRole.body);
    if (x <= 0)
        return 0;
    size_t best = 0;
    double bestDistance = x;
    size_t i = 0;
    while (i < display.length)
    {
        i = nextCodepoint(display, i);
        const double width = shapeText(style, display[0 .. i], double.infinity).width;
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

@trusted private double prefixWidth(Theme theme, string text, size_t bytes)
{
    auto style = theme.textStyle(TextRole.body);
    if (bytes == 0)
        return 0;
    const size_t clamped = clampCodepoint(text, bytes);
    return shapeText(style, text[0 .. clamped], double.infinity).width;
}

@trusted private bool isWordChar(char c)
{
    const ubyte b = cast(ubyte) c;
    return (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0'
            && b <= '9') || b == '_' || b >= 0x80;
}

@trusted private void wordRangeAt(string text, size_t index, out size_t start, out size_t end)
{
    index = clampCodepoint(text, index);
    start = index;
    end = index;
    if (index >= text.length)
    {
        while (start > 0 && isWordChar(text[start - 1]))
            start = previousCodepoint(text, start);
        return;
    }
    if (!isWordChar(text[index]))
    {
        end = nextCodepoint(text, index);
        while (start > 0 && !isWordChar(text[start - 1]) && start == index)
            break;
        return;
    }
    while (start > 0 && isWordChar(text[start - 1]))
        start = previousCodepoint(text, start);
    while (end < text.length && isWordChar(text[end]))
        end = nextCodepoint(text, end);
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
    private size_t _anchor;
    private bool _focused;
    private bool _dragging;
    // Whether the user chose to see the text of an `obscure` field.
    private bool _revealed;
    // Whether the pointer is over the button at the end of the field.
    private bool _overButton;
    private CaretBlink _blink;
    private double _scroll = 0;
    private string _text = "";
    private EditSnapshot[] _undo;
    private EditSnapshot[] _redo;
    private OverlayHandle _editMenu;
    private string _composing = "";

    this(TextField widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.textField;
    }

    @property override string semanticLabel() const
    {
        return (cast(TextField) widget).label;
    }

    /// True while the text is shown as asterisks.
    private @property bool obscured() const @trusted
    {
        return (cast(TextField) widget).obscure && !_revealed;
    }

    private Rect boxRect()
    {
        auto node = cast(TextFieldNode) _layoutNode;
        return Rect(bounds.x, bounds.y + node.boxTop, bounds.width, node.boxHeight);
    }

    /// Icon of the button at the end of the field.
    private IconName buttonIcon()
    {
        const w = cast(TextField) widget;
        if (w.obscure && w.revealable)
            return _revealed ? IconName.eyeOff : IconName.eye;
        return w.clearable && _text.length > 0 && editingAllowed() ? IconName.close : IconName.none;
    }

    private Rect buttonRect()
    {
        const box = boxRect();
        return Rect(box.x + box.width - 34, box.y + (box.height - 28) / 2, 28, 28);
    }

    /// Area of the text itself.
    private Rect textRect()
    {
        const box = boxRect();
        const double left = (cast(TextField) widget).icon == IconName.none ? 12 : 38;
        const double right = buttonIcon() == IconName.none ? 12 : 38;
        return Rect(box.x + left, box.y, box.width - left - right, box.height);
    }

    @property override string semanticValue() const
    {
        return (cast(TextField) widget).obscure ? obscureText(_text) : _text;
    }

    @property override bool semanticEnabled() const
    {
        return !(cast(TextField) widget).readOnly;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _text = (cast(TextField) widget).value;
        _cursor = _text.length;
        _anchor = _cursor;
        _undo = null;
        _redo = null;
        _editMenu = null;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        const string nextText = (cast(TextField) widget).value;
        if (nextText != _text)
        {
            _undo = null;
            _redo = null;
            // A caret at the end stays there when the text is replaced.
            if (_cursor == _text.length && _anchor == _cursor)
                _cursor = _anchor = nextText.length;
        }
        _composing = "";
        _text = nextText;
        _cursor = clampCodepoint(_text, _cursor);
        _anchor = clampCodepoint(_text, _anchor);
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
        _layoutNode = new TextFieldNode(this, runtime.theme);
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

    private string formatted(string proposed)
    {
        const w = cast(TextField) widget;
        if (w.formatter !is null)
            proposed = w.formatter(proposed);
        return proposed;
    }

    private void emitChanged(string proposed, size_t cursor, size_t anchor)
    {
        auto w = cast(TextField) widget;
        proposed = formatted(proposed);
        if (proposed != _text)
        {
            _undo ~= EditSnapshot(_text, _cursor, _anchor);
            if (_undo.length > 100)
                _undo = _undo[1 .. $];
            _redo = null;
        }
        _text = proposed;
        _cursor = clampCodepoint(proposed, cursor);
        _anchor = clampCodepoint(proposed, anchor);
        if (w.onChanged !is null)
            w.onChanged(proposed);
        requestPump();
    }

    private void applySnapshot(EditSnapshot snapshot)
    {
        _text = snapshot.text;
        _cursor = clampCodepoint(_text, snapshot.cursor);
        _anchor = clampCodepoint(_text, snapshot.anchor);
        auto w = cast(TextField) widget;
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
            _undo.length > 0, _redo.length > 0, editingAllowed() && copyAllowed(),
            copyAllowed(), editingAllowed() && runtime.clipboardText().length > 0,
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

    private size_t actualIndexFromDisplay(size_t displayIndex, string display) const
    {
        if (!obscured)
            return clampCodepoint(_text, displayIndex);
        const size_t codepoints = countCodepoints(display[0 .. displayIndex]);
        return byteOffsetAtCodepoint(_text, codepoints);
    }

    private size_t displayIndexFromActual(size_t actual, string display) const
    {
        const size_t clamped = clampCodepoint(_text, actual);
        if (!obscured)
            return clamped;
        const size_t count = countCodepoints(_text[0 .. clamped]);
        return count < display.length ? count : display.length;
    }

    private bool editingAllowed()
    {
        auto w = cast(TextField) widget;
        return !w.readOnly && w.onChanged !is null;
    }

    private bool copyAllowed() const
    {
        return hasSelection() && !(cast(TextField) widget).obscure;
    }

    private void copySelection()
    {
        if (!copyAllowed())
            return;
        size_t start, end;
        selectionRange(start, end);
        runtime.setClipboardText(_text[start .. end]);
    }

    private void cutSelection()
    {
        if (!editingAllowed() || !copyAllowed())
            return;
        copySelection();
        size_t start, end;
        selectionRange(start, end);
        const string updated = _text[0 .. start] ~ _text[end .. $];
        emitChanged(updated, start, start);
    }

    private void pasteClipboard()
    {
        if (!editingAllowed())
            return;
        const string clip = singleLine(runtime.clipboardText());
        if (clip.length == 0)
            return;
        size_t start = _cursor;
        size_t end = _cursor;
        if (hasSelection())
            selectionRange(start, end);
        const string updated = _text[0 .. start] ~ clip ~ _text[end .. $];
        emitChanged(updated, start + clip.length, start + clip.length);
    }

    private bool deleteBackward()
    {
        if (!editingAllowed())
            return false;
        if (hasSelection())
        {
            size_t start, end;
            selectionRange(start, end);
            const string updated = _text[0 .. start] ~ _text[end .. $];
            emitChanged(updated, start, start);
            return true;
        }
        if (_cursor == 0)
            return true;
        const size_t previous = previousCodepoint(_text, _cursor);
        const string updated = _text[0 .. previous] ~ _text[_cursor .. $];
        emitChanged(updated, previous, previous);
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
            const string updated = _text[0 .. start] ~ _text[end .. $];
            emitChanged(updated, start, start);
            return true;
        }
        if (_cursor >= _text.length)
            return true;
        const size_t next = nextCodepoint(_text, _cursor);
        const string updated = _text[0 .. _cursor] ~ _text[next .. $];
        emitChanged(updated, _cursor, _cursor);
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
        auto w = cast(TextField) widget;
        if (w.onFocus !is null)
            w.onFocus(focused);
        requestPump();
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        _overButton = false;
    }

    override bool onHoverMoved(Vec2 point)
    {
        const bool over = _layoutNode !is null && buttonIcon() != IconName.none
            && buttonRect().contains(point);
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

    private void updateCursorFromPointer(Vec2 position, bool extendSelection)
    {
        auto node = cast(TextFieldNode) _layoutNode;
        if (node is null)
            return;
        const string display = obscured ? obscureText(_text) : _text;
        const double localX = position.x - textRect().x + _scroll;
        const size_t displayIndex = displayIndexForX(runtime.theme, display, localX);
        const size_t index = actualIndexFromDisplay(displayIndex, display);
        _cursor = clampCodepoint(_text, index);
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
        if (!boxRect().contains(ev.position))
            return true;
        if (buttonIcon() != IconName.none && buttonRect().contains(ev.position))
        {
            if (buttonIcon() == IconName.close)
                emitChanged("", 0, 0);
            else
                _revealed = !_revealed;
            requestPump();
            return true;
        }
        updateCursorFromPointer(ev.position, ev.modifiers.shift);
        if (ev.clickCount >= 3)
        {
            _anchor = 0;
            _cursor = _text.length;
        }
        else if (ev.clickCount == 2)
        {
            size_t start, end;
            wordRangeAt(_text, _cursor, start, end);
            _anchor = start;
            _cursor = end;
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
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        if (ev.action == KeyAction.release)
            return false;
        auto w = cast(TextField) widget;
        if (w.keyFilter !is null && w.keyFilter(ev))
            return true;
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
            if (w.onSubmitted !is null)
                w.onSubmitted(_text);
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
                _cursor = previousCodepoint(_text, _cursor);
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
                _cursor = nextCodepoint(_text, _cursor);
                if (!ev.modifiers.shift)
                    _anchor = _cursor;
            }
            requestPump();
            return true;
        case Key.home:
            _cursor = 0;
            if (!ev.modifiers.shift)
                _anchor = _cursor;
            requestPump();
            return true;
        case Key.end:
            _cursor = _text.length;
            if (!ev.modifiers.shift)
                _anchor = _cursor;
            requestPump();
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
        text = singleLine(text);
        _composing = "";
        size_t start = _cursor;
        size_t end = _cursor;
        if (hasSelection())
            selectionRange(start, end);
        const string updated = _text[0 .. start] ~ text ~ _text[end .. $];
        emitChanged(updated, start + text.length, start + text.length);
        return true;
    }

    private void ensureCaretVisible(string display, double innerWidth)
    {
        const size_t cursorDisplay = displayIndexFromActual(_cursor, display);
        const double width = prefixWidth(runtime.theme, display, cursorDisplay);
        if (width - _scroll > innerWidth - 2)
            _scroll = width - innerWidth + 2;
        if (width - _scroll < 0)
            _scroll = width;
        if (_scroll < 0)
            _scroll = 0;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(TextFieldNode) _layoutNode;
        if (node is null)
            return;
        auto w = cast(TextField) widget;
        const colors = theme.colors;
        const rect = bounds;
        const Rect boxRect = this.boxRect();
        const bool hasError = node.error.length > 0;
        if (!node.label.empty)
            list.drawText(node.label, Vec2(rect.x, rect.y), Paint.solid(colors.onSurface));
        paintInputBox(list, theme, boxRect, w.readOnly, hasError, _focused, hoverAmount);
        drawIcon(list, w.icon, Rect(boxRect.x + 12,
                boxRect.y + (boxRect.height - 18) / 2, 18, 18), _focused
                ? colors.primary : colors.onSurfaceVariant);
        if (buttonIcon() != IconName.none)
        {
            const button = buttonRect();
            if (_overButton)
                list.fillRoundedRect(button, theme.radiusSmall, Paint.solid(colors.hoverTint));
            drawIcon(list, buttonIcon(), Rect(button.x + 6, button.y + 6, 16,
                    16), colors.onSurfaceVariant);
        }

        const double innerX = textRect().x;
        const double innerWidth = textRect().width;
        if (innerWidth <= 0)
            return;
        const string display = obscured ? obscureText(w.value) : w.value;
        ensureCaretVisible(display, innerWidth);
        list.pushClipRect(Rect(innerX, boxRect.y + 2, innerWidth, boxRect.height - 4));
        if (display.length == 0)
        {
            if (!node.placeholder.empty)
            {
                const double placeholderY = boxRect.y + (boxRect.height - node.placeholder.height) / 2;
                list.drawText(node.placeholder, Vec2(innerX, placeholderY),
                        Paint.solid(colors.onSurfaceVariant.withAlpha(0.7f)));
            }
        }
        else if (!node.shaped.empty)
        {
            if (_focused && hasSelection())
            {
                size_t selStart, selEnd;
                selectionRange(selStart, selEnd);
                const size_t displayStart = displayIndexFromActual(selStart, display);
                const size_t displayEnd = displayIndexFromActual(selEnd, display);
                const double x1 = prefixWidth(theme, display, displayStart);
                const double x2 = prefixWidth(theme, display, displayEnd);
                list.fillRect(Rect(innerX + x1 - _scroll, boxRect.y + 4, x2 - x1,
                        boxRect.height - 8), Paint.solid(colors.primary.withAlpha(0.32f)));
            }
            const double textY = boxRect.y + (boxRect.height - node.shaped.height) / 2;
            list.drawText(node.shaped, Vec2(innerX - _scroll, textY),
                    Paint.solid(colors.onSurface));
        }
        if (_focused && _blink.visible(runtime, _cursor, _text.length))
        {
            const size_t cursorDisplay = displayIndexFromActual(_cursor, display);
            const double caretX = innerX + prefixWidth(theme, display, cursorDisplay) - _scroll;
            const double caretTop = boxRect.y + (boxRect.height - node.lineHeight) / 2;
            list.fillRect(Rect(caretX, caretTop, 1.5, node.lineHeight),
                    Paint.solid(colors.primary));
        }
        if (_composing.length > 0)
        {
            const size_t cursorDisplay = displayIndexFromActual(_cursor, display);
            const double composeX = innerX + prefixWidth(theme, display, cursorDisplay) - _scroll;
            auto composeStyle = theme.textStyle(TextRole.body);
            const shaped = shapeText(composeStyle, _composing, double.infinity);
            const double textY = boxRect.y + (boxRect.height - shaped.height) / 2;
            list.drawText(shaped, Vec2(composeX, textY), Paint.solid(colors.primary));
            list.fillRect(Rect(composeX, boxRect.y + boxRect.height - 7,
                    shaped.width, 1.5), Paint.solid(colors.primary));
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
