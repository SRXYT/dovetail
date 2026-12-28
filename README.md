# Dovetail

[![CI](https://github.com/SRXYT/dovetail/actions/workflows/ci.yml/badge.svg)](https://github.com/SRXYT/dovetail/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A modern, declarative GUI framework for the [D programming language](https://dlang.org).
Describe your interface as a tree of widgets, keep state in signals, and
Dovetail redraws what changed, on the GPU or in software.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/screenshots/showcase-light.png">
  <img alt="The Dovetail widget showcase" src="docs/screenshots/showcase-dark.png">
</picture>

> [!NOTE]
> Dovetail is pre-1.0 and runs on **macOS arm64** only. The API may change
> between minor versions. See the [roadmap](docs/roadmap.md).

## Features

- **Declarative and reactive.** Components rebuild when a signal they read
  changes, and only then.
- **A complete widget set.** Buttons, inputs, forms, menus, dialogs, tabs,
  split panes, pickers, and virtualized lists and tables.
- **Capable text editing.** Selection, undo, clipboard, input methods,
  validation, line numbers and search highlights.
- **Themes and motion.** Ten built-in color schemes, shadows, icons and
  transitions that respect the system's reduced motion setting.
- **Two renderers.** wgpu (Metal) for the GPU and Cairo in software, held to the
  same reference images.
- **At home on the desktop.** Custom title bars, file dialogs, file drops,
  shortcuts and HiDPI.
- **Testable without a window.** `WidgetTester` clicks, types and compares
  images in ordinary `unittest` blocks.

## Example

```d
import dovetail;
import std.conv : to;

final class Counter : Component
{
    override Widget build(BuildContext context)
    {
        auto count = context.state(() => new Signal!int(0));
        return new Align(new Column([
            new Label(count.value.to!string, TextRole.title),
            new Button("Add one", () { count.value = count.value + 1; }),
        ], 12, MainAxisAlignment.center, CrossAxisAlignment.center,
            MainAxisSize.min));
    }
}

void main()
{
    auto theme = Theme.dark(FontBook.system(), "system");
    runApp(new Counter(), theme, WindowSpec("Counter", 360, 240));
}
```

## Getting started

You need a Mac with Apple silicon, [Homebrew](https://brew.sh) and LDC 1.43 or
newer ([why LDC](docs/decisions/0003-toolchain-baseline.md)).

```sh
brew install ldc dub sdl3 cairo freetype harfbuzz
git clone https://github.com/SRXYT/dovetail.git
```

Dovetail is not on the DUB registry yet, so point your `dub.json` at the clone:

```json
"dependencies": {
    "dovetail": { "path": "../dovetail" }
}
```

Paste the example above into `source/app.d` and run
`dub run --compiler=ldc2`. [`templates/basic-app`](templates/basic-app) is a
fuller starting point.

### GPU rendering

Dovetail draws with Cairo by default. To add the wgpu renderer, install its
library once by running `./scripts/fetch-wgpu.sh` in the Dovetail folder, select
the configuration in your `dub.json`, and pass `"wgpu"` to `runApp`:

```json
"subConfigurations": { "dovetail": "wgpu" }
```

## Examples

The examples include both renderers, so run `./scripts/fetch-wgpu.sh` first:

```sh
cd examples/showcase
dub run --compiler=ldc2 -- --backend=wgpu
```

![The text editor example](docs/screenshots/editor.png)

| Example | Shows |
| ------- | ----- |
| [`showcase`](examples/showcase) | Every widget, theme and overlay |
| [`editor`](examples/editor) | A text editor with tabs, files, search and menus |
| [`todo`](examples/todo) | A list with a text field and checkboxes |
| [`counter`](examples/counter) | The smallest complete application |

The [examples guide](examples/README.md) lists the rest and their options.

## Documentation

| | |
| --- | --- |
| **Guides** | [Widgets and overlays](docs/cookbook/widgets-and-overlays.md) · [Custom widgets](docs/cookbook/custom-widgets.md) · [Animations, images and debugging](docs/cookbook/animations-and-debugging.md) · [Testing](docs/cookbook/testing.md) · [Packaging](docs/packaging.md) |
| **Internals** | [Architecture](docs/architecture.md) · [Design decisions](docs/decisions/README.md) · [Benchmarks](docs/benchmarks.md) |
| **Project** | [Roadmap](docs/roadmap.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) |

## Platform support

| Platform | Status |
| -------- | ------ |
| macOS arm64 | Supported |
| Linux x86_64 | Planned |
| Windows x86_64 | Planned |

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers the setup,
coding standards and tests. `./scripts/check.sh` runs the formatter, linter,
tests and builds that CI runs.

## License

[MIT](LICENSE) © 2026 Liam Pegus. Third-party components are listed in
[THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
