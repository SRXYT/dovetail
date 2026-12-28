/**
 * The renderer interface implemented by rendering backends.
 *
 * A backend (Cairo for the M4 reference implementation, wgpu-native for the
 * M6 GPU implementation) consumes {@link DisplayList} recordings and paints
 * them to a surface.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.render.renderer;

import dovetail.geometry : Size;
import dovetail.render.displaylist : DisplayList;

@safe:

/// Error raised when a rendering backend cannot create or present a frame.
final class RenderException : Exception
{
    /// Creates a render exception with `message`.
    this(string message, string file = __FILE__, size_t line = __LINE__, Throwable next = null) @safe
    {
        super(message, file, line, next);
    }
}

/**
 * Rendering backend contract.
 *
 * A frame is bracketed by {@link beginFrame} and {@link endFrame}. Between
 * them the caller invokes {@link draw} one or more times. All drawing
 * commands use logical pixels; `devicePixelRatio` passed to `beginFrame`
 * maps them to the physical pixel size.
 */
interface Renderer
{
    /**
     * Starts a frame targeting a surface of `pixelSize` physical pixels at
     * the given `devicePixelRatio` (physical pixels per logical pixel).
     */
    void beginFrame(Size pixelSize, double devicePixelRatio);

    /**
     * Executes `list` in order. Clip pushes and pops must be balanced within
     * a single call. Implementations should ignore drawing outside the
     * target surface.
     */
    void draw(const DisplayList list);

    /// Finishes the frame and presents the surface.
    void endFrame();

    /**
     * Registers an RGBA8 image (straight alpha, row-major) and returns an
     * opaque handle for `DisplayList.drawImage`. The image remains valid
     * until the renderer is closed.
     */
    uint addImage(int width, int height, const(ubyte)[] rgba);

    /// Releases an image handle returned by {@link addImage}. Unknown handles
    /// are ignored and calling twice is safe.
    void removeImage(uint imageId);

    /// Releases backend resources. Idempotent; called before the platform closes.
    void close();
}

/**
 * Optional interface of renderers that present differently while the user
 * resizes the window. Waiting for the display would hold up the drag, because
 * the system moves the window edge only after the frame is done.
 */
interface LiveResizeRenderer
{
    /// Enters or leaves live resizing. While active, `endFrame` should present
    /// without waiting for the display.
    void setLiveResize(bool active);
}

unittest
{
    import dovetail.color : Color, Paint;
    import dovetail.geometry : Rect;

    static final class FakeRenderer : Renderer
    {
        Size lastPixelSize;
        double lastRatio;
        int begins;
        int draws;
        int ends;
        size_t lastCommandCount;

        void beginFrame(Size pixelSize, double devicePixelRatio)
        {
            lastPixelSize = pixelSize;
            lastRatio = devicePixelRatio;
            begins++;
        }

        void draw(const DisplayList list)
        {
            draws++;
            lastCommandCount = list.length;
        }

        void endFrame()
        {
            ends++;
        }

        void close()
        {
            closes++;
        }

        int closes;

        uint nextImageId = 1;
        uint addImage(int width, int height, const(ubyte)[] rgba)
        {
            cast(void) width;
            cast(void) height;
            cast(void) rgba;
            return nextImageId++;
        }

        void removeImage(uint imageId)
        {
            cast(void) imageId;
        }
    }

    Renderer renderer = new FakeRenderer();
    DisplayList list;
    list.fillRect(Rect(0, 0, 10, 10), Paint.solid(Color.white));

    renderer.beginFrame(Size(200, 100), 2.0);
    renderer.draw(list);
    renderer.endFrame();

    const imageId = renderer.addImage(1, 1, cast(const(ubyte)[])[1, 2, 3, 4]);
    assert(imageId == 1);
    renderer.removeImage(imageId);
    renderer.removeImage(999);
    auto fake = cast(FakeRenderer) renderer;
    assert(fake.begins == 1 && fake.draws == 1 && fake.ends == 1);
    assert(fake.lastPixelSize == Size(200, 100));
    assert(fake.lastRatio == 2.0);
    assert(fake.lastCommandCount == 1);
}
