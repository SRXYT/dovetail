# dgui basic app template

Copy this directory into your project, update the `dgui` path in `dub.json`,
then run `dub run --compiler=ldc2`.

It demonstrates a `Component` with reactive state, bold typography via
`FontBook.system()`, global `Shortcut`s (Cmd+S / Cmd+O), a native open dialog,
and `resourcePath` for bundled assets. See `docs/packaging.md` for turning the
executable into a `.app` bundle.
