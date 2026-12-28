# ADR 0015 — Dovetail as a DUB package

- Status: Accepted
- Date: 2026-12-28
- Changes [ADR 0007](0007-gpu-backend-animations-images-debug.md), which required
  two setup scripts

## Context

Building Dovetail needed `scripts/build-stb.sh` and `scripts/fetch-wgpu.sh`,
which put libraries and headers into the Homebrew folders. DUB downloads only the
source of a package, so an application that depended on Dovetail through a
registry failed to compile and link.

## Decision

- **stb_image is compiled by LDC** through `sourceFiles`. ImportC cannot parse
  the CPU intrinsics of stb_image, so `STBI_NO_SIMD` turns them off.
- **The wgpu renderer is the DUB configuration `wgpu`.** It sets the version
  `DovetailWgpu`, uses the vendored headers and links the library. The default
  configuration leaves out `dovetail.render.gpu`. Tests always include it.
- **Asking for `"wgpu"` without the configuration** throws an exception that says
  what to add to `dub.json`.
- **`scripts/test-package.sh` installs the last commit as a package** in an empty
  folder and runs an application against it. CI does this on a machine that has
  only the Homebrew libraries.

## Consequences

- Applications need `brew install sdl3 cairo freetype harfbuzz` and nothing else
  for the default renderer. `systemDependencies` names them when linking fails.
- Applications that use the GPU renderer must select it, and still install the
  library with `scripts/fetch-wgpu.sh`.
- JPEG decoding does not use SIMD. Decoded pixels are unchanged.
- The Homebrew paths in `dub.json` remain, so the package is for macOS arm64.
