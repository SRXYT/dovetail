/**
 * Color and paint value types.
 *
 * Components are straight (non-premultiplied) sRGB values. Color management
 * and linear-light blending are out of scope for 0.1.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.color;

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

/**
 * Describes how a shape is filled or stroked.
 *
 * M1 supports solid colors only; gradients and other paint kinds extend this
 * type when the renderer needs them.
 */
struct Paint
{
    /// The solid color of the paint.
    Color color = Color.black;

    /// Creates a solid-color paint.
    static Paint solid(Color color)
    {
        return Paint(color);
    }
}

unittest
{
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
}
