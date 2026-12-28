/**
 * Menu rows and the floating surface shared by popup menus, dropdowns, context
 * menus and suggestion lists.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.menus;

import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent, WheelEvent;
import dovetail.geometry : Constraints, Rect, Size, Vec2;
import dovetail.icons : drawIcon, IconName;
import dovetail.layout : LayoutNode;
import dovetail.platform : CursorShape;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : ShapedText, shapeText;
import dovetail.theme : Elevation, Shadow, TextRole, Theme;
import dovetail.ui : Element, OverlayHandle, OverlayMotion, OverlayPlacement,
    OverlaySpec, RenderElement, SemanticRole, UiRuntime, Widget;

/// One item in a popup or context menu.
struct PopupMenuItem
{
    /// Display label.
    string label;
    /// Callback invoked when the item is chosen.
    void delegate() onSelected;
    /// Disabled items are painted dimmed and ignore clicks.
    bool enabled = true;
    /// Keyboard shortcut shown at the right edge. Display only.
    string shortcut;
    /// Optional icon before the label.
    IconName icon;
    /// Marks the current choice with a check mark.
    bool checked;
    /// True for a dividing line instead of an item.
    bool isSeparator;

    /// Creates a menu item.
    this(string label, void delegate() onSelected, bool enabled = true,
            string shortcut = "", IconName icon = IconName.none, bool checked = false)
    {
        this.label = label;
        this.onSelected = onSelected;
        this.enabled = enabled;
        this.shortcut = shortcut;
        this.icon = icon;
        this.checked = checked;
    }

    /// Creates a dividing line.
    static PopupMenuItem separator()
    {
        PopupMenuItem item;
        item.isSeparator = true;
        return item;
    }

    /// True when the item can be chosen.
    @property bool selectable() const
    {
        return enabled && !isSeparator && onSelected !is null;
    }
}

/// One row of an open menu. Created by `Menu`; public for `WidgetTester` queries.
final class MenuRow : Widget
{
    /// Item shown in this row.
    PopupMenuItem item;
    private MenuElement _menu;
    // Highlighted by a menu that never takes the focus.
    private bool _active;

    private this(PopupMenuItem item, MenuElement menu, bool active)
    {
        super("");
        this.item = item;
        _active = active;
        _menu = menu;
    }

    /// Creates the row element.
    override Element createElement()
    {
        return new MenuRowElement(this);
    }
}

/**
 * Floating list of menu rows. Arrow keys, Home and End move between rows,
 * Enter or Space chooses one. Scrolls when it is taller than its space. Most
 * code uses `PopupMenu`, `DropdownButton` or `ContextMenuRegion` instead.
 */
final class Menu : Widget
{
    /// Rows from top to bottom.
    PopupMenuItem[] items;
    /// Minimum width in logical pixels, such as that of the opening button.
    double minWidth;
    /// Highlighted row for menus that never take the focus, or -1.
    int activeIndex = -1;
    /// Called before an item's own callback, typically to close the menu.
    void delegate() onChosen;

    /// Creates a menu.
    this(PopupMenuItem[] items, double minWidth = 0, void delegate() onChosen = null, string key = "")
    {
        assert(minWidth >= 0, "dovetail.menus: Menu.minWidth must be non-negative");
        super(key);
        this.items = items.dup;
        this.minWidth = minWidth;
        this.onChosen = onChosen;
    }

    /// Creates the menu element.
    override Element createElement()
    {
        return new MenuElement(this);
    }
}

/**
 * Opens `items` as a menu in an overlay and returns its handle. The menu
 * closes before the chosen item's callback runs. `onDismiss` is called when it
 * is cancelled with Escape or a press outside.
 */
OverlayHandle showMenu(UiRuntime runtime, PopupMenuItem[] items, Rect anchor,
        OverlayPlacement placement, double offsetY = 0, double minWidth = 0,
        void delegate() onDismiss = null)
{
    assert(runtime !is null, "dovetail.menus: showMenu requires a runtime");
    OverlaySpec spec;
    spec.dimBarrier = false;
    spec.placement = placement;
    spec.anchor = anchor;
    spec.offsetY = offsetY;
    spec.motion = OverlayMotion.rise;
    spec.margin = 8;
    spec.onDismiss = onDismiss;
    OverlayHandle handle;
    handle = runtime.showOverlay(new Menu(items, minWidth, () { handle.close(); }), spec);
    // Start on the current choice.
    foreach (row; handle.contentElement.directChildren)
        if ((cast(MenuRow) row.widget).item.checked && row.canFocus)
            runtime.focus.requestFocus(row);
    return handle;
}

/// Space between the edge of a menu and its rows.
private enum double menuPadding = 5;

/// Stacks the rows and gives them all the width of the widest one.
private final class MenuNode : LayoutNode
{
    private MenuElement _owner;
    private LayoutNode[] _rows;
    private double[] _heights;
    // Height of all rows together, which may exceed the menu.
    private double _content = 0;

    this(MenuElement owner, LayoutNode[] rows)
    {
        _owner = owner;
        _rows = rows;
    }

    override Size measure(Constraints constraints)
    {
        double width = (cast(Menu) _owner.widget).minWidth;
        _heights = null;
        _content = 0;
        foreach (row; _rows)
        {
            const size = row.measure(Constraints(0, double.infinity, 0, double.infinity));
            _heights ~= size.height;
            _content += size.height;
            if (size.width + 2 * menuPadding > width)
                width = size.width + 2 * menuPadding;
        }
        return constraints.constrain(Size(width, _content + 2 * menuPadding));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
        const double overflow = _content + 2 * menuPadding - rect.height;
        _owner.limitScroll(overflow > 0 ? overflow : 0);
        double y = rect.y + menuPadding - _owner._scroll;
        foreach (i, row; _rows)
        {
            row.arrange(Rect(rect.x + menuPadding, y, rect.width - 2 * menuPadding, _heights[i]));
            y += _heights[i];
        }
    }
}

private final class MenuElement : RenderElement
{
    private Element[] _rows;
    private double _scroll = 0;
    private double _maxScroll = 0;
    // Whether any row has an icon or check mark, so all labels are indented.
    private bool _marks;

    this(Menu widget)
    {
        super(widget);
    }

    private Widget[] rowWidgets()
    {
        Widget[] rows;
        _marks = false;
        auto w = cast(Menu) widget;
        foreach (i, item; w.items)
        {
            rows ~= new MenuRow(item, this, i == w.activeIndex);
            _marks = _marks || item.checked || item.icon != IconName.none;
        }
        return rows;
    }

    /// Sets how far the menu can scroll and moves back into that range.
    private void limitScroll(double maximum) @safe
    {
        _maxScroll = maximum;
        _scroll = _scroll < 0 ? 0 : (_scroll > maximum ? maximum : _scroll);
    }

    /// Scrolls just far enough to show `row`; layout applies the limits.
    private void reveal(Rect row)
    {
        if (row.y < bounds.y + menuPadding)
            _scroll -= bounds.y + menuPadding - row.y;
        else if (row.y + row.height > bounds.y + bounds.height - menuPadding)
            _scroll += row.y + row.height - (bounds.y + bounds.height - menuPadding);
    }

    /// Closes the menu before running the item, which may open another overlay.
    private void choose(PopupMenuItem item)
    {
        auto w = cast(Menu) widget;
        if (w.onChosen !is null)
            w.onChosen();
        item.onSelected();
    }

    /// Focuses the first or last row that can be chosen.
    private void focusEdge(bool last)
    {
        Element[] rows;
        collectFocusable(rows);
        if (rows.length > 0)
            runtime.focus.requestFocus(last ? rows[$ - 1] : rows[0]);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _rows = runtime.reconcileChildren(null, rowWidgets(), this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _rows = runtime.reconcileChildren(_rows, rowWidgets(), this);
    }

    override void unmount()
    {
        foreach (row; _rows)
            row.unmount();
        _rows = null;
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _rows;
    }

    override LayoutNode buildLayout()
    {
        LayoutNode[] nodes;
        foreach (row; _rows)
            nodes ~= row.buildLayout();
        _layoutNode = new MenuNode(this, nodes);
        return _layoutNode;
    }

    override bool onWheel(WheelEvent ev)
    {
        if (_maxScroll <= 0)
            return false;
        _scroll -= ev.delta.y;
        limitScroll(_maxScroll);
        return true;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        paintFloating(list, theme, bounds, theme.radius);
        list.pushClipRect(Rect(bounds.x, bounds.y + 1, bounds.width, bounds.height - 2));
        foreach (row; _rows)
            row.paint(list, theme);
        list.popClip();
    }
}

/// Paints the shared background of menus and other small floating surfaces.
package(dovetail) void paintFloating(ref DisplayList list, Theme theme, Rect rect,
        double radius, Elevation elevation = Elevation.medium)
{
    const Shadow shadow = theme.shadow(elevation);
    list.drawShadow(rect, radius, shadow.blur, shadow.offsetY, shadow.color);
    list.fillRoundedRect(rect, radius, Paint.solid(theme.colors.raised));
    list.strokeRoundedRect(rect, radius, Paint.solid(theme.colors.outline), 1);
}

private final class MenuRowNode : LayoutNode
{
    private MenuRowElement _owner;
    private Theme _theme;
    ShapedText label;
    ShapedText shortcut;

    this(MenuRowElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    override Size measure(Constraints constraints)
    {
        const item = (cast(MenuRow) _owner.widget).item;
        if (item.isSeparator)
            return constraints.constrain(Size(0, 9));
        label = shapeText(_theme.textStyle(TextRole.label), item.label, double.infinity);
        double width = _owner.labelInset + label.width + 28;
        shortcut = ShapedText.init;
        if (item.shortcut.length > 0)
        {
            shortcut = shapeText(_theme.textStyle(TextRole.caption), item.shortcut, double.infinity);
            width += shortcut.width + 20;
        }
        return constraints.constrain(Size(width, label.height + 14));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class MenuRowElement : RenderElement
{
    private bool _pressed;

    this(MenuRow widget)
    {
        super(widget);
    }

    private MenuRow row() const
    {
        return cast(MenuRow) widget;
    }

    private double labelInset() const @trusted
    {
        return row._menu._marks ? 32 : 10;
    }

    @property override bool canFocus() const
    {
        return row.item.selectable;
    }

    @property override SemanticRole semanticRole() const
    {
        return row.item.isSeparator ? SemanticRole.generic : SemanticRole.button;
    }

    @property override string semanticLabel() const
    {
        return row.item.label;
    }

    @property override bool semanticEnabled() const
    {
        return row.item.selectable;
    }

    @property override bool semanticSelected() const
    {
        return row.item.checked;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new MenuRowNode(this, runtime.theme);
        return _layoutNode;
    }

    override void onFocusChanged(bool focused)
    {
        if (focused && _layoutNode !is null)
            row._menu.reveal(bounds);
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        return canFocus && bounds.contains(point) ? CursorShape.hand : CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        _pressed = canFocus && ev.button == PointerButton.left;
        return _pressed;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        const bool chosen = _pressed && bounds.contains(ev.position);
        _pressed = false;
        if (chosen)
            row._menu.choose(row.item);
        return true;
    }

    override bool onPointerCancel(PointerEvent ev)
    {
        cast(void) ev;
        _pressed = false;
        return true;
    }

    override bool onKeyDown(KeyEvent ev)
    {
        switch (ev.key)
        {
        case Key.up:
        case Key.down:
            runtime.focus.focusNext(row._menu, ev.key == Key.up);
            return true;
        case Key.home:
        case Key.end:
            row._menu.focusEdge(ev.key == Key.end);
            return true;
        case Key.enter:
        case Key.space:
            if (ev.action == KeyAction.press)
                row._menu.choose(row.item);
            return true;
        default:
            return false;
        }
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(MenuRowNode) _layoutNode;
        const item = row.item;
        const colors = theme.colors;
        const rect = bounds;
        if (item.isSeparator)
        {
            list.fillRect(Rect(rect.x + 4, rect.y + 4, rect.width - 8, 1),
                    Paint.solid(colors.outline));
            return;
        }
        const bool enabled = item.selectable;
        // One highlight at a time: the pointer's, or the keyboard's.
        if (enabled && (row._active || (runtime.focusVisible ? showsFocus : hovered)))
            list.fillRoundedRect(rect, theme.radiusSmall, Paint.solid(_pressed
                    ? colors.pressedTint : colors.hoverTint));
        const Color text = enabled ? colors.onSurface : colors.disabled;
        const icon = Rect(rect.x + 8, rect.y + (rect.height - 16) / 2, 16, 16);
        if (item.checked)
            drawIcon(list, IconName.check, icon, enabled ? colors.primary : text);
        else
            drawIcon(list, item.icon, icon, enabled ? colors.onSurfaceVariant : text);
        list.drawText(node.label, Vec2(rect.x + labelInset,
                rect.y + (rect.height - node.label.height) / 2), Paint.solid(text));
        if (!node.shortcut.empty)
            list.drawText(node.shortcut,
                    Vec2(rect.x + rect.width - 10 - node.shortcut.width,
                        rect.y + (rect.height - node.shortcut.height) / 2),
                    Paint.solid(enabled ? colors.onSurfaceVariant : text));
    }
}
