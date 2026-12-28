/**
 * Widgets that divide a window or switch between views: split pane, tab bar and
 * page view.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.navigation;

import dovetail.animation : AnimationController, Easing, lerp, Transition;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dovetail.geometry : Constraints, Rect, Size, Vec2;
import dovetail.layout : Axis, LayoutNode;
import layout = dovetail.layout;
import dovetail.platform : CursorShape;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontWeight, ShapedText, shapeText;
import dovetail.theme : Elevation, TextRole, Theme;
import dovetail.ui : Element, RenderElement, UiRuntime, Widget;
import dovetail.widgets : SizedBox;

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
        assert(first !is null && second !is null,
                "dovetail.navigation: SplitPane requires both children");
        assert(split >= 0 && split <= 1, "dovetail.navigation: SplitPane.split must be in [0, 1]");
        assert(minFirst >= 0 && minSecond >= 0,
                "dovetail.navigation: SplitPane minimum extents must be non-negative");
        assert(handleThickness > 0,
                "dovetail.navigation: SplitPane.handleThickness must be positive");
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
    package(dovetail) Rect _handleRect = Rect(0, 0, 0, 0);
    package(dovetail) double _usableMain = 0;
    package(dovetail) double _paneOrigin = 0;

    this(SplitPane widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    package(dovetail) double currentRatio()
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
