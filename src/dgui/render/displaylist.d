/**
 * Device-independent display list: the drawing instructions produced by the
 * UI runtime and executed by a {@link dgui.render.renderer.Renderer}.
 *
 * Coordinates are logical pixels; the renderer maps them to physical pixels
 * using the frame's device pixel ratio. Commands are plain value types with
 * no GC references so backends can consume them cheaply.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.render.displaylist;

import dgui.color : Paint;
import dgui.geometry : Rect;

@safe:

/// Kinds of commands stored in a {@link DisplayList}.
enum CommandKind
{
    /// Fill an axis-aligned rectangle.
    fillRect,
    /// Stroke the outline of an axis-aligned rectangle.
    strokeRect,
    /// Fill a rectangle with rounded corners.
    fillRoundedRect,
    /// Stroke the outline of a rectangle with rounded corners.
    strokeRoundedRect,
    /// Intersect the current clip region with a rectangle.
    pushClipRect,
    /// Restore the clip region saved by the matching `pushClipRect`.
    popClip,
    /// Draw a backend-owned image into a destination rectangle.
    drawImage,
}

/**
 * One recorded drawing instruction.
 *
 * Which fields are meaningful depends on `kind`:
 *
 * | Kind                 | Fields used                          |
 * | -------------------- | ------------------------------------ |
 * | `fillRect`           | `rect`, `paint`                      |
 * | `strokeRect`         | `rect`, `paint`, `lineWidth`         |
 * | `fillRoundedRect`    | `rect`, `radius`, `paint`            |
 * | `strokeRoundedRect`  | `rect`, `radius`, `paint`, `lineWidth` |
 * | `pushClipRect`       | `rect`                               |
 * | `popClip`            | none                                 |
 * | `drawImage`          | `imageId`, `srcRect`, `rect`         |
 */
struct Command
{
    /// Which instruction this command represents.
    CommandKind kind;
    /// Target rectangle in logical pixels.
    Rect rect;
    /// Source rectangle in image pixels for `drawImage`.
    Rect srcRect;
    /// Corner radius in logical pixels for rounded-rectangle commands.
    double radius;
    /// Stroke width in logical pixels for stroke commands.
    double lineWidth;
    /// Fill or stroke paint for drawing commands.
    Paint paint;
    /// Opaque backend image handle for `drawImage`.
    uint imageId;
}

/**
 * A growable sequence of drawing commands.
 *
 * `DisplayList` is a value type whose instances share their backing buffer
 * when copied; treat copies as read-only views of the same recording. Use
 * {@link clear} to record a new frame into the same buffer.
 */
struct DisplayList
{
    private Command[] _commands;

    /// Recorded commands in playback order.
    @property const(Command)[] commands() const
    {
        return _commands;
    }

    /// Number of recorded commands.
    @property size_t length() const
    {
        return _commands.length;
    }

    /// True when no commands have been recorded.
    @property bool empty() const
    {
        return _commands.length == 0;
    }

    /// Removes all commands while keeping the allocated buffer for reuse.
    void clear()
    {
        _commands.length = 0;
    }

    /// Preallocates capacity for at least `commandCount` commands.
    void reserve(size_t commandCount)
    {
        _commands.reserve(commandCount);
    }

    /// Appends a solid-filled rectangle.
    void fillRect(Rect rect, Paint paint)
    {
        _commands ~= Command(CommandKind.fillRect, rect, Rect.init, 0, 0, paint, 0);
    }

    /// Appends a stroked rectangle outline with `lineWidth` in logical pixels.
    void strokeRect(Rect rect, Paint paint, double lineWidth = 1.0)
    {
        assert(lineWidth > 0, "dgui.render.displaylist: lineWidth must be positive");
        _commands ~= Command(CommandKind.strokeRect, rect, Rect.init, 0, lineWidth, paint, 0);
    }

    /// Appends a solid-filled rounded rectangle.
    void fillRoundedRect(Rect rect, double radius, Paint paint)
    {
        assert(radius >= 0, "dgui.render.displaylist: radius must be non-negative");
        _commands ~= Command(CommandKind.fillRoundedRect, rect, Rect.init, radius, 0, paint, 0);
    }

    /// Appends a stroked rounded-rectangle outline.
    void strokeRoundedRect(Rect rect, double radius, Paint paint, double lineWidth = 1.0)
    {
        assert(radius >= 0, "dgui.render.displaylist: radius must be non-negative");
        assert(lineWidth > 0, "dgui.render.displaylist: lineWidth must be positive");
        _commands ~= Command(CommandKind.strokeRoundedRect, rect, Rect.init,
                radius, lineWidth, paint, 0);
    }

    /// Intersects the current clip region with `rect`.
    void pushClipRect(Rect rect)
    {
        _commands ~= Command(CommandKind.pushClipRect, rect, Rect.init, 0, 0, Paint.init, 0);
    }

    /// Restores the clip region saved by the matching `pushClipRect`.
    void popClip()
    {
        _commands ~= Command(CommandKind.popClip, Rect.init, Rect.init, 0, 0, Paint.init, 0);
    }

    /// Draws a backend image (`imageId`) from `srcRect` (image pixels) into
    /// `dstRect` (logical pixels).
    void drawImage(uint imageId, Rect srcRect, Rect dstRect)
    {
        _commands ~= Command(CommandKind.drawImage, dstRect, srcRect, 0, 0, Paint.init, imageId);
    }
}

unittest
{
    import dgui.color : Color;

    DisplayList list;
    assert(list.empty);
    assert(list.length == 0);
    assert(list.commands.length == 0);

    const red = Paint.solid(Color.red);
    const blue = Paint.solid(Color.blue);

    list.fillRect(Rect(1, 2, 30, 40), red);
    list.strokeRect(Rect(5, 6, 70, 80), blue, 2.5);
    list.fillRoundedRect(Rect(10, 20, 100, 200), 8, red);
    list.strokeRoundedRect(Rect(15, 25, 110, 210), 12, blue);
    list.pushClipRect(Rect(0, 0, 640, 480));
    list.drawImage(7, Rect(0, 0, 64, 64), Rect(20, 20, 32, 32));
    list.popClip();

    assert(!list.empty);
    assert(list.length == 7);

    const c = list.commands;
    assert(c[0].kind == CommandKind.fillRect);
    assert(c[0].rect == Rect(1, 2, 30, 40));
    assert(c[0].paint == red);
    assert(c[0].radius == 0 && c[0].lineWidth == 0 && c[0].imageId == 0);

    assert(c[1].kind == CommandKind.strokeRect);
    assert(c[1].rect == Rect(5, 6, 70, 80));
    assert(c[1].paint == blue);
    assert(c[1].lineWidth == 2.5);

    assert(c[2].kind == CommandKind.fillRoundedRect);
    assert(c[2].rect == Rect(10, 20, 100, 200));
    assert(c[2].radius == 8);
    assert(c[2].paint == red);

    assert(c[3].kind == CommandKind.strokeRoundedRect);
    assert(c[3].radius == 12);
    assert(c[3].paint == blue);
    assert(c[3].lineWidth == 1.0, "stroke commands default to a 1px line");

    assert(c[4].kind == CommandKind.pushClipRect);
    assert(c[4].rect == Rect(0, 0, 640, 480));

    assert(c[5].kind == CommandKind.drawImage);
    assert(c[5].imageId == 7);
    assert(c[5].srcRect == Rect(0, 0, 64, 64));
    assert(c[5].rect == Rect(20, 20, 32, 32));

    assert(c[6].kind == CommandKind.popClip);

    // clear() empties without breaking reuse.
    list.clear();
    assert(list.empty);
    list.reserve(16);
    list.fillRect(Rect(0, 0, 1, 1), red);
    assert(list.length == 1);
    assert(list.commands[0].paint == red);
}
