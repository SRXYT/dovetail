# ADR 0009 — App essentials: fonts, shortcuts, lifecycle, dialogs, resources, editing

- Status: Accepted
- Date: 2026-12-24

## Decisions

- **FontBook / typography:** `FontWeight` + `FontStyle`; `TextStyle` carries
  weight/style; `FontBook` registers faces by family/weight/style with nearest
  matching fallback and `FontBook.system()` (Arial/Menlo files on macOS).
  `Theme.dark/light(FontBook, family)` and `Theme.textStyle(role, weight,
  style)` resolve variants; `Label`/`Button` expose weight/style fields.
  Per-glyph font fallback (emoji/CJK fallback runs) is not implemented yet.
- **Global shortcuts:** `UiRuntime.registerShortcut`/`unregisterShortcut` with
  exact modifier matching, dispatched before focused-widget keys; declarative
  `Shortcut` widget mounts/unmounts registrations and re-registers on changes.
- **Window/lifecycle:** `Platform` gains title/fullscreen/size/min/max,
  `systemTheme`, open/save dialogs. `WindowSpec` gains min/max/fullscreen.
  `UiRuntime` exposes wrappers and `onCloseRequest`/`requestClose`/`quit`;
  `App` honours close confirmation and closeRequested. `PlatformEventKind`
  gains `fileDrop` and `systemThemeChanged`; runtime has `onFileDrop`/
  `onSystemThemeChanged` dispatch hooks. Native OS menu bar remains follow-up.
- **File dialogs/drop:** `SdlPlatform` wraps `SDL_ShowOpenFileDialog`/
  `SDL_ShowSaveFileDialog` with callback context management and filter
  strings; `HeadlessPlatform` queues deterministic results. `SDL_EVENT_DROP_FILE`
  and `SDL_EVENT_SYSTEM_THEME_CHANGED` are translated. `dovetail.resources`
  provides `resourcePath` (env override, exe dir, `../Resources`, cwd).
- **Text editing:** `TextField`/`TextArea` maintain undo/redo snapshot stacks
  (Cmd/Ctrl+Z, Shift+Z/Cmd+Y, context menu), a shared right-click edit menu
  (Undo/Redo/Cut/Copy/Paste/Select all) built on the overlay layer, and
  `TextArea` soft-wraps logical lines to visual lines (word-aware, hard-break
  for long words) with caret/selection/hit-testing/Up/Down/Home/End over
  visual lines. Focus gain no longer resets the caret to the end.
- **Resource lifecycle:** `Renderer.removeImage` added and implemented by
  Cairo/wgpu; `ImageView` removes its handle on unmount or image replacement.
  `GpuRenderer.resetGlyphAtlas` clears glyph regions when the atlas fills and
  exposes `atlasResetCount`.
- **Overlay placement:** `belowAnchor` flips above when overflowing the bottom
  if room exists; `aboveAnchor` flips below symmetrically.
- **Polish widgets:** `Icon` (12 vector icons drawn from display-list
  primitives), `ListTile`, `ExpansionTile`, `SpinBox` (click/keyboard, local
  value mirror for multi-event frames). Built-in rounded/path icons replace
  no assets; SVG is still unsupported.
- **Debug overlay** moved to bottom-left to avoid covering headers.
- **Testing:** expanded headless tests cover font books/themes, shortcuts,
  close/window/dialog/drop APIs, resources, undo/redo/context menu/soft wrap,
  new widgets, image removal/atlas reset, and popup flipping.

## Follow-ups

Native macOS menu bar, screen-reader accessibility, full IME composition,
per-glyph fallback fonts/emoji, implicit/transition animations, SVG, and
multi-window support remain future work.
