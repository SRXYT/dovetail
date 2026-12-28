# ADR 0012 — Widget polish, motion and icons

- Status: Accepted
- Date: 2026-12-28

## Context

The built-in widgets worked but looked dated: state changes were instant,
overlays had no shadow, menus were stacks of buttons, icons were letters, and
every widget chose its own hover and focus colors.

## Decision

- **Shared tokens.** `ColorScheme` holds the hover, pressed, focus, success and
  warning colors, `Theme` the radii, durations and shadow levels. The base
  element class paints hover and focus, so widgets do not choose their own.
- **Focus rings follow the keyboard.** The runtime remembers whether the last
  input was a key or the pointer. Text fields always show their focus.
- **Shadows are layers of translucent rounded rectangles** in the display list.
  A real blur would need a new command with matching implementations and
  goldens in both renderers. The layers look the same in each.
- **Transitions belong to elements.** A `Transition` is stepped while painting
  and asks the runtime for another frame until it is done. Widgets therefore
  need no controller, and an idle app still draws nothing.
- **Closing overlays fade as recorded drawing commands.** The widgets unmount
  at once, so focus, input and application state never depend on an animation.
- **Reduced motion is the platform's answer**, read at startup and whenever the
  window regains focus, and can be set on the runtime. Without a platform it is on, so tests see final states.
- **Icons are stroked paths on a 24-unit grid**, drawn with rounded lines. They
  scale, take any color and need no icon font or other dependency.

## Consequences

- `Platform` gains `reducedMotion`, so custom implementations must add it.
- Menu rows are `MenuRow` widgets now. Tests that looked for `Button` in a menu
  must look for `MenuRow`.
- A shadow costs several rounded rectangles per floating surface.
- The reduced-motion setting is read on macOS only; elsewhere motion is on
  unless the application sets it.
- Icons have one stroke weight and no fill variants.
