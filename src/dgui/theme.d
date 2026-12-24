/**
 * Theme tokens: color schemes, typography, and spacing/radius tokens shared
 * by built-in widgets and available to custom widgets and components.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.theme;

import dgui.color : Color;
import dgui.text : FontBook, FontFace, FontStyle, FontWeight, TextStyle;

@safe:

/// Semantic text roles resolved by `Theme.textStyle`.
enum TextRole
{
    /// Screen or card title (largest).
    title,
    /// Section heading.
    heading,
    /// Default paragraph/body text.
    body,
    /// Button, checkbox, and control labels.
    label,
    /// Secondary/caption text.
    caption,
}

/**
 * Semantic colors for a light or dark theme.
 *
 * All colors are straight-alpha `Color` values. Widgets use these tokens
 * instead of hard-coded colors so custom widgets and components can follow
 * the active theme.
 */
struct ColorScheme
{
    /// Window/backdrop background.
    Color background;
    /// Elevated surface (cards, input fields).
    Color surface;
    /// Secondary surface (chips, secondary buttons, tracks).
    Color surfaceVariant;
    /// Accent color for primary actions and focus.
    Color primary;
    /// Text/icon color drawn on `primary`.
    Color onPrimary;
    /// Primary text color on background/surface.
    Color onSurface;
    /// Secondary text color on background/surface.
    Color onSurfaceVariant;
    /// Borders, dividers, and outlines.
    Color outline;
    /// Error accent.
    Color error;
    /// Text/icon color drawn on `error`.
    Color onError;

    /// Dark color scheme (default for dgui).
    static ColorScheme dark()
    {
        ColorScheme scheme;
        scheme.background = Color(0.043f, 0.051f, 0.078f);
        scheme.surface = Color(0.078f, 0.094f, 0.141f);
        scheme.surfaceVariant = Color(0.118f, 0.137f, 0.188f);
        scheme.primary = Color(0.486f, 0.361f, 1.0f);
        scheme.onPrimary = Color(1, 1, 1);
        scheme.onSurface = Color(0.933f, 0.945f, 0.973f);
        scheme.onSurfaceVariant = Color(0.604f, 0.639f, 0.722f);
        scheme.outline = Color(0.204f, 0.231f, 0.302f);
        scheme.error = Color(1.0f, 0.361f, 0.361f);
        scheme.onError = Color(1, 1, 1);
        return scheme;
    }

    /// Light color scheme.
    static ColorScheme light()
    {
        ColorScheme scheme;
        scheme.background = Color(0.965f, 0.969f, 0.980f);
        scheme.surface = Color(1, 1, 1);
        scheme.surfaceVariant = Color(0.914f, 0.925f, 0.949f);
        scheme.primary = Color(0.357f, 0.263f, 0.878f);
        scheme.onPrimary = Color(1, 1, 1);
        scheme.onSurface = Color(0.102f, 0.114f, 0.149f);
        scheme.onSurfaceVariant = Color(0.373f, 0.408f, 0.490f);
        scheme.outline = Color(0.765f, 0.788f, 0.839f);
        scheme.error = Color(0.776f, 0.157f, 0.157f);
        scheme.onError = Color(1, 1, 1);
        return scheme;
    }
}

/**
 * Active theme: colors, font, typography sizes, and spacing/radius tokens.
 *
 * Built-in widgets resolve all visual values from the theme supplied to the
 * runtime (`UiRuntime`, `App`, or `WidgetTester`). Use `Theme.dark(font)` or
 * `Theme.light(font)` and override fields for custom branding.
 */
struct Theme
{
    /// Semantic colors.
    ColorScheme colors;
    /// Font face used for all text roles when no font book is configured.
    /// Must not be null.
    FontFace font;
    /// Optional font book used by `textStyle(role, weight, style)`.
    FontBook fontBook;
    /// Family name resolved from `fontBook` when it is set.
    string fontFamily;
    /// Font size for `TextRole.title`.
    double titleSize = 32;
    /// Font size for `TextRole.heading`.
    double headingSize = 20;
    /// Font size for `TextRole.body`.
    double bodySize = 14;
    /// Font size for `TextRole.label`.
    double labelSize = 14;
    /// Font size for `TextRole.caption`.
    double captionSize = 12;
    /// Base spacing unit in logical pixels (paddings/gaps).
    double spacing = 8;
    /// Default corner radius in logical pixels.
    double radius = 10;
    /// Default interactive control height in logical pixels.
    double controlHeight = 40;

    /// Dark theme with the given `font`.
    static Theme dark(FontFace font)
    {
        assert(font !is null, "dgui.theme: Theme.dark requires a font");
        Theme theme;
        theme.colors = ColorScheme.dark();
        theme.font = font;
        return theme;
    }

    /// Dark theme resolving weight/style variants from `book` family `family`.
    static Theme dark(FontBook book, string family)
    {
        assert(book !is null, "dgui.theme: Theme.dark requires a font book");
        auto theme = dark(book.resolve(family));
        theme.fontBook = book;
        theme.fontFamily = family;
        return theme;
    }

    /// Light theme with the given `font`.
    static Theme light(FontFace font)
    {
        assert(font !is null, "dgui.theme: Theme.light requires a font");
        Theme theme;
        theme.colors = ColorScheme.light();
        theme.font = font;
        return theme;
    }

    /// Light theme resolving weight/style variants from `book` family `family`.
    static Theme light(FontBook book, string family)
    {
        assert(book !is null, "dgui.theme: Theme.light requires a font book");
        auto theme = light(book.resolve(family));
        theme.fontBook = book;
        theme.fontFamily = family;
        return theme;
    }

    /// Font size in logical pixels for `role`.
    double fontSize(TextRole role) const
    {
        final switch (role)
        {
        case TextRole.title:
            return titleSize;
        case TextRole.heading:
            return headingSize;
        case TextRole.body:
            return bodySize;
        case TextRole.label:
            return labelSize;
        case TextRole.caption:
            return captionSize;
        }
    }

    /// Text style for `role` at the requested `weight` and `style`.
    TextStyle textStyle(TextRole role, FontWeight weight = FontWeight.regular,
            FontStyle style = FontStyle.normal)
    {
        assert(font !is null, "dgui.theme: Theme has no font");
        TextStyle result;
        result.font = fontBook !is null ? fontBook.resolve(fontFamily, weight, style) : font;
        result.size = fontSize(role);
        result.weight = weight;
        result.style = style;
        return result;
    }
}

unittest
{
    auto dark = ColorScheme.dark();
    assert(dark.background != dark.onSurface);
    assert(dark.primary != dark.onPrimary);
    auto light = ColorScheme.light();
    assert(light.background != light.onSurface);
    assert(light.background.r > 0.9f);
    assert(dark.background.r < 0.1f);

    Theme theme;
    assert(theme.titleSize == 32);
    assert(theme.fontSize(TextRole.heading) == 20);
    assert(theme.fontSize(TextRole.caption) == 12);
    assert(theme.radius == 10);
    assert(theme.controlHeight == 40);
}
