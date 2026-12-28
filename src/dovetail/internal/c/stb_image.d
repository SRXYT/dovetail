/**
 * Declarations for the project's stb_image C shim, `stb_image_impl.c`, which
 * `dub.json` compiles together with the library.
 *
 * Internal — not part of the public API.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.c.stb_image;

extern (C) nothrow @nogc:

/// Decodes PNG/JPEG/BMP bytes into a newly allocated RGBA8 buffer, or null.
ubyte* dovetail_stbi_load(const(ubyte)* data, int length, int* width, int* height, int* channels);

/// Frees a buffer returned by dovetail_stbi_load.
void dovetail_stbi_free(void* pointer);

/// Human-readable reason for the last decode failure.
const(char)* dovetail_stbi_reason();
