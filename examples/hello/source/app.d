/**
 * Hello window, drawn with SDL3 and Cairo directly.
 *
 * Opens an SDL3 window and presents a Cairo-rendered frame each iteration.
 * Its job is to prove the Tier 1 toolchain end to end: LDC + ImportC
 * bindings + SDL3 + Cairo on macOS arm64.
 *
 * Usage:
 *   dub run --compiler=ldc2 -- --frames=60   # exit after 60 frames
 *   dub run --compiler=ldc2                  # run until closed (Esc quits)
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dovetail.internal.c.cairo;
import dovetail.internal.c.sdl;
import std.conv : to;
import std.math : PI, sin;
import std.stdio : stderr, writeln;
import std.string : startsWith, toStringz;

private enum string windowTitle = "Dovetail — hello";
private enum int initialWidth = 720;
private enum int initialHeight = 440;

int main(string[] args)
{
    int maxFrames; // 0 = run until the window is closed
    foreach (arg; args[1 .. $])
    {
        if (arg.startsWith("--frames="))
        {
            maxFrames = to!int(arg["--frames=".length .. $]);
        }
        else if (arg == "--help" || arg == "-h")
        {
            writeln("usage: hello [--frames=N]");
            return 0;
        }
        else
        {
            stderr.writeln("unknown argument: ", arg);
            return 2;
        }
    }

    if (!SDL_Init(SDL_INIT_VIDEO))
    {
        stderr.writeln("SDL_Init failed: ", SDL_GetError());
        return 1;
    }
    scope (exit)
        SDL_Quit();

    auto window = SDL_CreateWindow(toStringz(windowTitle), initialWidth,
            initialHeight, dovetailWindowResizable | dovetailWindowHighPixelDensity);
    if (window is null)
    {
        stderr.writeln("SDL_CreateWindow failed: ", SDL_GetError());
        return 1;
    }
    scope (exit)
        SDL_DestroyWindow(window);

    auto renderer = SDL_CreateRenderer(window, null);
    if (renderer is null)
    {
        stderr.writeln("SDL_CreateRenderer failed: ", SDL_GetError());
        return 1;
    }
    scope (exit)
        SDL_DestroyRenderer(renderer);

    int pixelW, pixelH;
    ubyte[] pixels;
    cairo_surface_t* surface;
    cairo_t* cr;
    SDL_Texture* texture;
    int texW, texH;

    void releaseFrame()
    {
        if (cr !is null)
        {
            cairo_destroy(cr);
            cr = null;
        }
        if (surface !is null)
        {
            cairo_surface_destroy(surface);
            surface = null;
        }
        if (texture !is null)
        {
            SDL_DestroyTexture(texture);
            texture = null;
        }
        texW = 0;
        texH = 0;
    }

    scope (exit)
        releaseFrame();

    bool ensureFrame()
    {
        SDL_GetWindowSizeInPixels(window, &pixelW, &pixelH);
        if (pixelW <= 0 || pixelH <= 0)
            return false;
        if (texture !is null && pixelW == texW && pixelH == texH)
            return true;

        releaseFrame();
        pixels = new ubyte[](cast(ulong) pixelW * pixelH * 4);
        surface = cairo_image_surface_create_for_data(pixels.ptr,
                CAIRO_FORMAT_ARGB32, pixelW, pixelH, pixelW * 4);
        if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS)
        {
            stderr.writeln("cairo surface failed: ",
                    cairo_status_to_string(cairo_surface_status(surface)));
            releaseFrame();
            return false;
        }
        cr = cairo_create(surface);
        texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                SDL_TEXTUREACCESS_STREAMING, pixelW, pixelH);
        if (texture is null)
        {
            stderr.writeln("SDL_CreateTexture failed: ", SDL_GetError());
            releaseFrame();
            return false;
        }
        texW = pixelW;
        texH = pixelH;
        return true;
    }

    void roundedRect(cairo_t* c, double x, double y, double w, double h, double r)
    {
        cairo_new_sub_path(c);
        cairo_arc(c, x + w - r, y + r, r, -PI / 2, 0);
        cairo_arc(c, x + w - r, y + h - r, r, 0, PI / 2);
        cairo_arc(c, x + r, y + h - r, r, PI / 2, PI);
        cairo_arc(c, x + r, y + r, r, PI, 3 * PI / 2);
        cairo_close_path(c);
    }

    void drawFrame(double t)
    {
        const double w = pixelW;
        const double h = pixelH;
        const double scale = (w < h ? w : h) / 440.0;

        // Backdrop: deep slate vertical gradient.
        auto bg = cairo_pattern_create_linear(0, 0, 0, h);
        cairo_pattern_add_color_stop_rgb(bg, 0.0, 0.075, 0.085, 0.125);
        cairo_pattern_add_color_stop_rgb(bg, 1.0, 0.028, 0.032, 0.050);
        cairo_set_source(cr, bg);
        cairo_rectangle(cr, 0, 0, w, h);
        cairo_fill(cr);
        cairo_pattern_destroy(bg);

        // Soft accent glow behind the card.
        auto glow = cairo_pattern_create_radial(w * 0.5, h * 0.48, 0, w * 0.5, h * 0.48, h * 0.62);
        cairo_pattern_add_color_stop_rgba(glow, 0.0, 0.36, 0.29, 0.95, 0.22);
        cairo_pattern_add_color_stop_rgba(glow, 1.0, 0.36, 0.29, 0.95, 0.0);
        cairo_set_source(cr, glow);
        cairo_paint(cr);
        cairo_pattern_destroy(glow);

        // Centered card with a subtle diagonal gradient and hairline border.
        const double cw = w * 0.62;
        const double ch = h * 0.62;
        const double cx = (w - cw) * 0.5;
        const double cy = (h - ch) * 0.5;
        const double radius = 22 * scale;
        roundedRect(cr, cx, cy, cw, ch, radius);
        auto card = cairo_pattern_create_linear(cx, cy, cx + cw, cy + ch);
        cairo_pattern_add_color_stop_rgb(card, 0.0, 0.125, 0.150, 0.220);
        cairo_pattern_add_color_stop_rgb(card, 1.0, 0.075, 0.085, 0.130);
        cairo_set_source(cr, card);
        cairo_fill_preserve(cr);
        cairo_pattern_destroy(card);
        cairo_set_source_rgba(cr, 1, 1, 1, 0.10);
        cairo_set_line_width(cr, 1.5 * scale);
        cairo_stroke(cr);

        // Window-chrome dots.
        void dot(double px, double py, double r, double red, double green, double blue)
        {
            cairo_arc(cr, px, py, r, 0, 2 * PI);
            cairo_set_source_rgb(cr, red, green, blue);
            cairo_fill(cr);
        }

        const double dotR = 5.0 * scale;
        const double dotY = cy + 26 * scale;
        const double dotX = cx + 28 * scale;
        dot(dotX, dotY, dotR, 1.0, 0.37, 0.34);
        dot(dotX + 16 * scale, dotY, dotR, 0.98, 0.74, 0.25);
        dot(dotX + 32 * scale, dotY, dotR, 0.16, 0.78, 0.42);

        // Animated progress ring.
        const double mx = w * 0.5;
        const double my = h * 0.5 + 6 * scale;
        const double ringR = 56 * scale;
        cairo_set_line_width(cr, 10 * scale);
        cairo_set_source_rgba(cr, 1, 1, 1, 0.08);
        cairo_arc(cr, mx, my, ringR, 0, 2 * PI);
        cairo_stroke(cr);

        auto ring = cairo_pattern_create_linear(mx - ringR, my - ringR, mx + ringR, my + ringR);
        cairo_pattern_add_color_stop_rgb(ring, 0.0, 0.49, 0.36, 1.0);
        cairo_pattern_add_color_stop_rgb(ring, 1.0, 0.13, 0.83, 0.93);
        cairo_set_source(cr, ring);
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
        const double sweep = 0.35 + 0.60 * (0.5 + 0.5 * sin(t * 1.4));
        const double start = t * 0.9;
        cairo_arc(cr, mx, my, ringR, start, start + sweep * 2 * PI);
        cairo_stroke(cr);
        cairo_pattern_destroy(ring);

        // Inner disc.
        cairo_arc(cr, mx, my, ringR - 22 * scale, 0, 2 * PI);
        auto disc = cairo_pattern_create_radial(mx - 14 * scale, my - 16 * scale,
                2 * scale, mx, my, ringR);
        cairo_pattern_add_color_stop_rgb(disc, 0.0, 0.20, 0.24, 0.36);
        cairo_pattern_add_color_stop_rgb(disc, 1.0, 0.09, 0.11, 0.18);
        cairo_set_source(cr, disc);
        cairo_fill(cr);
        cairo_pattern_destroy(disc);

        // Placeholder content bars under the ring.
        const double barW = cw * 0.42;
        const double barH = 7 * scale;
        const double barX = mx - barW * 0.5;
        const double bar1Y = my + ringR + 26 * scale;
        cairo_set_source_rgba(cr, 1, 1, 1, 0.16);
        roundedRect(cr, barX, bar1Y, barW, barH, barH * 0.5);
        cairo_fill(cr);
        cairo_set_source_rgba(cr, 1, 1, 1, 0.09);
        roundedRect(cr, barX, bar1Y + 16 * scale, barW * 0.66, barH, barH * 0.5);
        cairo_fill(cr);

        cairo_surface_flush(surface);
    }

    const long startMs = cast(long) SDL_GetTicks();
    int presented;

    while (true)
    {
        SDL_Event ev;
        while (SDL_PollEvent(&ev))
        {
            switch (ev.type)
            {
            case SDL_EVENT_QUIT:
                return 0;
            case SDL_EVENT_KEY_DOWN:
                if (ev.key.key == SDLK_ESCAPE)
                    return 0;
                break;
            default:
                break;
            }
        }

        if (maxFrames > 0 && presented >= maxFrames)
            break;

        if (!ensureFrame())
        {
            SDL_Delay(16);
            continue;
        }

        const double t = cast(double)(cast(long) SDL_GetTicks() - startMs) / 1000.0;
        drawFrame(t);

        SDL_UpdateTexture(texture, null, pixels.ptr, pixelW * 4);
        SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255);
        SDL_RenderClear(renderer);
        SDL_RenderTexture(renderer, texture, null, null);
        SDL_RenderPresent(renderer);
        presented++;

        SDL_Delay(16);
    }

    writeln("hello: presented ", presented, " frame(s) at ", pixelW, "x", pixelH, " pixels");
    return 0;
}
