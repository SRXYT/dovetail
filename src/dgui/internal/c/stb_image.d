/**
 * Declarations for the project's stb_image C shim (compiled once into
 * libdgui_stb.a by scripts/build-stb.sh).
 *
 * Internal — not part of the public API.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.c.stb_image;

extern (C) nothrow @nogc:

/// Decodes PNG/JPEG/BMP bytes into a newly allocated RGBA8 buffer, or null.
ubyte* dgui_stbi_load(const(ubyte)* data, int length, int* width, int* height, int* channels);

/// Frees a buffer returned by dgui_stbi_load.
void dgui_stbi_free(void* pointer);

/// Human-readable reason for the last decode failure.
const(char)* dgui_stbi_reason();
