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
- `platform` backends, renderer backends, and `dgui.text` are the only places
  allowed to import `dgui.internal.c.*` (enforced by the architecture test).
  Public modules must never expose C types.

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
| `dgui.internal.c.freetype`      | ImportC bridge to FreeType headers               | Done (M4) |
| `dgui.internal.c.harfbuzz`      | ImportC bridge to HarfBuzz (`hb.h` + `hb-ot.h` shim) | Done (M4) |
| `dgui.internal.c.wgpu`          | ImportC bridge to wgpu-native headers            | Done (M6) |
| `dgui.internal.c.stb_image`     | Extern(C) declarations for the stb_image shim    | Done (M6) |
| `dgui.geometry`                 | `Vec2`, `Size`, `Rect`, `Insets`, `Constraints`  | Done (M1) |
| `dgui.color`                    | `Color`, `Paint`                                 | Done (M1) |
| `dgui.events`                   | Pointer/key/text/wheel/focus event types         | Done (M1) |
| `dgui.reactive`                 | `Signal!T`, `Computed!T`, batching, subscriptions | Done (M1) |
| `dgui.render.displaylist`       | Display-list commands (shapes, gradients, text, transforms, images) | Done (M1/M4) |
| `dgui.render.renderer`          | `Renderer` interface, `RenderException`          | Done (M1/M4) |
| `dgui.internal.testing.architecture` | Import-scanning layering tests (unittest only) | Done (M1) |
| `dgui.layout`                   | Layout protocol, flex/stack/padding/align/scroll/expanded + `Wrap`/`Grid`/`ConstrainedBox`/`AspectRatio`/wrapper `SizedBox`, `TextMeasurer`/`TextBlock` | Done (M2/post-M6) |
| `dgui.text`                     | `FontFace` (`load(path, faceIndex)`), `TextStyle` weights/styles, `FontBook`, `ShapedText`, `shapeText`, `GlyphBitmap`, wrapping | Done (M4/post-M6) |
| `dgui.render.cairo`             | Cairo renderer backend (offscreen + SDL window presentation) | Done (M4) |
| `dgui.internal.testing.golden`  | Golden PNG comparison helper (library, used by tests + `dgui.testing`) | Done (M4/M5) |
| `dgui.platform`                 | `Platform` interface, `WindowSpec`, `PlatformEvent`, `FrameScheduler`, `HeadlessPlatform` | Done (M3) |
| `dgui.titlebar`                 | `TitleBar` window drag area, `WindowControls` | Done |
| `dgui.platform.sdl`             | SDL3 window, event loop, input, clipboard, cursors | Done (M3) |
| `dgui.ui`                       | Widgets, components, elements, reconciliation, `UiRuntime` (+ overlay layer, hover/cursor/clipboard), `FocusTree`, `CustomWidget` protocol | Done (M5/M6/post-M6) |
| `dgui.widgets`                  | Layout wrappers + `Label`, `Button`, `Checkbox` (+validation captions), `ProgressBar`, `Divider`, `Container`, `ScrollView`/`ScrollController`, `Spacer`, `Wrap`/`Grid`/`ConstrainedBox`/`AspectRatio` | Done (M5/post-M6) |
| `dgui.theme`                    | Color schemes, typography, spacing/radius tokens | Done (M5) |
| `dgui.testing`                  | `WidgetTester`, synthetic events, queries, golden assertions | Done (M5) |
| `dgui.app`                      | `App` event loop, `runApp`, `RendererRegistry` (`cairo`, `wgpu`), debug overlay flag | Done (M5/M6) |
| `dgui.animation`                | `Easing`, `AnimationController`, `Transition`, `applyEasing` | Done (M6) |
| `dgui.image`                    | `Image`, `decodeImage`, `loadImage` (PNG/JPEG/BMP via stb_image shim) | Done (M6) |
| `dgui.render.gpu`               | GPU renderer backend (wgpu-native, Metal first)  | Done (M6) |
| `dgui.controls`                 | `Slider`, `Switch`, `Radio`/`RadioGroup`, `Chip`, `Badge`, `Avatar`, `Card`, `ImageView`, `Icon`, `ListTile`, `ExpansionTile`, `SpinBox`, `Shortcut`, `Semantics`; re-exports the four modules below | Done (post-M6) |
| `dgui.lists`                    | `Scrollbar` and virtualized `ListView`, `GridView`, `Table` | Done |
| `dgui.navigation`               | `SplitPane`, `TabBar`, `PageView` | Done |
| `dgui.forms`                    | Validators, `FormController`, `Form` | Done |
| `dgui.textarea`                 | `TextArea` and its cached line layout | Done |
| `dgui.textfield`                | `TextField`, re-exported by `dgui.widgets` | Done |
| `dgui.editing`                  | `TextInput` base, `TextController` and shared editing: selection, undo, clipboard, IME, input box | Done |
| `dgui.overlays`                 | `Dialog`/`AlertDialog`, `Drawer`, `Tooltip`, `Toast`, `PopupMenu`, `DropdownButton`, `SearchBox`, `ContextMenuRegion` | Done (post-M6) |
| `dgui.icons`                    | `IconName`, `drawIcon`, `drawSpinner`: stroked vector icons | Done |
| `dgui.menus`                    | `Menu`, `MenuRow`, `PopupMenuItem`, `showMenu`: rows shared by every menu | Done |
| `dgui.feedback`                 | `Spinner`, `Skeleton`, `EmptyState` | Done |
| `dgui.pickers`                  | `CalendarDate`/`TimeValue`, date math, `DatePicker`, `TimePicker` | Done (post-M6) |
| `dgui.resources`                | `resourcePath` search (env, exe dir, `../Resources`, cwd) | Done (post-M6) |
| `dgui.internal.testing.scenes`  | Shared test scenes/gallery builders (unittest only) | Done (M6) |
| `dgui.internal.testing.gpu_tests` | GPU golden parity + offscreen edge-case tests (unittest only) | Done (M6) |
| `dgui.internal.testing.editor_tests` | `TextController`, undo, movement keys, editor options of `TextArea`, `MenuButton` (unittest only) | Done |
| `dgui.internal.testing.polish_tests` | Motion, focus, menu, input and feedback tests (unittest only) | Done |
| `dgui.internal.testing.advanced_tests` | Post-M6 widget/overlay/picker/list/layout/editing tests (unittest only) | Done (post-M6) |

## Text

Text is a first-class subsystem, not an afterthought. FreeType rasterizes
glyphs; HarfBuzz shapes text (so ligatures work from the start); dgui owns
line breaking and layout. The renderer receives shaped glyph runs, never raw
strings.

M4 implementation (`dgui.text`):

- `FontFace.load(path)` loads the face for both FreeType (`FT_New_Face`) and
  HarfBuzz (`hb_blob_create_from_file`, `hb_face_create`, `hb_font_create`,
  `hb_ot_font_set_funcs`, scale = upem). `ascent`, `descent`, `lineHeight`
  derive line metrics from the face's font units; `rasterizeGlyph(glyphId,
  sizePx)` returns a `GlyphBitmap` (8-bit coverage + left/top bearings).
- `TextStyle` pairs a face with a logical-pixel size. `shapeText(style,
  text, maxWidth)` returns a `ShapedText` with positioned `PlacedGlyph`s,
  width, height, and first-line baseline. Wrapping is greedy on ASCII spaces
  with hard breaks inside over-long words at UTF-8 codepoint boundaries and
  explicit `\n` hard lines; `maxWidth == infinity` disables wrapping. Full
  UAX #14 line breaking and bidi are out of scope for 0.1.
- HarfBuzz headers are included through the project shim
  `src/dgui/internal/c/harfbuzz_shim.h` (because `hb-ot.h` has a hyphen and
  cannot name a D module); `dgui.internal.c.harfbuzz` re-exports it.
- The Cairo backend caches A8 alpha surfaces per (face cache id, integer
  physical pixel height, glyph id) and renders each glyph with
  `cairo_mask_surface`. Glyphs are rasterized at `size * DPR` and drawn under
  a 1/DPR local scale with the pen/baseline snapped to the physical pixel
  grid, so HiDPI text blits 1:1 instead of upscaling logical-size bitmaps.
  Gradient text paints fall back to their solid color in M4.

## Rendering backend (M4)

- `CairoRenderer` executes a `DisplayList` in logical pixels; `beginFrame`
  allocates/clears an ARGB32 image surface at the physical pixel size and
  applies `cairo_scale(dpr, dpr)`. Offscreen mode exposes `savePng` and
  package-scoped `framePixels`/`framePixelSize` for golden tests. On-screen
  mode creates an `SDL_Renderer` + streaming texture for the `SdlPlatform`
  window and presents in `endFrame` (vsync toggle).
- Paint: solid colors and linear gradients. Transforms: `Mat2D` (2D affine)
  via `pushTransform`/`popTransform`. Clip and transform pushes share one
  nested state stack and must be balanced within a `draw` call.
- Images: `addImage(width, height, rgba)` premultiplies RGBA8 into Cairo
  ARGB32 and returns an opaque handle; `drawImage` clips to the destination
  rect and samples with `CAIRO_EXTEND_PAD` so bilinear filtering does not fade
  borders.
- `RenderException` reports invalid frame lifecycle, SDL failures, and bad
  image data. Unknown image IDs / empty rects are skipped defensively.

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
  pushed via `SDL_PushEvent`. `CairoRenderer` on-screen mode is also
  integration-tested under the dummy driver.
- Golden-image tests (`dgui.internal.testing.render_tests`) render scenes
  offscreen with Cairo and compare against `tests/golden/*.png` via
  `dgui.internal.testing.golden.expectGolden` (8/255 per-channel tolerance,
  1% pixel mismatch budget). Update goldens only through
  `scripts/update-goldens.sh`; the test font is the repository-owned DejaVu
  Sans asset in `tests/fonts/` for determinism.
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

## Current status (M6)

- M0–M4 complete: foundation/quality gates, headless core, layout engine,
  platform layer, Cairo renderer + FreeType/HarfBuzz text + golden pipeline.
- M5 complete: UI runtime, widgets, and testing toolkit —
  - `dgui.ui`: `Widget`, `Component`/`BuildContext`, `Element`/`RenderElement`,
    `ComponentElement` (reactive `trackReads` dependency tracking, dirty
    rebuild queue), `UiRuntime` (pump → flush → fresh layout/arrange → paint),
    `FocusTree` (Tab traversal, focus callbacks, unmount cleanup), event
    dispatch (hit test, pointer capture, wheel bubbling, key/text routing),
    and public `CustomWidget` measure/arrange/paint protocol.
  - `BuildContext.state` keeps one state object per component on its element,
    so it survives parent rebuilds ([ADR 0010](decisions/0010-persistent-component-state.md)).
  - Reconciliation matches by runtime type + `key`; unkeyed siblings match
    positionally; keyed reorder preserves element identity and focus.
  - `dgui.theme`: dark/light `ColorScheme`, `TextRole` sizes, spacing/radius/
    control tokens, `Theme.textStyle`.
  - `dgui.widgets`: `Row`, `Column`, `Padding`, `Align`, `Expanded`,
    `SizedBox`, `Stack`, `ScrollView`, `Container`, `Divider`, `ProgressBar`,
    `Label`, `Button`, `Checkbox`, `TextField`. `dgui` re-exports widgets and
    layout enums; layout node classes remain in `dgui.layout` to avoid name
    collisions.
  - `dgui.app`: on-demand `App` loop over any `Platform` + `Renderer`, and
    `runApp` with the experimental `RendererRegistry` (`"cairo"` default).
  - `dgui.testing`: headless `WidgetTester` (offscreen Cairo + `UiRuntime`),
    synthetic pointer/key/text/wheel events, queries/bounds/focus helpers,
    `expectGolden` golden assertions; golden helper now ships in the library.
  - Examples `counter` and `todo`; cookbook pages for testing and custom
    widgets/backends; widget tests cover every shipped widget and the runtime
    (total coverage 93.0%, widgets 93.0%, widget tests 99.3%).
  - See [ADR 0006](decisions/0006-ui-runtime-widgets-and-testing.md).

- M6 complete: GPU backend, animations, images, debug overlay —
  - `dgui.render.gpu`: single WGSL pipeline over wgpu-native v29 (Metal), SDF
    shapes/strokes with linear AA coverage, 4-stop gradients, physical-DPR
    glyph atlas (2048² R8Unorm), RGBA8 images, transforms, scissor clipping,
    offscreen BGRA8 readback and SDL window presentation
    (`WindowSpec.metal` + `CAMetalLayer.setDevice:` + occluded retry).
    Passes the same golden suite as Cairo within tolerance (ADR 0007).
  - `dgui.animation`: `Easing`, `AnimationController` (reactive value),
    `UiRuntime.animate`/`animationsActive`/`advanceAnimations`, dt-driven
    `App` loop while animations run, `WidgetTester.pump(elapsedSeconds)`.
  - `dgui.image`: stb_image shim (`scripts/build-stb.sh`) for PNG/JPEG/BMP.
  - `UiRuntime` debug overlay/inspector: `setDebugOverlay`, `describeTree`,
    `componentBuilds`, `elementCount`; examples/`runApp` expose `--debug` and
    `--backend=wgpu`.
  - Shared `testing/scenes.d`, GPU golden/parity tests, animation/debug
    integration tests, image decode tests, GPU bench (1.45 ms/frame offscreen
    @1280x720). Total coverage 91.0%.
  - Native setup: `scripts/fetch-wgpu.sh` (pinned SHA-256 dylib) and
    `scripts/build-stb.sh`, run by `scripts/check.sh`.
  - See [ADR 0007](decisions/0007-gpu-backend-animations-images-debug.md) and
    [cookbook/animations-and-debugging.md](cookbook/animations-and-debugging.md).

- Post-M6 widgets/views pass complete (see ADR 0008):
  - `dgui.controls`: selection controls (`Slider`, `Switch`, `Radio!T`,
    `RadioGroup!T`), `Chip`/`Badge`/`Avatar`/`Card`, `ImageView` with fit
    modes and cached uploads via `Renderer.addImage`, `Scrollbar` +
    `ScrollController.jumpTo`/`animateTo`, fixed-extent virtualized
    `ListView`/`GridView`/`Table`, `SplitPane`, `TabBar`/`PageView`,
    `FormController` + validators + `Form`, and multiline `TextArea`.
  - `dgui.overlays`: overlay layer (`OverlaySpec`/`OverlayHandle`/placements,
    focus trap, barrier/Escape dismissal, focus restore, passthrough) backing
    `Dialog`/`AlertDialog`, `Drawer`, `Tooltip`, `Toast`, `PopupMenu`,
    `DropdownButton`, and `ContextMenuRegion`.
  - `dgui.pickers`: `DatePicker`, `TimePicker`.
  - `dgui.ui`: hover chain + cursor routing (`Element.hovered`/`cursorAt`,
    `UiRuntime.cursorShape`, `App` platform cursor sync), clipboard backend
    hooks, overlay layer, renderer access.
  - `dgui.layout`: `Wrap`, `Grid`, `ConstrainedBox`, `AspectRatio`,
    `SizedBox(child, w, h)` wrapper.
  - `dgui.events`: letter keys mapped for Cmd/Ctrl shortcuts (text still via
    text input).
  - Tests: `advanced_tests.d` covers every new public widget/API; coverage
    remains above the 90% gate (90.1% at the time of writing).
  - Demo: `examples/showcase` rebuilt as a full dashboard on both backends;
    cookbook `docs/cookbook/widgets-and-overlays.md`; ADR 0008.

Next: deeper accessibility semantics (screen-reader trees) and full IME
composition remain tracked follow-ups (see `docs/roadmap.md`). Additional
future work: variable-height virtualized lists, animated page transitions,
popup date/time dialogs, drag-and-drop.
