/**
 * Custom window title bars.
 *
 * Open the window with `WindowSpec.titleBar` set to `TitleBarStyle.overlay`
 * (content under the native buttons) or `TitleBarStyle.none` (borderless) and
 * put a {@link TitleBar} at the top-left of the window:
 *
 * ---
 * new Column([
 *     new TitleBar(new Row([
 *         new Expanded(new Label("My app")), new WindowControls(),
 *     ])),
 *     new Expanded(content),
 * ])
 * ---
 *
 * The same tree works with every style: the bar leaves room for native
 * buttons only when they are there, and {@link WindowControls} is empty unless
 * the window has none.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.titlebar;

import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dgui.geometry : Insets, Mat2D, Rect;
import dgui.layout : LayoutNode;
import dgui.platform : TitleBarStyle;
import dgui.render.displaylist : DisplayList;
import dgui.theme : Theme;
import dgui.ui : BuildContext, Component, Element, RenderElement, SemanticRole, UiRuntime, Widget;
import dgui.widgets : CrossAxisAlignment, MainAxisAlignment, MainAxisSize, Row, SizedBox;
import std.math : PI;

import layout = dgui.layout;

/// Height used when the platform reports no native title bar.
private enum double defaultTitleBarHeight = 32;

/**
 * Title bar area that moves the window when its background is dragged and
 * maximizes or restores it on a double press.
 *
 * Interactive widgets inside keep working: only presses that hit nothing
 * focusable or clickable drag the window. The bar fills the available width.
 */
final class TitleBar : Widget
{
    /// Bar content, vertically centered.
    Widget child;
    /// Height in logical pixels; 0 uses the native height, or 32.
    double height;
    /// Space around the content, in addition to the native buttons.
    Insets padding;
    /// Background color; transparent by default.
    Color background;

    /// Creates a title bar around `child`.
    this(Widget child, double height = 0, Insets padding = Insets(8, 0, 8, 0),
            Color background = Color(0, 0, 0, 0), string key = "")
    {
        assert(child !is null, "dgui.titlebar: TitleBar requires a child");
        assert(height >= 0, "dgui.titlebar: TitleBar.height must be non-negative");
        super(key);
        this.child = child;
        this.height = height;
        this.padding = padding;
        this.background = background;
    }

    /// Creates the title bar element.
    override Element createElement()
    {
        return new TitleBarElement(this);
    }
}

private final class TitleBarElement : RenderElement
{
    private Element _child;

    this(TitleBar widget)
    {
        super(widget);
    }

    private TitleBar bar()
    {
        return cast(TitleBar) widget;
    }

    override void mount(UiRuntime runtime, Element parent)
    {
        super.mount(runtime, parent);
        _child = runtime.mountChild(bar.child, this);
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        _child = runtime.reconcileChild(_child, bar.child, this);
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

    @property override bool isWindowDragArea() const
    {
        return true;
    }

    override LayoutNode buildLayout()
    {
        // Read on every layout: the native buttons disappear in fullscreen.
        const metrics = runtime.titleBarMetrics();
        const w = bar;
        double height = w.height;
        if (height == 0)
            height = metrics.height > 0 ? metrics.height : defaultTitleBarHeight;
        Insets insets = w.padding;
        insets.left += metrics.leadingInset;
        auto node = _child !is null ? _child.buildLayout() : null;
        if (node is null)
            node = new layout.SizedBox(0, 0);
        _layoutNode = new layout.SizedBox(new layout.Padding(new layout.Align(node,
                layout.Alignment.centerLeft), insets), 0, height);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const color = bar.background;
        if (color.a > 0)
            list.fillRect(bounds, Paint.solid(color));
        if (_child !is null)
            _child.paint(list, theme);
    }
}

/**
 * Minimize, maximize and close buttons for windows without native ones.
 *
 * Empty unless the window style is `TitleBarStyle.none`. Closing goes through
 * `UiRuntime.requestClose`, so `onCloseRequest` can still refuse it.
 */
final class WindowControls : Component
{
    /// Creates window buttons with an optional reconciliation `key`.
    this(string key = "")
    {
        super(key);
    }

    /// Builds the button row, or nothing when native buttons exist.
    override Widget build(BuildContext context)
    {
        if (context.runtime.titleBarStyle() != TitleBarStyle.none)
            return new SizedBox(0, 0);
        return new Row([
            new WindowButton(WindowAction.minimize),
            new WindowButton(WindowAction.maximize),
            new WindowButton(WindowAction.close),
        ], 2, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min);
    }
}

private enum WindowAction
{
    minimize,
    maximize,
    close,
}

private final class WindowButton : Widget
{
    WindowAction action;

    this(WindowAction action)
    {
        super("");
        this.action = action;
    }

    override Element createElement()
    {
        return new WindowButtonElement(this);
    }
}

private final class WindowButtonElement : RenderElement
{
    private bool _pressed;
    private bool _focused;

    this(WindowButton widget)
    {
        super(widget);
    }

    private WindowAction action() const
    {
        return (cast(const WindowButton) widget).action;
    }

    @property override bool canFocus() const
    {
        return true;
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.button;
    }

    @property override string semanticLabel() const
    {
        final switch (action)
        {
        case WindowAction.minimize:
            return "Minimize window";
        case WindowAction.maximize:
            return runtime !is null
                && runtime.windowMaximized() ? "Restore window" : "Maximize window";
        case WindowAction.close:
            return "Close window";
        }
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new layout.SizedBox(34, 26);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const colors = theme.colors;
        const rect = bounds;
        const bool danger = action == WindowAction.close && (hovered || _pressed);
        if (danger)
            list.fillRoundedRect(rect, 6, Paint.solid(colors.error));
        else if (hovered || _pressed)
            list.fillRoundedRect(rect, 6, Paint.solid(colors.surfaceVariant));
        if (_focused)
            list.strokeRoundedRect(rect, 6, Paint.solid(colors.primary), 2);

        auto glyph = Paint.solid(danger ? colors.onPrimary : colors.onSurface);
        const double cx = rect.x + rect.width / 2;
        const double cy = rect.y + rect.height / 2;
        final switch (action)
        {
        case WindowAction.minimize:
            list.fillRect(Rect(cx - 5, cy - 0.75, 10, 1.5), glyph);
            break;
        case WindowAction.maximize:
            if (runtime.windowMaximized())
            {
                // Two overlapping windows; only the visible part of the back one.
                list.strokeRoundedRect(Rect(cx - 5, cy - 2.5, 7.5, 7.5), 1.5, glyph, 1.5);
                list.fillRect(Rect(cx - 2, cy - 5.75, 7.75, 1.5), glyph);
                list.fillRect(Rect(cx + 4.25, cy - 5.75, 1.5, 7.75), glyph);
            }
            else
                list.strokeRoundedRect(Rect(cx - 4.5, cy - 4.5, 9, 9), 2, glyph, 1.5);
            break;
        case WindowAction.close:
            foreach (angle; [PI / 4, -PI / 4])
            {
                list.pushTransform(Mat2D.translation(cx, cy) * Mat2D.rotation(angle));
                list.fillRect(Rect(-6, -0.75, 12, 1.5), glyph);
                list.popTransform();
            }
            break;
        }
    }

    private void activate()
    {
        final switch (action)
        {
        case WindowAction.minimize:
            runtime.minimizeWindow();
            break;
        case WindowAction.maximize:
            runtime.toggleMaximizeWindow();
            break;
        case WindowAction.close:
            runtime.requestClose();
            break;
        }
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

    override bool onPointerDown(PointerEvent ev)
    {
        if (ev.button != PointerButton.left)
            return false;
        _pressed = true;
        return true;
    }

    override bool onPointerUp(PointerEvent ev)
    {
        _pressed = false;
        if (bounds.contains(ev.position))
            activate();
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
        if (ev.action != KeyAction.press || (ev.key != Key.enter && ev.key != Key.space))
            return false;
        activate();
        return true;
    }
}
