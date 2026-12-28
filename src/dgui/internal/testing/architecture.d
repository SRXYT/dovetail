/**
 * Architecture tests: enforce the module layering and C-interop quarantine
 * rules documented in `docs/architecture.md`.
 *
 * This module contains only unittests; it compiles to nothing in regular
 * library builds.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.internal.testing.architecture;

version (unittest)
{
    import std.algorithm : canFind, sort, startsWith;
    import std.file : dirEntries, readText, SpanMode;
    import std.format : format;
    import std.regex : matchAll, regex;
    import std.string : endsWith, indexOf, replace, split, strip;

    private struct ModuleInfo
    {
        string name;
        string path;
        string[] imports;
    }

    private string moduleNameFromPath(string path)
    {
        auto rel = path.replace("\\", "/");
        if (rel.startsWith("./"))
            rel = rel[2 .. $];
        if (rel.startsWith("src/"))
            rel = rel["src/".length .. $];
        if (rel.endsWith(".d"))
            rel = rel[0 .. $ - 2];
        if (rel.endsWith("/package"))
            rel = rel[0 .. $ - "/package".length];
        return rel.replace("/", ".");
    }

    /**
     * Replaces comments and string/char literals with spaces, preserving
     * newlines, so import extraction ignores text that only mentions imports.
     */
    private string maskCommentsAndStrings(string src)
    {
        char[] outBuf = src.dup;
        size_t i = 0;
        while (i < src.length)
        {
            const char c = src[i];
            if (c == '/' && i + 1 < src.length && src[i + 1] == '/')
            {
                while (i < src.length && src[i] != '\n')
                {
                    outBuf[i] = ' ';
                    i++;
                }
            }
            else if (c == '/' && i + 1 < src.length && src[i + 1] == '*')
            {
                outBuf[i] = ' ';
                outBuf[i + 1] = ' ';
                i += 2;
                while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/'))
                {
                    if (src[i] != '\n')
                        outBuf[i] = ' ';
                    i++;
                }
                if (i + 1 < src.length)
                {
                    outBuf[i] = ' ';
                    outBuf[i + 1] = ' ';
                    i += 2;
                }
            }
            else if (c == '/' && i + 1 < src.length && src[i + 1] == '+')
            {
                int depth = 1;
                outBuf[i] = ' ';
                outBuf[i + 1] = ' ';
                i += 2;
                while (i < src.length && depth > 0)
                {
                    if (src[i] == '/' && i + 1 < src.length && src[i + 1] == '+')
                    {
                        depth++;
                        outBuf[i] = ' ';
                        outBuf[i + 1] = ' ';
                        i += 2;
                    }
                    else if (src[i] == '+' && i + 1 < src.length && src[i + 1] == '/')
                    {
                        depth--;
                        outBuf[i] = ' ';
                        outBuf[i + 1] = ' ';
                        i += 2;
                    }
                    else
                    {
                        if (src[i] != '\n')
                            outBuf[i] = ' ';
                        i++;
                    }
                }
            }
            else if (c == 'q' && i + 1 < src.length && src[i + 1] == '{')
            {
                // Token string q{ ... } with nested braces.
                int depth = 1;
                outBuf[i] = ' ';
                outBuf[i + 1] = ' ';
                i += 2;
                while (i < src.length && depth > 0)
                {
                    if (src[i] == '{')
                        depth++;
                    else if (src[i] == '}')
                        depth--;
                    if (src[i] != '\n')
                        outBuf[i] = ' ';
                    i++;
                }
            }
            else if (c == '"' || c == '`')
            {
                const char quote = c;
                outBuf[i] = ' ';
                i++;
                while (i < src.length && src[i] != quote)
                {
                    if (quote == '"' && src[i] == '\\' && i + 1 < src.length)
                    {
                        outBuf[i] = ' ';
                        outBuf[i + 1] = ' ';
                        i += 2;
                    }
                    else
                    {
                        if (src[i] != '\n')
                            outBuf[i] = ' ';
                        i++;
                    }
                }
                if (i < src.length)
                {
                    outBuf[i] = ' ';
                    i++;
                }
            }
            else if (c == '\'')
            {
                outBuf[i] = ' ';
                i++;
                while (i < src.length && src[i] != '\'')
                {
                    if (src[i] == '\\' && i + 1 < src.length)
                    {
                        outBuf[i] = ' ';
                        outBuf[i + 1] = ' ';
                        i += 2;
                    }
                    else
                    {
                        outBuf[i] = ' ';
                        i++;
                    }
                }
                if (i < src.length)
                {
                    outBuf[i] = ' ';
                    i++;
                }
            }
            else
            {
                i++;
            }
        }
        return outBuf.idup;
    }

    /// Extracts imported module names from D source text.
    private string[] importedModules(string src)
    {
        const masked = maskCommentsAndStrings(src);
        string[] result;
        const importRegex = regex(r"\bimport\s+([^;]+);");
        foreach (match; matchAll(masked, importRegex))
        {
            auto clause = match[1].idup;
            // Selective imports list symbols after ':'; only the module part
            // before it matters.
            const colon = clause.indexOf(':');
            if (colon >= 0)
                clause = clause[0 .. colon];
            foreach (raw; clause.split(","))
            {
                auto item = strip(raw);
                // Renamed import: `aliasName = module.name`.
                const eq = item.indexOf('=');
                if (eq >= 0)
                    item = strip(item[eq + 1 .. $]);
                if (item.length > 0)
                    result ~= item.idup;
            }
        }
        return result;
    }

    private ModuleInfo[] collectModules()
    {
        ModuleInfo[] infos;
        foreach (entry; dirEntries("src/dgui", SpanMode.depth))
        {
            if (!entry.isFile || !entry.name.endsWith(".d"))
                continue;
            infos ~= ModuleInfo(moduleNameFromPath(entry.name), entry.name,
                    importedModules(readText(entry.name)));
        }
        sort!((a, b) => a.name < b.name)(infos);
        return infos;
    }

    /// Layered public modules and the only dgui modules each may import.
    /// Add an entry here whenever a new non-internal module is introduced.
    private string[] allowedDguiImports(string moduleName)
    {
        switch (moduleName)
        {
        case "dgui":
            return [
                "dgui.geometry", "dgui.color", "dgui.events", "dgui.reactive",
                "dgui.text", "dgui.theme", "dgui.ui", "dgui.widgets",
                "dgui.testing", "dgui.app", "dgui.animation", "dgui.image",
                "dgui.controls", "dgui.overlays", "dgui.pickers",
                "dgui.resources", "dgui.titlebar", "dgui.platform",
                "dgui.render.displaylist", "dgui.render.renderer",
                "dgui.feedback", "dgui.icons", "dgui.menus", "dgui.editing",
                "dgui.forms", "dgui.lists", "dgui.navigation", "dgui.textarea",
                "dgui.textfield"
            ];
        case "dgui.geometry":
            return [];
        case "dgui.color":
            return ["dgui.geometry"];
        case "dgui.events":
            return ["dgui.geometry"];
        case "dgui.reactive":
            return [];
        case "dgui.layout":
            return ["dgui.geometry"];
        case "dgui.text":
            return ["dgui.geometry"];
        case "dgui.theme":
            return ["dgui.color", "dgui.text"];
        case "dgui.animation":
            return ["dgui.reactive"];
        case "dgui.image":
            return ["dgui.geometry"];
        case "dgui.resources":
            return [];
        case "dgui.feedback":
            return [
                "dgui.color", "dgui.controls", "dgui.geometry", "dgui.icons",
                "dgui.layout", "dgui.render.displaylist", "dgui.text",
                "dgui.theme", "dgui.ui", "dgui.widgets"
            ];
        case "dgui.icons":
            return ["dgui.color", "dgui.geometry", "dgui.render.displaylist"];
        case "dgui.menus":
            return [
                "dgui.color", "dgui.events", "dgui.geometry", "dgui.icons",
                "dgui.layout", "dgui.platform", "dgui.render.displaylist",
                "dgui.text", "dgui.theme", "dgui.ui"
            ];
        case "dgui.editing":
            return [
                "dgui.color", "dgui.events", "dgui.geometry", "dgui.menus",
                "dgui.render.displaylist", "dgui.text", "dgui.theme", "dgui.ui"
            ];
        case "dgui.textfield":
            return [
                "dgui.color", "dgui.editing", "dgui.events", "dgui.geometry",
                "dgui.icons", "dgui.layout", "dgui.platform",
                "dgui.render.displaylist", "dgui.text", "dgui.theme", "dgui.ui"
            ];
        case "dgui.textarea":
            return [
                "dgui.color", "dgui.editing", "dgui.events", "dgui.geometry",
                "dgui.layout", "dgui.platform", "dgui.render.displaylist",
                "dgui.text", "dgui.theme", "dgui.ui", "dgui.widgets"
            ];
        case "dgui.lists":
            return [
                "dgui.animation", "dgui.color", "dgui.events", "dgui.geometry",
                "dgui.icons", "dgui.layout", "dgui.platform",
                "dgui.render.displaylist", "dgui.text", "dgui.theme", "dgui.ui",
                "dgui.widgets"
            ];
        case "dgui.navigation":
            return [
                "dgui.animation", "dgui.color", "dgui.events", "dgui.geometry",
                "dgui.layout", "dgui.platform", "dgui.render.displaylist",
                "dgui.text", "dgui.theme", "dgui.ui", "dgui.widgets"
            ];
        case "dgui.forms":
            return ["dgui.ui"];
        case "dgui.controls":
            return [
                "dgui.animation", "dgui.color", "dgui.events", "dgui.forms",
                "dgui.geometry", "dgui.icons", "dgui.image", "dgui.layout",
                "dgui.lists", "dgui.menus", "dgui.navigation", "dgui.platform",
                "dgui.render.displaylist", "dgui.text", "dgui.textarea",
                "dgui.theme", "dgui.ui", "dgui.widgets"
            ];
        case "dgui.overlays":
            return [
                "dgui.icons", "dgui.menus", "dgui.animation", "dgui.color",
                "dgui.events", "dgui.geometry", "dgui.layout", "dgui.platform",
                "dgui.render.displaylist", "dgui.text", "dgui.theme", "dgui.ui",
                "dgui.widgets"
            ];
        case "dgui.pickers":
            return [
                "dgui.icons", "dgui.menus", "dgui.color", "dgui.events",
                "dgui.geometry", "dgui.layout", "dgui.platform",
                "dgui.render.displaylist", "dgui.text", "dgui.theme", "dgui.ui"
            ];
        case "dgui.titlebar":
            return [
                "dgui.color", "dgui.events", "dgui.geometry", "dgui.layout",
                "dgui.platform", "dgui.render.displaylist", "dgui.theme",
                "dgui.ui", "dgui.widgets"
            ];
        case "dgui.ui":
            return [
                "dgui.animation", "dgui.color", "dgui.events", "dgui.geometry",
                "dgui.layout", "dgui.platform", "dgui.reactive",
                "dgui.render.displaylist", "dgui.render.renderer", "dgui.text",
                "dgui.theme"
            ];
        case "dgui.widgets":
            return [
                "dgui.animation", "dgui.color", "dgui.events", "dgui.geometry",
                "dgui.icons", "dgui.layout", "dgui.menus", "dgui.platform",
                "dgui.reactive", "dgui.render.displaylist", "dgui.text",
                "dgui.textfield", "dgui.theme", "dgui.ui"
            ];
        case "dgui.testing":
            return [
                "dgui.events", "dgui.geometry", "dgui.render.cairo", "dgui.theme",
                "dgui.ui"
            ];
        case "dgui.app":
            return [
                "dgui.events", "dgui.platform", "dgui.platform.sdl",
                "dgui.render.cairo", "dgui.render.gpu",
                "dgui.render.renderer", "dgui.theme", "dgui.ui"
            ];
        case "dgui.platform":
            return ["dgui.events", "dgui.geometry"];
        case "dgui.platform.sdl":
            return ["dgui.events", "dgui.geometry", "dgui.platform"];
        case "dgui.render.displaylist":
            return ["dgui.geometry", "dgui.color", "dgui.text"];
        case "dgui.render.renderer":
            return ["dgui.geometry", "dgui.color", "dgui.render.displaylist"];
        case "dgui.render.gpu":
            return [
                "dgui.color", "dgui.geometry", "dgui.platform.sdl",
                "dgui.render.displaylist", "dgui.render.renderer", "dgui.text"
            ];
        case "dgui.render.cairo":
            return [
                "dgui.color", "dgui.geometry", "dgui.platform",
                "dgui.platform.sdl", "dgui.render.displaylist",
                "dgui.render.renderer", "dgui.text"
            ];
        default:
            return null;
        }
    }

    private bool usesInternalDgui(string imported)
    {
        return imported == "dgui.internal" || imported.startsWith("dgui.internal.");
    }

    /// Internal modules, platform backends, and renderer backends may import
    /// dgui.internal.*. Everything else must go through public modules.
    private bool mayUseInternal(string moduleName)
    {
        return moduleName.startsWith("dgui.internal.")
            || moduleName.startsWith("dgui.platform.") || moduleName == "dgui.text"
            || moduleName == "dgui.testing"
            || moduleName == "dgui.image" || moduleName == "dgui.render.cairo"
            || moduleName == "dgui.render.gpu";
    }

    private bool isRawCImport(string imported)
    {
        static immutable string[] rawRoots = [
            "SDL3", "cairo", "freetype", "hb", "harfbuzz"
        ];
        foreach (root; rawRoots)
        {
            if (imported == root || imported.startsWith(root ~ "."))
                return true;
        }
        return false;
    }

    unittest
    {
        // Scanner sanity checks.
        const sample = q{
            // import should.be.ignored;
            /* import also.ignored; */
            /+ nested /+ comment +/ import still.ignored; +/
            import foo.bar;
            public import a.b : c, d;
            static import x.y;
            import z = q.r;
            import multi.one, multi.two : sym;
            void f() { auto s = "import not.an.import;"; auto t = q{ import nope.nope; }; }
        };
        auto found = importedModules(sample);
        sort(found);
        assert(found == [
            "a.b", "foo.bar", "multi.one", "multi.two", "q.r", "x.y"
        ], format("unexpected imports parsed: %s", found));
    }

    unittest
    {
        auto modules = collectModules();
        assert(modules.length >= 8,
                "architecture test found too few modules; run from the repo root");

        foreach (moduleInfo; modules)
        {
            const name = moduleInfo.name;
            foreach (imported; moduleInfo.imports)
            {
                // 1. Raw C headers only inside the dedicated ImportC modules.
                if (isRawCImport(imported))
                {
                    assert(name.startsWith("dgui.internal.c."),
                            format("%s imports C headers directly (%s); only dgui.internal.c.* may do that",
                                name, imported));
                }

                // 2. Internal imports only from allowed internal/backend modules.
                if (usesInternalDgui(imported))
                {
                    assert(mayUseInternal(name),
                            format("%s must not import internal module %s", name, imported));
                }

                // 3. Public dgui modules follow the layering table.
                if ((imported == "dgui" || imported.startsWith("dgui."))
                        && !usesInternalDgui(imported) && !name.startsWith("dgui.internal."))
                {
                    const allowed = allowedDguiImports(name);
                    assert(allowed !is null,
                            format("%s has no layering rule in the architecture test; add one",
                                name));
                    bool ok = false;
                    foreach (prefix; allowed)
                    {
                        if (imported == prefix || imported.startsWith(prefix ~ "."))
                        {
                            ok = true;
                            break;
                        }
                    }
                    assert(ok, format("%s may not import %s (allowed: %s)",
                            name, imported, allowed));
                }
            }
        }

        // The public package must actually re-export the core modules.
        ModuleInfo packageInfo;
        bool foundPackage;
        foreach (m; modules)
        {
            if (m.name == "dgui")
            {
                packageInfo = m;
                foundPackage = true;
            }
        }
        assert(foundPackage);
        foreach (expected; [
            "dgui.geometry", "dgui.color", "dgui.events", "dgui.reactive",
            "dgui.text", "dgui.theme", "dgui.ui", "dgui.widgets", "dgui.testing",
            "dgui.app", "dgui.animation", "dgui.image", "dgui.controls",
            "dgui.overlays", "dgui.pickers", "dgui.platform", "dgui.titlebar",
            "dgui.render.displaylist", "dgui.render.renderer"
        ])
        {
            assert(packageInfo.imports.canFind(expected), format("dgui must import %s", expected));
        }
    }
}
