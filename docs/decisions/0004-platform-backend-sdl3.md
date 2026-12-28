# ADR 0004 — Platform backend: SDL3

- Status: Accepted
- Date: 2026-12-24

## Context

M3 needs a real window, an OS event loop, HiDPI/DPR metrics, pointer,
keyboard, text input (including IME committed text), wheel input, clipboard,
mouse cursors, and frame scheduling on macOS arm64. The platform layer must
stay isolated so Linux/Windows can be added later, and tests must run
headlessly in CI.

## Decision

Implement the platform boundary as a `dovetail.platform.Platform` interface with
two implementations:

- **`SdlPlatform`** (`dovetail.platform.sdl`) — production Tier 1 backend using
  system SDL3 through `dovetail.internal.c.sdl` (ImportC). SDL video is initialised
  on `open` and shut down on `close`; the window requests resizable and
  high-pixel-density flags.
- **`HeadlessPlatform`** (`dovetail.platform`) — deterministic in-memory double
  used by framework tests: configurable initial DPR, `pushEvent`, `resize`
  (updates logical/physical metrics and queues a `resized` event), in-memory
  clipboard and cursor tracking; `waitEvents` never blocks.

### Coordinate and event model

- `logicalSize` comes from `SDL_GetWindowSize`; `pixelSize` from
  `SDL_GetWindowSizeInPixels`; `devicePixelRatio = pixelSize.width /
  logicalSize.width` (1.0 fallback).
- Pointer positions/deltas and wheel positions are passed through as logical
  pixels (SDL window coordinates). Buttons map 1–5 to `left`, `middle`,
  `right`, `back`, `forward`; click counts come from SDL `clicks`.
- Wheel deltas match SDL's x axis, while SDL's y axis (positive away from the
  user) is negated so `WheelEvent.delta.y` stays positive-down.
- Keyboard events map non-text keys (Escape, Enter/keypad Enter, Tab,
  Backspace, Delete, Insert, Home, End, Page Up/Down, arrows, Space, F1–F12)
  to `dovetail.events.Key`. Unrecognised keys (printable characters) arrive via
  `SDL_EVENT_TEXT_INPUT`, mapped to `TextInputEvent` UTF-8. `repeat` maps to
  `KeyAction.repeat`; modifiers map from SDL's `SDL_Keymod` bits.
- `SDL_EVENT_WINDOW_RESIZED`, `PIXEL_SIZE_CHANGED`, and
  `DISPLAY_SCALE_CHANGED` are coalesced: metrics are recomputed and a single
  `resized` event is emitted only when logical size, pixel size, or DPR
  actually changed.
- Window focus gained/lost map to `FocusEvent`; quit and window-close-request
  map to `PlatformEventKind.quit`.
- `waitEvents` uses `SDL_WaitEventTimeout(null, ms)` / `SDL_WaitEvent(null)`,
  which wait without removing events; the caller then drains with
  `pollEvent`.
- Clipboard uses `SDL_GetClipboardText`/`SDL_SetClipboardText` (freeing SDL's
  returned buffer with `SDL_free`). Cursor shapes map lazily to
  `SDL_SYSTEM_CURSOR_*` handles cached per shape and destroyed on close.

### Frame scheduling

`FrameScheduler` is an implementation-neutral helper: `requestFrame()`
coalesces pending requests, `beginFrame()` consumes one request (always true
in continuous mode), and `renderedFrames` tracks progress. On-demand loops
block in `waitEvents` when no frame is pending; continuous mode relies on
renderer presentation (vsync, from M4) to pace frames.

### Safety boundary

`SdlPlatform` methods implement the `@safe` `Platform` interface as
`@trusted`, confining all SDL pointer/union access to this single backend.
The SDL window pointer is available only through a `package(dovetail)` accessor
(`sdlWindow`) for renderer backends and tests; it is not public API.

## Consequences

- No additional dependency beyond SDL3 (already required by M0); ImportC
  keeps this binding-free.
- Platform use is main-thread only; windowing is single-window until
  multi-window is designed later.
- SdlPlatform integration tests run headlessly by setting
  `SDL_VIDEO_DRIVER=dummy` before opening and injecting raw SDL events with
  `SDL_PushEvent`; this exercises window lifecycle, clipboard, cursors, event
  translation, resize metrics, and quit in CI without a display server.
- `examples/events` is the manual event-log demo; `--timeout-ms=N` allows
  bounded smoke runs.
- The M4 Cairo renderer backend will obtain the `SDL_Window*` through the
  package accessor to create its SDL renderer/texture and present frames.
