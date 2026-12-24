# dgui

A modern declarative GUI framework for the D programming language — native
performance, fast iteration, and an ergonomic, testable API.

> **Status: M5 — UI runtime and widgets.** The declarative component runtime,
> reconciliation, focus tree, themes, built-in widgets (`Button`, `TextField`,
> `Checkbox`, `ProgressBar`, `ScrollView`, layout widgets, ...), headless
> testing toolkit (`dgui.testing`), public `CustomWidget` protocol, and the
> `counter`/`todo` examples are implemented and tested. M6 (GPU backend,
> animations, accessibility/IME polish) is next; the API will change freely
> before 1.0. See [docs/roadmap.md](docs/roadmap.md).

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
```

> **Why LDC and not DMD?** Homebrew's `dmd` formula is disabled on current
> macOS, and the official DMD tarball is x86_64-only. LDC 1.43.0 is native
> arm64 and carries a DMD 2.113.0 frontend. See
> [ADR 0003](docs/decisions/0003-toolchain-baseline.md).

## Quick start

```sh
dub test --compiler=ldc2        # run the test suite
./scripts/coverage.sh           # tests + line-coverage gate (>= 90%)
dub build --compiler=ldc2       # build the dgui library
cd examples/hello && dub run --compiler=ldc2 -- --frames=120
cd examples/events && dub run --compiler=ldc2    # event-log demo (Esc quits)
cd examples/render_demo && dub run --compiler=ldc2   # animated M4 scene
cd examples/counter && dub run --compiler=ldc2       # M5 declarative counter app
cd examples/todo && dub run --compiler=ldc2          # M5 todo app (TextField/Checkbox/ScrollView)
cd bench && dub run -b release --compiler=ldc2   # layout + render benchmarks
```

`examples/hello` is the M0 spike: an SDL3 window presenting an animated,
Cairo-rendered frame. Run it without `--frames` and close the window (or press
Esc) to exit.

## Project layout

| Path                    | Contents                                         |
| ----------------------- | ------------------------------------------------ |
| `src/dgui/package.d`    | Public API entry point (re-exports the core)     |
| `src/dgui/*.d`          | Core modules: geometry, color, events, reactive, layout, text, theme, ui, widgets, testing, app |
| `src/dgui/render/`      | Display list, renderer interface, Cairo backend  |
| `src/dgui/platform/`    | `Platform` interface, `HeadlessPlatform`, SDL3 backend |
| `examples/events/`      | M3 event-log demo (pointer, key, text, focus, DPR) |
| `examples/render_demo/` | M4 animated Cairo + FreeType + HarfBuzz scene    |
| `examples/counter/`, `examples/todo/` | M5 declarative apps               |
| `tests/golden/`         | Golden PNG snapshots (`scripts/update-goldens.sh`) |
| `tests/fonts/`          | DejaVu Sans test-only font + license             |
| `bench/`                | Layout and render microbenchmarks                |
| `src/dgui/internal/c/`  | ImportC bindings to system C libraries (internal) |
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
`render_demo`, `counter`, `todo`).
Set `DGUI_SMOKE=1` to also launch the hello window for three frames. CI runs
the same gates on macOS with LDC.

## Documentation

- [Architecture](docs/architecture.md)
- [Roadmap](docs/roadmap.md)
- [Benchmarks](docs/benchmarks.md)
- [Contributing](CONTRIBUTING.md)
- [AI-assisted development rules](docs/ai-rules.md)
- [Cookbook: testing with `dgui.testing`](docs/cookbook/testing.md)
- [Cookbook: custom widgets & renderer backends](docs/cookbook/custom-widgets.md)
- [Third-party licenses](THIRD_PARTY_LICENSES.md)
- [Changelog](CHANGELOG.md)

## License

MIT © 2026 Liam Pegus. See [LICENSE](LICENSE).
