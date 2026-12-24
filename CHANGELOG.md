# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- **M4 rendering and text:** `dgui.text` (`FontFace`, `TextStyle`,
  `ShapedText`, `PlacedGlyph`, `shapedText`/`shapeText`, `GlyphBitmap`,
  `TextException`) with HarfBuzz shaping, FreeType rasterization, greedy line
  wrapping, and DejaVu Sans test font; display-list transforms (`Mat2D`,
  `pushTransform`/`popTransform`), linear-gradient paints, `drawImage`, and
  `drawText` shaped-glyph runs; `dgui.render.cairo.CairoRenderer` with
  offscreen/on-screen modes (SDL3 texture presentation + vsync), glyph cache,
  padded image drawing, `savePng`, `RenderException`.
- Golden-image test pipeline (`expectGolden`, `tests/golden/*.png`,
  `scripts/update-goldens.sh`, 8/255 tolerance / 1% mismatch budget).
- `examples/render_demo` animated on-screen scene.
- Render microbenchmark: 2.81 ms/frame at 1280x720 physical @2x (see
  `docs/benchmarks.md`); total test coverage 95.2%.
- ImportC bindings for FreeType and HarfBuzz (`harfbuzz_shim.h`).
- **M3 platform layer:** `dgui.platform` (`Platform`, `WindowSpec`,
  `PlatformEvent`/`PlatformEventKind`, `CursorShape`, `PlatformException`,
  `FrameScheduler`, `HeadlessPlatform`) and `dgui.platform.sdl.SdlPlatform`
  (SDL3 window/event translation, HiDPI DPR metrics, clipboard, cursor cache,
  UTF-8 text input, focus, resize/DPR events).
- `examples/events` event-log demo (`--timeout-ms=N` smoke mode).
- SdlPlatform integration tests under SDL's dummy video driver; total coverage
  96.8%. See ADR 0004.
- **M2 layout engine:** `dgui.layout` with the `LayoutNode` two-pass protocol,
  `SizedBox`, `Padding`, `Align` (nine alignments), `Row`/`Column` (`gap`,
  `MainAxisAlignment`, `CrossAxisAlignment`, `MainAxisSize`, `Expanded`),
  `Stack` (`StackFit.loose`/`expand`), `Scroll`, and the `TextMeasurer`
  interface with `TextBlock`.
- Layout microbenchmark (`bench/`): baseline ~582 nodes at 8.4 µs per
  measure+arrange pass in release LDC; see `docs/benchmarks.md`.
- **M1 headless core:** `dgui.geometry` (`Vec2`, `Size`, `Insets`, `Rect`,
  `Constraints`), `dgui.color` (`Color`, `Paint`), `dgui.events` (pointer,
  wheel, key, text-input, and focus event types), `dgui.reactive` (`Signal!T`,
  `Computed!T`, subscriptions, batching), `dgui.render.displaylist`
  (`DisplayList` and command types), and `dgui.render.renderer` (`Renderer`
  interface).
- Architecture test (`dgui.internal.testing.architecture`) enforcing module
  layering and C-interop quarantine rules.
- `scripts/coverage.sh` coverage gate (currently 97.2% line coverage across
  core modules, minimum 90%).
- **M0 foundation:** repository scaffold, MIT license (© 2026 Liam Pegus),
  README, architecture and roadmap documents, ADRs, contribution/community/
  security policies, and third-party license notes.
- ImportC interop modules for SDL3 and Cairo (`dgui.internal.c.sdl`,
  `dgui.internal.c.cairo`) on macOS arm64.
- `examples/hello`: SDL3 window presenting an animated Cairo-rendered frame,
  with `--frames=N` for bounded smoke runs.
- Quality gates: `scripts/format.sh`, `scripts/check.sh`,
  `dfmt`/`dscanner` enforcement, and a GitHub Actions CI workflow.
- `docs/ai-rules.md` and `AGENTS.md` guardrails for AI-assisted development.

### Fixed

- HiDPI text sharpness: Cairo text glyphs are now rasterized at physical
  pixel size (logical size * DPR), blitted with an inverse-DPR scale and
  physical-pixel-grid snapping instead of stretching logical-size glyph
  bitmaps by the frame's DPR transform. `text_hidpi.png` golden updated.
- `render_demo` alignment: chip row now spans the same content width as the
  progress bar, dots and labels share the chip midline, labels fit inside
  their chips, the scene centers on resize, and `--screenshot=FILE.png`
  renders an offscreen 2x frame.

### Changed

- Binding strategy: ImportC on system headers instead of third-party
  bindings (see ADR 0002).
- Toolchain baseline: LDC 1.43.0 (DMD 2.113.0 frontend); DMD is not
  available natively on this macOS arm64 setup (see ADR 0003).

[Unreleased]: https://example.invalid/dgui/compare/main...HEAD
