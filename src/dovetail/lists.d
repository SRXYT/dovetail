/**
 * Scrolling collections: scrollbar and virtualized list, grid and table, which
 * build only the rows that are visible.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.lists;

import dovetail.animation : Transition;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent, WheelEvent;
import dovetail.geometry : Constraints, Insets, Rect, Size, Vec2;
import dovetail.icons : drawIcon, IconName;
import dovetail.layout : Axis, CrossAxisAlignment, LayoutNode, MainAxisAlignment, MainAxisSize;
import layout = dovetail.layout;
import dovetail.platform : CursorShape;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontWeight, ShapedText, shapeText;
import dovetail.theme : TextRole, Theme;
import dovetail.ui : BuildContext, Component, Element, RenderElement,
    SemanticRole, SingleChildElement, UiRuntime, Widget;
import dovetail.widgets : Align, Alignment, Column, Expanded, Padding, Row,
    ScrollController, SizedBox;
import std.algorithm : clamp, max, min;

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
        assert(controller !is null, "dovetail.lists: Scrollbar requires a controller");
        assert(thickness > 0, "dovetail.lists: Scrollbar.thickness must be positive");
        assert(minThumbExtent > 0, "dovetail.lists: Scrollbar.minThumbExtent must be positive");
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
        assert(itemCount >= 0, "dovetail.lists: ListView.itemCount must be non-negative");
        assert(itemExtent > 0, "dovetail.lists: ListView.itemExtent must be positive");
        assert(gap >= 0, "dovetail.lists: ListView.gap must be non-negative");
        assert(itemCount == 0 || itemBuilder !is null,
                "dovetail.lists: ListView requires an itemBuilder when itemCount > 0");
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

private final class ListViewNode : LayoutNode
{
    private ListViewElement _owner;
    private LayoutNode[] _rows;

    this(ListViewElement owner)
    {
        _owner = owner;
    }

    @trusted override Size measure(Constraints constraints)
    {
        return _owner.measureRows(constraints, _rows);
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
        _owner.arrangeRows(rect, _rows);
    }
}

private final class ListViewElement : RenderElement
{
    private ScrollController _controller;
    private bool _ownsController;
    // Mounted rows, which are consecutive, and the index of the first one.
    private Element[] _elements;
    private size_t _firstIndex;
    // Whether the item builder may give different widgets than before.
    private bool _widgetsDirty = true;
    // Extents of the latest layout, reported again when the controller changes.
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
        _layoutNode = new ListViewNode(this);
        return _layoutNode;
    }

    /// Mounts the rows visible under `constraints`, measures them into `rows`
    /// and returns the size of the list.
    private Size measureRows(Constraints constraints, out LayoutNode[] rows)
    {
        const w = cast(ListView) widget;
        const bool vertical = w.axis == Axis.vertical;
        const double available = vertical ? constraints.maxHeight : constraints.maxWidth;
        updateExtents(available);
        mountVisibleRows();

        // Rows fill the list across; without a limit they are as wide as they like.
        const double maxCross = vertical ? constraints.maxWidth : constraints.maxHeight;
        const bool crossBounded = maxCross != double.infinity;
        const double minCross = crossBounded ? maxCross : (vertical
                ? constraints.minWidth : constraints.minHeight);
        const rowConstraints = vertical ? Constraints(minCross, maxCross,
                w.itemExtent, w.itemExtent) : Constraints(w.itemExtent,
                w.itemExtent, minCross, maxCross);
        double widest = 0;
        foreach (element; _elements)
        {
            auto node = element !is null ? element.buildLayout() : null;
            if (node is null)
                node = new layout.SizedBox(0, 0);
            const size = node.measure(rowConstraints);
            widest = max(widest, vertical ? size.width : size.height);
            rows ~= node;
        }
        const double cross = crossBounded ? maxCross : widest;
        return constraints.constrain(vertical ? Size(cross,
                _lastViewportExtent) : Size(_lastViewportExtent, cross));
    }

    /// Computes the scroll range for a list of `available` length and keeps
    /// the offset inside it.
    private void updateExtents(double available)
    {
        const w = cast(ListView) widget;
        _lastStride = w.itemExtent + w.gap;
        _lastContentExtent = w.itemCount > 0 ? w.itemCount * _lastStride - w.gap : 0;
        if (available != double.infinity)
            _lastViewportExtent = available;
        else
            _lastViewportExtent = _lastContentExtent > 0 ? _lastContentExtent : w.itemExtent;
        _lastMaxOffset = max(0, _lastContentExtent - _lastViewportExtent);
        auto controller = ensureController();
        reportExtents();
        // Written so that NaN becomes 0.
        controller.offset = controller.offset >= 0 ? min(controller.offset, _lastMaxOffset) : 0;
    }

    private void reportExtents()
    {
        _controller.maxOffset = _lastMaxOffset;
        _controller.contentExtent = _lastContentExtent;
        _controller.viewportExtent = _lastViewportExtent;
    }

    /// Mounts the rows that are visible now, plus one on each side, keeps those
    /// that were mounted before and unmounts the others.
    private void mountVisibleRows()
    {
        auto w = cast(ListView) widget;
        const size_t count = w.itemCount;
        const double offset = _controller.offset;
        size_t first = min(count, cast(size_t)(offset / _lastStride));
        if (first > 0)
            first--;
        const size_t end = clamp(cast(size_t)((offset + _lastViewportExtent) / _lastStride) + 2,
                first, count);
        const size_t oldFirst = _firstIndex;
        const size_t oldEnd = oldFirst + _elements.length;
        if (!_widgetsDirty && first == oldFirst && end == oldEnd)
            return;

        Element[] elements;
        elements.reserve(end - first);
        foreach (index; first .. end)
        {
            if (index < oldFirst || index >= oldEnd)
                elements ~= runtime.mountChild(w.itemBuilder(cast(int) index), this);
            else if (_widgetsDirty)
                elements ~= runtime.reconcileChild(_elements[index - oldFirst],
                        w.itemBuilder(cast(int) index), this);
            else
                elements ~= _elements[index - oldFirst];
        }
        foreach (i, element; _elements)
        {
            const size_t index = oldFirst + i;
            if (element !is null && (index < first || index >= end))
                element.unmount();
        }
        _elements = elements;
        _firstIndex = first;
        _widgetsDirty = false;
    }

    private @trusted void arrangeRows(Rect rect, LayoutNode[] rows)
    {
        const w = cast(ListView) widget;
        foreach (i, node; rows)
        {
            const double start = (_firstIndex + i) * _lastStride - _controller.offset;
            node.arrange(w.axis == Axis.vertical ? Rect(rect.x, rect.y + start,
                    rect.width, w.itemExtent) : Rect(rect.x + start, rect.y,
                    w.itemExtent, rect.height));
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
            reportExtents();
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
        assert(itemCount >= 0, "dovetail.lists: GridView.itemCount must be non-negative");
        assert(columns > 0, "dovetail.lists: GridView.columns must be positive");
        assert(cellHeight > 0, "dovetail.lists: GridView.cellHeight must be positive");
        assert(itemCount == 0 || itemBuilder !is null,
                "dovetail.lists: GridView requires an itemBuilder when itemCount > 0");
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
        assert(headers.length > 0, "dovetail.lists: Table requires at least one column");
        assert(rowCount >= 0, "dovetail.lists: Table.rowCount must be non-negative");
        assert(rowHeight > 0 && headerHeight > 0,
                "dovetail.lists: Table row heights must be positive");
        assert(rowCount == 0 || cellBuilder !is null,
                "dovetail.lists: Table requires a cellBuilder when rowCount > 0");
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
