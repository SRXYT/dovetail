# Cookbook: testing widgets with `dovetail.testing`

`dovetail.testing.WidgetTester` hosts a widget tree in an offscreen `UiRuntime`
with the Cairo reference renderer. Tests stay headless (no window, no display
server), drive the UI with synthetic pointer/key/text/wheel events, inspect
reconciled elements and bounds, and compare frames with golden PNGs.

This page's patterns are exercised by
`src/dovetail/internal/testing/widget_tests.d` in the repository test suite.

## 1. Create a component

Components read reactive state (`Signal`, `Computed`) in `build`; the runtime
tracks those reads and rebuilds only the components that observed a change.

```d
import dovetail;
import std.conv : to;

final class CounterState
{
    Signal!int count;

    this()
    {
        // Initialize reference fields (signals, controllers) in the
        // constructor. D class field initializers like
        // `Signal!int count = new Signal!int(0)` live in the class's shared
        // .init template and would be shared by all instances.
        count = new Signal!int(0);
    }
}

final class CounterApp : Component
{
    override Widget build(BuildContext context)
    {
        // Created once, then kept across rebuilds.
        auto count = context.state(() => new CounterState()).count;
        return new Align(new Container(
            new Column([
                new Label("Count: " ~ count.value.to!string, TextRole.heading),
                new Button("+", () { count.value++; }, ButtonStyle.primary, "inc"),
            ], 12, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min),
            Insets.all(24), context.theme.colors.surface, context.theme.colors.outline, 1, 16),
            Alignment.center);
    }
}
```

## 2. Write a headless test

`WidgetTester` is a struct with a destructor: construct it on the stack and
let it go out of scope (or call `close()`).

```d
import dovetail;
import dovetail.testing : WidgetTester;
import std.file : exists;

void testCounter()
{
    const string fontPath = "tests/fonts/DejaVuSans.ttf";
    assert(exists(fontPath));
    auto font = FontFace.load(fontPath);

    // Args: theme, logical viewport size, devicePixelRatio (default 1.0).
    auto tester = WidgetTester(Theme.dark(font), Size(420, 320));

    // Mount the root and pump one frame.
    tester.pumpWidget(new CounterApp());

    // Find widgets with predicates and tap their centers.
    tester.tapWidget((Widget w) =>
        cast(Button) w !is null && (cast(Button) w).label == "+");
    tester.pump(); // flush dirty components, relayout, repaint, re-render

    // Query widgets and their arranged logical bounds.
    auto labels = tester.findAll((Widget w) => cast(Label) w !is null);
    auto buttonBounds = tester.boundsOf((Widget w) =>
        cast(Button) w !is null && (cast(Button) w).key == "inc");

    // Focus and keyboard input.
    tester.pressKey(Key.tab);          // focuses the first focusable widget
    tester.pump();
    assert(cast(Button) tester.focusedWidget() !is null);
    tester.pressKey(Key.enter);        // activates the focused button
    tester.pump();
}
```

### Event helpers

| Helper | Sends |
| --- | --- |
| `pointerDown(Vec2)`, `pointerMove(Vec2, delta)`, `pointerUp(Vec2)`, `tap(Vec2)` | Synthetic pointer events in logical pixels (left button) |
| `tapWidget(predicate)` | Taps the center of the first matching widget's bounds |
| `wheel(Vec2 position, Vec2 delta)` | Wheel event (bubbles up to `ScrollView`) |
| `keyDown`, `keyUp`, `pressKey(Key, Modifiers)` | Keyboard events; Tab / Shift+Tab traverses focus |
| `typeText(string)` | Committed UTF-8 text input to the focused widget |
| `pump()`, `pumpWidget(Widget)`, `resize(Size)` | Flush rebuilds/layout/paint/render, remount root, change viewport |

Tests run with reduced motion, so every transition is finished after one
`pump()`. Set `tester.runtime.reducedMotion = false` and call `pump(seconds)` to
test an animation.

### Queries

- `findElement(predicate)` — first element (pre-order) whose `widget` matches.
- `requireElement(predicate)` — same, throws `UiException` if absent.
- `findAll(predicate)` — all matching elements.
- `boundsOf(predicate)` — arranged `Rect` in logical pixels.
- `focusedWidget()` — currently focused widget or null.
- `runtime`, `root`, `theme`, `viewportSize`, `framePixels()`,
  `framePixelSize()` — lower-level inspection.

## 3. Testing controlled inputs

`TextField` and `Checkbox` are controlled: their callbacks report the
proposed new value and the parent state must update and rebuild.

```d
final class NameForm : Component
{
    private Signal!string name;
    this() { name = new Signal!string(""); }

    override Widget build(BuildContext context)
    {
        return new Align(new Column([
            new TextField(name.value, "Your name",
                (string value) { name.value = value; }, "name"),
            new Label("Hello, " ~ name.value),
        ], 8, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
    }
}

// In the test:
auto tester = WidgetTester(Theme.dark(font), Size(360, 200));
tester.pumpWidget(new NameForm());
tester.pressKey(Key.tab);        // focus the field
tester.typeText("Ada");          // calls onChanged("Ada") -> signal -> rebuild
tester.pump();
assert(tester.findElement((Widget w) =>
    cast(Label) w !is null && (cast(Label) w).text == "Hello, Ada") !is null);
// Backspace, Delete, Left/Right, Home/End edit by UTF-8 codepoint.
tester.pressKey(Key.backspace);
tester.pump();
```

## 4. Golden-image assertions

After `pump()`, `tester.expectGolden("name")` compares the rendered frame
with `tests/golden/name.png` (8/255 per-channel tolerance, 1% pixel budget):

```d
auto tester = WidgetTester(Theme.dark(font), Size(420, 400));
tester.pumpWidget(buildGallery(Theme.dark(font)));
tester.expectGolden("widgets");
```

To intentionally change a golden, regenerate and inspect the PNGs, then
commit them with the code change:

```sh
./scripts/update-goldens.sh
```

The suite renders `tests/golden/widgets.png` covering the built-in widgets
and the custom `Swatch` widget.

## 5. What the framework tests cover

`src/dovetail/internal/testing/widget_tests.d` tests every shipped widget and the
runtime headlessly:

- layout widgets (`Row`, `Column`, `Padding`, `Align`, `Expanded`, `Stack`,
  `SizedBox`, `Container`) and their exact bounds;
- `Label`, `Button` (click, disabled, Enter/Space, Tab/Shift+Tab focus),
  `Checkbox` (pointer + Space), `TextField` (focus, typing, cursor movement,
  Backspace/Delete, Unicode, blur), `ProgressBar` (clamped fill, pixels),
  `Divider`, `ScrollView` (vertical/horizontal wheel + clamping);
- `CustomWidget` measure/arrange/paint hooks;
- component dirty-subtree rebuilds (including `Computed!T` dependencies),
  keyed reconciliation preserving element identity and focus;
- `WidgetTester` API edges (pump before `pumpWidget`, resize, re-mount,
  closed tester).
