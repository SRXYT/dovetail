# Examples

Run an example from its folder:

```sh
cd examples/counter
dub run --compiler=ldc2
```

Options go after `--`, for example `dub run --compiler=ldc2 -- --backend=wgpu`.

| Example | Shows | Options |
| ------- | ----- | ------- |
| [`counter`](counter) | A component with a signal; start here | `--backend=cairo\|wgpu`, `--debug` |
| [`todo`](todo) | A text field, checkboxes and a keyed list | `--backend=cairo\|wgpu`, `--debug` |
| [`showcase`](showcase) | Every widget, theme and overlay | `--backend=cairo\|wgpu`, `--debug`, `--light`, `--theme=NAME`, `--titlebar=system\|overlay\|none` |
| [`editor`](editor) | An application with files, tabs, search and menus | `--backend=cairo\|wgpu`, `--theme=NAME`, `FILE...` |
| [`events`](events) | The events a window receives, printed as they arrive | `--timeout-ms=N` |
| [`render_demo`](render_demo) | Drawing with the display list, without widgets | `--backend=cairo\|wgpu`, `--frames=N`, `--screenshot=FILE.png` |
| [`hello`](hello) | SDL3 and Cairo used directly, without the framework | `--frames=N` |

`scripts/package-showcase.sh` and `scripts/package-editor.sh` build macOS app
bundles; see [Packaging](../docs/packaging.md).
