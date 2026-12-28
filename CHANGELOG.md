# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.0] - 2026-12-28

### Added

- A logo, in `docs/logo`.
- `scripts/bundle-macos.sh` turns an application into a self-contained `.app`
  that runs on a Mac without Homebrew, with its icon, licenses and signature.

### Changed

- The example bundles include their libraries, and state the macOS version they
  need instead of always claiming 13.0.

## [0.1.1] - 2026-12-28

### Fixed

- The README shows its screenshot and note correctly on the DUB registry. The
  framework itself is unchanged.

## [0.1.0] - 2026-12-28

The first release. This section covers the project from its start.

### Changed

- **The project is now called Dovetail; it was dgui.** Applications change
  `import dgui` to `import dovetail` and the DUB dependency `dgui` to
  `dovetail`. The environment variables `DGUI_*` are now `DOVETAIL_*`.
- **Dovetail works as an ordinary DUB package, without setup scripts**; ADR 0015.
  The image decoder is compiled with the package. The wgpu renderer is optional:
  applications that use it add `"subConfigurations": { "dovetail": "wgpu" }`.
- A triple click in a `TextArea` selects one line instead of the whole text.
- `dovetail.controls` is split into `dovetail.lists`, `dovetail.navigation`, `dovetail.forms`
  and `dovetail.textarea`, and `TextField` moved to `dovetail.textfield`. The old
  modules re-export them, so no import has to change.
- `TextField` and `TextArea` share a `TextInput` base class and one editing
  implementation. `TextArea` wraps only edited paragraphs again, shapes only
  visible lines, scrolls with the wheel, takes Page Up/Down and a
  `scrollController`, and turns pasted `\r\n` into `\n`.
- All built-in widgets share hover, pressed and focus painting. Focus rings
  show only after keyboard input; text fields always show their focus.
- Menus contain `MenuRow` widgets instead of `Button`. Dialog actions are
  aligned right, scrollbars are thin and fade when idle, table rows have
  dividers and no gap.
- `Platform` implementations must add `reducedMotion`.
- Binding strategy: ImportC on system headers instead of third-party
  bindings (see ADR 0002).
- Toolchain baseline: LDC 1.43.0 (DMD 2.113.0 frontend); DMD is not
  available natively on this macOS arm64 setup (see ADR 0003).

### Added

- **Text editor example** (`examples/editor`, `scripts/package-editor.sh`) and
  what it needs: ADR 0014.
  - `TextController`: selection, history, clipboard commands and focus of a
    `TextField` or `TextArea`; `TextSelection`.
  - `TextArea.lineNumbers`, `fillHeight`, `framed`, `tabText`, `autoIndent`,
    `font`, `fontSize` and `highlights`.
  - Word, line and document movement and deletion with Option, Control and
    Command; undo groups typed words and keeps 1000 steps.
  - `Button.keepsFocus` for toolbars and `Button.autofocus` for the default
    button of a dialog.
  - `MenuButton`; `ButtonStyle.plain`; `WindowSpec.closeShortcut`; `Element.wantsTab`;
    `Key.digit0`, `minus` and `equal`. Tabs are drawn four spaces wide.

- **Widget polish and motion:** ADR 0012.
  - `ColorScheme.success`/`warning`/`hover`/`pressed`/`focus` and the derived
    `hoverTint`, `pressedTint`, `focusRing`, `raised`, `thumb`, `disabled`;
    `Theme.radiusSmall`/`radiusLarge`, `motionFast`/`motion`,
    `Theme.shadow(Elevation)`; `Color.mix`/`luminance`.
  - `DisplayList.drawShadow`, `strokePath`, `pushOpacity`/`popOpacity`; images
    honor the paint's alpha in both backends.
  - `Transition`, `UiRuntime.transition`, `requestFrameAt`, `reducedMotion`
    and `focusVisible`; `Platform.reducedMotion` (macOS setting).
  - `dovetail.icons`: 32 vector icons, `drawIcon` and `drawSpinner`.
  - `dovetail.menus`: `Menu`/`MenuRow` with icons, checkmarks, shortcuts,
    separators, arrow keys and scrolling; used by every menu and dropdown.
  - `dovetail.feedback`: `Spinner`, `Skeleton` and `EmptyState`; `SearchBox` in
    `dovetail.overlays`; `Surface` in `dovetail.widgets`.
  - `Button` size, icon, loading, `ghost` and `danger`; indeterminate
    `Checkbox` and `ProgressBar`; `TextField` label, icon, clear and reveal
    buttons and a blinking caret; `TextArea.label`; `Slider.formatValue` and
    value bubble; `TabStyle.segmented`; `ListTile` icons; `Table` sorting and
    right-aligned numbers; `ToastKind`, toast action and stacking;
    `DatePicker.today`; `OverlaySpec.motion`, `margin` and `stacked`.

- **Themes:** eight new `ColorScheme`s (`nord`, `dracula`, `solarizedDark`,
  `solarizedLight`, `gruvbox`, `forest`, `rose`, `highContrast`),
  `themePresets()` for pickers and `Theme.withColors`. The showcase has a theme
  dropdown and `--theme=NAME`.

- **Custom title bars:** `WindowSpec.titleBar` (`TitleBarStyle.system`,
  `overlay`, `none`), `TitleBar` drag area and `WindowControls` buttons in
  `dovetail.titlebar`; `minimizeWindow`, `toggleMaximizeWindow`,
  `windowMaximized`, `titleBarStyle` and `titleBarMetrics` on `Platform` and
  `UiRuntime`; `Element.isWindowDragArea`; optional `platform` argument for
  `UiRuntime`. The showcase accepts `--titlebar=system|overlay|none`; ADR 0011.

- **Persistent component state:** `BuildContext.state(factory)` keeps a
  component's state object across parent rebuilds; ADR 0010. The counter
  example, app template, cookbook and a new showcase card use it.

- **Accessibility, IME, and animation follow-ups:** `TextEditingEvent`,
  `PlatformEventKind.textEditing`, SDL composition event translation,
  `UiRuntime.dispatchTextEditing`, `Element.onTextEditing`,
  `WidgetTester.editText`, IME composition rendering in TextField/TextArea;
  `SemanticRole`, `AccessibilityNode`, `UiRuntime.accessibilityTree()` (root +
  overlays), `Semantics` wrapper and built-in semantics for Button/Checkbox/
  TextField/TextArea/Slider; `Easing.easeInQuad`/`easeOutQuad`/
  `easeInOutSine`/`easeOutBack`, `lerp`, and animated `PageView` page
  transitions (0.22s easeOutCubic).

- **App essentials:** `FontWeight`/`FontStyle`, `FontBook`
  (nearest weight/style fallback, `FontBook.system()`), `Theme.dark/light(book,
  family)` + `textStyle(role, weight, style)`, `Label`/`Button` weight/style;
  global `Shortcut` widget + `UiRuntime.registerShortcut`/`unregisterShortcut`;
  window controls (`setWindowTitle/Fullscreen/Size/MinimumSize/MaximumSize`),
  `WindowSpec` min/max/fullscreen, `onCloseRequest`/`requestClose`/`quit`;
  `Platform.systemTheme`/open/save dialogs, `fileDrop`/`systemThemeChanged`
  events, runtime `openFileDialog`/`saveFileDialog`/`onFileDrop`/
  `onSystemThemeChanged`; `dovetail.resources.resourcePath`; app template
  `templates/basic-app` + `docs/packaging.md`; TextField/TextArea undo/redo,
  right-click edit menu, TextArea word-aware soft wrapping; `Renderer
  .removeImage` + `ImageView` handle cleanup; GPU `resetGlyphAtlas`/
  `atlasResetCount`; overlay auto-flip placement; `Icon`, `ListTile`,
  `ExpansionTile`, `SpinBox`; ADR 0009.

- **Extended widgets, views, overlays, and runtime polish:**
  - `dovetail.controls`: `Slider`, `Switch`, generic `Radio!T`/`RadioGroup!T`,
    `Chip`, `Badge`, `Avatar`, `Card`, `ImageView`/`ImageFit` (lazy upload via
    `Renderer.addImage`, cached handles, contain/cover/fill/none/scaleDown),
    `Scrollbar`, fixed-extent virtualized `ListView`, `GridView`, `Table`,
    `SplitPane`, `TabBar`, `PageView`, `FormController` + `validateRequired`/
    `validateEmail`/`validateMinLength` + `Form`, and multiline `TextArea`.
  - `dovetail.overlays`: modal `Dialog`/`AlertDialog`, side `Drawer`, `Tooltip`,
    auto-dismissing `Toast`, `PopupMenu`/`PopupMenuItem`, `DropdownButton`,
    and right-click `ContextMenuRegion`.
  - `dovetail.pickers`: `CalendarDate`/`TimeValue`, calendar math helpers,
    `DatePicker`, and `TimePicker`.
  - `dovetail.layout`: `Wrap`, `Grid`, `ConstrainedBox`, `AspectRatio`, wrapper
    support in `SizedBox(child, w, h)`, and `Scroll` measured extent fields.
  - `dovetail.widgets`: `Spacer`, layout widgets for the new layout nodes,
    `TextField` selection (mouse click/drag, double/triple click, Shift
    arrows/Home/End), clipboard Cmd/Ctrl+A/C/X/V, `obscure`, `readOnly`,
    `formatter`/`validator`/`helperText`/`errorText`, `onSubmitted`;
    `Checkbox` helper/error/validator captions; `ScrollController`
    `jumpTo`/`animateTo`/`stopAnimation` and `isAnimating`; focusable
    `ScrollView` with keyboard scrolling; hover/pressed/cursor visuals.
  - `dovetail.ui`: overlay layer (`showOverlay`, `OverlaySpec`, `OverlayPlacement`,
    `OverlayHandle`, focus trap, barrier/Escape dismissal, passthrough,
    restore focus), hover chain/cursor routing (`Element.hovered`,
    `cursorAt`, `UiRuntime.cursorShape`, `App` platform cursor sync), and
    clipboard backend hooks with fallback.
  - `dovetail.events`: letter keys `a`–`z` for shortcuts; SDL maps letter keycodes.
  - `Renderer.addImage` added to the backend interface; `UiRuntime.renderer`
    wired by `App` and `WidgetTester`.
  - Tests in `advanced_tests.d` cover every new control/view/API (selection,
    editing, virtualization build counts, overlays, validation, pickers,
    layout geometry, hover/cursor); coverage gate passes.
  - `examples/showcase` rebuilt as a complete interactive dashboard (overlays,
    drawer, toasts, tooltips, context menu, dropdown, tabs/pages, split pane,
    image preview, virtualized list + scrollbar, table, validated form,
    radios/switch/slider/chips, layout showcase, theme/debug toggles).
  - ADR 0008 and cookbook `docs/cookbook/widgets-and-overlays.md`.

- **GPU backend, animations, images, debug:** `dovetail.render.gpu.GpuRenderer`
  (wgpu-native v29.0.1.1, Metal first): single WGSL pipeline with SDF shapes,
  anti-aliasing, up-to-4-stop gradients, 2048² R8 glyph atlas (physical DPR
  rasterization + pen snapping), RGBA8 images, affine transforms, scissor
  clipping, 256-byte-aligned uploads, offscreen BGRA8 readback, Metal-layer
  window presentation with MTLDevice binding and occluded-frame retry.
  `RendererRegistry` registers `"wgpu"`; examples accept `--backend=cairo|wgpu`.
- `dovetail.animation`: `Easing` curves and `AnimationController` (reactive
  `Signal!double value`, forward/reverse/stop/reset/jumpTo/tick,
  `onCompleted`); `UiRuntime.animate`/`animationsActive`/`advanceAnimations`;
  `App` monotonic dt-driven continuous frames only while active;
  `WidgetTester.pump(elapsedSeconds)`.
- `dovetail.image`: `loadImage`/`decodeImage` PNG/JPEG/BMP decoding via vendored
  stb_image C shim.
- Debug inspector/overlay: `UiRuntime.setDebugOverlay` summary panel,
  `describeTree()`, `componentBuilds`, `elementCount`; `App`/`runApp`
  `debugOverlay` flag; examples `--debug`.
- `scripts/fetch-wgpu.sh` (pinned SHA-256 wgpu-native dylib),
  vendored wgpu headers/licenses under `third_party/wgpu-native/`, and
  `WindowSpec.metal` for Metal-capable SDL windows.
- Shared headless `scenes.d` builders; `gpu_tests.d` (golden parity for
  shapes/text/text_hidpi/widgets, decoded PNG round-trip, lifecycle/error/
  clip edge cases); animation/runtime/debug integration tests in
  `widget_tests.d`; `image.d` decode tests; GPU benchmark in `bench/` (1.45
  ms/frame offscreen+readback at 1280x720 @2x).
- Cookbook page `docs/cookbook/animations-and-debugging.md`; ADR 0007.
- Interactive `examples/showcase`: scrollable two-pane dashboard exercising
  every built-in widget (Row/Column/Expanded/SizedBox/Align/Stack/Padding/
  Container/Divider/ScrollView, Label roles, primary/secondary/disabled
  Button, Checkbox, controlled TextField, ProgressBar), a looping eased
  `AnimationController` in a child component, custom `PulseCanvas` and
  `PaletteSwatches` CustomWidgets, live dark/light theme switching via
  `UiRuntime.theme`, debug overlay toggle, and `--backend=cairo|wgpu`,
  `--debug`, `--light` flags.

- **UI runtime, widgets, and testing:** `dovetail.ui` (`Widget`, `Component`,
  `BuildContext`, `Element`, `RenderElement`, `UiRuntime`, `FocusTree`,
  `CustomWidget` measure/arrange/paint protocol); reactive dependency
  tracking for components with dirty-subtree rebuilds, reconciliation by
  type/key, background fill + fresh layout/arrange/paint per pump, pointer
  capture, wheel bubbling, key/text routing, Tab/Shift+Tab focus traversal.
- `dovetail.theme`: dark/light `ColorScheme`, `TextRole` sizing, spacing/radius/
  control tokens, `Theme.textStyle`.
- `dovetail.widgets`: `Row`, `Column`, `Padding`, `Align`, `Expanded`, `SizedBox`,
  `Stack`, `ScrollView`/`ScrollController`, `Container`, `Divider`,
  `ProgressBar`, `Label`, `Button`, `Checkbox`, `TextField` (controlled inputs,
  pointer + keyboard interaction, focus rings/caret, Unicode-safe editing).
- `dovetail.testing.WidgetTester`: headless offscreen harness with `pumpWidget`,
  synthetic pointer/key/text/wheel events, `tapWidget`, element/bounds/focus
  queries, `resize`, `expectGolden`; golden helper now compiled into library.
- `dovetail.app`: on-demand `App` event loop over any `Platform` + `Renderer`,
  `runApp`, experimental `RendererRegistry` (Cairo default); `Renderer`
  interface gains idempotent `close()`.
- Examples `examples/counter` and `examples/todo`; cookbook pages
  `docs/cookbook/testing.md` and `docs/cookbook/custom-widgets.md`.
- Widget gallery golden `tests/golden/widgets.png`; widget/runtime tests
  (`widget_tests.d`, 99.3% module coverage). Total coverage 93.0%.
- `dovetail` public exports now include theme, UI runtime, widgets, testing, and
  app; `dovetail.layout` node classes are no longer re-exported from `dovetail`
  (layout enums are re-exported via widgets).

- **Rendering and text:** `dovetail.text` (`FontFace`, `TextStyle`,
  `ShapedText`, `PlacedGlyph`, `shapedText`/`shapeText`, `GlyphBitmap`,
  `TextException`) with HarfBuzz shaping, FreeType rasterization, greedy line
  wrapping, and DejaVu Sans test font; display-list transforms (`Mat2D`,
  `pushTransform`/`popTransform`), linear-gradient paints, `drawImage`, and
  `drawText` shaped-glyph runs; `dovetail.render.cairo.CairoRenderer` with
  offscreen/on-screen modes (SDL3 texture presentation + vsync), glyph cache,
  padded image drawing, `savePng`, `RenderException`.
- Golden-image test pipeline (`expectGolden`, `tests/golden/*.png`,
  `scripts/update-goldens.sh`, 8/255 tolerance / 1% mismatch budget).
- `examples/render_demo` animated on-screen scene.
- Render microbenchmark: 2.81 ms/frame at 1280x720 physical @2x (see
  `docs/benchmarks.md`); total test coverage 95.2%.
- ImportC bindings for FreeType and HarfBuzz (`harfbuzz_shim.h`).

- **Platform layer:** `dovetail.platform` (`Platform`, `WindowSpec`,
  `PlatformEvent`/`PlatformEventKind`, `CursorShape`, `PlatformException`,
  `FrameScheduler`, `HeadlessPlatform`) and `dovetail.platform.sdl.SdlPlatform`
  (SDL3 window/event translation, HiDPI DPR metrics, clipboard, cursor cache,
  UTF-8 text input, focus, resize/DPR events).
- `examples/events` event-log demo (`--timeout-ms=N` smoke mode).
- SdlPlatform integration tests under SDL's dummy video driver; total coverage
  96.8%. See ADR 0004.

- **Layout engine:** `dovetail.layout` with the `LayoutNode` two-pass protocol,
  `SizedBox`, `Padding`, `Align` (nine alignments), `Row`/`Column` (`gap`,
  `MainAxisAlignment`, `CrossAxisAlignment`, `MainAxisSize`, `Expanded`),
  `Stack` (`StackFit.loose`/`expand`), `Scroll`, and the `TextMeasurer`
  interface with `TextBlock`.
- Layout microbenchmark (`bench/`): baseline ~582 nodes at 8.4 µs per
  measure+arrange pass in release LDC; see `docs/benchmarks.md`.

- **Headless core:** `dovetail.geometry` (`Vec2`, `Size`, `Insets`, `Rect`,
  `Constraints`), `dovetail.color` (`Color`, `Paint`), `dovetail.events` (pointer,
  wheel, key, text-input, and focus event types), `dovetail.reactive` (`Signal!T`,
  `Computed!T`, subscriptions, batching), `dovetail.render.displaylist`
  (`DisplayList` and command types), and `dovetail.render.renderer` (`Renderer`
  interface).
- Architecture test (`dovetail.internal.testing.architecture`) enforcing module
  layering and C-interop quarantine rules.
- `scripts/coverage.sh` coverage gate (currently 97.2% line coverage across
  core modules, minimum 90%).

- **Foundation:** repository scaffold, MIT license (© 2026 Liam Pegus),
  README, architecture and roadmap documents, ADRs, contribution/community/
  security policies, and third-party license notes.
- ImportC interop modules for SDL3 and Cairo (`dovetail.internal.c.sdl`,
  `dovetail.internal.c.cairo`) on macOS arm64.
- `examples/hello`: SDL3 window presenting an animated Cairo-rendered frame,
  with `--frames=N` for bounded smoke runs.
- Quality gates: `scripts/format.sh`, `scripts/check.sh`,
  `dfmt`/`dscanner` enforcement, and a GitHub Actions CI workflow.
- `docs/ai-rules.md` and `AGENTS.md` guardrails for AI-assisted development.

### Fixed

- Content is laid out and drawn while the user drags a window edge, instead of
  being stretched until the button is released. `Platform` implementations must
  add `setRedrawHandler`; ADR 0013.
- Maximizing and restoring by double-clicking the title bar or with
  `WindowControls` draws every step of the animation.
- Live resizing is smooth: frames no longer wait for the display, repeated
  events for one size are drawn once, and on macOS the wgpu backend shows each
  frame together with the new window size. Custom renderers can implement the
  optional `LiveResizeRenderer`.
- Spaces and other blank glyphs were rasterized again in every frame.
- `vsync: false` had no effect on the wgpu backend.
- Windows can no longer shrink until nothing fits: `WindowSpec.minWidth` and
  `minHeight` default to 320 × 240. Set them to 0 for no limit.
- Drawers leave room for the native window buttons in an `overlay` title bar.
- Hover and pressed tints were invisible or wrong in some themes.
- Dropdowns open on the current value; menus support the arrow keys.
- A text field keeps the caret at the end when its text is replaced.
- The showcase animation resumes in the direction it was going.
- Assigning `UiRuntime.theme` now rebuilds all components and requests a frame;
  before, nothing changed until something else triggered a rebuild.
- Switching theme in the showcase no longer loses the system font and bold
  headings.
- The close button of `WindowControls` uses `onError` on its error background.
- A listener that throws inside `batch` no longer stops other signals from
  being delivered, then or in later batches.
- A component whose `build` throws is retried on the next pump instead of
  never updating again; subtrees that fail while mounting are released.
- State changed during layout or paint now requests another frame.
- Text and keys no longer reach a focused widget behind a modal overlay.
- Escape no longer passes through a modal with `dismissOnEscape = false` to
  dismiss the overlay below it.
- Pressing a second mouse button no longer interrupts a drag.
- Switching to another window and back restores the focused widget
  (`UiRuntime.dispatchWindowFocus`); losing the window cancels a drag.
- Closing the window runs `onCloseRequest` once instead of twice.
- Finished scroll, page and toast animations are released.
- Obscured `TextField`s no longer expose their text through copy, cut or the
  accessibility tree.
- `TextField` replaces pasted line breaks with spaces.
- `templates/basic-app` compiles again.
- Debug overlay moved to the bottom-left so it no longer covers the header.
- Text fields no longer reset the caret/selection when focus returns from an
  overlay menu; `SpinBox` mirrors its value for multiple key events per frame.
- Popup/dropdown menu items now share one uniform width, and `DropdownButton`
  sizes itself from the widest option/placeholder so selecting a different
  label does not resize the control.
- Wheel events now bubble through nested scrollables correctly: `ScrollView`
  and `ListView` return false when the delta is off-axis or the clamped offset
  does not change, and `PageView` returns false at page boundaries, so an
  outer scroll view resumes scrolling once an inner one reaches its end (or
  when scrolling vertically over a horizontal strip).
- `PageView` no longer switches pages on wheel input: mouse/trackpad scroll
  (including diagonal deltas) stays with surrounding scroll views; pages
  change via `TabBar`, drag threshold, or keyboard.
- Scroll latching: `UiRuntime` keeps wheel events routed to the scrollable
  that started an active gesture for `wheelLockDuration` (0.35s) so moving
  the cursor over a nested or neighboring scroll view no longer steals the
  scroll mid-gesture; pointer down or expiry releases the latch.
- SDL wheel events now convert scroll units (one per mouse notch, fractional
  for trackpads) to logical pixels (`48` px per unit) in `SdlPlatform`.
  Previously deltas passed through as raw units, making `ScrollView` move only
  about one pixel per wheel notch.
- Cairo `drawImage` now honors `srcRect` origin (pattern matrix translated by
  `src.x/src.y`); `shapes.png` golden regenerated.
- GPU SDF edge coverage uses the half-pixel linear formula so pixel-aligned
  fills/strokes are opaque at borders instead of alpha ~215/255.
- Checkbox check mark orientation (was drawn as a chevron; now a proper check).
- `ScrollView` without an explicit `ScrollController` started with a NaN
  internal offset (uninitialized D `double`), placing scroll content at
  `y = NaN` so Todo rows never painted. The internal offset now defaults to 0
  and a headless regression test covers controller-less scrolling.
- Todo row interactions: callbacks were created inside a `foreach` body and
  all captured the same loop index (D closure semantics), so only the last
  row's checkbox/Delete behaved correctly. Rows are now built in a
  `buildRow(index, item, colors)` helper; a multi-row checkbox regression test
  was added and the pitfall is documented in the cookbook/ai-rules/AGENTS.
- HiDPI text sharpness: Cairo text glyphs are now rasterized at physical
  pixel size (logical size * DPR), blitted with an inverse-DPR scale and
  physical-pixel-grid snapping instead of stretching logical-size glyph
  bitmaps by the frame's DPR transform. `text_hidpi.png` golden updated.
- `render_demo` alignment: chip row now spans the same content width as the
  progress bar, dots and labels share the chip midline, labels fit inside
  their chips, the scene centers on resize, and `--screenshot=FILE.png`
  renders an offscreen 2x frame.

[Unreleased]: https://github.com/SRXYT/dovetail/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/SRXYT/dovetail/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/SRXYT/dovetail/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/SRXYT/dovetail/releases/tag/v0.1.0
