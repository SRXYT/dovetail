# ADR 0013 — Drawing while the window is resized

- Status: Accepted
- Date: 2026-12-28

## Context

While the user drags a window edge, macOS runs its own event loop and SDL does
not return from polling or waiting. `App` drew nothing until the button was
released, and the system stretched the last frame to the new size.

## Decision

- **`Platform.setRedrawHandler`** installs a callback that draws one frame. The
  SDL platform calls it from an event watch, which SDL runs even inside the
  native loop. It is only called while SDL processes native events, so it never
  interrupts a build, layout or event handler of the application.
- **Zooming is deferred to the next poll.** macOS animates it inside the call,
  which may come from a button handler, where drawing would not be safe.
- **Errors are kept and thrown after SDL returns**, since a D exception must not
  unwind through C and Objective-C frames.
- **The layer keeps its contents at their size in the top-left corner**, so a
  frame that arrives late is cropped instead of stretched.
- **Live frames do not wait for the display.** The window edge moves only after
  the handler returns, so waiting for vsync made the drag lag. `App` tells
  renderers through the optional `LiveResizeRenderer` interface. On macOS the
  wgpu backend also presents with the Core Animation transaction, which shows
  the frame together with the new window size.
- **One frame per size.** A size change arrives as several events. Events
  that repeat the size within 8 ms of the last frame are skipped, also while
  animations run.
- **Windows have a default minimum size of 320 × 240.** Applications should set
  `minWidth` and `minHeight` to what their content needs.

Running the application on a second thread was rejected: AppKit and the widget
tree both expect the main thread.

## Consequences

- Animations and timers keep running during a resize.
- `Platform` gains a method, so custom implementations must add it. Doing
  nothing there is valid where resizing does not block.
- A window opened smaller than the default minimum may shrink no further than
  its initial size. Set the minimum to 0 to remove the limit.
- The native loop needs a real window, so the drag itself is checked manually.
