/**
 * Golden-image test helper.
 *
 * `expectGolden(name, renderer)` compares the renderer's current pixel buffer
 * with `tests/golden/<name>.png`. Pixel differences are tolerated up to
 * {@link goldenChannelTolerance} per channel for at most
 * {@link goldenMismatchFraction} of pixels (anti-aliasing and Cairo
 * deterministic output make mismatches tiny for equivalent builds).
 *
 * When the environment variable `DGUI_UPDATE_GOLDENS` is set to a non-empty
 * value other than `0`, the helper writes the rendered frame to the golden
 * path instead of comparing. Use `scripts/update-goldens.sh`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.testing.golden;

version (unittest)
{
    import dgui.internal.c.cairo;
    import dgui.render.cairo : CairoRenderer;
    import std.file : exists;
    import std.format : format;
    import std.process : environment;
    import std.string : toStringz;

    /// Maximum allowed absolute difference (0..255) per channel for a pixel to
    /// count as matching.
    enum int goldenChannelTolerance = 8;

    /// Maximum fraction of pixels allowed to exceed the channel tolerance.
    enum double goldenMismatchFraction = 0.01;

    /**
     * Checks the renderer's latest frame against the golden PNG `name`.
     * Updates the golden instead when `DGUI_UPDATE_GOLDENS` requests it.
     */
    void expectGolden(string name, CairoRenderer renderer)
    {
        assert(renderer !is null && renderer.hasFrame,
                "expectGolden requires a renderer with a rendered frame");
        const string path = "tests/golden/" ~ name ~ ".png";
        const string update = environment.get("DGUI_UPDATE_GOLDENS", "");
        if (update.length > 0 && update != "0")
        {
            const bool written = renderer.savePng(path);
            assert(written, format("failed to write golden image %s", path));
            return;
        }

        assert(exists(path),
                format("missing golden image %s; run ./scripts/update-goldens.sh", path));
        auto surface = cairo_image_surface_create_from_png(toStringz(path));
        assert(surface !is null && cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS,
                format("failed to decode golden image %s", path));
        scope (exit)
            cairo_surface_destroy(surface);

        const int goldenWidth = cairo_image_surface_get_width(surface);
        const int goldenHeight = cairo_image_surface_get_height(surface);
        const int goldenStride = cairo_image_surface_get_stride(surface);
        const auto actualSize = renderer.framePixelSize();
        assert(actualSize.width == goldenWidth && actualSize.height == goldenHeight,
                format("golden %s is %dx%d pixels but rendered frame is %dx%d; "
                    ~ "run ./scripts/update-goldens.sh if intentional",
                    name, goldenWidth, goldenHeight, cast(int) actualSize.width,
                    cast(int) actualSize.height));

        cairo_surface_flush(surface);
        const auto goldenData = cairo_image_surface_get_data(surface);
        const auto actual = renderer.framePixels();
        const ulong totalPixels = cast(ulong) goldenWidth * goldenHeight;
        ulong mismatchedPixels;
        int maxChannelDiff;

        foreach (y; 0 .. goldenHeight)
        {
            const ulong actualRow = cast(ulong) y * goldenWidth * 4;
            const ulong goldenRow = cast(ulong) y * goldenStride;
            foreach (x; 0 .. goldenWidth)
            {
                int pixelDiff;
                foreach (channel; 0 .. 4)
                {
                    const int actualValue = actual[actualRow + cast(ulong) x * 4 + channel];
                    const int goldenValue = goldenData[goldenRow + cast(ulong) x * 4 + channel];
                    const int diff = actualValue > goldenValue ? actualValue - goldenValue
                        : goldenValue - actualValue;
                    if (diff > pixelDiff)
                        pixelDiff = diff;
                }
                if (pixelDiff > maxChannelDiff)
                    maxChannelDiff = pixelDiff;
                if (pixelDiff > goldenChannelTolerance)
                    mismatchedPixels++;
            }
        }

        const double fraction = totalPixels > 0 ? cast(double) mismatchedPixels / cast(double) totalPixels
            : 0;
        const string message = format("golden %s mismatch: %d/%d pixels (%.2f%%) exceed per-channel tolerance %d; "
                ~ "max channel diff %d. Run ./scripts/update-goldens.sh if intentional.",
                name, mismatchedPixels, totalPixels, fraction * 100.0,
                goldenChannelTolerance, maxChannelDiff);
        assert(fraction <= goldenMismatchFraction, message);
    }
}
