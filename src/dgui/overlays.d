/**
 * Overlay-based widgets built on `UiRuntime.showOverlay`: modal dialogs,
 * alerts, navigation drawers, tooltips, toasts, popup menus/dropdowns, and
 * right-click context menu regions.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.overlays;

import dgui.animation : AnimationController, Easing;
import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent, PointerPhase;
import dgui.geometry : Constraints, Insets, Mat2D, Rect, Size, Vec2;
import layout = dgui.layout;
import dgui.layout : Alignment, Axis, CrossAxisAlignment, LayoutNode,
    MainAxisAlignment, MainAxisSize;
import dgui.platform : CursorShape;
import dgui.render.displaylist : DisplayList;
import dgui.text : ShapedText, shapeText;
import dgui.theme : TextRole, Theme;
import dgui.ui : BuildContext, Element, OverlayHandle, OverlayPlacement,
    OverlaySpec, RenderElement, UiRuntime, Widget;
import dgui.widgets : Button, ButtonStyle, Column, ConstrainedBox, Container,
    Label, Row, SizedBox;
import std.math : PI;

// ---------------------------------------------------------------------------
// Dialog & AlertDialog
// ---------------------------------------------------------------------------

/// Modal dialog displaying an arbitrary content widget in a raised surface.
final class Dialog : Widget
{
    /// Content shown inside the dialog.
    Widget child;
    /// Called when the user dismisses the dialog; update state to remove it.
    void delegate() onDismiss;
    /// Whether clicking the barrier outside dismisses the dialog.
    bool dismissOnBarrier;
    /// Whether Escape dismisses the dialog.
    bool dismissOnEscape;
    /// Maximum content width in logical pixels.
    double maxWidth;

    /// Creates a modal dialog.
    this(Widget child, void delegate() onDismiss = null, bool dismissOnBarrier = true,
            bool dismissOnEscape = true, double maxWidth = 560, string key = "")
    {
        assert(child !is null, "dgui.overlays: Dialog requires a child");
        assert(maxWidth > 0, "dgui.overlays: Dialog.maxWidth must be positive");
        super(key);
        this.child = child;
        this.onDismiss = onDismiss;
        this.dismissOnBarrier = dismissOnBarrier;
        this.dismissOnEscape = dismissOnEscape;
        this.maxWidth = maxWidth;
    }

    /// Creates the dialog element.
    override Element createElement()
    {
        return new DialogElement(this);
    }
}

/// Convenience modal dialog with a title, message, and action widgets.
final class AlertDialog : Widget
{
    /// Dialog title.
    string title;
    /// Dialog body message.
    string message;
    /// Action widgets aligned to the bottom-right (typically buttons).
    Widget[] actions;
    /// Called when the user dismisses the dialog; update state to remove it.
    void delegate() onDismiss;
    /// Whether clicking the barrier outside dismisses the dialog.
    bool dismissOnBarrier;
    /// Whether Escape dismisses the dialog.
    bool dismissOnEscape;

    /// Creates an alert dialog.
    this(string title, string message, Widget[] actions = null, void delegate() onDismiss = null,
            bool dismissOnBarrier = true, bool dismissOnEscape = true, string key = "")
    {
        super(key);
        this.title = title;
        this.message = message;
        this.actions = actions.dup;
        this.onDismiss = onDismiss;
        this.dismissOnBarrier = dismissOnBarrier;
        this.dismissOnEscape = dismissOnEscape;
    }

    /// Creates the alert dialog element.
    override Element createElement()
    {
        return new DialogElement(this);
    }
}

private final class DialogElement : RenderElement
{
    private OverlayHandle _handle;
    private bool _dismissed;

    this(Widget widget)
    {
        super(widget);
    }

    private void delegate() currentOnDismiss()
    {
        if (auto d = cast(Dialog) widget)
            return d.onDismiss;
        return (cast(AlertDialog) widget).onDismiss;
    }

    private bool dismissOnBarrier()
    {
        if (auto d = cast(Dialog) widget)
            return d.dismissOnBarrier;
        return (cast(AlertDialog) widget).dismissOnBarrier;
    }

    private bool dismissOnEscape()
    {
        if (auto d = cast(Dialog) widget)
            return d.dismissOnEscape;
        return (cast(AlertDialog) widget).dismissOnEscape;
    }

    private Widget buildContent(Theme theme)
    {
        const colors = theme.colors;
        if (auto d = cast(Dialog) widget)
        {
            auto surface = new Container(d.child, Insets.all(20),
                    colors.surface, colors.outline.withAlpha(0.8f), 1, 14);
            return new ConstrainedBox(surface, 0, d.maxWidth, 0, double.infinity);
        }
        auto a = cast(AlertDialog) widget;
        Widget[] items;
        items ~= new Label(a.title, TextRole.heading);
        if (a.message.length > 0)
        {
            items ~= new SizedBox(0, 8);
            items ~= new Label(a.message, TextRole.body);
        }
        if (a.actions.length > 0)
        {
            items ~= new SizedBox(0, 16);
            items ~= new Row(a.actions, 10, MainAxisAlignment.end,
                    CrossAxisAlignment.center, MainAxisSize.min);
        }
        auto card = new Container(new Column(items, 0, MainAxisAlignment.start,
                CrossAxisAlignment.start, MainAxisSize.min), Insets.all(20),
                colors.surface, colors.outline.withAlpha(0.8f), 1, 14);
        return new ConstrainedBox(card, 240, 480, 0, double.infinity);
    }

    private OverlaySpec buildSpec()
    {
        OverlaySpec spec;
        spec.modal = true;
        spec.dimBarrier = true;
        spec.dismissOnBarrier = dismissOnBarrier();
        spec.dismissOnEscape = dismissOnEscape();
        spec.placement = OverlayPlacement.center;
        spec.focusFirst = true;
        spec.onDismiss = () {
            _dismissed = true;
            const callback = currentOnDismiss();
            if (callback !is null)
                callback();
        };
        return spec;
    }

    private void open()
    {
        if (_dismissed || (_handle !is null && _handle.isOpen))
            return;
        _handle = runtime.showOverlay(buildContent(runtime.theme), buildSpec());
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        open();
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        if (_handle !is null && _handle.isOpen)
            _handle.update(buildContent(runtime.theme));
        else if (_handle is null && !_dismissed)
            open();
    }

    override void unmount()
    {
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
        super.unmount();
    }

    override LayoutNode buildLayout()
    {
        return null;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        cast(void) list;
        cast(void) theme;
    }
}

// ---------------------------------------------------------------------------
// Drawer
// ---------------------------------------------------------------------------

/// Modal side drawer anchored to the left edge of the window.
final class Drawer : Widget
{
    /// Drawer content.
    Widget child;
    /// Whether the drawer is open.
    bool open;
    /// Called when the user dismisses the drawer (barrier click or Escape).
    void delegate() onClose;
    /// Drawer width in logical pixels.
    double width;

    /// Creates a drawer around `child`.
    this(Widget child, bool open = false, void delegate() onClose = null,
            double width = 280, string key = "")
    {
        assert(child !is null, "dgui.overlays: Drawer requires a child");
        assert(width > 0, "dgui.overlays: Drawer.width must be positive");
        super(key);
        this.child = child;
        this.open = open;
        this.onClose = onClose;
        this.width = width;
    }

    /// Creates the drawer element.
    override Element createElement()
    {
        return new DrawerElement(this);
    }
}

private final class DrawerElement : RenderElement
{
    private OverlayHandle _handle;
    private bool _wasOpen;

    this(Drawer widget)
    {
        super(widget);
    }

    private Widget buildContent()
    {
        auto w = cast(Drawer) widget;
        const colors = runtime.theme.colors;
        auto surface = new Container(w.child, Insets.all(20), colors.surface,
                colors.outline, 1, 0);
        return new SizedBox(surface, w.width, 0);
    }

    private void open()
    {
        auto w = cast(Drawer) widget;
        if (_handle !is null && _handle.isOpen)
            return;
        OverlaySpec spec;
        spec.modal = true;
        spec.dimBarrier = true;
        spec.dismissOnBarrier = true;
        spec.dismissOnEscape = true;
        spec.placement = OverlayPlacement.leftFullHeight;
        spec.focusFirst = true;
        spec.onDismiss = () {
            if (w.onClose !is null)
                w.onClose();
        };
        _handle = runtime.showOverlay(buildContent(), spec);
    }

    private void close()
    {
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        auto w = cast(Drawer) widget;
        _wasOpen = w.open;
        if (w.open)
            open();
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        auto w = cast(Drawer) widget;
        if (w.open != _wasOpen)
        {
            _wasOpen = w.open;
            if (w.open)
                open();
            else
                close();
        }
        else if (_handle !is null && _handle.isOpen)
            _handle.update(buildContent());
    }

    override void unmount()
    {
        close();
        super.unmount();
    }

    override LayoutNode buildLayout()
    {
        return null;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        cast(void) list;
        cast(void) theme;
    }
}

// ---------------------------------------------------------------------------
// Tooltip
// ---------------------------------------------------------------------------

/// Shows a small text tip below its child while the pointer hovers it.
final class Tooltip : Widget
{
    /// Wrapped widget whose hover area triggers the tip.
    Widget child;
    /// Tip text.
    string message;
    /// Vertical gap in logical pixels between child and tip.
    double gap;

    /// Creates a tooltip around `child`.
    this(Widget child, string message, double gap = 6, string key = "")
    {
        assert(child !is null, "dgui.overlays: Tooltip requires a child");
        assert(message.length > 0, "dgui.overlays: Tooltip message must not be empty");
        assert(gap >= 0, "dgui.overlays: Tooltip.gap must be non-negative");
        super(key);
        this.child = child;
        this.message = message;
        this.gap = gap;
    }

    /// Creates the tooltip element.
    override Element createElement()
    {
        return new TooltipElement(this);
    }
}

private final class TooltipElement : RenderElement
{
    private Element _child;
    private OverlayHandle _handle;

    this(Tooltip widget)
    {
        super(widget);
    }

    private Widget tipContent()
    {
        auto w = cast(Tooltip) widget;
        return new Container(new Label(w.message, TextRole.caption, Color(1, 1,
                1, 0.96f)), Insets(8, 4, 8, 4), Color(0.08f, 0.09f, 0.12f,
                0.96f), Color(1, 1, 1, 0.18f), 1, 6);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild((cast(Tooltip) widget).child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, (cast(Tooltip) widget).child, this);
        if (_handle !is null && _handle.isOpen)
            _handle.update(tipContent());
    }

    override void unmount()
    {
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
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

    override void onHoverChanged(bool hoveredValue)
    {
        if (hoveredValue)
        {
            if (_handle !is null && _handle.isOpen)
                return;
            OverlaySpec spec;
            spec.modal = false;
            spec.dimBarrier = false;
            spec.dismissOnBarrier = false;
            spec.dismissOnEscape = false;
            spec.passthrough = true;
            spec.focusFirst = false;
            spec.placement = OverlayPlacement.belowAnchor;
            spec.anchor = bounds;
            spec.offsetY = (cast(Tooltip) widget).gap;
            _handle = runtime.showOverlay(tipContent(), spec);
        }
        else if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        if (_child !is null)
            _child.paint(list, theme);
    }
}

// ---------------------------------------------------------------------------
// Toast
// ---------------------------------------------------------------------------

/// Non-modal toast message anchored near the bottom of the viewport. When
/// `durationSeconds` is positive the runtime's animation clock auto-dismisses
/// it after that delay and calls `onDismiss`.
final class Toast : Widget
{
    /// Message text.
    string message;
    /// Auto-dismiss delay in seconds; non-positive disables auto-dismiss.
    double durationSeconds;
    /// Called when the toast auto-dismisses.
    void delegate() onDismiss;

    /// Creates a toast.
    this(string message, double durationSeconds = 0, void delegate() onDismiss = null,
            string key = "")
    {
        assert(message.length > 0, "dgui.overlays: Toast message must not be empty");
        assert(durationSeconds >= 0, "dgui.overlays: Toast.durationSeconds must be non-negative");
        super(key);
        this.message = message;
        this.durationSeconds = durationSeconds;
        this.onDismiss = onDismiss;
    }

    /// Creates the toast element.
    override Element createElement()
    {
        return new ToastElement(this);
    }
}

private final class ToastElement : RenderElement
{
    private OverlayHandle _handle;
    private AnimationController _timer;
    private bool _dismissed;

    this(Toast widget)
    {
        super(widget);
    }

    private Widget buildContent()
    {
        auto w = cast(Toast) widget;
        return new Container(new Label(w.message, TextRole.body, Color(1, 1, 1,
                0.96f)), Insets(16, 10, 16, 10), Color(0.10f, 0.11f, 0.15f,
                0.96f), Color(1, 1, 1, 0.2f), 1, 10);
    }

    private void dismiss()
    {
        if (_dismissed)
            return;
        _dismissed = true;
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
        auto w = cast(Toast) widget;
        if (w.onDismiss !is null)
            w.onDismiss();
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        OverlaySpec spec;
        spec.modal = false;
        spec.dimBarrier = false;
        spec.dismissOnBarrier = false;
        spec.dismissOnEscape = false;
        spec.focusFirst = false;
        spec.placement = OverlayPlacement.bottomCenter;
        spec.offsetY = 8;
        _handle = runtime.showOverlay(buildContent(), spec);
        auto w = cast(Toast) widget;
        if (w.durationSeconds > 0)
        {
            _timer = new AnimationController(w.durationSeconds, Easing.linear);
            _timer.onCompleted = () { dismiss(); };
            runtime.animateOnce(_timer);
            _timer.forward();
        }
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        if (_handle !is null && _handle.isOpen)
            _handle.update(buildContent());
    }

    override void unmount()
    {
        if (_timer !is null)
        {
            _timer.stop();
            _timer = null;
        }
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
        super.unmount();
    }

    override LayoutNode buildLayout()
    {
        return null;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        cast(void) list;
        cast(void) theme;
    }
}

// ---------------------------------------------------------------------------
// PopupMenu, DropdownButton, ContextMenuRegion
// ---------------------------------------------------------------------------

/// One item in a popup or context menu.
struct PopupMenuItem
{
    /// Display label.
    string label;
    /// Callback invoked when the item is chosen.
    void delegate() onSelected;
    /// Disabled items are painted dimmed and ignore clicks.
    bool enabled = true;

    /// Creates an enabled menu item.
    this(string label, void delegate() onSelected, bool enabled = true)
    {
        this.label = label;
        this.onSelected = onSelected;
        this.enabled = enabled;
    }
}

private final class MenuHolder
{
    OverlayHandle handle;
}

/// Constructors for popup menus shown through the runtime overlay layer.
final class PopupMenu
{
    @disable this();

    private static Widget buildContent(UiRuntime runtime, PopupMenuItem[] items, MenuHolder holder)
    {
        const colors = runtime.theme.colors;
        auto style = runtime.theme.textStyle(TextRole.label);
        double itemWidth = 72;
        foreach (item; items)
        {
            const shaped = shapeText(style, item.label, double.infinity);
            const double width = shaped.width + 32;
            if (width > itemWidth)
                itemWidth = width;
        }
        Widget[] buttons;
        foreach (item; items)
            buttons ~= new SizedBox(buildItem(item, holder), itemWidth, 0);
        return new Container(new Column(buttons, 4, MainAxisAlignment.start,
                CrossAxisAlignment.start, MainAxisSize.min), Insets.all(6),
                colors.surface, colors.outline.withAlpha(0.8f), 1, 10);
    }

    private static Widget buildItem(PopupMenuItem item, MenuHolder holder)
    {
        void delegate() callback = null;
        if (item.enabled && item.onSelected !is null)
        {
            callback = () {
                if (holder.handle !is null && holder.handle.isOpen)
                    holder.handle.close();
                item.onSelected();
            };
        }
        return new Button(item.label, callback, ButtonStyle.secondary);
    }

    private static OverlaySpec buildSpec(OverlayPlacement placement, Rect anchor,
            void delegate() onDismiss)
    {
        OverlaySpec spec;
        spec.modal = true;
        spec.dimBarrier = false;
        spec.dismissOnBarrier = true;
        spec.dismissOnEscape = true;
        spec.placement = placement;
        spec.anchor = anchor;
        spec.focusFirst = true;
        spec.onDismiss = onDismiss;
        return spec;
    }

    /**
     * Shows a popup menu with its top-left near `position` and returns the
     * overlay handle. `onDismiss` is called when the menu is cancelled via
     * barrier click or Escape.
     */
    static OverlayHandle show(UiRuntime runtime, Vec2 position,
            PopupMenuItem[] items, void delegate() onDismiss = null)
    {
        assert(runtime !is null, "dgui.overlays: PopupMenu.show requires a runtime");
        auto holder = new MenuHolder();
        auto content = buildContent(runtime, items, holder);
        auto handle = runtime.showOverlay(content, buildSpec(OverlayPlacement.atAnchor,
                Rect(position.x, position.y, 0, 0), onDismiss));
        holder.handle = handle;
        return handle;
    }

    /**
     * Shows a popup menu anchored to `anchor` (for example below a button)
     * and returns the overlay handle.
     */
    static OverlayHandle showAt(UiRuntime runtime, Rect anchor, PopupMenuItem[] items,
            OverlayPlacement placement, void delegate() onDismiss = null)
    {
        assert(runtime !is null, "dgui.overlays: PopupMenu.showAt requires a runtime");
        auto holder = new MenuHolder();
        auto content = buildContent(runtime, items, holder);
        auto handle = runtime.showOverlay(content, buildSpec(placement, anchor, onDismiss));
        holder.handle = handle;
        return handle;
    }
}

/// Button that opens a popup list of string options and reports selections.
final class DropdownButton : Widget
{
    /// Selectable option labels.
    string[] options;
    /// Currently selected label.
    string value;
    /// Label shown when `value` is empty or not present in `options`.
    string placeholder;
    /// Called with the chosen option label.
    void delegate(string) onChanged;

    /// Creates a dropdown button.
    this(string[] options, string value, void delegate(string) onChanged = null,
            string placeholder = "Select...", string key = "")
    {
        super(key);
        this.options = options.dup;
        this.value = value;
        this.onChanged = onChanged;
        this.placeholder = placeholder;
    }

    /// Creates the dropdown button element.
    override Element createElement()
    {
        return new DropdownButtonElement(this);
    }
}

private final class DropdownButtonNode : LayoutNode
{
    private DropdownButtonElement _owner;
    private Theme _theme;
    ShapedText shaped;

    this(DropdownButtonElement owner, Theme theme)
    {
        _owner = owner;
        _theme = theme;
    }

    @trusted override Size measure(Constraints constraints)
    {
        const w = cast(DropdownButton) _owner.widget;
        auto style = _theme.textStyle(TextRole.label);
        const string display = w.value.length > 0 ? w.value : w.placeholder;
        shaped = shapeText(style, display, double.infinity);
        double widest = shaped.width;
        const placeholder = shapeText(style, w.placeholder, double.infinity);
        if (placeholder.width > widest)
            widest = placeholder.width;
        foreach (option; w.options)
        {
            const optionShaped = shapeText(style, option, double.infinity);
            if (optionShaped.width > widest)
                widest = optionShaped.width;
        }
        const double width = widest + 52 > 140 ? widest + 52 : 140;
        const double height = _theme.controlHeight;
        return constraints.constrain(Size(width, height));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class DropdownButtonElement : RenderElement
{
    private bool _focused;
    private OverlayHandle _handle;

    this(DropdownButton widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return (cast(DropdownButton) widget).onChanged !is null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new DropdownButtonNode(this, runtime.theme);
        return _layoutNode;
    }

    private PopupMenuItem makeOption(string option)
    {
        return PopupMenuItem(option, () {
            auto w = cast(DropdownButton) widget;
            if (w.onChanged !is null)
                w.onChanged(option);
        }, true);
    }

    private void openMenu()
    {
        auto w = cast(DropdownButton) widget;
        if (w.onChanged is null || (_handle !is null && _handle.isOpen))
            return;
        auto holder = new MenuHolder();
        PopupMenuItem[] items;
        foreach (option; w.options)
            items ~= makeOption(option);
        auto content = PopupMenu.buildContent(runtime, items, holder);
        OverlaySpec spec;
        spec.modal = true;
        spec.dimBarrier = false;
        spec.dismissOnBarrier = true;
        spec.dismissOnEscape = true;
        spec.placement = OverlayPlacement.belowAnchor;
        spec.anchor = bounds;
        spec.offsetY = 2;
        spec.focusFirst = true;
        _handle = runtime.showOverlay(content, spec);
        holder.handle = _handle;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        if (_handle !is null && _handle.isOpen)
        {
            _handle.close();
            _handle = null;
        }
    }

    override void unmount()
    {
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
        super.unmount();
    }

    override void onFocusChanged(bool focused)
    {
        _focused = focused;
        requestPump();
    }

    override void onHoverChanged(bool hovered)
    {
        cast(void) hovered;
        requestPump();
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        const w = cast(DropdownButton) widget;
        return w.onChanged !is null && bounds.contains(point) ? CursorShape.hand : CursorShape
            .arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(DropdownButton) widget;
        if (w.onChanged is null || !bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        openMenu();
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
        if ((ev.key == Key.space || ev.key == Key.enter || ev.key == Key.down)
                && (cast(DropdownButton) widget).onChanged !is null)
        {
            openMenu();
            return true;
        }
        return false;
    }

    override bool onKeyUp(KeyEvent ev)
    {
        return ev.key == Key.space || ev.key == Key.enter;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto node = cast(DropdownButtonNode) _layoutNode;
        if (node is null)
            return;
        const w = cast(DropdownButton) widget;
        const colors = theme.colors;
        const bool enabled = w.onChanged !is null;
        const Rect rect = bounds;
        const double radius = theme.radius;
        list.fillRoundedRect(rect, radius, Paint.solid(enabled
                ? colors.surfaceVariant : colors.surfaceVariant.withAlpha(0.5f)));
        const Color border = _focused ? colors.primary : (hovered && enabled
                ? colors.primary.withAlpha(0.7f) : colors.outline);
        list.strokeRoundedRect(rect, radius, Paint.solid(border), _focused ? 2 : 1);
        if (!node.shaped.empty)
        {
            const double textY = rect.y + (rect.height - node.shaped.height) / 2;
            const bool isValue = w.value.length > 0;
            list.drawText(node.shaped, Vec2(rect.x + 12, textY),
                    Paint.solid(!enabled ? colors.onSurfaceVariant.withAlpha(0.5f) : (isValue
                        ? colors.onSurface : colors.onSurfaceVariant)));
        }
        // Small downward chevron drawn from two rotated bars.
        const double cx = rect.x + rect.width - 16;
        const double cy = rect.y + rect.height / 2;
        list.pushTransform(Mat2D.translation(cx - 3, cy) * Mat2D.rotation(-PI / 4));
        list.fillRoundedRect(Rect(-1.2, -4, 2.4, 8), 1.2, Paint.solid(colors.onSurfaceVariant));
        list.popTransform();
        list.pushTransform(Mat2D.translation(cx + 3, cy) * Mat2D.rotation(PI / 4));
        list.fillRoundedRect(Rect(-1.2, -4, 2.4, 8), 1.2, Paint.solid(colors.onSurfaceVariant));
        list.popTransform();
    }
}

/// Wraps a child widget and opens a popup menu where the user right-clicks.
final class ContextMenuRegion : Widget
{
    /// Wrapped content.
    Widget child;
    /// Menu items shown on secondary click.
    PopupMenuItem[] items;

    /// Creates a context-menu region around `child`.
    this(Widget child, PopupMenuItem[] items, string key = "")
    {
        assert(child !is null, "dgui.overlays: ContextMenuRegion requires a child");
        super(key);
        this.child = child;
        this.items = items.dup;
    }

    /// Creates the context menu region element.
    override Element createElement()
    {
        return new ContextMenuRegionElement(this);
    }
}

private final class ContextMenuRegionElement : RenderElement
{
    private Element _child;
    private OverlayHandle _handle;

    this(ContextMenuRegion widget)
    {
        super(widget);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild((cast(ContextMenuRegion) widget).child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, (cast(ContextMenuRegion) widget).child, this);
        if (_handle !is null && _handle.isOpen)
        {
            _handle.close();
            _handle = null;
        }
    }

    override void unmount()
    {
        if (_handle !is null)
        {
            _handle.close();
            _handle = null;
        }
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

    override bool onPointerDown(PointerEvent ev)
    {
        auto w = cast(ContextMenuRegion) widget;
        if (ev.button != PointerButton.right || !bounds.contains(ev.position) || w.items.length == 0)
            return false;
        if (_handle !is null && _handle.isOpen)
            _handle.close();
        _handle = PopupMenu.show(runtime, ev.position, w.items);
        requestPump();
        return true;
    }
}
