# dgui roadmap

Milestones are sequential; each one must satisfy its acceptance criteria
before the next begins. Every milestone's **Definition of Done** also
requires: unit tests for new logic, Ddoc on every public symbol, an ADR for
any significant design decision, documentation/cookbook updates where
behavior changes, clean format/lint/CI, and a changelog entry.

| Milestone | Scope | Status |
| --------- | ----- | ------ |
| **M0** | Foundation: toolchain, repo scaffold, license, docs, quality gates, hello-window binding spike | **Complete** |
| **M1** | Core headless types: geometry, color, events, reactive signals, display list, renderer interface | **Complete** |
| **M2** | Layout engine: constraints, Row/Column, Stack, Padding, Align, SizedBox, Scroll; text-measure interface | **Complete** |
| **M3** | Platform layer: SDL3 window, event loop, HiDPI, input, clipboard, cursors, frame scheduler | Not started |
| **M4** | Renderer MVP: Cairo backend, FreeType/HarfBuzz text, golden-image pipeline | Not started |
| **M5** | UI runtime: components, reconciliation, focus, theme, core widgets, `dgui.testing`, public custom-widget/paint API | Not started |
| **M6** | GPU backend (wgpu-native), animations, images, accessibility/IME, polish | Not started |

## M0 — Foundation

- [x] Install and verify toolchain (LDC 1.43.0, dub 1.43.0, SDL3 3.4.22,
      Cairo 1.18.6) on macOS arm64.
- [x] Decide binding strategy: ImportC inside `dgui.internal.c.*`
      ([ADR 0002](decisions/0002-importc-binding-strategy.md)).
- [x] Choose license: MIT © 2026 Liam Pegus
      ([ADR 0001](decisions/0001-license-mit.md)).
- [x] Record toolchain baseline ([ADR 0003](decisions/0003-toolchain-baseline.md)).
- [x] Repository scaffold: `dub.json`, `src/dgui`, `examples/hello`,
      `.gitignore`, `.editorconfig`.
- [x] `examples/hello` opens an SDL3 window, renders with Cairo, exits
      cleanly after `--frames=N`; verified locally (1440x880 pixels at 2x DPR).
- [x] Quality gates: `dfmt`, `dscanner --styleCheck`, `dub test`, builds,
      GitHub Actions CI.
- [x] Documentation: README, architecture, roadmap, ADRs, contributing,
      code of conduct, security policy, third-party licenses, changelog,
      `docs/ai-rules.md` + root `AGENTS.md`.

Acceptance: `./scripts/check.sh` passes locally and in CI; the hello example
runs on macOS arm64; an AI or new contributor can read `README.md` and
`docs/ai-rules.md` and know exactly how to build, test, and contribute.

## M1 — Core (headless) — Complete

- [x] `dgui.geometry`: `Vec2`, `Size`, `Insets`, `Rect`, `Constraints` (tight,
      loose, constrain, deflate) with boundary tests; 100% line coverage.
- [x] `dgui.color`: `Color` (RGB8 conversion, alpha, premultiply) and `Paint`.
- [x] `dgui.events`: pointer, wheel, key, text-input, and focus event types
      plus `Modifiers`, `PointerButton`, `PointerPhase`, `Key`, `KeyAction`,
      `FocusPhase`.
- [x] `dgui.reactive`: `Signal!T`, `Computed!T` (lazy, dynamic dependencies,
      chained computed values), `Subscription`, and `batch` with coalescing,
      nested batches, re-entrant updates, and exception safety.
- [x] `dgui.render.displaylist`: `DisplayList` and `Command`/`CommandKind`
      (fill/stroke rects and rounded rects, clip push/pop, images).
- [x] `dgui.render.renderer`: `Renderer` interface (`beginFrame`, `draw`,
      `endFrame`) with a fake-backend contract test.
- [x] Architecture tests (`dgui.internal.testing.architecture`) scanning
      imports to enforce the layering table and C-interop quarantine.
- [x] Coverage gate (`scripts/coverage.sh`, minimum 90%); measured **97.2%**
      total (geometry/color/events/display-list/renderer 100%, reactive 97.3%).
- [x] `dgui` package re-exports the core API; Ddoc on every public symbol;
      dscanner style checks clean.

Notes: geometry, color, events, the display list, and the renderer interface
use `@safe:` module attributes. `dgui.reactive` accepts arbitrary user
delegates (listeners/evaluators) and is deliberately not `@safe`-attributed
yet; revisit in M5.

Acceptance: `./scripts/check.sh` and `./scripts/coverage.sh` pass.

## M2 — Layout — Complete

- [x] Two-pass protocol: `LayoutNode.measure(Constraints)` and
      `arrange(Rect)`; cached per-pass placement; coordinates in the tree's
      space.
- [x] `SizedBox` (fixed size, `square`), `Padding` (constraint deflation),
      `Align` (all nine `Alignment`s, bounded fill / unbounded shrink-wrap).
- [x] `Flex` with `Row` and `Column`: `gap`, `MainAxisAlignment` (start,
      center, end, spaceBetween, spaceAround, spaceEvenly),
      `CrossAxisAlignment` (start, center, end, stretch), `MainAxisSize`
      (min, max), and `Expanded` children with proportional flex factors.
- [x] `Stack` (`StackFit.loose` and `StackFit.expand` with alignment).
- [x] `Scroll` single-child viewport along either axis, offset clamping,
      content-size reporting.
- [x] `TextMeasurer` interface and `TextBlock` layout leaf (placeholder until
      the M4 shaped-text subsystem).
- [x] Exact-rect unit tests for every node, nested coordinate composition,
      and constraint edge cases; layout coverage 98.8%.
- [x] Layout microbenchmark (`bench/`): baseline ~582 nodes, 8.4 µs per
      measure+arrange pass in release LDC (see [docs/benchmarks.md](benchmarks.md)).
- [x] Architecture rule and package re-export added for `dgui.layout`.

Acceptance: `./scripts/check.sh` and `./scripts/coverage.sh` pass (total
coverage 97.9%).

## M3 — Platform

SDL3 window, event loop, logical/physical coordinate conversion and DPR
changes, pointer/keyboard/text-input/wheel events, cursor shapes, clipboard,
on-demand and vsync frame scheduling, `HeadlessPlatform` test double.

Acceptance: event-log demo prints correct logical coordinates across resize
and DPR changes; platform layer is the only importer of SDL bindings.

## M4 — Rendering and text

Cairo backend (anti-aliased fills, rounded rects, strokes, basic gradients,
clipping, transforms, images), FreeType glyph rasterization + HarfBuzz
shaping, line breaking, PNG golden pipeline and `--update-goldens` helper.

Acceptance: golden-image tests pass for shapes and shaped text; offscreen
rendering works headless; text shaping covered with a bundled test font;
render microbenchmark baseline recorded.

## M5 — UI runtime and public extension API

Component model with reconciliation by type/key, dirty-subtree rebuilds,
`FocusTree`, `Theme` (light/dark, typography, spacing), core widgets
(`Label`, `Button`, `TextField`, `Checkbox`, `ScrollView`, `Divider`,
`ProgressBar`), and **two public, documented, stable APIs**:

- `dgui.testing`: `WidgetTester`, `pumpWidget`, synthetic pointer/key/text
  events, focus queries, golden-image assertions — the same harness the
  framework's own widget tests use.
- Custom-widget/paint protocol: documented measure/arrange/paint hooks,
  display-list/painter API, theming tokens, and custom renderer backend
  registration (marked experimental where appropriate).

Acceptance: `counter` and `todo` examples run smoothly with mouse and
keyboard; headless widget tests exist for every shipped widget; cookbook
pages with tested examples cover `dgui.testing` and writing a custom widget.

## M6 — GPU backend and polish

wgpu-native (WGSL, Metal backend first) implementing the same display list:
batched SDF rounded rects, glyph atlas, images, scissor clipping;
animations/transitions; PNG image decoding (`stb_image`); debug
inspector/overlay; accessibility and IME deep support tracked as follow-up.

Acceptance: GPU backend passes the same golden suite as Cairo within the
documented tolerance and runs both examples at feature parity with stable
frame times.

## Out of scope for 0.1

Full accessibility APIs (VoiceOver/Narrator/Orca), bidi/emoji fallback,
virtualized lists, multi-window, native menus/tray, mobile and web targets.
