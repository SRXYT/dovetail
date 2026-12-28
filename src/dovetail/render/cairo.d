/**
 * Cairo software-rendering backend (M4 reference renderer).
 *
 * `CairoRenderer` implements {@link dovetail.render.renderer.Renderer} in two
 * modes:
 *
 * - **Offscreen** (`new CairoRenderer()`): renders into an ARGB32 image
 *   surface; used by golden-image tests and `savePng`.
 * - **On screen** (`new CairoRenderer(platform)`): renders into an image
 *   buffer and presents it through an SDL3 streaming texture in the platform
 *   window (Cairo CPU rasterization + SDL presentation, matching the M0
 *   hello spike).
 *
 * The display list is executed in logical pixels; `beginFrame` applies the
 * device pixel ratio as a Cairo scale so physical output stays sharp. Cairo
 * is the reference implementation the M6 GPU backend must match.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.render.cairo;

import dovetail.color : Paint, PaintKind;
import dovetail.geometry : Mat2D, Rect, Size;
import dovetail.internal.c.cairo;
import dovetail.internal.c.sdl;
import dovetail.platform.sdl : SdlPlatform;
import dovetail.render.displaylist : Command, CommandKind, DisplayList;
import dovetail.render.renderer : LiveResizeRenderer, Renderer, RenderException;
import dovetail.text : FontFace, GlyphBitmap;
import std.math : PI, round;
import std.string : fromStringz, toStringz;

version (OSX) static import cocoa = dovetail.internal.c.cocoa;

/**
 * Cairo-backed renderer for offscreen images and SDL3 windows.
 *
 * Call {@link close} when finished (before closing the platform in on-screen
 * mode). The renderer is single-threaded like the rest of Dovetail.
 */
final class CairoRenderer : Renderer, LiveResizeRenderer
{
    private bool _onScreen;
    private SdlPlatform _platform;
    private SDL_Renderer* _sdlRenderer;
    private SDL_Texture* _sdlTexture;
    private int _textureW;
    private int _textureH;

    private cairo_surface_t* _surface;
    private cairo_t* _cr;
    private ubyte[] _pixels;
    // Kept when the size changes; `_pixels` is its used part.
    private ubyte[] _pixelStorage;
    private bool _vsync;
    private bool _liveResize;
    private int _pixelWidth;
    private int _pixelHeight;
    private double _dpr = 1.0;
    private bool _inFrame;

    private struct ImageEntry
    {
        uint id;
        cairo_surface_t* surface;
        int width;
        int height;
    }

    private ImageEntry[] _images;
    private uint _nextImageId = 1;

    private struct GlyphKey
    {
        uint faceId;
        int pixelHeight;
        uint glyphId;
    }

    private struct GlyphEntry
    {
        cairo_surface_t* surface;
        ubyte[] data;
        int left;
        int top;
    }

    private GlyphEntry[GlyphKey] _glyphCache;

    /// Creates an offscreen renderer (for snapshots and golden tests).
    this()
    {
        _onScreen = false;
    }

    /**
     * Creates an on-screen renderer that presents frames into `platform`'s
     * window via an SDL3 streaming texture. `platform` must be open. Throws
     * {@link RenderException} when SDL resource creation fails.
     */
    this(SdlPlatform platform, bool vsync = true)
    {
        if (platform is null || !platform.isOpen)
            throw new RenderException("CairoRenderer requires an open SdlPlatform");
        auto window = platform.sdlWindow();
        if (window is null)
            throw new RenderException("SdlPlatform has no window");
        _platform = platform;
        _sdlRenderer = SDL_CreateRenderer(window, null);
        if (_sdlRenderer is null)
            throw new RenderException("SDL_CreateRenderer failed: " ~ cSdlError());
        _vsync = vsync;
        SDL_SetRenderVSync(_sdlRenderer, vsync ? 1 : 0);
        version (OSX)
            cocoa.pinLayerContents(SDL_GetRenderMetalLayer(_sdlRenderer));
        _onScreen = true;
    }

    /// True when this renderer presents into an SDL window.
    @property bool onScreen() const
    {
        return _onScreen;
    }

    /// Presents without waiting for the display while `active`.
    @trusted void setLiveResize(bool active)
    {
        if (_liveResize == active)
            return;
        _liveResize = active;
        if (_sdlRenderer !is null)
            SDL_SetRenderVSync(_sdlRenderer, _vsync && !active ? 1 : 0);
    }

    /// Releases Cairo and SDL resources. Idempotent; call before closing the
    /// platform. Does not close the platform itself.
    @trusted void close()
    {
        if (_cr !is null)
        {
            cairo_destroy(_cr);
            _cr = null;
        }
        if (_surface !is null)
        {
            cairo_surface_destroy(_surface);
            _surface = null;
        }
        _pixels = null;
        _pixelStorage = null;
        _pixelWidth = 0;
        _pixelHeight = 0;
        foreach (ref entry; _glyphCache)
        {
            if (entry.surface !is null)
                cairo_surface_destroy(entry.surface);
        }
        _glyphCache = null;
        foreach (ref image; _images)
        {
            if (image.surface !is null)
                cairo_surface_destroy(image.surface);
        }
        _images = null;
        if (_sdlTexture !is null)
        {
            SDL_DestroyTexture(_sdlTexture);
            _sdlTexture = null;
        }
        _textureW = 0;
        _textureH = 0;
        if (_sdlRenderer !is null)
        {
            SDL_DestroyRenderer(_sdlRenderer);
            _sdlRenderer = null;
        }
        _onScreen = false;
        _inFrame = false;
    }

    /**
     * Registers an RGBA8 image (non-premultiplied, byte order R,G,B,A) and
     * returns its opaque handle for {@link DisplayList.drawImage}. Throws
     * {@link RenderException} for invalid dimensions or truncated data.
     */
    @trusted uint addImage(int width, int height, const(ubyte)[] rgba)
    {
        if (width <= 0 || height <= 0)
            throw new RenderException("image dimensions must be positive");
        if (rgba.length != cast(ulong) width * height * 4)
            throw new RenderException("image RGBA data length does not match dimensions");

        auto surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
        if (surface is null || cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS)
        {
            if (surface !is null)
                cairo_surface_destroy(surface);
            throw new RenderException("cairo image surface creation failed for image");
        }
        cairo_surface_flush(surface);
        const int stride = cairo_image_surface_get_stride(surface);
        auto data = cairo_image_surface_get_data(surface);
        foreach (row; 0 .. height)
        {
            foreach (col; 0 .. width)
            {
                const ulong source = (cast(ulong) row * width + col) * 4;
                const uint r = rgba[source];
                const uint g = rgba[source + 1];
                const uint b = rgba[source + 2];
                const uint a = rgba[source + 3];
                const uint pr = (r * a + 127) / 255;
                const uint pg = (g * a + 127) / 255;
                const uint pb = (b * a + 127) / 255;
                const ulong destination = cast(ulong) row * stride + cast(ulong) col * 4;
                // Cairo ARGB32 is native-endian premultiplied 0xAARRGGBB, i.e.
                // bytes B,G,R,A on little-endian hosts (macOS arm64).
                data[destination] = cast(ubyte) pb;
                data[destination + 1] = cast(ubyte) pg;
                data[destination + 2] = cast(ubyte) pr;
                data[destination + 3] = cast(ubyte) a;
            }
        }
        cairo_surface_mark_dirty(surface);
        const uint id = _nextImageId++;
        _images ~= ImageEntry(id, surface, width, height);
        return id;
    }

    /// Releases the image surface registered for `imageId` (idempotent).
    @trusted void removeImage(uint imageId)
    {
        foreach (i, ref image; _images)
        {
            if (image.id != imageId)
                continue;
            if (image.surface !is null)
                cairo_surface_destroy(image.surface);
            _images = _images[0 .. i] ~ _images[i + 1 .. $];
            return;
        }
    }

    /**
     * Starts a frame targeting a `pixelSize` physical-pixel surface at
     * `devicePixelRatio` physical pixels per logical pixel. Clears the frame
     * to transparent black.
     */
    @trusted void beginFrame(Size pixelSize, double devicePixelRatio)
    {
        if (_inFrame)
            throw new RenderException("CairoRenderer.beginFrame called while a frame is active");
        if (!(devicePixelRatio > 0))
            throw new RenderException("CairoRenderer requires a positive devicePixelRatio");
        const int width = cast(int)(pixelSize.width + 0.5);
        const int height = cast(int)(pixelSize.height + 0.5);
        if (width <= 0 || height <= 0)
            throw new RenderException("CairoRenderer requires a positive pixel size");

        if (_surface is null || _pixelWidth != width || _pixelHeight != height)
        {
            if (_cr !is null)
            {
                cairo_destroy(_cr);
                _cr = null;
            }
            if (_surface !is null)
            {
                cairo_surface_destroy(_surface);
                _surface = null;
            }
            const ulong byteCount = cast(ulong) width * height * 4;
            if (_pixelStorage.length < byteCount)
                _pixelStorage = new ubyte[](byteCount);
            _pixels = _pixelStorage[0 .. byteCount];
            _surface = cairo_image_surface_create_for_data(_pixels.ptr,
                    CAIRO_FORMAT_ARGB32, width, height, width * 4);
            if (_surface is null || cairo_surface_status(_surface) != CAIRO_STATUS_SUCCESS)
            {
                if (_surface !is null)
                {
                    cairo_surface_destroy(_surface);
                    _surface = null;
                }
                _pixels = null;
                throw new RenderException("cairo image surface creation failed");
            }
            _pixelWidth = width;
            _pixelHeight = height;
        }
        _pixels[] = 0;
        cairo_surface_mark_dirty(_surface);
        _cr = cairo_create(_surface);
        if (_cr is null || cairo_status(_cr) != CAIRO_STATUS_SUCCESS)
        {
            if (_cr !is null)
            {
                cairo_destroy(_cr);
                _cr = null;
            }
            throw new RenderException("cairo context creation failed");
        }
        _dpr = devicePixelRatio;
        cairo_scale(_cr, _dpr, _dpr);
        _inFrame = true;
    }

    /**
     * Executes `list` in order in logical pixels. Clip/transform pushes must
     * be properly nested and balanced within this call.
     */
    @trusted void draw(const DisplayList list)
    {
        if (!_inFrame || _cr is null)
            throw new RenderException("CairoRenderer.draw called without beginFrame");

        auto cr = _cr;
        int depth = 0;
        foreach (ref command; list.commands)
        {
            final switch (command.kind)
            {
            case CommandKind.fillRect:
                if (command.rect.width <= 0 || command.rect.height <= 0)
                    break;
                cairo_rectangle(cr, command.rect.x, command.rect.y,
                        command.rect.width, command.rect.height);
                applyPaint(cr, command.paint);
                cairo_fill(cr);
                break;

            case CommandKind.strokeRect:
                if (command.rect.width <= 0 || command.rect.height <= 0)
                    break;
                cairo_rectangle(cr, command.rect.x, command.rect.y,
                        command.rect.width, command.rect.height);
                cairo_set_line_width(cr, command.lineWidth);
                applyPaint(cr, command.paint);
                cairo_stroke(cr);
                break;

            case CommandKind.fillRoundedRect:
                if (command.rect.width <= 0
                        || command.rect.height <= 0)
                    break;
                roundedRectPath(cr, command.rect, command.radius);
                applyPaint(cr, command.paint);
                cairo_fill(cr);
                break;

            case CommandKind.strokeRoundedRect:
                if (command.rect.width <= 0
                        || command.rect.height <= 0)
                    break;
                roundedRectPath(cr, command.rect, command.radius);
                cairo_set_line_width(cr, command.lineWidth);
                applyPaint(cr, command.paint);
                cairo_stroke(cr);
                break;

            case CommandKind.pushClipRect:
                cairo_save(cr);
                cairo_rectangle(cr, command.rect.x, command.rect.y,
                        command.rect.width, command.rect.height);
                cairo_clip(cr);
                depth++;
                break;

            case CommandKind.popClip:
            case CommandKind.popTransform:
                if (depth > 0)
                {
                    cairo_restore(cr);
                    depth--;
                }
                break;

            case CommandKind.pushTransform:
                cairo_save(cr);
                {
                    cairo_matrix_t matrix;
                    matrix.xx = command.transform.a;
                    matrix.yx = command.transform.b;
                    matrix.xy = command.transform.c;
                    matrix.yy = command.transform.d;
                    matrix.x0 = command.transform.tx;
                    matrix.y0 = command.transform.ty;
                    cairo_transform(cr, &matrix);
                }
                depth++;
                break;

            case CommandKind.drawImage:
                drawImageCommand(cr, command);
                break;

            case CommandKind.drawText:
                drawTextCommand(cr, command);
                break;
            }
        }
        if (depth != 0)
        {
            while (depth > 0)
            {
                cairo_restore(cr);
                depth--;
            }
            assert(false, "CairoRenderer: DisplayList has unbalanced clip/transform pushes");
        }
    }

    /**
     * Finishes the frame. In on-screen mode the pixel buffer is uploaded to
     * the SDL texture and presented (with vsync when enabled).
     */
    @trusted void endFrame()
    {
        if (!_inFrame)
            throw new RenderException("CairoRenderer.endFrame called without beginFrame");
        cairo_surface_flush(_surface);
        if (_onScreen)
        {
            if (_sdlTexture is null || _textureW != _pixelWidth || _textureH != _pixelHeight)
            {
                if (_sdlTexture !is null)
                {
                    SDL_DestroyTexture(_sdlTexture);
                    _sdlTexture = null;
                }
                _sdlTexture = SDL_CreateTexture(_sdlRenderer, SDL_PIXELFORMAT_ARGB8888,
                        SDL_TEXTUREACCESS_STREAMING, _pixelWidth, _pixelHeight);
                if (_sdlTexture is null)
                    throw new RenderException("SDL_CreateTexture failed: " ~ cSdlError());
                _textureW = _pixelWidth;
                _textureH = _pixelHeight;
            }
            if (!SDL_UpdateTexture(_sdlTexture, null, _pixels.ptr, _pixelWidth * 4))
                throw new RenderException("SDL_UpdateTexture failed: " ~ cSdlError());
            SDL_SetRenderDrawColor(_sdlRenderer, 0, 0, 0, 255);
            SDL_RenderClear(_sdlRenderer);
            SDL_RenderTexture(_sdlRenderer, _sdlTexture, null, null);
            SDL_RenderPresent(_sdlRenderer);
        }
        if (_cr !is null)
        {
            cairo_destroy(_cr);
            _cr = null;
        }
        _inFrame = false;
    }

    /**
     * Writes the most recent frame to `path` as a PNG (AARRGGBB/ARGB32).
     * Returns false when no frame has been rendered or Cairo cannot write the
     * file.
     */
    @trusted bool savePng(string path)
    {
        if (_surface is null)
            return false;
        cairo_surface_flush(_surface);
        return cairo_surface_write_to_png(_surface, toStringz(path)) == CAIRO_STATUS_SUCCESS;
    }

    /// Internal/test: true once a frame surface exists and can be read back.
    package(dovetail) @property bool hasFrame() const
    {
        return _surface !is null && _pixelWidth > 0 && _pixelHeight > 0;
    }

    /// Internal/test: physical pixel size of the rendered surface.
    package(dovetail) @property Size framePixelSize() const
    {
        return Size(_pixelWidth, _pixelHeight);
    }

    /// Internal/test: rendered pixels in Cairo ARGB32 (premultiplied BGRA on
    /// little-endian hosts), row-major, `width * height * 4` bytes.
    package(dovetail) const(ubyte)[] framePixels() const
    {
        return _pixels;
    }

    private void drawImageCommand(cairo_t* cr, const ref Command command)
    {
        ImageEntry* image;
        foreach (ref candidate; _images)
        {
            if (candidate.id == command.imageId)
            {
                image = &candidate;
                break;
            }
        }
        if (image is null)
            return;
        const src = command.srcRect;
        const dst = command.rect;
        if (src.width <= 0 || src.height <= 0 || dst.width <= 0 || dst.height <= 0)
            return;

        cairo_save(cr);
        cairo_rectangle(cr, dst.x, dst.y, dst.width, dst.height);
        cairo_clip(cr);
        cairo_translate(cr, dst.x, dst.y);
        cairo_scale(cr, dst.width / src.width, dst.height / src.height);
        auto pattern = cairo_pattern_create_for_surface(image.surface);
        if (pattern !is null)
        {
            // Pad edges so bilinear filtering does not fade scaled images
            // into transparent background at their borders.
            cairo_pattern_set_extend(pattern, CAIRO_EXTEND_PAD);
            // Offset the pattern so drawing starts at srcRect.x/srcRect.y.
            cairo_matrix_t matrix;
            cairo_matrix_init_translate(&matrix, src.x, src.y);
            cairo_pattern_set_matrix(pattern, &matrix);
            cairo_set_source(cr, pattern);
            cairo_pattern_destroy(pattern);
            cairo_paint_with_alpha(cr, command.paint.color.a);
        }
        cairo_restore(cr);
    }

    private void drawTextCommand(cairo_t* cr, const ref Command command)
    {
        const auto text = command.text;
        if (text.font is null)
            return;
        // The display list is read-only here; the face only mutates its
        // internal raster cache, and the underlying instance is mutable.
        auto face = cast(FontFace) text.font;
        const color = command.paint.color;
        cairo_set_source_rgba(cr, color.r, color.g, color.b, color.a);
        // Glyphs are rasterized at physical resolution (logical size * DPR)
        // and drawn in a coordinate space scaled by 1/DPR, cancelling the
        // frame's DPR scale so each bitmap pixel lands on one physical pixel.
        const double physicalSize = text.size * _dpr;
        foreach (glyph; text.glyphs)
        {
            GlyphEntry* entry = glyphSurface(face, glyph.glyphId, physicalSize);
            if (entry is null)
                continue;
            // Snap the pen/baseline to the physical pixel grid so the 1:1
            // glyph bitmap is blitted without fractional resampling blur.
            const double penX = round((command.origin.x + glyph.x) * _dpr) / _dpr;
            const double penY = round((command.origin.y + glyph.y) * _dpr) / _dpr;
            const double x = penX + entry.left / _dpr;
            const double y = penY - entry.top / _dpr;
            cairo_save(cr);
            cairo_translate(cr, x, y);
            cairo_scale(cr, 1.0 / _dpr, 1.0 / _dpr);
            cairo_mask_surface(cr, entry.surface, 0, 0);
            cairo_restore(cr);
        }
    }

    private GlyphEntry* glyphSurface(FontFace face, uint glyphId, double physicalSizePx)
    {
        const int pixelHeight = physicalSizePx >= 1 ? cast(int)(physicalSizePx + 0.5) : 1;
        const GlyphKey key = GlyphKey(face.cacheId, pixelHeight, glyphId);
        if (auto existing = key in _glyphCache)
            return existing.surface !is null ? existing : null;

        const GlyphBitmap bitmap = face.rasterizeGlyph(glyphId, physicalSizePx);
        if (bitmap.width <= 0 || bitmap.height <= 0 || bitmap.coverage.length == 0)
        {
            // Remember blank glyphs such as spaces, too.
            _glyphCache[key] = GlyphEntry.init;
            return null;
        }

        const int stride = cairo_format_stride_for_width(CAIRO_FORMAT_A8, bitmap.width);
        ubyte[] data = new ubyte[](cast(ulong) stride * bitmap.height);
        foreach (row; 0 .. bitmap.height)
        {
            const ulong source = cast(ulong) row * bitmap.width;
            const ulong destination = cast(ulong) row * stride;
            data[destination .. destination + bitmap.width] = bitmap
                .coverage[source .. source + bitmap.width];
        }
        auto surface = cairo_image_surface_create_for_data(data.ptr,
                CAIRO_FORMAT_A8, bitmap.width, bitmap.height, stride);
        if (surface is null || cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS)
        {
            if (surface !is null)
                cairo_surface_destroy(surface);
            return null;
        }
        GlyphEntry entry;
        entry.surface = surface;
        entry.data = data;
        entry.left = bitmap.left;
        entry.top = bitmap.top;
        _glyphCache[key] = entry;
        return key in _glyphCache;
    }
}

private string cSdlError()
{
    const auto err = SDL_GetError();
    if (err is null)
        return "unknown SDL error";
    return fromStringz(err).idup;
}

private void applyPaint(cairo_t* cr, const Paint paint)
{
    if (paint.kind == PaintKind.linearGradient && paint.stops.length >= 2)
    {
        auto pattern = cairo_pattern_create_linear(paint.start.x,
                paint.start.y, paint.end.x, paint.end.y);
        if (pattern !is null)
        {
            foreach (stop; paint.stops)
            {
                cairo_pattern_add_color_stop_rgba(pattern, stop.offset,
                        stop.color.r, stop.color.g, stop.color.b, stop.color.a);
            }
            cairo_set_source(cr, pattern);
            cairo_pattern_destroy(pattern);
            return;
        }
    }
    cairo_set_source_rgba(cr, paint.color.r, paint.color.g, paint.color.b, paint.color.a);
}

private void roundedRectPath(cairo_t* cr, Rect rect, double radius)
{
    double r = radius;
    const double half = (rect.width < rect.height ? rect.width : rect.height) / 2;
    if (r > half)
        r = half;
    if (r <= 0)
    {
        cairo_rectangle(cr, rect.x, rect.y, rect.width, rect.height);
        return;
    }
    cairo_new_sub_path(cr);
    cairo_arc(cr, rect.x + rect.width - r, rect.y + r, r, -PI / 2, 0);
    cairo_arc(cr, rect.x + rect.width - r, rect.y + rect.height - r, r, 0, PI / 2);
    cairo_arc(cr, rect.x + r, rect.y + rect.height - r, r, PI / 2, PI);
    cairo_arc(cr, rect.x + r, rect.y + r, r, PI, 3 * PI / 2);
    cairo_close_path(cr);
}

unittest
{
    import dovetail.color : Color, GradientStop;

    // Offscreen smoke test: every command kind executes and produces pixels.
    auto renderer = new CairoRenderer();
    import dovetail.render.displaylist : DisplayList;
    import dovetail.geometry : Vec2;

    DisplayList list;
    list.fillRect(Rect(0, 0, 100, 80), Paint.solid(Color.white));
    list.fillRect(Rect(10, 10, 30, 20), Paint.linearGradient(Vec2(10, 10),
            Vec2(40, 30), [
                GradientStop(0, Color.red), GradientStop(1, Color.blue)
    ]));
    list.strokeRect(Rect(50, 10, 30, 20), Paint.solid(Color.black), 2);
    list.fillRoundedRect(Rect(10, 40, 40, 30), 8, Paint.solid(Color.green));
    list.strokeRoundedRect(Rect(55, 40, 35, 30), 6, Paint.solid(Color.blue), 2);
    list.pushClipRect(Rect(0, 0, 50, 80));
    list.fillRect(Rect(40, 0, 30, 30), Paint.solid(Color.red));
    list.popClip();
    list.pushTransform(Mat2D.translation(20, 20));
    list.fillRect(Rect(0, 0, 5, 5), Paint.solid(Color.black));
    list.popTransform();

    // Tiny 2x2 RGBA image drawn scaled.
    const ubyte[16] rgba = [
        255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255,
    ];
    const auto imageId = renderer.addImage(2, 2, rgba[]);
    list.drawImage(imageId, Rect(0, 0, 2, 2), Rect(0, 0, 10, 10));

    renderer.beginFrame(Size(100, 80), 1.0);
    assert(!renderer.onScreen);
    renderer.draw(list);
    renderer.endFrame();
    assert(renderer.hasFrame);
    assert(renderer.framePixelSize() == Size(100, 80));
    const pixels = renderer.framePixels();
    assert(pixels.length == 100 * 80 * 4);
    // Top-left pixel is from the drawn 2x2 image: red component first in
    // pixel order is last? Cairo BGRA bytes: B,G,R,A. Red pixel -> B=0,G=0,R=255.
    assert(pixels[0] == 0 && pixels[1] == 0 && pixels[2] == 255 && pixels[3] == 255);

    // Re-render at DPR 2 scales logical output into physical pixels.
    renderer.beginFrame(Size(200, 160), 2.0);
    renderer.draw(list);
    renderer.endFrame();
    assert(renderer.framePixelSize() == Size(200, 160));
    assert(renderer.framePixels().length == 200 * 160 * 4);

    renderer.close();
    renderer.close(); // idempotent
    assert(!renderer.hasFrame);
    assert(!renderer.savePng("/nonexistent/dovetail.png"));
}

unittest
{
    import dovetail.color : Color;
    import dovetail.platform : WindowSpec;
    import dovetail.platform.sdl : SdlPlatform;

    // Error paths in offscreen mode.
    auto offscreen = new CairoRenderer();
    DisplayList list;
    list.fillRect(Rect(0, 0, 4, 4), Paint.solid(Color.white));

    bool threw;
    try
        offscreen.draw(list);
    catch (RenderException)
        threw = true;
    assert(threw, "draw requires beginFrame");

    threw = false;
    try
        offscreen.endFrame();
    catch (RenderException)
        threw = true;
    assert(threw, "endFrame requires beginFrame");

    offscreen.beginFrame(Size(8, 8), 1.0);
    threw = false;
    try
        offscreen.beginFrame(Size(8, 8), 1.0);
    catch (RenderException)
        threw = true;
    assert(threw, "nested beginFrame is rejected");
    offscreen.endFrame();
    assert(!offscreen.savePng("/nonexistent-dovetail-dir/out.png"));
    offscreen.close();

    threw = false;
    try
        offscreen.addImage(0, 2, []);
    catch (RenderException)
        threw = true;
    assert(threw);
    threw = false;
    try
        offscreen.addImage(2, 2, new ubyte[3]);
    catch (RenderException)
        threw = true;
    assert(threw);

    version (Posix)
    {
        import core.sys.posix.stdlib : setenv;

        setenv("SDL_VIDEO_DRIVER", "dummy", 1);

        auto platform = new SdlPlatform();
        platform.open(WindowSpec("cairo onscreen test", 64, 48));
        scope (exit)
            platform.close();
        auto onscreen = new CairoRenderer(platform, false);
        scope (exit)
            onscreen.close();
        assert(onscreen.onScreen);

        DisplayList scene;
        scene.fillRect(Rect(0, 0, 64, 48), Paint.solid(Color(0.1f, 0.2f, 0.3f)));
        onscreen.beginFrame(platform.pixelSize, platform.devicePixelRatio);
        onscreen.draw(scene);
        onscreen.endFrame();
        // Second frame reuses the SDL texture.
        onscreen.beginFrame(platform.pixelSize, platform.devicePixelRatio);
        onscreen.draw(scene);
        onscreen.endFrame();

        // A closed platform cannot back an on-screen renderer.
        auto closedPlatform = new SdlPlatform();
        bool rejected;
        try
        {
            const bad = new CairoRenderer(closedPlatform);
            assert(bad is null, "closed platform must be rejected");
        }
        catch (RenderException)
        {
            rejected = true;
        }
        assert(rejected);
    }
}

unittest
{
    import dovetail.color : Color;
    import dovetail.geometry : Vec2;
    import dovetail.text : shapeText, TextStyle;

    // Blank glyphs are cached like all others, and frames of changing size
    // work during a live resize.
    auto renderer = new CairoRenderer();
    scope (exit)
        renderer.close();
    auto font = FontFace.load("tests/fonts/DejaVuSans.ttf");
    DisplayList list;
    list.drawText(shapeText(TextStyle.make(font, 14), "a b"), Vec2(2, 2),
            Paint.solid(Color.black));
    renderer.setLiveResize(true);
    renderer.setLiveResize(true);
    foreach (width; [80, 60, 100])
    {
        renderer.beginFrame(Size(width, 40), 1);
        renderer.draw(list);
        renderer.endFrame();
        assert(renderer.framePixels.length == width * 40 * 4);
        assert(renderer._glyphCache.length == 3);
    }
    renderer.setLiveResize(false);
}
