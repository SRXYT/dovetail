# Cookbook: animations, debugging, images and the GPU backend

Patterns below are exercised by the test suite
(`widget_tests.d`, `animation.d`, `image.d`, `gpu_tests.d`).

## 1. Animating with `AnimationController`

Create the controller in the component constructor (not a class field
initializer), register it with the runtime inside `build` (idempotent), and
drive it with `forward()`/`reverse()`. Values flow through the reactive
`Signal!double value`, so the component rebuilds automatically each frame.

```d
import dovetail;
import dovetail.animation : AnimationController, Easing;

final class AnimatedHost : Component
{
    private AnimationController pulse;

    this()
    {
        pulse = new AnimationController(1.0, Easing.easeInOutCubic);
    }

    override Widget build(BuildContext context)
    {
        context.runtime.animate(pulse); // registers once for app ticking
        return new Align(new Column([
            new ProgressBar(pulse.value.value, 8),
            new Button("Play", () {
                pulse.reset();
                pulse.forward();
            }),
        ], 10, MainAxisAlignment.center, CrossAxisAlignment.center, MainAxisSize.min));
    }
}
```

- `UiRuntime.animationsActive` is true while any registered controller runs.
  `App` measures elapsed time and advances animations automatically; when
  nothing is animating it returns to on-demand rendering (no idle frames).
- In tests, advance time deterministically with `tester.pump(seconds)`:

  ```d
  auto tester = WidgetTester(theme, Size(320, 220));
  auto host = new AnimatedHost();
  tester.pumpWidget(host);
  tester.tapWidget((Widget w) => cast(Button) w !is null);
  tester.pump();        // start of animation: value == 0
  tester.pump(0.25);    // progress 0.25 (eased in value)
  tester.pump(0.75);    // completes at value == 1
  assert(!tester.runtime.animationsActive);
  ```

- `AnimationController` also supports `reverse()`, `stop()`, `jumpTo(t)`,
  `reset()`, `tick(dt)`, `onCompleted`, and `Easing.linear`,
  `easeInCubic`, `easeOutCubic`, `easeInOutCubic`.
- Remember: D class/struct floating-point fields and class reference fields
  are not zero-initialized. Initialize numeric fields explicitly (`= 0`) and
  create `Signal`/controllers in constructors.

### Transitions in a custom element

For a small state change, keep a `Transition` in the element and step it while
painting. It asks for frames until it arrives, and jumps there when the user
prefers reduced motion:

```d
private Transition _open;

// In paint():
const double amount = runtime.transition(_open, isOpen ? 1 : 0, runtime.theme.motion);
```

`runtime.reducedMotion` follows the macOS setting; set it to offer your own.
It is on in tests, so they see the final state after one `pump()`. Turn it off to
test an animation.

## 2. Debug overlay and tree inspection

Enable the built-in overlay in an app with `--debug` (examples accept it) or:

```d
runApp(new AnimatedHost(), Theme.dark(font), WindowSpec("app", 640, 480),
    "cairo", true, /*debugOverlay*/ true);
```

At runtime-level (tests/tools):

```d
runtime.setDebugOverlay(true);   // paints "elements / builds / commands" panel
runtime.pump();
assert(runtime.debugOverlay);
const stats = runtime.componentBuilds; // component build calls
const count = runtime.elementCount;    // elements in the tree
const dump = runtime.describeTree();   // indented widget types, keys, bounds
```

The overlay adds a rounded, bordered caption panel after the widget tree and
marks a pump when toggled. `describeTree()` is useful in test failure messages
and for inspecting reconciliation results.

## 3. Loading images

Decode PNG/JPEG/BMP bytes with `dovetail.image` (stb_image), then register the
pixels with the active renderer:

```d
import dovetail.image : loadImage;

auto image = loadImage("assets/logo.png"); // RGBA8, straight alpha
// With a renderer instance (CairoRenderer or GpuRenderer):
const uint handle = renderer.addImage(image.width, image.height, image.rgba);
// DisplayList: renderer.drawImage(handle, srcRect, dstRect)
```

In a custom `CustomWidget.paint` or a component, compute
`srcRect = Rect(0, 0, image.width, image.height)` and call
`list.drawImage(handle, srcRect, dstRect)`. Image handles live until the
renderer is closed. Decode failures throw `ImageException`.

## 3b. Full interactive widget showcase

`examples/showcase` is a runnable tour of every built-in widget, a custom
`PulseCanvas` widget, a looping animation in a child component, live
theme switching through `UiRuntime.theme`, and the debug overlay:

```sh
cd examples/showcase && dub run --compiler=ldc2
cd examples/showcase && dub run --compiler=ldc2 -- --backend=wgpu --debug
cd examples/showcase && dub run --compiler=ldc2 -- --light
```

## 4. Switching to the GPU (wgpu) backend

`RendererRegistry` provides `"cairo"` (default, reference) and `"wgpu"`
(wgpu-native v29 over Metal). Examples accept `--backend=wgpu`:

```sh
cd examples/counter && dub run --compiler=ldc2 -- --backend=wgpu --debug
```

Or in code:

```d
runApp(root, theme, WindowSpec("app", 640, 480), "wgpu", /*vsync*/ true, debug);
```

The GPU renderer is optional. Select it in the `dub.json` of the application:

```json
"subConfigurations": { "dovetail": "wgpu" }
```

and install its library once (`scripts/check.sh` does so too):

```sh
./scripts/fetch-wgpu.sh   # downloads pinned wgpu-native dylib, verifies sha256
```

Notes and limits:

- The GPU window path requests `WindowSpec.metal = true` via `runApp`; if you
  construct `App` yourself with an `SdlPlatform`, open it with `metal = true`.
- GPU rendering supports up to 4 linear gradient stops (extra stops are
  sampled down); text uses a 2048x2048 R8 glyph atlas at physical DPR
  resolution; clipping is scissor-based using the transformed bounding box.
- The same golden tests (`shapes`, `text`, `text_hidpi`, `widgets`) run against
  both backends. `GpuRenderer` is offscreen-testable (`new GpuRenderer()`) and
  exposes `framePixels` for assertions; golden PNG updates are generated by
  the Cairo reference tests via `scripts/update-goldens.sh`.
- Custom backends can still be registered with `RendererRegistry.register`;
  `App(root, theme, platform, renderer)` remains the stable injection path.
- Window-mode GPU rendering retries frames while the surface reports
  occluded (common for the first frames after launch); no action is required
  from application code.
