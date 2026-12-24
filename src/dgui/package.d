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

unittest
{
    assert(dguiVersion == "0.0.0");
}
