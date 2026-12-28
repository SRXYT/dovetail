/**
 * Constraint-based layout engine.
 *
 * Layout is a deterministic two-pass protocol. `measure(Constraints)` asks a
 * node how large it wants to be given the permitted size range from its
 * parent. `arrange(Rect)` then assigns the node its final rectangle and
 * recursively arranges children. Every node caches the placement computed in
 * `measure` and replays it in `arrange`.
 *
 * Coordinates: `arrange(rect)` receives the node's rectangle in the layout
 * tree's coordinate space. A node positions its children in that same space,
 * using `rect.x`/`rect.y` as its origin. `bounds` therefore holds the
 * rectangle assigned by the parent, and the root's bounds are the rectangle
 * it was arranged in (normally starting at 0, 0).
 *
 * Intended usage: call `measure` on the root, then `arrange` on the root with
 * a rectangle matching the returned size.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.layout;

import dovetail.geometry : Constraints, Insets, Rect, Size;

@safe:

/// Main axis direction of a flex layout.
enum Axis
{
    /// Children are placed left to right.
    horizontal,
    /// Children are placed top to bottom.
    vertical,
}

/// Named point within a bounding rectangle, used for alignment.
enum Alignment
{
    /// Top-left corner.
    topLeft,
    /// Top edge, horizontally centered.
    topCenter,
    /// Top-right corner.
    topRight,
    /// Left edge, vertically centered.
    centerLeft,
    /// Center of the rectangle.
    center,
    /// Right edge, vertically centered.
    centerRight,
    /// Bottom-left corner.
    bottomLeft,
    /// Bottom edge, horizontally centered.
    bottomCenter,
    /// Bottom-right corner.
    bottomRight,
}

/// Distribution of free main-axis space between flex children.
enum MainAxisAlignment
{
    /// Pack children at the start of the main axis.
    start,
    /// Center children along the main axis.
    center,
    /// Pack children at the end of the main axis.
    end,
    /// First and last children touch the edges; free space goes between.
    spaceBetween,
    /// Free space is split evenly around each child.
    spaceAround,
    /// Free space is split evenly before, between, and after children.
    spaceEvenly,
}

/// Cross-axis placement of each flex child.
enum CrossAxisAlignment
{
    /// Align children to the start of the cross axis.
    start,
    /// Center children on the cross axis.
    center,
    /// Align children to the end of the cross axis.
    end,
    /// Force children to fill the cross axis when it is bounded.
    stretch,
}

/// Whether a flex container fills the available main-axis extent or wraps its children.
enum MainAxisSize
{
    /// Shrink-wrap along the main axis.
    min,
    /// Fill the available main-axis extent when bounded.
    max,
}

/// Policy for sizing children of a {@link Stack}.
enum StackFit
{
    /// Children are measured loosely and keep their natural sizes.
    loose,
    /// Children are forced to the size of the stack.
    expand,
}

/**
 * Pluggable text measurement used by {@link TextBlock}.
 *
 * The full text subsystem (M4) replaces this placeholder with shaped text
 * layout; layout nodes only depend on this interface.
 */
interface TextMeasurer
{
    /**
     * Measures `text`, wrapping at `maxWidth` logical pixels (`double.infinity`
     * means no wrapping limit). Returns the text's logical size.
     */
    Size measure(string text, double maxWidth);
}

/**
 * Base class for every node in the layout tree.
 */
abstract class LayoutNode
{
    private Rect _bounds;

    /// Rectangle assigned by the most recent `arrange` call.
    @property Rect bounds() const
    {
        return _bounds;
    }

    /// Measures this node under `constraints` and returns the size it will
    /// occupy. Must be called before `arrange`; may be called multiple times.
    abstract Size measure(Constraints constraints);

    /// Assigns this node its rectangle and arranges its children. The
    /// rectangle must match the size returned by the latest `measure` call.
    abstract void arrange(Rect rect);

    /// Records the rectangle assigned by `arrange`. Visible to subclasses.
    protected void setBounds(Rect rect)
    {
        _bounds = rect;
    }
}

/**
 * An empty leaf that requests a fixed size, or a wrapper that constrains a
 * single child to `width`/`height` when those are positive.
 */
final class SizedBox : LayoutNode
{
    /// Requested width in logical pixels (0 leaves the width unconstrained).
    double width;
    /// Requested height in logical pixels (0 leaves the height unconstrained).
    double height;
    /// Optional wrapped child; null makes this an empty spacer leaf.
    LayoutNode child;

    /// Creates a box requesting `width` x `height` logical pixels.
    this(double width = 0, double height = 0)
    {
        assert(width >= 0 && height >= 0,
                "dovetail.layout: SizedBox dimensions must be non-negative");
        this.width = width;
        this.height = height;
    }

    /// Wraps `child` and constrains its dimensions where positive.
    this(LayoutNode child, double width, double height)
    {
        assert(child !is null, "dovetail.layout: SizedBox wrapper requires a child");
        assert(width >= 0 && height >= 0,
                "dovetail.layout: SizedBox dimensions must be non-negative");
        this.child = child;
        this.width = width;
        this.height = height;
    }

    /// Creates a square box.
    static SizedBox square(double side)
    {
        return new SizedBox(side, side);
    }

    /// Returns the requested size clamped by the parent's constraints.
    override Size measure(Constraints constraints)
    {
        if (child is null)
            return constraints.constrain(Size(width, height));
        double minW = constraints.minWidth;
        double maxW = constraints.maxWidth;
        if (width > 0)
        {
            const double target = constraints.constrain(Size(width, 0)).width;
            minW = target;
            maxW = target;
        }
        double minH = constraints.minHeight;
        double maxH = constraints.maxHeight;
        if (height > 0)
        {
            const double target = constraints.constrain(Size(0, height)).height;
            minH = target;
            maxH = target;
        }
        const childSize = child.measure(Constraints(minW, maxW, minH, maxH));
        return constraints.constrain(childSize);
    }

    /// Stores the assigned rectangle and arranges the optional child inside it.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        if (child !is null)
            child.arrange(rect);
    }
}

/**
 * Flows children left to right and wraps to new lines when the next child
 * would exceed the available width. `spacing` separates items on a line and
 * `runSpacing` separates lines.
 */
final class Wrap : LayoutNode
{
    /// Children in flow order.
    LayoutNode[] children;
    /// Horizontal gap between items on the same line.
    double spacing;
    /// Vertical gap between lines.
    double runSpacing;

    /// Creates a wrap layout around `children`.
    this(LayoutNode[] children = null, double spacing = 0, double runSpacing = 0)
    {
        this.children = children.dup;
        this.spacing = spacing;
        this.runSpacing = runSpacing;
    }

    private Size[] _sizes;
    private Rect[] _rects;
    private Size _own;

    /// Measures children and assigns wrapped relative positions.
    override Size measure(Constraints constraints)
    {
        if (children.length == 0)
        {
            _sizes = null;
            _rects = null;
            _own = constraints.constrain(Size(0, 0));
            return _own;
        }
        _sizes = new Size[children.length];
        _rects = new Rect[children.length];
        const double available = constraints.maxWidth;
        double x = 0;
        double y = 0;
        double lineHeight = 0;
        double maxLineWidth = 0;
        foreach (i, child; children)
        {
            assert(child !is null, "dovetail.layout: Wrap children must not be null");
            const size = child.measure(Constraints.loose(Size(available, constraints.maxHeight)));
            _sizes[i] = size;
            if (x > 0 && available != double.infinity && x + size.width > available)
            {
                if (x - spacing > maxLineWidth)
                    maxLineWidth = x - spacing;
                x = 0;
                y += lineHeight + runSpacing;
                lineHeight = 0;
            }
            _rects[i] = Rect(x, y, size.width, size.height);
            x += size.width + spacing;
            if (size.height > lineHeight)
                lineHeight = size.height;
        }
        if (x - spacing > maxLineWidth)
            maxLineWidth = x - spacing;
        const double totalHeight = y + lineHeight;
        const double ownWidth = constraints.maxWidth != double.infinity
            ? constraints.maxWidth : maxLineWidth;
        _own = constraints.constrain(Size(ownWidth, totalHeight));
        return _own;
    }

    /// Arranges each child at its wrapped position offset by `rect`.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        if (_rects is null)
            return;
        foreach (i, child; children)
        {
            const r = _rects[i];
            child.arrange(Rect(rect.x + r.x, rect.y + r.y, r.width, r.height));
        }
    }
}

/**
 * Places children in a uniform-column grid. Columns share the available width
 * (or shrink-wrap to their natural widths when width is unbounded); rows take
 * the height of their tallest child.
 */
final class Grid : LayoutNode
{
    /// Children in row-major order.
    LayoutNode[] children;
    /// Number of columns; must be positive.
    int columns;
    /// Gap between columns.
    double columnGap;
    /// Gap between rows.
    double rowGap;

    /// Creates a grid with `columns` columns around `children`.
    this(LayoutNode[] children = null, int columns = 1, double columnGap = 0, double rowGap = 0)
    {
        assert(columns > 0, "dovetail.layout: Grid.columns must be positive");
        this.children = children.dup;
        this.columns = columns;
        this.columnGap = columnGap;
        this.rowGap = rowGap;
    }

    private Rect[] _rects;
    private Size _own;

    /// Measures grid cells and computes row heights.
    override Size measure(Constraints constraints)
    {
        if (children.length == 0)
        {
            _rects = null;
            _own = constraints.constrain(Size(0, 0));
            return _own;
        }
        _rects = new Rect[children.length];
        const size_t colCount = cast(size_t) columns;
        const size_t rows = (children.length + colCount - 1) / colCount;
        const double totalColGaps = columnGap * cast(double)(colCount - 1);
        const bool bounded = constraints.maxWidth != double.infinity;
        double[] colWidths = new double[colCount];
        foreach (c; 0 .. colCount)
            colWidths[c] = 0;
        Size[] sizes = new Size[children.length];
        if (bounded)
        {
            double cell = (constraints.maxWidth - totalColGaps) / cast(double) colCount;
            if (cell < 0)
                cell = 0;
            foreach (i, child; children)
            {
                assert(child !is null, "dovetail.layout: Grid children must not be null");
                sizes[i] = child.measure(Constraints(cell, cell, 0, constraints.maxHeight));
            }
            foreach (c; 0 .. colCount)
                colWidths[c] = cell;
        }
        else
        {
            foreach (i, child; children)
            {
                assert(child !is null, "dovetail.layout: Grid children must not be null");
                sizes[i] = child.measure(Constraints.loose(Size(constraints.maxWidth,
                        constraints.maxHeight)));
                const size_t col = i % colCount;
                if (sizes[i].width > colWidths[col])
                    colWidths[col] = sizes[i].width;
            }
        }
        double[] rowHeights = new double[rows];
        foreach (r; 0 .. rows)
            rowHeights[r] = 0;
        foreach (i; 0 .. children.length)
        {
            const size_t row = i / colCount;
            if (sizes[i].height > rowHeights[row])
                rowHeights[row] = sizes[i].height;
        }
        double ownWidth = totalColGaps;
        foreach (c; 0 .. colCount)
            ownWidth += colWidths[c];
        double ownHeight = rowGap * (rows > 0 ? cast(double)(rows - 1) : 0);
        foreach (h; rowHeights)
            ownHeight += h;
        double[] colX = new double[colCount];
        double cursorX = 0;
        foreach (c; 0 .. colCount)
        {
            colX[c] = cursorX;
            cursorX += colWidths[c] + columnGap;
        }
        double cursorY = 0;
        foreach (row; 0 .. rows)
        {
            foreach (c; 0 .. colCount)
            {
                const size_t index = row * colCount + c;
                if (index >= children.length)
                    break;
                _rects[index] = Rect(colX[c], cursorY, colWidths[c], rowHeights[row]);
            }
            cursorY += rowHeights[row] + rowGap;
        }
        _own = constraints.constrain(Size(ownWidth, ownHeight));
        return _own;
    }

    /// Arranges each child into its grid cell.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        if (_rects is null)
            return;
        foreach (i, child; children)
        {
            const r = _rects[i];
            child.arrange(Rect(rect.x + r.x, rect.y + r.y, r.width, r.height));
        }
    }
}

/**
 * Applies additional minimum/maximum size constraints around a single child.
 */
final class ConstrainedBox : LayoutNode
{
    /// Wrapped child.
    LayoutNode child;
    /// Minimum width.
    double minWidth;
    /// Maximum width.
    double maxWidth;
    /// Minimum height.
    double minHeight;
    /// Maximum height.
    double maxHeight;

    /// Wraps `child` with the given constraint bounds.
    this(LayoutNode child, double minWidth = 0, double maxWidth = double.infinity,
            double minHeight = 0, double maxHeight = double.infinity)
    {
        assert(child !is null, "dovetail.layout: ConstrainedBox requires a child");
        this.child = child;
        this.minWidth = minWidth;
        this.maxWidth = maxWidth;
        this.minHeight = minHeight;
        this.maxHeight = maxHeight;
    }

    /// Measures the child under the combined constraints.
    override Size measure(Constraints constraints)
    {
        double minW = minWidth > constraints.minWidth ? minWidth : constraints.minWidth;
        const double maxW = maxWidth < constraints.maxWidth ? maxWidth : constraints.maxWidth;
        if (minW > maxW)
            minW = maxW;
        double minH = minHeight > constraints.minHeight ? minHeight : constraints.minHeight;
        const double maxH = maxHeight < constraints.maxHeight ? maxHeight : constraints.maxHeight;
        if (minH > maxH)
            minH = maxH;
        const size = child.measure(Constraints(minW, maxW, minH, maxH));
        return constraints.constrain(size);
    }

    /// Arranges the child in the assigned rectangle.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        child.arrange(rect);
    }
}

/**
 * Sizes a child to the given width/height ratio, fitting inside constraints.
 */
final class AspectRatio : LayoutNode
{
    /// Wrapped child.
    LayoutNode child;
    /// Width divided by height; must be positive.
    double ratio;

    /// Wraps `child` at `ratio`.
    this(LayoutNode child, double ratio)
    {
        assert(child !is null, "dovetail.layout: AspectRatio requires a child");
        assert(ratio > 0, "dovetail.layout: AspectRatio.ratio must be positive");
        this.child = child;
        this.ratio = ratio;
    }

    /// Computes the largest box with `ratio` that fits the constraints.
    override Size measure(Constraints constraints)
    {
        double width = constraints.maxWidth;
        double height = constraints.maxHeight;
        if (width == double.infinity && height == double.infinity)
        {
            const natural = child.measure(Constraints.loose(Size(width, height)));
            width = natural.width;
            height = width / ratio;
        }
        else if (width == double.infinity)
        {
            height = constraints.maxHeight;
            width = height * ratio;
        }
        else
        {
            height = width / ratio;
            if (height > constraints.maxHeight)
            {
                height = constraints.maxHeight;
                width = height * ratio;
            }
        }
        const own = constraints.constrain(Size(width, height));
        child.measure(Constraints.tight(own));
        return own;
    }

    /// Arranges the child to fill the computed box.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        child.arrange(rect);
    }
}

/**
 * Adds space around a single child.
 *
 * The child is measured with constraints deflated by the insets; the padding
 * node's size is the child's size plus the insets.
 */
final class Padding : LayoutNode
{
    /// The wrapped child. Must not be null.
    LayoutNode child;
    /// Space added on each side of the child.
    Insets insets;

    /// Wraps `child` with `insets`.
    this(LayoutNode child, Insets insets)
    {
        assert(child !is null, "dovetail.layout: Padding requires a child");
        this.child = child;
        this.insets = insets;
    }

    private Size _childSize;

    /// Measures the child with deflated constraints and adds the insets.
    override Size measure(Constraints constraints)
    {
        _childSize = child.measure(constraints.deflate(insets));
        return constraints.constrain(Size(_childSize.width + insets.horizontal,
                _childSize.height + insets.vertical));
    }

    /// Places the child at the inset offset inside `rect`.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        child.arrange(Rect(rect.x + insets.left, rect.y + insets.top,
                _childSize.width, _childSize.height));
    }
}

/**
 * Positions a single child within the available space according to an
 * {@link Alignment}.
 *
 * When a maximum constraint is bounded the Align fills it on that axis; when
 * it is unbounded Align shrink-wraps the child on that axis. A bounded minimum
 * constraint is still honored.
 */
final class Align : LayoutNode
{
    /// The wrapped child. Must not be null.
    LayoutNode child;
    /// Where to place the child within the Align's box.
    Alignment alignment;

    /// Wraps `child`, aligning it with `alignment` (centered by default).
    this(LayoutNode child, Alignment alignment = Alignment.center)
    {
        assert(child !is null, "dovetail.layout: Align requires a child");
        this.child = child;
        this.alignment = alignment;
    }

    private Size _childSize;

    /// Measures the child loosely and expands to the available bounds.
    override Size measure(Constraints constraints)
    {
        _childSize = child.measure(Constraints.loose(Size(constraints.maxWidth,
                constraints.maxHeight)));
        const double width = constraints.maxWidth == double.infinity
            ? _childSize.width : constraints.maxWidth;
        const double height = constraints.maxHeight == double.infinity
            ? _childSize.height : constraints.maxHeight;
        return constraints.constrain(Size(width, height));
    }

    /// Places the child according to `alignment` inside `rect`.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        const double x = rect.x + (rect.width - _childSize.width) * alignmentX(alignment);
        const double y = rect.y + (rect.height - _childSize.height) * alignmentY(alignment);
        child.arrange(Rect(x, y, _childSize.width, _childSize.height));
    }
}

/**
 * Marks a child of a {@link Flex} as flexible along the main axis.
 *
 * Flex containers divide the remaining main-axis space among their
 * `Expanded` children in proportion to {@link flex}. Outside a Flex an
 * `Expanded` behaves like a transparent wrapper around its child.
 */
final class Expanded : LayoutNode
{
    /// The wrapped child. Must not be null.
    LayoutNode child;
    /// Share of the remaining main-axis space; must be positive.
    double flex;

    /// Wraps `child` with flex factor `flex` (1 by default).
    this(LayoutNode child, double flex = 1)
    {
        assert(child !is null, "dovetail.layout: Expanded requires a child");
        assert(flex > 0, "dovetail.layout: Expanded flex must be positive");
        this.child = child;
        this.flex = flex;
    }

    /// Forwards measurement to the child.
    override Size measure(Constraints constraints)
    {
        return child.measure(constraints);
    }

    /// Forwards arrangement to the child.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        child.arrange(rect);
    }
}

/**
 * Lays out children sequentially along one axis, with optional gaps, flexible
 * children, and alignment. Use {@link Row} or {@link Column}.
 */
abstract class Flex : LayoutNode
{
    /// Children in layout order. Must not contain null entries.
    LayoutNode[] children;
    /// Fixed gap in logical pixels between adjacent children. Must be >= 0.
    double gap;
    /// How free main-axis space is distributed.
    MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start;
    /// How each child is placed on the cross axis.
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.start;
    /// Whether the container fills the bounded main axis or shrink-wraps it.
    MainAxisSize mainAxisSize = MainAxisSize.max;

    private Axis _axis;
    private Size[] _childSizes;

    /// Base constructor used by {@link Row} and {@link Column}.
    protected this(Axis axis, LayoutNode[] children = null, double gap = 0)
    {
        assert(gap >= 0, "dovetail.layout: gap must be non-negative");
        _axis = axis;
        this.children = children.dup;
        this.gap = gap;
    }

    /// The main axis direction (set by the concrete subclass).
    @property Axis axis() const
    {
        return _axis;
    }

    /// Measures non-flex children, allocates remaining space to `Expanded`
    /// children, and computes the container size.
    override Size measure(Constraints constraints)
    {
        assert(gap >= 0, "dovetail.layout: gap must be non-negative");

        const size_t count = children.length;
        _childSizes = new Size[count];
        if (count == 0)
        {
            const double emptyMain = mainAxisSize == MainAxisSize.max && mainMax(constraints,
                    _axis) != double.infinity ? mainMax(constraints,
                    _axis) : mainMin(constraints, _axis);
            return constraints.constrain(fromMainCross(_axis, emptyMain,
                    crossMin(constraints, _axis)));
        }

        const double maxMain = mainMax(constraints, _axis);
        const double minMain = mainMin(constraints, _axis);
        const double maxCross = crossMax(constraints, _axis);
        const double minCross = crossMin(constraints, _axis);
        const bool stretch = crossAxisAlignment == CrossAxisAlignment.stretch
            && maxCross != double.infinity;

        double fixedMain = 0;
        double maxChildCross = 0;
        double totalFlex = 0;

        // Pass 1: non-flex children get an unbounded main axis so they report
        // their natural size. Cross-axis constraints are loose, or tight when
        // stretching is active and the cross axis is bounded.
        foreach (i, child; children)
        {
            assert(child !is null, "dovetail.layout: Flex children must not be null");
            auto expanded = cast(Expanded) child;
            if (expanded !is null)
            {
                totalFlex += expanded.flex;
                continue;
            }
            const childConstraints = mainCrossConstraints(_axis, 0,
                    double.infinity, stretch ? maxCross : 0, maxCross);
            const childSize = child.measure(childConstraints);
            _childSizes[i] = childSize;
            fixedMain += mainOf(childSize, _axis);
            if (crossOf(childSize, _axis) > maxChildCross)
                maxChildCross = crossOf(childSize, _axis);
        }

        const double totalGaps = gap * (count - 1);
        double remaining = 0;
        if (totalFlex > 0 && maxMain != double.infinity)
        {
            remaining = maxMain - fixedMain - totalGaps;
            if (remaining < 0)
                remaining = 0;
        }

        // Pass 2: flexible children receive a tight main-axis share of the
        // remaining space, proportional to their flex factor.
        double totalMain = fixedMain + totalGaps;
        foreach (i, child; children)
        {
            auto expanded = cast(Expanded) child;
            if (expanded is null)
                continue;
            const double share = totalFlex > 0 ? remaining * (expanded.flex / totalFlex) : 0;
            const childConstraints = mainCrossConstraints(_axis, share, share,
                    stretch ? maxCross : 0, maxCross);
            const childSize = expanded.child.measure(childConstraints);
            _childSizes[i] = childSize;
            totalMain += mainOf(childSize, _axis);
            if (crossOf(childSize, _axis) > maxChildCross)
                maxChildCross = crossOf(childSize, _axis);
        }

        double mainSize;
        if (mainAxisSize == MainAxisSize.max && maxMain != double.infinity)
            mainSize = maxMain;
        else
            mainSize = totalMain;
        if (mainSize < minMain)
            mainSize = minMain;
        if (mainSize > maxMain)
            mainSize = maxMain;

        double crossSize;
        if (stretch)
            crossSize = maxCross;
        else
            crossSize = maxChildCross > minCross ? maxChildCross : minCross;
        if (crossSize > maxCross)
            crossSize = maxCross;
        if (crossSize < minCross)
            crossSize = minCross;

        return constraints.constrain(fromMainCross(_axis, mainSize, crossSize));
    }

    /// Places each child along the main axis according to alignment and gap.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        const size_t count = children.length;
        if (count == 0)
            return;

        const double mainSize = _axis == Axis.horizontal ? rect.width : rect.height;
        const double crossSize = _axis == Axis.horizontal ? rect.height : rect.width;

        double totalMain = gap * (count - 1);
        foreach (size; _childSizes)
            totalMain += mainOf(size, _axis);

        double free = mainSize - totalMain;
        if (free < 0)
            free = 0;

        double leading = 0;
        double between = gap;
        final switch (mainAxisAlignment)
        {
        case MainAxisAlignment.start:
            break;
        case MainAxisAlignment.center:
            leading = free / 2;
            break;
        case MainAxisAlignment.end:
            leading = free;
            break;
        case MainAxisAlignment.spaceBetween:
            if (count > 1)
                between = gap + free / (count - 1);
            break;
        case MainAxisAlignment.spaceAround:
            between = gap + free / count;
            leading = free / (2.0 * count);
            break;
        case MainAxisAlignment.spaceEvenly:
            between = gap + free / (count + 1);
            leading = free / (count + 1);
            break;
        }

        double cursor = leading;
        foreach (i, child; children)
        {
            const childSize = _childSizes[i];
            const double childMain = mainOf(childSize, _axis);
            const double childCross = crossOf(childSize, _axis);
            double crossPosition;
            final switch (crossAxisAlignment)
            {
            case CrossAxisAlignment.start:
            case CrossAxisAlignment.stretch:
                crossPosition = 0;
                break;
            case CrossAxisAlignment.center:
                crossPosition = (crossSize - childCross) / 2;
                break;
            case CrossAxisAlignment.end:
                crossPosition = crossSize - childCross;
                break;
            }

            const double mainOrigin = (_axis == Axis.horizontal ? rect.x : rect.y) + cursor;
            const double crossOrigin = (_axis == Axis.horizontal ? rect.y : rect.x) + crossPosition;
            const Rect childRect = _axis == Axis.horizontal ? Rect(mainOrigin, crossOrigin, childSize.width,
                    childSize.height) : Rect(crossOrigin, mainOrigin,
                    childSize.width, childSize.height);
            child.arrange(childRect);
            cursor += childMain + between;
        }
    }
}

/// A {@link Flex} container laid out left to right.
final class Row : Flex
{
    /// Creates a horizontal flex container. `gap` is the space between children.
    this(LayoutNode[] children = null, double gap = 0)
    {
        super(Axis.horizontal, children, gap);
    }
}

/// A {@link Flex} container laid out top to bottom.
final class Column : Flex
{
    /// Creates a vertical flex container. `gap` is the space between children.
    this(LayoutNode[] children = null, double gap = 0)
    {
        super(Axis.vertical, children, gap);
    }
}

/**
 * Overlays children on top of each other.
 *
 * With `fit == StackFit.loose` each child keeps its natural size and is
 * placed by `alignment`; the stack shrink-wraps the largest child unless its
 * constraints force a larger size. With `fit == StackFit.expand` the stack
 * fills the available bounds when bounded and every child is measured and
 * arranged at the stack's full size.
 */
final class Stack : LayoutNode
{
    /// Children in paint order (first is at the bottom). Must not contain nulls.
    LayoutNode[] children;
    /// Placement for children when `fit` is loose.
    Alignment alignment = Alignment.topLeft;
    /// Sizing policy for children.
    StackFit fit = StackFit.loose;

    /// Creates a stack of `children`.
    this(LayoutNode[] children = null)
    {
        this.children = children.dup;
    }

    private Size[] _childSizes;

    /// Measures all children and resolves the stack size.
    override Size measure(Constraints constraints)
    {
        const size_t count = children.length;
        _childSizes = new Size[count];
        Size largest;
        foreach (i, child; children)
        {
            assert(child !is null, "dovetail.layout: Stack children must not be null");
            const childSize = child.measure(Constraints.loose(Size(constraints.maxWidth,
                    constraints.maxHeight)));
            _childSizes[i] = childSize;
            if (childSize.width > largest.width)
                largest.width = childSize.width;
            if (childSize.height > largest.height)
                largest.height = childSize.height;
        }

        Size own;
        if (fit == StackFit.expand && constraints.maxWidth != double.infinity
                && constraints.maxHeight != double.infinity)
            own = constraints.constrain(Size(constraints.maxWidth, constraints.maxHeight));
        else
            own = constraints.constrain(largest);

        if (fit == StackFit.expand)
        {
            const tight = Constraints.tight(own);
            foreach (i, child; children)
                _childSizes[i] = child.measure(tight);
        }
        return own;
    }

    /// Arranges children aligned (loose) or filling the stack (expand).
    override void arrange(Rect rect)
    {
        setBounds(rect);
        foreach (i, child; children)
        {
            if (fit == StackFit.expand)
            {
                child.arrange(rect);
                continue;
            }
            const childSize = _childSizes[i];
            const double x = rect.x + (rect.width - childSize.width) * alignmentX(alignment);
            const double y = rect.y + (rect.height - childSize.height) * alignmentY(alignment);
            child.arrange(Rect(x, y, childSize.width, childSize.height));
        }
    }
}

/**
 * A single-child scroll viewport.
 *
 * The child is measured with an unbounded main axis and laid out at its full
 * content size, shifted by the clamped {@link scrollOffset} along the scroll
 * axis. The viewport fills any bounded axis and shrink-wraps an unbounded one.
 * Clipping is the renderer/runtime's responsibility (from M4/M5); after
 * `measure`, `scrollOffset` is clamped against the scrollable extent in
 * `_clampedOffset` and `scrollOffset` itself is left untouched.
 */
final class Scroll : LayoutNode
{
    /// The scrollable child. Must not be null.
    LayoutNode child;
    /// Direction in which content scrolls.
    Axis axis;
    /// Requested scroll offset in logical pixels along `axis` (0 shows the
    /// start). Clamped internally to the scrollable range.
    double scrollOffset = 0;

    /// Wraps `child` in a scroll viewport along `axis` (vertical by default).
    this(LayoutNode child, Axis axis = Axis.vertical)
    {
        assert(child !is null, "dovetail.layout: Scroll requires a child");
        this.child = child;
        this.axis = axis;
    }

    /// Viewport extent along `axis` measured in the latest layout pass.
    double viewportExtent = 0;
    /// Content extent along `axis` measured in the latest layout pass.
    double contentExtent = 0;
    /// Maximum scroll offset (`max(0, contentExtent - viewportExtent)`).
    double maxOffset = 0;

    private Size _childSize;
    private double _clampedOffset;

    /// The offset actually used by the most recent measure/arrange (clamped).
    @property double clampedScrollOffset() const
    {
        return _clampedOffset;
    }

    /// The measured size of the scrollable content.
    @property Size contentSize() const
    {
        return _childSize;
    }

    /// Measures the child with an unbounded scroll axis and resolves the viewport.
    override Size measure(Constraints constraints)
    {
        const childConstraints = axis == Axis.vertical ? Constraints(0, constraints.maxWidth, 0,
                double.infinity) : Constraints(0, double.infinity, 0, constraints.maxHeight);
        _childSize = child.measure(childConstraints);
        const double width = constraints.maxWidth != double.infinity
            ? constraints.maxWidth : _childSize.width;
        const double height = constraints.maxHeight != double.infinity
            ? constraints.maxHeight : _childSize.height;
        const own = constraints.constrain(Size(width, height));

        const double viewportMain = axis == Axis.vertical ? own.height : own.width;
        const double contentMain = axis == Axis.vertical ? _childSize.height : _childSize.width;
        viewportExtent = viewportMain;
        contentExtent = contentMain;
        maxOffset = contentMain > viewportMain ? contentMain - viewportMain : 0;
        _clampedOffset = scrollOffset < 0 ? 0 : (scrollOffset > maxOffset ? maxOffset : scrollOffset);
        return own;
    }

    /// Arranges the child shifted by the clamped scroll offset.
    override void arrange(Rect rect)
    {
        setBounds(rect);
        const double childX = axis == Axis.horizontal ? rect.x - _clampedOffset : rect.x;
        const double childY = axis == Axis.vertical ? rect.y - _clampedOffset : rect.y;
        child.arrange(Rect(childX, childY, _childSize.width, _childSize.height));
    }
}

/**
 * A layout leaf that measures a string through a {@link TextMeasurer}.
 *
 * Placeholder until the full shaped-text subsystem lands in M4; layout code
 * only relies on `TextMeasurer`.
 */
final class TextBlock : LayoutNode
{
    /// Measurer used to size the text. Must not be null.
    TextMeasurer measurer;
    /// The text to measure.
    string text;

    /// Creates a text block measured by `measurer`.
    this(TextMeasurer measurer, string text)
    {
        assert(measurer !is null, "dovetail.layout: TextBlock requires a measurer");
        this.measurer = measurer;
        this.text = text;
    }

    /// Returns the measurer's size clamped by `constraints`.
    override Size measure(Constraints constraints)
    {
        return constraints.constrain(measurer.measure(text, constraints.maxWidth));
    }

    /// Stores the assigned rectangle; measurement is entirely delegated.
    override void arrange(Rect rect)
    {
        setBounds(rect);
    }
}

// Axis helpers.

private double mainOf(Size s, Axis axis) @safe
{
    return axis == Axis.horizontal ? s.width : s.height;
}

private double crossOf(Size s, Axis axis) @safe
{
    return axis == Axis.horizontal ? s.height : s.width;
}

private Size fromMainCross(Axis axis, double main, double cross) @safe
{
    return axis == Axis.horizontal ? Size(main, cross) : Size(cross, main);
}

private double mainMin(const Constraints c, Axis axis) @safe
{
    return axis == Axis.horizontal ? c.minWidth : c.minHeight;
}

private double mainMax(const Constraints c, Axis axis) @safe
{
    return axis == Axis.horizontal ? c.maxWidth : c.maxHeight;
}

private double crossMin(const Constraints c, Axis axis) @safe
{
    return axis == Axis.horizontal ? c.minHeight : c.minWidth;
}

private double crossMax(const Constraints c, Axis axis) @safe
{
    return axis == Axis.horizontal ? c.maxHeight : c.maxWidth;
}

private Constraints mainCrossConstraints(Axis axis, double minMain,
        double maxMain, double minCross, double maxCross) @safe
{
    return axis == Axis.horizontal ? Constraints(minMain, maxMain, minCross,
            maxCross) : Constraints(minCross, maxCross, minMain, maxMain);
}

private double alignmentX(Alignment alignment) @safe
{
    final switch (alignment)
    {
    case Alignment.topLeft:
    case Alignment.centerLeft:
    case Alignment.bottomLeft:
        return 0;
    case Alignment.topCenter:
    case Alignment.center:
    case Alignment.bottomCenter:
        return 0.5;
    case Alignment.topRight:
    case Alignment.centerRight:
    case Alignment.bottomRight:
        return 1;
    }
    assert(false);
}

private double alignmentY(Alignment alignment) @safe
{
    final switch (alignment)
    {
    case Alignment.topLeft:
    case Alignment.topCenter:
    case Alignment.topRight:
        return 0;
    case Alignment.centerLeft:
    case Alignment.center:
    case Alignment.centerRight:
        return 0.5;
    case Alignment.bottomLeft:
    case Alignment.bottomCenter:
    case Alignment.bottomRight:
        return 1;
    }
    assert(false);
}

version (unittest)
{
    private Size layoutLoose(LayoutNode node, double maxWidth, double maxHeight)
    {
        const size = node.measure(Constraints.loose(Size(maxWidth, maxHeight)));
        node.arrange(Rect(0, 0, size.width, size.height));
        return size;
    }

    private Size layoutTight(LayoutNode node, double width, double height)
    {
        const size = node.measure(Constraints.tight(Size(width, height)));
        node.arrange(Rect(0, 0, size.width, size.height));
        return size;
    }

    private bool approx(double actual, double expected, double epsilon = 1e-9)
    {
        const double diff = actual - expected;
        return diff < epsilon && diff > -epsilon;
    }
}

unittest
{
    // SizedBox respects loose and tight constraints.
    auto box = new SizedBox(50, 30);
    assert(layoutLoose(box, 200, 200) == Size(50, 30));
    assert(box.bounds == Rect(0, 0, 50, 30));
    assert(layoutLoose(box, 20, 20) == Size(20, 20));
    assert(layoutTight(box, 100, 80) == Size(100, 80));
    assert(box.bounds == Rect(0, 0, 100, 80));
    assert(SizedBox.square(12).measure(Constraints()) == Size(12, 12));
    assert(SizedBox.square(12).bounds == Rect(0, 0, 0, 0));

    // Padding adds insets around the child and deflates constraints.
    auto child = new SizedBox(40, 20);
    auto padded = new Padding(child, Insets(10, 5, 20, 15));
    assert(layoutLoose(padded, 200, 200) == Size(70, 40));
    assert(padded.bounds == Rect(0, 0, 70, 40));
    assert(child.bounds == Rect(10, 5, 40, 20));

    // Requested size larger than the remaining space is clamped.
    assert(layoutLoose(padded, 50, 30) == Size(50, 30));
    assert(child.bounds == Rect(10, 5, 20, 10));

    // Tight constraints propagate through padding.
    auto tightChild = new SizedBox(10, 10);
    auto paddedTight = new Padding(tightChild, Insets(5, 5, 5, 5));
    assert(layoutTight(paddedTight, 100, 50) == Size(100, 50));
    assert(tightChild.bounds == Rect(5, 5, 90, 40));
}

unittest
{
    // Align fills bounded space and centers by default.
    auto child = new SizedBox(40, 20);
    auto aligned = new Align(child);
    assert(layoutLoose(aligned, 200, 100) == Size(200, 100));
    assert(child.bounds == Rect(80, 40, 40, 20));

    assert(layoutTight(aligned, 100, 50) == Size(100, 50));
    assert(child.bounds == Rect(30, 15, 40, 20));

    // Unbounded axes shrink-wrap the child.
    auto wrapped = new Align(new SizedBox(30, 10), Alignment.bottomRight);
    assert(wrapped.measure(Constraints()) == Size(30, 10));
    wrapped.arrange(Rect(0, 0, 30, 10));
    assert(wrapped.bounds == Rect(0, 0, 30, 10));

    // Every alignment maps to the expected point in a 100x100 box.
    auto probe = new SizedBox(20, 10);
    auto box = new Align(probe, Alignment.topLeft);
    const positions = [
        [0.0, 0.0], [40.0, 0.0], [80.0, 0.0], [0.0, 45.0], [40.0, 45.0],
        [80.0, 45.0], [0.0, 90.0], [40.0, 90.0], [80.0, 90.0],
    ];
    foreach (i, alignment; [
        Alignment.topLeft, Alignment.topCenter, Alignment.topRight,
        Alignment.centerLeft, Alignment.center, Alignment.centerRight,
        Alignment.bottomLeft, Alignment.bottomCenter, Alignment.bottomRight,
    ])
    {
        box.alignment = alignment;
        assert(layoutTight(box, 100, 100) == Size(100, 100));
        assert(probe.bounds == Rect(positions[i][0], positions[i][1], 20, 10));
    }

    // Minimum constraints are honored when shrinking.
    auto minAligned = new Align(new SizedBox(5, 5), Alignment.center);
    const size = minAligned.measure(Constraints(50, 100, 30, 100));
    assert(size == Size(100, 100));
    minAligned.arrange(Rect(0, 0, size.width, size.height));
    assert(minAligned.bounds == Rect(0, 0, 100, 100));
}

unittest
{
    // Row: main-axis alignments in a 200x40 tight box with children 20x10,
    // 30x20, 50x30 (total main = 100, free = 100).
    LayoutNode[] makeChildren()
    {
        return [new SizedBox(20, 10), new SizedBox(30, 20), new SizedBox(50, 30)];
    }

    auto row = new Row(makeChildren());
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(row.bounds == Rect(0, 0, 200, 40));
    assert(row.children[0].bounds == Rect(0, 0, 20, 10));
    assert(row.children[1].bounds == Rect(20, 0, 30, 20));
    assert(row.children[2].bounds == Rect(50, 0, 50, 30));
    assert(row.axis == Axis.horizontal);

    // gap adds fixed spacing between children.
    auto gapped = new Row(makeChildren(), 10);
    assert(layoutTight(gapped, 200, 40) == Size(200, 40));
    assert(gapped.children[0].bounds == Rect(0, 0, 20, 10));
    assert(gapped.children[1].bounds == Rect(30, 0, 30, 20));
    assert(gapped.children[2].bounds == Rect(70, 0, 50, 30));

    // center: leading = free / 2.
    row.mainAxisAlignment = MainAxisAlignment.center;
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(row.children[0].bounds == Rect(50, 0, 20, 10));
    assert(row.children[1].bounds == Rect(70, 0, 30, 20));
    assert(row.children[2].bounds == Rect(100, 0, 50, 30));

    // end: leading = free.
    row.mainAxisAlignment = MainAxisAlignment.end;
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(row.children[0].bounds == Rect(100, 0, 20, 10));
    assert(row.children[1].bounds == Rect(120, 0, 30, 20));
    assert(row.children[2].bounds == Rect(150, 0, 50, 30));

    // spaceBetween: free / (n - 1) between children.
    row.mainAxisAlignment = MainAxisAlignment.spaceBetween;
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(row.children[0].bounds == Rect(0, 0, 20, 10));
    assert(row.children[1].bounds == Rect(70, 0, 30, 20));
    assert(row.children[2].bounds == Rect(150, 0, 50, 30));

    // spaceAround: free / (2n) leading, free / n between.
    row.mainAxisAlignment = MainAxisAlignment.spaceAround;
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(approx(row.children[0].bounds.x, 100.0 / 6));
    assert(approx(row.children[1].bounds.x, 100.0 / 6 + 20 + 100.0 / 3));
    assert(approx(row.children[2].bounds.x, 100.0 / 6 + 20 + 100.0 / 3 + 30 + 100.0 / 3));
    assert(approx(row.children[2].bounds.right, 200.0 - 100.0 / 6));

    // spaceEvenly: free / (n + 1) leading and between.
    row.mainAxisAlignment = MainAxisAlignment.spaceEvenly;
    assert(layoutTight(row, 200, 40) == Size(200, 40));
    assert(row.children[0].bounds == Rect(25, 0, 20, 10));
    assert(row.children[1].bounds == Rect(70, 0, 30, 20));
    assert(row.children[2].bounds == Rect(125, 0, 50, 30));

    // gap composes with free-space distribution.
    gapped.mainAxisAlignment = MainAxisAlignment.spaceBetween;
    assert(layoutTight(gapped, 200, 40) == Size(200, 40));
    assert(gapped.children[0].bounds == Rect(0, 0, 20, 10));
    assert(gapped.children[1].bounds == Rect(70, 0, 30, 20));
    assert(gapped.children[2].bounds == Rect(150, 0, 50, 30));
}

unittest
{
    // Row cross-axis alignments with children of heights 10 and 30.
    auto row = new Row([new SizedBox(10, 10), new SizedBox(10, 30)]);
    row.mainAxisAlignment = MainAxisAlignment.start;
    row.crossAxisAlignment = CrossAxisAlignment.start;
    assert(layoutTight(row, 100, 50) == Size(100, 50));
    assert(row.children[0].bounds == Rect(0, 0, 10, 10));
    assert(row.children[1].bounds == Rect(10, 0, 10, 30));

    row.crossAxisAlignment = CrossAxisAlignment.center;
    assert(layoutTight(row, 100, 50) == Size(100, 50));
    assert(row.children[0].bounds == Rect(0, 20, 10, 10));
    assert(row.children[1].bounds == Rect(10, 10, 10, 30));

    row.crossAxisAlignment = CrossAxisAlignment.end;
    assert(layoutTight(row, 100, 50) == Size(100, 50));
    assert(row.children[0].bounds == Rect(0, 40, 10, 10));
    assert(row.children[1].bounds == Rect(10, 20, 10, 30));

    row.crossAxisAlignment = CrossAxisAlignment.stretch;
    assert(layoutTight(row, 100, 50) == Size(100, 50));
    assert(row.children[0].bounds == Rect(0, 0, 10, 50));
    assert(row.children[1].bounds == Rect(10, 0, 10, 50));

    // mainAxisSize.min shrink-wraps on the main axis and uses the tallest child on the cross axis.
    row.crossAxisAlignment = CrossAxisAlignment.center;
    row.mainAxisSize = MainAxisSize.min;
    assert(layoutLoose(row, 100, 50) == Size(20, 30));
    assert(row.bounds == Rect(0, 0, 20, 30));
    assert(row.children[0].bounds == Rect(0, 10, 10, 10));
    assert(row.children[1].bounds == Rect(10, 0, 10, 30));

    // Tight minimum constraints still dominate a shrinking Row.
    assert(layoutTight(row, 100, 50) == Size(100, 50));

    // Empty Row fills a bounded main axis when mainAxisSize is max.
    auto empty = new Row();
    assert(layoutLoose(empty, 150, 80) == Size(150, 0));
    empty.mainAxisSize = MainAxisSize.min;
    assert(layoutLoose(empty, 150, 80) == Size(0, 0));
    assert(layoutTight(empty, 150, 80) == Size(150, 80));
}

unittest
{
    // Column: vertical main axis, gap, center/center alignment.
    auto col = new Column([new SizedBox(20, 20), new SizedBox(40, 30)], 5);
    col.mainAxisAlignment = MainAxisAlignment.center;
    col.crossAxisAlignment = CrossAxisAlignment.center;
    assert(col.axis == Axis.vertical);
    // total main = 50 + 5 = 55; free = 145; leading = 72.5.
    assert(layoutTight(col, 100, 200) == Size(100, 200));
    assert(col.children[0].bounds == Rect(40, 72.5, 20, 20));
    assert(col.children[1].bounds == Rect(30, 97.5, 40, 30));

    // Column with stretch forces children to the container width.
    auto stretched = new Column([new SizedBox(10, 10), new SizedBox(20, 15)]);
    stretched.crossAxisAlignment = CrossAxisAlignment.stretch;
    assert(layoutTight(stretched, 120, 100) == Size(120, 100));
    assert(stretched.children[0].bounds == Rect(0, 0, 120, 10));
    assert(stretched.children[1].bounds == Rect(0, 10, 120, 15));

    // mainAxisSize.min shrink-wraps vertically.
    stretched.mainAxisSize = MainAxisSize.min;
    stretched.crossAxisAlignment = CrossAxisAlignment.start;
    assert(layoutLoose(stretched, 120, 100) == Size(20, 25));
    assert(stretched.children[0].bounds == Rect(0, 0, 10, 10));
    assert(stretched.children[1].bounds == Rect(0, 10, 20, 15));
}

unittest
{
    // Expanded children share the remaining main-axis space.
    auto first = new SizedBox(20, 10);
    auto fill = new SizedBox(0, 10);
    auto last = new SizedBox(20, 10);
    auto row = new Row([first, new Expanded(fill), last], 10);
    assert(layoutTight(row, 200, 50) == Size(200, 50));
    assert(first.bounds == Rect(0, 0, 20, 10));
    assert(fill.bounds == Rect(30, 0, 140, 10));
    assert(last.bounds == Rect(180, 0, 20, 10));

    // Proportional flex factors.
    auto a = new SizedBox(0, 0);
    auto b = new SizedBox(0, 0);
    auto ratio = new Row([new Expanded(a, 1), new Expanded(b, 2)]);
    assert(layoutTight(ratio, 300, 10) == Size(300, 10));
    assert(a.bounds == Rect(0, 0, 100, 0));
    assert(b.bounds == Rect(100, 0, 200, 0));

    // Column with a flexible child.
    auto top = new SizedBox(10, 20);
    auto middle = new SizedBox(10, 0);
    auto bottom = new SizedBox(10, 30);
    auto col = new Column([top, new Expanded(middle), bottom], 5);
    assert(layoutTight(col, 80, 200) == Size(80, 200));
    assert(top.bounds == Rect(0, 0, 10, 20));
    assert(middle.bounds == Rect(0, 25, 10, 140));
    assert(bottom.bounds == Rect(0, 170, 10, 30));

    // Unbounded main axis gives flexible children no space.
    auto flexible = new SizedBox(0, 0);
    auto unbounded = new Row([new SizedBox(20, 10), new Expanded(flexible)]);
    assert(layoutLoose(unbounded, double.infinity, 50) == Size(20, 10));
    assert(flexible.bounds == Rect(20, 0, 0, 0));

    // Expanded works transparently outside a Flex.
    auto standalone = new Expanded(new SizedBox(12, 8));
    assert(layoutLoose(standalone, 100, 100) == Size(12, 8));
    assert(standalone.bounds == Rect(0, 0, 12, 8));

    // Free space below the minimum constraint goes to alignment, and
    // shrinking mainAxisSize still respects tight minimums.
    auto mini = new Row([new Expanded(new SizedBox(0, 0))]);
    mini.mainAxisSize = MainAxisSize.min;
    assert(layoutTight(mini, 100, 20) == Size(100, 20));
}

unittest
{
    // Nested layout coordinates compose correctly.
    auto inner = new SizedBox(10, 10);
    auto padded = new Padding(inner, Insets.all(5));
    auto sibling = new SizedBox(20, 20);
    auto row = new Row([padded, sibling], 4);
    assert(layoutTight(row, 100, 60) == Size(100, 60));
    assert(padded.bounds == Rect(0, 0, 20, 20));
    assert(inner.bounds == Rect(5, 5, 10, 10));
    assert(sibling.bounds == Rect(24, 0, 20, 20));

    // Root arranged at a non-zero origin shifts descendants.
    const size = row.measure(Constraints.tight(Size(100, 60)));
    row.arrange(Rect(10, 20, size.width, size.height));
    assert(row.bounds == Rect(10, 20, 100, 60));
    assert(padded.bounds == Rect(10, 20, 20, 20));
    assert(inner.bounds == Rect(15, 25, 10, 10));
    assert(sibling.bounds == Rect(34, 20, 20, 20));
}

unittest
{
    // Stack: loose fit shrink-wraps the largest child and aligns children.
    auto first = new SizedBox(40, 20);
    auto second = new SizedBox(10, 50);
    auto stack = new Stack([first, second]);
    stack.alignment = Alignment.center;
    assert(layoutLoose(stack, 200, 200) == Size(40, 50));
    assert(first.bounds == Rect(0, 15, 40, 20));
    assert(second.bounds == Rect(15, 0, 10, 50));

    // Tight constraints expand the stack box; children stay at natural size.
    assert(layoutTight(stack, 100, 100) == Size(100, 100));
    assert(first.bounds == Rect(30, 40, 40, 20));
    assert(second.bounds == Rect(45, 25, 10, 50));

    // StackFit.expand forces every child to fill the stack.
    auto a = new SizedBox(10, 10);
    auto b = new SizedBox(20, 20);
    auto expandedStack = new Stack([a, b]);
    expandedStack.fit = StackFit.expand;
    assert(layoutTight(expandedStack, 200, 100) == Size(200, 100));
    assert(a.bounds == Rect(0, 0, 200, 100));
    assert(b.bounds == Rect(0, 0, 200, 100));

    assert(layoutLoose(expandedStack, 300, 300) == Size(300, 300));
    assert(a.bounds == Rect(0, 0, 300, 300));

    // Empty stack: shrink-wraps unless expand fills bounded space.
    auto empty = new Stack();
    assert(layoutLoose(empty, 80, 60) == Size(0, 0));
    empty.fit = StackFit.expand;
    assert(layoutLoose(empty, 80, 60) == Size(80, 60));
}

unittest
{
    // Vertical scroll: content is laid out at full height and shifted by the
    // clamped offset.
    auto content = new SizedBox(100, 500);
    auto scroll = new Scroll(content);
    assert(scroll.axis == Axis.vertical);

    assert(layoutTight(scroll, 200, 150) == Size(200, 150));
    assert(scroll.bounds == Rect(0, 0, 200, 150));
    assert(scroll.contentSize == Size(100, 500));
    assert(scroll.clampedScrollOffset == 0);
    assert(content.bounds == Rect(0, 0, 100, 500));

    scroll.scrollOffset = 100;
    assert(layoutTight(scroll, 200, 150) == Size(200, 150));
    assert(scroll.clampedScrollOffset == 100);
    assert(content.bounds == Rect(0, -100, 100, 500));

    // Overshooting clamps to content - viewport.
    scroll.scrollOffset = 1000;
    assert(layoutTight(scroll, 200, 150) == Size(200, 150));
    assert(scroll.clampedScrollOffset == 350);
    assert(content.bounds == Rect(0, -350, 100, 500));

    // Negative offsets clamp to zero.
    scroll.scrollOffset = -20;
    assert(layoutTight(scroll, 200, 150) == Size(200, 150));
    assert(scroll.clampedScrollOffset == 0);
    assert(content.bounds == Rect(0, 0, 100, 500));

    // Short content cannot scroll.
    auto shortContent = new SizedBox(80, 40);
    auto shortScroll = new Scroll(shortContent);
    shortScroll.scrollOffset = 50;
    assert(layoutTight(shortScroll, 200, 150) == Size(200, 150));
    assert(shortScroll.clampedScrollOffset == 0);
    assert(shortContent.bounds == Rect(0, 0, 80, 40));

    // Unbounded viewport shrink-wraps the content.
    assert(shortScroll.measure(Constraints()) == Size(80, 40));

    // Horizontal scroll shifts only horizontally.
    auto wideContent = new SizedBox(600, 40);
    auto horizontal = new Scroll(wideContent, Axis.horizontal);
    horizontal.scrollOffset = 250;
    assert(layoutTight(horizontal, 200, 100) == Size(200, 100));
    assert(horizontal.clampedScrollOffset == 250);
    assert(horizontal.contentSize == Size(600, 40));
    assert(wideContent.bounds == Rect(-250, 0, 600, 40));
}

unittest
{
    // Text measurement is pluggable through TextMeasurer.
    static final class FakeMeasurer : TextMeasurer
    {
        int calls;

        Size measure(string text, double maxWidth)
        {
            calls++;
            const double naturalWidth = text.length * 10.0;
            if (naturalWidth > maxWidth)
                return Size(maxWidth, 40);
            return Size(naturalWidth, 20);
        }
    }

    auto measurer = new FakeMeasurer();
    auto text = new TextBlock(measurer, "hello");
    assert(layoutLoose(text, 100, 100) == Size(50, 20));
    assert(text.bounds == Rect(0, 0, 50, 20));
    assert(measurer.calls == 1);

    // Wrapping constrained width grows the height.
    assert(layoutLoose(text, 30, 100) == Size(30, 40));
    assert(text.bounds == Rect(0, 0, 30, 40));

    // Parent max height still clamps the final size.
    assert(layoutLoose(text, 30, 10) == Size(30, 10));

    // Text participates in Flex layout like any other node.
    auto suffix = new SizedBox(10, 10);
    auto row = new Row([text, suffix], 5);
    assert(layoutTight(row, 100, 50) == Size(100, 50));
    assert(text.bounds == Rect(0, 0, 50, 20));
    assert(suffix.bounds == Rect(55, 0, 10, 10));
}
