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
module dovetail.internal.testing.architecture;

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
        foreach (entry; dirEntries("src/dovetail", SpanMode.depth))
        {
            if (!entry.isFile || !entry.name.endsWith(".d"))
                continue;
            infos ~= ModuleInfo(moduleNameFromPath(entry.name), entry.name,
                    importedModules(readText(entry.name)));
        }
        sort!((a, b) => a.name < b.name)(infos);
        return infos;
    }

    /// Layered public modules and the only Dovetail modules each may import.
    /// Add an entry here whenever a new non-internal module is introduced.
    private string[] allowedDovetailImports(string moduleName)
    {
        switch (moduleName)
        {
        case "dovetail":
            return [
                "dovetail.geometry", "dovetail.color", "dovetail.events",
                "dovetail.reactive", "dovetail.text", "dovetail.theme",
                "dovetail.ui", "dovetail.widgets", "dovetail.testing",
                "dovetail.app", "dovetail.animation", "dovetail.image",
                "dovetail.controls", "dovetail.overlays", "dovetail.pickers",
                "dovetail.resources", "dovetail.titlebar", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.render.renderer",
                "dovetail.feedback", "dovetail.icons", "dovetail.menus",
                "dovetail.editing", "dovetail.forms", "dovetail.lists",
                "dovetail.navigation", "dovetail.textarea", "dovetail.textfield"
            ];
        case "dovetail.geometry":
            return [];
        case "dovetail.color":
            return ["dovetail.geometry"];
        case "dovetail.events":
            return ["dovetail.geometry"];
        case "dovetail.reactive":
            return [];
        case "dovetail.layout":
            return ["dovetail.geometry"];
        case "dovetail.text":
            return ["dovetail.geometry"];
        case "dovetail.theme":
            return ["dovetail.color", "dovetail.text"];
        case "dovetail.animation":
            return ["dovetail.reactive"];
        case "dovetail.image":
            return ["dovetail.geometry"];
        case "dovetail.resources":
            return [];
        case "dovetail.feedback":
            return [
                "dovetail.color", "dovetail.controls", "dovetail.geometry",
                "dovetail.icons", "dovetail.layout", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.theme", "dovetail.ui",
                "dovetail.widgets"
            ];
        case "dovetail.icons":
            return [
                "dovetail.color", "dovetail.geometry",
                "dovetail.render.displaylist"
            ];
        case "dovetail.menus":
            return [
                "dovetail.color", "dovetail.events", "dovetail.geometry",
                "dovetail.icons", "dovetail.layout", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.text", "dovetail.theme",
                "dovetail.ui"
            ];
        case "dovetail.editing":
            return [
                "dovetail.color", "dovetail.events", "dovetail.geometry",
                "dovetail.menus", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.theme", "dovetail.ui"
            ];
        case "dovetail.textfield":
            return [
                "dovetail.color", "dovetail.editing", "dovetail.events",
                "dovetail.geometry", "dovetail.icons", "dovetail.layout",
                "dovetail.platform", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.theme", "dovetail.ui"
            ];
        case "dovetail.textarea":
            return [
                "dovetail.color", "dovetail.editing", "dovetail.events",
                "dovetail.geometry", "dovetail.layout", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.text",
                "dovetail.theme", "dovetail.ui", "dovetail.widgets"
            ];
        case "dovetail.lists":
            return [
                "dovetail.animation", "dovetail.color", "dovetail.events",
                "dovetail.geometry", "dovetail.icons", "dovetail.layout",
                "dovetail.platform", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.theme", "dovetail.ui",
                "dovetail.widgets"
            ];
        case "dovetail.navigation":
            return [
                "dovetail.animation", "dovetail.color", "dovetail.events",
                "dovetail.geometry", "dovetail.layout", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.text",
                "dovetail.theme", "dovetail.ui", "dovetail.widgets"
            ];
        case "dovetail.forms":
            return ["dovetail.ui"];
        case "dovetail.controls":
            return [
                "dovetail.animation", "dovetail.color", "dovetail.events",
                "dovetail.forms", "dovetail.geometry",
                "dovetail.icons", "dovetail.image", "dovetail.layout",
                "dovetail.lists", "dovetail.menus", "dovetail.navigation",
                "dovetail.platform", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.textarea", "dovetail.theme",
                "dovetail.ui", "dovetail.widgets"
            ];
        case "dovetail.overlays":
            return [
                "dovetail.icons", "dovetail.menus", "dovetail.animation",
                "dovetail.color", "dovetail.events", "dovetail.geometry",
                "dovetail.layout", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.text",
                "dovetail.theme", "dovetail.ui", "dovetail.widgets"
            ];
        case "dovetail.pickers":
            return [
                "dovetail.icons", "dovetail.menus", "dovetail.color",
                "dovetail.events", "dovetail.geometry", "dovetail.layout",
                "dovetail.platform", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.theme", "dovetail.ui"
            ];
        case "dovetail.titlebar":
            return [
                "dovetail.color", "dovetail.events", "dovetail.geometry",
                "dovetail.layout", "dovetail.platform",
                "dovetail.render.displaylist", "dovetail.theme",
                "dovetail.ui", "dovetail.widgets"
            ];
        case "dovetail.ui":
            return [
                "dovetail.animation", "dovetail.color", "dovetail.events",
                "dovetail.geometry", "dovetail.layout", "dovetail.platform",
                "dovetail.reactive", "dovetail.render.displaylist",
                "dovetail.render.renderer", "dovetail.text", "dovetail.theme"
            ];
        case "dovetail.widgets":
            return [
                "dovetail.animation", "dovetail.color",
                "dovetail.events", "dovetail.geometry", "dovetail.icons",
                "dovetail.layout", "dovetail.menus", "dovetail.platform",
                "dovetail.reactive", "dovetail.render.displaylist",
                "dovetail.text", "dovetail.textfield", "dovetail.theme",
                "dovetail.ui"
            ];
        case "dovetail.testing":
            return [
                "dovetail.events", "dovetail.geometry",
                "dovetail.render.cairo", "dovetail.theme", "dovetail.ui"
            ];
        case "dovetail.app":
            return [
                "dovetail.events", "dovetail.platform", "dovetail.platform.sdl",
                "dovetail.render.cairo", "dovetail.render.gpu",
                "dovetail.render.renderer", "dovetail.theme", "dovetail.ui"
            ];
        case "dovetail.platform":
            return ["dovetail.events", "dovetail.geometry"];
        case "dovetail.platform.sdl":
            return ["dovetail.events", "dovetail.geometry", "dovetail.platform"];
        case "dovetail.render.displaylist":
            return ["dovetail.geometry", "dovetail.color", "dovetail.text"];
        case "dovetail.render.renderer":
            return [
                "dovetail.geometry", "dovetail.color",
                "dovetail.render.displaylist"
            ];
        case "dovetail.render.gpu":
            return [
                "dovetail.color", "dovetail.geometry", "dovetail.platform.sdl",
                "dovetail.render.displaylist", "dovetail.render.renderer",
                "dovetail.text"
            ];
        case "dovetail.render.cairo":
            return [
                "dovetail.color", "dovetail.geometry", "dovetail.platform",
                "dovetail.platform.sdl", "dovetail.render.displaylist",
                "dovetail.render.renderer", "dovetail.text"
            ];
        default:
            return null;
        }
    }

    private bool usesInternalDovetail(string imported)
    {
        return imported == "dovetail.internal" || imported.startsWith("dovetail.internal.");
    }

    /// Internal modules, platform backends, and renderer backends may import
    /// dovetail.internal.*. Everything else must go through public modules.
    private bool mayUseInternal(string moduleName)
    {
        return moduleName.startsWith("dovetail.internal.")
            || moduleName.startsWith("dovetail.platform.") || moduleName == "dovetail.text"
            || moduleName == "dovetail.testing"
            || moduleName == "dovetail.image" || moduleName == "dovetail.render.cairo"
            || moduleName == "dovetail.render.gpu";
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

        size_t layeredImports;
        foreach (moduleInfo; modules)
        {
            const name = moduleInfo.name;
            foreach (imported; moduleInfo.imports)
            {
                // 1. Raw C headers only inside the dedicated ImportC modules.
                if (isRawCImport(imported))
                {
                    assert(name.startsWith("dovetail.internal.c."),
                            format("%s imports C headers directly (%s); only dovetail.internal.c.* may do that",
                                name, imported));
                }

                // 2. Internal imports only from allowed internal/backend modules.
                if (usesInternalDovetail(imported))
                {
                    assert(mayUseInternal(name),
                            format("%s must not import internal module %s", name, imported));
                }

                // 3. Public Dovetail modules follow the layering table.
                if ((imported == "dovetail" || imported.startsWith("dovetail."))
                        && !usesInternalDovetail(imported)
                        && !name.startsWith("dovetail.internal."))
                {
                    layeredImports++;
                    const allowed = allowedDovetailImports(name);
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

        // Guards against the layering rule silently matching no import at all.
        assert(layeredImports > 0, "no public import was checked for layering");

        // The public package must actually re-export the core modules.
        ModuleInfo packageInfo;
        bool foundPackage;
        foreach (m; modules)
        {
            if (m.name == "dovetail")
            {
                packageInfo = m;
                foundPackage = true;
            }
        }
        assert(foundPackage);
        foreach (expected; [
            "dovetail.geometry", "dovetail.color", "dovetail.events",
            "dovetail.reactive", "dovetail.text", "dovetail.theme", "dovetail.ui",
            "dovetail.widgets", "dovetail.testing", "dovetail.app",
            "dovetail.animation", "dovetail.image", "dovetail.controls",
            "dovetail.overlays", "dovetail.pickers", "dovetail.platform",
            "dovetail.titlebar", "dovetail.render.displaylist",
            "dovetail.render.renderer"
        ])
        {
            assert(packageInfo.imports.canFind(expected),
                    format("Dovetail must import %s", expected));
        }
    }
}
