/**
 * UI runtime: declarative widgets, components, element reconciliation,
 * reactive dirty-subtree rebuilds, focus traversal, event dispatch, and
 * retained layout/paint into a display list.
 *
 * The runtime is platform- and renderer-agnostic: feed it pointer/key/text
 * events and a viewport size, call `pump()` to rebuild/layout/paint, then hand
 * `displayList` to any `Renderer`. `dgui.app.App` wires it to an SDL platform
 * and renderer; `dgui.testing.WidgetTester` drives it headlessly in tests.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.ui;

import dgui.animation : AnimationController;
import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerEvent, PointerPhase,
    TextInputEvent, WheelEvent;
import dgui.geometry : Constraints, Rect, Size, Vec2;
import dgui.layout : LayoutNode;
import dgui.reactive : ReactiveObserver, ReactiveSource, trackReads;
import dgui.render.displaylist : DisplayList;
import dgui.text : shapeText;
import dgui.theme : TextRole, Theme;
import std.format : format;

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
 * rebuilt on the next frame. Components keep any state (for example
 * `Signal!int` fields) across rebuilds.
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
    package(dgui) bool _mounted;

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

    /// Committed text input handler while focused.
    bool onTextInput(string text)
    {
        cast(void) text;
        return false;
    }

    /// Notifies the runtime that visuals changed and a pump is needed.
    package(dgui) void requestPump()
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
    package(dgui) bool _queued;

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

    package(dgui) void rebuildNow()
    {
        if (!_mounted)
            return;
        if (_building)
            throw new UiException("component rebuild loop detected");
        _dirty = false;
        foreach (source; _sources)
            source.detachObserver(this);
        _sources = null;
        _collected = null;

        _building = true;
        scope (exit)
            _building = false;
        Widget built;
        runtime._componentBuilds++;
        auto context = BuildContext(runtime.theme, runtime);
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

    package(dgui) this(UiRuntime runtime)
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
        Element[] list;
        if (root !is null)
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

    package(dgui) void forget(Element element)
    {
        if (_focused is element)
        {
            _focused = null;
            if (_runtime !is null)
                _runtime.markNeedsPump();
        }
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
    /// Active theme.
    Theme theme;
    /// Root element of the tree.
    Element root;
    /// Keyboard focus manager.
    FocusTree focus;
    /// Current logical viewport size.
    Size viewportSize;

    private DisplayList _displayList;
    private ComponentElement[] _dirtyComponents;
    private Element _pointerCapture;
    private AnimationController[] _animations;
    private bool _debugOverlay;
    package(dgui) bool _needsPump = true;
    package(dgui) ulong _componentBuilds;

    /// Mounts `rootWidget` and prepares the runtime for a first pump.
    this(Widget rootWidget, Theme theme, Size viewportSize)
    {
        assert(rootWidget !is null, "dgui.ui: UiRuntime requires a root widget");
        assert(viewportSize.width > 0 && viewportSize.height > 0,
                "dgui.ui: viewport size must be positive");
        this.theme = theme;
        this.viewportSize = viewportSize;
        focus = new FocusTree(this);
        root = createRoot(rootWidget);
        markNeedsPump();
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
     */
    void pump()
    {
        flushDirtyComponents();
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
        if (_debugOverlay)
            paintDebugOverlay();
        _needsPump = false;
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
        assert(controller !is null, "dgui.ui: animate requires a controller");
        foreach (existing; _animations)
            if (existing is controller)
                return;
        _animations ~= controller;
        markNeedsPump();
    }

    /// True when any registered animation controller is currently running.
    @property bool animationsActive() const
    {
        foreach (controller; _animations)
            if (controller.isAnimating)
                return true;
        return false;
    }

    /**
     * Advances every running registered animation by `dtSeconds`. Marks a
     * pump needed when any controller ticked.
     */
    void advanceAnimations(double dtSeconds)
    {
        if (!(dtSeconds > 0))
            return;
        bool ticked;
        foreach (controller; _animations)
        {
            if (controller.isAnimating)
            {
                controller.tick(dtSeconds);
                ticked = true;
            }
        }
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

    /// Unmounts the tree and clears pending work.
    void dispose()
    {
        if (root !is null)
        {
            root.unmount();
            root = null;
        }
        _dirtyComponents = null;
        _pointerCapture = null;
        _animations = null;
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
        const string summary = format("dgui debug · %d elements · %d component builds · %d commands",
                countElements(root), _componentBuilds, _displayList.length);
        auto style = theme.textStyle(TextRole.caption);
        const shaped = shapeText(style, summary, 2000);
        const box = Rect(8, 8, shaped.width + 16, shaped.height + 10);
        _displayList.fillRoundedRect(box, 6, Paint.solid(Color(0, 0, 0, 0.68f)));
        _displayList.strokeRoundedRect(box, 6, Paint.solid(Color(1, 1, 1, 0.18f)), 1);
        _displayList.drawText(shaped, Vec2(box.x + 8, box.y + 5),
                Paint.solid(Color(1, 1, 1, 0.95f)));
    }

    /// Dispatches a pointer event through hit testing and pointer capture.
    void dispatchPointer(PointerEvent ev)
    {
        if (root is null)
            return;
        if (ev.phase == PointerPhase.down)
        {
            auto target = root.hitTest(ev.position);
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
            focus.requestFocus(focusTarget);
            for (auto element = target; element !is null; element = element.parent)
            {
                if (element.onPointerDown(ev))
                {
                    _pointerCapture = element;
                    markNeedsPump();
                    break;
                }
            }
            target = null;
        }
        else if (ev.phase == PointerPhase.move)
        {
            if (_pointerCapture !is null && _pointerCapture.onPointerMove(ev))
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
        }
    }

    /// Dispatches a wheel event, bubbling from the hit target to ancestors.
    void dispatchWheel(WheelEvent ev)
    {
        if (root is null)
            return;
        for (auto element = root.hitTest(ev.position); element !is null; element = element.parent)
        {
            if (element.onWheel(ev))
            {
                markNeedsPump();
                return;
            }
        }
    }

    /// Dispatches a key event. Tab / Shift+Tab performs focus traversal.
    void dispatchKey(KeyEvent ev)
    {
        if (ev.action != KeyAction.release && ev.key == Key.tab)
        {
            focus.focusNext(root, ev.modifiers.shift);
            return;
        }
        auto focused = focus.focused;
        if (focused is null)
            return;
        const handled = ev.action == KeyAction.release ? focused.onKeyUp(ev) : focused.onKeyDown(
                ev);
        if (handled)
            markNeedsPump();
    }

    /// Dispatches committed UTF-8 text to the focused element.
    void dispatchTextInput(string text)
    {
        auto focused = focus.focused;
        if (focused is null || text.length == 0)
            return;
        if (focused.onTextInput(text))
            markNeedsPump();
    }

    package(dgui) void enqueueDirty(ComponentElement element)
    {
        if (!element._queued)
        {
            element._queued = true;
            _dirtyComponents ~= element;
        }
        markNeedsPump();
    }

    package(dgui) void forgetPointer(Element element)
    {
        if (_pointerCapture is element)
            _pointerCapture = null;
    }

    package(dgui) Element mountChild(Widget childWidget, Element parent)
    {
        assert(childWidget !is null, "dgui.ui: child widgets must not be null");
        auto element = childWidget.createElement();
        element.mount(this, parent);
        return element;
    }

    package(dgui) Element reconcileChild(Element existing, Widget newWidget, Element parent)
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

    package(dgui) Element[] reconcileChildren(Element[] oldChildren,
            Widget[] newWidgets, Element parent)
    {
        auto used = new bool[oldChildren.length];
        Element[] result;
        result.reserve(newWidgets.length);
        foreach (newIndex, newWidget; newWidgets)
        {
            assert(newWidget !is null, "dgui.ui: widget lists must not contain null entries");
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
                result ~= mountChild(newWidget, parent);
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
            foreach (element; batch)
            {
                element._queued = false;
                if (element._mounted && element._dirty)
                    element.rebuildNow();
            }
        }
    }
}
