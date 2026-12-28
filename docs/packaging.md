# Packaging a Dovetail application

## Project scaffold

Copy `templates/basic-app/` next to your checkout, adjust the relative `dovetail`
path in `dub.json` (or use a published package once available), then build:

```sh
dub build -b release --compiler=ldc2
```

An application that uses the GPU renderer also needs `scripts/fetch-wgpu.sh`, run
once in the Dovetail folder.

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
- To give the bundle to someone else, copy the Homebrew libraries it links
  (`otool -L` lists SDL3, Cairo, FreeType, HarfBuzz and their dependencies) into
  `Contents/Frameworks` and point the executable at them with
  `install_name_tool`. With the GPU renderer, include `libwgpu_native.dylib`.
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

## Releasing Dovetail

The DUB registry publishes a version for each tag of the form `v1.2.3`.

1. Set `dovetailVersion` in `src/dovetail/package.d` and move the `[Unreleased]`
   changelog entries under the new version.
2. Commit, then run `./scripts/check.sh` and `./scripts/test-package.sh wgpu`,
   which installs the commit as a package.
3. Tag the commit and push the tag.
