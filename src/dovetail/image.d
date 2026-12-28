/**
 * Image decoding via stb_image: PNG, JPEG, and BMP bytes into RGBA8 pixels.
 *
 * MVP scope: decode images for direct use with renderer backends
 * (`renderer.addImage(image.width, image.height, image.rgba)`) and tests.
 * An `Image` widget that owns renderer image handles is a future addition.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.image;

import dovetail.geometry : Size;
import dovetail.internal.c.stb_image;
import std.file : read;
import std.format : format;
import std.string : fromStringz;

/// Error raised when image bytes cannot be decoded.
final class ImageException : Exception
{
    /// Creates an image exception with `message`.
    this(string message, string file = __FILE__, size_t line = __LINE__, Throwable next = null) @safe
    {
        super(message, file, line, next);
    }
}

/**
 * Decoded image: RGBA8 pixel data (byte order R,G,B,A, straight alpha),
 * row-major from top to bottom.
 */
struct Image
{
    /// Width in pixels.
    int width;
    /// Height in pixels.
    int height;
    /// `width * height * 4` bytes of RGBA8 data.
    ubyte[] rgba;

    /// Pixel dimensions as a `Size` (width/height read as double).
    @property Size size() const
    {
        return Size(width, height);
    }
}

/**
 * Decodes PNG, JPEG, or BMP bytes into an RGBA8 {@link Image}.
 * Throws {@link ImageException} for empty/corrupt/unsupported data.
 */
Image decodeImage(const(ubyte)[] encoded)
{
    if (encoded.length == 0)
        throw new ImageException("image data is empty");
    int width, height, channels;
    auto pixels = dovetail_stbi_load(encoded.ptr, cast(int) encoded.length,
            &width, &height, &channels);
    if (pixels is null)
    {
        auto reason = dovetail_stbi_reason();
        const string message = reason is null ? "unknown stb_image error" : fromStringz(reason)
            .idup;
        throw new ImageException("failed to decode image: " ~ message);
    }
    scope (exit)
        dovetail_stbi_free(pixels);
    if (width <= 0 || height <= 0)
        throw new ImageException(format("decoded image has invalid dimensions %dx%d",
                width, height));
    const size_t count = cast(size_t) width * height * 4;
    Image image;
    image.width = width;
    image.height = height;
    image.rgba = pixels[0 .. count].dup;
    return image;
}

/// Reads `path` and decodes it with {@link decodeImage}.
Image loadImage(string path)
{
    const bytes = cast(const(ubyte)[]) read(path);
    return decodeImage(bytes);
}

unittest
{
    import std.file : exists, remove;

    // Decode an existing committed golden PNG (220x140).
    const string goldenPath = "tests/golden/shapes.png";
    assert(exists(goldenPath));
    const image = loadImage(goldenPath);
    assert(image.width == 220 && image.height == 140);
    assert(image.size == Size(220, 140));
    assert(image.rgba.length == 220 * 140 * 4);
    // Top-left pixel is part of the dark background gradient.
    assert(image.rgba[3] == 255);
    assert(image.rgba[0] < 80 && image.rgba[1] < 80 && image.rgba[2] < 80);

    // Invalid data raises ImageException.
    bool threw;
    try
    {
        const invalid = decodeImage([]);
        assert(invalid.width == 0, "empty data must throw");
    }
    catch (ImageException)
        threw = true;
    assert(threw);
    threw = false;
    try
    {
        const invalid = decodeImage(cast(const(ubyte)[])[1, 2, 3, 4, 5]);
        assert(invalid.width == 0, "garbage data must throw");
    }
    catch (ImageException)
        threw = true;
    assert(threw);
}

unittest
{
    import std.base64 : Base64;

    // An 8x8 JPEG in one color; its compression may shift colors slightly.
    const jpeg = loadImage("tests/images/solid.jpg");
    assert(jpeg.width == 8 && jpeg.height == 8);
    foreach (channel, expected; [200, 120, 40, 255])
        assert(jpeg.rgba[channel] >= expected - 4 && jpeg.rgba[channel] <= expected + 4);

    // A 1x2 BMP, stored from the bottom row up.
    static immutable bmpData = "Qk0+AAAAAAAAADYAAAAoAAAAAQAAAAIAAAABABgAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAKHjIAAECAwA=";
    const bmp = decodeImage(Base64.decode(bmpData));
    assert(bmp.width == 1 && bmp.height == 2);
    assert(bmp.rgba == [3, 2, 1, 255, 200, 120, 40, 255]);
}
