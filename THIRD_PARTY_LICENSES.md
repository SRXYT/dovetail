# Third-party licenses

Dovetail's own code is licensed under the MIT License (see [LICENSE](LICENSE)).
Dovetail links dynamically against system-installed third-party libraries; the
libraries are not vendored or redistributed in this repository.

| Component | Version tested | License | Used for | Notes |
| --------- | -------------- | ------- | -------- | ----- |
| SDL3      | 3.4.22         | zlib License | Window creation, event loop, input, texture presentation (M0+) | Dynamically linked (`libSDL3`). Permissive; no source-copy obligations for dynamic linking. |
| Cairo     | 1.18.6         | GNU LGPL-2.1 **or** MPL-1.1 (dual) | 2D vector rendering backend (M0+, MVP) | Dynamically linked against the system library. If Dovetail is ever distributed with a bundled Cairo, review LGPL/MPL obligations first. |
| FreeType  | 2.15.0         | FreeType License (FTL) or GPLv2 | Glyph rasterization (M4+) | Dynamically linked. FTL requires the attribution notice in documentation: *"Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved."* |
| HarfBuzz  | 15.2.0         | MIT (old MIT) | Text shaping (M4+) | Dynamically linked; headers consumed via ImportC and the project's `src/dovetail/internal/c/harfbuzz_shim.h` (MIT). |

## GPU and image decoding dependencies (M6)

| Component | Version tested | License | Used for | Notes |
| --------- | -------------- | ------- | -------- | ----- |
| wgpu-native | v29.0.1.1 (prebuilt macOS arm64 release) | MIT OR Apache-2.0 (see `third_party/wgpu-native/LICENSE.MIT` / `LICENSE.APACHE`) | GPU renderer backend (`dovetail.render.gpu`), Metal first | Headers (`webgpu.h`, `wgpu.h`) vendored under `third_party/wgpu-native/include/webgpu/`; `libwgpu_native.dylib` is downloaded by `scripts/fetch-wgpu.sh`, SHA-256 verified, and dynamically linked. Full source: https://github.com/gfx-rs/wgpu-native |
| stb_image (nothings/stb) | vendored snapshot (`src/dovetail/internal/c/stb_image.h`) | Public Domain (Unlicense) or MIT — dual, see end of header | PNG/JPEG/BMP decoding (`dovetail.image`) | Compiled once into `libdovetail_stb.a` by `scripts/build-stb.sh`; wrapper `stb_image_impl.c` is project MIT code. |

Development/tooling note: the `--backend=wgpu` window path uses macOS
Objective-C runtime calls (`objc_msgSend`, `sel_registerName`) from the system
libobjc via the SDL3 Metal view; no extra shipped runtime library is needed.

## Test-only assets

| Asset | License | Used for | Notes |
| ----- | ------- | -------- | ----- |
| DejaVu Sans (`tests/fonts/DejaVuSans.ttf`) | Bitstream Vera Fonts Copyright + Arev Fonts Copyright; DejaVu changes public domain (see `tests/fonts/LICENSE_DEJAVU.txt`) | Deterministic golden-image tests and examples (`render_demo`) | Test/demo asset only; not linked into the Dovetail library. |

FTL attribution for distributed applications: *"Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved."*

## Development-only tools (not part of the Dovetail runtime)

| Tool | License | Purpose |
| ---- | ------- | ------- |
| LDC  | BSD-3-Clause / others (see upstream) | D compiler |
| dub  | MIT | Build tool / package manager |
| dfmt | MIT | Formatter |
| dscanner | MPL-2.0 | Linter |

## Notes for application developers

- You distribute applications that link against these system libraries; they
  remain separate works under their own licenses.
- Include the MIT notice for Dovetail (copyright © 2026 Liam Pegus) in your
  distributed application's notices/about information, as required by the MIT
  license.
- License texts for the system libraries are available in their Homebrew
  Cellar directories (for example `/opt/homebrew/Cellar/sdl3/<version>/`) or
  from the upstream projects.
