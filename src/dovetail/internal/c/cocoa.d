/**
 * Minimal Objective-C runtime access for macOS window chrome.
 *
 * Internal — not part of the public API. SDL3 has no API for a transparent
 * title bar with full-size content, so the few AppKit messages needed live
 * here, next to the other native bindings. Windows are passed as opaque
 * `NSWindow*` pointers. Every function must run on the main thread.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.c.cocoa;

version (OSX)  : private extern (C) void* sel_registerName(const(char)* name);
private extern (C) void* objc_getClass(const(char)* name);
private extern (C) void* objc_msgSend();

private struct NSSize
{
    double width = 0;
    double height = 0;
}

private struct NSRect
{
    double x = 0;
    double y = 0;
    double width = 0;
    double height = 0;
}

/// Native title bar measurements in logical pixels.
struct CocoaTitleBarMetrics
{
    /// Height covered by the title bar.
    double height = 0;
    /// Width covered by the close, minimize and zoom buttons plus margins.
    double leadingInset = 0;
}

/// NSWindowStyleMaskFullSizeContentView
private enum ulong styleFullSizeContentView = 1UL << 15;
/// NSWindowTitleHidden
private enum ptrdiff_t titleHidden = 1;
/// NSTitlebarSeparatorStyleNone
private enum ptrdiff_t separatorNone = 1;
/// NSWindowCloseButton
private enum ulong closeButton = 0;
/// NSEventTypeLeftMouseDown
private enum ulong leftMouseDown = 1;
/// NSWindowZoomButton
private enum ulong zoomButton = 2;

/// Sends `selector` to `target`. On arm64 `objc_msgSend` also returns
/// `NSRect` directly, so one cast covers every message used here.
private R send(R, Args...)(void* target, const(char)* selector, Args args)
{
    alias Message = extern (C) R function(void*, void*, Args);
    return (cast(Message)&objc_msgSend)(target, sel_registerName(selector), args);
}

/**
 * Extends the content of `window` under a transparent title bar while keeping
 * the native window buttons. Does nothing when the style is already applied.
 *
 * SDL drops the style when leaving fullscreen but restores the outer frame,
 * so pass `keepFrame` to reapply it there. Otherwise the content keeps its
 * size and the frame shrinks by the title bar height.
 */
void applyOverlayTitleBar(void* window, bool keepFrame)
{
    if (window is null)
        return;
    const ulong mask = send!ulong(window, "styleMask");
    if ((mask & styleFullSizeContentView) != 0)
        return;
    const frame = send!NSRect(window, "frame");
    const content = keepFrame ? frame : send!NSRect(window, "contentRectForFrameRect:", frame);
    send!void(window, "setTitlebarAppearsTransparent:", true);
    send!void(window, "setTitleVisibility:", titleHidden);
    send!void(window, "setTitlebarSeparatorStyle:", separatorNone);
    send!void(window, "setStyleMask:", mask | styleFullSizeContentView);
    send!void(window, "setContentSize:", NSSize(content.width, content.height));
}

/// Measures the title bar and window buttons of `window`.
CocoaTitleBarMetrics titleBarMetrics(void* window)
{
    CocoaTitleBarMetrics metrics;
    if (window is null)
        return metrics;
    const frame = send!NSRect(window, "frame");
    const usable = send!NSRect(window, "contentLayoutRect");
    metrics.height = frame.height - usable.height;
    auto close = send!(void*)(window, "standardWindowButton:", closeButton);
    auto zoom = send!(void*)(window, "standardWindowButton:", zoomButton);
    if (close !is null && zoom !is null)
    {
        const first = send!NSRect(close, "frame");
        const last = send!NSRect(zoom, "frame");
        metrics.leadingInset = last.x + last.width + first.x;
    }
    return metrics;
}

/// Keeps the contents of a `CALayer` at their size in the top-left corner, so a
/// frame drawn for the previous window size is not stretched while resizing.
void pinLayerContents(void* layer)
{
    if (layer is null)
        return;
    auto gravity = send!(void*)(objc_getClass("NSString"),
            "stringWithUTF8String:", cast(const(char)*) "topLeft".ptr);
    send!void(layer, "setContentsGravity:", gravity);
}

/// Makes a `CAMetalLayer` show new frames in the same screen update as other
/// changes, such as a new window size.
void setPresentsWithTransaction(void* layer, bool enabled)
{
    if (layer !is null)
        send!void(layer, "setPresentsWithTransaction:", enabled);
}

/// Allows or prevents moving `window` with the native title bar.
void setMovable(void* window, bool movable)
{
    if (window !is null)
        send!void(window, "setMovable:", movable);
}

/// True while AppKit delivers the second press of a double-click, using the
/// interval from the system settings.
bool isDoublePress()
{
    auto application = send!(void*)(objc_getClass("NSApplication"), "sharedApplication");
    auto event = send!(void*)(application, "currentEvent");
    return event !is null && send!ulong(event, "type") == leftMouseDown
        && send!ptrdiff_t(event, "clickCount") == 2;
}

/// True when the user enabled "Reduce motion" in the accessibility settings.
bool reducesMotion()
{
    auto workspace = send!(void*)(objc_getClass("NSWorkspace"), "sharedWorkspace");
    return workspace !is null && send!bool(workspace, "accessibilityDisplayShouldReduceMotion");
}

/// Takes Cmd+W away from the "Close" item of the application's window menu.
void removeCloseShortcut()
{
    auto application = send!(void*)(objc_getClass("NSApplication"), "sharedApplication");
    auto menuBar = send!(void*)(application, "mainMenu");
    if (menuBar is null)
        return;
    void* nothing;
    foreach (i; 0 .. send!ptrdiff_t(menuBar, "numberOfItems"))
    {
        auto menu = send!(void*)(send!(void*)(menuBar, "itemAtIndex:", i), "submenu");
        if (menu is null)
            continue;
        const index = send!ptrdiff_t(menu, "indexOfItemWithTarget:andAction:",
                nothing, sel_registerName("performClose:"));
        if (index >= 0)
            send!void(send!(void*)(menu, "itemAtIndex:", index), "setKeyEquivalent:",
                    send!(void*)(objc_getClass("NSString"), "string"));
    }
}
