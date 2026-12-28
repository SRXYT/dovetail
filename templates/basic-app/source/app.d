/**
 * Minimal Dovetail application template: system font, shortcuts, file dialog,
 * close confirmation, title updates and resource lookup.
 */
module app;

import dovetail;
import std.format : format;

/// State kept across rebuilds by `BuildContext.state`.
final class MyAppState
{
    Signal!int count;
    Signal!string status;

    this()
    {
        count = new Signal!int(0);
        status = new Signal!string("Ready");
    }
}

final class MyApp : Component
{
    override Widget build(BuildContext context)
    {
        auto state = context.state(() => new MyAppState());
        auto runtime = context.runtime;
        auto title = new Label("My app", TextRole.title);
        title.weight = FontWeight.bold;
        return new Padding(new Column([
            new Shortcut(Key.s, Modifiers(false, false, false, true), () {
                state.status.value = "Saved";
            }, "save"),
            new Shortcut(Key.o, Modifiers(false, false, false, true), () {
                runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                    state.status.value = paths.length > 0 ? "Opened " ~ paths[0] : "Cancelled";
                });
            }, "open"),
            title,
            new Label(format("Count: %d · %s", state.count.value, state.status.value),
                    TextRole.body),
            new Row([
                new Button("Increment", () {
                    state.count.value = state.count.value + 1;
                }, ButtonStyle.primary, "inc"),
                new Button("Open file", () {
                    runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                        state.status.value = paths.length > 0 ? "Opened " ~ paths[0] : "Cancelled";
                    });
                }, ButtonStyle.secondary, "open-btn"),
            ], 8, MainAxisAlignment.start, CrossAxisAlignment.center,
                    MainAxisSize.min),
        ], 12, MainAxisAlignment.start, CrossAxisAlignment.start,
                MainAxisSize.min), Insets.all(24));
    }
}

int main(string[] args)
{
    auto book = FontBook.system();
    Theme theme = book.hasFamily("system") ? Theme.dark(book, "system")
        : Theme.dark(FontFace.load(resourcePath("fonts/DejaVuSans.ttf")));
    return runApp(new MyApp(), theme, WindowSpec("My app", 720, 480),
            "cairo", true, false);
}
