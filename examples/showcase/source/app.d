/**
 * Interactive dgui showcase: every built-in widget and view, animations,
 * custom widgets, images, virtualized lists/table, tabs/pages, split panes,
 * overlays (dialogs, drawer, tooltips, toasts, menus/dropdowns, context
 * menus), date/time pickers, theme switching, debug overlay, and both
 * renderer backends.
 *
 * Run:
 *   cd examples/showcase
 *   dub run --compiler=ldc2
 *   dub run --compiler=ldc2 -- --backend=wgpu --debug
 *   dub run --compiler=ldc2 -- --light
 *   dub run --compiler=ldc2 -- --theme=nord
 *   dub run --compiler=ldc2 -- --titlebar=system|overlay|none
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module app;

import dgui;
import std.algorithm : find, map;
import std.array : array;
import std.file : exists;
import std.format : format;
import std.math : PI, sin;
import std.stdio : stderr, writeln;
import std.string : startsWith;
import std.uni : icmp;

private string findAsset(string relative, string bundledName)
{
    foreach (candidate; [
        resourcePath(bundledName), relative, "../../" ~ relative
    ])
    {
        if (exists(candidate))
            return candidate;
    }
    return null;
}

/**
 * Custom widget demonstrating measure/paint: a themed panel with a wave of
 * dots and a travelling thumb driven by `phase` in [0, 1].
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
        return constraints.constrain(Size(width, 96));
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
        return constraints.constrain(Size(width, 40));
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

/// Child component observing only the animation controller.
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
                        TextRole.label, theme.colors.primary), Insets(8, 0, 0, 0)),



        ], 0, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
            new SizedBox(0, 10), new PulseCanvas(value), new SizedBox(0,
                    6), new Label(format("AnimationController · Easing.easeInOutCubic · progress %.2f",
                    _controller.progress), TextRole.caption),], 0, MainAxisAlignment.start,
            CrossAxisAlignment.stretch, MainAxisSize.min);
    }
}

/// State of one `TapCounter`, kept across parent rebuilds.
private final class TapCounterState
{
    Signal!int taps;

    this()
    {
        taps = new Signal!int(0);
    }
}

/// Self-contained counter. Its parent creates a new instance on every rebuild;
/// `BuildContext.state` keeps the taps.
private final class TapCounter : Component
{
    private string _name;
    private int _parentBuild;

    this(string name, int parentBuild, string key)
    {
        super(key);
        _name = name;
        _parentBuild = parentBuild;
    }

    override Widget build(BuildContext context)
    {
        auto taps = context.state(() => new TapCounterState()).taps;
        return new Row([
            new Button(format("Tap %s", _name), () { taps.value = taps.value + 1; },
                    ButtonStyle.secondary, "tap"),
            new Label(format("%d taps · instance %d", taps.value,
                    _parentBuild), TextRole.caption),
        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min);
    }
}

/// Root component holding the shared state of the showcase.
private final class ShowcaseApp : Component
{
    private Image _image;
    private string _backend;
    private string[] _tags;
    private ThemePreset[] _themes;
    private Signal!string _themeName;
    private Signal!bool _debug;
    private Signal!bool _notifications;
    private Signal!bool _emailUpdates;
    private Signal!bool _pulseRunning;
    private Signal!bool _drawerOpen;
    private Signal!bool _dialogOpen;
    private Signal!bool _toastVisible;
    private Signal!string _name;
    private Signal!string _email;
    private Signal!string _notes;
    private Signal!string _password;
    private Signal!string _role;
    private Signal!string _plan;
    private Signal!string _formMessage;
    private Signal!int _clicks;
    private Signal!int _tab;
    private Signal!int _page;
    private Signal!int _tag;
    private Signal!int _pageTaps;
    private Signal!double _manualProgress;
    private Signal!double _volume;
    private Signal!double _split;
    private Signal!double _spin;
    private Signal!bool _advancedOpen;
    private Signal!int _tileTaps;
    private AnimationController _pulse;
    private ScrollController _mainScroll;
    private ScrollController _sideScroll;
    private ScrollController _listScroll;
    private ScrollController _tableScroll;
    private FormController _form;
    private int _builds;
    private UiRuntime _runtime;

    this(Image image, string backend, string themeName, bool startDebug)
    {
        _image = image;
        _backend = backend;
        _tags = ["Controls", "Text", "Layout", "Data", "Overlays"];
        _themes = themePresets();
        _themeName = new Signal!string(themeName);
        _debug = new Signal!bool(startDebug);
        _notifications = new Signal!bool(true);
        _emailUpdates = new Signal!bool(false);
        _pulseRunning = new Signal!bool(true);
        _drawerOpen = new Signal!bool(false);
        _dialogOpen = new Signal!bool(false);
        _toastVisible = new Signal!bool(false);
        _name = new Signal!string("Ada Lovelace");
        _email = new Signal!string("ada@example.com");
        _notes = new Signal!string("Prefer dark mode");
        _password = new Signal!string("");
        _role = new Signal!string("Developer");
        _plan = new Signal!string("Pro");
        _formMessage = new Signal!string("");
        _clicks = new Signal!int(0);
        _tab = new Signal!int(0);
        _page = new Signal!int(0);
        _tag = new Signal!int(1);
        _pageTaps = new Signal!int(0);
        _manualProgress = new Signal!double(0.35);
        _volume = new Signal!double(40);
        _split = new Signal!double(0.45);
        _spin = new Signal!double(40);
        _advancedOpen = new Signal!bool(false);
        _tileTaps = new Signal!int(0);
        _mainScroll = new ScrollController();
        _sideScroll = new ScrollController();
        _listScroll = new ScrollController();
        _tableScroll = new ScrollController();
        _form = new FormController();
        _form.register("name", () => validateRequired(_name.value, "Name is required"));
        _form.register("email", () => validateEmail(_email.value));
        _form.register("notes", () => validateMinLength(_notes.value, 3,
                "Notes need at least 3 characters"));

        _pulse = new AnimationController(2.4, Easing.easeInOutCubic);
        _pulse.onCompleted = () {
            if (_pulse.progress >= 1)
                _pulse.reverse();
            else
                _pulse.forward();
        };
        _pulse.forward();
    }

    private void selectTheme(string name)
    {
        foreach (preset; _themes)
        {
            if (preset.name != name)
                continue;
            // Keeps the fonts; only the colors change.
            _runtime.theme = _runtime.theme.withColors(preset.colors);
            _themeName.value = name;
        }
    }

    private void toggleDebug()
    {
        const bool next = !_debug.value;
        _debug.value = next;
        _runtime.setDebugOverlay(next);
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

    private void adjustProgress(double delta)
    {
        double next = _manualProgress.value + delta;
        if (next < 0)
            next = 0;
        if (next > 1)
            next = 1;
        _manualProgress.value = next;
    }

    private void submitForm()
    {
        if (_form.validate())
            _formMessage.value = "Form validation passed";
        else
            _formMessage.value = _form.errors()[0];
    }

    private void resetForm()
    {
        _name.value = "Ada Lovelace";
        _email.value = "ada@example.com";
        _notes.value = "Prefer dark mode";
        _password.value = "";
        _formMessage.value = "";
        _toastVisible.value = true;
    }

    private Label boldLabel(string text, TextRole role)
    {
        auto label = new Label(text, role);
        label.weight = FontWeight.bold;
        return label;
    }

    private Widget essentialsCard(const Theme theme)
    {
        const colors = theme.colors;
        const bool open = _advancedOpen.value;
        const double spin = _spin.value;
        const int tileTaps = _tileTaps.value;
        return card(theme, "Essential kit",
                "Icons, list tiles, expansion sections, spin boxes, system fonts (bold headings) and undo/redo.",
                new Column([
                    new Row([
                        new Icon(IconName.search, 20, colors.onSurfaceVariant),
                        new Icon(IconName.check, 20, colors.primary),
                        new Icon(IconName.folder, 20, colors.onSurfaceVariant),
                        new Icon(IconName.file, 20, colors.onSurfaceVariant),
                        new Icon(IconName.info, 20, colors.onSurfaceVariant),
                        new Icon(IconName.warning, 20, colors.error),
                        new Label(format("ListTile taps: %d", tileTaps), TextRole.caption),



        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min), new SizedBox(0, 10),
            new ListTile("Recent document", "Edited just now", "L", ">", true, () {
                _tileTaps.value = _tileTaps.value + 1;
            }, "essentials-tile"), new ExpansionTile("Advanced settings",
                    new Row([
                        new Label("Opacity", TextRole.label), new SizedBox(8, 0),
                        new Expanded(new SpinBox(spin, 0, 100, 5, 0, (double v) {
                                _spin.value = v;
                            }, "essentials-spin")),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max), open, (bool v) {
            _advancedOpen.value = v;
        }, "Keyboard-adjustable numeric field", "essentials-expansion"), new SizedBox(0, 8),
            new Label("Right-click text fields for Cut/Copy/Paste/Undo/Redo; Ctrl/Cmd+Z and Shift+Z also work.",
                    TextRole.caption),], 0, MainAxisAlignment.start,
            CrossAxisAlignment.stretch, MainAxisSize.min));
    }

    private Widget card(const Theme theme, string title, string caption, Widget body)
    {
        const colors = theme.colors;
        auto heading = new Label(title, TextRole.heading);
        heading.weight = FontWeight.bold;
        return new Card(new Column([
            heading, new SizedBox(0, 4), new Label(caption, TextRole.caption),
            new SizedBox(0, 12), body,
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min),
            Insets.all(16), 16, colors.surface, colors.outline.withAlpha(0.7f));
    }

    private Widget tagChip(int index, string label, const Theme theme)
    {
        cast(void) theme;
        return new Chip(label, _tag.value == index, () { _tag.value = index; },
                format("tag-%d", index));
    }

    private Widget buildPage(int index, const Theme theme)
    {
        const colors = theme.colors;
        return new Container(new Column([
            new Label(format("Page %d", index + 1), TextRole.heading, Color(0, 0,
                    0, 0), format("page-label-%d", index)), new SizedBox(0, 6),
            new Label([
                "Tabs and PageView share one selection signal.",
                "Switch pages with the tab bar, drag, or arrow keys — wheel scrolls the page.",
                "Each page keeps its own widget subtree."
            ][index], TextRole.caption), new SizedBox(0, 12),
            new Button(format("Tap page %d", index + 1), () {
                _pageTaps.value = _pageTaps.value + 1;
            }, ButtonStyle.secondary, format("page-button-%d", index)),
            new SizedBox(0, 6),
            new Label(format("Page taps: %d", _pageTaps.value),
                    TextRole.caption, Color(0, 0, 0, 0), "page-taps"),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min),
            Insets.all(14), colors.surfaceVariant, colors.outline.withAlpha(0.6f), 1, 10);
    }

    private Widget virtualRow(int index, ColorScheme colors)
    {
        const Color rowColor = index % 2 == 0 ? colors.surfaceVariant
            : colors.surfaceVariant.withAlpha(0.55f);
        return new Container(new Row([
            new Label(format("%04d", index + 1), TextRole.caption,
                    colors.onSurfaceVariant), new SizedBox(8, 0),
            new Label(format("Virtual row %d", index + 1), TextRole.caption),
        ], 6, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
            Insets(8, 3, 8, 3), rowColor, Color(0, 0, 0, 0), 0, 6);
    }

    private Widget tableCell(int row, int col, ColorScheme colors)
    {
        if (col == 0)
            return new Label(format("Member %02d", row + 1), TextRole.caption);
        if (col == 1)
            return new Label(["Designer", "Developer", "Manager"][row % 3],
                    TextRole.caption, colors.onSurfaceVariant);
        return new Label(format("%d", 70 + (row * 7) % 30), TextRole.caption,
                colors.onSurfaceVariant);
    }

    private Widget drawerContent(const Theme theme)
    {
        const colors = theme.colors;
        return new Column([
            new Row([
                new Avatar("DG", 40, colors.primary, colors.onPrimary),
                new SizedBox(10, 0),
                new Column([
                    new Label("dgui", TextRole.heading),
                    new Label("Widget showcase", TextRole.caption),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.start,
                MainAxisSize.min),
            ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
            MainAxisSize.min), new SizedBox(0, 14), new Divider(1),
            new SizedBox(0, 12),
            new Label("Explore tabs, virtual lists, a table, a split pane, dialogs, tooltips and context menus.",
                    TextRole.body), new SizedBox(0, 12),
            new Wrap([
                new Chip("Drawer", true), new Chip("Modal overlay"),
                new Chip("Focus trap"),
            ], 6, 6), new SizedBox(0, 16), new Button("Close drawer", () {
                _drawerOpen.value = false;
            }, ButtonStyle.primary, "close-drawer"),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.max);
    }

    private Widget header(const Theme theme)
    {
        const colors = theme.colors;
        const bool debugOn = _debug.value;
        return new Row([
            new Button("Menu", () { _drawerOpen.value = true; }, ButtonStyle.secondary, "menu"),
            new SizedBox(10, 0),
            new Avatar("DG", 44, colors.primary, colors.onPrimary),
            new SizedBox(12, 0),
            new Expanded(new Column([
                new Row([
                    boldLabel("dgui showcase", TextRole.heading),
                    new Padding(new Badge("M7", colors.primary,
                            colors.onPrimary, "version-badge"), Insets(8, 6, 0, 0)),



            ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
            MainAxisSize.min),
            new Label("Widgets, overlays, virtual lists, images, pickers and custom drawing.",
                    TextRole.caption),
        ], 2, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min)),
            new Row([
                new DropdownButton(_themes.map!(preset => preset.name).array,
                        _themeName.value, (string name) { selectTheme(name); }, "Theme", "theme"),
                new Button(debugOn ? "Hide debug" : "Debug", () { toggleDebug(); },
                        ButtonStyle.secondary, "debug"), new Button("Alert", () {
                    _dialogOpen.value = true;
                }, ButtonStyle.secondary, "open-alert"), new Button("Toast", () {
                    _toastVisible.value = true;
                }, ButtonStyle.secondary, "open-toast"),
                new WindowControls("window-controls"),
        ], 8, MainAxisAlignment.end, CrossAxisAlignment.center, MainAxisSize.min),], 0,
            MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max);
    }

    private Widget controlsCard(const Theme theme)
    {
        const bool notifications = _notifications.value;
        const bool updates = _emailUpdates.value;
        const string role = _role.value;
        const string plan = _plan.value;
        const int clicks = _clicks.value;
        const double volume = _volume.value;
        Widget[] chips;
        foreach (i, tag; _tags)
            chips ~= tagChip(cast(int) i, tag, theme);
        return card(theme, "Buttons, selection controls & inputs",
                "Primary/secondary/disabled buttons, checkboxes, switch, radios, slider, chips and a dropdown.",
                new Column([
                    new Row([
                        new Button("Primary", () {
                            _clicks.value = _clicks.value + 1;
                        }, ButtonStyle.primary, "btn-primary"),
                        new Button("Secondary", () {
                            _clicks.value = _clicks.value + 1;
                        }, ButtonStyle.secondary, "btn-secondary"),
                        new Button("Disabled", null, ButtonStyle.secondary, "btn-disabled"),
                        new Label(format("Clicks: %d", clicks),
                            TextRole.label), new Button("Reset", () {
                            _clicks.value = 0;
                        }, ButtonStyle.secondary, "reset-clicks"),
                    ], 10, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min), new SizedBox(0, 14), new Divider(1),
                    new SizedBox(0, 12),
                    new Row([
                        new Checkbox("Notifications", notifications, (bool v) {
                            _notifications.value = v;
                        }, "notifications"),
                        new Switch("Email updates", updates, (bool v) {
                            _emailUpdates.value = v;
                        }, "updates"),
                        new Label(notifications
                            ? "notifications on" : "notifications off", TextRole.caption),



        ], 16, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max), new SizedBox(0, 10),
            new Row([
                new Label("Plan", TextRole.label),
                new RadioGroup!string(["Starter", "Pro", "Team"], plan, (string s) => s, (string s) {
                    _plan.value = s;
                }, Axis.horizontal, 12, "plan-group"),
        ], 14, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min), new SizedBox(0, 10),
            new Row([
                new Label("Volume", TextRole.label),
                new Expanded(new Slider(volume, 0, 100, 5, (double v) {
                        _volume.value = v;
                    }, "volume")),
                new Label(format("%.0f%%", volume), TextRole.caption, Color(0,
                        0, 0, 0), "volume-label"),
        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),
            new SizedBox(0, 10), new Wrap(chips, 6, 6), new SizedBox(0, 10),
            new Row([
                new DropdownButton(["Designer", "Developer", "Manager"], role, (string v) {
                    _role.value = v;
                }, "Pick role", "role-dropdown"),
                new Label(format("Role: %s", role), TextRole.caption, Color(0,
                    0, 0, 0), "role-label"),
        ], 12, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),], 0,
            MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
    }

    private Widget stateCard(const Theme theme)
    {
        return card(theme, "Persistent component state",
                "Every rebuild of this page creates new counters; context.state keeps their taps.",
                new Column([
                    new TapCounter("A", _builds, "counter-a"), new SizedBox(0, 8),
                    new TapCounter("B", _builds, "counter-b"), new SizedBox(0, 8),
                    new Label("Change any control above: the instance number moves on, the taps stay.",
                        TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min));
    }

    private Widget inputCard(const Theme theme)
    {
        const colors = theme.colors;
        auto nameField = new TextField(_name.value, "Your name", (string v) {
            _name.value = v;
        }, "name-input");
        nameField.helperText = "Display name";
        nameField.validator = (string v) => validateRequired(v, "Name is required");
        auto emailField = new TextField(_email.value, "name@example.com", (string v) {
            _email.value = v;
        }, "email-input");
        emailField.helperText = "Work email";
        emailField.validator = (string v) => validateEmail(v);
        auto passwordField = new TextField(_password.value, "Password", (string v) {
            _password.value = v;
        }, "password-input");
        passwordField.obscure = true;
        passwordField.helperText = "Obscured input";
        auto notesArea = new TextArea(_notes.value, "Notes...", (string v) {
            _notes.value = v;
        }, "notes-area", 64, 110);
        notesArea.helperText = "Notes (min 3 characters)";
        notesArea.validator = (string v) => validateMinLength(v, 3,
                "Notes need at least 3 characters");
        Widget body = new Form(new Column([
            nameField, new SizedBox(0, 10), emailField, new SizedBox(0, 10),
            passwordField, new SizedBox(0, 10), notesArea, new SizedBox(0, 12),
            new Row([
                new Button("Validate form", () { submitForm(); },
                        ButtonStyle.primary, "validate-form"),
                new Button("Reset", () { resetForm(); }, ButtonStyle.secondary, "reset-form"),
                new Label(_formMessage.value, TextRole.caption, colors.primary, "form-message"),



        ], 10, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),], 0,
            MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min), _form, "form");
        return card(theme, "TextField, TextArea & form validation",
                "Controlled fields with selection/clipboard, obscured passwords, helper text and validator errors.",
                body);
    }

    private Widget pulseCard(const Theme theme)
    {
        const bool pulseRunning = _pulseRunning.value;
        const double manual = _manualProgress.value;
        return card(theme, "Animation & custom widget",
                "An AnimationController drives a ProgressBar and CustomWidget; the manual bar is plain state.",
                new Column([
                    new PulsePanel(_pulse, "pulse-panel"), new SizedBox(0, 10),
                    new Row([
                        new Button(pulseRunning ? "Pause animation" : "Resume animation", () {
                            togglePulse();
                        }, ButtonStyle.primary, "toggle-pulse"),
                        new Label(pulseRunning
                            ? "Continuous frames while active" : "Paused: on-demand rendering",
                            TextRole.caption),
                    ], 12, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min), new SizedBox(0, 12), new Divider(1),
                    new SizedBox(0, 10),
                    new Row([
                        new Expanded(new Column([
                            new Label(format("Manual ProgressBar: %.0f%%", manual * 100),
                                TextRole.label), new SizedBox(0, 6),
                            new ProgressBar(manual, 10),
                        ], 0, MainAxisAlignment.start,
                        CrossAxisAlignment.stretch, MainAxisSize.min)),
                        new Button("-10%", () { adjustProgress(-0.1); },
                            ButtonStyle.secondary, "progress-down"),
                        new Button("+10%", () { adjustProgress(0.1); },
                            ButtonStyle.secondary, "progress-up"),
                        new Button("Reset", () { _manualProgress.value = 0.35; },
                            ButtonStyle.secondary, "progress-reset"),
                    ], 10, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
    }

    private Widget layoutCard(const Theme theme)
    {
        const colors = theme.colors;
        Widget gridCell(string title) => new Container(new Align(new Label(title,
                TextRole.caption), Alignment.center), Insets(10, 12, 10, 12),
                colors.primary.withAlpha(0.22f), colors.primary.withAlpha(0.55f), 1, 10);
        return card(theme, "Layout primitives",
                "Expanded, Grid, Stack, Align, Container, SizedBox, ConstrainedBox, AspectRatio, Spacer, Divider, Wrap",
                new Column([
                    new Row([
                        new Expanded(gridCell("flex 1"), 1),
                        new Expanded(gridCell("flex 2"), 2),
                        new Expanded(gridCell("flex 1"), 1), new Spacer(1),
                    ], 8, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.max), new SizedBox(0, 10),
                    new Grid([
                        gridCell("Grid 1"), gridCell("Grid 2"), gridCell("Grid 3"),



        ], 3, 8, 8), new SizedBox(0, 12), new Row([
            new Stack([
                new SizedBox(150, 96),
                new Container(new Label("Stack layer 1", TextRole.caption,
                        colors.onPrimary), Insets(14, 10, 14, 10),
                        colors.primary.withAlpha(0.55f), colors.primary.withAlpha(0.8f), 1, 12),
                new Padding(new Container(new Label("layer 2", TextRole.caption,
                        colors.onPrimary), Insets(10, 5, 10, 5),
                        colors.error.withAlpha(0.75f), colors.error, 1, 8), Insets(42, 42, 0, 0)),



        ], Alignment.center, StackFit.loose), new SizedBox(12, 0),
            new Expanded(new Column([
                new Label("Stack, AspectRatio & ConstrainedBox", TextRole.label),
                new SizedBox(0, 8),
                new Row([
                    new SizedBox(new AspectRatio(new Container(new Align(new Label("2:1",
                            TextRole.caption), Alignment.center), Insets.all(4),
                            colors.surfaceVariant, colors.outline, 1, 8), 2.0, "ratio-content"),
                            96, 0, "ratio-box"), new SizedBox(8, 0),
                    new ConstrainedBox(new Padding(new Label("ConstrainedBox max width 180",
                            TextRole.caption), Insets.all(8)), 0, 180, 0,
                            double.infinity, "constrained-label"),
                ], 0, MainAxisAlignment.start, CrossAxisAlignment.center,
                MainAxisSize.min), new SizedBox(0, 6),
                new Label("Spacer and SizedBox add flexible or fixed gaps.", TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min)),], 0,
            MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.max),], 0,
            MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
    }

    private Widget tabsCard(const Theme theme)
    {
        const int tab = _tab.value;
        const int page = _page.value;
        return card(theme, "Tabs & PageView",
                "Sync a TabBar with a PageView; only the current page receives pointer input; wheel scrolls the page.",
                new Column([
                    new TabBar(["Overview", "Activity", "Settings"], tab, (int i) {
                        _tab.value = i;
                        _page.value = i;
                    }, "tabs"), new SizedBox(0, 10),
                    new SizedBox(new PageView([
                        buildPage(0, theme), buildPage(1, theme),
                        buildPage(2, theme),
                    ], page, Axis.horizontal, (int i) {
                        _page.value = i;
                        _tab.value = i;
                    }, "pages"), 0, 148, "pages-frame"),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));
    }

    private Widget splitCard(const Theme theme)
    {
        const colors = theme.colors;
        Widget pane(string title, string caption) => new Container(new Column([
            new Label(title, TextRole.label), new SizedBox(0, 4),
            new Label(caption, TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min),
            Insets.all(10), colors.surfaceVariant, colors.outline.withAlpha(0.5f), 1, 10);
        return card(theme, "SplitPane", "Drag the divider or focus it and use arrow keys to resize the panes.",
                new SizedBox(new SplitPane(pane("Left pane",
                    "Drag or use arrow keys"), pane("Right pane", format("Ratio: %.2f",
                    _split.value)), Axis.horizontal, _split.value, 60, 60, 8, (double ratio) {
                        _split.value = ratio;
                    }, "split-demo"), 0, 150, "split-frame"));
    }

    private Widget sideColumn(const Theme theme)
    {
        const colors = theme.colors;
        Widget paletteCard = card(theme, "Theme tokens",
                _themeName.value ~ " theme; pick another one in the title bar.",
                new Column([
                    new PaletteSwatches("palette"), new SizedBox(0, 8),
                    new Label("background · surface · variant · primary · error · onSurface",
                        TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));

        Widget imageCard = card(theme, "Image decoding & ImageView",
                "stb_image decodes PNG/JPEG/BMP; ImageView uploads once and fits into its box.",
                new Column([
                    new SizedBox(new ImageView(_image, ImageFit.contain, 0, 0,
                        "showcase-image"), 0, 118, "image-frame"),
                    new SizedBox(0, 6),
                    new Label("tests/golden/shapes.png rendered with ImageFit.contain",
                        TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min));

        Widget listCard = card(theme, "ListView & Scrollbar",
                "1,000 rows virtualized: only visible rows plus overscan mount.",
                new Column([
                    new SizedBox(new Row([
                        new Expanded(new ListView(1000, (int i) => virtualRow(i,
                            colors), 30, Axis.vertical, _listScroll, 2, "demo-list")),
                        new Scrollbar(_listScroll, Axis.vertical, 10, 26, "list-bar"),



        ], 4, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.max),
            0, 170, "list-frame"), new SizedBox(0, 6),
            new Label("Built rows are recycled while scrolling; drag the scrollbar.",
                    TextRole.caption),], 0, MainAxisAlignment.start,
            CrossAxisAlignment.stretch, MainAxisSize.min));

        Widget tableCard = card(theme, "Table", "Fixed header with a virtualized, scrollable body.",
                new SizedBox(new Table(["Name", "Role", "Score"], 40, (int r,
                    int c) => tableCell(r, c, colors), [2.0, 1.2, 0.8], 30, 36,
                    8, _tableScroll, "demo-table"), 0, 196, "table-frame"));

        Widget contextCard = card(theme, "ContextMenuRegion",
                "Right-click the panel to open a PopupMenu at the pointer.",
                new ContextMenuRegion(new Container(new Column([
                    new Label("Right-click me", TextRole.label), new SizedBox(0, 4),
                    new Label("Copy name, show a toast, or reset the form.", TextRole.caption),
        ], 0, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.min),
            Insets.all(12), colors.surfaceVariant, colors.outline.withAlpha(0.6f), 1, 10),
            [
                PopupMenuItem("Copy name", () {
                    _runtime.setClipboardText(_name.value);
                    _toastVisible.value = true;
                }), PopupMenuItem("Show toast", () { _toastVisible.value = true; }),
                PopupMenuItem("Reset form", () { resetForm(); }),
                PopupMenuItem("Disabled item", null, false),
        ], "context-region"));

        Widget scrollHint = card(theme, "Horizontal ScrollView", "Scroll the chip strip horizontally.",
                new ScrollView(new Row([
                    new Chip("Chip 01"), new Chip("Chip 02"), new Chip("Chip 03"),
                    new Chip("Chip 04"), new Chip("Chip 05"), new Chip("Chip 06"),
                    new Chip("Chip 07"), new Chip("Chip 08"),
                    new Chip("Chip 09"), new Chip("Chip 10"),
        ], 8, MainAxisAlignment.start, CrossAxisAlignment.center, MainAxisSize.min),
            Axis.horizontal, null, "chip-scroll"));

        return new Column([
            essentialsCard(theme), paletteCard, imageCard, listCard, tableCard,
            contextCard, scrollHint,
        ], 14, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min);
    }

    override Widget build(BuildContext context)
    {
        _runtime = context.runtime;
        _builds++;
        const theme = context.theme;
        const bool drawerOpen = _drawerOpen.value;
        const bool dialogOpen = _dialogOpen.value;
        const bool toastVisible = _toastVisible.value;

        Widget main = new Column([
            controlsCard(theme), stateCard(theme), inputCard(theme),
            pulseCard(theme), layoutCard(theme), tabsCard(theme), splitCard(theme),
        ], 14, MainAxisAlignment.start, CrossAxisAlignment.stretch, MainAxisSize.min);
        Widget side = sideColumn(theme);
        Widget footer = new Align(new Label(format(
                "Backend: %s · scroll panes independently · Tab moves focus · Enter/Space activates",
                _backend), TextRole.caption), Alignment.center);

        Widget[] children = [
            new TitleBar(header(theme), 64, Insets(20, 0, 20, 0)), new Divider(1),
            new Expanded(new Padding(new Row([
                new Expanded(new Row([
                    new Expanded(new ScrollView(main, Axis.vertical, _mainScroll, "main-scroll")),
                    new Scrollbar(_mainScroll, Axis.vertical, 10, 28, "main-bar"),



            ], 4, MainAxisAlignment.start, CrossAxisAlignment.start,
            MainAxisSize.max), 3),
            new Expanded(new Row([
                new Expanded(new ScrollView(side, Axis.vertical, _sideScroll, "side-scroll")),
                new Scrollbar(_sideScroll, Axis.vertical, 10, 28, "side-bar"),
            ], 4, MainAxisAlignment.start, CrossAxisAlignment.start,
            MainAxisSize.max), 2),
        ], 14, MainAxisAlignment.start, CrossAxisAlignment.start, MainAxisSize.max),
            Insets(20, 12, 20, 0))), new SizedBox(0, 10), footer,];
        if (drawerOpen)
            children ~= new Drawer(drawerContent(theme), true, () {
                _drawerOpen.value = false;
            }, 300, "showcase-drawer");
        if (dialogOpen)
            children ~= new AlertDialog("Modal alert",
                    "Overlays paint above the UI, trap focus, dim the background, and dismiss via Escape or barrier.",
                    [
                        new Button("Cancel", () { _dialogOpen.value = false; },
                            ButtonStyle.secondary, "dialog-cancel"),
                        new Button("Nice!", () { _dialogOpen.value = false; },
                            ButtonStyle.primary, "dialog-ok"),
        ], () { _dialogOpen.value = false; }, true, true, "showcase-dialog");
        if (toastVisible)
            children ~= new Toast("Saved successfully", 2.0, () {
                _toastVisible.value = false;
            }, "showcase-toast");

        return new Padding(new Column(children, 0, MainAxisAlignment.start,
                CrossAxisAlignment.stretch, MainAxisSize.max), Insets(0, 0, 0, 12));
    }
}

int main(string[] args)
{
    string backend = "cairo";
    bool showDebug;
    string themeName = "Dark";
    TitleBarStyle titleBar = TitleBarStyle.overlay;
    foreach (arg; args[1 .. $])
    {
        if (arg == "--debug")
            showDebug = true;
        else if (arg == "--light")
            themeName = "Light";
        else if (arg.startsWith("--theme="))
            themeName = arg["--theme=".length .. $];
        else if (arg.startsWith("--backend="))
            backend = arg["--backend=".length .. $];
        else if (arg == "--titlebar=system")
            titleBar = TitleBarStyle.system;
        else if (arg == "--titlebar=overlay")
            titleBar = TitleBarStyle.overlay;
        else if (arg == "--titlebar=none")
            titleBar = TitleBarStyle.none;
        else if (arg == "--help" || arg == "-h")
        {
            writeln("usage: showcase [--backend=cairo|wgpu] [--debug] [--light] [--theme=NAME]"
                    ~ " [--titlebar=system|overlay|none]");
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
    const matches = themePresets().find!(preset => icmp(preset.name, themeName) == 0);
    if (matches.length == 0)
    {
        stderr.writefln("showcase: unknown theme: %s (expected one of: %-(%s, %))",
                themeName, themePresets().map!(preset => preset.name));
        return 2;
    }
    const fontPath = findAsset("tests/fonts/DejaVuSans.ttf", "DejaVuSans.ttf");
    if (fontPath is null)
    {
        stderr.writeln("showcase: could not find tests/fonts/DejaVuSans.ttf");
        return 1;
    }
    const imagePath = findAsset("tests/golden/shapes.png", "shapes.png");
    if (imagePath is null)
    {
        stderr.writeln("showcase: could not find tests/golden/shapes.png");
        return 1;
    }
    auto font = FontFace.load(fontPath);
    auto image = loadImage(imagePath);
    auto book = FontBook.system();
    Theme theme;
    if (book.hasFamily("system"))
        theme = Theme.dark(book, "system");
    else
        theme = Theme.dark(font);
    theme = theme.withColors(matches[0].colors);
    auto window = WindowSpec("dgui — widget showcase", 1160, 820);
    window.titleBar = titleBar;
    runApp(new ShowcaseApp(image, backend, matches[0].name, showDebug), theme,
            window, backend, true, showDebug);
    return 0;
}
