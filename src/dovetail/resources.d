/**
 * Resource path resolution for apps and `.app` bundles.
 *
 * App code often ships fonts, icons, images, or templates relative to the
 * executable. {@link resourcePath} searches (in order) `DOVETAIL_RESOURCE_DIR`,
 * the executable's directory, `<exe>/../Resources` (macOS app bundle
 * `Contents/MacOS` → `Contents/Resources`), and the current working directory.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.resources;

import std.algorithm : endsWith;
import std.file : exists, thisExePath;
import std.path : buildNormalizedPath, buildPath, dirName, isAbsolute;
import std.process : environment;

/**
 * Resolves `relative` against the configured resource search paths. Absolute
 * paths are returned unchanged. When no candidate exists, returns the path
 * relative to the executable directory (or the cwd candidate for a bare
 * development run) so callers can report a useful missing-file error.
 */
string resourcePath(string relative)
{
    if (relative.length == 0)
        return relative;
    if (isAbsolute(relative))
        return relative;
    const overrideDir = environment.get("DOVETAIL_RESOURCE_DIR", "");
    if (overrideDir.length > 0)
    {
        const candidate = buildNormalizedPath(buildPath(overrideDir, relative));
        if (exists(candidate))
            return candidate;
    }
    const exeDir = dirName(thisExePath());
    const exeCandidate = buildNormalizedPath(buildPath(exeDir, relative));
    if (exists(exeCandidate))
        return exeCandidate;
    const bundleCandidate = buildNormalizedPath(buildPath(exeDir, "..", "Resources", relative));
    if (exists(bundleCandidate))
        return bundleCandidate;
    const cwdCandidate = buildNormalizedPath(buildPath(".", relative));
    if (exists(cwdCandidate))
        return cwdCandidate;
    return exeCandidate;
}

unittest
{
    // Absolute paths pass through; existing repo assets resolve from cwd.
    assert(resourcePath("/tmp/example") == "/tmp/example");
    assert(resourcePath("") == "");
    const resolved = resourcePath("tests/fonts/DejaVuSans.ttf");
    assert(exists(resolved), resolved);
    // Missing resources still return a deterministic candidate path.
    const missing = resourcePath("definitely/missing/asset.bin");
    assert(missing.length > 0 && missing.endsWith("definitely/missing/asset.bin"));
}
