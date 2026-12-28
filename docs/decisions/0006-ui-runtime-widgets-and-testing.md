# ADR 0006 — UI runtime, widgets, custom-widget protocol, and testing toolkit (M5)

- Status: Accepted
- Date: 2026-12-24

## Context

M5 turns the M1–M4 primitives (reactive signals, layout engine, platform,
Cairo renderer, shaped text, golden tests) into a declarative application
framework: components with reactive state, reconciliation, focus, theming,
built-in widgets, a headless testing toolkit for applications, and public
extension points for custom widgets/renderers.

## Decision

### Declarative widget + element runtime (`dovetail.ui`)

- **Widget descriptions:** `Widget` (`key`) is an immutable-by-convention
  description. `Component` subclasses implement `Widget build(BuildContext)`
  and own persistent state in reference fields initialized in constructors.
  Built-in widgets (`dovetail.widgets`) are descriptions too.
- **Elements:** persistent `Element` objects pair with widgets. Reconciliation
  matches by runtime type (`typeid`) and `key`; empty-key siblings match
  positionally with same-type fallback; multi-child reconciliation (`reconcileChildren`)
  matches keyed, then same-index unkeyed, then same-type unkeyed, and unmounts
  leftovers.
- **Reactive rebuilds:** `reactive.d` exposes a package-scoped `trackReads`
  helper around the existing observer mechanism. `ComponentElement` implements
  `ReactiveObserver`, discovers `Signal`/`Computed` reads during `build`, and
  detaches/attaches dependencies per build. A changed source marks only the
  observing component dirty; `UiRuntime.pump()` flushes dirty components in
  batches (100-pass loop guard) before layout/paint. Dirty subtree rebuilds
  are component-scoped while layout/paint are rebuilt fresh each pump for
  simplicity (measured layout cost is microseconds; revisit if needed).
- **Fresh layout/paint per pump:** every render element creates fresh
  `dovetail.layout` nodes in `buildLayout()`; containers wrap child layout nodes
  (`Column`→`layout.Column`, etc.), and `UiRuntime.pump()` measures/arranges
  the root under loose viewport constraints, painting the theme background
  first. Elements read their arranged `bounds` for painting/hit testing.
- **Element kinds:** `RenderElement` (owns a layout node), transparent
  `ComponentElement`, `CustomWidgetElement`; built-ins in `widgets.d` use
  private helpers (`MultiChildElement`, `SingleChildElement`) to reconcile
  children. `Element` carries optional pointer/key/text/wheel/focus hooks so
  event routing needs no separate handler graph.

### Events and focus

- `UiRuntime.dispatchPointer`: on pointer down, hit test top-most deepest
  element (reverse paint order, clipped by `ScrollView`), focus the nearest
  focusable ancestor (or clear focus when none), then bubble `onPointerDown`
  upward until one element returns true and captures the pointer. Move/up/
  cancel go to the captured element only. Buttons/checkboxes use this for
  press/capture/click semantics.
- `dispatchWheel`: bubbles from hit target upward until consumed
  (`ScrollView` scrolls along its axis and clamps to content extent).
- Keyboard: `Tab`/`Shift+Tab` always traverses focus via `FocusTree`
  (pre-order focusable collection, wrapping); other keys go to the focused
  element. `TextField` handles printable input via `TextInputEvent` and
  Backspace/Delete/Left/Right/Home/End by UTF-8 codepoint boundaries;
  `Button` activates on Enter/Space; `Checkbox` toggles on Space.
- `FocusTree` tracks the focused element, calls `onFocusChanged`, clears
  focus when a focused element unmounts, and marks pump needed.
- Window focus loss clears UI focus (`App`).

### Theme and built-in widgets (`dovetail.theme`, `dovetail.widgets`)

- `ColorScheme` (`dark`/`light`) with semantic tokens (`background`,
  `surface`, `surfaceVariant`, `primary`, `onPrimary`, `onSurface`,
  `onSurfaceVariant`, `outline`, `error`, `onError`), `TextRole` (title,
  heading, body, label, caption), font sizes, spacing/radius/control height
  tokens. `Theme.textStyle(role)` builds a `TextStyle`.
- Built-ins:
  - Layout: `Row`, `Column` (`gap`, main/cross alignment, main axis size),
    `Padding`, `Align`, `Expanded`, `SizedBox`, `Stack`, `Container`
    (background/border/radius/padding), `ScrollView` (`ScrollController`,
    wheel scrolling, clip), `Divider`.
  - Content/controls: `Label`, `Button` (primary/secondary/disabled, focus
    ring, pointer + Enter/Space), `Checkbox` (controlled, pointer + Space),
    `TextField` (controlled single-line editing, placeholder, caret, focus
    border, clipping), `ProgressBar` (clamped 0–1, track + fill).
- `dovetail` package re-exports widgets, theme, UI, testing, app and the layout
  *enums* via widgets, but not the layout node classes (they collide by name
  with widget descriptions; layout nodes remain in `dovetail.layout` for advanced
  layout work).
- Shared D pitfall documented in `docs/ai-rules.md` and the cookbook: class
  reference field initializers live in the class `.init` template and are
  shared across instances, so components initialize `Signal`, `Computed`, and
  controller fields in constructors.

### Public extension API

- `CustomWidget` has `measure(constraints, theme)`, optional
  `arrange(bounds, theme)`, and `paint(ref DisplayList, bounds, theme)`. It is
  a layout leaf; interactions/composition are done by `Component`s wrapping
  built-ins. This is the stable public custom-paint protocol.
- Renderer backends implement `Renderer` (now includes idempotent `close()`).
  `dovetail.app.App` accepts any `Platform` + `Renderer`; `runApp` selects named
  backends via `dovetail.app.RendererRegistry` (experimental API; `"cairo"` is
  registered by default). Custom backends remain subject to golden-compatibility
  expectations when replacing Cairo.

### Application host (`dovetail.app`)

`App` owns a `UiRuntime` and runs an on-demand loop: drain platform events
(quit, resized, pointer, wheel, key, text input, focus loss) → if
`runtime.needsPump`, pump and present one frame; otherwise wait up to 16 ms
for events. `runApp(root, theme, window, rendererName, vsync)` opens an
`SdlPlatform`, creates the backend, runs, and closes in reverse order.

### Testing toolkit (`dovetail.testing`)

- `WidgetTester` (struct with destructor, `@disable this(this)`) hosts a
  `UiRuntime` + offscreen `CairoRenderer`. Construction takes theme, logical
  viewport, DPR; `pumpWidget(root)` mounts/pumps; `pump()` flushes dirty
  components, relayouts, repaints, and renders a frame to the offscreen
  buffer.
- Synthetic input helpers: `pointerDown/Move/Up`, `tap`, `tapWidget(predicate)`,
  `wheel`, `keyDown/keyUp/pressKey`, `typeText`; queries:
  `findElement/requireElement/findAll`, `boundsOf`, `focusedWidget`,
  `runtime`, `root`, `theme`, `framePixels`, `framePixelSize`; `resize`.
- `tester.expectGolden(name)` uses the same golden helper as framework tests
  (8/255 per-channel tolerance, 1% mismatch budget, `DOVETAIL_UPDATE_GOLDENS`
  update flow). To support the public toolkit, `dovetail.internal.testing.golden`
  is compiled into the library (no longer unittest-only) and `dovetail.testing`
  is allowed to import it; `render_tests.d` remains unittest-only.
- Widget gallery golden `tests/golden/widgets.png` covers built-ins and the
  custom `Swatch`.

### Examples and cookbook

- `examples/counter` — declarative counter card with primary/secondary
  buttons, focus/keyboard, theme.
- `examples/todo` — controlled `TextField` + Add, keyed todo rows with
  `Checkbox` and Delete buttons, `ScrollView` list, summary and empty state.
  Rows are built through a `buildRow(index, item, colors)` helper because D
  closures created directly in `foreach` bodies share one captured variable
  (a common pitfall that would make every row act on the last index).
- `docs/cookbook/testing.md` and `docs/cookbook/custom-widgets.md` document
  the toolkit and extension protocol with snippets mirroring the tested code.

## Consequences

- Declarative state-to-UI flow works with fine-grained component rebuilds and
  no manual listeners; controlled inputs follow one-way data flow.
- Full-tree relayout/paint per pump is simple and fast for M5-sized trees;
  incremental layout/paint can be added later without changing the widget
  API.
- `ScrollView` supports wheel scrolling only in M5 (no drag scroll, no
  virtualisation); `TextField` is single-line without selection/clipboard
  shortcuts; hover states and animations are not yet modeled. These are
  candidates for M6/polish.
- `RendererRegistry` is explicitly experimental; `App` dependency injection
  of `Platform`/`Renderer` remains the stable path for custom hosts.
- `dovetail` no longer re-exports `dovetail.layout` node classes directly to avoid
  name collisions with widget descriptions; breaking only before 1.0.
