/**
 * Built-in line icons drawn as vector strokes, so they stay sharp at any size.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.icons;

import dovetail.color : Color, Paint;
import dovetail.geometry : Rect, Vec2;
import dovetail.render.displaylist : DisplayList;

/// Built-in icons for `drawIcon` and widgets that take an icon.
enum IconName
{
    /// No icon.
    none,
    /// Close / dismiss cross.
    close,
    /// Check mark.
    check,
    /// Plus sign.
    add,
    /// Minus sign.
    remove,
    /// Three-line menu.
    menu,
    /// Magnifier.
    search,
    /// Downward chevron.
    chevronDown,
    /// Upward chevron.
    chevronUp,
    /// Leftward chevron.
    chevronLeft,
    /// Rightward chevron.
    chevronRight,
    /// Information circle.
    info,
    /// Warning triangle.
    warning,
    /// Circle with a cross.
    error,
    /// Circle with a check mark.
    success,
    /// Folder.
    folder,
    /// Document.
    file,
    /// Open eye.
    eye,
    /// Crossed-out eye.
    eyeOff,
    /// Person.
    user,
    /// House.
    home,
    /// Envelope.
    mail,
    /// Padlock.
    lock,
    /// Clock face.
    clock,
    /// Calendar page.
    calendar,
    /// Waste bin.
    trash,
    /// Pencil.
    edit,
    /// Two overlapping pages.
    copy,
    /// Arrow into a tray.
    download,
    /// Adjustment sliders.
    settings,
    /// Three dots.
    more,
}

/// Draws `icon` centered in `rect`. Use an opaque color; strokes overlap.
void drawIcon(ref DisplayList list, IconName icon, Rect rect, Color color)
{
    if (icon == IconName.none)
        return;
    const double side = rect.width < rect.height ? rect.width : rect.height;
    if (!(side > 0))
        return;
    // Shapes are designed on a 24 by 24 grid.
    const double unit = side / 24;
    const double left = rect.x + (rect.width - side) / 2;
    const double top = rect.y + (rect.height - side) / 2;
    const double width = 2 * unit;

    void line(const double[] coordinates, bool closed = false)
    {
        Vec2[] points;
        for (size_t i = 0; i + 1 < coordinates.length; i += 2)
            points ~= Vec2(left + coordinates[i] * unit, top + coordinates[i + 1] * unit);
        list.strokePath(points, width, Paint.solid(color), closed);
    }

    void box(double x, double y, double w, double h, double radius)
    {
        list.strokeRoundedRect(Rect(left + x * unit, top + y * unit, w * unit,
                h * unit), radius * unit, Paint.solid(color), width);
    }

    void circle(double cx, double cy, double radius)
    {
        box(cx - radius, cy - radius, 2 * radius, 2 * radius, radius);
    }

    void dot(double cx, double cy, double radius = 1.25)
    {
        list.fillRoundedRect(Rect(left + (cx - radius) * unit,
                top + (cy - radius) * unit, 2 * radius * unit, 2 * radius * unit),
                radius * unit, Paint.solid(color));
    }

    final switch (icon)
    {
    case IconName.none:
        break;
    case IconName.close:
        line([6, 6, 18, 18]);
        line([18, 6, 6, 18]);
        break;
    case IconName.check:
        line([5, 12.5, 10, 17.5, 19, 7]);
        break;
    case IconName.add:
        line([12, 5, 12, 19]);
        line([5, 12, 19, 12]);
        break;
    case IconName.remove:
        line([5, 12, 19, 12]);
        break;
    case IconName.menu:
        line([4, 6, 20, 6]);
        line([4, 12, 20, 12]);
        line([4, 18, 20, 18]);
        break;
    case IconName.search:
        circle(11, 11, 6.5);
        line([16, 16, 20.5, 20.5]);
        break;
    case IconName.chevronDown:
        line([6, 9, 12, 15, 18, 9]);
        break;
    case IconName.chevronUp:
        line([6, 15, 12, 9, 18, 15]);
        break;
    case IconName.chevronLeft:
        line([15, 6, 9, 12, 15, 18]);
        break;
    case IconName.chevronRight:
        line([9, 6, 15, 12, 9, 18]);
        break;
    case IconName.info:
        circle(12, 12, 9);
        line([12, 11.5, 12, 16]);
        dot(12, 8);
        break;
    case IconName.warning:
        line([12, 4, 21.5, 20, 2.5, 20], true);
        line([12, 10, 12, 14]);
        dot(12, 17);
        break;
    case IconName.error:
        circle(12, 12, 9);
        line([9, 9, 15, 15]);
        line([15, 9, 9, 15]);
        break;
    case IconName.success:
        circle(12, 12, 9);
        line([8, 12.5, 11, 15.5, 16, 9.5]);
        break;
    case IconName.folder:
        line([3, 19, 3, 5, 9, 5, 11.5, 8, 21, 8, 21, 19], true);
        break;
    case IconName.file:
        line([14, 3, 6, 3, 6, 21, 18, 21, 18, 7], true);
        line([14, 3, 14, 7, 18, 7]);
        break;
    case IconName.eye:
    case IconName.eyeOff:
        line([
            2, 12, 5, 8.2, 8.5, 6, 12, 5.3, 15.5, 6, 19, 8.2, 22, 12, 19,
            15.8, 15.5, 18, 12, 18.7, 8.5, 18, 5, 15.8
        ], true);
        circle(12, 12, 3);
        if (icon == IconName.eyeOff)
            line([4, 20, 20, 4]);
        break;
    case IconName.user:
        circle(12, 8, 4);
        line([4.5, 20.5, 5.5, 17, 8.5, 15, 15.5, 15, 18.5, 17, 19.5, 20.5]);
        break;
    case IconName.home:
        line([3, 11, 12, 3.5, 21, 11]);
        line([5.5, 9.5, 5.5, 20, 18.5, 20, 18.5, 9.5]);
        break;
    case IconName.mail:
        box(3, 5, 18, 14, 2);
        line([4, 7, 12, 13, 20, 7]);
        break;
    case IconName.lock:
        box(5, 11, 14, 10, 2);
        line([8, 11, 8, 7, 9.5, 4.2, 12, 3.2, 14.5, 4.2, 16, 7, 16, 11]);
        break;
    case IconName.clock:
        circle(12, 12, 9);
        line([12, 7, 12, 12, 15.5, 14]);
        break;
    case IconName.calendar:
        box(4, 5, 16, 16, 2);
        line([4, 10, 20, 10]);
        line([8, 3, 8, 6]);
        line([16, 3, 16, 6]);
        break;
    case IconName.trash:
        line([4, 7, 20, 7]);
        line([6, 7, 7, 21, 17, 21, 18, 7]);
        line([9, 7, 9, 3.5, 15, 3.5, 15, 7]);
        break;
    case IconName.edit:
        line([4, 20, 4.8, 15.8, 16, 4.6, 19.4, 8, 8.2, 19.2], true);
        break;
    case IconName.copy:
        box(9, 9, 12, 12, 2);
        line([5.5, 15, 3, 15, 3, 3, 15, 3, 15, 5.5]);
        break;
    case IconName.download:
        line([12, 3.5, 12, 15]);
        line([7, 10.5, 12, 15.5, 17, 10.5]);
        line([4, 16, 4, 20.5, 20, 20.5, 20, 16]);
        break;
    case IconName.settings:
        line([4, 7, 11, 7]);
        line([17, 7, 20, 7]);
        circle(14, 7, 2.5);
        line([4, 17, 7, 17]);
        line([13, 17, 20, 17]);
        circle(10, 17, 2.5);
        break;
    case IconName.more:
        dot(5, 12, 1.75);
        dot(12, 12, 1.75);
        dot(19, 12, 1.75);
        break;
    }
}

/// Draws a loading arc in `rect`, rotated by `turns` full turns.
void drawSpinner(ref DisplayList list, Rect rect, Color color, double turns)
{
    import std.math : cos, PI, sin;

    const double side = rect.width < rect.height ? rect.width : rect.height;
    if (!(side > 0))
        return;
    const double width = side / 9;
    const double radius = (side - width) / 2;
    Vec2[] points;
    foreach (i; 0 .. 25)
    {
        const double angle = 2 * PI * (turns + 0.72 * i / 24);
        points ~= Vec2(rect.x + rect.width / 2 + radius * cos(angle),
                rect.y + rect.height / 2 + radius * sin(angle));
    }
    list.strokePath(points, width, Paint.solid(color));
}

unittest
{
    DisplayList list;
    drawSpinner(list, Rect(0, 0, 0, 0), Color.white, 0);
    assert(list.empty);
    drawSpinner(list, Rect(0, 0, 18, 18), Color.white, 0);
    assert(list.commands[0].transform.tx == 17, "no rotation starts at the right");
}

unittest
{
    import std.traits : EnumMembers;

    foreach (icon; EnumMembers!IconName)
    {
        DisplayList list;
        drawIcon(list, icon, Rect(10, 10, 48, 24), Color.white);
        assert(list.empty == (icon == IconName.none));
        list.clear();
        drawIcon(list, icon, Rect(0, 0, 0, 24), Color.white);
        assert(list.empty, "nothing is drawn without space");
    }
    // Centered in a wide rectangle: the minus sign spans the middle.
    DisplayList list;
    drawIcon(list, IconName.remove, Rect(0, 0, 48, 24), Color.white);
    assert(list.commands[0].transform.tx == 17 && list.commands[0].transform.ty == 12);
}
