/**
 * Dovetail — a modern declarative GUI framework for D.
 *
 * This module is the single public entry point for the framework. Anything
 * outside `dovetail.*` public modules (in particular `dovetail.internal.*`) is an
 * implementation detail and carries no stability guarantee.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail;

/// Framework version (Semantic Versioning; pre-1.0 until the API freezes).
enum dovetailVersion = "0.1.1";

public import dovetail.color;
public import dovetail.events;
public import dovetail.geometry;
public import dovetail.platform;
public import dovetail.text;
public import dovetail.theme;
public import dovetail.ui;
public import dovetail.widgets;
public import dovetail.testing;
public import dovetail.app;
public import dovetail.animation;
public import dovetail.image;
public import dovetail.resources;
public import dovetail.controls;
public import dovetail.editing;
public import dovetail.feedback;
public import dovetail.forms;
public import dovetail.icons;
public import dovetail.lists;
public import dovetail.menus;
public import dovetail.navigation;
public import dovetail.overlays;
public import dovetail.pickers;
public import dovetail.textarea;
public import dovetail.textfield;
public import dovetail.titlebar;
public import dovetail.reactive;
public import dovetail.render.displaylist;
public import dovetail.render.renderer;

unittest
{
    assert(dovetailVersion == "0.1.1");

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
