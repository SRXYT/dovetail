# ADR 0011 — Custom title bars

- Status: Accepted
- Date: 2026-12-28

## Context

Applications could only use the standard title bar. Many want their own
content there, either around the native window buttons or without them.

## Decision

`WindowSpec.titleBar` selects `system`, `overlay` or `none`. The `TitleBar`
widget marks a drag area and `WindowControls` draws buttons for borderless
windows.

- **Dragging uses SDL's window hit test.** The platform asks the runtime
  whether a press should move the window. Starting a drag from a widget's
  pointer handler was rejected: the window server swallows the release, so SDL
  would believe the button is still held.
- **SDL reports no click count for such presses**, so on macOS the hit test
  reads it from the current AppKit event. Timing hit-test events ourselves was
  tried and rejected: SDL also emits one for the release, so a single click
  looked like a double-click.
- **AppKit drags from anywhere in the native title bar**, even from a control
  placed there. In `overlay` the window is therefore made immovable while the
  pointer is over such a control.
- **`overlay` needs AppKit.** SDL3 has no API for full-size content under a
  transparent title bar. `dovetail.internal.c.cocoa` sends the few required
  Objective-C messages. SDL resets the style after fullscreen, so it is
  reapplied then. Elsewhere `overlay` falls back to `none`.

## Consequences

- `Platform` gains seven methods, so custom implementations must add them.
- `UiRuntime` accepts the platform in its constructor, so the first build can
  read window properties.
- Double-clicking always maximizes; the macOS preference for minimizing or
  doing nothing instead is not read.
- Only macOS has been tried in a real window. Elsewhere a double-click is left
  to the window manager, and resizing a borderless window by its edges may need
  resize areas in the hit test.
- Moving, resizing and native button placement need a real window and are
  checked manually; everything else has headless tests.
