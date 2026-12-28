/**
 * dgui — a modern declarative GUI framework for D.
 *
 * This module is the single public entry point for the framework. Anything
 * outside `dgui.*` public modules (in particular `dgui.internal.*`) is an
 * implementation detail and carries no stability guarantee.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui;

/// Framework version (Semantic Versioning; pre-1.0 until the API freezes).
enum dguiVersion = "0.0.0";

public import dgui.color;
public import dgui.events;
public import dgui.geometry;
public import dgui.platform;
public import dgui.text;
public import dgui.theme;
public import dgui.ui;
public import dgui.widgets;
public import dgui.testing;
public import dgui.app;
public import dgui.animation;
public import dgui.image;
public import dgui.resources;
public import dgui.controls;
public import dgui.editing;
public import dgui.feedback;
public import dgui.forms;
public import dgui.icons;
public import dgui.lists;
public import dgui.menus;
public import dgui.navigation;
public import dgui.overlays;
public import dgui.pickers;
public import dgui.textarea;
public import dgui.textfield;
public import dgui.titlebar;
public import dgui.reactive;
public import dgui.render.displaylist;
public import dgui.render.renderer;

unittest
{
    assert(dguiVersion == "0.0.0");

    // The package module re-exports the core API.
    DisplayList list;
    list.fillRect(Rect(0, 0, 10, 10), Paint.solid(Color.white));
    assert(list.length == 1);

    import std.conv : to;

    auto counter = new Signal!int(0);
    auto label = new Computed!string(() => "count: " ~ counter.value.to!string);
    assert(label.value == "count: 0");
    counter.value = 3;
    assert(label.value == "count: 3");
}
