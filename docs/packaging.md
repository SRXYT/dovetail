# Packaging a Dovetail application

## Project scaffold

Copy `templates/basic-app/` next to your checkout, adjust the relative `dovetail`
path in `dub.json` (or use a published package once available), then build:

```sh
dub build -b release --compiler=ldc2
```

`scripts/fetch-wgpu.sh` and `scripts/build-stb.sh` must have been run once for
the Dovetail checkout (`scripts/check.sh` runs them).

## `.app` bundle (macOS)

For the showcase demo, `scripts/package-showcase.sh [output.app]` builds a
release binary and creates a signed (ad-hoc) `Showcase.app` at the repository
root with `DejaVuSans.ttf` and `shapes.png` in `Contents/Resources`.
`scripts/package-editor.sh` does the same for the text editor. Both call
`scripts/package-example.sh`.

> **These bundles run only on a Mac that has the Homebrew libraries.** To give an
> application to someone else, bundle the libraries as described below, then
> sign and notarize it.

A bundle is laid out like this:

```
MyApp.app/
  Contents/
    Info.plist
    MacOS/MyApp          # release executable (+ any dylibs it needs)
    Resources/           # fonts, icons, images, data files
```

- Create `Contents/MacOS` and `Contents/Resources`; copy the built binary.
- Add an `Info.plist` with `CFBundleExecutable`, `CFBundleIdentifier`,
  `CFBundleName`, `CFBundleIconFile`, `CFBundlePackageType=APPL`,
  `NSHighResolutionCapable=true`.
- `resourcePath("assets/logo.png")` searches `DOVETAIL_RESOURCE_DIR`, the
  executable directory, `../Resources` (the app bundle layout), and then the
  current directory. Copy app assets into `Contents/Resources`.
- Fonts: `FontBook.system()` loads macOS system Arial/Menlo faces without
  bundling; ship custom fonts in `Resources/fonts` and load with
  `FontFace.load(resourcePath("fonts/MyFont.ttf"))`.
- The fetch/build scripts install `libwgpu_native.dylib` and `libdovetail_stb.a`
  into the Homebrew prefix; when distributing a `--backend=wgpu` bundle,
  copy required dylibs into `Contents/Frameworks` and adjust the rpath or use
  `install_name_tool`, or ship with `--backend=cairo` (still linked to
  `libdovetail_stb.a` statically and SDL3/Cairo from Homebrew).
- Code signing/notarization is outside Dovetail; use `codesign` as usual.

## Window, lifecycle, and files

- `WindowSpec` supports `minWidth/minHeight/maxWidth/maxHeight` and
  `fullscreen`. Set the minimum to the smallest size at which your content
  still fits; the default is 320 × 240.
- From a component: `context.runtime.setWindowTitle`,
  `setWindowSize`, `setWindowMinimumSize`, `setWindowMaximumSize`,
  `setWindowFullscreen`.
- Closing: set `runtime.onCloseRequest = () { return canClose; };` to prompt
  about unsaved changes; `runtime.onFileDrop` receives Finder drops;
  `runtime.openFileDialog` / `saveFileDialog` call the native SDL dialogs.
- Global shortcuts: `new Shortcut(Key.s, Modifiers(false, false, false, true),
  action, "save")` or `runtime.registerShortcut` / `unregisterShortcut`.
- `runtime.systemTheme()` and `onSystemThemeChanged` expose OS appearance.
