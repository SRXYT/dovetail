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
module dovetail.titlebar;

import dovetail.color : Color, Paint;
import dovetail.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dovetail.geometry : Insets, Mat2D, Rect;
import dovetail.layout : LayoutNode;
import dovetail.platform : TitleBarStyle;
import dovetail.render.displaylist : DisplayList;
import dovetail.theme : Theme;
import dovetail.ui : BuildContext, Component, Element, RenderElement,
    SemanticRole, SingleChildElement, Widget;
import dovetail.widgets : CrossAxisAlignment, MainAxisAlignment, MainAxisSize, Row, SizedBox;
import std.math : PI;

import layout = dovetail.layout;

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
        assert(child !is null, "dovetail.titlebar: TitleBar requires a child");
        assert(height >= 0, "dovetail.titlebar: TitleBar.height must be non-negative");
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

private final class TitleBarElement : SingleChildElement
{
    this(TitleBar widget)
    {
        super(widget);
    }

    private TitleBar bar()
    {
        return cast(TitleBar) widget;
    }

    override protected Widget childWidget()
    {
        return bar.child;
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
            list.fillRoundedRect(rect, theme.radiusSmall, Paint.solid(colors.error));
        else
            paintHover(list, theme, rect, theme.radiusSmall);
        paintFocusRing(list, theme, Rect(rect.x + 3, rect.y + 3, rect.width - 6,
                rect.height - 6), theme.radiusSmall - 3 > 0 ? theme.radiusSmall - 3 : 0);

        auto glyph = Paint.solid(danger ? colors.onError : colors.onSurface);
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
