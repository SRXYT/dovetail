/**
 * Overlay-based widgets built on `UiRuntime.showOverlay`: modal dialogs,
 * alerts, navigation drawers, tooltips, toasts, popup menus/dropdowns, and
 * right-click context menu regions.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.overlays;

import dovetail.animation : AnimationController, Easing;
import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dovetail.geometry : Constraints, Insets, Rect, Size, Vec2;
import dovetail.icons : drawIcon, IconName;
import layout = dovetail.layout;
import dovetail.layout : CrossAxisAlignment, LayoutNode, MainAxisAlignment, MainAxisSize;
import dovetail.menus : Menu, PopupMenuItem, showMenu;
import dovetail.platform : CursorShape, TitleBarStyle;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontWeight, ShapedText, shapeText;
import dovetail.theme : Elevation, TextRole, Theme;
import dovetail.ui : CustomWidget, Element, OverlayHandle, OverlayMotion,
    OverlayPlacement, OverlaySpec, RenderElement, SingleChildElement, UiRuntime, Widget;
import dovetail.widgets : Button, ButtonSize, ButtonStyle, Column,
    ConstrainedBox, Label, Row, SizedBox, Surface, TextField;

import std.string : CaseSensitive, indexOf;

/// Small colored icon inside overlay content.
private final class IconBox : CustomWidget
{
    private IconName _icon;
    private Color _color;

    this(IconName icon, Color color)
    {
        _icon = icon;
        _color = color;
    }

    override Size measure(Constraints constraints, Theme theme)
    {
        cast(void) theme;
        return constraints.constrain(Size(18, 18));
    }

    override void paint(ref DisplayList list, Rect bounds, Theme theme)
    {
        cast(void) theme;
        drawIcon(list, _icon, bounds, _color);
    }
}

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
        assert(child !is null, "dovetail.overlays: Dialog requires a child");
        assert(maxWidth > 0, "dovetail.overlays: Dialog.maxWidth must be positive");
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
        if (auto d = cast(Dialog) widget)
        {
            return new ConstrainedBox(new Surface(d.child, Insets.all(24),
                    theme.radiusLarge, Elevation.high), 0, d.maxWidth, 0, double.infinity);
        }
        auto a = cast(AlertDialog) widget;
        Widget[] items;
        auto title = new Label(a.title, TextRole.heading);
        title.weight = FontWeight.bold;
        items ~= title;
        if (a.message.length > 0)
        {
            items ~= new SizedBox(0, 10);
            items ~= new Label(a.message, TextRole.body, theme.colors.onSurfaceVariant);
        }
        if (a.actions.length > 0)
        {
            items ~= new SizedBox(0, 24);
            items ~= new Row(a.actions, 10, MainAxisAlignment.end,
                    CrossAxisAlignment.center, MainAxisSize.max);
        }
        auto card = new Surface(new Column(items, 0, MainAxisAlignment.start,
                CrossAxisAlignment.stretch, MainAxisSize.min), Insets.all(24),
                theme.radiusLarge, Elevation.high);
        return new ConstrainedBox(card, 280, 440, 0, double.infinity);
    }

    private OverlaySpec buildSpec()
    {
        OverlaySpec spec;
        spec.modal = true;
        spec.dimBarrier = true;
        spec.dismissOnBarrier = dismissOnBarrier();
        spec.dismissOnEscape = dismissOnEscape();
        spec.placement = OverlayPlacement.center;
        spec.margin = 16;
        spec.motion = OverlayMotion.rise;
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
        assert(child !is null, "dovetail.overlays: Drawer requires a child");
        assert(width > 0, "dovetail.overlays: Drawer.width must be positive");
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
        // Native window buttons and the drag strip cover the top of the content
        // when the application draws its own title bar.
        const double top = runtime.titleBarStyle == TitleBarStyle.overlay
            ? runtime.titleBarMetrics.height : 0;
        return new SizedBox(new Surface(w.child, Insets(20, 20 + top, 20, 20), 0,
                Elevation.high), w.width, 0);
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
        spec.motion = OverlayMotion.slide;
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
        assert(child !is null, "dovetail.overlays: Tooltip requires a child");
        assert(message.length > 0, "dovetail.overlays: Tooltip message must not be empty");
        assert(gap >= 0, "dovetail.overlays: Tooltip.gap must be non-negative");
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

private final class TooltipElement : SingleChildElement
{
    private OverlayHandle _handle;

    this(Tooltip widget)
    {
        super(widget);
    }

    private Widget tipContent()
    {
        auto w = cast(Tooltip) widget;
        const colors = runtime.theme.colors;
        return new Surface(new Label(w.message, TextRole.caption,
                colors.onSurface), Insets(9, 5, 9, 5),
                runtime.theme.radiusSmall, Elevation.medium);
    }

    override protected Widget childWidget()
    {
        return (cast(Tooltip) widget).child;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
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
        super.unmount();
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
}

// ---------------------------------------------------------------------------
// Toast
// ---------------------------------------------------------------------------

/// Meaning of a toast; selects its icon and accent color.
enum ToastKind
{
    /// Plain message without an icon.
    neutral,
    /// Something worth knowing.
    info,
    /// Something worked.
    success,
    /// Something needs attention.
    warning,
    /// Something failed.
    error,
}

/**
 * Non-modal message near the bottom of the viewport; several toasts pile up.
 * When `durationSeconds` is positive the runtime's animation clock
 * auto-dismisses it after that delay and calls `onDismiss`.
 */
final class Toast : Widget
{
    /// Message text.
    string message;
    /// Auto-dismiss delay in seconds; non-positive disables auto-dismiss.
    double durationSeconds;
    /// Called when the toast is dismissed by its timer or its action.
    void delegate() onDismiss;
    /// Meaning of the message.
    ToastKind kind;
    /// Label of the optional action button, such as "Undo".
    string actionLabel;
    /// Called when the action button is pressed; the toast then closes.
    void delegate() onAction;
    /// Distance from the bottom edge of the window in logical pixels.
    double bottomInset = 16;

    /// Creates a toast.
    this(string message, double durationSeconds = 0, void delegate() onDismiss = null,
            string key = "", ToastKind kind = ToastKind.neutral,
            string actionLabel = "", void delegate() onAction = null)
    {
        assert(message.length > 0, "dovetail.overlays: Toast message must not be empty");
        assert(durationSeconds >= 0,
                "dovetail.overlays: Toast.durationSeconds must be non-negative");
        super(key);
        this.message = message;
        this.durationSeconds = durationSeconds;
        this.onDismiss = onDismiss;
        this.kind = kind;
        this.actionLabel = actionLabel;
        this.onAction = onAction;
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
        const colors = runtime.theme.colors;
        Widget[] parts;
        final switch (w.kind)
        {
        case ToastKind.neutral:
            break;
        case ToastKind.info:
            parts ~= new IconBox(IconName.info, colors.primary);
            break;
        case ToastKind.success:
            parts ~= new IconBox(IconName.success, colors.success);
            break;
        case ToastKind.warning:
            parts ~= new IconBox(IconName.warning, colors.warning);
            break;
        case ToastKind.error:
            parts ~= new IconBox(IconName.error, colors.error);
            break;
        }
        parts ~= new Label(w.message, TextRole.body, colors.onSurface);
        const bool hasAction = w.actionLabel.length > 0 && w.onAction !is null;
        if (hasAction)
        {
            auto action = new Button(w.actionLabel, () {
                auto current = cast(Toast) widget;
                dismiss();
                current.onAction();
            }, ButtonStyle.ghost, "toast-action");
            action.size = ButtonSize.small;
            parts ~= action;
        }
        return new Surface(new Row(parts, 10, MainAxisAlignment.start,
                CrossAxisAlignment.center, MainAxisSize.min), hasAction ? Insets(16, 6,
                8, 6) : Insets(16, 11, 16, 11), runtime.theme.radius, Elevation.medium);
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
        // The runtime already leaves 8 pixels at the edge.
        spec.offsetY = (cast(Toast) widget).bottomInset - 8;
        spec.stacked = true;
        spec.motion = OverlayMotion.rise;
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

/// Popup menus shown through the runtime overlay layer.
final class PopupMenu
{
    @disable this();

    /**
     * Shows a popup menu with its top-left near `position` and returns the
     * overlay handle. `onDismiss` is called when the menu is cancelled via
     * barrier click or Escape.
     */
    static OverlayHandle show(UiRuntime runtime, Vec2 position,
            PopupMenuItem[] items, void delegate() onDismiss = null)
    {
        return showMenu(runtime, items, Rect(position.x, position.y, 0, 0),
                OverlayPlacement.atAnchor, 0, 0, onDismiss);
    }

    /**
     * Shows a popup menu anchored to `anchor` (for example below a button)
     * and returns the overlay handle.
     */
    static OverlayHandle showAt(UiRuntime runtime, Rect anchor, PopupMenuItem[] items,
            OverlayPlacement placement, void delegate() onDismiss = null)
    {
        return showMenu(runtime, items, anchor, placement, 0, 0, onDismiss);
    }
}

/// Button that opens a menu below itself.
final class MenuButton : Widget
{
    /// Button text.
    string label;
    /// Returns the entries; called each time the menu opens.
    PopupMenuItem[]delegate() items;
    /// Optional icon before the label; alone when the label is empty.
    IconName icon;
    /// Visual style of the button.
    ButtonStyle style = ButtonStyle.plain;
    /// Height and padding of the button.
    ButtonSize size = ButtonSize.small;

    /// Creates a menu button.
    this(string label, PopupMenuItem[]delegate() items, string key = "")
    {
        assert(items !is null, "dovetail.overlays: MenuButton requires items");
        super(key);
        this.label = label;
        this.items = items;
    }

    /// Creates the menu button element.
    override Element createElement()
    {
        return new MenuButtonElement(this);
    }
}

private final class MenuButtonElement : SingleChildElement
{
    private OverlayHandle _handle;

    this(MenuButton widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        auto w = cast(MenuButton) widget;
        auto button = new Button(w.label, &open, w.style);
        button.icon = w.icon;
        button.size = w.size;
        button.keepsFocus = true;
        return button;
    }

    private void open()
    {
        close();
        _handle = showMenu(runtime, (cast(MenuButton) widget).items(), bounds,
                OverlayPlacement.belowAnchor);
    }

    private void close()
    {
        if (_handle !is null)
            _handle.close();
        _handle = null;
    }

    override void unmount()
    {
        close();
        super.unmount();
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
        }, true, "", IconName.none, option == (cast(DropdownButton) widget).value);
    }

    private void openMenu()
    {
        auto w = cast(DropdownButton) widget;
        if (w.onChanged is null || (_handle !is null && _handle.isOpen))
            return;
        PopupMenuItem[] items;
        foreach (option; w.options)
            items ~= makeOption(option);
        _handle = showMenu(runtime, items, bounds, OverlayPlacement.belowAnchor, 4, bounds.width);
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
        const bool open = _handle !is null && _handle.isOpen;
        const Rect rect = bounds;
        list.fillRoundedRect(rect, theme.radius, Paint.solid(enabled
                ? colors.surfaceVariant : colors.surfaceVariant.withAlpha(0.5f)));
        const double hover = enabled ? hoverAmount : 0;
        if (hover > 0)
            list.fillRoundedRect(rect, theme.radius,
                    Paint.solid(colors.hoverTint.withAlpha(colors.hoverTint.a * hover)));
        list.strokeRoundedRect(rect, theme.radius, Paint.solid(open
                ? colors.primary : colors.outline), 1);
        paintFocusRing(list, theme, rect, theme.radius);
        const Color quiet = enabled ? colors.onSurfaceVariant : colors.disabled;
        if (!node.shaped.empty)
            list.drawText(node.shaped, Vec2(rect.x + 12,
                    rect.y + (rect.height - node.shaped.height) / 2),
                    Paint.solid(enabled && w.value.length > 0 ? colors.onSurface : quiet));
        drawIcon(list, IconName.chevronDown, Rect(rect.x + rect.width - 28,
                rect.y + (rect.height - 16) / 2, 16, 16), quiet);
    }
}

/**
 * Search field that lists matching suggestions below while typing. Arrow keys
 * pick one, Enter or a click accepts it, Escape hides the list.
 *
 * Controlled like `TextField`: store the text from `onChanged` and pass it
 * back as `value`.
 */
final class SearchBox : Widget
{
    /// Current text.
    string value;
    /// Every possible suggestion; those containing `value` are listed.
    string[] suggestions;
    /// Called with the new text when the user edits it or accepts a suggestion.
    void delegate(string) onChanged;
    /// Called when a suggestion is accepted or Enter is pressed.
    void delegate(string) onSubmitted;
    /// Placeholder shown while `value` is empty.
    string placeholder = "Search";
    /// Most suggestions listed at once.
    int maxSuggestions = 8;

    /// Creates a search box.
    this(string value, string[] suggestions, void delegate(string) onChanged,
            void delegate(string) onSubmitted = null, string key = "")
    {
        assert(onChanged !is null, "dovetail.overlays: SearchBox requires onChanged");
        super(key);
        this.value = value;
        this.suggestions = suggestions;
        this.onChanged = onChanged;
        this.onSubmitted = onSubmitted;
    }

    /// Creates the search box element.
    override Element createElement()
    {
        return new SearchBoxElement(this);
    }
}

private final class SearchBoxElement : RenderElement
{
    private Element _field;
    private OverlayHandle _handle;
    // Suggestions listed now, and the highlighted one or -1.
    private string[] _matches;
    private int _active = -1;
    // Text for which the user closed the list; it opens again after an edit.
    private string _hiddenFor;

    this(SearchBox widget)
    {
        super(widget);
    }

    private Widget fieldWidget()
    {
        auto w = cast(SearchBox) widget;
        auto field = new TextField(w.value, w.placeholder, (string text) {
            _hiddenFor = null;
            _active = -1;
            (cast(SearchBox) widget).onChanged(text);
        }, "search-field");
        field.icon = IconName.search;
        field.clearable = true;
        field.keyFilter = &filterKey;
        field.onFocus = (bool focused) {
            // A press on a suggestion takes the focus before it is accepted.
            if (focused || _handle is null || !_handle.isOpen || !_handle.contentElement.hovered)
                syncMenu(focused);
        };
        field.onSubmitted = (string text) { submit(text); };
        return field;
    }

    /// Handles list navigation before the text field sees the key.
    private bool filterKey(KeyEvent ev)
    {
        if (_handle is null || !_handle.isOpen || _matches.length == 0)
            return false;
        const int count = cast(int) _matches.length;
        switch (ev.key)
        {
        case Key.down:
            _active = (_active + 1) % count;
            break;
        case Key.up:
            _active = _active <= 0 ? count - 1 : _active - 1;
            break;
        case Key.enter:
            if (_active < 0)
                return false;
            accept(_matches[_active]);
            return true;
        default:
            return false;
        }
        _handle.update(menu());
        return true;
    }

    /// Reports `text` as final and closes the list.
    private void submit(string text)
    {
        hide(text);
        auto w = cast(SearchBox) widget;
        if (w.onSubmitted !is null)
            w.onSubmitted(text);
    }

    /// Takes over a suggestion and returns the focus to the field.
    private void accept(string text)
    {
        hide(text);
        (cast(SearchBox) widget).onChanged(text);
        runtime.focus.requestFocus(_field);
        submit(text);
    }

    /// Closes the list until the text differs from `text`.
    private void hide(string text)
    {
        _hiddenFor = text;
        _active = -1;
        if (_handle !is null)
            _handle.close();
        _handle = null;
    }

    /// A function of its own so that each item captures its own `text`.
    private PopupMenuItem option(string text)
    {
        return PopupMenuItem(text, () { accept(text); });
    }

    private Widget menu()
    {
        PopupMenuItem[] items;
        foreach (match; _matches)
            items ~= option(match);
        auto result = new Menu(items, bounds.width);
        result.activeIndex = _active;
        return result;
    }

    /// Opens, updates or closes the list to match the current text.
    private void syncMenu(bool focused)
    {
        auto w = cast(SearchBox) widget;
        _matches = null;
        if (focused && w.value.length > 0 && w.value != _hiddenFor)
            foreach (suggestion; w.suggestions)
                if (_matches.length < w.maxSuggestions
                        && suggestion.indexOf(w.value, CaseSensitive.no) >= 0)
                    _matches ~= suggestion;
        if (_matches.length == 0)
        {
            if (_handle !is null)
                _handle.close();
            _handle = null;
            return;
        }
        if (_active >= cast(int) _matches.length)
            _active = -1;
        if (_handle !is null && _handle.isOpen)
        {
            _handle.update(menu());
            return;
        }
        OverlaySpec spec;
        spec.modal = false;
        spec.focusFirst = false;
        spec.placement = OverlayPlacement.belowAnchor;
        spec.motion = OverlayMotion.rise;
        spec.anchor = bounds;
        spec.offsetY = 4;
        spec.onDismiss = () { hide((cast(SearchBox) widget).value); };
        _handle = runtime.showOverlay(menu(), spec);
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _field = runtime.mountChild(fieldWidget(), this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _field = runtime.reconcileChild(_field, fieldWidget(), this);
        syncMenu(runtime.focus.focused is _field);
    }

    override void unmount()
    {
        if (_handle !is null)
            _handle.close();
        _handle = null;
        if (_field !is null)
            _field.unmount();
        _field = null;
        super.unmount();
    }

    override Element[] directChildren()
    {
        return _field !is null ? [_field] : null;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = _field.buildLayout();
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        _field.paint(list, theme);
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
        assert(child !is null, "dovetail.overlays: ContextMenuRegion requires a child");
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

private final class ContextMenuRegionElement : SingleChildElement
{
    private OverlayHandle _handle;

    this(ContextMenuRegion widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(ContextMenuRegion) widget).child;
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
