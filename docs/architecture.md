# Dovetail architecture

This document is the working reference for how Dovetail is put together and the
rules contributors (human or AI) must respect. It is updated whenever the
architecture changes; significant decisions get an ADR in
[`docs/decisions/`](decisions/).

## Goals

- A **declarative, retained** UI model with fine-grained reactive signals.
- **Native performance**: native binaries, GPU-ready display list, `@nogc`
  layout and render hot paths.
- **Fast iteration**: sub-second rebuilds on typical projects.
- **Approachable and testable API**: first-class testing toolkit
  (`dovetail.testing`), built-in documentation, predictable semantics.
- **Maintainable by design**: small layered modules, minimal dependencies,
  compiler-enforced boundaries and quality gates.
- **macOS arm64 first** (Tier 1); the core is platform-agnostic so Linux and
  Windows can follow (Tier 2).

Not supported yet: screen readers, right-to-left text, emoji and font fallback,
multiple windows and native menus. See the [roadmap](roadmap.md).

## Layering

```
+------------------------------------------------------------+
|                   dovetail (public API)                    |
+------------------------------------------------------------+
                              |
                              v
+------------------------------------------------------------+
|         widgets, controls, overlays, pickers, app          |
+------------------------------------------------------------+
                              |
                              v
+------------------------------------------------------------+
|                    ui (runtime), theme                     |
+------------------------------------------------------------+
                              |
                              v
+------------------------------------------------------------+
|          layout, text, reactive, animation, image          |
+------------------------------------------------------------+
                              |
                              v
+------------------------------------------------------------+
|          render (Cairo, wgpu)  |  platform (SDL3)          |
+------------------------------------------------------------+
                              |
                              v
+------------------------------------------------------------+
|         dovetail.internal.c.* (the only C interop)         |
+------------------------------------------------------------+
```

Every layer may use the value types in `geometry`, `color` and `events`.

**Dependency rules** (enforced by `src/dovetail/internal/testing/architecture.d`; every new public module needs a rule there):

- `geometry`, `color`, `events`, `reactive` depend on nothing inside Dovetail.
- `layout` depends only on geometry/color/text-measure interfaces.
- `text` depends on geometry; backends use FreeType/HarfBuzz through
  `dovetail.internal.c.*`.
- `render` depends on geometry/color; backends are swappable.
- `ui`, `widgets`, `theme` depend on the public abstractions, never on
  `platform` or C headers directly.
- `platform` backends, renderer backends, and `dovetail.text` are the only places
  allowed to import `dovetail.internal.c.*` (enforced by the architecture test).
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

| Module | Responsibility |
| ------ | -------------- |
| `dovetail` (`src/dovetail/package.d`) | Public API entry point, version |
| `dovetail.internal.c.sdl` | ImportC bridge to SDL3 headers |
| `dovetail.internal.c.cairo` | ImportC bridge to Cairo headers |
| `dovetail.internal.c.freetype` | ImportC bridge to FreeType headers |
| `dovetail.internal.c.harfbuzz` | ImportC bridge to HarfBuzz (`hb.h` + `hb-ot.h` shim) |
| `dovetail.internal.c.wgpu` | ImportC bridge to wgpu-native headers |
| `dovetail.internal.c.stb_image` | Extern(C) declarations for the stb_image shim |
| `dovetail.geometry` | `Vec2`, `Size`, `Rect`, `Insets`, `Constraints` |
| `dovetail.color` | `Color`, `Paint` |
| `dovetail.events` | Pointer/key/text/wheel/focus event types |
| `dovetail.reactive` | `Signal!T`, `Computed!T`, batching, subscriptions |
| `dovetail.render.displaylist` | Display-list commands (shapes, gradients, text, transforms, images) |
| `dovetail.render.renderer` | `Renderer` interface, `RenderException` |
| `dovetail.internal.testing.architecture` | Import-scanning layering tests (unittest only) |
| `dovetail.layout` | Layout protocol, flex/stack/padding/align/scroll/expanded + `Wrap`/`Grid`/`ConstrainedBox`/`AspectRatio`/wrapper `SizedBox`, `TextMeasurer`/`TextBlock` |
| `dovetail.text` | `FontFace` (`load(path, faceIndex)`), `TextStyle` weights/styles, `FontBook`, `ShapedText`, `shapeText`, `GlyphBitmap`, wrapping |
| `dovetail.render.cairo` | Cairo renderer backend (offscreen + SDL window presentation) |
| `dovetail.internal.testing.golden` | Golden PNG comparison helper (library, used by tests + `dovetail.testing`) |
| `dovetail.platform` | `Platform` interface, `WindowSpec`, `PlatformEvent`, `FrameScheduler`, `HeadlessPlatform` |
| `dovetail.titlebar` | `TitleBar` window drag area, `WindowControls` |
| `dovetail.platform.sdl` | SDL3 window, event loop, input, clipboard, cursors |
| `dovetail.ui` | Widgets, components, elements, reconciliation, `UiRuntime` (+ overlay layer, hover/cursor/clipboard), `FocusTree`, `CustomWidget` protocol |
| `dovetail.widgets` | Layout wrappers + `Label`, `Button`, `Checkbox` (+validation captions), `ProgressBar`, `Divider`, `Container`, `ScrollView`/`ScrollController`, `Spacer`, `Wrap`/`Grid`/`ConstrainedBox`/`AspectRatio` |
| `dovetail.theme` | Color schemes, typography, spacing/radius tokens |
| `dovetail.testing` | `WidgetTester`, synthetic events, queries, golden assertions |
| `dovetail.app` | `App` event loop, `runApp`, `RendererRegistry` (`cairo`, `wgpu`), debug overlay flag |
| `dovetail.animation` | `Easing`, `AnimationController`, `Transition`, `applyEasing` |
| `dovetail.image` | `Image`, `decodeImage`, `loadImage` (PNG/JPEG/BMP via stb_image shim) |
| `dovetail.render.gpu` | GPU renderer backend (wgpu-native, Metal first) |
| `dovetail.controls` | `Slider`, `Switch`, `Radio`/`RadioGroup`, `Chip`, `Badge`, `Avatar`, `Card`, `ImageView`, `Icon`, `ListTile`, `ExpansionTile`, `SpinBox`, `Shortcut`, `Semantics`; re-exports the four modules below |
| `dovetail.lists` | `Scrollbar` and virtualized `ListView`, `GridView`, `Table` |
| `dovetail.navigation` | `SplitPane`, `TabBar`, `PageView` |
| `dovetail.forms` | Validators, `FormController`, `Form` |
| `dovetail.textarea` | `TextArea` and its cached line layout |
| `dovetail.textfield` | `TextField`, re-exported by `dovetail.widgets` |
| `dovetail.editing` | `TextInput` base, `TextController` and shared editing: selection, undo, clipboard, IME, input box |
| `dovetail.overlays` | `Dialog`/`AlertDialog`, `Drawer`, `Tooltip`, `Toast`, `PopupMenu`, `DropdownButton`, `SearchBox`, `ContextMenuRegion` |
| `dovetail.icons` | `IconName`, `drawIcon`, `drawSpinner`: stroked vector icons |
| `dovetail.menus` | `Menu`, `MenuRow`, `PopupMenuItem`, `showMenu`: rows shared by every menu |
| `dovetail.feedback` | `Spinner`, `Skeleton`, `EmptyState` |
| `dovetail.pickers` | `CalendarDate`/`TimeValue`, date math, `DatePicker`, `TimePicker` |
| `dovetail.resources` | `resourcePath` search (env, exe dir, `../Resources`, cwd) |
| `dovetail.internal.testing.scenes` | Shared test scenes/gallery builders (unittest only) |
| `dovetail.internal.testing.gpu_tests` | GPU golden parity + offscreen edge-case tests (unittest only) |
| `dovetail.internal.testing.editor_tests` | `TextController`, undo, movement keys, editor options of `TextArea`, `MenuButton` (unittest only) |
| `dovetail.internal.testing.polish_tests` | Motion, focus, menu, input and feedback tests (unittest only) |
| `dovetail.internal.testing.advanced_tests` | Widget/overlay/picker/list/layout/editing tests (unittest only) |

## Text

Text is a first-class subsystem, not an afterthought. FreeType rasterizes
glyphs; HarfBuzz shapes text (so ligatures work from the start); Dovetail owns
line breaking and layout. The renderer receives shaped glyph runs, never raw
strings.

Implementation (`dovetail.text`):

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
  UAX #14 line breaking and bidi are not implemented.
- HarfBuzz headers are included through the project shim
  `src/dovetail/internal/c/harfbuzz_shim.h` (because `hb-ot.h` has a hyphen and
  cannot name a D module); `dovetail.internal.c.harfbuzz` re-exports it.
- The Cairo backend caches A8 alpha surfaces per (face cache id, integer
  physical pixel height, glyph id) and renders each glyph with
  `cairo_mask_surface`. Glyphs are rasterized at `size * DPR` and drawn under
  a 1/DPR local scale with the pen/baseline snapped to the physical pixel
  grid, so HiDPI text blits 1:1 instead of upscaling logical-size bitmaps.
  Gradient text paints fall back to their solid color.

## Rendering backend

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
  `dovetail.internal.c.*`; no third-party D binding packages are used (see
  [ADR 0002](decisions/0002-importc-binding-strategy.md)).
- Include/link flags live in the root `dub.json` (`dflags-ldc` and `libs`).
- Wrap C symbols in a narrow D surface: internal callers import only the
  binding module they need; public API never exposes C types or pointers.
- Macros that ImportC cannot fold (token-pasting, `SDL_UINT64_C`, etc.) are
  mirrored as documented constants in the binding module, e.g.
  `dovetailWindowResizable` in `dovetail.internal.c.sdl`.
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
- Golden-image tests (`dovetail.internal.testing.render_tests`) render scenes
  offscreen with Cairo and compare against `tests/golden/*.png` via
  `dovetail.internal.testing.golden.expectGolden` (8/255 per-channel tolerance,
  1% pixel mismatch budget). Update goldens only through
  `scripts/update-goldens.sh`; the test font is the repository-owned DejaVu
  Sans asset in `tests/fonts/` for determinism.
- The frame scheduler and clock are injectable; tests never sleep or depend on
  wall-clock time.
- Golden tests render a DisplayList offscreen through Cairo (PNG) and compare
  pixels with a documented tolerance. Cairo is the reference backend; the GPU
  backend must match it.
- `dovetail.testing` (`WidgetTester`, `pumpWidget`, synthetic pointer/key/text
  events, focus queries, golden assertions) is the same toolkit used by the
  framework's own tests and by application developers.

## Documentation and decision records

- Every public declaration has Ddoc with params/returns and a runnable example
  where practical.
- Architecture changes update this file; significant decisions get an ADR in
  `docs/decisions/NNNN-*.md`.
- Changelog entries are added under `[Unreleased]` in [CHANGELOG.md](../CHANGELOG.md)
  for every user-visible change.
