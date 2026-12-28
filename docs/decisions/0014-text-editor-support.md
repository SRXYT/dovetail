# ADR 0014 — Support for text editors

- Status: Accepted
- Date: 2026-12-28

## Context

`TextArea` was made for forms. An application could set its text and hear about
changes, but not move the caret, undo from a menu, or keep the history of a
text in a background tab. The editor example needs all of that.

## Decision

- **`TextController` belongs to a text, not to a widget.** While an input shows
  the text, the controller forwards to it. When the input goes away or switches
  to another controller, the selection and history move into the controller and
  return with the text. One controller serves one input at a time.
- **The application still owns the text.** Edits made through the controller
  arrive in `onChanged` like typed ones. A different `value` from the
  application drops the history, since its steps no longer fit.
- **Undo keeps changes, not copies of the text.** Each step holds the removed and
  the inserted part. Typed characters join the step before until a new word
  starts or the caret moves. A `formatter` that rewrites the text makes the
  step cover all of it.
- **Editor features are options of `TextArea`**, not a second widget. They only
  add painting and keys to the same line layout.
- **Tab is opt-in.** An element that sets `wantsTab` receives Tab, which can then
  no longer leave it. `TextArea` does so only with a `tabText`.
- **Toolbar and menu buttons can leave the focus alone** (`Button.keepsFocus`,
  always set by `MenuButton`), so that Undo or Paste still reach the text.
- **`WindowSpec.closeShortcut` frees Cmd+W.** macOS gives menu shortcuts priority,
  so SDL's "Close" item would close the window before the application sees it.

## Consequences

- Tabs are four spaces wide wherever they stand; there are no tab stops.
- Lines always wrap; there is no horizontal scrolling.
- Every edit creates a new string, and opening a file wraps it as a whole. This
  is meant for files up to a few megabytes.
