/**
 * Core geometry value types: vectors, sizes, rectangles, insets, and layout
 * constraints.
 *
 * All values are in logical pixels unless stated otherwise. Types are plain
 * value structs (no GC references) and are safe to use from `@nogc` code.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.geometry;

import std.math : PI, cos, sin;

@safe:

/// A 2D position or displacement in logical pixels.
struct Vec2
{
    /// Horizontal component.
    double x = 0;
    /// Vertical component.
    double y = 0;

    /// Component-wise addition.
    Vec2 opBinary(string op : "+")(Vec2 rhs) const
    {
        return Vec2(x + rhs.x, y + rhs.y);
    }

    /// Component-wise subtraction.
    Vec2 opBinary(string op : "-")(Vec2 rhs) const
    {
        return Vec2(x - rhs.x, y - rhs.y);
    }

    /// Scales both components by `factor`.
    Vec2 opBinary(string op : "*")(double factor) const
    {
        return Vec2(x * factor, y * factor);
    }

    /// Scales both components by `factor` when the scalar is on the left
    /// (for example `2.0 * v`).
    Vec2 opBinaryRight(string op : "*")(double factor) const
    {
        return Vec2(x * factor, y * factor);
    }

    /// Divides both components by `divisor`.
    Vec2 opBinary(string op : "/")(double divisor) const
    {
        return Vec2(x / divisor, y / divisor);
    }

    /// Negates both components.
    Vec2 opUnary(string op : "-")() const
    {
        return Vec2(-x, -y);
    }
}

/// A width/height pair in logical pixels.
struct Size
{
    /// Horizontal extent.
    double width = 0;
    /// Vertical extent.
    double height = 0;

    /// True when either dimension is zero or negative.
    bool isEmpty() const
    {
        return width <= 0 || height <= 0;
    }
}

/// Four edge distances in logical pixels.
struct Insets
{
    /// Distance from the left edge.
    double left = 0;
    /// Distance from the top edge.
    double top = 0;
    /// Distance from the right edge.
    double right = 0;
    /// Distance from the bottom edge.
    double bottom = 0;

    /// Insets with the same value on every edge.
    static Insets all(double value)
    {
        return Insets(value, value, value, value);
    }

    /// Total horizontal inset (`left + right`).
    @property double horizontal() const
    {
        return left + right;
    }

    /// Total vertical inset (`top + bottom`).
    @property double vertical() const
    {
        return top + bottom;
    }
}

/// An axis-aligned rectangle described by its top-left corner and size.
struct Rect
{
    /// Horizontal position of the left edge.
    double x = 0;
    /// Vertical position of the top edge.
    double y = 0;
    /// Horizontal extent.
    double width = 0;
    /// Vertical extent.
    double height = 0;

    /// Creates a rectangle from left, top, right, and bottom edges.
    static Rect fromLTRB(double left, double top, double right, double bottom)
    {
        return Rect(left, top, right - left, bottom - top);
    }

    /// Horizontal position of the right edge (`x + width`).
    @property double right() const
    {
        return x + width;
    }

    /// Vertical position of the bottom edge (`y + height`).
    @property double bottom() const
    {
        return y + height;
    }

    /// Horizontal center (`x + width / 2`).
    @property double centerX() const
    {
        return x + width / 2;
    }

    /// Vertical center (`y + height / 2`).
    @property double centerY() const
    {
        return y + height / 2;
    }

    /// Top-left corner.
    @property Vec2 topLeft() const
    {
        return Vec2(x, y);
    }

    /// Center point.
    @property Vec2 center() const
    {
        return Vec2(centerX, centerY);
    }

    /// True when either dimension is zero or negative.
    @property bool isEmpty() const
    {
        return width <= 0 || height <= 0;
    }

    /**
     * Half-open containment test: `x <= point.x < right` and
     * `y <= point.y < bottom`. Adjacent rectangles therefore do not both
     * contain a shared edge.
     */
    bool contains(Vec2 point) const
    {
        return !isEmpty && point.x >= x && point.x < right && point.y >= y && point.y < bottom;
    }

    /// Returns a copy moved by `(dx, dy)`.
    Rect offset(double dx, double dy) const
    {
        return Rect(x + dx, y + dy, width, height);
    }

    /// Returns a copy moved by `delta`.
    Rect offset(Vec2 delta) const
    {
        return Rect(x + delta.x, y + delta.y, width, height);
    }

    /// Returns the overlap with `other`; the result is empty if they do not
    /// overlap.
    Rect intersect(Rect other) const
    {
        const double left = x > other.x ? x : other.x;
        const double top = y > other.y ? y : other.y;
        const double right = this.right < other.right ? this.right : other.right;
        const double bottom = this.bottom < other.bottom ? this.bottom : other.bottom;
        return Rect(left, top, right > left ? right - left : 0, bottom > top ? bottom - top : 0);
    }

    /// Returns a copy shrunk by `insets` on each side. Dimensions never
    /// become negative.
    Rect inset(Insets insets) const
    {
        const double w = width - insets.horizontal;
        const double h = height - insets.vertical;
        return Rect(x + insets.left, y + insets.top, w > 0 ? w : 0, h > 0 ? h : 0);
    }
}

/**
 * Layout constraints passed from parent to child: a permitted size range.
 *
 * A constraint is valid when minimums are non-negative and not larger than
 * their maximums. `constrain` clamps a proposed size into the range.
 */
struct Constraints
{
    /// Smallest permitted width.
    double minWidth = 0;
    /// Largest permitted width.
    double maxWidth = double.infinity;
    /// Smallest permitted height.
    double minHeight = 0;
    /// Largest permitted height.
    double maxHeight = double.infinity;

    /// Constraints that force the child to exactly `size`.
    static Constraints tight(Size size)
    {
        return Constraints(size.width, size.width, size.height, size.height);
    }

    /// Constraints permitting any size from zero up to `size`.
    static Constraints loose(Size size)
    {
        return Constraints(0, size.width, 0, size.height);
    }

    /// True when minimums are non-negative and do not exceed maximums.
    @property bool isValid() const
    {
        return minWidth >= 0 && minHeight >= 0 && minWidth <= maxWidth && minHeight <= maxHeight;
    }

    /// Clamps `size` into `[min, max]` independently on each axis.
    Size constrain(Size size) const
    {
        assert(isValid(), "dovetail.geometry: invalid Constraints");
        return Size(clampDouble(size.width, minWidth, maxWidth),
                clampDouble(size.height, minHeight, maxHeight));
    }

    /**
     * Shrinks the available space by `insets` on the horizontal and vertical
     * axes. Deflated bounds are clamped at zero and remain valid.
     */
    Constraints deflate(Insets insets) const
    {
        assert(isValid(), "dovetail.geometry: invalid Constraints");
        return Constraints(clampDouble(minWidth - insets.horizontal, 0, double.infinity),
                clampDouble(maxWidth - insets.horizontal, 0, double.infinity),
                clampDouble(minHeight - insets.vertical, 0,
                    double.infinity), clampDouble(maxHeight - insets.vertical, 0, double.infinity));
    }
}

/**
 * A 2D affine transform stored as a 2x3 matrix:
 *
 *     x' = a*x + c*y + tx
 *     y' = b*x + d*y + ty
 *
 * Composition (`lhs * rhs`) applies `rhs` first, then `lhs`. `apply` maps a
 * point through the transform. The identity transform has `a = d = 1` and all
 * other fields zero.
 */
struct Mat2D
{
    /// Horizontal scale / cosine term (`m11`).
    double a = 1;
    /// Vertical shear term (`m12`).
    double b = 0;
    /// Horizontal shear term (`m21`).
    double c = 0;
    /// Vertical scale / cosine term (`m22`).
    double d = 1;
    /// Horizontal translation.
    double tx = 0;
    /// Vertical translation.
    double ty = 0;

    /// The identity transform.
    enum Mat2D identity = Mat2D(1, 0, 0, 1, 0, 0);

    /// Translation by `(x, y)`.
    static Mat2D translation(double x, double y)
    {
        return Mat2D(1, 0, 0, 1, x, y);
    }

    /// Non-uniform scaling around the origin.
    static Mat2D scaling(double sx, double sy)
    {
        return Mat2D(sx, 0, 0, sy, 0, 0);
    }

    /// Clockwise rotation (in screen coordinates, positive y down) by
    /// `radians` around the origin.
    static Mat2D rotation(double radians)
    {
        const double cs = cos(radians);
        const double sn = sin(radians);
        return Mat2D(cs, sn, -sn, cs, 0, 0);
    }

    /// Applies this transform to `point`.
    Vec2 apply(Vec2 point) const
    {
        return Vec2(a * point.x + c * point.y + tx, b * point.x + d * point.y + ty);
    }

    /// Composition: `(this * rhs)` applies `rhs` first, then `this`.
    Mat2D opBinary(string op : "*")(Mat2D rhs) const
    {
        return Mat2D(a * rhs.a + c * rhs.b, b * rhs.a + d * rhs.b,
                a * rhs.c + c * rhs.d, b * rhs.c + d * rhs.d,
                a * rhs.tx + c * rhs.ty + tx, b * rhs.tx + d * rhs.ty + ty);
    }
}

private double clampDouble(double value, double low, double high) @safe
{
    if (value < low)
        return low;
    if (value > high)
        return high;
    return value;
}

unittest
{
    // Vec2 arithmetic.
    const a = Vec2(1, 2);
    const b = Vec2(3, 4);
    assert(a + b == Vec2(4, 6));
    assert(b - a == Vec2(2, 2));
    assert(a * 2 == Vec2(2, 4));
    assert(2 * a == Vec2(2, 4));
    assert(b / 2 == Vec2(1.5, 2));
    assert(-a == Vec2(-1, -2));
    assert(Vec2.init == Vec2(0, 0));

    // Size.
    assert(Size(10, 20).isEmpty == false);
    assert(Size(0, 20).isEmpty);
    assert(Size(10, -1).isEmpty);
    assert(Size.init == Size(0, 0));

    // Insets.
    const insets = Insets(1, 2, 3, 4);
    assert(insets.horizontal == 4);
    assert(insets.vertical == 6);
    assert(Insets.all(5) == Insets(5, 5, 5, 5));

    // Rect edges and points.
    const r = Rect(10, 20, 30, 40);
    assert(r.right == 40);
    assert(r.bottom == 60);
    assert(r.centerX == 25);
    assert(r.centerY == 40);
    assert(r.topLeft == Vec2(10, 20));
    assert(r.center == Vec2(25, 40));
    assert(r.isEmpty == false);
    assert(Rect.fromLTRB(10, 20, 40, 60) == r);
    assert(Rect().isEmpty);

    // Half-open containment.
    assert(r.contains(Vec2(10, 20)));
    assert(r.contains(Vec2(39.999, 59.999)));
    assert(!r.contains(Vec2(40, 30)));
    assert(!r.contains(Vec2(25, 60)));
    assert(!r.contains(Vec2(9.999, 20)));
    assert(!Rect(0, 0, 0, 10).contains(Vec2(0, 0)));

    // Offset.
    assert(r.offset(5, -5) == Rect(15, 15, 30, 40));
    assert(r.offset(Vec2(-10, -20)) == Rect(0, 0, 30, 40));

    // Intersection.
    assert(r.intersect(Rect(25, 30, 30, 40)) == Rect(25, 30, 15, 30));
    assert(r.intersect(Rect(10, 20, 30, 40)) == r);
    assert(r.intersect(Rect(100, 100, 5, 5)).isEmpty);
    assert(r.intersect(Rect(40, 20, 10, 10)).isEmpty);
    assert(r.intersect(Rect(0, 0, 10, 10)).isEmpty);

    // Inset.
    assert(Rect(10, 10, 100, 100).inset(Insets(5, 10, 15, 20)) == Rect(15, 20, 80, 70));
    assert(Rect(0, 0, 5, 5).inset(Insets.all(10)) == Rect(10, 10, 0, 0));

    // Constraints.
    const tight = Constraints.tight(Size(100, 50));
    assert(tight.isValid);
    assert(tight.minWidth == 100 && tight.maxWidth == 100);
    assert(tight.constrain(Size(10, 10)) == Size(100, 50));
    assert(tight.constrain(Size(500, 500)) == Size(100, 50));

    const loose = Constraints.loose(Size(100, 50));
    assert(loose.constrain(Size(10, 10)) == Size(10, 10));
    assert(loose.constrain(Size(500, 500)) == Size(100, 50));
    assert(loose.constrain(Size(-5, 0)) == Size(0, 0));

    const unbounded = Constraints();
    assert(unbounded.isValid);
    assert(unbounded.constrain(Size(123, 456)) == Size(123, 456));

    assert(!Constraints(10, 5, 0, 10).isValid);
    assert(!Constraints(-1, 10, 0, 10).isValid);

    // Deflate preserves feasibility and clamps at zero.
    const deflated = Constraints(50, 200, 40, 100).deflate(Insets(10, 20, 10, 20));
    assert(deflated == Constraints(30, 180, 0, 60));
    assert(deflated.isValid);
    const squashed = Constraints.tight(Size(10, 10)).deflate(Insets.all(50));
    assert(squashed == Constraints(0, 0, 0, 0));
    assert(squashed.isValid);
    assert(Constraints(0, double.infinity, 0, double.infinity)
            .deflate(Insets(5, 5, 5, 5)).maxWidth == double.infinity);
}

unittest
{
    bool near(double actual, double expected, double epsilon = 1e-9)
    {
        const double diff = actual - expected;
        return diff < epsilon && diff > -epsilon;
    }

    // Identity.
    assert(Mat2D.identity.apply(Vec2(3, 4)) == Vec2(3, 4));
    assert(Mat2D.init == Mat2D.identity);

    // Translation.
    const t = Mat2D.translation(10, -5);
    assert(t.apply(Vec2(1, 2)) == Vec2(11, -3));

    // Scaling.
    const s = Mat2D.scaling(2, 3);
    assert(s.apply(Vec2(4, 5)) == Vec2(8, 15));

    // Rotation by 90 degrees: (1, 0) maps to (0, 1) with positive y down.
    const r = Mat2D.rotation(PI / 2);
    const rotated = r.apply(Vec2(1, 0));
    assert(near(rotated.x, 0));
    assert(near(rotated.y, 1));
    assert(near(r.apply(Vec2(0, 1)).x, -1));

    // Composition applies rhs first, then lhs.
    const combined = t * s;
    assert(combined.apply(Vec2(2, 3)) == Vec2(14, 4));
    assert((t * s).apply(Vec2(2, 3)) == t.apply(s.apply(Vec2(2, 3))));
    assert((r * t).apply(Vec2(1, 0)) == r.apply(t.apply(Vec2(1, 0))));
    assert(Mat2D.identity * t == t);
    assert(t * Mat2D.identity == t);
}
