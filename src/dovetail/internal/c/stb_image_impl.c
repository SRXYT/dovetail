/*
 * Project-owned C shim with the stb_image implementation. The D compiler
 * builds it (ImportC); it cannot parse the CPU intrinsics, hence NO_SIMD.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 * stb_image.h is public domain / MIT (see header for full text).
 */
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_ONLY_JPEG
#define STBI_ONLY_BMP
#define STBI_NO_STDIO
#define STBI_NO_SIMD
#include "stb_image.h"

unsigned char *dovetail_stbi_load(const unsigned char *data, int length, int *width,
                             int *height, int *channels) {
    return stbi_load_from_memory(data, length, width, height, channels, 4);
}

void dovetail_stbi_free(void *pointer) { stbi_image_free(pointer); }

const char *dovetail_stbi_reason(void) { return stbi_failure_reason(); }
