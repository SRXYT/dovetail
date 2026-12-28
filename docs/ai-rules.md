# AI-assisted development rules

These rules keep AI-generated contributions idiomatic, reviewable, and
consistent with Dovetail's architecture. They apply to every contributor using
AI tools, and to the framework authors themselves. Human contributors remain
fully responsible for everything they submit.

## Golden rules

1. **Read before writing.** Read `docs/architecture.md` and the module you are
   changing. Keep to the layering rules; do not invent new top-level
   abstractions without an ADR.
2. **One reviewable unit at a time.** Implement a single module or behavior
   per change; run the quality gates after each unit.
3. **The compiler and tests are the reviewer.** After every generated block
   run `./scripts/check.sh` (or at minimum `dub test --compiler=ldc2` and the
   example build). Nothing is "done" until the gates pass.
4. **Public surface is sacred.** Every public symbol needs Ddoc, a test, and
   a deliberate reason to exist. Keep helpers `private` or in
   `dovetail.internal.*`.
5. **No new dependencies without an ADR.** Do not add `bindbc-*`, `arsd`, or
   other packages. Use ImportC for C libraries and the existing
   `dovetail.internal.c.*` modules.

## Language: modern D2 only

- Use `std.stdio.writeln`/`writefln` (never `printf`), `std.algorithm`,
  `std.range`, `std.file`, `std.json` etc. Do not emit D1 idioms
  (`std.stream`, `toString()` overrides that rely on old behavior, etc.).
- Templates use D syntax `!()`: `to!int("42")`, `Array!string`. Use UFCS where
  it improves readability (`"42".to!int`), not as a puzzle.
- Prefer `struct` for value types; use `class` only where identity,
  inheritance, or shared mutable state is required.
- Use `const`/`immutable` deliberately: D's `const` is transitive.
- Use `scope(exit)` for cleanup in C-interop code.
- Format with `dfmt` (`./scripts/format.sh`); the repository `.editorconfig`
  (4 spaces, LF, UTF-8) is authoritative.
- Pass `dscanner --styleCheck`; document every public declaration so the
  `undocumented_declaration_check` stays quiet.
- `-w` (warnings as errors) is on. Do not silence warnings with casts unless
  the cast is correct and commented.

## Module attributes and safety

- Pure-D modules in `dovetail.geometry`, `dovetail.color`, `dovetail.events`,
  `dovetail.reactive`, `dovetail.layout`, `dovetail.ui`, `dovetail.widgets`, `dovetail.theme`:
  start with `@safe:` at module scope unless there is a documented reason.
- Hot paths explicitly designated in the roadmap (layout measure/arrange,
  display-list building, renderer draw loops when applicable): `@nogc:`.
  Do not allocate GC memory inside `@nogc` code; do not call Phobos functions
  that allocate without checking.
- No `Object.factory`, runtime reflection, or `__traits(allMembers)` hacks
  without a documented reason and tests.
- Never swallow errors silently: return `null`/`false` with a logged reason or
  throw a framework-defined exception type.

## C interop (ImportC)

- C headers are imported only in `src/dovetail/internal/c/`:
  `sdl.d`, `cairo.d`, and later `freetype.d`, `harfbuzz.d`.
- Never `import SDL3.SDL`, `import cairo;`, or any C header outside those
  modules. Never expose C types (`SDL_Window*`, `cairo_t*`, ...) in public
  signatures or public fields.
- Build flags live in the root `dub.json` (`dflags-ldc`, `libs`). If a new
  system library or include path is needed, add it there and update
  `THIRD_PARTY_LICENSES.md` and `docs/architecture.md`.
- Macros that ImportC cannot fold (e.g. `SDL_UINT64_C(...)` token pasting)
  get documented D constants in the wrapper module, named with the `dovetail`
  prefix, with the original macro in the doc comment. Add/keep a test or
  example that exercises them.
- Importing SDL brings C's `size_t` alias into scope and shadows D's; use
  `ulong`/`ptrdiff_t` explicitly in code that imports SDL3.
- Header flags note: C-preprocessor include paths must be passed with `-P-I`
  for LDC; ImportC module resolution uses `-I=`.
- When C calls return handles or errors, check for null/failure and report
  through `SDL_GetError()` or `cairo_status_to_string` during development;
  production framework code will surface errors through Dovetail's error type.
- Platform rule: public API never exposes C handles (the SDL window pointer
  is reachable only through a `package(dovetail)` accessor for renderer backends
  and tests). Methods on `SdlPlatform` that implement the `@safe` `Platform`
  interface are `@trusted` because SDL calls are `@system`; keep all pointer
  and union access inside that single backend module.
- Platform tests: deterministic unit tests use `HeadlessPlatform`; SDL
  integration tests select `SDL_VIDEO_DRIVER=dummy` via `setenv` before
  `open()` and inject events with `SDL_PushEvent`. Never open a real visible
  window from `dub test` or CI.

## Testing rules

- Every new behavior needs a `unittest` (or a scripted test) that fails
  without the change.
- Tests must be deterministic and must not require a visible window, display
  server, network, or wall-clock sleeps. Use the headless platform/fake clock
  and synthetic events from `dovetail.testing`.
- Golden images live under `tests/golden/` and are updated only through the
  documented `scripts/update-goldens.sh`; never hand-edit them.
- Do not weaken or delete an existing test to make a change pass.
- Run `dub test --compiler=ldc2` after each change, and `./scripts/check.sh`
  before finishing.

## Documentation rules

- Ddoc (`///`) on every public declaration with params/returns and, where
  useful, a runnable `---` example block.
- Update the relevant docs in the same change:
  - `docs/architecture.md` for structure/data-flow changes,
  - `docs/roadmap.md` when a planned item is done,
  - `docs/decisions/NNNN-*.md` for significant decisions,
  - cookbook/guide pages for user-facing behavior,
  - `CHANGELOG.md` under `[Unreleased]` for every user-visible change.
- License header on every new D file:
  ```d
  // Copyright (c) 2026 Liam Pegus
  // SPDX-License-Identifier: MIT
  ```

## Prompting and context tips

- Give the model the exact struct/interface definitions you want implemented
  against, plus the relevant existing module, rather than relying on memory of
  the repository.
- For C library calls, include the exact function signatures or header names;
  models frequently hallucinate outdated SDL2/bindbc APIs. SDL3 is the target.
- Remind the model that this repository uses **LDC 1.43 + ImportC**, not
  DMD on this machine, and that `size_t` is shadowed when SDL is imported.
- Useful note: `Programming in D` idioms use `writeln`, `std.algorithm`,
  `std.range`, `static if`, `mixin`, `__traits`; prefer simple templates and
  `unittest` blocks over clever one-liners.

## GPU, animation, image, and debug rules

- `dovetail.render.gpu` implements the same `Renderer` contract as Cairo. Keep
  all wgpu/ImportC calls inside that backend (and its `dovetail.internal.c.wgpu`
  wrapper). Golden parity tests (`gpu_tests.d`) must keep passing against the
  Cairo-generated PNGs; do not relax the golden tolerance to hide GPU
  regressions. Goldens are updated only by Cairo via `scripts/update-goldens.sh`.
- The WGSL pipeline is deliberately single-pipeline (shapes mode 0, glyph mask
  mode 1, image mode 2) with a 152-byte vertex; shape AA coverage is
  `clamp(0.5 - sdf/fw, 0, 1)`, strokes use `|sdf| - lineWidth/2`. Gradients
  support up to 4 stops on GPU (Cairo remains the arbitrary-stop reference).
  Text is rasterized at physical size and snapped to physical pixels before
  atlas upload; keep the 1px atlas padding and 256-byte row stride for
  `queueWriteTexture`.
- Window mode requires `WindowSpec.metal = true` (runApp sets it for
  `"wgpu"`). The Metal `MTLDevice` from `wgpuDeviceGetNativeMetalDevice` must
  be bound to SDL's `CAMetalLayer` (`setDevice:` via `objc_msgSend`), and
  `WGPUSurfaceGetCurrentTextureStatus` value `0x30001` (Occluded) must skip
  the frame (`frameSkipped`) so `App` retries after the window is drawable.
- Native dependencies: wgpu-native v29.0.1.1 is pinned in
  `scripts/fetch-wgpu.sh` (SHA-256 verified; headers vendored under
  `third_party/wgpu-native/include`); stb_image is compiled by
  LDC as part of the package. The GPU renderer exists only in the DUB
  configuration `wgpu`; code outside `dovetail.render.gpu` that uses it needs
  `version (DovetailWgpu)`. Update THIRD_PARTY_LICENSES and ADR 0007 for any
  version bump.
- `dovetail.image` is the only public consumer of the stb shim; `decodeImage`
  copies into a D `ubyte[]` and frees the C buffer. Add image formats by
  editing the shim's `STBI_ONLY_*` defines and documenting in ADR 0007.
- `dovetail.animation`: `AnimationController` publishes through `Signal!double`;
  register via `context.runtime.animate(controller)` in `build` (idempotent);
  never tick it from `paint`/`build`. `App` advances it with monotonic time;
  tests use `WidgetTester.pump(elapsedSeconds)`. Easing is applied in `value`;
  `progress` stays linear.
- Debug overlay/inspector is part of `UiRuntime` (painted after the widget
  tree); `describeTree()` output is asserted in tests, keep its format stable
  enough for tooling. Examples expose `--debug` and `--backend=wgpu`.
- **D numeric initialization:** floating-point fields default to NaN (unlike
  ints, which default to 0). Always write `double foo = 0;` in classes/structs
  (`ScrollViewElement._offset`, `AnimationController._progress` were real
  bugs). This also applies to locals that may be read before assignment.
- Loop-closure capture (see UI rules) applies to animations/callbacks in
  lists too: bind per-row values through a helper method call.

## Extended widget, overlay, and interaction rules

- Text shown in more than one place or menu needs a `TextController`, kept with
  the text (ADR 0014). `examples/editor` shows how.
- Text inputs share `EditableElement` in `dovetail.editing`; put anything that does
  not depend on layout there. Elements with one child extend
  `SingleChildElement`.
- New modules `dovetail.controls`, `dovetail.overlays`, `dovetail.pickers` have explicit
  layering rules in `architecture.d`; controls may use widgets/ui/image/
  platform/animation/reactive/render, overlays may use widgets/ui/platform
  etc, pickers stay independent of widgets/controls. Update the table when
  adding imports.
- **Overlay layer**: declarative `Dialog`/`AlertDialog`/`Drawer`/`Toast`
  widgets are transparent elements with null layout that mount content via
  `UiRuntime.showOverlay`; they must close on unmount and update content via
  `OverlayHandle.update`. Modal overlays own pointer routing, Escape/barrier
  dismissal, Tab focus trapping, and focus restoration. Overlay content needs
  a callback that removes the widget from state (controlled pattern).
- **Hover/cursor**: implement `Element.onHoverChanged` (request a pump) and
  `Element.cursorAt(point)` on interactive elements; runtime maintains the
  hover chain and `UiRuntime.cursorShape`; `App` syncs it to the platform.
  `WidgetTester` tests assert `runtime.cursorShape` and `element.hovered`.
- **Looks and motion** (ADR 0012): never write a color, radius, duration or
  shadow into a widget; use the theme. Paint hover and focus with
  `RenderElement.paintHover`/`paintFocusRing`, floating surfaces with `Surface`
  or `Theme.shadow`, icons with `drawIcon`. Animate with a `Transition` stepped
  by `runtime.transition` in `paint`; it handles reduced motion and frames.
  Input and state must not wait for an animation.
- **Text editing/clipboard**: keyboard shortcuts use `Key.a`/`c`/`v`/`x`
  with `modifiers.meta || modifiers.ctrl`; printable input still arrives via
  `onTextInput`. Clipboard access goes through `UiRuntime.clipboardText`/
  `setClipboardText` (SDL backend wired by `App`; fallback string for tests).
  Keep per-element `_text` mirrors so multiple keys/edits between pumps see
  the proposed value; clamp cursor/anchor on every update.
- **Images**: `ImageView` uploads through `Renderer.addImage` (interface
  method) and caches the handle while RGBA slice pointer/length are unchanged.
  Keep image drawing backend-agnostic through `DisplayList.drawImage`.
- **Virtualized lists**: `ListView` relies on fixed `itemExtent`; sync only
  visible + overscan rows and reconcile elements by item index; do not
  implement virtualization by eagerly building all items. `GridView`/`Table`
  compose `ListView`. They need bounded viewport height (use `Expanded` or
  `SizedBox(child, w, h)`).
- **Scroll**: `ScrollView`/`Scrollbar` share `ScrollController` metrics
  (`viewportExtent`, `contentExtent`, `maxOffset`); `animateTo` must register
  its `AnimationController` with the runtime so `App` and
  `WidgetTester.pump(dt)` tick it. Scrollbar drag maps pointer positions into
  offsets and clamps. `onWheel` handlers must return true only when the event
  actually changed their scroll/page offset (off-axis or clamped-at-boundary
  events return false) so wheel input chains to outer scroll views.
  `UiRuntime` latches the handling scrollable for `wheelLockDuration` seconds
  (0.35s default) so an active scroll gesture stays on the original view when
  the pointer drifts over nested/neighboring scrollables; pointer down or
  expiry releases the latch. Tests can set `runtime.wheelLockDuration = 0`.
- **Validation**: `TextField`/`TextArea`/`Checkbox` captions use
  `errorText` > `validator(value)` > `helperText`; callbacks and validators
  must remain pure for headless tests. `FormController` stores named
  validators and exposes `validate()`/`errors()`/`errorFor`.
- **Numeric initialization**: local `double` variables also default to NaN;
  initialize layout accumulators (`double x = 0;`) — NaN coordinates broke
  Wrap/Grid until initialized.
- **App essentials**: `FontBook.resolve` is @safe; `FontBook.system()` is
  trusted/best-effort (skips missing files). `Shortcut` must unregister on
  unmount and re-register when key/modifiers change; runtime shortcuts run
  before focused-widget keys. `Platform` implementations must implement
  window methods/dialogs/theme/drop; `App` owns close confirmation and
  `closeRequested`. `ImageView` must remove its image handle on unmount or
  replacement. `TextArea` visual lines (soft wrap) drive caret, selection,
  hit-testing and Up/Down/Home/End; `EditSnapshot` stacks are pushed only on
  user edits and cleared when the parent replaces text. `SpinBox` keeps a
  local value mirror for multiple events per frame. `SdlPlatform` dialogs
  allocate filter/path strings with C `malloc` and free in the callback.
- **No loop closures**: build per-item callbacks in helper methods taking the
  item/index as parameters (demo uses `tagChip(i, ...)`, `buildPage(i, ...)`,
  `virtualRow(i, ...)`).
- Keep `tests/golden/` generated only through Cairo; new widget tests in
  `advanced_tests.d` must be deterministic/headless and lint-clean.

## UI runtime and widget rules

- Widgets are descriptions. Component state that must survive a parent rebuild
  goes in `context.state(() => new MyState())`, not in component fields
  (ADR 0010). Read reactive
  state (`Signal`/`Computed`) only during `Component.build` so dependency
  tracking works. Do not store runtime/element references in widgets.
- **D class-initializer pitfall:** never initialize class-type reference
  fields with `new` in a field initializer inside widgets/components (for
  example `Signal!int count = new Signal!int(0);`). D stores class field
  initializers in the shared class `.init`, so every instance would share the
  same signal/controller. Assign them in a constructor instead.
- Controlled widgets (`TextField`, `Checkbox`) call their callbacks with the
  proposed value; update parent state there and rebuild. Do not mutate widget
  fields directly.
- Keep reconciliation stable: put a `key` on the top-level sibling widget of
  dynamic list items (not on a nested child) so elements/focus survive
  reorder/removal. Do not use changing index-based keys for row identity.
- **D loop-closure pitfall:** closures created inside a `foreach` body all
  share the same captured variables (including loop-body locals such as
  `const index = i`). Never create row callbacks directly in a loop; build
  each row in a separate function/method taking the index and item as
  parameters (see `examples/todo` `buildRow` and the `ListHost` regression
  test in `widget_tests.d`).
- Built-in widgets resolve all colors/typography/radii from `Theme` tokens
  (`context.theme` in components). Do not hard-code colors in widgets; add a
  new theme token if needed.
- `CustomWidget` is a layout leaf: implement `measure(constraints, theme)` via
  `constraints.constrain(...)`, optional `arrange(bounds, theme)`, and
  `paint(ref DisplayList, bounds, theme)`. Compose interactions with built-ins
  in a `Component`. Do not add hidden mutable globals to custom widgets.
- `dovetail` re-exports widgets and layout enums, not `dovetail.layout` node classes
  (name collisions). Advanced layout uses `import dovetail.layout;` explicitly.
- Events: `UiRuntime` owns hit testing, pointer capture, focus tracking,
  Tab/Shift+Tab traversal, wheel bubbling, and key/text routing. `PageView`
  must not consume wheel events (tabs switch by click/drag/keyboard only) so
  mouse/trackpad scroll gestures never change pages; keep `TabBar`/`PageView`
  in sync through explicit callbacks. New
  interactive widgets implement the relevant `Element` hooks; do not hook the
  platform layer directly.
- `dovetail.testing.WidgetTester` is the public test harness; widget tests live
  in `dovetail.internal.testing.widget_tests` (unittest-only) and use
  `pumpWidget`, synthetic events, queries, and `expectGolden`. The golden
  helper (`dovetail.internal.testing.golden`) ships in the library for
  `WidgetTester.expectGolden`; do not import it from other public modules.
- `dovetail.app.RendererRegistry` is experimental: keep `App(root, theme, platform,
  renderer)` injection stable and documented for custom backends.
- When adding a widget: implement `measure/arrange/paint` through shared
  layout nodes where possible, add Ddoc for all public declarations and enum
  members, add headless tests to `widget_tests.d` covering pointer + keyboard
  + focus, update the gallery golden (`./scripts/update-goldens.sh`), and
  document it in the cookbook.

## Text, rendering, and golden rules

- Shaping and rasterization live in `dovetail.text`; it is the only non-backend
  public module allowed to import `dovetail.internal.c.*`. HarfBuzz's `hb-ot.h`
  is exposed through the project shim `src/dovetail/internal/c/harfbuzz_shim.h`
  (import path `dovetail.internal.c.harfbuzz`), never include HarfBuzz headers
  directly elsewhere. FreeType comes via `dovetail.internal.c.freetype`.
- Renderers consume `ShapedText` glyph runs, never raw strings; do not add
  string-based text commands to the display list. `DisplayList.drawText`
  accepts `const ShapedText` through the documented read-only `mutableText`
  helper in `displaylist.d`; do not scatter const casts elsewhere.
- Cairo backend methods implementing the `@safe` `Renderer` interface are
  `@trusted`; all Cairo/SDL pointer calls stay inside `dovetail.render.cairo`.
  Clip/transform pushes must be balanced and properly nested in a `draw` call.
- Paint gradients are `GradientStop[]` slices; do not mutate stops after
  recording them in a display list.
- Golden images under `tests/golden/` are generated artifacts. Never edit
  them by hand; run `./scripts/update-goldens.sh`, inspect the PNGs, and
  commit intentional changes together with the code change and an ADR/changelog
  note when the scene or tolerance changes.
- Golden tolerance (8/255 per channel, 1% pixel budget) is defined in
  `src/dovetail/internal/testing/golden.d`; do not weaken it to make a failing
  test pass. Investigate rendering regressions instead.
- Text tests and the demo use `tests/fonts/DejaVuSans.ttf` (test-only asset);
  do not depend on OS-installed fonts in tests or goldens.

## Quality-gate commands

```sh
./scripts/format.sh              # format all D sources in place
./scripts/format.sh --check      # verify formatting without editing
dscanner --styleCheck src examples
dub test --compiler=ldc2         # unit tests
dub build --compiler=ldc2        # library build
(cd examples/hello && dub build --compiler=ldc2)
./scripts/coverage.sh            # coverage gate (>= 90% executable lines)
./scripts/update-goldens.sh      # rewrite golden PNGs after intentional render changes
(cd bench && dub run -b release --compiler=ldc2)   # layout + render + GPU benchmarks
./scripts/check.sh               # everything above
DOVETAIL_SMOKE=1 ./scripts/check.sh  # also presents 3 hello frames
```
