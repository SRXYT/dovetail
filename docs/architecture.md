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

**Dependency rules** (to be enforced by an architecture test in M1):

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
| `dgui.geometry`                 | `Vec2`, `Size`, `Rect`, `Insets`, `Constraints`  | M1 |
| `dgui.color`                    | `Color`, `Paint`                                 | M1 |
| `dgui.events`                   | Pointer/key/text/wheel/focus event types         | M1 |
| `dgui.reactive`                 | `Signal!T`, `Computed`, batching, subscriptions  | M1 |
| `dgui.render.displaylist`       | Display-list commands                            | M1 |
| `dgui.render.renderer`          | `Renderer` interface                             | M1 |
| `dgui.layout`                   | Layout protocol + `Row`/`Column`/`Stack`/...     | M2 |
| `dgui.text`                     | Font faces, shaping, line breaking, measurement  | M4 |
| `dgui.render.cairo`             | Cairo renderer backend                           | M4 |
| `dgui.platform.sdl`             | Window, event loop, input, clipboard, cursors    | M3 |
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

- `platform` sits behind an interface; tests use a headless fake (`HeadlessPlatform`
  in M1/M2) and synthetic events.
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

## Current status (M0)

- `dgui` package scaffold with version constant and a sanity unittest.
- ImportC binding modules for SDL3 and Cairo, verified by `examples/hello`.
- The hello example creates a resizable HiDPI SDL3 window, renders an animated
  frame with Cairo into a shared pixel buffer, and presents it through an
  SDL3 streaming texture. `--frames=N` provides a bounded smoke run.
- Toolchain verified: LDC 1.43.0 (DMD 2.113.0 frontend), dub 1.43.0, SDL3
  3.4.22, Cairo 1.18.6 on macOS arm64.
- Quality gates wired: `dfmt` format check, `dscanner --styleCheck`,
  `dub test`, library and example builds, GitHub Actions CI.
