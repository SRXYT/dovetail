# Dovetail roadmap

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
| **M3** | Platform layer: SDL3 window, event loop, HiDPI, input, clipboard, cursors, frame scheduler | **Complete** |
| **M4** | Renderer MVP: Cairo backend, FreeType/HarfBuzz text, golden-image pipeline | **Complete** |
| **M5** | UI runtime: components, reconciliation, focus, theme, core widgets, `dovetail.testing`, public custom-widget/paint API | **Complete** |
| **M6** | GPU backend (wgpu-native), animations, images, accessibility/IME, polish | **Complete** |
| **Post-M6** | Extended widgets/views, overlays, virtual lists, pickers, rich text editing, demo dashboard | **Complete** |
| **Post-M6 app essentials** | FontBook/weights, global shortcuts, window/close controls, system theme, native file dialogs/drop, resources, undo/redo, soft wrap, image cleanup, atlas reset, packaging template | **Complete** |

## M0 — Foundation

- [x] Install and verify toolchain (LDC 1.43.0, dub 1.43.0, SDL3 3.4.22,
      Cairo 1.18.6) on macOS arm64.
- [x] Decide binding strategy: ImportC inside `dovetail.internal.c.*`
      ([ADR 0002](decisions/0002-importc-binding-strategy.md)).
- [x] Choose license: MIT © 2026 Liam Pegus
      ([ADR 0001](decisions/0001-license-mit.md)).
- [x] Record toolchain baseline ([ADR 0003](decisions/0003-toolchain-baseline.md)).
- [x] Repository scaffold: `dub.json`, `src/dovetail`, `examples/hello`,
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

- [x] `dovetail.geometry`: `Vec2`, `Size`, `Insets`, `Rect`, `Constraints` (tight,
      loose, constrain, deflate) with boundary tests; 100% line coverage.
- [x] `dovetail.color`: `Color` (RGB8 conversion, alpha, premultiply) and `Paint`.
- [x] `dovetail.events`: pointer, wheel, key, text-input, and focus event types
      plus `Modifiers`, `PointerButton`, `PointerPhase`, `Key`, `KeyAction`,
      `FocusPhase`.
- [x] `dovetail.reactive`: `Signal!T`, `Computed!T` (lazy, dynamic dependencies,
      chained computed values), `Subscription`, and `batch` with coalescing,
      nested batches, re-entrant updates, and exception safety.
- [x] `dovetail.render.displaylist`: `DisplayList` and `Command`/`CommandKind`
      (fill/stroke rects and rounded rects, clip push/pop, images).
- [x] `dovetail.render.renderer`: `Renderer` interface (`beginFrame`, `draw`,
      `endFrame`) with a fake-backend contract test.
- [x] Architecture tests (`dovetail.internal.testing.architecture`) scanning
      imports to enforce the layering table and C-interop quarantine.
- [x] Coverage gate (`scripts/coverage.sh`, minimum 90%); measured **97.2%**
      total (geometry/color/events/display-list/renderer 100%, reactive 97.3%).
- [x] `dovetail` package re-exports the core API; Ddoc on every public symbol;
      dscanner style checks clean.

Notes: geometry, color, events, the display list, and the renderer interface
use `@safe:` module attributes. `dovetail.reactive` accepts arbitrary user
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
- [x] Architecture rule and package re-export added for `dovetail.layout`.

Acceptance: `./scripts/check.sh` and `./scripts/coverage.sh` pass (total
coverage 97.9%).

## M3 — Platform — Complete

- [x] `dovetail.platform`: `Platform` interface, `WindowSpec`, `PlatformEvent` /
      `PlatformEventKind`, `CursorShape`, `PlatformException`; re-exported from
      `dovetail`.
- [x] `HeadlessPlatform`: deterministic in-memory platform for tests with
      initial DPR, `pushEvent`, `resize` (+ resized event), clipboard, cursor
      tracking, non-blocking `waitEvents`.
- [x] `FrameScheduler`: coalescing on-demand frame requests plus continuous
      animation mode and rendered-frame counter.
- [x] `SdlPlatform` (`dovetail.platform.sdl`): SDL3 window lifecycle, logical vs
      physical size and DPR, coalesced resize events, pointer (move/down/up,
      buttons, clicks, mods), wheel (y-inverted), key mapping + modifiers +
      repeat, UTF-8 text input, focus, quit; clipboard; lazy cursor cache;
      `waitEvents`; text input started/stopped with the window. See
      [ADR 0004](decisions/0004-platform-backend-sdl3.md).
- [x] SDL interop safety: `@safe` `Platform` interface implemented by
      `@trusted` SDL methods; native window handle only via `package(dovetail)`
      accessor; SDL imports only in the backend module.
- [x] Tests: HeadlessPlatform + FrameScheduler unit tests; SdlPlatform
      integration tests run headlessly under SDL's dummy video driver and
      inject raw SDL events. Platform coverage: package 100%, sdl 91.6%;
      total 96.8%.
- [x] `examples/events` event-log demo (`--timeout-ms=N` for smoke runs);
      `scripts/check.sh` builds every example.

Acceptance: `./scripts/check.sh` and `./scripts/coverage.sh` pass; event-log
demo prints translated events and DPR/resize metrics; platform backend is the
only code importing SDL bindings.

## M4 — Rendering and text — Complete

- [x] ImportC bindings for FreeType and HarfBuzz (with the project-owned
      `harfbuzz_shim.h` exposing `hb.h` + `hb-ot.h`).
- [x] `dovetail.text`: `FontFace.load`, shaping through HarfBuzz (`shapeText`),
      FreeType glyph rasterization (`rasterizeGlyph` → `GlyphBitmap`),
      greedy word wrapping with hard breaks and `\n` handling, line metrics,
      `TextException`. Tested with the bundled DejaVu Sans test font.
- [x] Display-list extensions: `Mat2D` transforms (`pushTransform` /
      `popTransform`), linear-gradient `Paint`, `drawText` with shaped glyph
      runs, `drawImage`.
- [x] `CairoRenderer` (`dovetail.render.cairo`): anti-aliased fills, rounded
      rects, strokes, gradients, clips, transforms, images (padded patterns),
      cached A8 glyph masks; offscreen image mode and on-screen SDL3 texture
      presentation with vsync; `savePng`, `RenderException` error handling.
- [x] Golden-image pipeline: `expectGolden` (8/255 channel tolerance, 1%
      mismatch budget), `scripts/update-goldens.sh`, committed goldens
      (`shapes.png`, `text.png`, `text_hidpi.png`), DejaVu Sans test font and
      license in `tests/fonts/`.
- [x] Tests: unit tests for text/transforms/gradients/Cairo commands; golden
      tests for shape/image and text/HiDPI scenes; Cairo on-screen integration
      test under the SDL dummy driver. Coverage: total **95.2%**, Cairo
      backend 88.2%, text 91.4%.
- [x] `examples/render_demo`: animated on-screen dovetail-rendered scene (shapes,
      gradients, shaped text, transforms, clip) via SDL3.
- [x] Render microbenchmark recorded: **2.81 ms/frame** for 300 frames at
      1280x720 physical pixels @2x with gradients + shaped text (see
      [docs/benchmarks.md](benchmarks.md)).

See [ADR 0005](decisions/0005-renderer-text-and-goldens.md) for the design
and consequences. Acceptance: `./scripts/check.sh`, `./scripts/coverage.sh`,
and golden tests pass; `examples/render_demo` presents real frames on macOS.

## M5 — UI runtime and public extension API — Complete

- [x] `dovetail.ui`: declarative `Widget` descriptions, `Component` +
      `BuildContext`, persistent `Element` tree, reconciliation by runtime
      type/key (positional for unkeyed siblings; keyed matching and reorder),
      `ComponentElement` reactive dependency tracking via `trackReads`
      (existing observer mechanism), dirty-component queue with loop guard,
      `UiRuntime` pump (background fill + fresh layout/arrange + paint),
      `FocusTree` (Tab/Shift+Tab wrap traversal, focus callbacks, unmount
      cleanup), pointer capture dispatch, wheel bubbling, key/text event
      routing. See [ADR 0006](decisions/0006-ui-runtime-widgets-and-testing.md).
- [x] `dovetail.theme`: `ColorScheme.dark()` / `.light()`, `TextRole`, typography
      sizes, spacing/radius/control-height tokens, `Theme.textStyle`.
- [x] `dovetail.widgets`: `Row`, `Column`, `Padding`, `Align`, `Expanded`,
      `SizedBox`, `Stack`, `ScrollView` + `ScrollController`, `Container`,
      `Divider`, `ProgressBar`, `Label`, `Button` (primary/secondary/disabled,
      pointer + Enter/Space, focus ring), `Checkbox` (controlled, pointer +
      Space, drawn check mark), `TextField` (controlled, placeholder, caret,
      focus border, Backspace/Delete/arrows/Home/End at UTF-8 boundaries).
- [x] Public extension API: `CustomWidget` (`measure` / `arrange` / `paint`)
      and experimental `dovetail.app.RendererRegistry` for named custom renderer
      backends (`Renderer` interface now includes idempotent `close()`).
- [x] `dovetail.testing`: `WidgetTester` (offscreen runtime + Cairo renderer;
      `pumpWidget`, `pump`, `resize`, `pointerDown/Move/Up`, `tap`, `tapWidget`,
      `wheel`, `keyDown/keyUp/pressKey`, `typeText`, `findElement`,
      `requireElement`, `findAll`, `boundsOf`, `focusedWidget`, `runtime`,
      `root`, `expectGolden`, `framePixels`, `framePixelSize`). Golden helper
      compiled into the library for public golden assertions.
- [x] `dovetail.app`: `App` on-demand event loop (`Platform` + `Renderer`
      injection) and `runApp` convenience with `SdlPlatform` + registry.
- [x] Tests: `widget_tests.d` covers every shipped widget, all M5 layout
      widgets, custom widget hooks, dirty-subtree rebuilds (including
      `Computed!T`), keyed reconciliation/focus preservation, scroll
      clamping, pixel checks for progress/container/custom swatch, tester API
      edges, and golden gallery `tests/golden/widgets.png`. Widget tests
      module 99.3%, widgets 93.0%, UI runtime 84.6%, total **93.0%** coverage.
- [x] Examples: `examples/counter` and `examples/todo` (controlled TextField +
      Add, keyed rows with Checkbox/Delete, ScrollView); all examples built by
      `scripts/check.sh`.
- [x] Cookbook: [testing](cookbook/testing.md) and
      [custom widgets/renderers](cookbook/custom-widgets.md) with snippets
      mirroring the tested code.

Acceptance: `./scripts/check.sh` and `./scripts/coverage.sh` pass; counter and
todo examples run and are covered by the same widget/event paths as the
widget tests; every shipped widget has headless tests; cookbook pages cover
`dovetail.testing` and custom widgets.

## M6 — GPU backend and polish — Complete

- [x] **wgpu-native v29.0.1.1 backend** (`dovetail.render.gpu.GpuRenderer`):
      vendored `webgpu.h`/`wgpu.h` under `third_party/wgpu-native/include`,
      pinned SHA-256 dylib fetch (`scripts/fetch-wgpu.sh`, installed locally
      and into the Homebrew lib dir), ImportC wrapper
      `dovetail.internal.c.wgpu`, `RendererRegistry` names `"cairo"` and `"wgpu"`.
- [x] Single WGSL pipeline for shapes/text/images: SDF rounded rectangles and
      strokes with derivative-based AA, linear gradients up to 4 stops,
      physical-resolution FreeType glyph atlas (2048² R8Unorm, 1px padding,
      per-(face, pixel height, glyph) cache, pen/baseline physical-grid
      snapping), RGBA8 image textures, affine transforms baked into vertices,
      scissor clipping, premultiplied blending, 256-byte-aligned texture
      uploads and offscreen readback.
- [x] Window presentation via SDL_Metal layer + wgpu Metal surface, binding
      the wgpu MTLDevice to SDL's CAMetalLayer (`objc_msgSend setDevice:`),
      `WindowSpec.metal`, surface format preference, vsync modes, occluded
      surface retry.
- [x] GPU parity with the Cairo golden suite (8/255 per channel, 1% pixel
      budget): `shapes` 0.82% pixels >8 max diff 50; `text` 0%; `text_hidpi`
      0% (max diff 4–5); `widgets` 0.11% (max diff 33). Cairo `drawImage`
      `srcRect` origin bug found via parity and fixed; `shapes.png` updated.
- [x] **Animations** (`dovetail.animation`): `Easing` (`linear`, `easeInCubic`,
      `easeOutCubic`, `easeInOutCubic`), `AnimationController` (reactive
      `Signal!double value`, `forward`/`reverse`/`stop`/`reset`/`jumpTo`/
      `tick`, `onCompleted`); `UiRuntime.animate`/`animationsActive`/
      `advanceAnimations`; `App` dt-driven ticks and continuous rendering only
      while active; `WidgetTester.pump(elapsedSeconds)` deterministic ticking.
- [x] **PNG/JPEG/BMP decoding** (`dovetail.image`): vendored `stb_image.h` + C shim
      compiled once by `scripts/build-stb.sh` into `libdovetail_stb.a`; `Image`,
      `ImageException`, `decodeImage`, `loadImage`; decoded PNG round-trips
      through the GPU backend and matches the `text` golden.
- [x] **Debug overlay/inspector**: `UiRuntime.setDebugOverlay` paints a
      summary panel (elements/builds/commands), `describeTree()`,
      `componentBuilds`, `elementCount`; `App`/`runApp` `debugOverlay` flag;
      examples `--debug` and `--backend=cairo|wgpu`.
- [x] Tests: `gpu_tests.d` (four golden parity scenes + decoded-PNG image
      parity + lifecycle/error/clip/transform/unknown-image edge cases),
      `animation.d` unittests, animation-driven widget rebuild/skip tests and
      debug overlay/describeTree tests in `widget_tests.d`, `image.d` decode
      tests. Total coverage ~91% (GPU module ~80%, GPU tests 100%).
- [x] Benchmark: GPU offscreen+readback **1.45 ms/frame** (120 frames, 1280x720
      @2x) vs Cairo 2.58 ms/frame; layout 10.3 µs/pass. See
      [docs/benchmarks.md](benchmarks.md).
- [x] Cookbook: [animations, images, debug and GPU backend](cookbook/animations-and-debugging.md).
- [x] GPU window mode verified with both `examples/counter --backend=wgpu
      --debug` and `examples/todo --backend=wgpu` (stays alive, presents;
      retries occluded first frames).

Accessibility (VoiceOver/Narrator/Orca semantics, screen-reader tree) and deep
IME composition support remain tracked follow-ups beyond 0.1, as noted in
ADR 0007.

See [ADR 0007](decisions/0007-gpu-backend-animations-images-debug.md) for the
design, parity measurements, and consequences. Acceptance: GPU backend passes
the same golden suite as Cairo within tolerance; animations, image decoding,
debug overlay, and both backends run the examples; `./scripts/check.sh` and
`./scripts/coverage.sh` pass.

## Post-M6 — Extended widgets, overlays, lists and pickers — Complete

- [x] **Selection controls**: `Slider` (drag/snap/keyboard), `Switch`,
      `Radio!T`/`RadioGroup!T`, `Chip` (selectable), `Badge`, `Avatar`,
      `Card`.
- [x] **Text editing**: `TextField` click/drag/double/triple selection,
      Shift/Home/End selection, Cmd/Ctrl+A/C/X/V clipboard, obscure password
      mode, read-only, formatter/validator/helper/error captions,
      `onSubmitted`; multiline `TextArea` with caret visibility scrolling,
      line navigation, selection/clipboard and validation.
- [x] **Form validation**: `validateRequired`, `validateEmail`,
      `validateMinLength`, `FormController`, `Form` wrapper, `Checkbox`
      helper/error/validator captions.
- [x] **Images in the tree**: `ImageView` + `ImageFit` (contain/cover/fill/
      none/scaleDown), lazy `Renderer.addImage` uploads cached by pixel slice,
      `UiRuntime.renderer` wired by `App`/`WidgetTester`.
- [x] **Virtualized data views**: `ListView` (fixed extent, overscan row,
      vertical/horizontal, shared controller), `GridView`, `Table` (fixed
      header + virtualized body, flex columns).
- [x] **Scroll UX**: `ScrollController.jumpTo`/`animateTo`/`stopAnimation`,
      draggable `Scrollbar` (click-to-jump, drag, metrics), focusable
      `ScrollView` with PageUp/PageDown/Up/Down/Home/End.
- [x] **Overlay layer + widgets**: runtime `showOverlay`/`OverlayHandle`/
      `OverlaySpec` (placements, modal barrier, Escape/barrier dismissal,
      focus trap + restore, passthrough); `Dialog`/`AlertDialog`, `Drawer`,
      `Tooltip`, auto-dismissing `Toast`, `PopupMenu`, `DropdownButton`,
      `ContextMenuRegion`.
- [x] **Navigation/panes**: `TabBar`, `PageView` (drag/keys, no wheel switching, current
      page hit testing), `SplitPane` (horizontal/vertical drag + keys).
- [x] **Layout helpers**: `Wrap`, `Grid`, `ConstrainedBox`, `AspectRatio`,
      `Spacer`, `SizedBox(child, w, h)` wrapper.
- [x] **Pickers**: calendar `DatePicker` + date math, 24-hour `TimePicker`.
- [x] **Interaction polish**: hover chain and cursor shapes (`Element.hovered`,
      `cursorAt`, `UiRuntime.cursorShape`, SDL cursor sync), hover/focus/
      pressed visuals for new and existing controls.
- [x] **Demo & tests**: rebuilt full `examples/showcase` dashboard on Cairo
      and wgpu; deterministic `advanced_tests.d` tests for every new widget/
      API; lint clean; `./scripts/check.sh` passes; coverage 90.1%.
- [x] **Docs**: ADR 0008, `docs/cookbook/widgets-and-overlays.md`, README,
      architecture, AGENTS, ai-rules, CHANGELOG.

Remaining follow-ups: screen-reader semantics/accessibility, full IME
composition, variable-extent virtualization, animated page transitions,
popup date/time pickers, drag-and-drop.


## Post-M6 app essentials — Complete

- [x] FontBook/system weights/styles + theme resolution + Label/Button variants.
- [x] Global Shortcut widget and runtime shortcut registry; close handler/quit.
- [x] Window title/fullscreen/size/min/max; WindowSpec bounds/fullscreen;
      systemTheme + change event; native open/save dialogs; file drop.
- [x] resourcePath + `templates/basic-app` + `docs/packaging.md` + screenshot.
- [x] TextField/TextArea undo/redo, right-click edit menu, TextArea soft wrap.
- [x] Renderer.removeImage, ImageView cleanup, GPU glyph atlas reset/flip.
- [x] Icon, ListTile, ExpansionTile, SpinBox.
- Remaining follow-ups: native OS menu bar, accessibility semantics, full IME
  composition, per-glyph font fallback/emoji, SVG files, multi-window.

## Widget polish — Complete

- [x] Theme tokens for hover, focus, status colors, radii, shadows and motion.
- [x] Transitions with reduced motion; fading overlays; keyboard focus rings.
- [x] Vector icons, shared menus, and refreshed looks for every widget.
- [x] Spinner, skeleton, empty state, search box; sortable tables.
- [x] ADR 0012, cookbooks, showcase and tests.
