/**
 * Device-independent display list: the drawing instructions produced by the
 * UI runtime and executed by a {@link dovetail.render.renderer.Renderer}.
 *
 * Coordinates are logical pixels; the renderer maps them to physical pixels
 * using the frame's device pixel ratio. Commands are value types; commands
 * that draw text or gradients reference immutable-by-convention GC data
 * (shaped glyph runs, gradient stops) owned by the caller.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.render.displaylist;

import dovetail.color : Color, GradientStop, Paint;
import dovetail.geometry : Mat2D, Rect, Vec2;
import dovetail.text : ShapedText;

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
    /// Restore the clip/transform state saved by the matching push command.
    popClip,
    /// Push a saved state and apply an affine transform.
    pushTransform,
    /// Restore the state saved by the matching `pushTransform`.
    popTransform,
    /// Draw a backend-owned image into a destination rectangle.
    drawImage,
    /// Draw a shaped glyph run with its baseline positions already applied.
    drawText,
}

/**
 * One recorded drawing instruction.
 *
 * Which fields are meaningful depends on `kind`:
 *
 * | Kind                | Fields used                            |
 * | ------------------- | -------------------------------------- |
 * | `fillRect`          | `rect`, `paint`                        |
 * | `strokeRect`        | `rect`, `paint`, `lineWidth`           |
 * | `fillRoundedRect`   | `rect`, `radius`, `paint`              |
 * | `strokeRoundedRect` | `rect`, `radius`, `paint`, `lineWidth` |
 * | `pushClipRect`      | `rect`                                 |
 * | `popClip`           | none                                   |
 * | `pushTransform`     | `transform`                            |
 * | `popTransform`      | none                                   |
 * | `drawImage`         | `imageId`, `srcRect`, `rect`           |
 * | `drawText`          | `text`, `origin`, `paint`              |
 *
 * Clip and transform pushes must be properly nested (a pop restores the most
 * recent push of either kind) and balanced within one `Renderer.draw` call.
 * Paint may be a solid color or a linear gradient; text uses the paint's
 * solid `color` (gradient text paints are treated as solid in M4).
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
    double radius = 0;
    /// Stroke width in logical pixels for stroke commands.
    double lineWidth = 0;
    /// Fill or stroke paint for drawing commands.
    Paint paint;
    /// Opaque backend image handle for `drawImage`.
    uint imageId;
    /// Affine transform for `pushTransform`.
    Mat2D transform;
    /// Text origin (top-left of the text box) in logical pixels for `drawText`.
    Vec2 origin;
    /// Shaped glyph run for `drawText`.
    ShapedText text;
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
    // Combined opacity of each open `pushOpacity`; the last one applies.
    private double[] _opacities;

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
        _opacities = null;
    }

    /**
     * Multiplies the opacity of everything recorded until the matching
     * `popOpacity`. Applied per command, so overlapping translucent shapes
     * show through each other instead of fading as one group.
     */
    void pushOpacity(double opacity)
    {
        assert(opacity >= 0 && opacity <= 1,
                "dovetail.render.displaylist: opacity must be in [0, 1]");
        _opacities ~= opacity * currentOpacity;
    }

    /// Ends the innermost `pushOpacity`.
    void popOpacity()
    {
        assert(_opacities.length > 0, "dovetail.render.displaylist: unbalanced popOpacity");
        _opacities = _opacities[0 .. $ - 1];
    }

    private double currentOpacity() const
    {
        return _opacities.length > 0 ? _opacities[$ - 1] : 1;
    }

    /// Appends `command` with the current opacity applied to its paint.
    private void record(Command command)
    {
        const double opacity = currentOpacity;
        if (opacity < 1)
        {
            command.paint.color.a *= opacity;
            if (command.paint.stops.length > 0)
            {
                command.paint.stops = command.paint.stops.dup;
                foreach (ref stop; command.paint.stops)
                    stop.color.a *= opacity;
            }
        }
        _commands ~= command;
    }

    /// Records copies of `commands`, applying the current opacity.
    package(dovetail) void append(Command[] commands)
    {
        foreach (command; commands)
            record(command);
    }

    /// Copies the commands from index `first` to `last` (exclusive).
    package(dovetail) Command[] slice(size_t first, size_t last)
    {
        return _commands[first .. last].dup;
    }

    /**
     * Draws a soft shadow around `rect`, to be painted before the surface that
     * casts it. `blur` is how far the shadow reaches beyond the rectangle and
     * `offsetY` moves it down. Built from translucent outlines, so it looks
     * the same on every backend; only the visible part outside is drawn.
     */
    void drawShadow(Rect rect, double radius, double blur, double offsetY, Color color)
    {
        assert(blur >= 0, "dovetail.render.displaylist: blur must be non-negative");
        if (blur == 0 || color.a <= 0)
            return;
        const int layers = blur < 4 ? 4 : (blur > 20 ? 20 : cast(int) blur);
        double covered = 0;
        foreach (i; 1 .. layers + 1)
        {
            // Smooth ramp that reaches half strength at the rectangle's edge.
            const double t = 0.5 * i / layers;
            const double target = color.a * t * t * (3 - 2 * t);
            // Layers overlap, so each adds only what is missing to `target`.
            const double alpha = 1 - (1 - target) / (1 - covered);
            covered = target;
            const double spread = blur * (layers - i) / layers;
            fillRoundedRect(Rect(rect.x - spread, rect.y - spread + offsetY,
                    rect.width + 2 * spread, rect.height + 2 * spread),
                    radius + spread, Paint.solid(color.withAlpha(alpha)));
        }
    }

    /**
     * Strokes straight segments through `points` with round caps and joints.
     * Use an opaque paint: segments overlap at the joints.
     */
    void strokePath(const Vec2[] points, double width, Paint paint, bool closed = false)
    {
        import std.math : atan2, sqrt;

        assert(width > 0, "dovetail.render.displaylist: stroke width must be positive");
        foreach (i; 0 .. points.length)
        {
            if (i + 1 == points.length && !closed)
                break;
            const a = points[i];
            const b = points[(i + 1) % points.length];
            const double dx = b.x - a.x;
            const double dy = b.y - a.y;
            pushTransform(Mat2D.translation(a.x, a.y) * Mat2D.rotation(atan2(dy, dx)));
            fillRoundedRect(Rect(-width / 2, -width / 2,
                    sqrt(dx * dx + dy * dy) + width, width), width / 2, paint);
            popTransform();
        }
    }

    /// Preallocates capacity for at least `commandCount` commands.
    void reserve(size_t commandCount)
    {
        _commands.reserve(commandCount);
    }

    /// Appends a filled rectangle.
    void fillRect(Rect rect, Paint paint)
    {
        Command command;
        command.kind = CommandKind.fillRect;
        command.rect = rect;
        command.paint = paint;
        record(command);
    }

    /// Appends a stroked rectangle outline with `lineWidth` in logical pixels.
    void strokeRect(Rect rect, Paint paint, double lineWidth = 1.0)
    {
        assert(lineWidth > 0, "dovetail.render.displaylist: lineWidth must be positive");
        Command command;
        command.kind = CommandKind.strokeRect;
        command.rect = rect;
        command.paint = paint;
        command.lineWidth = lineWidth;
        record(command);
    }

    /// Appends a filled rounded rectangle.
    void fillRoundedRect(Rect rect, double radius, Paint paint)
    {
        assert(radius >= 0, "dovetail.render.displaylist: radius must be non-negative");
        Command command;
        command.kind = CommandKind.fillRoundedRect;
        command.rect = rect;
        command.radius = radius;
        command.paint = paint;
        record(command);
    }

    /// Appends a stroked rounded-rectangle outline.
    void strokeRoundedRect(Rect rect, double radius, Paint paint, double lineWidth = 1.0)
    {
        assert(radius >= 0, "dovetail.render.displaylist: radius must be non-negative");
        assert(lineWidth > 0, "dovetail.render.displaylist: lineWidth must be positive");
        Command command;
        command.kind = CommandKind.strokeRoundedRect;
        command.rect = rect;
        command.radius = radius;
        command.paint = paint;
        command.lineWidth = lineWidth;
        record(command);
    }

    /// Intersects the current clip region with `rect`.
    void pushClipRect(Rect rect)
    {
        Command command;
        command.kind = CommandKind.pushClipRect;
        command.rect = rect;
        record(command);
    }

    /// Restores the state saved by the matching push (clip or transform).
    void popClip()
    {
        Command command;
        command.kind = CommandKind.popClip;
        record(command);
    }

    /// Applies `transform` in logical coordinates until the matching pop.
    void pushTransform(Mat2D transform)
    {
        Command command;
        command.kind = CommandKind.pushTransform;
        command.transform = transform;
        record(command);
    }

    /// Restores the state saved by the matching push (transform or clip).
    void popTransform()
    {
        Command command;
        command.kind = CommandKind.popTransform;
        record(command);
    }

    /// Draws a backend image (`imageId`) from `srcRect` (image pixels) into
    /// `dstRect` (logical pixels).
    void drawImage(uint imageId, Rect srcRect, Rect dstRect)
    {
        Command command;
        command.kind = CommandKind.drawImage;
        command.imageId = imageId;
        command.srcRect = srcRect;
        command.rect = dstRect;
        record(command);
    }

    /// Draws a shaped glyph run at `origin` (top-left of the text box).
    /// Accepts both mutable and const shaped text; the list only reads it.
    void drawText(const ShapedText text, Vec2 origin, Paint paint)
    {
        Command command;
        command.kind = CommandKind.drawText;
        command.text = mutableText(text);
        command.origin = origin;
        command.paint = paint;
        record(command);
    }
}

/**
 * Returns a mutable-view copy of `text` for storage in a command.
 *
 * Trusted because ShapedText is treated as read-only by the display list:
 * renderers only read glyph positions and use the font face as a cache key;
 * the underlying face instance is owned mutably by the application.
 */
private ShapedText mutableText(const ShapedText text) @trusted
{
    return cast(ShapedText) text;
}

unittest
{
    import dovetail.color : Color, GradientStop, PaintKind;
    import dovetail.geometry : Mat2D;
    import dovetail.text : PlacedGlyph;

    DisplayList list;
    assert(list.empty);
    assert(list.length == 0);
    assert(list.commands.length == 0);

    auto red = Paint.solid(Color.red);
    auto blue = Paint.solid(Color.blue);
    auto gradient = Paint.linearGradient(Vec2(0, 0), Vec2(100, 0),
            [GradientStop(0.0, Color.red), GradientStop(1.0, Color.blue)]);

    list.fillRect(Rect(1, 2, 30, 40), red);
    list.strokeRect(Rect(5, 6, 70, 80), blue, 2.5);
    list.fillRoundedRect(Rect(10, 20, 100, 200), 8, gradient);
    list.strokeRoundedRect(Rect(15, 25, 110, 210), 12, blue);
    list.pushClipRect(Rect(0, 0, 640, 480));
    list.pushTransform(Mat2D.translation(10, 20));
    list.drawImage(7, Rect(0, 0, 64, 64), Rect(20, 20, 32, 32));
    list.popTransform();

    ShapedText shaped;
    shaped.width = 50;
    shaped.height = 20;
    shaped.glyphs = [PlacedGlyph(3, 0, 15), PlacedGlyph(4, 20, 15)];
    list.drawText(shaped, Vec2(12, 34), red);

    list.popClip();

    assert(!list.empty);
    assert(list.length == 10);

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
    assert(c[2].paint.kind == PaintKind.linearGradient);
    assert(c[2].paint.stops.length == 2);
    assert(c[2].paint.stops[0].color == Color.red);
    assert(c[2].paint.stops[1].color == Color.blue);

    assert(c[3].kind == CommandKind.strokeRoundedRect);
    assert(c[3].radius == 12);
    assert(c[3].paint == blue);
    assert(c[3].lineWidth == 1.0, "stroke commands default to a 1px line");

    assert(c[4].kind == CommandKind.pushClipRect);
    assert(c[4].rect == Rect(0, 0, 640, 480));

    assert(c[5].kind == CommandKind.pushTransform);
    assert(c[5].transform == Mat2D.translation(10, 20));

    assert(c[6].kind == CommandKind.drawImage);
    assert(c[6].imageId == 7);
    assert(c[6].srcRect == Rect(0, 0, 64, 64));
    assert(c[6].rect == Rect(20, 20, 32, 32));

    assert(c[7].kind == CommandKind.popTransform);

    assert(c[8].kind == CommandKind.drawText);
    assert(c[8].origin == Vec2(12, 34));
    assert(c[8].paint == red);
    assert(c[8].text.width == 50);
    assert(c[8].text.glyphs.length == 2);
    assert(c[8].text.glyphs[1].glyphId == 4);

    assert(c[9].kind == CommandKind.popClip);

    // clear() empties without breaking reuse.
    list.clear();
    assert(list.empty);
    list.reserve(16);
    list.fillRect(Rect(0, 0, 1, 1), red);
    assert(list.length == 1);
    assert(list.commands[0].paint == red);
}

unittest
{
    // Opacity nests, multiplies colors and gradient stops, and ends with pop.
    DisplayList list;
    auto stops = [GradientStop(0, Color.white), GradientStop(1, Color.black)];
    list.pushOpacity(0.5);
    list.fillRect(Rect(0, 0, 1, 1), Paint.linearGradient(Vec2(0, 0), Vec2(1, 0), stops));
    list.pushOpacity(0.5);
    list.drawImage(1, Rect(0, 0, 1, 1), Rect(0, 0, 1, 1));
    list.popOpacity();
    list.popOpacity();
    list.fillRect(Rect(0, 0, 1, 1), Paint.solid(Color.white));
    assert(list.commands[0].paint.stops[1].color.a == 0.5);
    assert(stops[1].color.a == 1, "the caller's stops are not modified");
    assert(list.commands[1].paint.color.a == 0.25);
    assert(list.commands[2].paint.color.a == 1);

    // Copied commands take the opacity in effect when appended.
    auto copy = list.slice(2, 3);
    list.pushOpacity(0.25);
    list.append(copy);
    list.popOpacity();
    assert(list.commands[3].paint.color.a == 0.25);

    // Shadows shrink towards the rectangle and never add up past the color.
    list.clear();
    list.drawShadow(Rect(10, 10, 20, 20), 4, 8, 2, Color(0, 0, 0, 0.5));
    assert(list.length == 8);
    assert(list.commands[$ - 1].rect == Rect(10, 12, 20, 20));
    double visible = 1;
    foreach (command; list.commands)
        visible *= 1 - command.paint.color.a;
    assert(visible > 0.74 && visible < 0.76);
    list.clear();
    list.drawShadow(Rect(0, 0, 1, 1), 0, 0, 0, Color.black);
    assert(list.empty);

    // An open path has one segment fewer than a closed one.
    const Vec2[] points = [Vec2(0, 0), Vec2(3, 4), Vec2(3, 0)];
    list.strokePath(points, 2, Paint.solid(Color.white));
    assert(list.length == 6);
    assert(list.commands[1].rect.width == 7);
    list.clear();
    list.strokePath(points, 2, Paint.solid(Color.white), true);
    assert(list.length == 9);
}
