/**
 * ImportC access to the system SDL3 headers.
 *
 * Internal — not part of the public API. All C interop in dgui is quarantined
 * in `dgui.internal.c.*`; public modules must never expose SDL types.
 *
 * Include and link flags live in the root `dub.json` (macOS arm64 Tier 1).
 * See docs/decisions/0002-importc-binding-strategy.md.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.c.sdl;

public import SDL3.SDL;

/**
 * Values of the SDL_WINDOW_* macros used by dgui, mirrored as D enums.
 *
 * Those macros expand through `SDL_UINT64_C(...)` / token pasting, which
 * ImportC cannot fold when they appear in expression position. Keeping the
 * numeric values here confines the workaround to the interop layer.
 */
enum : SDL_WindowFlags
{
    /// SDL_WINDOW_FULLSCREEN
    dguiWindowFullscreen = 0x0000000000000001,
    /// SDL_WINDOW_BORDERLESS
    dguiWindowBorderless = 0x0000000000000010,
    /// SDL_WINDOW_RESIZABLE
    dguiWindowResizable = 0x0000000000000020,
    /// SDL_WINDOW_MAXIMIZED
    dguiWindowMaximized = 0x0000000000000080,
    /// SDL_WINDOW_HIGH_PIXEL_DENSITY
    dguiWindowHighPixelDensity = 0x0000000000002000,
    /// SDL_WINDOW_METAL
    dguiWindowMetal = 0x0000000020000000,
}
