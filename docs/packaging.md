# Packaging a Dovetail application

## Project scaffold

Copy `templates/basic-app/`, then build:

```sh
dub build -b release --compiler=ldc2
```

An application that uses the GPU renderer also needs `scripts/fetch-wgpu.sh`, run
once in the Dovetail folder.

## `.app` bundle (macOS)

`scripts/bundle-macos.sh` turns your executable into an application that runs on
a Mac without Homebrew. Build a release, then run the script from the Dovetail
package, using the version in your `dub.selections.json`:

```sh
dub build -b release --compiler=ldc2
bash ~/.dub/packages/dovetail/VERSION/dovetail/scripts/bundle-macos.sh \
    --executable myapp --name "My App" --id com.example.myapp \
    --icon icon.png --resource assets
```

The script

- copies SDL3, Cairo and every library they need into `Contents/Frameworks` and
  points the executable at the copies;
- stops with an error if anything still depends on a file outside the bundle;
- writes `Info.plist` and makes the icon from a square PNG or `.icns` file;
- copies the libraries' licenses into `Contents/Resources/Licenses`;
- signs the result.

`--help` lists all options. `scripts/package-showcase.sh` and
`scripts/package-editor.sh` bundle the two larger examples.

```
My App.app/
  Contents/
    Info.plist
    MacOS/myapp          # the executable
    Frameworks/          # SDL3, Cairo, FreeType, HarfBuzz, ...
    Resources/           # icon, licenses, and your fonts, images and data
```

`resourcePath("assets/logo.png")` searches `DOVETAIL_RESOURCE_DIR`, the
executable directory, `../Resources` (the bundle), and then the current
directory. `FontBook.system()` uses fonts that come with macOS; load your own
with `FontFace.load(resourcePath("fonts/MyFont.ttf"))`.

### Which Macs it runs on

Apple silicon only, and only on the macOS version of the Mac that made the
bundle, or newer: Homebrew builds its libraries for the macOS version it runs
on. The script prints the version and records it in `Info.plist`, so an older
Mac shows a clear message. To support an older version, make the bundle on a Mac
that runs it, or link libraries that you built with a lower
`MACOSX_DEPLOYMENT_TARGET`.

### Giving it to other people

Without `--sign`, the bundle has an ad-hoc signature. That is enough for your own
Mac, but macOS blocks such an application when someone downloads it. To avoid
that, you need a paid Apple Developer account:

```sh
bash .../bundle-macos.sh ... --sign "Developer ID Application: Your Name (TEAMID)"
ditto -c -k --keepParent "My App.app" MyApp.zip
xcrun notarytool submit MyApp.zip --keychain-profile PROFILE --wait
xcrun stapler staple "My App.app"
```

### Licenses

A bundle redistributes the libraries, so their licenses apply to you. Most only
ask that you include their text, which the script does. Cairo, GLib and gettext
are under the LGPL (Cairo alternatively under the MPL), which also asks that
people can get the library's source and replace the library: they stay separate
files, and `LIBRARIES.txt` says where each source is. Check the folder before you
publish, above all if you sell the application.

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
