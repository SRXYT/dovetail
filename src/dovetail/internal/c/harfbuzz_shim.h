/*
 * Project-owned shim that exposes HarfBuzz's main API and OpenType font
 * functions (hb-ot.h) as one ImportC header. HarfBuzz ships hb-ot.h with a
 * hyphen, which cannot be named by a D module identifier, hence this shim.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
#ifndef DOVETAIL_HARFBUZZ_SHIM_H
#define DOVETAIL_HARFBUZZ_SHIM_H

#include <harfbuzz/hb.h>
#include <harfbuzz/hb-ot.h>

#endif
