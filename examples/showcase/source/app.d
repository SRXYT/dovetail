/**
 * Interactive dgui showcase: every built-in widget, animations, a custom
 * widget, live theme switching, the debug overlay, and both renderer
 * backends in one scrollable dashboard.
 *
 * Run:
 *   cd examples/showcase
 *   dub run --compiler=ldc2
 *   dub run --compiler=ldc2 -- --backend=wgpu --debug
 *   dub run --compiler=ldc2 -- --light
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dgui;
import std.file : exists;
import std.format : format;
import std.math : PI, sin;
import std.stdio : stderr, writeln;
import std.string : startsWith;

private string findTestFont()
{
    foreach (candidate; [
        "tests/fonts/DejaVuSans.ttf", "../../tests/fonts/DejaVuSans.ttf"
    ])
    {
        if (exists(candidate))
            return candidate;
    }
    return null;
}

/**
 * Custom widget demonstrating the public measure/paint protocol: a themed
 * panel with a wave of dots and a travelling thumb driven by `phase` in
 * [0, 1].
 */
private final class PulseCanvas : CustomWidget
{
    private double _phase;

    this(double phase, string key = "")
    {
        super(key);
        _phase = phase;
    }

    override Size measure(Constraints constraints, Theme theme)
    {
        cast(void) theme;
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 320;
        return constraints.constrain(Size(width, 108));
    }

    override void paint(ref DisplayList list, Rect bounds, Theme theme)
    {
        const colors = theme.colors;
        list.fillRoundedRect(bounds, 14, Paint.solid(colors.surfaceVariant));
        list.strokeRoundedRect(bounds, 14, Paint.solid(colors.outline), 1);

        const double pad = 18;
        const double cy = bounds.y + bounds.height / 2;
        const double left = bounds.x + pad;
        const double right = bounds.x + bounds.width - pad;
        const double trackWidth = right - left;
        list.fillRoundedRect(Rect(left, cy - 2, trackWidth, 4), 2,
                Paint.solid(colors.outline.withAlpha(0.55f)));

        // Wave of dots that shifts with the animation phase.
        foreach (i; 0 .. 9)
        {
            const double fraction = cast(double) i / 8.0;
            const double x = left + trackWidth * fraction;
            const double wave = sin(_phase * 2 * PI + i * 0.8);
            const double radius = 3.5 + 1.8 * wave;
            const double y = cy + wave * (bounds.height * 0.24);
            const Color dot = i % 3 == 0 ? colors.onSurfaceVariant : colors.primary;
            list.fillRoundedRect(Rect(x - radius, y - radius, radius * 2,
                    radius * 2), radius, Paint.solid(dot.withAlpha(0.65f)));
        }

        // Travelling thumb with halo.
        const double cx = left + trackWidth * _phase;
        list.fillRoundedRect(Rect(cx - 18, cy - 18, 36, 36), 18,
                Paint.solid(colors.primary.withAlpha(0.22f)));
        list.fillRoundedRect(Rect(cx - 10, cy - 10, 20, 20), 10, Paint.solid(colors.primary));
        list.fillRoundedRect(Rect(cx - 4, cy - 4, 8, 8), 4, Paint.solid(colors.onPrimary));
    }
}

/// Paints the active theme's semantic colors as rounded swatches.
private final class PaletteSwatches : CustomWidget
{
    this(string key = "")
    {
        super(key);
    }

    override Size measure(Constraints constraints, Theme theme)
    {
        cast(void) theme;
        const double width = constraints.maxWidth != double.infinity ? constraints.maxWidth : 260;
        return constraints.constrain(Size(width, 42));
    }

    override void paint(ref DisplayList list, Rect bounds, Theme theme)
    {
        const Color[6] swatches = [
            theme.colors.background, theme.colors.surface,
            theme.colors.surfaceVariant, theme.colors.primary,
            theme.colors.error, theme.colors.onSurface
        ];
        const double gap = 8;
        const double gaps = gap * 5;
        const double width = (bounds.width - gaps) / swatches.length;
        foreach (i, c; swatches)
        {
            const Rect r = Rect(bounds.x + i * (width + gap), bounds.y, width, bounds.height);
            list.fillRoundedRect(r, 8, Paint.solid(c));
            list.strokeRoundedRect(r, 8, Paint.solid(theme.colors.outline), 1);
        }
    }
}

/**
 * Child component observing only the animation controller: its reactive
 * `value` read rebuilds just this subtree each frame.
 */
private final class PulsePanel : Component
{
    private AnimationController _controller;

    this(AnimationController controller, string key = "")
    {
        super(key);
        _controller = controller;
    }

    override Widget build(BuildContext context)
    {
        context.runtime.animate(_controller);
        const double value = _controller.value.value;
        const auto theme = context.theme;
        return new Column([
            new Row([
                new Expanded(new ProgressBar(value, 12)),
                new Padding(new Label(format("%.0f%%", value * 100),
                        TextRole.label, theme.colors.primary), Insets(8, 0, 0, 0))

            ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
            MainAxisSize.max), new SizedBox(0, 12), new PulseCanvas(value),
            new SizedBox(0, 8),
            new Label(format("AnimationController · Easing.easeInOutCubic · linear progress %.2f",
                    _controller.progress), TextRole.caption)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min);
    }
}

/// Root component holding all interactive state for the showcase.
private final class ShowcaseApp : Component
{
    private FontFace _font;
    private string _backend;
    private Signal!bool _dark;
    private Signal!bool _debug;
    private Signal!bool _notifications;
    private Signal!bool _pulseRunning;
    private Signal!string _name;
    private Signal!int _clicks;
    private Signal!double _manualProgress;
    private AnimationController _pulse;
    private UiRuntime _runtime;

    this(FontFace font, string backend, bool startDark, bool startDebug)
    {
        _font = font;
        _backend = backend;
        _dark = new Signal!bool(startDark);
        _debug = new Signal!bool(startDebug);
        _notifications = new Signal!bool(true);
        _pulseRunning = new Signal!bool(true);
        _name = new Signal!string("");
        _clicks = new Signal!int(0);
        _manualProgress = new Signal!double(0.35);

        _pulse = new AnimationController(2.4, Easing.easeInOutCubic);
        _pulse.onCompleted = () {
            if (_pulse.progress >= 1)
                _pulse.reverse();
            else
                _pulse.forward();
        };
        _pulse.forward();
    }

    private void toggleTheme()
    {
        const bool next = !_dark.value;
        _runtime.theme = next ? Theme.dark(_font) : Theme.light(_font);
        _dark.value = next;
    }

    private void toggleDebug()
    {
        const bool next = !_debug.value;
        _debug.value = next;
        _runtime.setDebugOverlay(next);
    }

    private void setNotifications(bool value)
    {
        _notifications.value = value;
    }

    private void setName(string value)
    {
        _name.value = value;
    }

    private void addClick()
    {
        _clicks.value = _clicks.value + 1;
    }

    private void resetClicks()
    {
        _clicks.value = 0;
    }

    private void adjustProgress(double delta)
    {
        double next = _manualProgress.value + delta;
        if (next < 0)
            next = 0;
        if (next > 1)
            next = 1;
        _manualProgress.value = next;
    }

    private void resetProgress()
    {
        _manualProgress.value = 0.35;
    }

    private void togglePulse()
    {
        if (_pulseRunning.value)
        {
            _pulse.stop();
            _pulseRunning.value = false;
        }
        else
        {
            _pulseRunning.value = true;
            if (_pulse.progress >= 1)
                _pulse.reverse();
            else
                _pulse.forward();
        }
    }

    private Widget card(const Theme theme, string title, string caption, Widget body)
    {
        const colors = theme.colors;
        return new Container(new Column([
            new Label(title, TextRole.heading), new SizedBox(0, 4),
            new Label(caption, TextRole.caption), new SizedBox(0, 12), body
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
            Insets.all(18), colors.surface, colors.outline.withAlpha(0.7f), 1, 16);
    }

    override Widget build(BuildContext context)
    {
        _runtime = context.runtime;
        const theme = context.theme;
        const colors = theme.colors;
        const bool dark = _dark.value;
        const bool debugOn = _debug.value;
        const bool notifications = _notifications.value;
        const bool pulseRunning = _pulseRunning.value;
        const string name = _name.value;
        const int clicks = _clicks.value;
        const double manual = _manualProgress.value;

        Widget header = new Row([
            new Expanded(new Column([
                new Row([
                    new Label("dgui", TextRole.title),
                    new Padding(new Container(new Label("showcase",
                            TextRole.caption), Insets(8, 4, 8, 4), colors.primary.withAlpha(0.18f),
                            colors.primary.withAlpha(0.45f), 1, 8), Insets(10, 6, 0, 0))
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
                MainAxisSize.min),
                new Label("Interactive tour of built-in widgets, animations, theming and custom drawing.",
                        TextRole.caption)
            ], 2, MainAxisAlignment.start, CrossAxisAlignment.start,
            MainAxisSize.min)),
            new Row([
                new Button(dark ? "Light theme" : "Dark theme", () {
                    toggleTheme();
                }, ButtonStyle.secondary, "theme"),
                new Button(debugOn ? "Hide debug" : "Show debug", () {
                    toggleDebug();
                }, ButtonStyle.secondary, "debug")
            ], 10, MainAxisAlignment.end, CrossAxisAlignment.center,
            MainAxisSize.min)
        ], 16, MainAxisAlignment.spaceBetween, CrossAxisAlignment.center, MainAxisSize.max);
        Widget controlsCard = card(theme, "Buttons & selection",
                "Primary, secondary and disabled buttons, clickable checkboxes, and reactive labels.",
                new Column([
                    new Row([
                        new Button("Primary", () { addClick(); },
                            ButtonStyle.primary, "btn-primary"),
                        new Button("Secondary", () { addClick(); },
                            ButtonStyle.secondary, "btn-secondary"),
                        new Button("Disabled", null, ButtonStyle.secondary, "btn-disabled")
                    ], 10, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min), new SizedBox(0, 14),
                    new Row([
                        new Label(format("Clicks: %d", clicks), TextRole.label),
                        new Button("Reset", () { resetClicks(); },
                            ButtonStyle.secondary, "reset-clicks")
                    ], 12, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min), new SizedBox(0, 14), new Divider(1),
                    new SizedBox(0, 12),
                    new Row([
                        new Checkbox("Notifications", notifications, (bool value) {
                            setNotifications(value);
                        }, "notifications"),
                        new Checkbox("", notifications, (bool value) {
                            setNotifications(value);
                        }, "bare-checkbox"),
                        new Label(notifications ? "enabled" : "disabled", TextRole.caption)
                    ], 14, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget inputCard = card(theme, "TextField",
                "Controlled input: edits call onChanged, the parent updates state and rebuilds.",
                new Column([
                    new TextField(name, "Type your name...", (string value) {
                        setName(value);
                    }, "name-input"), new SizedBox(0, 10),
                    new Label(name.length == 0 ? "Hello, stranger!" : format("Hello, %s!",
                        name), TextRole.body, colors.primary)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget pulseCard = card(theme, "Animation & custom widget",
                "An AnimationController drives a ProgressBar and CustomWidget.",
                new Column([
                    new PulsePanel(_pulse, "pulse-panel"), new SizedBox(0, 12),
                    new Row([
                        new Button(pulseRunning ? "Pause animation" : "Resume animation", () {
                            togglePulse();
                        }, ButtonStyle.primary, "toggle-pulse"),
                        new Label(pulseRunning
                            ? "App renders continuously while active" : "Paused: on-demand rendering",
                            TextRole.caption)
                    ], 12, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min), new SizedBox(0, 14), new Divider(1),
                    new SizedBox(0, 12),
                    new Row([
                        new Expanded(new Column([
                            new Label(format("Manual ProgressBar: %.0f%%", manual * 100),
                                TextRole.label), new SizedBox(0, 6),
                            new ProgressBar(manual, 10)
                        ], 0, MainAxisAlignment.start,
                        CrossAxisAlignment.stretch, MainAxisSize.min)),
                        new Button("-10%", () { adjustProgress(-0.1); },
                            ButtonStyle.secondary, "progress-down"),
                        new Button("+10%", () { adjustProgress(0.1); },
                            ButtonStyle.secondary, "progress-up"),
                        new Button("Reset", () { resetProgress(); },
                            ButtonStyle.secondary, "progress-reset")
                    ], 10, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget layoutCard = card(theme, "Layout primitives",
                "Expanded flex shares, a loose Stack, Align, Padding, SizedBox and Divider.",
                new Column([
                    new Row([
                        new Expanded(new Container(new Align(new Label("flex 1",
                            TextRole.caption), Alignment.center), Insets(10, 12, 10, 12),
                            colors.primary.withAlpha(0.22f), colors.primary.withAlpha(0.55f), 1, 10),
                            1),
                        new Expanded(new Container(new Align(new Label("flex 2",
                            TextRole.caption), Alignment.center), Insets(10, 12, 10, 12),
                            colors.primary.withAlpha(0.32f), colors.primary.withAlpha(0.65f), 1, 10),
                            2),
                        new Expanded(new Container(new Align(new Label("flex 1",
                            TextRole.caption), Alignment.center), Insets(10, 12, 10, 12),
                            colors.primary.withAlpha(0.22f), colors.primary.withAlpha(0.55f), 1, 10),
                            1)
                    ], 8, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max), new SizedBox(0, 14),
                    new Row([
                        new Stack([
                            new SizedBox(164, 104),
                            new Container(new Label("Stack layer 1", TextRole.caption,
                                colors.onPrimary), Insets(14, 10, 14, 10),
                                colors.primary.withAlpha(0.55f),
                                colors.primary.withAlpha(0.8f), 1, 12),
                            new Padding(new Container(new Label("layer 2",
                                TextRole.caption, colors.onPrimary), Insets(10, 5, 10, 5),
                                colors.error.withAlpha(0.75f), colors.error, 1, 8),
                                Insets(42, 42, 0, 0))
                        ], Alignment.center, StackFit.loose), new SizedBox(14, 0),
                        new Expanded(new Column([
                            new Label("Stack", TextRole.label),
                            new Label(
                                "Loose children overlay at the stack's alignment; the largest child sizes the stack.",
                                TextRole.caption), new SizedBox(0, 6),
                            new Label("SizedBox provides explicit gaps and spacer boxes.",
                                TextRole.caption)
                        ], 0, MainAxisAlignment.start,
                        CrossAxisAlignment.stretch, MainAxisSize.min))

                    ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget paletteCard = card(theme, "Theme tokens", dark
                ? "ColorScheme.dark() via UiRuntime.theme; toggled live from the header."
                : "ColorScheme.light() via UiRuntime.theme; toggled live from the header.",
                new Column([
            new PaletteSwatches("palette"), new SizedBox(0, 10),
            new Label("background · surface · variant · primary · error · onSurface",
                TextRole.caption)
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget[] chipWidgets;
        foreach (i; 0 .. 12)
        {
            const Color accent = i % 3 == 0 ? colors.primary : (i % 3 == 1
                    ? colors.error : colors.onSurfaceVariant);
            chipWidgets ~= new Container(new Label(format("Chip %02d", i + 1),
                    TextRole.caption), Insets(12, 6, 12, 6),
                    accent.withAlpha(0.18f), accent.withAlpha(0.55f), 1, 8);
        }
        Widget horizontalCard = card(theme, "ScrollView (horizontal)",
                "The row is wider than the pane and clipped to the viewport; scroll horizontally over it.",
                new ScrollView(new Row(chipWidgets, 8, MainAxisAlignment.start,
                    CrossAxisAlignment.center, MainAxisSize.min),
                    Axis.horizontal, null, "chip-scroll"));

        Widget[] listRows;
        foreach (i; 0 .. 24)
        {
            const Color rowColor = i % 2 == 0 ? colors.surfaceVariant
                : colors.surfaceVariant.withAlpha(0.55f);
            listRows ~= new Container(new Row([
                new Label(format("%02d", i + 1), TextRole.caption,
                        colors.onSurfaceVariant), new SizedBox(8, 0),
                new Expanded(new Label(format("Scrollable list item %d", i + 1),
                        TextRole.body)),
                new Container(new Label(i % 4 == 0 ? "new" : "ok",
                        TextRole.caption), Insets(6, 2, 6, 2), i % 4 == 0
                        ? colors.primary.withAlpha(0.25f) : colors.outline.withAlpha(0.35f),
                        Color(0, 0, 0, 0), 0, 6)
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
                Insets(10, 7, 10, 7), rowColor, Color(0, 0, 0, 0), 0, 8);
        }
        Widget listCard = card(theme, "ScrollView (vertical)",
                "The right pane scrolls vertically; the left pane scrolls independently.",
                new Column(listRows, 6, MainAxisAlignment.start,
                    CrossAxisAlignment.stretch, MainAxisSize.min));
        Widget mainColumn = new Column([
            controlsCard, inputCard, pulseCard, layoutCard
        ], 14, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min);
        Widget sideColumn = new Column([paletteCard, horizontalCard, listCard], 14,
                MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min);
        Widget footer = new Align(new Label(format(
                "Backend: %s · scroll either pane · Tab/Shift+Tab moves focus · Enter/Space activates controls",
                _backend), TextRole.caption), Alignment.center);
        return new Padding(new Column([
            header, new SizedBox(0, 12), new Divider(1), new SizedBox(0, 12),
            new Expanded(new Row([
                new Expanded(new ScrollView(mainColumn, Axis.vertical, null, "main-scroll"),
                        3),
                new Expanded(new ScrollView(sideColumn, Axis.vertical, null, "side-scroll"), 2)
            ], 18, MainAxisAlignment.start, CrossAxisAlignment.start,
            MainAxisSize.max)), new SizedBox(0, 10), footer
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max),
            Insets(24, 18, 24, 14));
    }
}

int main(string[] args)
{
    string backend = "cairo";
    bool showDebug;
    bool startLight;
    foreach (arg; args[1 .. $])
    {
        if (arg == "--debug")
            showDebug = true;
        else if (arg == "--light")
            startLight = true;
        else if (arg.startsWith("--backend="))
            backend = arg["--backend=".length .. $];
        else if (arg == "--help" || arg == "-h")
        {
            writeln("usage: showcase [--backend=cairo|wgpu] [--debug] [--light]");
            return 0;
        }
        else
        {
            stderr.writeln("unknown argument: ", arg);
            return 2;
        }
    }
    if (backend != "cairo" && backend != "wgpu")
    {
        stderr.writeln("showcase: unknown backend: ", backend, " (expected cairo or wgpu)");
        return 2;
    }
    const fontPath = findTestFont();
    if (fontPath is null)
    {
        stderr.writeln("showcase: could not find tests/fonts/DejaVuSans.ttf");
        return 1;
    }
    auto font = FontFace.load(fontPath);
    auto theme = startLight ? Theme.light(font) : Theme.dark(font);
    runApp(new ShowcaseApp(font, backend, !startLight, showDebug), theme,
            WindowSpec("dgui — widget showcase", 1080, 760), backend, true, showDebug);
    return 0;
}
