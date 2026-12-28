/**
 * Input and focus event types delivered to widgets.
 *
 * All positions and deltas are in logical pixels relative to the window's
 * content area. Platform layers translate native events into these types
 * (M3).
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.events;

import dovetail.geometry : Vec2;

@safe:

/// Keyboard modifier state for an event.
struct Modifiers
{
    /// Shift key held.
    bool shift = false;
    /// Control key held.
    bool ctrl = false;
    /// Alt / Option key held.
    bool alt = false;
    /// Command (macOS) or Windows/Super key held.
    bool meta = false;
}

/// Mouse or trackpad button associated with a pointer event.
enum PointerButton
{
    /// No button (movement and cancellation events).
    none,
    /// Primary button (usually left).
    left,
    /// Middle button / wheel click.
    middle,
    /// Secondary button (usually right).
    right,
    /// Back button.
    back,
    /// Forward button.
    forward,
    /// Unrecognized button.
    unknown,
}

/// Lifecycle phase of a pointer event.
enum PointerPhase
{
    /// A button was pressed.
    down,
    /// The pointer moved.
    move,
    /// A button was released.
    up,
    /// The pointer sequence was cancelled (for example by losing focus).
    cancel,
}

/// A mouse, trackpad, or touch pointer event.
struct PointerEvent
{
    /// Pointer position in logical pixels.
    Vec2 position;
    /// Movement since the previous pointer event (non-zero for `move` only).
    Vec2 delta;
    /// Button that triggered a `down`/`up` event; `none` otherwise.
    PointerButton button = PointerButton.none;
    /// Lifecycle phase.
    PointerPhase phase = PointerPhase.move;
    /// Held keyboard modifiers at the time of the event.
    Modifiers modifiers;
    /// Number of consecutive clicks for `down`: 1 single, 2 double-click, ...
    int clickCount = 1;
}

/// A scroll wheel or trackpad scroll event.
struct WheelEvent
{
    /// Pointer position in logical pixels.
    Vec2 position;
    /// Scroll delta in logical pixels; positive x scrolls right, positive y
    /// scrolls down.
    Vec2 delta;
    /// Held keyboard modifiers at the time of the event.
    Modifiers modifiers;
}

/// Non-text keys relevant to focus navigation and editing.
enum Key
{
    /// Unrecognized key.
    unknown,
    /// Escape / Cancel.
    escape,
    /// Return / Enter.
    enter,
    /// Tab.
    tab,
    /// Backspace.
    backspace,
    /// Delete / Forward delete.
    deleteKey,
    /// Insert.
    insert,
    /// Home.
    home,
    /// End.
    end,
    /// Page Up.
    pageUp,
    /// Page Down.
    pageDown,
    /// Left arrow.
    left,
    /// Right arrow.
    right,
    /// Up arrow.
    up,
    /// Down arrow.
    down,
    /// Space bar.
    space,
    /// F1.
    f1,
    /// F2.
    f2,
    /// F3.
    f3,
    /// F4.
    f4,
    /// F5.
    f5,
    /// F6.
    f6,
    /// F7.
    f7,
    /// F8.
    f8,
    /// F9.
    f9,
    /// F10.
    f10,
    /// F11.
    f11,
    /// F12.
    f12,
    /// Letter A (reported for keyboard shortcuts; text arrives separately).
    a,
    /// Letter B.
    b,
    /// Letter C.
    c,
    /// Letter D.
    d,
    /// Letter E.
    e,
    /// Letter F.
    f,
    /// Letter G.
    g,
    /// Letter H.
    h,
    /// Letter I.
    i,
    /// Letter J.
    j,
    /// Letter K.
    k,
    /// Letter L.
    l,
    /// Letter M.
    m,
    /// Letter N.
    n,
    /// Letter O.
    o,
    /// Letter P.
    p,
    /// Letter Q.
    q,
    /// Letter R.
    r,
    /// Letter S.
    s,
    /// Letter T.
    t,
    /// Letter U.
    u,
    /// Letter V.
    v,
    /// Letter W.
    w,
    /// Letter X.
    x,
    /// Letter Y.
    y,
    /// Letter Z.
    z,
    /// Digit 0 of the main block.
    digit0,
    /// Minus.
    minus,
    /// Equals sign, which is also the key for plus on US keyboards.
    equal,
}

/// Kind of key transition.
enum KeyAction
{
    /// Key pressed.
    press,
    /// Key released.
    release,
    /// Key held and auto-repeating.
    repeat,
}

/// A non-text keyboard event. Printable text arrives via `TextInputEvent`.
struct KeyEvent
{
    /// Which key was involved.
    Key key = Key.unknown;
    /// Press, release, or repeat.
    KeyAction action = KeyAction.press;
    /// Held keyboard modifiers at the time of the event.
    Modifiers modifiers;
}

/// Committed text input (including IME composition results) as UTF-8.
struct TextInputEvent
{
    /// UTF-8 encoded committed text.
    string text;
}

/// In-progress IME composition text and selection.
struct TextEditingEvent
{
    /// Composition text (empty cancels composition).
    string text;
    /// Start cursor within `text` (0 when unknown).
    int start = 0;
    /// Selected composition length (0 when unknown).
    int length = 0;
}

/// Kind of focus transition.
enum FocusPhase
{
    /// The widget gained focus.
    gained,
    /// The widget lost focus.
    lost,
}

/// Notification that a widget gained or lost keyboard focus.
struct FocusEvent
{
    /// Whether focus was gained or lost.
    FocusPhase phase = FocusPhase.gained;
}

unittest
{
    // Defaults are usable and predictable.
    assert(Modifiers.init == Modifiers(false, false, false, false));
    const mods = Modifiers(true, false, true, false);
    assert(mods.shift && !mods.ctrl && mods.alt && !mods.meta);

    const down = PointerEvent(Vec2(10, 20), Vec2(0, 0), PointerButton.left,
            PointerPhase.down, mods, 2);
    assert(down.position == Vec2(10, 20));
    assert(down.delta == Vec2(0, 0));
    assert(down.button == PointerButton.left);
    assert(down.phase == PointerPhase.down);
    assert(down.clickCount == 2);

    const move = PointerEvent.init;
    assert(move.button == PointerButton.none);
    assert(move.phase == PointerPhase.move);
    assert(move.clickCount == 1);

    const wheel = WheelEvent(Vec2(5, 6), Vec2(0, -12), Modifiers());
    assert(wheel.position == Vec2(5, 6));
    assert(wheel.delta == Vec2(0, -12));

    const key = KeyEvent(Key.escape, KeyAction.press, Modifiers());
    assert(key.key == Key.escape);
    assert(key.action == KeyAction.press);
    assert(KeyEvent.init.key == Key.unknown);

    const text = TextInputEvent("héllo");
    assert(text.text == "héllo");

    assert(FocusEvent.init.phase == FocusPhase.gained);
    assert(FocusEvent(FocusPhase.lost).phase == FocusPhase.lost);
}
