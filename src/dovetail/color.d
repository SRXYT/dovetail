/**
 * Color and paint value types.
 *
 * Components are straight (non-premultiplied) sRGB values. Color management
 * and linear-light blending are out of scope for 0.1.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.color;

import dovetail.geometry : Vec2;

@safe:

/**
 * An RGBA color with floating-point components in the range 0 to 1.
 *
 * Values outside the range are allowed by the type and clamped by renderer
 * backends when converting to pixels.
 */
struct Color
{
    /// Red component (0 to 1).
    float r = 0;
    /// Green component (0 to 1).
    float g = 0;
    /// Blue component (0 to 1).
    float b = 0;
    /// Alpha component (0 is transparent, 1 is opaque).
    float a = 1;

    /// Builds a color from 8-bit channels, dividing each by 255.
    static Color fromRGB8(ubyte r, ubyte g, ubyte b, ubyte a = 255)
    {
        return Color(r / 255.0, g / 255.0, b / 255.0, a / 255.0);
    }

    /// Returns a copy with the alpha component replaced.
    Color withAlpha(float alpha) const
    {
        return Color(r, g, b, alpha);
    }

    /// Blends toward `other` by `amount` (0 keeps this color, 1 gives `other`).
    Color mix(Color other, double amount) const
    {
        return Color(r + (other.r - r) * amount, g + (other.g - g) * amount,
                b + (other.b - b) * amount, a + (other.a - a) * amount);
    }

    /// Relative luminance of the opaque color, from 0 (black) to 1 (white).
    double luminance() const
    {
        import std.math : pow;

        static double linear(double c)
        {
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
        }

        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
    }

    /// Returns the premultiplied-alpha form of this color.
    Color premultiplied() const
    {
        return Color(r * a, g * a, b * a, a);
    }

    /// Fully transparent black.
    enum Color transparent = Color(0, 0, 0, 0);
    /// Opaque black.
    enum Color black = Color(0, 0, 0, 1);
    /// Opaque white.
    enum Color white = Color(1, 1, 1, 1);
    /// Opaque red.
    enum Color red = Color(1, 0, 0, 1);
    /// Opaque green.
    enum Color green = Color(0, 1, 0, 1);
    /// Opaque blue.
    enum Color blue = Color(0, 0, 1, 1);
}

/// Which kind of paint a {@link Paint} describes.
enum PaintKind
{
    /// A single solid color.
    solid,
    /// A linear gradient between two points and its color stops.
    linearGradient,
}

/// One color stop of a gradient paint.
struct GradientStop
{
    /// Position along the gradient, 0 at the start and 1 at the end.
    double offset = 0;
    /// Color at this stop (straight alpha).
    Color color;
}

/**
 * Describes how a shape is filled, stroked, or text is drawn.
 *
 * M4 supports solid colors and linear gradients. Gradient endpoints are in
 * the same logical coordinate space as the shape being painted. Stops must be
 * ordered by offset and contain at least two entries for gradients.
 */
struct Paint
{
    /// Solid color (also used as the fallback color for gradient paints).
    Color color = Color.black;
    /// Which paint interpretation applies.
    PaintKind kind = PaintKind.solid;
    /// Gradient start point (logical pixels) for `linearGradient`.
    Vec2 start;
    /// Gradient end point (logical pixels) for `linearGradient`.
    Vec2 end;
    /// Gradient color stops for `linearGradient`.
    GradientStop[] stops;

    /// Creates a solid-color paint.
    static Paint solid(Color color)
    {
        Paint paint;
        paint.color = color;
        return paint;
    }

    /// Creates a linear gradient from `start` to `end` with `stops`.
    static Paint linearGradient(Vec2 start, Vec2 end, GradientStop[] stops)
    {
        assert(stops.length >= 2, "dovetail.color: a gradient needs at least two stops");
        Paint paint;
        paint.kind = PaintKind.linearGradient;
        paint.color = stops[0].color;
        paint.start = start;
        paint.end = end;
        paint.stops = stops;
        return paint;
    }
}

unittest
{
    assert(Color.black.mix(Color.white, 0.5) == Color(0.5, 0.5, 0.5, 1));
    assert(Color.black.mix(Color.white, 0) == Color.black);
    assert(Color.black.luminance == 0 && Color.white.luminance > 0.999);

    // Defaults.
    const black = Color();
    assert(black.r == 0 && black.g == 0 && black.b == 0 && black.a == 1);
    assert(Color.black == black);
    assert(Color.white == Color(1, 1, 1, 1));
    assert(Color.transparent == Color(0, 0, 0, 0));
    assert(Color.red == Color(1, 0, 0, 1));
    assert(Color.green == Color(0, 1, 0, 1));
    assert(Color.blue == Color(0, 0, 1, 1));

    // 8-bit conversion.
    const c = Color.fromRGB8(255, 128, 0, 51);
    assert(c.r == 1);
    assert(c.b == 0);
    assert(c.g > 0.501 && c.g < 0.503);
    assert(c.a == cast(float)(51 / 255.0));
    assert(Color.fromRGB8(255, 255, 255) == Color.white);
    assert(Color.fromRGB8(0, 0, 0) == Color.black);

    // Derived colors leave the original untouched.
    const half = Color.red.withAlpha(0.5f);
    assert(half == Color(1, 0, 0, 0.5));
    assert(Color.red.a == 1);

    const premul = Color(1, 0.5, 0, 0.5).premultiplied();
    assert(premul == Color(0.5, 0.25, 0, 0.5));

    // Paint.
    assert(Paint.solid(Color.red).color == Color.red);
    assert(Paint.init.color == Color.black);

    // Linear gradient paints.
    const gradient = Paint.linearGradient(Vec2(0, 0), Vec2(100, 0),
            [GradientStop(0.0, Color.red), GradientStop(1.0, Color.blue)]);
    assert(gradient.kind == PaintKind.linearGradient);
    assert(gradient.start == Vec2(0, 0));
    assert(gradient.end == Vec2(100, 0));
    assert(gradient.stops.length == 2);
    assert(gradient.stops[0].color == Color.red);
    assert(gradient.stops[1].color == Color.blue);
    assert(gradient.color == Color.red);
    assert(Paint.solid(Color.green).kind == PaintKind.solid);
    assert(Paint.init.kind == PaintKind.solid);
    assert(Paint.init.stops.length == 0);
}
