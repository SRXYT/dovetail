/**
 * Text subsystem: font loading, HarfBuzz shaping, FreeType glyph
 * rasterization, and basic line breaking.
 *
 * `FontFace` loads a font once for both HarfBuzz (shaping) and FreeType
 * (rasterization); `shapeText` turns a string plus a {@link TextStyle} into a
 * {@link ShapedText} with glyph IDs positioned in logical pixels. Renderers
 * consume shaped glyphs (never raw strings) and ask the face to rasterize
 * individual glyphs into coverage bitmaps.
 *
 * M4 line breaking is greedy word wrapping on ASCII spaces with hard breaks
 * inside over-long words and explicit `\n` newlines; full Unicode line-break
 * rules (UAX #14) are out of scope for 0.1. Text is shaped left-to-right with
 * HarfBuzz's default script/direction guessing.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.text;

import dovetail.internal.c.freetype;
import dovetail.internal.c.harfbuzz;
import std.file : exists;
import std.format : format;
import std.string : indexOf, toStringz;
import std.utf : decode;

/// Error raised when a font cannot be loaded or shaped/rasterized.
final class TextException : Exception
{
    /// Creates a text exception with `message`.
    this(string message, string file = __FILE__, size_t line = __LINE__, Throwable next = null) @safe
    {
        super(message, file, line, next);
    }
}

/// A rasterized glyph coverage bitmap (8-bit alpha) and its placement
/// relative to the pen position on the baseline.
struct GlyphBitmap
{
    /// Bitmap width in pixels (0 for empty glyphs such as spaces).
    int width;
    /// Bitmap height in pixels.
    int height;
    /// Left bearing: bitmap left edge relative to the pen x position.
    int left;
    /// Top bearing: bitmap top edge relative to the baseline (positive up).
    int top;
    /// Row-major 8-bit coverage, `width * height` bytes (empty if width or
    /// height is zero).
    ubyte[] coverage;
}

/// Font weight requested from a {@link FontBook}.
enum FontWeight
{
    /// Normal text weight.
    regular,
    /// Slightly heavier than regular.
    medium,
    /// Demibold / semibold emphasis.
    semibold,
    /// Bold emphasis.
    bold,
}

/// Font slant requested from a {@link FontBook}.
enum FontStyle
{
    /// Upright glyphs.
    normal,
    /// Italic glyphs.
    italic,
}

/**
 * TextStyle selects the font face, size (in logical pixels), weight, and
 * slant for shaping. `font` is already resolved to a concrete face; `weight`
 * and `style` describe the requested variant for custom layout/caching.
 */
struct TextStyle
{
    /// Face used to shape and rasterize the text. Must not be null.
    FontFace font;
    /// Font size in logical pixels. Must be positive.
    double size = 16;
    /// Requested weight variant (informational after `font` resolution).
    FontWeight weight = FontWeight.regular;
    /// Requested slant variant (informational after `font` resolution).
    FontStyle style = FontStyle.normal;

    /// Creates a text style for `font` at `size` logical pixels.
    static TextStyle make(FontFace font, double size = 16,
            FontWeight weight = FontWeight.regular, FontStyle style = FontStyle.normal)
    {
        assert(font !is null, "dovetail.text: TextStyle requires a font");
        assert(size > 0, "dovetail.text: TextStyle size must be positive");
        return TextStyle(font, size, weight, style);
    }
}

/// One positioned glyph in a {@link ShapedText}.
struct PlacedGlyph
{
    /// Glyph index in the font face's glyph table.
    uint glyphId;
    /// Pen x position relative to the text origin, in logical pixels.
    double x = 0;
    /// Baseline y position relative to the text origin, in logical pixels.
    double y = 0;
}

/**
 * Result of shaping and wrapping text: positioned glyphs plus box metrics.
 *
 * For non-empty text, `baseline` is the y coordinate of the first line's
 * baseline measured from the text box's top edge, and `height` is the number
 * of lines times the font's line height. Empty input produces zero metrics
 * and no glyphs.
 */
struct ShapedText
{
    /// Face that owns the glyph IDs.
    FontFace font;
    /// Font size in logical pixels used for shaping.
    double size = 0;
    /// Width of the widest line in logical pixels.
    double width = 0;
    /// Total height in logical pixels (lines * font line height).
    double height = 0;
    /// Baseline y position of the first line from the top of the text box.
    double baseline = 0;
    /// All glyphs in visual order, with baseline positions applied.
    PlacedGlyph[] glyphs;

    /// True when no glyphs were produced.
    @property bool empty() const
    {
        return glyphs.length == 0;
    }
}

private FT_Library _freeTypeLibrary;
private bool _freeTypeReady;
private uint _nextFontId = 1;

private void ensureFreeType()
{
    if (_freeTypeReady)
        return;
    const auto error = FT_Init_FreeType(&_freeTypeLibrary);
    if (error != 0)
        throw new TextException(format("FreeType initialization failed (%d)", error));
    _freeTypeReady = true;
}

/**
 * A font face loaded from a font file, usable for shaping via HarfBuzz and
 * rasterization via FreeType.
 *
 * Font faces are immutable apart from an internal pixel-size cache and are
 * intended to be used on the UI thread.
 */
final class FontFace
{
    private FT_Face _face;
    private hb_font_t* _hbFont;
    private double _upem;
    private string _path;
    private uint _id;
    private int _pixelHeight = -1;

    private this()
    {
    }

    /**
     * Loads the first face of the font file at `path`. Throws
     * {@link TextException} when the file cannot be loaded.
     */
    static FontFace load(string path)
    {
        return load(path, 0);
    }

    /// Loads face `faceIndex` from a font file or collection.
    static FontFace load(string path, int faceIndex)
    {
        ensureFreeType();
        FT_Face face;
        const auto error = FT_New_Face(_freeTypeLibrary, toStringz(path), faceIndex, &face);
        if (error != 0)
            throw new TextException(format("failed to load font '%s' (FreeType error %d)",
                    path, error));

        auto blob = hb_blob_create_from_file(toStringz(path));
        if (blob is null)
        {
            FT_Done_Face(face);
            throw new TextException(format("HarfBuzz failed to read font '%s'", path));
        }
        auto hbFace = hb_face_create(blob, faceIndex);
        if (hbFace is null)
        {
            hb_blob_destroy(blob);
            FT_Done_Face(face);
            throw new TextException(format("HarfBuzz failed to create face for '%s'", path));
        }
        auto hbFont = hb_font_create(hbFace);
        const uint upem = hb_face_get_upem(hbFace);
        if (hbFont is null || upem == 0)
        {
            if (hbFont !is null)
                hb_font_destroy(hbFont);
            hb_face_destroy(hbFace);
            hb_blob_destroy(blob);
            FT_Done_Face(face);
            throw new TextException(format("HarfBuzz failed to create font for '%s'", path));
        }
        hb_ot_font_set_funcs(hbFont);
        hb_font_set_scale(hbFont, cast(int) upem, cast(int) upem);
        hb_face_destroy(hbFace);
        hb_blob_destroy(blob);

        auto result = new FontFace();
        result._face = face;
        result._hbFont = hbFont;
        result._upem = upem;
        result._path = path;
        result._id = _nextFontId++;
        return result;
    }

    /// Path this face was loaded from.
    @property string path() const
    {
        return _path;
    }

    /// Font units per em used by the shaping scale.
    @property double unitsPerEm() const
    {
        return _upem;
    }

    /// Distance from the baseline to the top of the font's line box, in
    /// logical pixels at `sizePx`.
    double ascent(double sizePx) const
    {
        assert(sizePx > 0, "dovetail.text: font size must be positive");
        const double ratio = _face.ascender / _upem;
        return ratio > 0 ? ratio * sizePx : sizePx * 0.8;
    }

    /// Distance from the baseline down to the bottom of the font's line box
    /// (positive value), in logical pixels at `sizePx`.
    double descent(double sizePx) const
    {
        assert(sizePx > 0, "dovetail.text: font size must be positive");
        const double ratio = -_face.descender / _upem;
        return ratio > 0 ? ratio * sizePx : sizePx * 0.2;
    }

    /// Suggested line height (ascent + descent) in logical pixels at `sizePx`.
    double lineHeight(double sizePx) const
    {
        assert(sizePx > 0, "dovetail.text: font size must be positive");
        const double height = ascent(sizePx) + descent(sizePx);
        return height > 0 ? height : sizePx * 1.2;
    }

    /**
     * Rasterizes `glyphId` at `sizePx` logical pixels (rounded to the nearest
     * whole pixel height) into an 8-bit coverage bitmap. Throw
     * {@link TextException} if FreeType fails.
     */
    GlyphBitmap rasterizeGlyph(uint glyphId, double sizePx)
    {
        assert(sizePx > 0, "dovetail.text: font size must be positive");
        const int pixelHeight = sizePx >= 1 ? cast(int)(sizePx + 0.5) : 1;
        if (_pixelHeight != pixelHeight)
        {
            if (FT_Set_Pixel_Sizes(_face, 0, cast(uint) pixelHeight) != 0)
                throw new TextException("FreeType failed to set pixel size");
            _pixelHeight = pixelHeight;
        }
        if (FT_Load_Glyph(_face, glyphId, cast(FT_Int32)(FT_LOAD_DEFAULT | FT_LOAD_RENDER)) != 0)
            throw new TextException(format("FreeType failed to render glyph %d", glyphId));

        const auto slot = _face.glyph;
        GlyphBitmap result;
        result.left = slot.bitmap_left;
        result.top = slot.bitmap_top;
        const auto bitmap = slot.bitmap;
        result.width = cast(int) bitmap.width;
        result.height = cast(int) bitmap.rows;
        if (bitmap.pixel_mode != FT_PIXEL_MODE_GRAY || result.width <= 0
                || result.height <= 0 || bitmap.buffer is null)
            return result;

        result.coverage = new ubyte[](cast(ulong) result.width * result.height);
        const ptrdiff_t pitch = bitmap.pitch;
        const ulong rowBytes = cast(ulong) result.width;
        foreach (row; 0 .. result.height)
        {
            const ptrdiff_t offset = pitch >= 0 ? cast(ptrdiff_t) row * pitch
                : cast(ptrdiff_t)(result.height - 1 - row) * (-pitch);
            const ulong destination = cast(ulong) row * rowBytes;
            result.coverage[destination .. destination + rowBytes]
                = bitmap.buffer[offset .. offset + cast(ptrdiff_t) rowBytes];
        }
        return result;
    }

    /// Internal: stable identifier for renderer glyph caches.
    package(dovetail) @property uint cacheId() const
    {
        return _id;
    }
}

/**
 * Registry of font faces by family name, weight, and slant. `resolve` picks
 * the closest available weight/style and falls back to any registered face
 * when the requested family is missing. `system()` loads ordinary macOS
 * system font files when present.
 */
final class FontBook
{
    private FontFace[string] _faces;
    private string[] _order;

    /// Registers `face` for `family` / `weight` / `style`, replacing any
    /// previous entry for that triple.
    void register(string family, FontWeight weight, FontStyle style, FontFace face)
    {
        assert(family.length > 0, "dovetail.text: FontBook family name must not be empty");
        assert(face !is null, "dovetail.text: FontBook.register requires a face");
        const name = keyFor(family, weight, style);
        if (name !in _faces)
            _order ~= name;
        _faces[name] = face;
    }

    /// True when at least one face is registered for `family`.
    bool hasFamily(string family) const @safe
    {
        foreach (name; _order)
            if (name.length > family.length && name[0 .. family.length] == family
                    && name[family.length] == '|')
                return true;
        return false;
    }

    private static string keyFor(string family, FontWeight weight, FontStyle style) @safe
    {
        return format("%s|%d|%d", family, cast(int) weight, cast(int) style);
    }

    /**
     * Resolves the closest face for `family`, `weight`, and `style`. Preference
     * order: exact match, same style with nearest weight, same weight with
     * requested style, nearest weight with any style, then the first face.
     */
    FontFace resolve(string family, FontWeight weight = FontWeight.regular,
            FontStyle style = FontStyle.normal) @safe
    {
        auto exact = keyFor(family, weight, style) in _faces;
        if (exact !is null)
            return *exact;
        const int requestedWeight = cast(int) weight;
        // Same style, nearest weight.
        int bestDistance = int.max;
        FontFace best;
        foreach (candidate; [
            FontWeight.regular, FontWeight.medium, FontWeight.semibold,
            FontWeight.bold
        ])
        {
            const key = keyFor(family, candidate, style);
            if (key !in _faces)
                continue;
            const int distance = cast(int) candidate > requestedWeight ? cast(int) candidate - requestedWeight
                : requestedWeight - cast(int) candidate;
            if (distance < bestDistance)
            {
                bestDistance = distance;
                best = _faces[key];
            }
        }
        if (best !is null)
            return best;
        // Same weight with the other style.
        auto otherStyle = keyFor(family, weight, style == FontStyle.normal
                ? FontStyle.italic : FontStyle.normal) in _faces;
        if (otherStyle !is null)
            return *otherStyle;
        // Any face of the family.
        foreach (candidate; [
            FontWeight.regular, FontWeight.medium, FontWeight.semibold,
            FontWeight.bold
        ])
            foreach (candidateStyle; [FontStyle.normal, FontStyle.italic])
            {
                auto face = keyFor(family, candidate, candidateStyle) in _faces;
                if (face !is null)
                    return *face;
            }
        if (_order.length > 0)
            return _faces[_order[0]];
        throw new TextException(format("font family '%s' is not registered", family));
    }

    /**
     * Builds a font book with ordinary macOS system faces when present:
     * family `"system"` (Arial regular/bold/italic/bold-italic) and `"Menlo"`
     * (face 0). Missing files are skipped; check `hasFamily` before resolving.
     */
    static FontBook system() @trusted
    {
        auto book = new FontBook();
        void add(string family, FontWeight weight, FontStyle style, string path, int index = 0)
        {
            if (exists(path))
                book.register(family, weight, style, FontFace.load(path, index));
        }

        enum aria = "/System/Library/Fonts/Supplemental/";
        add("system", FontWeight.regular, FontStyle.normal, aria ~ "Arial.ttf");
        add("system", FontWeight.bold, FontStyle.normal, aria ~ "Arial Bold.ttf");
        add("system", FontWeight.regular, FontStyle.italic, aria ~ "Arial Italic.ttf");
        add("system", FontWeight.bold, FontStyle.italic, aria ~ "Arial Bold Italic.ttf");
        add("Menlo", FontWeight.regular, FontStyle.normal, "/System/Library/Fonts/Menlo.ttc", 0);
        return book;
    }
}

unittest
{
    // FontBook weight/style resolution and fallback.
    auto font = FontFace.load("tests/fonts/DejaVuSans.ttf");
    auto book = new FontBook();
    book.register("demo", FontWeight.regular, FontStyle.normal, font);
    assert(book.hasFamily("demo"));
    assert(!book.hasFamily("missing"));
    assert(book.resolve("demo") is font);
    assert(book.resolve("demo", FontWeight.bold, FontStyle.italic) is font,
            "falls back to the only registered face");
    assert(TextStyle.make(font, 14, FontWeight.bold, FontStyle.italic).weight == FontWeight.bold);
    // System book is best-effort; macOS test machines have Arial installed.
    auto systemBook = FontBook.system();
    if (systemBook.hasFamily("system"))
    {
        const auto regular = systemBook.resolve("system");
        const auto bold = systemBook.resolve("system", FontWeight.bold);
        const auto italic = systemBook.resolve("system", FontWeight.regular, FontStyle.italic);
        assert(regular !is null && bold !is null && italic !is null);
        assert(systemBook.resolve("missing-family") is regular);
    }
    bool threw;
    try
    {
        auto emptyBook = new FontBook();
        const auto missing = emptyBook.resolve("nope");
        assert(missing is null);
    }
    catch (TextException)
        threw = true;
    assert(threw);
}

/**
 * Shapes `text` with `style` and wraps it to `maxWidth` logical pixels.
 *
 * `maxWidth` may be `double.infinity` for no wrapping. Explicit `\n`
 * characters create hard line breaks. Throws {@link TextException} if
 * shaping fails. Empty input yields a zero-sized, glyph-free result.
 */
@trusted ShapedText shapeText(TextStyle style, string text, double maxWidth = double.infinity)
{
    assert(style.font !is null, "dovetail.text: shapeText requires a font");
    assert(style.size > 0, "dovetail.text: shapeText requires a positive size");
    assert(maxWidth > 0, "dovetail.text: maxWidth must be positive");

    ShapedText result;
    result.font = style.font;
    result.size = style.size;
    if (text.length == 0)
        return result;

    const double lineHeight = style.font.lineHeight(style.size);
    const double baseline = style.font.ascent(style.size);
    const string[] lines = wrapLines(style, text, maxWidth);

    PlacedGlyph[] glyphs;
    double widest = 0;
    foreach (lineIndex, line; lines)
    {
        if (line.length == 0)
            continue;
        const lineShape = shapeLineGlyphs(style.font, style.size, line);
        const double baselineY = baseline + lineIndex * lineHeight;
        foreach (glyph; lineShape.glyphs)
        {
            PlacedGlyph placed;
            placed.glyphId = glyph.glyphId;
            placed.x = glyph.x;
            placed.y = baselineY + glyph.y;
            glyphs ~= placed;
        }
        if (lineShape.width > widest)
            widest = lineShape.width;
    }

    result.width = widest;
    result.height = lines.length * lineHeight;
    result.baseline = baseline;
    result.glyphs = glyphs;
    return result;
}

/// Width of a tab character in spaces.
private enum int tabWidth = 4;

private struct LineShape
{
    double width = 0;
    PlacedGlyph[] glyphs;
}

private LineShape shapeLineGlyphs(FontFace font, double size, string text)
{
    LineShape result;
    if (text.length == 0)
        return result;

    auto buffer = hb_buffer_create();
    if (buffer is null)
        throw new TextException("HarfBuzz failed to allocate a buffer");
    scope (exit)
        hb_buffer_destroy(buffer);
    hb_buffer_add_utf8(buffer, text.ptr, cast(int) text.length, 0, cast(int) text.length);
    hb_buffer_guess_segment_properties(buffer);
    hb_shape(font._hbFont, buffer, null, 0);

    uint count;
    auto infos = hb_buffer_get_glyph_infos(buffer, &count);
    auto positions = hb_buffer_get_glyph_positions(buffer, &count);
    const double scale = size / font._upem;
    double penX = 0;
    foreach (i; 0 .. count)
    {
        PlacedGlyph glyph;
        glyph.glyphId = infos[i].codepoint;
        glyph.x = penX + cast(double) positions[i].x_offset * scale;
        glyph.y = -cast(double) positions[i].y_offset * scale;
        double advance = cast(double) positions[i].x_advance * scale;
        if (text[infos[i].cluster] == '\t')
        {
            // Fonts have no glyph for tabs.
            const space = shapeLineGlyphs(font, size, " ");
            glyph.glyphId = space.glyphs[0].glyphId;
            advance = tabWidth * space.width;
        }
        penX += advance;
        result.glyphs ~= glyph;
    }
    result.width = penX;
    return result;
}

private double measureWidth(TextStyle style, string text)
{
    if (text.length == 0)
        return 0;
    return shapeLineGlyphs(style.font, style.size, text).width;
}

private string[] wrapLines(TextStyle style, string text, double maxWidth)
{
    string[] lines;
    size_t start = 0;
    while (true)
    {
        const remaining = text[start .. $];
        const newline = remaining.indexOf('\n');
        string paragraph = newline < 0 ? remaining : remaining[0 .. newline];
        if (paragraph.length > 0 && paragraph[$ - 1] == '\r')
            paragraph = paragraph[0 .. $ - 1];
        wrapParagraph(style, paragraph, maxWidth, lines);
        if (newline < 0)
            break;
        start += newline + 1;
    }
    return lines;
}

private void wrapParagraph(TextStyle style, string paragraph, double maxWidth, ref string[] lines)
{
    if (maxWidth == double.infinity)
    {
        lines ~= paragraph;
        return;
    }

    string[] words;
    size_t index = 0;
    while (index < paragraph.length)
    {
        while (index < paragraph.length && paragraph[index] == ' ')
            index++;
        if (index >= paragraph.length)
            break;
        const start = index;
        while (index < paragraph.length && paragraph[index] != ' ')
            index++;
        words ~= paragraph[start .. index];
    }
    if (words.length == 0)
    {
        lines ~= "";
        return;
    }

    string current;
    foreach (word; words)
    {
        if (measureWidth(style, word) > maxWidth)
        {
            if (current.length > 0)
            {
                lines ~= current;
                current = "";
            }
            current = breakLongWord(style, word, maxWidth, lines);
            continue;
        }
        if (current.length == 0)
        {
            current = word;
            continue;
        }
        const string candidate = current ~ " " ~ word;
        if (measureWidth(style, candidate) <= maxWidth)
        {
            current = candidate;
        }
        else
        {
            lines ~= current;
            current = word;
        }
    }
    if (current.length > 0)
        lines ~= current;
}

private string breakLongWord(TextStyle style, string word, double maxWidth, ref string[] lines)
{
    string current;
    size_t index = 0;
    while (index < word.length)
    {
        const start = index;
        decode(word, index);
        const piece = word[start .. index];
        if (current.length == 0)
        {
            current = piece;
            continue;
        }
        const candidate = current ~ piece;
        if (measureWidth(style, candidate) > maxWidth)
        {
            lines ~= current;
            current = piece;
        }
        else
        {
            current = candidate;
        }
    }
    return current;
}

unittest
{
    import std.file : exists;

    const string fontPath = "tests/fonts/DejaVuSans.ttf";
    assert(exists(fontPath), "text tests require tests/fonts/DejaVuSans.ttf from the repo root");

    // Missing fonts are reported as TextException.
    bool missing;
    try
    {
        const loaded = FontFace.load("tests/fonts/does-not-exist.ttf");
        assert(loaded is null, "loading a missing font must throw");
    }
    catch (TextException)
    {
        missing = true;
    }
    assert(missing);

    auto font = FontFace.load(fontPath);
    assert(font !is null);
    assert(font.path == fontPath);
    assert(font.unitsPerEm == 2048);
    assert(font.ascent(16) > 0);
    assert(font.descent(16) > 0);
    assert(font.lineHeight(16) > font.ascent(16));
    assert(font.cacheId > 0);

    auto style = TextStyle.make(font, 16);

    // Empty input has zero metrics and no glyphs.
    const empty = shapeText(style, "");
    assert(empty.empty);
    assert(empty.width == 0 && empty.height == 0 && empty.baseline == 0);

    // A tab is as wide as four spaces.
    assert(shapeText(style, "\t").width == 4 * shapeText(style, " ").width);

    // A single word shapes to one glyph per character and sits on the baseline.
    const hello = shapeText(style, "Hello");
    assert(!hello.empty);
    assert(hello.glyphs.length == 5);
    assert(hello.width > 0);
    assert(hello.height == font.lineHeight(16));
    assert(hello.baseline == font.ascent(16));
    assert(hello.glyphs[0].x == 0);
    assert(hello.glyphs[1].x > 0);
    foreach (glyph; hello.glyphs)
        assert(glyph.y == hello.baseline);

    // Rasterizing a real glyph produces coverage pixels with bearings.
    const bitmap = font.rasterizeGlyph(hello.glyphs[0].glyphId, 16);
    assert(bitmap.width > 0 && bitmap.height > 0);
    assert(bitmap.coverage.length == cast(ulong) bitmap.width * bitmap.height);
    bool hasInk;
    foreach (value; bitmap.coverage)
    {
        if (value > 0)
        {
            hasInk = true;
            break;
        }
    }
    assert(hasInk);

    // Whitespace glyphs rasterize to an empty bitmap.
    const withSpace = shapeText(style, "A A");
    assert(withSpace.glyphs.length == 3);
    const spaceBitmap = font.rasterizeGlyph(withSpace.glyphs[1].glyphId, 16);
    assert(spaceBitmap.width == 0 || spaceBitmap.height == 0);

    // Explicit newlines produce separate lines at the line height spacing.
    const multiline = shapeText(style, "a\nb");
    assert(multiline.glyphs.length == 2);
    assert(multiline.height == 2 * font.lineHeight(16));
    assert(multiline.glyphs[1].y == multiline.baseline + font.lineHeight(16));
    assert(multiline.width > 0);

    // Trailing newline adds an (empty) line to the height.
    const trailing = shapeText(style, "a\n");
    assert(trailing.glyphs.length == 1);
    assert(trailing.height == 2 * font.lineHeight(16));

    // Word wrapping keeps lines within maxWidth and stacks baselines.
    const twoWords = shapeText(style, "hello world");
    const wrapWidth = twoWords.width + 0.01;
    const wrapped = shapeText(style, "hello world again", wrapWidth);
    assert(wrapped.width <= wrapWidth + 1e-9);
    assert(wrapped.height == 2 * font.lineHeight(16), "expected exactly two lines");
    bool sawSecondLine;
    foreach (glyph; wrapped.glyphs)
    {
        if (glyph.y > wrapped.baseline + font.lineHeight(16) / 2)
            sawSecondLine = true;
    }
    assert(sawSecondLine);

    // Infinite width never wraps.
    const unwrapped = shapeText(style, "hello world again", double.infinity);
    assert(unwrapped.height == font.lineHeight(16));

    // Over-long words are hard-broken across multiple lines.
    const pair = shapeText(style, "WW");
    const broken = shapeText(style, "WWWWWW", pair.width + 0.01);
    assert(broken.height >= 3 * font.lineHeight(16));
    assert(broken.glyphs.length == 6);
    assert(broken.width <= pair.width + 1e-9);

    // Unwrapped text preserves every space glyph; wrapped text normalizes
    // runs of spaces to single separators.
    const spaced = shapeText(style, "a   b");
    assert(spaced.glyphs.length == 5);
    assert(spaced.height == font.lineHeight(16));
    const normalized = shapeText(style, "a   b", 1000);
    assert(normalized.glyphs.length == 3);
    assert(normalized.height == font.lineHeight(16));
}
