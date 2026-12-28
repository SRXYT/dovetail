# Cookbook: custom widgets and custom renderer backends

Dovetail offers two extension levels:

1. **`CustomWidget`** — a leaf widget with direct `measure`, `arrange`, and
   `paint` hooks. Best for custom drawing (swatches, charts, gauges, canvas
   style leaves).
2. **`Component`** — compose built-in widgets and own reactive state. Best for
   reusable interactive controls, pages, and layouts.

Both are public protocol; this page's examples mirror code exercised by
`src/dovetail/internal/testing/widget_tests.d`.

## 1. `CustomWidget`: measure, arrange, paint

```d
import dovetail;

final class Swatch : CustomWidget
{
    Color color;
    Rect arranged;

    this(Color color, string key = "")
    {
        super(key);
        this.color = color;
    }

    // Layout hook: participate in the constraint protocol.
    override Size measure(Constraints constraints, Theme theme)
    {
        return constraints.constrain(Size(80, 30));
    }

    // Optional arrange hook: called after layout with the final logical rect.
    override void arrange(Rect bounds, Theme theme)
    {
        arranged = bounds;
    }

    // Paint hook: record display-list commands using bounds and theme tokens.
    override void paint(ref DisplayList list, Rect bounds, Theme theme)
    {
        list.fillRoundedRect(bounds, 8, Paint.solid(color));
        list.strokeRoundedRect(bounds, 8,
            Paint.solid(theme.colors.outline), 1);
    }
}
```

Use it like any other widget:

```d
auto root = new Align(new Padding(
    new Swatch(context.theme.colors.primary), Insets.all(10)), Alignment.center);
```

Rules and limits:

- `CustomWidget` is a **leaf** in layout: it cannot host child widgets. Compose
  children in a `Component` (or place built-in children around it).
- `measure` receives the parent's `Constraints` and should clamp its desired
  size with `constraints.constrain(...)` so tight parents behave correctly.
- `arrange` is optional; use it to cache inner geometry or report measurements.
- `paint` draws into the `DisplayList` with logical-pixel coordinates. Use
  `theme.colors` / `theme.radius` / typography tokens instead of hard-coded
  values so light/dark themes work automatically.
- Pointer/keyboard handlers are not part of `CustomWidget`; for interactive
  controls build a `Component` around `Button`, `TextField`, etc., or add a
  custom `Element` for advanced needs (internal runtime API).

### Display-list commands available to paint

`fillRect`, `strokeRect`, `fillRoundedRect`, `strokeRoundedRect`,
`pushClipRect`/`popClip`, `pushTransform(Mat2D)`/`popTransform`,
`pushOpacity`/`popOpacity`, `drawShadow`, `strokePath`, `drawImage`, and
`drawText(ShapedText, origin, paint)`. `drawIcon` from `dovetail.icons` adds a
vector icon, and `theme.shadow(Elevation.medium)` gives a matching shadow. Paints can be solid
colors or linear gradients (`Paint.linearGradient`). Text is shaped through
`dovetail.text.shapeText(theme.textStyle(TextRole.body), "text", maxWidth)`.

## 2. `Component`: compose and hold state

Prefer composition for anything interactive or reusable:

```d
final class BadgeState
{
    Signal!int clicks;

    this()
    {
        clicks = new Signal!int(0);
    }
}

final class Badge : Component
{
    override Widget build(BuildContext context)
    {
        auto clicks = context.state(() => new BadgeState()).clicks;
        const colors = context.theme.colors;
        return new Container(
            new Row([
                new Swatch(colors.primary),
                new Label("clicked " ~ clicks.value.to!string ~ "×"),
                new Button("Tap", () { clicks.value++; }, ButtonStyle.secondary),
            ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),
            Insets.all(12), colors.surface, colors.outline, 1, 12);
    }
}
```

Component rules:

- Read reactive state (`Signal`, `Computed`) during `build`; reads are tracked
  and changing only that state rebuilds only the components that observed it.
- Initialize reference fields (`Signal`, `ScrollController`, `Computed`) of
  state classes and components in the constructor, **not** in class field initializers. D stores field
  initializers in the class's shared `.init` template, so
  `private Signal!int count = new Signal!int(0);` would be shared between
  instances.
- Keep state in `context.state(() => new MyState())`. It returns the same
  object on every build, even when a parent rebuild replaces the component with
  `new Child()`. State kept in component fields only survives while the parent
  reuses the same instance, which is fine for the root component. State starts
  fresh when the type or `key` changes or the component unmounts, including a
  virtual-list row scrolled out of view (see
  [ADR 0010](../decisions/0010-persistent-component-state.md)).
- In lists, put stable `key`s on the top-level sibling widget so reconciliation
  matches elements by key instead of position, and **build each row in its own
  function call** so callbacks capture that call's parameters. D closures
  created inside a `foreach` body share one captured variable (all callbacks
  would see the last index):

  ```d
  private Widget buildRow(size_t index, TodoItem item, ColorScheme colors)
  {
      return new Container(
          new Row([
              new Checkbox("", item.done, (bool done) { setDone(index, done); }),
              new Expanded(new Label(item.text)),
              new Button("Delete", () { removeAt(index); }, ButtonStyle.secondary),
          ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
          Insets(12, 6, 12, 6), colors.surfaceVariant.withAlpha(0.55f),
          Color(0, 0, 0, 0), 0, 10,
          "todo-" ~ item.text);   // key on the top-level list item widget
  }

  // In build():
  Widget[] rows;
  foreach (i, item; items)
      rows ~= buildRow(i, item, context.theme.colors);
  ```

  Do not write `foreach (i, item; items) { const index = i; rows ~= new Checkbox(... () { setDone(index, ...); }); }` — `const index = i` is still promoted to a single shared closure slot.
- Controlled inputs (`TextField`, `Checkbox`) call their callbacks with the
  new value; update state inside the callback so the component rebuilds with
  the new value.

## 3. Custom renderer backends (experimental registration API)

Any renderer implementing `dovetail.render.renderer.Renderer` can be hosted by
`dovetail.app.App`; `runApp` selects backends by name through
`dovetail.app.RendererRegistry` (marked experimental, `"cairo"` is built in):

```d
import dovetail;
import dovetail.app : RendererRegistry;

final class MyRenderer : Renderer
{
    this(SdlPlatform platform, bool vsync) { /* create backend resources */ }
    void beginFrame(Size pixelSize, double devicePixelRatio) { /* ... */ }
    void draw(const DisplayList list) { /* execute commands in logical px */ }
    void endFrame() { /* present */ }
    void close() { /* release */ }
}

RendererRegistry.register("my-backend",
    (SdlPlatform platform, bool vsync) => new MyRenderer(platform, vsync));

runApp(new Badge(), Theme.dark(font),
    WindowSpec("dovetail — custom backend", 520, 320), "my-backend");
```

For tests or custom platforms you can bypass the registry and construct
`new App(root, theme, platform, renderer)` directly with any open `Platform`
and `Renderer`. `RendererRegistry.backends()` lists registered names.

Backend contract reminders (see ADR 0005 / `Renderer` docs):

- `beginFrame(pixelSize, devicePixelRatio)` receives physical pixels and DPR;
  `DisplayList` commands are in logical pixels. Apply the DPR transform.
- Clip and transform pushes in a display list are properly nested and balanced
  within one `draw` call.
- `drawText` commands carry `ShapedText` glyph runs; rasterize glyphs at
  `text.size * devicePixelRatio` (or better) so HiDPI text stays sharp.
- `endFrame` presents the frame; `close` releases resources and must be
  idempotent.
- `CairoRenderer` remains the reference implementation for golden tests.

## Switching themes

`themePresets()` lists the built-in color schemes: Dark, Light, Nord, Dracula,
Solarized Dark, Solarized Light, Gruvbox, Forest, Rose and High Contrast. Start
with one, or switch at runtime:

```d
auto theme = Theme.dark(book, "system").withColors(ColorScheme.nord());

// Later, for example from a DropdownButton callback:
runtime.theme = runtime.theme.withColors(ColorScheme.rose());
```

Assigning `runtime.theme` rebuilds every component. Use `withColors` rather than
`Theme.dark(font)` to switch: it keeps the font book, sizes and spacing. For your
own look, fill in a `ColorScheme` and pass it to `withColors`.
