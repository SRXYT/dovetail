/**
 * Date and time picker widgets: calendar date picker and 24-hour time picker.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.pickers;

import dgui.color : Color, Paint;
import dgui.events : Key, KeyAction, KeyEvent, PointerButton, PointerEvent;
import dgui.geometry : Constraints, Rect, Size, Vec2;
import dgui.icons : drawIcon, IconName;
import dgui.layout : LayoutNode;
import dgui.platform : CursorShape;
import dgui.render.displaylist : DisplayList;
import dgui.text : ShapedText, shapeText;
import dgui.theme : TextRole, Theme;
import dgui.ui : Element, RenderElement, UiRuntime, Widget;
import std.datetime.systime : Clock;
import std.format : format;

/// Calendar date with one-based month and day.
struct CalendarDate
{
    /// Four-digit year (for example 2026).
    int year = 2026;
    /// Month in `1 .. 12`.
    int month = 1;
    /// Day of month in `1 .. daysInMonth(year, month)`.
    int day = 1;

    /// True when month/day form a valid calendar date.
    @property bool valid() const
    {
        return month >= 1 && month <= 12 && day >= 1 && day <= daysInMonth(year, month);
    }
}

/// 24-hour clock time.
struct TimeValue
{
    /// Hour in `0 .. 23`.
    int hour = 0;
    /// Minute in `0 .. 59`.
    int minute = 0;
}

/// Number of days in `month` (1..12) of `year`.
int daysInMonth(int year, int month)
{
    switch (month)
    {
    case 1:
    case 3:
    case 5:
    case 7:
    case 8:
    case 10:
    case 12:
        return 31;
    case 4:
    case 6:
    case 9:
    case 11:
        return 30;
    case 2:
        const bool leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);
        return leap ? 29 : 28;
    default:
        return 0;
    }
}

/// Weekday index for a date: 0 = Sunday, 1 = Monday, ... 6 = Saturday.
int weekdayOf(CalendarDate date)
{
    int y = date.year;
    int m = date.month;
    if (m < 3)
    {
        m += 12;
        y -= 1;
    }
    const int k = y % 100;
    const int j = y / 100;
    const int h = (date.day + 13 * (m + 1) / 5 + k + k / 4 + j / 4 + 5 * j) % 7;
    return (h + 6) % 7;
}

/// Returns `date` shifted by `days` (may be negative).
CalendarDate addDays(CalendarDate date, int days)
{
    int y = date.year;
    int m = date.month;
    int d = date.day + days;
    while (d > daysInMonth(y, m))
    {
        d -= daysInMonth(y, m);
        m++;
        if (m > 12)
        {
            m = 1;
            y++;
        }
    }
    while (d < 1)
    {
        m--;
        if (m < 1)
        {
            m = 12;
            y--;
        }
        d += daysInMonth(y, m);
    }
    return CalendarDate(y, m, d);
}

private immutable string[12] monthNames = [
    "January", "February", "March", "April", "May", "June", "July", "August",
    "September", "October", "November", "December"
];

private immutable string[7] weekdayNames = [
    "Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"
];

/// Interactive month calendar for selecting a calendar date.
final class DatePicker : Widget
{
    /// Currently selected date.
    CalendarDate value;
    /// Called with the newly selected date.
    void delegate(CalendarDate) onChanged;
    /// Date marked as today; the default reads the system clock.
    CalendarDate today;

    /// Creates a date picker showing `value`.
    this(CalendarDate value, void delegate(CalendarDate) onChanged = null, string key = "")
    {
        assert(value.valid(), "dgui.pickers: DatePicker requires a valid date");
        super(key);
        this.value = value;
        this.onChanged = onChanged;
        const now = Clock.currTime;
        today = CalendarDate(now.year, now.month, now.day);
    }

    /// Creates the date picker element.
    override Element createElement()
    {
        return new DatePickerElement(this);
    }
}

/// Pointer position that is inside no part of a picker.
private enum Vec2 nowhere = Vec2(-1, -1);

/// Paints an icon button of a picker, tinted while `pointer` is over it.
private void paintIconZone(ref DisplayList list, Theme theme, IconName icon, Rect zone, Vec2 pointer)
{
    const bool over = zone.contains(pointer);
    if (over)
        list.fillRoundedRect(zone, theme.radiusSmall, Paint.solid(theme.colors.hoverTint));
    drawIcon(list, icon, Rect(zone.x, zone.y + (zone.height - 18) / 2, zone.width, 18),
            over ? theme.colors.onSurface : theme.colors.onSurfaceVariant);
}

private double calendarCellWidth(Rect rect)
{
    return (rect.width - 24) / 7;
}

private Rect calendarPrevRect(Rect rect)
{
    return Rect(rect.x + 12, rect.y + 10, 28, 28);
}

private Rect calendarNextRect(Rect rect)
{
    return Rect(rect.x + rect.width - 40, rect.y + 10, 28, 28);
}

private Rect calendarDayRect(Rect rect, int year, int month, int day)
{
    const int first = weekdayOf(CalendarDate(year, month, 1));
    const int index = first + day - 1;
    const int row = index / 7;
    const int col = index % 7;
    const double cellW = calendarCellWidth(rect);
    return Rect(rect.x + 12 + col * cellW, rect.y + 70 + row * 34, cellW, 30);
}

private final class DatePickerNode : LayoutNode
{
    override Size measure(Constraints constraints)
    {
        const double width = constraints.maxWidth != double.infinity
            ? (constraints.maxWidth < 300 ? constraints.maxWidth : 300) : 300;
        return constraints.constrain(Size(width, 286));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class DatePickerElement : RenderElement
{
    private int _viewYear;
    private int _viewMonth;
    private CalendarDate _lastValue;

    private Vec2 _pointer = nowhere;

    this(DatePicker widget)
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
        auto w = cast(DatePicker) widget;
        _viewYear = w.value.year;
        _viewMonth = w.value.month;
        _lastValue = w.value;
    }

    override void update(Widget newWidget)
    {
        super.update(newWidget);
        auto w = cast(DatePicker) widget;
        if (w.value != _lastValue)
        {
            _lastValue = w.value;
            _viewYear = w.value.year;
            _viewMonth = w.value.month;
        }
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new DatePickerNode();
        return _layoutNode;
    }

    private void shiftMonth(int delta)
    {
        _viewMonth += delta;
        while (_viewMonth > 12)
        {
            _viewMonth -= 12;
            _viewYear++;
        }
        while (_viewMonth < 1)
        {
            _viewMonth += 12;
            _viewYear--;
        }
        requestPump();
    }

    private void emitDate(CalendarDate date)
    {
        auto w = cast(DatePicker) widget;
        _viewYear = date.year;
        _viewMonth = date.month;
        if (w.onChanged !is null)
            w.onChanged(date);
        requestPump();
    }

    private Rect prevRect() const
    {
        return calendarPrevRect(bounds);
    }

    private Rect nextRect() const
    {
        return calendarNextRect(bounds);
    }

    private int dayAt(Vec2 point)
    {
        const int count = daysInMonth(_viewYear, _viewMonth);
        foreach (day; 1 .. count + 1)
        {
            if (calendarDayRect(bounds, _viewYear, _viewMonth, day).contains(point))
                return day;
        }
        return 0;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        if (!bounds.contains(point))
            return CursorShape.arrow;
        if (prevRect().contains(point) || nextRect().contains(point))
            return CursorShape.hand;
        const int count = daysInMonth(_viewYear, _viewMonth);
        foreach (day; 1 .. count + 1)
            if (calendarDayRect(bounds, _viewYear, _viewMonth, day).contains(point))
                return CursorShape.hand;
        return CursorShape.arrow;
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        if (prevRect().contains(ev.position))
        {
            shiftMonth(-1);
            return true;
        }
        if (nextRect().contains(ev.position))
        {
            shiftMonth(1);
            return true;
        }
        const int day = dayAt(ev.position);
        if (day > 0)
        {
            emitDate(CalendarDate(_viewYear, _viewMonth, day));
            return true;
        }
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
        auto w = cast(DatePicker) widget;
        CalendarDate next = w.value;
        switch (ev.key)
        {
        case Key.left:
            next = addDays(next, -1);
            break;
        case Key.right:
            next = addDays(next, 1);
            break;
        case Key.up:
            next = addDays(next, -7);
            break;
        case Key.down:
            next = addDays(next, 7);
            break;
        case Key.pageUp:
            _viewMonth--;
            if (_viewMonth < 1)
            {
                _viewMonth = 12;
                _viewYear--;
            }
            requestPump();
            return true;
        case Key.pageDown:
            _viewMonth++;
            if (_viewMonth > 12)
            {
                _viewMonth = 1;
                _viewYear++;
            }
            requestPump();
            return true;
        default:
            return false;
        }
        emitDate(next);
        return true;
    }

    override void onHoverChanged(bool hovered)
    {
        if (!hovered)
            _pointer = nowhere;
    }

    override bool onHoverMoved(Vec2 point)
    {
        _pointer = point;
        return true;
    }

    private void drawCentered(ref DisplayList list, Theme theme, string text,
            Rect r, TextRole role, Color color)
    {
        auto style = theme.textStyle(role);
        const shaped = shapeText(style, text, double.infinity);
        if (shaped.empty)
            return;
        list.drawText(shaped, Vec2(r.x + (r.width - shaped.width) / 2,
                r.y + (r.height - shaped.height) / 2), Paint.solid(color));
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto w = cast(DatePicker) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        list.fillRoundedRect(rect, theme.radiusLarge, Paint.solid(colors.surface));
        list.strokeRoundedRect(rect, theme.radiusLarge, Paint.solid(colors.outline), 1);
        paintFocusRing(list, theme, rect, theme.radiusLarge);
        const string header = format("%s %d", monthNames[_viewMonth - 1], _viewYear);
        drawCentered(list, theme, header, Rect(rect.x + 44, rect.y + 10,
                rect.width - 88, 28), TextRole.label, colors.onSurface);
        paintIconZone(list, theme, IconName.chevronLeft, prevRect(), _pointer);
        paintIconZone(list, theme, IconName.chevronRight, nextRect(), _pointer);
        foreach (i, name; weekdayNames)
        {
            const double cellW = calendarCellWidth(rect);
            drawCentered(list, theme, name, Rect(rect.x + 12 + i * cellW,
                    rect.y + 44, cellW, 22), TextRole.caption, colors.onSurfaceVariant);
        }
        const int count = daysInMonth(_viewYear, _viewMonth);
        foreach (day; 1 .. count + 1)
        {
            const Rect cell = calendarDayRect(rect, _viewYear, _viewMonth, day);
            const bool selected = w.value.year == _viewYear
                && w.value.month == _viewMonth && w.value.day == day;
            const mark = Rect(cell.x + 2, cell.y + 1, cell.width - 4, cell.height - 2);
            const double radius = theme.radiusSmall + 2;
            if (selected)
                list.fillRoundedRect(mark, radius, Paint.solid(colors.primary));
            else if (cell.contains(_pointer))
                list.fillRoundedRect(mark, radius, Paint.solid(colors.hoverTint));
            if (!selected && w.today == CalendarDate(_viewYear, _viewMonth, day))
                list.strokeRoundedRect(mark, radius, Paint.solid(colors.primary), 1.5);
            drawCentered(list, theme, format("%d", day), Rect(cell.x, cell.y,
                    cell.width, cell.height), TextRole.body, selected
                    ? colors.onPrimary : colors.onSurface);
        }
    }
}

/// Interactive 24-hour time picker with clickable hour/minute steppers.
final class TimePicker : Widget
{
    /// Current time value.
    TimeValue value;
    /// Called with the newly selected time.
    void delegate(TimeValue) onChanged;

    /// Creates a time picker showing `value`.
    this(TimeValue value, void delegate(TimeValue) onChanged = null, string key = "")
    {
        assert(value.hour >= 0 && value.hour <= 23,
                "dgui.pickers: TimePicker hour must be in 0..23");
        assert(value.minute >= 0 && value.minute <= 59,
                "dgui.pickers: TimePicker minute must be in 0..59");
        super(key);
        this.value = value;
        this.onChanged = onChanged;
    }

    /// Creates the time picker element.
    override Element createElement()
    {
        return new TimePickerElement(this);
    }
}

private Rect timeHourUpRect(Rect rect)
{
    return Rect(rect.x + 12, rect.y + 30, rect.width / 2 - 18, 28);
}

private Rect timeHourDownRect(Rect rect)
{
    return Rect(rect.x + 12, rect.y + 92, rect.width / 2 - 18, 28);
}

private Rect timeMinuteUpRect(Rect rect)
{
    return Rect(rect.x + rect.width / 2 + 6, rect.y + 30, rect.width / 2 - 18, 28);
}

private Rect timeMinuteDownRect(Rect rect)
{
    return Rect(rect.x + rect.width / 2 + 6, rect.y + 92, rect.width / 2 - 18, 28);
}

private final class TimePickerNode : LayoutNode
{
    override Size measure(Constraints constraints)
    {
        return constraints.constrain(Size(220, 134));
    }

    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

private final class TimePickerElement : RenderElement
{

    private Vec2 _pointer = nowhere;

    this(TimePicker widget)
    {
        super(widget);
    }

    @property override bool canFocus() const
    {
        return true;
    }

    override LayoutNode buildLayout()
    {
        _layoutNode = new TimePickerNode();
        return _layoutNode;
    }

    override CursorShape cursorAt(Vec2 point) const
    {
        if (!bounds.contains(point))
            return CursorShape.arrow;
        if (timeHourUpRect(bounds).contains(point) || timeHourDownRect(bounds)
                .contains(point) || timeMinuteUpRect(bounds).contains(point)
                || timeMinuteDownRect(bounds).contains(point))
            return CursorShape.hand;
        return CursorShape.arrow;
    }

    private void emitTime(TimeValue time)
    {
        auto w = cast(TimePicker) widget;
        if (w.onChanged !is null)
            w.onChanged(time);
        requestPump();
    }

    private void adjustHour(int delta)
    {
        auto w = cast(TimePicker) widget;
        emitTime(TimeValue((w.value.hour + delta + 24) % 24, w.value.minute));
    }

    private void adjustMinute(int delta)
    {
        auto w = cast(TimePicker) widget;
        emitTime(TimeValue(w.value.hour, (w.value.minute + delta + 60) % 60));
    }

    override bool onPointerDown(PointerEvent ev)
    {
        if (!bounds.contains(ev.position) || ev.button != PointerButton.left)
            return false;
        if (timeHourUpRect(bounds).contains(ev.position))
            adjustHour(1);
        else if (timeHourDownRect(bounds).contains(ev.position))
            adjustHour(-1);
        else if (timeMinuteUpRect(bounds).contains(ev.position))
            adjustMinute(1);
        else if (timeMinuteDownRect(bounds).contains(ev.position))
            adjustMinute(-1);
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
        switch (ev.key)
        {
        case Key.up:
            adjustHour(1);
            return true;
        case Key.down:
            adjustHour(-1);
            return true;
        case Key.right:
            adjustMinute(1);
            return true;
        case Key.left:
            adjustMinute(-1);
            return true;
        default:
            return false;
        }
    }

    override void onHoverChanged(bool hovered)
    {
        if (!hovered)
            _pointer = nowhere;
    }

    override bool onHoverMoved(Vec2 point)
    {
        _pointer = point;
        return true;
    }

    private void drawCentered(ref DisplayList list, Theme theme, string text,
            Rect r, TextRole role, Color color)
    {
        auto style = theme.textStyle(role);
        const shaped = shapeText(style, text, double.infinity);
        if (shaped.empty)
            return;
        list.drawText(shaped, Vec2(r.x + (r.width - shaped.width) / 2,
                r.y + (r.height - shaped.height) / 2), Paint.solid(color));
    }

    override void paint(ref DisplayList list, Theme theme)
    {
        auto w = cast(TimePicker) widget;
        const colors = theme.colors;
        const Rect rect = bounds;
        list.fillRoundedRect(rect, theme.radiusLarge, Paint.solid(colors.surface));
        list.strokeRoundedRect(rect, theme.radiusLarge, Paint.solid(colors.outline), 1);
        paintFocusRing(list, theme, rect, theme.radiusLarge);
        const double half = rect.width / 2;
        drawCentered(list, theme, "Hour", Rect(rect.x + 12, rect.y + 10,
                half - 18, 18), TextRole.caption, colors.onSurfaceVariant);
        drawCentered(list, theme, "Minute", Rect(rect.x + half + 6, rect.y + 10,
                half - 18, 18), TextRole.caption, colors.onSurfaceVariant);
        paintIconZone(list, theme, IconName.chevronUp, timeHourUpRect(rect), _pointer);
        paintIconZone(list, theme, IconName.chevronDown, timeHourDownRect(rect), _pointer);
        paintIconZone(list, theme, IconName.chevronUp, timeMinuteUpRect(rect), _pointer);
        paintIconZone(list, theme, IconName.chevronDown, timeMinuteDownRect(rect), _pointer);
        drawCentered(list, theme, format("%02d", w.value.hour),
                Rect(rect.x + 12, rect.y + 54, half - 18, 42), TextRole.title, colors.onSurface);
        drawCentered(list, theme, format("%02d", w.value.minute),
                Rect(rect.x + half + 6, rect.y + 54, half - 18, 42),
                TextRole.title, colors.onSurface);
    }
}
