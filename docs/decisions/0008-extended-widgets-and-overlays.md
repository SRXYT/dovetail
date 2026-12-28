# ADR 0008 — Extended widgets, overlays, text editing, lists, and pickers

- Status: Accepted
- Date: 2026-12-24

## Context

After M6 the framework had the core declarative runtime, widgets, Cairo/wgpu
renderers, animations, image decoding, and a debug overlay, but real apps
still lacked many everyday controls and views: sliders/switches/radios, rich
text editing, images in the widget tree, virtualized lists/tables, overlays
(dialogs, drawers, menus, tooltips, toasts), tabs/pages, resizable panes,
responsive layout helpers, validation, and date/time pickers. The widget
showcase was also mostly a static tour.

## Decision

### New public modules

- `dovetail.controls`: `Slider`, `Switch`, `Radio!T`/`RadioGroup!T`, `Chip`,
  `Badge`, `Avatar`, `Card`, `ImageView`/`ImageFit`, `Scrollbar`,
  virtualization primitives `ListView`/`GridView`, `Table`, `SplitPane`,
  `TabBar`, `PageView`, `FormController` with validation helpers, `Form`, and
  `TextArea`.
- `dovetail.overlays`: `Dialog`, `AlertDialog`, `Drawer`, `Tooltip`, `Toast`,
  `PopupMenu`/`PopupMenuItem`, `DropdownButton`, and `ContextMenuRegion`.
- `dovetail.pickers`: `CalendarDate`, `TimeValue`, date helpers (`daysInMonth`,
  `weekdayOf`, `addDays`), `DatePicker`, and `TimePicker`.
- Layering rules were added to `architecture.d`; `dovetail` re-exports the three
  modules. Existing modules were extended in place:
  - `dovetail.layout`: `Wrap`, `Grid`, `ConstrainedBox`, `AspectRatio`; `SizedBox`
    now optionally wraps a child (positive width/height constrain it, 0 leaves
    that axis unconstrained) while remaining an empty spacer when childless;
    `Scroll` exposes measured `viewportExtent`/`contentExtent`/`maxOffset`.
  - `dovetail.widgets`: `Spacer`, `Wrap`/`Grid`/`ConstrainedBox`/`AspectRatio`
    widgets, enhanced `TextField`, `Checkbox` helper/error captions,
    `ScrollController.animateTo`/`jumpTo`/`stopAnimation`, keyboard scrolling
    in `ScrollView`, and hover/cursor support on existing controls.
  - `dovetail.events`: letter keys `a`–`z` are reported for keyboard shortcuts
    while committed printable text still arrives through text input.
  - `dovetail.render.renderer`: `addImage` is now part of the `Renderer` interface.

### Runtime additions (`dovetail.ui`)

- **Hover and cursor**: pointer moves hit-test the overlay/root tree, maintain
  a hover chain (`Element.hovered`/`onHoverChanged`), and compute
  `UiRuntime.cursorShape` through `Element.cursorAt`. `App` forwards cursor
  changes to `Platform.setCursor`; `WidgetTester` asserts runtime shape
  headlessly. Hover changes request a pump and buttons/checkboxes/switches/
  radios/sliders/chips/text fields/tabs/dropdowns/scrollbars/split panes
  implement shape and paint hooks.
- **Overlay layer**: `UiRuntime.showOverlay(Widget, OverlaySpec)` returns an
  `OverlayHandle` (`update`, `close`, `isOpen`, `bounds`);
  `OverlaySpec` controls modal/barrier dimming, barrier/Escape dismissal,
  placement (`center`, corners/edges, full-height side sheets, anchored
  above/below/at a rect), passthrough, initial focus, and `onDismiss`.
  Overlays participate in layout/paint after the root tree, pointer routing
  (topmost first, barrier consumption/dismissal), wheel bubbling, Escape
  handling, and focus traversal (modal overlays trap Tab/Shift+Tab within the
  overlay and restore focus on close). `openOverlays`/`topOverlay`/`overlayCount`
  expose state for tooling/tests; `dispose` unmounts all overlays.
- **Clipboard**: `setClipboardBackend(read, write)`, `clipboardText`, and
  `setClipboardText` with an in-memory fallback; `App` wires SDL clipboard.
- **Renderer access**: `UiRuntime.renderer` (package) is installed by `App`
  and `WidgetTester` so `ImageView` can upload pixels through `addImage`.

### Widget behaviors

- **Selection controls**: `Slider` supports pointer drag, snapping `step`,
  keyboard arrows/PageUp/PageDown/Home/End, and disabled state. `Switch`
  toggles by click/Space/Enter. `Radio!T`/`RadioGroup!T` are controlled and
  focusable. All report hand cursors and hover/focus visuals.
- **Text editing**: `TextField` now tracks an internal edit buffer (`_text`)
  for same-frame keyboard sequences, supports click-to-position (plus
  horizontal caret scrolling), drag selection, double-click word selection,
  triple-click select-all, shift+arrow/Home/End selection, Cmd/Ctrl+A/C/X/V
  clipboard shortcuts, Backspace/Delete on selections, `obscure` password mode,
  `readOnly`, `onSubmitted`, `formatter`, `validator`, `helperText`,
  `errorText`, and error/helper captions with error border. `TextArea` adds
  multiline editing with explicit newlines, internal vertical scrolling to
  keep the caret visible, line movement (`Up`/`Down`, line `Home`/`End`),
  selection/copy/cut/paste, click/double/triple click and drag selection,
  formatter/validator/helper/error captions, and `readOnly`. Text is shaped
  with the same theme body style as `TextField`.
- **Form validation**: `validateRequired`, `validateEmail`,
  `validateMinLength`; `FormController` stores/executes named validators and
  exposes `validate`, `isValid`, `errorFor`, `errors`, `unregister`; `Form` is
  a transparent structural wrapper associated with a controller.
- **Images**: `ImageView` measures the image (or explicit width/height),
  uploads via `Renderer.addImage` lazily, reuses the handle while the RGBA
  slice identity/length matches, and paints `contain`/`cover`/`fill`/
  `none`/`scaleDown` fits (cropping with rectangular clips where needed).
- **Virtualized lists**: `ListView` takes fixed `itemExtent`, `gap`,
  `itemCount`, and `itemBuilder`; during layout it computes the visible window
  (+1 overscan row), mounts/reconciles only those row elements by index,
  clips painting, supports vertical/horizontal axes, wheel/keyboard scrolling,
  and shares metrics/offset with `ScrollController`. `GridView` builds on
  `ListView` row groups for fixed-column grids. `Table` combines a fixed
  header row with a virtualized body and per-column flex factors. The
  documented trade-off is fixed row/grid extents for O(visible) mounting.
- **Scroll UX**: `ScrollController` adds `jumpTo`, `animateTo(target, runtime,
  duration, easing)` using an `AnimationController` registered with the
  runtime, `stopAnimation`, and layout metrics. `Scrollbar` is a draggable
  widget bound to a controller (vertical or horizontal, thumb sizing,
  click-to-jump, drag mapping, hover cursor). `ScrollView` is focusable and
  handles PageUp/PageDown/Up/Down/Home/End.
- **Overlay widgets**: `Dialog`/`AlertDialog` are declarative modal widgets
  (zero-layout elements that mount an overlay while present and close on
  unmount). `Drawer` opens a left full-height modal overlay. `Tooltip` shows a
  passthrough non-modal tip below its child on hover and updates content.
  `Toast` is a bottom-center overlay with optional `durationSeconds`
  auto-dismiss driven by the runtime animation clock. `PopupMenu.show`/
  `showAt` open a modal-but-undimmed menu with outside-click/Escape dismissal
  and disabled items. `DropdownButton` opens an anchored menu and restores
  focus after selection/cancel. `ContextMenuRegion` intercepts secondary
  clicks and opens a menu at the pointer.
- **Tabs/pages**: `TabBar` renders a keyboard-navigable tab strip with an
  underline; `PageView` clips side-by-side (or stacked) pages, only hit-tests
  the current page, and changes pages via horizontal drag threshold or
  arrow/PageUp/PageDown/Home/End keys. It deliberately does not handle wheel
  events, so mouse/trackpad scrolling (including diagonal trackpad deltas)
  stays with surrounding scroll views and never switches tabs.
- **Split/drawer**: `SplitPane` supports horizontal/vertical axes, min pane
  extents, draggable handle (pointer capture + resize cursor), and keyboard
  resizing. `Drawer` covers collapsible sidebar needs via overlay.
- **Chips/badges/avatars/cards**: `Chip` (optional click, selected state),
  `Badge` (pill or compact dot), `Avatar` (circular initials), `Card`
  (theme-surface container convenience).
- **Pickers**: `DatePicker` renders a month calendar (prev/next month,
  clickable days, keyboard day/week navigation and PageUp/PageDown month
  changes) and `TimePicker` renders 24-hour hour/minute steppers with click
  and arrow-key adjustment.
- **Layout**: `Wrap` flows children into lines using available width; `Grid`
  lays out uniform columns (bounded width equal cells, unbounded natural
  columns); `ConstrainedBox` applies extra min/max constraints; `AspectRatio`
  fits a ratio box; `Spacer` fills flex space; `SizedBox(child, w, h)` wraps.
- **Checkbox validation**: `Checkbox` gains `helperText`, `errorText`, and
  `validator(bool)`, rendered as a caption beneath the row like `TextField`.

### Numeric-initialization hazard

D initializes floating-point locals *and* numeric fields to NaN. During this
work, `Wrap`/`Grid` measurements produced NaN positions until x/y/cursor/
column/row accumulators were explicitly initialized to 0. All new floating
state and locals are explicitly initialized; tests cover Wrap/Grid positions
and `ListView`/`Scrollbar` offsets.

### Demo, tests, docs

- `examples/showcase` was rebuilt as a full dashboard demonstrating every
  widget above: overlay alert/drawer/toast/tooltip/context menu, dropdown,
  tab/page view, split pane, image preview (`tests/golden/shapes.png`),
  virtualized 1,000-row ListView + Scrollbar, 40-row Table, form-validated
  TextField/TextArea/password field, radios/switch/slider/chips, layout
  showcase, theme/debug toggles; works on `--backend=cairo|wgpu` and
  `--light`.
- `src/dovetail/internal/testing/advanced_tests.d` adds deterministic headless
  tests for every new widget/API (pointer/keyboard/clipboard/hover/overlay
  semantics, virtualization build counts, layout geometry, date/time math,
  validation), raising module coverage to ~88% controls / ~90% overlays /
  ~93% pickers while keeping total coverage above 90%.
- Cookbook `docs/cookbook/widgets-and-overlays.md` documents patterns and
  pitfalls; README/roadmap/architecture/AGENTS/ai-rules updated.

## Consequences

- The widget surface is substantially broader; most apps no longer need
  custom widgets for common forms, overlays, menus, lists, or tables.
- `ListView`/`GridView` use fixed main-axis extents for true virtualization;
  variable-height lists remain a future extension. `PageView` switches pages
  without a spring animation. Date/time pickers are inline widgets (no popup
  picker dialog yet).
- Overlays are owned by `UiRuntime` and survive root repaints; declarative
  `Dialog`/`Drawer`/`Toast` elements must be removed from the tree (or closed)
  by application state, as with any controlled component.
- Deep accessibility semantics and full IME composition remain post-M6
  follow-ups.
