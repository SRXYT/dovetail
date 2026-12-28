/**
 * Widgets for content that is loading or missing: spinner, skeleton and empty
 * state.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.feedback;

import dovetail.color : Color, Paint;
import dovetail.controls : Icon;
import dovetail.geometry : Rect;
import dovetail.icons : drawSpinner, IconName;
import layout = dovetail.layout;
import dovetail.layout : CrossAxisAlignment, LayoutNode, MainAxisAlignment, MainAxisSize;
import dovetail.render.displaylist : DisplayList;
import dovetail.text : FontWeight;
import dovetail.theme : TextRole, Theme;
import dovetail.ui : BuildContext, Component, Element, RenderElement, SemanticRole, Widget;
import dovetail.widgets : Column, Label, SizedBox;
import std.math : cos, PI;

/// Rotating arc for work of unknown length.
final class Spinner : Widget
{
    /// Width and height in logical pixels.
    double size;
    /// Arc color; transparent uses `ColorScheme.primary`.
    Color color;

    /// Creates a spinner.
    this(double size = 24, Color color = Color.transparent, string key = "")
    {
        assert(size > 0, "dovetail.feedback: Spinner.size must be positive");
        super(key);
        this.size = size;
        this.color = color;
    }

    /// Creates the spinner element.
    override Element createElement()
    {
        return new SpinnerElement(this);
    }
}

private final class SpinnerElement : RenderElement
{
    this(Spinner widget)
    {
        super(widget);
    }

    @property override SemanticRole semanticRole() const
    {
        return SemanticRole.progress;
    }

    @property override string semanticLabel() const
    {
        return "Loading";
    }

    override LayoutNode buildLayout()
    {
        const double size = (cast(Spinner) widget).size;
        _layoutNode = new layout.SizedBox(size, size);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Spinner) widget;
        drawSpinner(list, bounds, w.color.a > 0 ? w.color : theme.colors.primary, runtime.clock);
        runtime.requestFrameAt(runtime.clock);
    }
}

/// Softly pulsing block that stands in for content while it loads.
final class Skeleton : Widget
{
    /// Width in logical pixels.
    double width;
    /// Height in logical pixels.
    double height;
    /// Corner radius; a negative value uses `Theme.radiusSmall`.
    double radius;

    /// Creates a placeholder block, by default as tall as a line of text.
    this(double width, double height = 14, double radius = -1, string key = "")
    {
        assert(width > 0 && height > 0, "dovetail.feedback: Skeleton size must be positive");
        super(key);
        this.width = width;
        this.height = height;
        this.radius = radius;
    }

    /// Creates the skeleton element.
    override Element createElement()
    {
        return new SkeletonElement(this);
    }
}

private final class SkeletonElement : RenderElement
{
    this(Skeleton widget)
    {
        super(widget);
    }

    override LayoutNode buildLayout()
    {
        const w = cast(Skeleton) widget;
        _layoutNode = new layout.SizedBox(w.width, w.height);
        return _layoutNode;
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        const w = cast(Skeleton) widget;
        // Pulses between 6% and 16% every 1.6 seconds.
        double strength = 0.16;
        if (!runtime.reducedMotion)
        {
            strength -= 0.05 * (1 - cos(2 * PI * runtime.clock / 1.6));
            runtime.requestFrameAt(runtime.clock);
        }
        const Rect rect = bounds;
        double radius = w.radius >= 0 ? w.radius : theme.radiusSmall;
        if (radius > rect.height / 2)
            radius = rect.height / 2;
        list.fillRoundedRect(rect, radius,
                Paint.solid(theme.colors.onSurface.withAlpha(strength)));
    }
}

/// Centered icon, title, message and action for a view without content.
final class EmptyState : Component
{
    /// Icon above the title.
    IconName icon;
    /// Short statement such as "No projects yet".
    string title;
    /// Optional explanation or next step.
    string message;
    /// Optional widget below the text, typically a button.
    Widget action;

    /// Creates an empty state.
    this(IconName icon, string title, string message = "", Widget action = null, string key = "")
    {
        super(key);
        this.icon = icon;
        this.title = title;
        this.message = message;
        this.action = action;
    }

    override Widget build(BuildContext context)
    {
        const colors = context.theme.colors;
        Widget[] items;
        if (icon != IconName.none)
        {
            items ~= new Icon(icon, 40, colors.onSurfaceVariant);
            items ~= new SizedBox(0, 14);
        }
        auto heading = new Label(title, TextRole.body, colors.onSurface);
        heading.weight = FontWeight.bold;
        items ~= heading;
        if (message.length > 0)
        {
            items ~= new SizedBox(0, 6);
            items ~= new Label(message, TextRole.label, colors.onSurfaceVariant);
        }
        if (action !is null)
        {
            items ~= new SizedBox(0, 18);
            items ~= action;
        }
        return new Column(items, 0, MainAxisAlignment.center,
                CrossAxisAlignment.center, MainAxisSize.min);
    }
}
