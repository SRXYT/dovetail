# AGENTS.md

Dovetail is a modern declarative GUI framework for D (MIT © 2026 Liam Pegus).
This file tells coding agents and AI-assisted contributors the essentials.
The full rules are in [docs/ai-rules.md](docs/ai-rules.md); read
[docs/architecture.md](docs/architecture.md) before changing structure.

## Commands

```sh
./scripts/check.sh                    # format check + dscanner + tests + builds
./scripts/format.sh                   # format D sources in place
./scripts/coverage.sh                 # tests + coverage gate (>= 90%)
dub test --compiler=ldc2              # unit tests
(cd examples/hello && dub run --compiler=ldc2 -- --frames=60)
(cd examples/events && dub run --compiler=ldc2)
(cd examples/render_demo && dub run --compiler=ldc2 -- --frames=60)
(cd examples/counter && dub run --compiler=ldc2)
(cd examples/todo && dub run --compiler=ldc2)
(cd examples/counter && dub run --compiler=ldc2 -- --backend=wgpu --debug)
(cd examples/showcase && dub run --compiler=ldc2 -- --backend=wgpu --debug)
./scripts/test-package.sh wgpu         # installs the last commit as a package
(cd bench && dub run -b release --compiler=ldc2)   # layout + render benchmarks
./scripts/update-goldens.sh           # only after intentional render changes
```

Toolchain is **LDC 1.43.0 (`ldc2`)** on macOS arm64 — not DMD. Do not add
third-party D packages.

## Hard rules

- Use modern D2 idioms only (`writeln`, `std.algorithm`, `std.range`, `!()`
  templates, UFCS). Format with `dfmt`; `-w` turns warnings into errors.
- C headers are imported only inside `src/dovetail/internal/c/*.d` (ImportC).
  Never expose C types in the public API; never import C headers elsewhere.
- `SDL_*` token-pasting macros are mirrored as documented `dovetail*` constants
  in `dovetail.internal.c.sdl` (see `dovetailWindowResizable`). When `dovetail.internal.c.sdl`
  is imported, C `size_t` shadows D's — use `ulong`/`ptrdiff_t`.
- Every public declaration needs Ddoc and a test; every behavior change needs
  a `unittest` that fails without it. Tests must be deterministic and headless.
- Add `// Copyright (c) 2026 Liam Pegus` + `// SPDX-License-Identifier: MIT`
  to new D files.
- Update `CHANGELOG.md` (`[Unreleased]`), the relevant docs, and an ADR in
  `docs/decisions/` for significant design decisions.
- `docs/roadmap.md` lists what comes next; `docs/milestones.md` is history.
- Adding a new public module requires a layering rule in
  `src/dovetail/internal/testing/architecture.d`.
- Golden images live in `tests/golden/`; never hand-edit them. Run
  `./scripts/update-goldens.sh`, inspect the PNG diffs, and commit intentional
  changes. Golden tolerance is 8/255 per channel and 1% pixels. The GPU backend
  must pass the same goldens as Cairo; regenerate goldens only through the
  Cairo reference tests.
- GPU backend (`dovetail.render.gpu`) is a single WGSL pipeline: SDF coverage is
  `clamp(0.5 - sdf/fw, 0, 1)` (not smoothstep); glyphs are rasterized at
  physical DPR size into a 2048 R8 atlas; gradients cap at 4 stops. Window
  mode must bind `wgpuDeviceGetNativeMetalDevice` to SDL's CAMetalLayer via
  `objc_msgSend("setDevice:")` and retry occluded surface frames.
- Native libraries: the DUB configuration `wgpu` adds the GPU renderer
  (version `DovetailWgpu`); the default has only Cairo and must build without
  wgpu. `scripts/fetch-wgpu.sh` installs the pinned library (SHA-256 verified);
  `check.sh` runs it. stb_image is compiled by LDC as part of the package.
  `scripts/test-package.sh` tests an installed package. New native deps need
  THIRD_PARTY_LICENSES + ADR updates.
- Animations: create `AnimationController` in constructors, register with
  `context.runtime.animate(controller)` in `build`, use `pump(elapsedSeconds)`
  in tests. Debug overlay: `runtime.setDebugOverlay(true)`,
  `runtime.describeTree()`, examples accept `--debug` and `--backend=wgpu`.
- D numeric fields and locals default to NaN, not 0: initialize doubles
  explicitly (`_progress = 0`, `double x = 0;`) including layout accumulators.
- Themes: switch with `runtime.theme = runtime.theme.withColors(scheme)` so
  fonts are kept; `themePresets()` lists the built-in schemes.
- App essentials: `FontBook.system()` / `Theme.dark(book, family)` for
  weights; global `Shortcut` widgets; `runtime.onCloseRequest` for close
  confirmation; `runtime.openFileDialog`/`saveFileDialog`/`onFileDrop`;
  `resourcePath` for bundled assets; `Renderer.removeImage` and
  `GpuRenderer.resetGlyphAtlas` for long-running apps. Template:
  `templates/basic-app`, docs: `docs/packaging.md`. Native OS menus,
  accessibility, full IME and per-glyph fallback are still follow-ups.
- Widget looks (ADR 0012): take colors, radii, durations and shadows from the
  theme; use `paintHover`/`paintFocusRing` of `RenderElement` and
  `runtime.transition`. Tests run with reduced motion; set
  `tester.runtime.reducedMotion = false` to test an animation.
- New widget surface (`dovetail.controls`, `dovetail.overlays`, `dovetail.pickers`):
  controlled inputs report via callbacks; overlay widgets (`Dialog`,
  `AlertDialog`, `Drawer`, `Toast`) are declarative zero-layout elements that
  mount overlays while present — remove them from state in `onDismiss`/
  `onClose`. `ListView`/`GridView`/`Table` require fixed extents and a bounded
  viewport; use `WidgetTester.pump(elapsedSeconds)` for `ScrollController
  .animateTo` and timed `Toast`. `ImageView` needs `runtime.renderer` (set by
  `App`/`WidgetTester`). See ADR 0008 and
  `docs/cookbook/widgets-and-overlays.md`.
- Components: keep state in `context.state(() => new MyState())`; component
  fields are replaced when a parent rebuilds with `new Child()` (ADR 0010).
  Read `Signal`/`Computed` in `build` only; initialize reference
  fields (`Signal`, `Computed`, controllers) in constructors — D class field
  initializers are stored in the shared class `.init` and are NOT per-instance.
  Controlled inputs (`TextField`, `Checkbox`) report edits via callbacks; the
  parent state must update and rebuild. For dynamic lists, put a stable `key`
  on the top-level sibling widget. Never create callbacks in a `foreach`
  body that capture loop variables (including `const index = i`); D closures
  share the captured variable, so build each row via a helper method taking
  the index/item as parameters. `CustomWidget` is a layout leaf with
  measure/arrange/paint; compose interactions with built-in widgets.
- Widget tests live in `src/dovetail/internal/testing/widget_tests.d` using
  `dovetail.testing.WidgetTester` (`pumpWidget`, synthetic events, queries,
  `expectGolden`).

## Layout

- `src/dovetail/package.d` — public API entry point
- `src/dovetail/internal/c/` — ImportC bindings (internal)
- `examples/hello/` — SDL3 and Cairo used directly
- `src/dovetail/theme.d`, `ui.d`, `widgets.d`, `testing.d`, `app.d`, `animation.d`,
  `image.d`, `render/gpu.d` — UI runtime, widgets, testing, animations, images,
  GPU backend
- `third_party/wgpu-native/` — vendored wgpu headers/licenses; dylib fetched by script
- `docs/cookbook/` — testing toolkit and custom widgets/renderers
- `docs/` — architecture, roadmap, ADRs, AI rules
- `scripts/` — quality gates
