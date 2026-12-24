/**
 * Minimal dgui application template: system font, shortcuts, file dialog,
 * close confirmation, title updates and resource lookup.
 */
module app;

import dgui;

final class MyApp : Component
{
    private Signal!int _count;
    private Signal!string _status;
    private string _title = "My app";

    this()
    {
        _count = new Signal!int(0);
        _status = new Signal!string("Ready");
    }

    override Widget build(BuildContext context)
    {
        const runtime = context.runtime;
        auto title = new Label("My app", TextRole.title);
        title.weight = FontWeight.bold;
        return new Padding(new Column([
            new Shortcut(Key.s, Modifiers(false, false, false, true), () {
                _status.value = "Saved";
            }, "save"),
            new Shortcut(Key.o, Modifiers(false, false, false, true), () {
                runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                    _status.value = paths.length > 0 ? "Opened " ~ paths[0] : "Cancelled";
                });
            }, "open"),
            title,
            new Label(format("Count: %d · %s", _count.value, _status.value),
                    TextRole.body),
            new Row([
                new Button("Increment", () {
                    _count.value = _count.value + 1;
                }, ButtonStyle.primary, "inc"),
                new Button("Open file", () {
                    runtime.openFileDialog("Open", "", [], false, (string[] paths) {
                        _status.value = paths.length > 0 ? "Opened " ~ paths[0] : "Cancelled";
                    }, "open-btn"),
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
