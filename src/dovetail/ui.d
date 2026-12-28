/**
 * UI runtime: declarative widgets, components, element reconciliation,
 * reactive dirty-subtree rebuilds, focus traversal, event dispatch, and
 * retained layout/paint into a display list.
 *
 * The runtime is platform- and renderer-agnostic: feed it pointer/key/text
 * events and a viewport size, call `pump()` to rebuild/layout/paint, then hand
 * `displayList` to any `Renderer`. `dovetail.app.App` wires it to an SDL platform
 * and renderer; `dovetail.testing.WidgetTester` drives it headlessly in tests.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.ui;

import core.time : MonoTime;
import dovetail.animation : AnimationController, Easing, Transition;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, Modifiers, PointerEvent,
    PointerButton, PointerPhase, WheelEvent;
import dovetail.geometry : Constraints, Mat2D, Rect, Size, Vec2;
import dovetail.layout : LayoutNode, SizedBoxNode = SizedBox;
import dovetail.platform : CursorShape, Platform, SystemTheme, TitleBarMetrics, TitleBarStyle;
import dovetail.reactive : ReactiveObserver, ReactiveSource, trackReads;
import dovetail.render.displaylist : Command, DisplayList;
import dovetail.render.renderer : Renderer;
import dovetail.text : shapeText;
import dovetail.theme : TextRole, Theme;
import std.algorithm : countUntil, max, min;
import std.format : format;

/// Semantic role exposed to the accessibility tree.
enum SemanticRole
{
    /// No specific semantics.
    generic,
    /// Heading/title text.
    heading,
    /// Button.
    button,
    /// Checkbox / toggle.
    checkbox,
    /// Radio option.
    radio,
    /// Numeric slider.
    slider,
    /// Single-line text field.
    textField,
    /// Multiline text area.
    textArea,
    /// Progress indicator.
    progress,
    /// Tab.
    tab,
    /// Image.
    image,
    /// Modal dialog.
    dialog,
    /// Switch/toggle.
    toggle,
    /// Group/panel with a label.
    group,
}

/// One node in the accessibility tree returned by `UiRuntime.accessibilityTree`.
struct AccessibilityNode
{
    /// Semantic role.
    SemanticRole role = SemanticRole.generic;
    /// Accessible label.
    string label;
    /// Accessible value text (for example text-field contents).
    string value;
    /// Whether the control is enabled.
    bool enabled = true;
    /// Whether the control is selected/checked.
    bool selected;
    /// Whether the element currently has keyboard focus.
    bool focused;
    /// Element bounds in logical pixels.
    Rect bounds;
    /// Child semantic nodes.
    AccessibilityNode[] children;
}

/// Error raised by the UI runtime (invalid widget trees, rebuild loops, ...).
final class UiException : Exception
{
    /// Creates a UI exception with `message`.
    this(string message, string file = __FILE__, size_t line = __LINE__, Throwable next = null)
    {
        super(message, file, line, next);
    }
}

/**
 * Base class for all widget descriptions.
 *
 * A widget is an immutable-by-convention description (created fresh by
 * component `build` functions). The runtime reconciles descriptions against
 * persistent {@link Element}s by runtime type, position, and {@link key}.
 */
abstract class Widget
{
    /// Identity key used to match this widget with an existing element among
    /// siblings during reconciliation. Empty means positional matching.
    string key;

    /// Creates a widget with an optional reconciliation `key`.
    this(string key = "")
    {
        this.key = key;
    }

    /// Creates the element that manages this widget's lifetime.
    abstract Element createElement();
}

/**
 * Base class for user components: widgets whose `build` method returns the
 * widget tree they render.
 *
 * Reactive sources (`Signal!T`, `Computed!T`) read during `build` are tracked
 * automatically: when one changes, only this component is marked dirty and
 * rebuilt on the next frame.
 *
 * Fields hold configuration passed in by the parent. A parent that writes
 * `new Child()` in its `build` replaces the instance on every rebuild, so keep
 * state that must survive (signals, controllers) in {@link BuildContext.state}.
 */
abstract class Component : Widget
{
    /// Creates a component widget with an optional reconciliation `key`.
    this(string key = "")
    {
        super(key);
    }

    /// Builds the widget subtree for this component using `context.theme`.
    abstract Widget build(BuildContext context);

    /// Components are managed by a `ComponentElement`.
    override final Element createElement()
    {
        return new ComponentElement(this);
    }
}

/// Context passed to {@link Component.build}.
struct BuildContext
{
    /// The active theme (colors, fonts, spacing tokens).
    Theme theme;

    /// The active runtime. Prefer passing callbacks/callouts instead of using
    /// the runtime directly; it is exposed for advanced/custom components.
    UiRuntime runtime;

    private ComponentElement _element;

    /**
     * Returns this component's persistent state object, creating it with
     * `factory` on the first build.
     *
     * The same object is returned on every later build, including after a
     * parent rebuild replaces the component instance. It lasts as long as the
     * component keeps its place in the tree: a changed type or `key`, or
     * unmounting (for example a virtual-list row scrolled out of view), starts
     * fresh. Signals read inside `factory` are not tracked.
     *
     * Each component has one state object; group several values in one class.
     * Throws {@link UiException} when the context does not belong to a mounted
     * component, when `factory` returns null, or when `T` differs from the
     * type used earlier.
     */
    T state(T)(scope T delegate() factory) if (is(T == class))
    {
        if (_element is null || !_element.mounted)
            throw new UiException("BuildContext.state requires a mounted component");
        if (_element._state is null)
        {
            T created;
            trackReads(null, { created = factory(); });
            if (created is null)
                throw new UiException("BuildContext.state factory returned null");
            _element._state = created;
        }
        auto existing = cast(T) _element._state;
        if (existing is null)
            throw new UiException("BuildContext.state was already created with another type");
        return existing;
    }
}

/**
 * Base class for custom leaf widgets with direct measure/arrange/paint hooks.
 *
 * This is the public custom-widget protocol:
 *
 * - `measure(constraints, theme)` participates in layout (called on every
 *   pump while dirty); return the desired logical-pixel size.
 * - `arrange(bounds, theme)` is called after layout with the final rectangle
 *   in logical pixels (the default implementation is a no-op).
 * - `paint(list, bounds, theme)` records drawing commands into the display
 *   list using `bounds` and theme tokens. Renderers draw the display list.
 *
 * Custom widgets are leaves in layout: they cannot host child widgets. To
 * compose built-in widgets or manage state, extend {@link Component} or
 * compose this widget inside a component. A custom widget receives pointer
 * events only through the default bounds hit-test; interactive controls
 * should wrap built-in interactive widgets in a component.
 */
abstract class CustomWidget : Widget
{
    /// Creates a custom widget with an optional reconciliation `key`.
    this(string key = "")
    {
        super(key);
    }

    /// Measures this widget under `constraints` using layout rules in `theme`.
    abstract Size measure(Constraints constraints, Theme theme);

    /// Called after layout with the final `bounds` in logical pixels. The
    /// default implementation does nothing.
    void arrange(Rect bounds, Theme theme)
    {
        cast(void) bounds;
        cast(void) theme;
    }

    /// Paints into `list` within `bounds` using `theme` tokens.
    abstract void paint(ref DisplayList list, Rect bounds, Theme theme);

    /// Custom widgets are managed by a `CustomWidgetElement`.
    override final Element createElement()
    {
        return new CustomWidgetElement(this);
    }
}

/**
 * Persistent node in the element tree paired with a {@link Widget}.
 *
 * Elements are created by widgets, survive rebuilds when reconciled with an
 * equal widget type/key, and are unmounted when removed from the tree.
 * Custom widgets, components, and built-in widgets use Element hooks; most
 * users only interact with Elements through `WidgetTester` queries.
 */
abstract class Element
{
    /// The current widget describing this element.
    Widget widget;
    /// Parent element, or null for the root.
    Element parent;
    /// Owning runtime, or null after unmount.
    UiRuntime runtime;
    package(dovetail) bool _mounted;

    /// Creates an element for `widget`.
    this(Widget widget)
    {
        this.widget = widget;
    }

    /// True while this element is mounted in a runtime tree.
    @property bool mounted() const
    {
        return _mounted;
    }

    /// Called when this element is inserted into the tree. Subclasses that
    /// own children create them after calling `super.mount`.
    void mount(UiRuntime runtime, Element parent)
    {
        this.runtime = runtime;
        this.parent = parent;
        _mounted = true;
    }

    /// Called when reconciled with a new widget of the same type and key.
    void update(Widget newWidget)
    {
        widget = newWidget;
    }

    /// Unmounts this element and releases subscriptions/children. Subclasses
    /// must call `super.unmount()` last.
    void unmount()
    {
        if (!_mounted)
            return;
        _mounted = false;
        if (runtime !is null)
        {
            runtime.focus.forget(this);
            runtime.forgetPointer(this);
        }
        runtime = null;
        parent = null;
    }

    /// Builds fresh layout nodes for this subtree and returns the node that
    /// participates in the parent layout (null for transparent components).
    LayoutNode buildLayout()
    {
        return null;
    }

    /// Paints this subtree into `list`.
    void paint(ref DisplayList list, Theme theme)
    {
        cast(void) list;
        cast(void) theme;
    }

    /// Returns the deepest element under `point`, or null when miss.
    Element hitTest(Vec2 point)
    {
        cast(void) point;
        return null;
    }

    /// Arranged rectangle in logical pixels (empty for transparent nodes).
    @property Rect bounds() const
    {
        return Rect.init;
    }

    /// Direct element children for focus traversal and default hit testing.
    Element[] directChildren()
    {
        return null;
    }

    /// Collects focusable elements in tree order.
    void collectFocusable(ref Element[] list)
    {
        if (canFocus && _mounted)
            list ~= this;
        foreach (child; directChildren())
        {
            if (child !is null)
                child.collectFocusable(list);
        }
    }

    /// Whether this element can receive keyboard focus.
    @property bool canFocus() const
    {
        return false;
    }

    /// Whether pressing this element's background moves the window when the
    /// application draws its own title bar.
    @property bool isWindowDragArea() const
    {
        return false;
    }

    /// Whether pressing this element with the pointer gives it the focus. When
    /// false, the focus stays where it is.
    @property bool focusesOnPress() const
    {
        return true;
    }

    /// Whether this element gets the focus when the overlay it is in opens,
    /// instead of the first one.
    @property bool autofocus() const
    {
        return false;
    }

    /// Whether Tab goes to this element while it has the focus, instead of
    /// moving the focus on.
    @property bool wantsTab() const
    {
        return false;
    }

    /// Called when this element gains or loses focus.
    void onFocusChanged(bool focused)
    {
        cast(void) focused;
    }

    /// Pointer down handler. Return true to capture the pointer sequence.
    bool onPointerDown(PointerEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Pointer move handler while captured.
    bool onPointerMove(PointerEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Pointer up handler while captured.
    bool onPointerUp(PointerEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Pointer cancel handler while captured.
    bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Mouse wheel handler. Return true when the event was consumed.
    bool onWheel(WheelEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Key press/repeat handler while focused.
    bool onKeyDown(KeyEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// Key release handler while focused.
    bool onKeyUp(KeyEvent ev)
    {
        cast(void) ev;
        return false;
    }

    /// IME composition update while focused. Return true when consumed.
    bool onTextEditing(string text, int start, int length)
    {
        cast(void) text;
        cast(void) start;
        cast(void) length;
        return false;
    }

    /// Committed text input handler while focused.
    bool onTextInput(string text)
    {
        cast(void) text;
        return false;
    }

    private bool _hovered;

    /// True while the pointer is over this element or one of its descendants.
    @property bool hovered() const
    {
        return _hovered;
    }

    package(dovetail) bool setHovered(bool value)
    {
        if (_hovered == value)
            return false;
        _hovered = value;
        onHoverChanged(value);
        return true;
    }

    /// Called when the pointer enters or leaves this element. Override to
    /// update hover visuals or show tooltips.
    void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
    }

    /// Called when the pointer moves over this element without a button being
    /// held. Return true when the visuals changed.
    bool onHoverMoved(Vec2 point)
    {
        cast(void) point;
        return false;
    }

    /// Semantic role for accessibility traversal.
    @property SemanticRole semanticRole() const
    {
        return SemanticRole.generic;
    }

    /// Accessible label for this element.
    @property string semanticLabel() const
    {
        return "";
    }

    /// Accessible value (e.g. current text field contents).
    @property string semanticValue() const
    {
        return "";
    }

    /// Whether this element is enabled for accessibility.
    @property bool semanticEnabled() const
    {
        return true;
    }

    /// Whether this element is selected/checked.
    @property bool semanticSelected() const
    {
        return false;
    }

    /**
     * Cursor shape requested when `point` (logical pixels) is over this
     * element. The runtime walks from the hit target up until a shape other
     * than `CursorShape.arrow` is found.
     */
    CursorShape cursorAt(Vec2 point) const
    {
        cast(void) point;
        return CursorShape.arrow;
    }

    /// Notifies the runtime that visuals changed and a pump is needed.
    package(dovetail) void requestPump()
    {
        if (runtime !is null)
            runtime.markNeedsPump();
    }
}

/**
 * Base class for elements that own a layout node and have arranged bounds.
 */
abstract class RenderElement : Element
{
    /// Layout node built during the most recent layout pass.
    protected LayoutNode _layoutNode;

    /// Creates a render element for `widget`.
    this(Widget widget)
    {
        super(widget);
    }

    /// Arranged bounds in logical pixels, or an empty rectangle before layout.
    @property override Rect bounds() const
    {
        return _layoutNode !is null ? _layoutNode.bounds : Rect.init;
    }

    private Transition _hoverTransition;

    /// How strongly hover visuals show, fading between 0 and 1.
    protected double hoverAmount()
    {
        return runtime.transition(_hoverTransition, hovered ? 1 : 0, runtime.theme.motionFast);
    }

    /// True when this element is focused and the user navigates by keyboard.
    protected @property bool showsFocus()
    {
        return runtime !is null && runtime.focusVisible && runtime.focus.focused is this;
    }

    /// Paints the hover tint over `rect`, fading in and out.
    protected void paintHover(ref DisplayList list, Theme theme, Rect rect, double radius)
    {
        const double amount = hoverAmount;
        const Color tint = theme.colors.hoverTint;
        if (amount > 0)
            list.fillRoundedRect(rect, radius, Paint.solid(tint.withAlpha(tint.a * amount)));
    }

    /// Paints the shared keyboard focus ring around `rect` when needed.
    protected void paintFocusRing(ref DisplayList list, Theme theme, Rect rect, double radius)
    {
        if (showsFocus)
            list.strokeRoundedRect(Rect(rect.x - 3, rect.y - 3, rect.width + 6,
                    rect.height + 6), radius + 3, Paint.solid(theme.colors.focusRing), 2);
    }

    /// Default hit test: inside bounds, then children in reverse paint order.
    override Element hitTest(Vec2 point)
    {
        if (_layoutNode is null || !bounds.contains(point))
            return null;
        auto kids = directChildren();
        foreach_reverse (i; 0 .. kids.length)
        {
            if (kids[i]!is null)
            {
                auto hit = kids[i].hitTest(point);
                if (hit !is null)
                    return hit;
            }
        }
        return this;
    }
}

/// Element with one child from its widget. By default it takes the layout and
/// look of the child.
package(dovetail) abstract class SingleChildElement : RenderElement
{
    /// The mounted child.
    protected Element _child;

    this(Widget widget)
    {
        super(widget);
    }

    /// The child that the current widget describes.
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

    override LayoutNode buildLayout()
    {
        _layoutNode = childLayout();
        return _layoutNode;
    }

    /// Layout of the child, or an empty box when it has none.
    protected final LayoutNode childLayout()
    {
        auto node = _child !is null ? _child.buildLayout() : null;
        return node !is null ? node : new SizedBoxNode(0, 0);
    }
}

private final class CustomWidgetNode : LayoutNode
{
    private CustomWidgetElement _owner;
    private Theme _theme;

    this(CustomWidgetElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        return _owner.customWidget.measure(constraints, _theme);
    }

    @trusted override void arrange(Rect rect)
    {
        setBounds(rect);
        _owner.customWidget.arrange(rect, _theme);
    }
}

private final class CustomWidgetElement : RenderElement
{
    this(CustomWidget widget)
    {
        super(widget);
    }

    @property CustomWidget customWidget() const
    {
        return cast(CustomWidget) widget;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new CustomWidgetNode(this, runtime.theme);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        customWidget.paint(list, bounds, theme);
    }
}

private final class ComponentElement : RenderElement, ReactiveObserver
{
    private Element _child;
    private ReactiveSource[] _sources;
    private ReactiveSource[] _collected;
    private bool _dirty = true;
    private bool _building;
    private Object _state;
    package(dovetail) bool _queued;

    this(Component component)
    {
        super(component);
    }

    @property Component component() const
    {
        return cast(Component) widget;
    }

    @property override Rect bounds() const
    {
        return _child !is null ? _child.bounds : Rect.init;
    }

    override Element[] directChildren()
    {
        return _child !is null ? [_child] : null;
    }

    override Element hitTest(Vec2 point)
    {
        return _child !is null ? _child.hitTest(point) : null;
    }

    override LayoutNode buildLayout()
    {
        return _child !is null ? _child.buildLayout() : null;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        rebuildNow();
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        markDirty();
    }

    override void unmount()
    {
        if (!_mounted)
            return;
        foreach (source; _sources)
            source.detachObserver(this);
        _sources = null;
        _collected = null;
        if (_child !is null)
        {
            _child.unmount();
            _child = null;
        }
        _state = null;
        super.unmount();
    }

    private void markDirty()
    {
        if (_dirty || !_mounted)
            return;
        _dirty = true;
        if (runtime !is null)
            runtime.enqueueDirty(this);
    }

    package(dovetail) void rebuildNow()
    {
        if (!_mounted)
            return;
        if (_building)
            throw new UiException("component rebuild loop detected");
        _dirty = false;
        // A failed build stays dirty so the next pump retries it.
        scope (failure)
            _dirty = true;
        foreach (source; _sources)
            source.detachObserver(this);
        _sources = null;
        _collected = null;

        _building = true;
        scope (exit)
            _building = false;
        Widget built;
        runtime._componentBuilds++;
        auto context = BuildContext(runtime.theme, runtime, this);
        trackReads(this, { built = component.build(context); });

        if (built is null)
            throw new UiException("component returned a null widget");
        _sources = _collected;
        _collected = null;
        foreach (source; _sources)
            source.attachObserver(this);

        _child = runtime.reconcileChild(_child, built, this);
    }

    /// Internal `ReactiveObserver` hook: a tracked source changed.
    void sourceChanged()
    {
        markDirty();
    }

    /// Internal `ReactiveObserver` hook: records a reactive source read.
    void recordSource(ReactiveSource source)
    {
        foreach (existing; _collected)
        {
            if (existing is source)
                return;
        }
        _collected ~= source;
    }
}

/**
 * Manages keyboard focus for an element tree and Tab traversal.
 */
final class FocusTree
{
    private UiRuntime _runtime;
    private Element _focused;

    package(dovetail) this(UiRuntime runtime)
    {
        _runtime = runtime;
    }

    /// Currently focused element, or null.
    @property Element focused()
    {
        return _focused;
    }

    /// Requests focus for `element` (null clears focus). Returns true when the
    /// focused element changed.
    bool requestFocus(Element element)
    {
        if (_focused is element)
            return false;
        auto old = _focused;
        _focused = element;
        if (old !is null && old.mounted)
            old.onFocusChanged(false);
        if (element !is null)
            element.onFocusChanged(true);
        if (_runtime !is null)
            _runtime.markNeedsPump();
        return true;
    }

    /// Clears the current focus.
    void clearFocus()
    {
        requestFocus(null);
    }

    /// Moves focus to the next (or previous) focusable element under `root`,
    /// wrapping around. Returns false when no focusable elements exist.
    bool focusNext(Element root, bool reverse = false)
    {
        return focusNextIn(root is null ? null : [root], reverse);
    }

    /**
     * Moves focus through focusable elements collected from `roots` in order,
     * wrapping around. Returns false when no focusable elements exist.
     */
    bool focusNextIn(Element[] roots, bool reverse = false)
    {
        Element[] list;
        foreach (root; roots)
            if (root !is null && root.mounted)
                root.collectFocusable(list);
        if (list.length == 0)
        {
            if (_focused !is null)
                requestFocus(null);
            return false;
        }
        ptrdiff_t index = -1;
        foreach (i, element; list)
        {
            if (element is _focused)
            {
                index = cast(ptrdiff_t) i;
                break;
            }
        }
        const ptrdiff_t length = cast(ptrdiff_t) list.length;
        ptrdiff_t next;
        if (index < 0)
            next = reverse ? length - 1 : 0;
        else if (reverse)
            next = (index - 1 + length) % length;
        else
            next = (index + 1) % length;
        requestFocus(list[next]);
        return true;
    }

    package(dovetail) void forget(Element element)
    {
        if (_focused is element)
        {
            _focused = null;
            if (_runtime !is null)
                _runtime.markNeedsPump();
        }
    }
}

/// Placement of an overlay relative to the viewport or its anchor rectangle.
enum OverlayPlacement
{
    /// Centered in the viewport.
    center,
    /// Top-left corner with a small margin.
    topLeft,
    /// Top-right corner with a small margin.
    topRight,
    /// Bottom-left corner with a small margin.
    bottomLeft,
    /// Bottom-right corner with a small margin.
    bottomRight,
    /// Top edge, horizontally centered.
    topCenter,
    /// Bottom edge, horizontally centered.
    bottomCenter,
    /// Left edge stretched to the full viewport height.
    leftFullHeight,
    /// Right edge stretched to the full viewport height.
    rightFullHeight,
    /// Top-left corner exactly at `anchor` plus offsets.
    atAnchor,
    /// Below `anchor` horizontally aligned to its left edge.
    belowAnchor,
    /// Above `anchor` horizontally aligned to its left edge.
    aboveAnchor,
}

/// Space between the window edge and overlays placed there, and between
/// stacked overlays.
private enum double overlayEdgeGap = 8;

private bool isAtTop(OverlayPlacement placement) @safe pure nothrow @nogc
{
    return placement == OverlayPlacement.topLeft
        || placement == OverlayPlacement.topCenter || placement == OverlayPlacement.topRight;
}

private bool isAtBottom(OverlayPlacement placement) @safe pure nothrow @nogc
{
    return placement == OverlayPlacement.bottomLeft
        || placement == OverlayPlacement.bottomCenter || placement == OverlayPlacement.bottomRight;
}

private bool isFullHeight(OverlayPlacement placement) @safe pure nothrow @nogc
{
    return placement == OverlayPlacement.leftFullHeight
        || placement == OverlayPlacement.rightFullHeight;
}

/// How an overlay appears and disappears.
enum OverlayMotion
{
    /// Shown and hidden at once.
    none,
    /// Fades.
    fade,
    /// Fades while gliding a few pixels into place.
    rise,
    /// Slides in from the edge it is attached to.
    slide,
}

/// Configuration for an overlay shown through `UiRuntime.showOverlay`.
struct OverlaySpec
{
    /// Blocks interaction with elements below and paints a barrier.
    bool modal = true;
    /// Clicking the barrier outside the overlay dismisses it.
    bool dismissOnBarrier = true;
    /// Pressing Escape dismisses the overlay.
    bool dismissOnEscape = true;
    /// Whether the modal barrier dims the underlying UI.
    bool dimBarrier = true;
    /// Where the overlay content is placed.
    OverlayPlacement placement = OverlayPlacement.center;
    /// Anchor rectangle for anchored placements.
    Rect anchor;
    /// Horizontal offset added for anchored placements.
    double offsetX = 0;
    /// Vertical offset added for anchored placements. For placements at the
    /// top or bottom edge it moves the overlay away from that edge.
    double offsetY = 0;
    /// Smallest distance from the window edges; larger content is shrunk.
    /// Full-height placements ignore it.
    double margin = 0;
    /// Overlays that share an edge placement pile up instead of overlapping.
    bool stacked = false;
    /// How the overlay appears and disappears.
    OverlayMotion motion = OverlayMotion.fade;
    /// When true pointer hit testing passes through to elements below.
    bool passthrough = false;
    /// When true focus moves to the first focusable overlay element on open.
    bool focusFirst = true;
    /// Called when the user dismisses the overlay (barrier click or Escape).
    void delegate() onDismiss;
}

/**
 * Handle to an overlay hosted by {@link UiRuntime}. Use {@link close} to
 * dismiss it or {@link update} to replace its content widget.
 */
final class OverlayHandle
{
    private UiRuntime _runtime;
    private Widget _widget;
    private OverlaySpec _spec;
    private Element _element;
    private bool _open = true;
    private bool _focusSaved;
    private Element _savedFocus;
    private Rect _bounds;
    // From 0 (hidden) to 1 (fully shown).
    private Transition _shown = Transition(0);
    // Distance from the edge while stacked on other overlays.
    private Transition _shift;
    // Last frame of the content, for fading out after the element is gone.
    private Command[] _painted;

    package(dovetail) this(UiRuntime runtime, Widget widget, OverlaySpec spec)
    {
        _runtime = runtime;
        _widget = widget;
        _spec = spec;
    }

    /// True while the overlay is still shown.
    @property bool isOpen() const
    {
        return _open && _runtime !is null;
    }

    /// Last arranged bounds of the overlay content in logical pixels.
    @property Rect bounds() const
    {
        return _bounds;
    }

    /// Removes the overlay. Idempotent.
    void close()
    {
        if (_runtime !is null && _open)
            _runtime.closeOverlay(this);
    }

    /// Replaces the overlay content with `content` and requests a pump.
    void update(Widget content)
    {
        assert(content !is null, "dovetail.ui: OverlayHandle.update requires a widget");
        if (!isOpen)
            return;
        _widget = content;
        _runtime.updateOverlay(this, content);
    }

    package(dovetail) Element contentElement()
    {
        return _element;
    }

    package(dovetail) OverlaySpec spec()
    {
        return _spec;
    }
}

/**
 * Owns the element tree, reactive scheduling, focus, layout, and painting.
 *
 * Create with a root widget, theme, and initial viewport size. Components
 * read reactive state during `build`; when that state changes only the
 * affected component rebuilds on the next `pump()`. `pump()` flushes dirty
 * components, rebuilds layout, arranges under the viewport constraints, and
 * paints into `displayList` (background fill + widget tree).
 */
final class UiRuntime
{
    /// Root element of the tree.
    Element root;
    /// Keyboard focus manager.
    FocusTree focus;
    /// Current logical viewport size.
    Size viewportSize;

    private DisplayList _displayList;
    private ComponentElement[] _dirtyComponents;
    // Element that receives the pointer until the button is released.
    private Element _pointerCapture;
    private PointerButton _captureButton;
    // Element to focus again when the window becomes active.
    private Element _windowFocus;
    private AnimationController[] _animations;
    // Animations that are dropped once they finish.
    private AnimationController[] _transientAnimations;
    private bool _debugOverlay;
    private Theme _theme;
    private OverlayHandle[] _overlays;
    // Closed overlays that are still fading out.
    private OverlayHandle[] _leaving;
    private double _clock = 0;
    // Earliest time on `_clock` at which an element asked to be repainted.
    private double _nextFrame = double.infinity;
    private bool _focusVisible;
    private bool _reducedMotion;
    // Whether the application chose the value, so the system setting is ignored.
    private bool _reducedMotionSet;
    // Hovered element and its ancestors.
    private Element[] _hoverChain;
    private CursorShape _cursorShape = CursorShape.arrow;
    private string delegate() _clipboardRead;
    private void delegate(string) _clipboardWrite;
    // Clipboard contents when no platform provides one, as in tests.
    private string _fallbackClipboard = "";
    private bool _hasPointer;
    private Vec2 _lastPointer = Vec2(0, 0);
    // Element that keeps receiving the wheel during one scroll gesture.
    private Element _wheelTarget;
    private MonoTime _wheelLastTime;

    private struct ShortcutEntry
    {
        int id;
        Key key;
        Modifiers modifiers;
        void delegate() action;
    }

    private ShortcutEntry[] _shortcuts;
    private int _nextShortcutId = 1;
    private bool _closeRequested;
    package(dovetail) Platform _platform;

    /**
     * Called when the user or window manager requests closing the window.
     * Return true to allow closing, or false to keep the app open (for
     * example after prompting about unsaved changes).
     */
    bool delegate() onCloseRequest;

    /// Called when the operating system appearance changes.
    void delegate(SystemTheme theme) onSystemThemeChanged;

    /// Called when a file is dropped on the window (file:// path).
    void delegate(string path) onFileDrop;
    package(dovetail) bool _needsPump = true;
    package(dovetail) ulong _componentBuilds;
    package(dovetail) Renderer renderer;

    /// Mounts `rootWidget` and prepares the runtime for a first pump.
    this(Widget rootWidget, Theme theme, Size viewportSize, Platform platform = null)
    {
        assert(rootWidget !is null, "dovetail.ui: UiRuntime requires a root widget");
        assert(viewportSize.width > 0 && viewportSize.height > 0,
                "dovetail.ui: viewport size must be positive");
        _theme = theme;
        this.viewportSize = viewportSize;
        // Attached first so that the initial build sees the window.
        _platform = platform;
        _reducedMotion = platform is null || platform.reducedMotion();
        focus = new FocusTree(this);
        root = createRoot(rootWidget);
        markNeedsPump();
    }

    /// Active theme.
    @property Theme theme()
    {
        return _theme;
    }

    /// Switches the theme and rebuilds every component, including overlays.
    @property void theme(Theme value)
    {
        assert(value.font !is null, "dovetail.ui: theme requires a font");
        _theme = value;
        markComponentsDirty(root);
        foreach (handle; _overlays)
            markComponentsDirty(handle._element);
        markNeedsPump();
    }

    private void markComponentsDirty(Element element)
    {
        if (element is null)
            return;
        if (auto component = cast(ComponentElement) element)
            component.markDirty();
        foreach (child; element.directChildren())
            markComponentsDirty(child);
    }

    /**
     * True when transitions jump to their final state. Follows the system
     * setting until assigned; without a platform (as in tests) it is on.
     */
    @property bool reducedMotion() const
    {
        return _reducedMotion;
    }

    /// Overrides the system setting for reduced motion.
    @property void reducedMotion(bool value)
    {
        _reducedMotionSet = true;
        _reducedMotion = value;
        markNeedsPump();
    }

    /// True while the user navigates with the keyboard, which is when focus
    /// rings are shown. Pressing a pointer button turns it off.
    @property bool focusVisible() const
    {
        return _focusVisible;
    }

    private void setFocusVisible(bool value)
    {
        if (_focusVisible != value)
        {
            _focusVisible = value;
            markNeedsPump();
        }
    }

    /**
     * Value of `transition` for this frame while it heads for `target`. Call
     * it from an element's `paint`; frames follow until the target is reached.
     */
    double transition(ref Transition transition, double target, double seconds,
            Easing easing = Easing.easeOutCubic)
    {
        const double value = transition.step(target, _clock, _reducedMotion ? 0 : seconds, easing);
        if (transition.isMoving(_clock))
            requestFrameAt(_clock);
        return value;
    }

    /// Seconds of animation time since the runtime started.
    @property double clock() const
    {
        return _clock;
    }

    /// Repaints once `clock` reaches `time`. Call it from an element's `paint`
    /// for visuals that keep changing; it only lasts until the next frame.
    void requestFrameAt(double time)
    {
        if (time < _nextFrame)
            _nextFrame = time;
    }

    /// True when a pump/frame is needed.
    @property bool needsPump() const
    {
        return _needsPump;
    }

    /// The display list produced by the latest `pump`.
    @property DisplayList displayList()
    {
        return _displayList;
    }

    /// Marks the runtime as needing a rebuild/layout/paint on the next frame.
    void markNeedsPump()
    {
        _needsPump = true;
    }

    /// Updates the logical viewport size (for example on window resize).
    void setViewportSize(Size size)
    {
        if (size.width <= 0 || size.height <= 0)
            return;
        if (size != viewportSize)
        {
            viewportSize = size;
            markNeedsPump();
        }
    }

    /**
     * Flushes dirty components, rebuilds layout, arranges under loose
     * viewport constraints, and repaints the display list. Draws the theme
     * background first; the widget tree is painted on top.
     *
     * State changed during layout or paint requests another pump. When a
     * component `build` throws, the exception propagates and the component is
     * retried on the next pump.
     */
    void pump()
    {
        flushDirtyComponents();
        // Cleared before layout so requests made from here on are kept.
        _needsPump = false;
        _nextFrame = double.infinity;
        scope (failure)
            _needsPump = true;
        _displayList.clear();
        _displayList.fillRect(Rect(0, 0, viewportSize.width,
                viewportSize.height), Paint.solid(theme.colors.background));
        if (root !is null)
        {
            auto layoutRoot = root.buildLayout();
            if (layoutRoot !is null)
            {
                const size = layoutRoot.measure(Constraints.loose(viewportSize));
                layoutRoot.arrange(Rect(0, 0, size.width, size.height));
            }
            root.paint(_displayList, theme);
        }
        layoutAndPaintOverlays();
        if (_debugOverlay)
            paintDebugOverlay();
    }

    /// Current cursor shape requested by the element under the pointer.
    @property CursorShape cursorShape() const
    {
        return _cursorShape;
    }

    /**
     * Scroll-latching window in seconds. When a wheel event is handled by a
     * scrollable element, subsequent wheel events within this duration are
     * routed to that same scrollable even if the pointer drifts over a nested
     * or neighboring scroll view. Pointer down or expiry releases the latch.
     * Set to 0 to disable latching.
     */
    double wheelLockDuration = 0.35;

    /// True after {@link requestClose} was accepted or {@link quit} was called.
    @property bool closeRequested() const
    {
        return _closeRequested;
    }

    /// Requests application close through {@link onCloseRequest}.
    bool requestClose()
    {
        if (onCloseRequest !is null && !onCloseRequest())
            return false;
        _closeRequested = true;
        markNeedsPump();
        return true;
    }

    /// Unconditionally requests the application loop to exit.
    void quit()
    {
        _closeRequested = true;
        markNeedsPump();
    }

    /**
     * Registers a global shortcut for `key` with exact `modifiers`. Returns a
     * token for {@link unregisterShortcut}; shortcuts run before focused
     * widget key handling and even when nothing is focused.
     */
    int registerShortcut(Key key, Modifiers modifiers, void delegate() action)
    {
        assert(action !is null, "dovetail.ui: registerShortcut requires an action");
        const int id = _nextShortcutId++;
        _shortcuts ~= ShortcutEntry(id, key, modifiers, action);
        return id;
    }

    /// Removes a shortcut previously returned by {@link registerShortcut}.
    void unregisterShortcut(int token)
    {
        foreach (i, entry; _shortcuts)
        {
            if (entry.id == token)
            {
                _shortcuts = _shortcuts[0 .. i] ~ _shortcuts[i + 1 .. $];
                return;
            }
        }
    }

    private static bool sameModifiers(Modifiers a, Modifiers b) @safe
    {
        return a.shift == b.shift && a.ctrl == b.ctrl && a.alt == b.alt && a.meta == b.meta;
    }

    /// Updates the window title through the attached platform.
    void setWindowTitle(string title)
    {
        if (_platform !is null)
            _platform.setWindowTitle(title);
    }

    /// Enters or leaves fullscreen through the attached platform.
    void setWindowFullscreen(bool fullscreen)
    {
        if (_platform !is null)
            _platform.setFullscreen(fullscreen);
    }

    /// Resizes the window (logical pixels) through the attached platform.
    void setWindowSize(Size size)
    {
        if (_platform !is null)
            _platform.setWindowSize(size);
    }

    /// Sets the minimum window size (logical pixels).
    void setWindowMinimumSize(Size size)
    {
        if (_platform !is null)
            _platform.setWindowMinimumSize(size);
    }

    /// Sets the maximum window size (logical pixels).
    void setWindowMaximumSize(Size size)
    {
        if (_platform !is null)
            _platform.setWindowMaximumSize(size);
    }

    /// Minimizes the window through the attached platform.
    void minimizeWindow()
    {
        if (_platform !is null)
            _platform.minimizeWindow();
    }

    /// Maximizes or restores the window through the attached platform.
    void toggleMaximizeWindow()
    {
        if (_platform !is null)
            _platform.toggleMaximizeWindow();
    }

    /// True while the window is maximized.
    bool windowMaximized() const
    {
        return _platform !is null && _platform.windowMaximized();
    }

    /// Title bar style of the window, or `system` without a platform.
    TitleBarStyle titleBarStyle() const
    {
        return _platform !is null ? _platform.titleBarStyle() : TitleBarStyle.system;
    }

    /// Space occupied by native window buttons over the content.
    TitleBarMetrics titleBarMetrics()
    {
        return _platform !is null ? _platform.titleBarMetrics() : TitleBarMetrics.init;
    }

    /**
     * True when a press at `position` should move the window: it lands on an
     * element whose `isWindowDragArea` is set, with no interactive element
     * (focusable, or requesting its own cursor) and no overlay in between.
     */
    bool isWindowDragArea(Vec2 position)
    {
        for (auto element = pointerTarget(position); element !is null; element = element.parent)
        {
            if (element.isWindowDragArea)
                return true;
            if (element.canFocus || element.cursorAt(position) != CursorShape.arrow)
                return false;
        }
        return false;
    }

    /// Current operating-system appearance, or `SystemTheme.unknown`.
    SystemTheme systemTheme() const
    {
        return _platform !is null ? _platform.systemTheme() : SystemTheme.unknown;
    }

    /// Opens a native file-open dialog through the attached platform.
    void openFileDialog(string title, string defaultLocation, string[] extensions,
            bool allowMultiple, void delegate(string[]) onResult)
    {
        if (_platform !is null)
            _platform.openFileDialog(title, defaultLocation, extensions, allowMultiple, onResult);
        else if (onResult !is null)
            onResult([]);
    }

    /// Opens a native save dialog through the attached platform.
    void saveFileDialog(string title, string defaultLocation, string[] extensions,
            void delegate(string) onResult)
    {
        if (_platform !is null)
            _platform.saveFileDialog(title, defaultLocation, extensions, onResult);
        else if (onResult !is null)
            onResult("");
    }

    /// Delivers a dropped file path to {@link onFileDrop}.
    void dispatchFileDrop(string path)
    {
        if (onFileDrop !is null)
            onFileDrop(path);
        markNeedsPump();
    }

    /// Delivers a system appearance change to {@link onSystemThemeChanged}.
    void dispatchSystemTheme(SystemTheme theme)
    {
        if (onSystemThemeChanged !is null)
            onSystemThemeChanged(theme);
        markNeedsPump();
    }

    /// Number of currently shown overlays.
    @property size_t overlayCount() const
    {
        return _overlays.length;
    }

    /**
     * Installs platform clipboard callbacks used by text editing shortcuts.
     * Passing null callbacks falls back to an in-memory clipboard.
     */
    void setClipboardBackend(string delegate() read, void delegate(string) write)
    {
        _clipboardRead = read;
        _clipboardWrite = write;
    }

    /// Reads clipboard text (empty when unavailable or empty).
    string clipboardText()
    {
        if (_clipboardRead !is null)
        {
            const text = _clipboardRead();
            return text is null ? "" : text;
        }
        return _fallbackClipboard;
    }

    /// Replaces clipboard text through the installed backend or fallback.
    void setClipboardText(string text)
    {
        _fallbackClipboard = text;
        if (_clipboardWrite !is null)
            _clipboardWrite(text);
    }

    /**
     * Shows `content` in an overlay above the root tree. Returns a handle
     * used to update or close it.
     */
    OverlayHandle showOverlay(Widget content, OverlaySpec spec = OverlaySpec.init)
    {
        assert(content !is null, "dovetail.ui: showOverlay requires a widget");
        auto handle = new OverlayHandle(this, content, spec);
        handle._element = mountChild(content, null);
        if (spec.modal)
        {
            handle._savedFocus = focus.focused;
            handle._focusSaved = true;
        }
        _overlays ~= handle;
        if (spec.focusFirst && handle._element !is null)
        {
            Element[] candidates;
            handle._element.collectFocusable(candidates);
            const preferred = candidates.countUntil!(element => element.autofocus);
            if (candidates.length > 0)
                focus.requestFocus(candidates[preferred < 0 ? 0 : preferred]);
            else if (spec.modal)
                focus.requestFocus(null);
        }
        markNeedsPump();
        return handle;
    }

    package(dovetail) void updateOverlay(OverlayHandle handle, Widget content)
    {
        if (!handle._open)
            return;
        size_t found = size_t.max;
        foreach (i, entry; _overlays)
        {
            if (entry is handle)
            {
                found = i;
                break;
            }
        }
        if (found == size_t.max)
            return;
        handle._element = reconcileChild(handle._element, content, null);
        markNeedsPump();
    }

    package(dovetail) void closeOverlay(OverlayHandle handle)
    {
        size_t found = size_t.max;
        foreach (i, entry; _overlays)
        {
            if (entry is handle)
            {
                found = i;
                break;
            }
        }
        if (found == size_t.max)
        {
            handle._open = false;
            return;
        }
        handle._open = false;
        _overlays = _overlays[0 .. found] ~ _overlays[found + 1 .. $];
        if (!_reducedMotion && handle._spec.motion != OverlayMotion.none
                && handle._painted.length > 0)
        {
            // The element goes away now; its last frame fades out.
            handle._shown.jump(1);
            _leaving ~= handle;
        }
        if (handle._element !is null)
        {
            if (_pointerCapture !is null)
            {
                for (auto e = _pointerCapture; e !is null; e = e.parent)
                    if (e is handle._element)
                    {
                        _pointerCapture = null;
                        break;
                    }
            }
            handle._element.unmount();
            handle._element = null;
        }
        if (handle._focusSaved && handle._savedFocus !is null && handle._savedFocus.mounted)
            focus.requestFocus(handle._savedFocus);
        handle._savedFocus = null;
        handle._focusSaved = false;
        refreshHover();
        markNeedsPump();
    }

    private void dismissOverlay(OverlayHandle handle)
    {
        if (!handle._open)
            return;
        auto callback = handle._spec.onDismiss;
        closeOverlay(handle);
        if (callback !is null)
            callback();
    }

    /// Open overlays in bottom-to-top order.
    OverlayHandle[] openOverlays()
    {
        return _overlays.dup;
    }

    /// Returns the topmost open overlay, or null.
    OverlayHandle topOverlay()
    {
        foreach_reverse (handle; _overlays)
            if (handle._open)
                return handle;
        return null;
    }

    /**
     * Enables or disables the built-in debug overlay, which paints a compact
     * summary panel (element count, component builds, display-list commands)
     * over the top-left of the frame after the widget tree.
     */
    void setDebugOverlay(bool enabled)
    {
        if (_debugOverlay != enabled)
        {
            _debugOverlay = enabled;
            markNeedsPump();
        }
    }

    /// True while the debug overlay is enabled.
    @property bool debugOverlay() const
    {
        return _debugOverlay;
    }

    /// Number of component `build` calls since runtime creation.
    @property ulong componentBuilds() const
    {
        return _componentBuilds;
    }

    /// Number of elements currently in the tree.
    @property size_t elementCount()
    {
        return countElements(root);
    }

    /**
     * Registers `controller` so `App`'s frame loop (or explicit
     * `advanceAnimations`) ticks it. Idempotent.
     */
    void animate(AnimationController controller)
    {
        assert(controller !is null, "dovetail.ui: animate requires a controller");
        foreach (existing; _animations)
            if (existing is controller)
                return;
        _animations ~= controller;
        markNeedsPump();
    }

    /**
     * Ticks a single-use `controller` until it finishes or is stopped, then
     * drops it. Use for controllers created per transition; `animate` keeps
     * its controllers registered so they can be restarted.
     */
    package(dovetail) void animateOnce(AnimationController controller)
    {
        assert(controller !is null, "dovetail.ui: animateOnce requires a controller");
        _transientAnimations ~= controller;
        markNeedsPump();
    }

    /// Internal/test: controllers currently registered with the runtime.
    package(dovetail) @property size_t registeredAnimations() const
    {
        return _animations.length + _transientAnimations.length;
    }

    /// True when any registered animation controller is currently running.
    @property bool animationsActive() const
    {
        foreach (controller; _animations)
            if (controller.isAnimating)
                return true;
        foreach (controller; _transientAnimations)
            if (controller.isAnimating)
                return true;
        return _nextFrame < double.infinity;
    }

    /**
     * Advances every running registered animation by `dtSeconds`. Marks a
     * pump needed when any controller ticked.
     */
    void advanceAnimations(double dtSeconds)
    {
        if (!(dtSeconds > 0))
            return;
        _clock += dtSeconds;
        bool ticked = _clock >= _nextFrame;
        foreach (controller; _animations ~ _transientAnimations)
        {
            if (controller.isAnimating)
            {
                controller.tick(dtSeconds);
                ticked = true;
            }
        }
        AnimationController[] unfinished;
        foreach (controller; _transientAnimations)
            if (controller.isAnimating)
                unfinished ~= controller;
        _transientAnimations = unfinished;
        if (ticked)
            markNeedsPump();
    }

    /**
     * Returns an indented, human-readable dump of the element tree with widget
     * types, keys, and arranged bounds. Useful for debugging and test assertions.
     */
    string describeTree()
    {
        string output;
        describeElement(root, 0, output);
        return output;
    }

    /**
     * Builds a semantic accessibility tree snapshot from the mounted elements
     * (root tree plus overlays), including roles, labels, values, state, bounds
     * and focus. Native screen-reader bridging is backend-specific.
     */
    AccessibilityNode[] accessibilityTree()
    {
        AccessibilityNode[] nodes;
        if (root !is null)
        {
            auto node = collectAccessibility(root);
            if (!accessibilityEmpty(node))
                nodes ~= node;
        }
        foreach (handle; _overlays)
        {
            if (!handle._open || handle._element is null)
                continue;
            auto node = collectAccessibility(handle._element);
            if (!accessibilityEmpty(node))
                nodes ~= node;
        }
        return nodes;
    }

    private static bool accessibilityEmpty(const AccessibilityNode node)
    {
        return node.role == SemanticRole.generic && node.label.length == 0
            && node.value.length == 0 && node.children.length == 0;
    }

    private AccessibilityNode collectAccessibility(Element element)
    {
        if (element is null || !element.mounted)
            return AccessibilityNode.init;
        AccessibilityNode node;
        node.role = element.semanticRole;
        node.label = element.semanticLabel;
        node.value = element.semanticValue;
        node.enabled = element.semanticEnabled;
        node.selected = element.semanticSelected;
        node.focused = focus.focused is element;
        node.bounds = element.bounds;
        foreach (child; element.directChildren())
        {
            if (child is null)
                continue;
            auto childNode = collectAccessibility(child);
            const bool empty = childNode.role == SemanticRole.generic && childNode.label.length == 0
                && childNode.value.length == 0 && childNode.children.length == 0;
            if (!empty)
                node.children ~= childNode;
        }
        const bool selfEmpty = node.role == SemanticRole.generic
            && node.label.length == 0 && node.value.length == 0;
        if (selfEmpty && node.children.length == 0)
            return AccessibilityNode.init;
        if (selfEmpty && node.children.length == 1)
            return node.children[0];
        return node;
    }

    /// Unmounts the tree and clears pending work.
    void dispose()
    {
        auto overlays = _overlays;
        _overlays = null;
        _leaving = null;
        _nextFrame = double.infinity;
        foreach_reverse (handle; overlays)
        {
            handle._open = false;
            if (handle._element !is null)
            {
                handle._element.unmount();
                handle._element = null;
            }
        }
        if (root !is null)
        {
            root.unmount();
            root = null;
        }
        _dirtyComponents = null;
        _pointerCapture = null;
        _wheelTarget = null;
        _hoverChain = null;
        _animations = null;
        _transientAnimations = null;
        _windowFocus = null;
        _shortcuts = null;
        _platform = null;
        _closeRequested = false;
        _cursorShape = CursorShape.arrow;
        _needsPump = false;
    }

    private size_t countElements(Element element)
    {
        if (element is null)
            return 0;
        size_t count = 1;
        foreach (child; element.directChildren())
        {
            if (child !is null)
                count += countElements(child);
        }
        return count;
    }

    private void describeElement(Element element, int depth, ref string output)
    {
        if (element is null)
            return;
        foreach (_; 0 .. depth)
            output ~= "  ";
        output ~= typeid(element.widget).name;
        if (element.widget.key.length > 0)
            output ~= format(" key='%s'", element.widget.key);
        const bounds = element.bounds;
        if (bounds.width > 0 || bounds.height > 0)
            output ~= format(" bounds=(%.1f,%.1f %.1fx%.1f)", bounds.x,
                    bounds.y, bounds.width, bounds.height);
        output ~= "\n";
        foreach (child; element.directChildren())
        {
            if (child !is null)
                describeElement(child, depth + 1, output);
        }
    }

    private void paintDebugOverlay()
    {
        const string summary = format("Dovetail debug · %d elements · %d component builds · %d commands",
                countElements(root), _componentBuilds, _displayList.length);
        auto style = theme.textStyle(TextRole.caption);
        const shaped = shapeText(style, summary, 2000);
        const double boxHeight = shaped.height + 10;
        const box = Rect(8, viewportSize.height - boxHeight - 12, shaped.width + 16, boxHeight);
        _displayList.fillRoundedRect(box, 6, Paint.solid(Color(0, 0, 0, 0.68f)));
        _displayList.strokeRoundedRect(box, 6, Paint.solid(Color(1, 1, 1, 0.18f)), 1);
        _displayList.drawText(shaped, Vec2(box.x + 8, box.y + 5),
                Paint.solid(Color(1, 1, 1, 0.95f)));
    }

    /// Lays out and paints open overlays from bottom to top, then those that
    /// are still fading out.
    private void layoutAndPaintOverlays()
    {
        // Space already taken by stacked overlays at each edge.
        double topStack = 0;
        double bottomStack = 0;
        foreach (handle; _overlays)
        {
            if (!handle._open || handle._element is null)
                continue;
            const spec = handle._spec;
            const double shown = transition(handle._shown, 1,
                    spec.motion == OverlayMotion.none ? 0 : theme.motion);
            paintBarrier(spec, shown);
            auto node = handle._element.buildLayout();
            if (node is null)
            {
                handle._bounds = Rect.init;
                continue;
            }
            if (isFullHeight(spec.placement))
                handle._bounds = fullHeightRect(node, spec.placement);
            else
                handle._bounds = floatingRect(handle, node,
                        isAtTop(spec.placement) ? topStack : bottomStack);
            node.arrange(handle._bounds);

            const size_t first = _displayList.length;
            beginOverlay(handle, shown);
            handle._element.paint(_displayList, theme);
            endOverlay();
            // Closing removes the element at once; this copy is what fades out.
            handle._painted = _reducedMotion ? null : _displayList.slice(first,
                    _displayList.length);
        }
        paintLeavingOverlays();
    }

    /// Measures an overlay that fills the window's height at its left or right edge.
    private Rect fullHeightRect(LayoutNode node, OverlayPlacement placement)
    {
        const view = viewportSize;
        const size = node.measure(Constraints(0, view.width, view.height, view.height));
        const double width = size.width > 0 ? size.width : view.width;
        const double x = placement == OverlayPlacement.leftFullHeight ? 0 : view.width - width;
        return Rect(x, 0, width, view.height);
    }

    /// Measures and places any other overlay, keeping it inside the window.
    /// `stack` is the space taken at its edge; a stacked overlay adds its own.
    private Rect floatingRect(OverlayHandle handle, LayoutNode node, ref double stack)
    {
        const spec = handle._spec;
        const view = viewportSize;
        const size = node.measure(Constraints.loose(Size(max(0,
                view.width - 2 * spec.margin), max(0, view.height - 2 * spec.margin))));
        Vec2 position = overlayPosition(spec, size);
        if (isAtTop(spec.placement) || isAtBottom(spec.placement))
        {
            double inset = spec.offsetY;
            if (spec.stacked)
            {
                // Glides when an overlay below it in the stack goes away.
                inset += transition(handle._shift, stack, theme.motion);
                stack += size.height + overlayEdgeGap;
            }
            position.y += isAtTop(spec.placement) ? inset : -inset;
        }
        // The left and top edges win when the content is too large.
        return Rect(max(spec.margin, min(position.x,
                view.width - size.width - spec.margin)), max(spec.margin, min(position.y,
                view.height - size.height - spec.margin)), size.width, size.height);
    }

    /// Top-left corner that `spec.placement` asks for, before edge offsets,
    /// stacking and clamping to the window.
    private Vec2 overlayPosition(const OverlaySpec spec, Size size)
    {
        const double centerX = (viewportSize.width - size.width) / 2;
        const double right = viewportSize.width - size.width - overlayEdgeGap;
        const double bottom = viewportSize.height - size.height - overlayEdgeGap;
        const double anchorX = spec.anchor.x + spec.offsetX;
        const double above = spec.anchor.y - size.height - spec.offsetY;
        const double below = spec.anchor.y + spec.anchor.height + spec.offsetY;
        const bool fitsAbove = above >= 0;
        const bool fitsBelow = below + size.height <= viewportSize.height;
        final switch (spec.placement)
        {
        case OverlayPlacement.center:
            return Vec2(centerX, (viewportSize.height - size.height) / 2);
        case OverlayPlacement.topLeft:
            return Vec2(overlayEdgeGap, overlayEdgeGap);
        case OverlayPlacement.topCenter:
            return Vec2(centerX, overlayEdgeGap);
        case OverlayPlacement.topRight:
            return Vec2(right, overlayEdgeGap);
        case OverlayPlacement.bottomLeft:
            return Vec2(overlayEdgeGap, bottom);
        case OverlayPlacement.bottomCenter:
            return Vec2(centerX, bottom);
        case OverlayPlacement.bottomRight:
            return Vec2(right, bottom);
        case OverlayPlacement.atAnchor:
            return Vec2(anchorX, spec.anchor.y + spec.offsetY);
            // Anchored overlays flip to the other side only when they fit there.
        case OverlayPlacement.belowAnchor:
            return Vec2(anchorX, !fitsBelow
                    && fitsAbove ? above : below);
        case OverlayPlacement.aboveAnchor:
            return Vec2(anchorX, !fitsAbove
                    && fitsBelow ? below : above);
        case OverlayPlacement.leftFullHeight:
        case OverlayPlacement.rightFullHeight:
            assert(false, "dovetail.ui: full-height overlays have no floating position");
        }
    }

    /// Fades out the last picture of closed overlays and forgets finished ones.
    private void paintLeavingOverlays()
    {
        OverlayHandle[] leaving;
        foreach (handle; _leaving)
        {
            const double shown = transition(handle._shown, 0, theme.motionFast);
            if (!(shown > 0))
                continue;
            leaving ~= handle;
            paintBarrier(handle._spec, shown);
            beginOverlay(handle, shown);
            _displayList.append(handle._painted);
            endOverlay();
        }
        _leaving = leaving;
    }

    /// Darkens everything below a modal overlay.
    private void paintBarrier(const OverlaySpec spec, double shown)
    {
        if (spec.modal && spec.dimBarrier)
            _displayList.fillRect(Rect(0, 0, viewportSize.width,
                    viewportSize.height), Paint.solid(Color(0, 0, 0, 0.45f * shown)));
    }

    /// Applies the movement and opacity of an overlay that is `shown` (0 to 1).
    /// Must be matched by `endOverlay`.
    private void beginOverlay(OverlayHandle handle, double shown)
    {
        enum double riseDistance = 8;
        const spec = handle._spec;
        const double hidden = 1 - shown;
        Vec2 shift = Vec2(0, 0);
        final switch (spec.motion)
        {
        case OverlayMotion.none:
        case OverlayMotion.fade:
            break;
        case OverlayMotion.slide:
            shift.x = (spec.placement == OverlayPlacement.rightFullHeight
                    ? 1 : -1) * handle._bounds.width * hidden;
            break;
        case OverlayMotion.rise:
            // Menus come out of their anchor; those at the top edge drop down.
            const bool upwards = spec.placement == OverlayPlacement.center
                || isAtBottom(spec.placement) || handle._bounds.y < spec.anchor.y;
            shift.y = (upwards ? riseDistance : -riseDistance) * hidden;
            break;
        }
        _displayList.pushTransform(Mat2D.translation(shift.x, shift.y));
        _displayList.pushOpacity(spec.motion == OverlayMotion.slide ? 1 : shown);
    }

    /// Ends the drawing state of `beginOverlay`.
    private void endOverlay()
    {
        _displayList.popOpacity();
        _displayList.popTransform();
    }

    private void routePointerDown(Element target, PointerEvent ev)
    {
        _pointerCapture = null;
        Element focusTarget;
        for (auto element = target; element !is null; element = element.parent)
        {
            if (element.canFocus)
            {
                focusTarget = element;
                break;
            }
        }
        if (focusTarget is null || focusTarget.focusesOnPress)
            focus.requestFocus(focusTarget);
        for (auto element = target; element !is null; element = element.parent)
        {
            if (element.onPointerDown(ev))
            {
                _pointerCapture = element;
                _captureButton = ev.button;
                markNeedsPump();
                break;
            }
        }
    }

    /// Dispatches a pointer event through hit testing, overlays, and pointer capture.
    /// While an element has captured the pointer, presses and releases of other
    /// buttons are ignored so they cannot interrupt the gesture.
    void dispatchPointer(PointerEvent ev)
    {
        if (_pointerCapture !is null && ev.button != _captureButton
                && (ev.phase == PointerPhase.down || ev.phase == PointerPhase.up))
            return;
        if (ev.phase == PointerPhase.down || ev.phase == PointerPhase.move)
        {
            _lastPointer = ev.position;
            _hasPointer = true;
        }
        if (root is null && _overlays.length == 0)
            return;
        if (ev.phase == PointerPhase.down)
        {
            setFocusVisible(false);
            _wheelTarget = null;
            updateHover(ev.position);
            foreach_reverse (handle; _overlays)
            {
                if (!handle._open || handle._element is null || handle._spec.passthrough)
                    continue;
                if (handle._bounds.contains(ev.position))
                {
                    auto target = handle._element.hitTest(ev.position);
                    if (target !is null)
                    {
                        routePointerDown(target, ev);
                        return;
                    }
                    if (handle._spec.modal)
                        return;
                }
                else if (handle._spec.modal)
                {
                    if (handle._spec.dismissOnBarrier)
                        dismissOverlay(handle);
                    return;
                }
            }
            if (root !is null)
                routePointerDown(root.hitTest(ev.position), ev);
        }
        else if (ev.phase == PointerPhase.move)
        {
            const bool hoverChanged = updateHover(ev.position);
            if (_pointerCapture !is null)
            {
                if (_pointerCapture.onPointerMove(ev))
                    markNeedsPump();
            }
            else if (hoverChanged)
                markNeedsPump();
        }
        else if (ev.phase == PointerPhase.up || ev.phase == PointerPhase.cancel)
        {
            auto element = _pointerCapture;
            _pointerCapture = null;
            if (element !is null)
            {
                const handled = ev.phase == PointerPhase.up
                    ? element.onPointerUp(ev) : element.onPointerCancel(ev);
                if (handled)
                    markNeedsPump();
            }
            if (updateHover(ev.position))
                markNeedsPump();
        }
    }

    private Element pointerTarget(Vec2 position)
    {
        foreach_reverse (handle; _overlays)
        {
            if (!handle._open || handle._element is null || handle._spec.passthrough)
                continue;
            if (handle._bounds.contains(position))
            {
                auto hit = handle._element.hitTest(position);
                if (hit !is null)
                    return hit;
                if (handle._spec.modal)
                    return null;
            }
            else if (handle._spec.modal)
                return null;
        }
        return root !is null ? root.hitTest(position) : null;
    }

    private bool routeWheel(Element start, WheelEvent ev, out Element handler)
    {
        for (auto element = start; element !is null; element = element.parent)
        {
            if (element.onWheel(ev))
            {
                handler = element;
                return true;
            }
        }
        handler = null;
        return false;
    }

    /// Dispatches a wheel event, bubbling from the hit target to ancestors.
    /// During an active scroll gesture the previously handled scrollable keeps
    /// receiving wheel events even if the pointer moves over another view.
    void dispatchWheel(WheelEvent ev)
    {
        if (root is null && _overlays.length == 0)
            return;
        const now = MonoTime.currTime;
        const long lockNanos = wheelLockDuration > 0 ? cast(long)(
                wheelLockDuration * 1_000_000_000.0) : 0;
        Element handler;
        if (lockNanos > 0 && _wheelTarget !is null && _wheelTarget.mounted
                && (now - _wheelLastTime).total!"nsecs" <= lockNanos)
        {
            if (routeWheel(_wheelTarget, ev, handler))
            {
                _wheelTarget = handler;
                _wheelLastTime = now;
                markNeedsPump();
                return;
            }
        }
        _wheelTarget = null;
        auto target = pointerTarget(ev.position);
        if (target is null)
            return;
        if (routeWheel(target, ev, handler))
        {
            _wheelTarget = handler;
            _wheelLastTime = now;
            markNeedsPump();
        }
    }

    /// Dispatches a key event. Tab / Shift+Tab performs focus traversal.
    void dispatchKey(KeyEvent ev)
    {
        if (ev.action != KeyAction.release && isNavigationKey(ev.key))
            setFocusVisible(true);
        if (ev.action != KeyAction.release)
        {
            foreach (entry; _shortcuts)
            {
                if (entry.key == ev.key && sameModifiers(entry.modifiers, ev.modifiers))
                {
                    entry.action();
                    markNeedsPump();
                    return;
                }
            }
        }
        const bool tabWanted = focus.focused !is null && focus.focused.wantsTab
            && acceptsKeyboard(focus.focused);
        if (ev.action != KeyAction.release && ev.key == Key.tab && !tabWanted)
        {
            focus.focusNextIn(focusRoots(), ev.modifiers.shift);
            return;
        }
        if (ev.action != KeyAction.release && ev.key == Key.escape)
        {
            foreach_reverse (handle; _overlays)
            {
                if (!handle._open || handle._spec.passthrough)
                    continue;
                if (handle._spec.dismissOnEscape)
                {
                    dismissOverlay(handle);
                    return;
                }
                // A modal that ignores Escape also shields what is below it.
                if (handle._spec.modal)
                    break;
            }
        }
        auto focused = focus.focused;
        if (focused is null || !acceptsKeyboard(focused))
            return;
        const handled = ev.action == KeyAction.release ? focused.onKeyUp(ev) : focused.onKeyDown(
                ev);
        if (handled)
            markNeedsPump();
    }

    /// Keys that move the focus or operate the focused element.
    private static bool isNavigationKey(Key key) @safe
    {
        switch (key)
        {
        case Key.tab:
        case Key.up:
        case Key.down:
        case Key.left:
        case Key.right:
        case Key.home:
        case Key.end:
        case Key.enter:
        case Key.space:
            return true;
        default:
            return false;
        }
    }

    /// False when an open modal overlay covers `element`.
    private bool acceptsKeyboard(Element element)
    {
        auto top = element;
        while (top.parent !is null)
            top = top.parent;
        foreach_reverse (handle; _overlays)
        {
            if (!handle._open || handle._element is null)
                continue;
            if (handle._element is top)
                return true;
            if (handle._spec.modal)
                return false;
        }
        return true;
    }

    /**
     * Reports that the window gained or lost keyboard focus. Losing it cancels
     * any pointer gesture and clears the focused element; gaining it back
     * restores that element.
     */
    void dispatchWindowFocus(bool gained)
    {
        if (!gained)
        {
            if (_pointerCapture !is null)
            {
                auto captured = _pointerCapture;
                _pointerCapture = null;
                PointerEvent ev;
                ev.position = _lastPointer;
                ev.phase = PointerPhase.cancel;
                captured.onPointerCancel(ev);
                markNeedsPump();
            }
            if (focus.focused !is null)
                _windowFocus = focus.focused;
            focus.clearFocus();
            return;
        }
        // The setting may have changed while another window was active.
        if (!_reducedMotionSet && _platform !is null)
            _reducedMotion = _platform.reducedMotion();
        auto saved = _windowFocus;
        _windowFocus = null;
        if (saved is null || !saved.mounted || focus.focused !is null)
            return;
        if (acceptsKeyboard(saved))
        {
            focus.requestFocus(saved);
            return;
        }
        // A modal opened while the window was inactive: restore on close.
        foreach (handle; _overlays)
        {
            if (handle._open && handle._focusSaved && handle._savedFocus is null)
            {
                handle._savedFocus = saved;
                return;
            }
        }
    }

    private Element[] focusRoots()
    {
        foreach_reverse (handle; _overlays)
        {
            if (handle._open && handle._spec.modal && handle._element !is null)
                return [handle._element];
        }
        Element[] roots;
        if (root !is null)
            roots ~= root;
        foreach (handle; _overlays)
        {
            if (handle._open && handle._element !is null && !handle._spec.passthrough)
                roots ~= handle._element;
        }
        return roots;
    }

    private Element hoverTarget(Vec2 position)
    {
        foreach_reverse (handle; _overlays)
        {
            if (!handle._open || handle._element is null || handle._spec.passthrough)
                continue;
            if (handle._bounds.contains(position))
            {
                auto hit = handle._element.hitTest(position);
                if (hit !is null)
                    return hit;
                if (handle._spec.modal)
                    return null;
            }
            else if (handle._spec.modal)
                return null;
        }
        return root !is null ? root.hitTest(position) : null;
    }

    private bool updateHover(Vec2 position)
    {
        Element[] chain;
        for (auto element = hoverTarget(position); element !is null; element = element.parent)
            chain ~= element;
        bool changed;
        foreach (old; _hoverChain)
        {
            bool still = false;
            foreach (item; chain)
                if (item is old)
                {
                    still = true;
                    break;
                }
            if (!still && old.mounted && old.setHovered(false))
                changed = true;
        }
        foreach (item; chain)
        {
            if (item.setHovered(true))
                changed = true;
            if (item.onHoverMoved(position))
                changed = true;
        }
        _hoverChain = chain;
        CursorShape shape = CursorShape.arrow;
        foreach (element; chain)
        {
            const candidate = element.cursorAt(position);
            if (candidate != CursorShape.arrow)
            {
                shape = candidate;
                break;
            }
        }
        _cursorShape = shape;
        return changed;
    }

    private void refreshHover()
    {
        if (_hasPointer)
            updateHover(_lastPointer);
    }

    /// Dispatches IME composition text to the focused element.
    void dispatchTextEditing(string text, int start = 0, int length = 0)
    {
        auto focused = focus.focused;
        if (focused is null || !acceptsKeyboard(focused))
            return;
        if (focused.onTextEditing(text, start, length))
            markNeedsPump();
    }

    /// Dispatches committed UTF-8 text to the focused element.
    void dispatchTextInput(string text)
    {
        auto focused = focus.focused;
        if (focused is null || text.length == 0 || !acceptsKeyboard(focused))
            return;
        if (focused.onTextInput(text))
            markNeedsPump();
    }

    package(dovetail) void enqueueDirty(ComponentElement element)
    {
        if (!element._queued)
        {
            element._queued = true;
            _dirtyComponents ~= element;
        }
        markNeedsPump();
    }

    package(dovetail) void forgetPointer(Element element)
    {
        if (_pointerCapture is element)
            _pointerCapture = null;
    }

    package(dovetail) Element mountChild(Widget childWidget, Element parent)
    {
        assert(childWidget !is null, "dovetail.ui: child widgets must not be null");
        auto element = childWidget.createElement();
        // Release subscriptions of a subtree whose mount failed halfway.
        scope (failure)
            element.unmount();
        element.mount(this, parent);
        return element;
    }

    package(dovetail) Element reconcileChild(Element existing, Widget newWidget, Element parent)
    {
        if (newWidget is null)
        {
            if (existing !is null)
                existing.unmount();
            return null;
        }
        if (existing !is null && existing._mounted
                && typeid(existing.widget) is typeid(newWidget)
                && existing.widget.key == newWidget.key)
        {
            existing.update(newWidget);
            return existing;
        }
        if (existing !is null)
            existing.unmount();
        return mountChild(newWidget, parent);
    }

    package(dovetail) Element[] reconcileChildren(Element[] oldChildren,
            Widget[] newWidgets, Element parent)
    {
        auto used = new bool[oldChildren.length];
        Element[] result;
        result.reserve(newWidgets.length);
        Element[] fresh;
        scope (failure)
            foreach (element; fresh)
                element.unmount();
        foreach (newIndex, newWidget; newWidgets)
        {
            assert(newWidget !is null, "dovetail.ui: widget lists must not contain null entries");
            ptrdiff_t match = -1;
            if (newWidget.key.length > 0)
            {
                foreach (i, oldElement; oldChildren)
                {
                    if (!used[i] && oldElement !is null && oldElement._mounted
                            && oldElement.widget.key == newWidget.key
                            && typeid(oldElement.widget) is typeid(newWidget))
                    {
                        match = cast(ptrdiff_t) i;
                        break;
                    }
                }
            }
            else
            {
                if (newIndex < oldChildren.length && !used[newIndex] && oldChildren[newIndex]!is null
                        && oldChildren[newIndex]._mounted && oldChildren[newIndex].widget.key.length == 0
                        && typeid(oldChildren[newIndex].widget) is typeid(newWidget))
                {
                    match = cast(ptrdiff_t) newIndex;
                }
                else
                {
                    foreach (i, oldElement; oldChildren)
                    {
                        if (!used[i] && oldElement !is null && oldElement._mounted
                                && oldElement.widget.key.length == 0
                                && typeid(oldElement.widget) is typeid(newWidget))
                        {
                            match = cast(ptrdiff_t) i;
                            break;
                        }
                    }
                }
            }

            if (match >= 0)
            {
                used[match] = true;
                auto element = oldChildren[match];
                element.update(newWidget);
                result ~= element;
            }
            else
            {
                fresh ~= mountChild(newWidget, parent);
                result ~= fresh[$ - 1];
            }
        }
        foreach (i, oldElement; oldChildren)
        {
            if (!used[i] && oldElement !is null)
                oldElement.unmount();
        }
        return result;
    }

    private Element createRoot(Widget rootWidget)
    {
        auto element = rootWidget.createElement();
        element.mount(this, null);
        return element;
    }

    private void flushDirtyComponents()
    {
        int passes;
        while (_dirtyComponents.length > 0)
        {
            if (++passes > 100)
                throw new UiException("component rebuild loop detected (100 passes)");
            auto batch = _dirtyComponents;
            _dirtyComponents = null;
            size_t done;
            // On failure keep the failed component and the rest queued.
            scope (failure)
            {
                foreach (element; batch[done .. $])
                    element._queued = false;
                foreach (element; batch[done .. $])
                    if (element._mounted)
                        enqueueDirty(element);
            }
            foreach (i, element; batch)
            {
                done = i;
                element._queued = false;
                if (element._mounted && element._dirty)
                    element.rebuildNow();
            }
        }
    }
}
