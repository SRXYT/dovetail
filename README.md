# Dovetail

A modern declarative GUI framework for the D programming language — native
performance, fast iteration, and an ergonomic, testable API.

> **Status: M6 complete + extended widget/overlay pass (pre-1.0).** All planned
> milestones M0–M6 are implemented, plus a broad widget/view expansion:
> declarative UI runtime, selection controls, rich TextField/TextArea editing,
> images, virtualized ListView/GridView/Table, overlays (dialogs, drawer,
> tooltips, toasts, dropdown/popup/context menus), tabs/PageView, SplitPane,
> date/time pickers, form validation, layout helpers (Wrap/Grid/ConstrainedBox/
> AspectRatio/SizedBox wrapper), Cairo reference renderer, wgpu-native GPU
> backend (Metal first), FreeType/HarfBuzz text, animations, PNG/JPEG/BMP
> decoding via stb_image, debug overlay/inspector, system font books/weights,
> global shortcuts, window controls, native file dialogs/drop, resources,
> undo/redo and soft-wrapped text, and packaging templates. The API remains
> pre-1.0; accessibility and deep IME composition are tracked follow-ups. See
> [docs/roadmap.md](docs/roadmap.md).

## Platform support

| Tier | Platform           | Status                                   |
| ---- | ------------------ | ---------------------------------------- |
| 1    | macOS arm64        | **Supported** (current development focus) |
| 2    | Linux x86_64, Windows x86_64 | Planned, not yet built or tested |

Only macOS arm64 is supported for now. The core stays platform-agnostic, but
Linux and Windows are explicitly out of scope until after the macOS MVP.

## Prerequisites (macOS arm64)

- [Homebrew](https://brew.sh)
- LDC 1.43.0 or newer (DMD frontend 2.113.0 — the current minimum supported
  compiler)
- System libraries: SDL3, Cairo (FreeType and HarfBuzz are added in M4)
- `dfmt` and `dscanner` for the quality gates

```sh
brew install ldc dub sdl3 cairo freetype harfbuzz dfmt dscanner
./scripts/fetch-wgpu.sh    # pinned wgpu-native v29 dylib (GPU backend)
./scripts/build-stb.sh     # compiles vendored stb_image shim
```

`scripts/check.sh` runs both setup scripts automatically; run them once before
using plain `dub run`/`dub build` on a fresh checkout.

> **Why LDC and not DMD?** Homebrew's `dmd` formula is disabled on current
> macOS, and the official DMD tarball is x86_64-only. LDC 1.43.0 is native
> arm64 and carries a DMD 2.113.0 frontend. See
> [ADR 0003](docs/decisions/0003-toolchain-baseline.md).

## Quick start

```sh
dub test --compiler=ldc2        # run the test suite
./scripts/coverage.sh           # tests + line-coverage gate (>= 90%)
dub build --compiler=ldc2       # build the Dovetail library
cd examples/hello && dub run --compiler=ldc2 -- --frames=120
cd examples/events && dub run --compiler=ldc2    # event-log demo (Esc quits)
cd examples/render_demo && dub run --compiler=ldc2   # animated M4 scene
cd examples/counter && dub run --compiler=ldc2       # declarative counter app
cd examples/todo && dub run --compiler=ldc2          # todo app (TextField/Checkbox/ScrollView)
cd examples/editor && dub run --compiler=ldc2 -- README.md   # text editor with tabs and search
cd examples/counter && dub run --compiler=ldc2 -- --backend=wgpu --debug
cd examples/showcase && dub run --compiler=ldc2  # full interactive dashboard
cd examples/showcase && dub run --compiler=ldc2 -- --titlebar=none  # app-drawn title bar
cd examples/showcase && dub run --compiler=ldc2 -- --backend=wgpu --debug
cd bench && dub run -b release --compiler=ldc2   # layout + render + GPU benchmarks
```

`examples/hello` is the M0 spike: an SDL3 window presenting an animated,
Cairo-rendered frame. Run it without `--frames` and close the window (or press
Esc) to exit.

## Project layout

| Path                    | Contents                                         |
| ----------------------- | ------------------------------------------------ |
| `src/dovetail/package.d`    | Public API entry point (re-exports the core)     |
| `src/dovetail/*.d`          | Core modules: geometry, color, events, reactive, layout, text, theme, ui, widgets, controls, overlays, menus, icons, feedback, pickers, resources, testing, app, animation, image |
| `src/dovetail/render/`      | Display list, renderer interface, Cairo + wgpu GPU backends |
| `third_party/wgpu-native/` | Vendored wgpu-native headers/licenses (dylib fetched by script) |
| `scripts/fetch-wgpu.sh`, `scripts/build-stb.sh` | Pinned GPU library fetch + stb_image shim build |
| `src/dovetail/platform/`    | `Platform` interface, `HeadlessPlatform`, SDL3 backend |
| `examples/events/`      | M3 event-log demo (pointer, key, text, focus, DPR) |
| `examples/render_demo/` | M4 animated Cairo + FreeType + HarfBuzz scene    |
| `examples/counter/`, `examples/todo/` | M5 declarative apps               |
| `examples/showcase/`            | Full interactive dashboard: all widgets/views, overlays, lists, table, pickers, images, theme/debug |
| `examples/editor/`      | Text editor: tabs, files, find and replace, menus, themes |
| `tests/golden/`         | Golden PNG snapshots (`scripts/update-goldens.sh`) |
| `tests/fonts/`          | DejaVu Sans test-only font + license             |
| `bench/`                | Layout and render microbenchmarks                |
| `templates/basic-app/`  | Starter application template (shortcuts, dialogs, resources) |
| `docs/screenshots/`     | Captured showcase screenshots                    |
| `src/dovetail/internal/c/`  | ImportC bindings to system C libraries (internal) |
| `examples/hello/`       | M0 hello-window spike                            |
| `docs/architecture.md`  | Module map, data flow, and design rules          |
| `docs/roadmap.md`       | Milestones and acceptance criteria               |
| `docs/decisions/`       | Architecture Decision Records (ADRs)             |
| `docs/ai-rules.md`      | Guardrails for AI-assisted contributions         |
| `scripts/check.sh`      | Local quality gates (same steps as CI)           |

## Quality gates

```sh
./scripts/check.sh
```

This runs the format check (`scripts/format.sh --check`),
`dscanner --styleCheck`, `dub test` (unit, golden-image and headless widget
tests), the library build, and every example build (`hello`, `events`,
`render_demo`, `counter`, `todo`, `showcase`).
Set `DOVETAIL_SMOKE=1` to also launch the hello window for three frames. CI runs
the same gates on macOS with LDC.

## Documentation

- [Architecture](docs/architecture.md)
- [Roadmap](docs/roadmap.md)
- [Benchmarks](docs/benchmarks.md)
- [Contributing](CONTRIBUTING.md)
- [AI-assisted development rules](docs/ai-rules.md)
- [Cookbook: testing with `dovetail.testing`](docs/cookbook/testing.md)
- [Cookbook: custom widgets & renderer backends](docs/cookbook/custom-widgets.md)
- [Cookbook: animations, images, debug and the GPU backend](docs/cookbook/animations-and-debugging.md)
- [Cookbook: extended widgets, overlays, lists, and pickers](docs/cookbook/widgets-and-overlays.md)
- [Packaging an app & app template](docs/packaging.md)
- [Third-party licenses](THIRD_PARTY_LICENSES.md)
- [Changelog](CHANGELOG.md)

## License

MIT © 2026 Liam Pegus. See [LICENSE](LICENSE).
