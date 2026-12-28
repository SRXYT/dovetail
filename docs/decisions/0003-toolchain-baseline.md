# ADR 0003 — Toolchain baseline (macOS arm64)

- Status: Accepted
- Date: 2026-12-24

## Context

Tier 1 for Dovetail 0.1 is macOS arm64. The framework needs a D compiler that
produces native arm64 binaries, links against Homebrew's arm64 SDL3/Cairo
libraries, and supports ImportC for the C headers.

Findings from M0 on the development machine (macOS 27.3, arm64):

- Homebrew `ldc` 1.43.0 is available as a native arm64 bottle; its frontend
  is **DMD v2.113.0** (LLVM 23.1.2).
- Homebrew `dmd` is **disabled** ("unsupported … Requires x86_64
  architecture") and not installed by `brew install dmd`.
- The official `dlang.org/install.sh dmd` installer provides DMD 2.114.0, but
  the macOS tarball is an **x86_64** binary. Under Rosetta it cannot invoke
  the ImportC C preprocessor cleanly on this machine (`xcrun` arch mismatch)
  and could not link the arm64 Homebrew libraries.
- Homebrew `dub` 1.43.0 and `pkg-config`/`pkgconf` work and fetch packages
  from `code.dlang.org`.

## Decision

- **Primary compiler: LDC 1.43.0** (`ldc2`) for both development and release
  builds on macOS arm64.
- **Minimum supported compiler:** LDC 1.43.0 / DMD language frontend
  **2.113.0**. Use stable D2 features only; do not rely on `-preview` flags in
  public builds.
- **dub 1.43.0** for building, testing, and examples.
- **System library baseline:** SDL3 3.4.22, Cairo 1.18.6; FreeType 2.15.0 and
  HarfBuzz 15.2.0 are verified for ImportC parsing and are linked from M4.
  Install with:
  ```sh
  brew install ldc dub sdl3 cairo freetype harfbuzz dfmt dscanner
  ```
- **Release builds** use `dub build -b release --compiler=ldc2`; debug builds
  use the default `dub build --compiler=ldc2`.
- **CI** runs on `macos-latest` (arm64) with the same Homebrew packages and
  `./scripts/check.sh`.

## Consequences

- One compiler to support locally; documentation and CI agree.
- DMD remains a stated goal for compatibility (frontend 2.113+), and will be
  tested if/when a native arm64 DMD is practical, but it is not a Tier 1
  requirement for 0.1.
- Linux and Windows tiers (post-0.1) will choose their compilers in a future
  ADR; the `dflags-ldc` paths in `dub.json` are macOS-specific and must be
  made platform-conditional or replaced by a per-platform build config then.
