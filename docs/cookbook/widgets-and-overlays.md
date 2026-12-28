# Cookbook: extended widgets, overlays, lists, and pickers

All patterns below are exercised by `src/dovetail/internal/testing/advanced_tests.d`
and the rebuilt `examples/showcase`.

## Form controls

- `Slider(value, min, max, step, onChanged, key)` — controlled; pointer drag,
  arrows (step), PageUp/PageDown (5× step), Home/End; pass `onChanged = null`
  to disable.
- `Switch(label, value, onChanged, key)` — click/Space/Enter toggles.
- `Radio!T(value, groupValue, onChanged, label, key)` and
  `RadioGroup!T(options, value, labelFor, onChanged, axis, spacing, key)` —
  controlled single selection.
- `Chip(label, selected, onTap, key)`, `Badge(label, bg, fg, key)`,
  `Avatar(initials, diameter, bg, fg, key)`, `Card(child, padding, radius, bg,
  border, key)`.
- `Button`: styles `primary`, `secondary`, `ghost` and `danger`; set `size`
  (`ButtonSize`), `icon` and `loading`. A loading button ignores clicks. An
  icon without a label makes a square button.
- `Checkbox.indeterminate` shows a dash for a partly selected group.
  `Slider.formatValue` sets the text of the bubble shown while dragging.
- `Checkbox` supports `helperText`, `errorText`, and `validator(bool)` in
  addition to `onChanged`. `TextField`/`TextArea` support `helperText`,
  `errorText`, `validator(string)` and `formatter(string)`.

```d
auto field = new TextField(name.value, "Email", (string v) { name.value = v; }, "email");
field.label = "Work email";                        // above the field
field.icon = IconName.mail;
field.clearable = true;                            // x button
field.helperText = "We never share it";
field.validator = (string v) => validateEmail(v); // returns "" when valid
field.formatter = (string v) => v.strip;          // transform proposed edits
```

`FormController` groups validators for a submit button; register closures
against component signals, then call `validate()`/`errorFor`/`errors()`:

```d
auto form = new FormController();
form.register("email", () => validateEmail(email.value));
if (!form.validate())
    message.value = form.errors()[0];
```

Wrap content in `new Form(child, form)` if desired; `Form` is a transparent
structural wrapper.

## Text editing

`TextField` supports click-to-position, drag selection, double-click word
selection, triple-click select-all, Shift+arrows/Home/End, and
Cmd/Ctrl+A/C/X/V clipboard shortcuts. `obscure = true` renders asterisks while
editing the real text (`revealable = true` adds a show button); `readOnly = true` allows selection/copy but blocks
edits/paste; `onSubmitted` fires on Enter. `TextArea` adds multiline editing
(Enter inserts `\n`), internal vertical scrolling that keeps the caret visible,
line movement (`Up`/`Down`, line `Home`/`End`), and the same selection/
clipboard/caption hooks. Clipboard actions use the runtime backend
(`UiRuntime.setClipboardBackend` in `App`; tests can use the in-memory
fallback or set explicit callbacks).

## Images

Decode bytes with `loadImage`/`decodeImage` (`dovetail.image`), then display with
`ImageView` inside the widget tree:

```d
auto logo = loadImage("assets/logo.png");
auto view = new ImageView(logo, ImageFit.contain, 0, 0, "logo");
// Wrap in SizedBox for a fixed box: new SizedBox(view, 200, 120)
```

`ImageFit` supports `contain`, `cover`, `fill`, `none`, and `scaleDown`.
`ImageView` uploads through `runtime.renderer.addImage` lazily and reuses the
handle while the RGBA slice identity/length matches (`App` and `WidgetTester`
install the renderer).

## Virtualized lists and tables

`ListView` only mounts visible rows (+1 overscan row) for fixed `itemExtent`:

```d
auto controller = new ScrollController();
auto list = new ListView(1_000, (int i) =>
        new Label("Row " ~ i.to!string), 32, Axis.vertical, controller, 2, "list");
// Pair with a Scrollbar bound to the same controller:
auto bar = new Scrollbar(controller, Axis.vertical, 10, 24, "bar");
```

Put the pair in a bounded-height container (for example a `SizedBox` wrapper or
`Expanded` inside a `Column`). `GridView(itemCount, itemBuilder, columns,
cellHeight, columnGap, rowGap, controller)` builds virtualized rows through
`ListView`. `Table(headers, rowCount, cellBuilder, columnFlex, rowHeight,
headerHeight, cellGap, controller)` combines a fixed header with a virtualized
body; give the table a bounded height.

A table asks for a sort order; the application sorts its own rows:

```d
table.numericColumns = [false, false, true]; // aligned right
table.sortColumn = sortColumn.value;
table.sortAscending = ascending.value;
table.onSort = (int column, bool up) { sortRows(column, up); };
```

`ScrollController` adds `jumpTo(target)`, `stopAnimation()`, and
`animateTo(target, runtime, durationSeconds, easing)`; the latter registers an
`AnimationController` so `App` and `WidgetTester.pump(elapsedSeconds)` drive
it. `Scrollbar` supports track-click jumping and thumb dragging. `ScrollView`
is focusable and handles PageUp/PageDown/Up/Down/Home/End.

## Overlays

`UiRuntime.showOverlay(content, OverlaySpec)` creates a managed overlay and
returns an `OverlayHandle` (`update`, `close`, `isOpen`, `bounds`).
`OverlaySpec` fields: `modal`, `dismissOnBarrier`, `dismissOnEscape`,
`dimBarrier`, `placement` (`center`, corners/edges, `leftFullHeight`,
`rightFullHeight`, `atAnchor`, `belowAnchor`, `aboveAnchor`), `anchor`,
`offsetX/offsetY`, `margin`, `motion`, `stacked`, `passthrough`, `focusFirst`,
and `onDismiss`.

Declarative wrappers (add them to the widget tree conditionally):

```d
if (showDialog)
    tree ~= new AlertDialog("Title", "Message", [
        new Button("Cancel", () { showDialog = false; }),
        new Button("OK", () { showDialog = false; }, ButtonStyle.primary),
    ], () { showDialog = false; }); // onDismiss (barrier/Escape)

if (drawerOpen)
    tree ~= new Drawer(drawerContent, true, () { drawerOpen = false; }, 280);
if (toastVisible)
    tree ~= new Toast("Saved", 2.0, () { toastVisible = false; });
```

- Modal overlays dim the background, block underlying pointer input, trap
  Tab/Shift+Tab within the overlay, dismiss on Escape/barrier according to
  spec, and restore the previous focus on close.
- `Tooltip(child, message, gap)` shows a passthrough tip on hover; the pointer
  still interacts with the wrapped child.
- `DropdownButton(options, value, onChanged, placeholder)` opens an anchored
  popup; `PopupMenu.show(runtime, position, items, onDismiss)` and
  `showAt(runtime, anchor, items, placement, onDismiss)` open menus
  imperatively. Menus take the arrow keys, Home, End, Enter and Escape:

  ```d
  [
      PopupMenuItem("Copy", () { copy(); }, true, "Cmd+C", IconName.copy),
      PopupMenuItem.separator(),
      PopupMenuItem("Wrap lines", () { toggle(); }, true, "", IconName.none, wrap),
  ]
  ```

  The shortcut is only shown; register it with a `Shortcut` widget.
- `SearchBox(value, suggestions, onChanged, onSubmitted)` filters suggestions
  while typing.
- `ContextMenuRegion(child, items)` opens a popup on secondary click.
- `Toast` with `durationSeconds > 0` auto-dismisses on the runtime animation
  clock (`pump(elapsedSeconds)` in tests). Set `kind` for an icon,
  `actionLabel`/`onAction` for a button and `bottomInset` to clear a footer;
  several toasts stack.

## Loading and empty states

`Spinner(size)`, `ProgressBar` with `indeterminate = true` and
`Skeleton(width, height)` stand in while content loads.
`EmptyState(icon, title, message, action)` explains a list without items.

## Tabs, pages, split panes

```d
new TabBar(["One", "Two", "Three"], tab.value, (int i) { tab.value = page.value = i; });
new SizedBox(new PageView([
    new Label("Page 1"), new Label("Page 2"), new Label("Page 3"),
], page.value, Axis.horizontal, (int i) { page.value = tab.value = i; }), 0, 140);
```

`TabStyle.segmented` draws the bar as a compact switch between views.

`PageView` only hit-tests the current page and changes via drag threshold or
arrow/PageUp/PageDown/Home/End when focused. It intentionally ignores wheel
events so mouse/trackpad scrolling never switches tabs and instead scrolls
surrounding scroll views.
`SplitPane(first, second, axis, split, minFirst, minSecond, handleThickness,
onSplitChanged)` supports draggable handles (resize cursor), keyboard arrows
(3% steps), Home/End, and keeps the ratio internally if no callback is given.

## Layout helpers

- `Wrap(children, spacing, runSpacing)` — flow layout wrapping at available width.
- `Grid(children, columns, columnGap, rowGap)` — uniform-column grid; equal
  cells when width is bounded, natural columns otherwise.
- `SizedBox(child, width, height, key)` — wrapper form; positive dimensions
  constrain that axis, 0 leaves it unconstrained. `SizedBox(w, h)` without a
  child remains a spacer leaf.
- `ConstrainedBox(child, minW, maxW, minH, maxH)` — extra bounds.
- `AspectRatio(child, ratio)` — fits the largest ratio box inside constraints.
- `Spacer(flex)` — flexible empty space in a Row/Column.

## Pickers

`DatePicker(CalendarDate(2026, 12, 24), onChanged)` renders a month calendar;
click prev/next or days, or use arrows (±1 day, ±7 days) and PageUp/PageDown
(change viewed month). `TimePicker(TimeValue(23, 59), onChanged)` renders
24-hour hour/minute steppers adjustable by clicks or Up/Down/Left/Right. Date
math helpers `daysInMonth`, `weekdayOf`, and `addDays` are public.

## Pitfalls

- **D numeric defaults are NaN**: initialize floating locals/fields explicitly
  (`double x = 0;`) — otherwise layout positions become NaN.
- **Loop closures capture by reference**: build per-item widgets in helper
  methods with parameters (see `tagChip`, `buildPage`, `buildRow` in the
  showcase) rather than creating callbacks inside `foreach`.
- **Class reference fields share `.init`**: create `Signal`s, controllers, and
  mutable objects in constructors, not field initializers.
- **Virtual lists need a bounded viewport**: place `ListView`/`GridView`/
  `Table` inside `Expanded` or a `SizedBox` wrapper; fixed `itemExtent` is
  required for virtualization.
- **Overlay lifecycle**: declarative `Dialog`/`Drawer`/`Toast` widgets close
  when removed from the tree; use `onDismiss`/`onClose` callbacks to update
  state to remove them.

## Custom title bars

Choose who draws the title bar when opening the window, then put a `TitleBar`
at the top-left of the tree:

```d
WindowSpec window;
window.titleBar = TitleBarStyle.overlay;

// In build():
new Column([
    new TitleBar(new Row([
        new Expanded(new Label("My app")),
        new Button("Share", () { share(); }),
        new WindowControls(),
    ])),
    new Expanded(content),
], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max)
```

| Style     | Native buttons | Use it for                                   |
| --------- | -------------- | -------------------------------------------- |
| `system`  | yes            | a standard window (default)                  |
| `overlay` | yes            | app content in the title bar, native buttons |
| `none`    | no             | a borderless window that draws everything    |

- Dragging the bar's background moves the window; double-clicking it maximizes
  or restores a resizable window. Buttons and fields in the bar keep working.
- `TitleBar` leaves room for the native buttons, except in fullscreen where
  macOS hides them. `WindowControls` is empty unless the style is `none`, so
  one tree works for every style.
- Native buttons keep their position near the top-left corner; they are not
  centered in a bar taller than the native height (`height: 0` matches it).
- A custom element can act as a drag area by overriding
  `Element.isWindowDragArea`.
