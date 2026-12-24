# Third-party licenses

dgui's own code is licensed under the MIT License (see [LICENSE](LICENSE)).
dgui links dynamically against system-installed third-party libraries; the
libraries are not vendored or redistributed in this repository.

| Component | Version tested | License | Used for | Notes |
| --------- | -------------- | ------- | -------- | ----- |
| SDL3      | 3.4.22         | zlib License | Window creation, event loop, input, texture presentation (M0+) | Dynamically linked (`libSDL3`). Permissive; no source-copy obligations for dynamic linking. |
| Cairo     | 1.18.6         | GNU LGPL-2.1 **or** MPL-1.1 (dual) | 2D vector rendering backend (M0+, MVP) | Dynamically linked against the system library. If dgui is ever distributed with a bundled Cairo, review LGPL/MPL obligations first. |
| FreeType  | 2.15.0         | FreeType License (FTL) or GPLv2 | Glyph rasterization (M4+) | Dynamically linked. FTL requires the attribution notice in documentation: *"Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved."* |
| HarfBuzz  | 15.2.0         | MIT (old MIT) | Text shaping (M4+) | Dynamically linked; headers consumed via ImportC and the project's `src/dgui/internal/c/harfbuzz_shim.h` (MIT). |

## Test-only assets

| Asset | License | Used for | Notes |
| ----- | ------- | -------- | ----- |
| DejaVu Sans (`tests/fonts/DejaVuSans.ttf`) | Bitstream Vera Fonts Copyright + Arev Fonts Copyright; DejaVu changes public domain (see `tests/fonts/LICENSE_DEJAVU.txt`) | Deterministic golden-image tests and examples (`render_demo`) | Test/demo asset only; not linked into the dgui library. |

FTL attribution for distributed applications: *"Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved."*

## Development-only tools (not part of the dgui runtime)

| Tool | License | Purpose |
| ---- | ------- | ------- |
| LDC  | BSD-3-Clause / others (see upstream) | D compiler |
| dub  | MIT | Build tool / package manager |
| dfmt | MIT | Formatter |
| dscanner | MPL-2.0 | Linter |

## Notes for application developers

- You distribute applications that link against these system libraries; they
  remain separate works under their own licenses.
- Include the MIT notice for dgui (copyright © 2026 Liam Pegus) in your
  distributed application's notices/about information, as required by the MIT
  license.
- License texts for the system libraries are available in their Homebrew
  Cellar directories (for example `/opt/homebrew/Cellar/sdl3/<version>/`) or
  from the upstream projects.
