/**
 * ImportC access to the vendored wgpu-native v29 headers (webgpu.h + wgpu.h).
 *
 * Internal — not part of the public API. Headers are vendored under
 * third_party/wgpu-native/include/webgpu (MIT/Apache-2.0); the matching
 * libwgpu_native.dylib is installed by scripts/fetch-wgpu.sh. Compiled only
 * in the DUB configuration `wgpu`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.c.wgpu;

public import webgpu;
public import wgpu;
