# dgui architecture

This document is the working reference for how dgui is put together and the
rules contributors (human or AI) must respect. It is updated whenever the
architecture changes; significant decisions get an ADR in
[`docs/decisions/`](decisions/).

## Goals

- A **declarative, retained** UI model with fine-grained reactive signals.
- **Native performance**: native binaries, GPU-ready display list, `@nogc`
  layout and render hot paths.
- **Fast iteration**: sub-second rebuilds on typical projects.
- **Approachable and testable API**: first-class testing toolkit
  (`dgui.testing`), built-in documentation, predictable semantics.
- **Maintainable by design**: small layered modules, minimal dependencies,
  compiler-enforced boundaries and quality gates.
- **macOS arm64 first** (Tier 1); the core is platform-agnostic so Linux and
  Windows can follow (Tier 2).

Non-goals for 0.1: accessibility APIs, bidi/emoji fallback, virtualized lists,
multi-window, native menus/tray, mobile and web targets. The API is designed
so these can be added without breaking changes.

## Layering

```
                 +-------------------------------+
                 |   dgui (public API re-exports) |
                 +---------------+---------------+
                                 |
         +-----------------------+-----------------------+
         |                       |                       |
   +-----v-----+          +------v------+         +------v------+
   |  widgets  |          |  ui runtime |         |   theme     |
   +-----+-----+          +------+------+         +-------------+
         |                       |
   +-----v-----+          +------v------+         +-------------+
   |  layout   |<-------->|   text      |         |  reactive   |
   +-----+-----+          +------+------+         +------+------+
         |                       |                       |
   +-----v-----------------------v-----------------------v------+
   |      core value types: geometry, color, events, paint      |
   +-----------------------------+------------------------------+
                                 |
   +-----------------------------v------------------------------+
   |   render (DisplayList + Renderer)   |   platform (window)  |
   |   Cairo backend / GPU backend       |   SDL3 backend       |
   +-------------------------------------+----------------------+
                                 |
   +-----------------------------v------------------------------+
   |  dgui.internal.c.*  (ImportC bindings; the ONLY C interop)  |
   +------------------------------------------------------------+
```

**Dependency rules** (enforced by `src/dgui/internal/testing/architecture.d`; every new public module needs a rule there):

- `geometry`, `color`, `events`, `reactive` depend on nothing inside dgui.
- `layout` depends only on geometry/color/text-measure interfaces.
- `text` depends on geometry; backends use FreeType/HarfBuzz through
  `dgui.internal.c.*`.
- `render` depends on geometry/color; backends are swappable.
- `ui`, `widgets`, `theme` depend on the public abstractions, never on
  `platform` or C headers directly.
- `platform` and renderer backends are the only places allowed to import
  `dgui.internal.c.*`. Public modules must never expose C types.

## Frame pipeline

```
signal change -> invalidate component -> schedule frame (dirty flag, vsync)
  -> rebuild dirty components -> reconcile element tree
  -> layout (measure(Constraints) / arrange(Rect))
  -> paint to DisplayList
  -> renderer backend draws DisplayList -> present
```

- Rendering is **on demand**: frames are requested when state changes or an
  animation is active; idle apps consume no CPU beyond event polling.
- Layout is a **two-pass box-constraint protocol** (Flutter-style):
  parents pass `Constraints(minW, maxW, minH, maxH)` down; children report a
  `Size`; parents arrange children into `Rect`s.
- All layout math is in logical pixels; the platform layer converts to
  physical pixels using the display scale factor (HiDPI).
- The `DisplayList` is device-independent (logical coordinates); the
  renderer applies the DPR transform.

## Module map

| Module                          | Responsibility                                   | Status |
| ------------------------------- | ------------------------------------------------ | ------ |
| `dgui` (`src/dgui/package.d`)   | Public API entry point, version                  | M0 |
| `dgui.internal.c.sdl`           | ImportC bridge to SDL3 headers                   | M0 |
| `dgui.internal.c.cairo`         | ImportC bridge to Cairo headers                  | M0 |
| `dgui.internal.c.freetype`      | ImportC bridge to FreeType headers               | M4 |
| `dgui.internal.c.harfbuzz`      | ImportC bridge to HarfBuzz headers               | M4 |
| `dgui.geometry`                 | `Vec2`, `Size`, `Rect`, `Insets`, `Constraints`  | Done (M1) |
| `dgui.color`                    | `Color`, `Paint`                                 | Done (M1) |
| `dgui.events`                   | Pointer/key/text/wheel/focus event types         | Done (M1) |
| `dgui.reactive`                 | `Signal!T`, `Computed!T`, batching, subscriptions | Done (M1) |
| `dgui.render.displaylist`       | Display-list commands                            | Done (M1) |
| `dgui.render.renderer`          | `Renderer` interface                             | Done (M1) |
| `dgui.internal.testing.architecture` | Import-scanning layering tests (unittest only) | Done (M1) |
| `dgui.layout`                   | Layout protocol, `Row`/`Column`/`Stack`/`Padding`/`Align`/`SizedBox`/`Scroll`/`Expanded`, `TextMeasurer`/`TextBlock` | Done (M2) |
| `dgui.text`                     | Font faces, shaping, line breaking, measurement  | M4 |
| `dgui.render.cairo`             | Cairo renderer backend                           | M4 |
| `dgui.platform`                 | `Platform` interface, `WindowSpec`, `PlatformEvent`, `FrameScheduler`, `HeadlessPlatform` | Done (M3) |
| `dgui.platform.sdl`             | SDL3 window, event loop, input, clipboard, cursors | Done (M3) |
| `dgui.ui`                       | Components, reconciliation, build owner, focus   | M5 |
| `dgui.widgets`                  | `Label`, `Button`, `TextField`, ...              | M5 |
| `dgui.theme`                    | Color schemes, typography, spacing tokens        | M5 |
| `dgui.testing`                  | `WidgetTester`, synthetic events, golden helpers | M5 |
| `dgui.render.gpu`               | GPU renderer backend (wgpu-native)               | M6 |

## Text

Text is a first-class subsystem, not an afterthought. FreeType rasterizes
glyphs; HarfBuzz shapes text (so ligatures and complex scripts work from the
start); dgui owns line breaking and layout. The renderer receives shaped
glyph runs, never raw strings.

## C interop rules

- All C headers are consumed via **ImportC** (LDC) inside
  `dgui.internal.c.*`; no third-party D binding packages are used (see
  [ADR 0002](decisions/0002-importc-binding-strategy.md)).
- Include/link flags live in the root `dub.json` (`dflags-ldc` and `libs`).
- Wrap C symbols in a narrow D surface: internal callers import only the
  binding module they need; public API never exposes C types or pointers.
- Macros that ImportC cannot fold (token-pasting, `SDL_UINT64_C`, etc.) are
  mirrored as documented constants in the binding module, e.g.
  `dguiWindowResizable` in `dgui.internal.c.sdl`.
- Importing a binding module brings C aliases such as `size_t` into scope;
  cast through `ulong`/`ptrdiff_t` instead of relying on an unqualified
  `size_t`.
- Every shim/constant must be exercised by a test or example build. When a
  new system library is added, update [THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md)
  and add an ADR if the strategy changes.

## Testability hooks

- `platform` sits behind the `Platform` interface. Deterministic tests use
  `HeadlessPlatform` (injected events, simulated resize/DPR, in-memory
  clipboard/cursor); `SdlPlatform` integration tests run headlessly under
  SDL's dummy video driver (`SDL_VIDEO_DRIVER=dummy`) with raw SDL events
  pushed via `SDL_PushEvent`.
- The frame scheduler and clock are injectable; tests never sleep or depend on
  wall-clock time.
- Golden tests render a DisplayList offscreen through Cairo (PNG) and compare
  pixels with a documented tolerance. Cairo is the reference backend; the GPU
  backend must match it.
- `dgui.testing` (`WidgetTester`, `pumpWidget`, synthetic pointer/key/text
  events, focus queries, golden assertions) is the same toolkit used by the
  framework's own tests and by application developers.

## Documentation and decision records

- Every public declaration has Ddoc with params/returns and a runnable example
  where practical.
- Architecture changes update this file; significant decisions get an ADR in
  `docs/decisions/NNNN-*.md`.
- Changelog entries are added under `[Unreleased]` in [CHANGELOG.md](../CHANGELOG.md)
  for every user-visible change.

## Current status (M3)

- M0 complete: scaffold, MIT license, docs, quality gates, CI, and the
  `examples/hello` SDL3 + Cairo spike.
- M1 complete: headless core — geometry, color, events, reactive signals,
  display list, renderer interface.
- M2 complete: layout engine (`dgui.layout`: `LayoutNode` protocol, `Row`,
  `Column`, `Stack`, `Padding`, `Align`, `SizedBox`, `Expanded`, `Scroll`,
  `TextMeasurer`/`TextBlock`); benchmark baseline 8.4 µs/pass.
- M3 complete: platform layer —
  - `dgui.platform`: `Platform` interface, `WindowSpec`, `PlatformEvent` /
    `PlatformEventKind`, `CursorShape`, `PlatformException`,
    `FrameScheduler` (coalescing on-demand requests + continuous mode), and
    `HeadlessPlatform` (in-memory test double).
  - `dgui.platform.sdl.SdlPlatform`: SDL3 window lifecycle; logical vs
    physical size and DPR (`pixels / logical`); coalesced `resized` events;
    pointer (move/down/up, buttons, click counts, modifiers), wheel
    (y-inverted to positive-down), key mapping for non-text keys with
    modifiers/repeat, UTF-8 `TextInputEvent`, focus events, quit; clipboard;
    lazy `SDL_SYSTEM_CURSOR_*` cache; `waitEvents` without consuming events.
  - `@safe` `Platform` interface implemented by `@trusted` SDL methods; raw
    SDL types appear only inside `dgui.platform.sdl` (window pointer via
    `package(dgui)` accessor for the M4 renderer backend and tests).
  - Tests: HeadlessPlatform/FrameScheduler unittests plus SdlPlatform
    integration tests under the SDL dummy driver; total coverage 96.8%,
    platform package 100%, SDL backend 91.6%.
  - `examples/events` prints translated platform events and DPR/resize
    metrics (see [ADR 0004](decisions/0004-platform-backend-sdl3.md)).

Next milestone: M4 — Cairo renderer, FreeType/HarfBuzz text, golden images.
