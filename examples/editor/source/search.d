/**
 * Finding and replacing text. Independent of the user interface.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module search;

import dovetail : TextRange;
import std.algorithm : max;
import std.array : appender;
import std.uni : toLower;
import std.utf : decode;

/// Finds every occurrence of `query` in `text`, from first to last and without
/// overlaps.
TextRange[] findAll(string text, string query, bool matchCase)
{
    TextRange[] result;
    const dchar[] wanted = characters(query, matchCase);
    if (wanted.length == 0)
        return result;
    size_t index = 0;
    while (index < text.length)
    {
        const size_t end = matchEnd(text, index, wanted, matchCase);
        if (end > index)
        {
            result ~= TextRange(index, end);
            index = end;
        }
        else
            decode(text, index);
    }
    return result;
}

/// Index of the first of `matches` at or after `position`, starting over at
/// the end. There has to be a match.
size_t matchAfter(const TextRange[] matches, size_t position)
{
    foreach (i, match; matches)
        if (match.start >= position)
            return i;
    return 0;
}

/// Index of the last of `matches` that ends at or before `position`, starting
/// over at the beginning. There has to be a match.
size_t matchBefore(const TextRange[] matches, size_t position)
{
    size_t last;
    foreach_reverse (i, match; matches)
    {
        if (match.end <= position)
            return i;
        last = max(last, i);
    }
    return last;
}

/// `text` with `replacement` in place of each of `matches`.
string replaceMatches(string text, const TextRange[] matches, string replacement)
{
    auto result = appender!string;
    size_t done = 0;
    foreach (match; matches)
    {
        result ~= text[done .. match.start];
        result ~= replacement;
        done = match.end;
    }
    result ~= text[done .. $];
    return result[];
}

private dchar[] characters(string text, bool matchCase)
{
    dchar[] result;
    foreach (dchar c; text)
        result ~= matchCase ? c : toLower(c);
    return result;
}

/// End of the occurrence of `wanted` that starts at `start`, or `start`.
private size_t matchEnd(string text, size_t start, const dchar[] wanted, bool matchCase)
{
    size_t index = start;
    foreach (expected; wanted)
    {
        if (index >= text.length)
            return start;
        const dchar c = decode(text, index);
        if ((matchCase ? c : toLower(c)) != expected)
            return start;
    }
    return index;
}

unittest
{
    assert(findAll("aXa ax", "ax", false) == [TextRange(0, 2), TextRange(4, 6)]);
    assert(findAll("aXa ax", "ax", true) == [TextRange(4, 6)]);
    assert(findAll("aaa", "aa", true) == [TextRange(0, 2)], "no overlaps");
    assert(findAll("ÄÖ äö", "äö", false) == [
        TextRange(0, 4), TextRange(5, 9)
    ]);
    assert(findAll("text", "", true).length == 0 && findAll("", "a", true).length == 0);

    const matches = [TextRange(2, 4), TextRange(6, 8)];
    assert(matchAfter(matches, 2) == 0 && matchAfter(matches, 3) == 1 && matchAfter(matches, 7) == 0);
    assert(matchBefore(matches, 6) == 0 && matchBefore(matches, 8) == 1);
    assert(matchBefore(matches, 3) == 1, "starts over");

    assert(replaceMatches("a-b-c", findAll("a-b-c", "-", true), "++") == "a++b++c");
    assert(replaceMatches("abc", [], "x") == "abc");
}
