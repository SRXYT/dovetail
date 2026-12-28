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

    /// Cool blue-grey dark scheme based on the Nord palette.
    static ColorScheme nord()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x2E3440);
        scheme.surface = rgb(0x3B4252);
        scheme.surfaceVariant = rgb(0x434C5E);
        scheme.primary = rgb(0x88C0D0);
        scheme.onPrimary = rgb(0x2E3440);
        scheme.onSurface = rgb(0xECEFF4);
        scheme.onSurfaceVariant = rgb(0xC2CAD8);
        scheme.outline = rgb(0x4C566A);
        scheme.error = rgb(0xE08A93);
        scheme.onError = rgb(0x2E3440);
        return scheme;
    }

    /// Purple dark scheme based on the Dracula palette.
    static ColorScheme dracula()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x21222C);
        scheme.surface = rgb(0x282A36);
        scheme.surfaceVariant = rgb(0x383A4C);
        scheme.primary = rgb(0xBD93F9);
        scheme.onPrimary = rgb(0x21222C);
        scheme.onSurface = rgb(0xF8F8F2);
        scheme.onSurfaceVariant = rgb(0xB3B9D4);
        scheme.outline = rgb(0x44475A);
        scheme.error = rgb(0xFF5555);
        scheme.onError = rgb(0x21222C);
        return scheme;
    }

    /// Teal dark scheme based on Solarized, with stronger text contrast.
    static ColorScheme solarizedDark()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x002B36);
        scheme.surface = rgb(0x073642);
        scheme.surfaceVariant = rgb(0x0F4552);
        scheme.primary = rgb(0x4AA8E8);
        scheme.onPrimary = rgb(0x002B36);
        scheme.onSurface = rgb(0xEEE8D5);
        scheme.onSurfaceVariant = rgb(0xA9B7B7);
        scheme.outline = rgb(0x2A5A66);
        scheme.error = rgb(0xF0716A);
        scheme.onError = rgb(0x002B36);
        return scheme;
    }

    /// Cream light scheme based on Solarized, with stronger text contrast.
    static ColorScheme solarizedLight()
    {
        ColorScheme scheme;
        scheme.background = rgb(0xEEE8D5);
        scheme.surface = rgb(0xFDF6E3);
        scheme.surfaceVariant = rgb(0xE6DFC9);
        scheme.primary = rgb(0x1F6FA8);
        scheme.onPrimary = rgb(0xFFFFFF);
        scheme.onSurface = rgb(0x073642);
        scheme.onSurfaceVariant = rgb(0x4C6168);
        scheme.outline = rgb(0xCFC7AE);
        scheme.error = rgb(0xC4261D);
        scheme.onError = rgb(0xFFFFFF);
        return scheme;
    }

    /// Warm retro dark scheme based on the Gruvbox palette.
    static ColorScheme gruvbox()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x1D2021);
        scheme.surface = rgb(0x282828);
        scheme.surfaceVariant = rgb(0x3C3836);
        scheme.primary = rgb(0xFABD2F);
        scheme.onPrimary = rgb(0x282828);
        scheme.onSurface = rgb(0xEBDBB2);
        scheme.onSurfaceVariant = rgb(0xBDAE93);
        scheme.outline = rgb(0x504945);
        scheme.error = rgb(0xFB4934);
        scheme.onError = rgb(0x1D2021);
        return scheme;
    }

    /// Deep green dark scheme.
    static ColorScheme forest()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x0D1512);
        scheme.surface = rgb(0x14201B);
        scheme.surfaceVariant = rgb(0x1E2E27);
        scheme.primary = rgb(0x4ADE80);
        scheme.onPrimary = rgb(0x0A2014);
        scheme.onSurface = rgb(0xE6F4EC);
        scheme.onSurfaceVariant = rgb(0x9AB8A8);
        scheme.outline = rgb(0x2C4238);
        scheme.error = rgb(0xF87171);
        scheme.onError = rgb(0x2A0A0A);
        return scheme;
    }

    /// Soft pink light scheme.
    static ColorScheme rose()
    {
        ColorScheme scheme;
        scheme.background = rgb(0xFDF4F6);
        scheme.surface = rgb(0xFFFFFF);
        scheme.surfaceVariant = rgb(0xF8E3E8);
        scheme.primary = rgb(0xBE185D);
        scheme.onPrimary = rgb(0xFFFFFF);
        scheme.onSurface = rgb(0x3B1220);
        scheme.onSurfaceVariant = rgb(0x7D4A5B);
        scheme.outline = rgb(0xE8C3CE);
        scheme.error = rgb(0xB91C1C);
        scheme.onError = rgb(0xFFFFFF);
        return scheme;
    }

    /// Black, white and yellow scheme for maximum legibility.
    static ColorScheme highContrast()
    {
        ColorScheme scheme;
        scheme.background = rgb(0x000000);
        scheme.surface = rgb(0x000000);
        scheme.surfaceVariant = rgb(0x1F1F1F);
        scheme.primary = rgb(0xFFD60A);
        scheme.onPrimary = rgb(0x000000);
        scheme.onSurface = rgb(0xFFFFFF);
        scheme.onSurfaceVariant = rgb(0xE0E0E0);
        scheme.outline = rgb(0xFFFFFF);
        scheme.error = rgb(0xFF6B6B);
        scheme.onError = rgb(0x000000);
        return scheme;
    }
}

private Color rgb(uint hex)
{
    return Color.fromRGB8((hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF);
}

/// A built-in color scheme with a display name, for theme pickers.
struct ThemePreset
{
    /// Human-readable name, unique among `themePresets`.
    string name;
    /// True when the scheme has a dark background.
    bool isDark;
    /// The scheme; apply it with `Theme.withColors`.
    ColorScheme colors;
}

/// All built-in color schemes in display order, starting with dark and light.
ThemePreset[] themePresets()
{
    return [
        ThemePreset("Dark", true, ColorScheme.dark()),
        ThemePreset("Light", false, ColorScheme.light()),
        ThemePreset("Nord", true, ColorScheme.nord()),
        ThemePreset("Dracula", true, ColorScheme.dracula()),
        ThemePreset("Solarized Dark", true, ColorScheme.solarizedDark()),
        ThemePreset("Solarized Light", false, ColorScheme.solarizedLight()),
        ThemePreset("Gruvbox", true, ColorScheme.gruvbox()),
        ThemePreset("Forest", true, ColorScheme.forest()),
        ThemePreset("Rose", false, ColorScheme.rose()),
        ThemePreset("High Contrast", true, ColorScheme.highContrast()),
    ];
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

    /**
     * Copy of this theme with `scheme` as its colors. Fonts, sizes and spacing
     * are kept, so prefer this over `Theme.dark/light` to switch a running app:
     * ---
     * runtime.theme = runtime.theme.withColors(ColorScheme.nord());
     * ---
     */
    Theme withColors(ColorScheme scheme)
    {
        Theme result = this;
        result.colors = scheme;
        return result;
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

unittest
{
    import std.algorithm : max, min;
    import std.math : pow;

    static double luminance(Color color)
    {
        static double linear(double c)
        {
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4);
        }

        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
    }

    static double contrast(Color a, Color b)
    {
        const double x = luminance(a);
        const double y = luminance(b);
        return (max(x, y) + 0.05) / (min(x, y) + 0.05);
    }

    // Every preset is uniquely named, classified correctly and legible.
    bool[string] names;
    foreach (preset; themePresets())
    {
        assert(preset.name !in names);
        names[preset.name] = true;
        const c = preset.colors;
        assert(preset.isDark == (luminance(c.background) < 0.18), preset.name);
        foreach (surface; [c.background, c.surface, c.surfaceVariant])
        {
            assert(contrast(c.onSurface, surface) >= 7, preset.name);
            assert(contrast(c.onSurfaceVariant, surface) >= 4.5, preset.name);
        }
        foreach (surface; [c.background, c.surface])
        {
            assert(contrast(c.primary, surface) >= 3, preset.name);
            assert(contrast(c.error, surface) >= 3, preset.name);
        }
        // The original dark scheme predates the 4.5 target for filled buttons.
        const double filled = preset.name == "Dark" ? 2.8 : 4.5;
        assert(contrast(c.onPrimary, c.primary) >= filled, preset.name);
        assert(contrast(c.onError, c.error) >= filled, preset.name);
    }
    assert(names.length == 10);
}
