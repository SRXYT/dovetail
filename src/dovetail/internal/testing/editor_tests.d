/**
 * Headless tests for what a text editor needs: `TextController`, undo steps,
 * movement keys, the editor options of `TextArea`, and `MenuButton`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.internal.testing.editor_tests;

version (unittest)
{
    import dovetail;
    import dovetail.internal.testing.scenes : testTheme;
    import std.algorithm : count;

    private enum Modifiers shift = Modifiers(true, false, false, false);
    private enum Modifiers ctrl = Modifiers(false, true, false, false);
    private enum Modifiers alt = Modifiers(false, false, true, false);
    private enum Modifiers meta = Modifiers(false, false, false, true);

    /// Shows one of two text areas, each with a controller of its own.
    private final class Tabs : Component
    {
        Signal!int active;
        Signal!string[2] texts;
        TextController[2] controllers;
        /// Changes the options of each area.
        void delegate(TextArea) configure;

        this(string first, string second)
        {
            active = new Signal!int(0);
            foreach (i, text; [first, second])
            {
                texts[i] = new Signal!string(text);
                controllers[i] = new TextController();
            }
        }

        @property string text()
        {
            return texts[active.value].value;
        }

        @property TextController controller()
        {
            return controllers[active.value];
        }

        override Widget build(BuildContext context)
        {
            cast(void) context;
            const int index = active.value;
            auto area = new TextArea(texts[index].value, "", (string value) {
                texts[index].value = value;
            });
            area.controller = controllers[index];
            if (configure !is null)
                configure(area);
            return area;
        }
    }

    unittest
    {
        // The controller selects, edits, and keeps the history of hidden texts.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto tabs = new Tabs("one two", "other");
        auto controller = tabs.controllers[0];
        int moves;
        controller.onSelectionChanged = () { moves++; };
        controller.undo();
        controller.select(4, 7);
        controller.focus();
        assert(controller.selection == TextSelection(4, 7) && moves == 1);
        tester.pumpWidget(tabs);
        assert(cast(TextArea) tester.focusedWidget !is null, "focus waits for the input");
        assert(controller.selection == TextSelection(4, 7));

        tester.typeText("x");
        tester.pump();
        assert(tabs.text == "one x" && controller.canUndo && moves > 1);
        controller.replaceSelection("yz");
        tester.pump();
        assert(tabs.text == "one xyz" && controller.selection == TextSelection(7, 7));

        tabs.active.value = 1;
        tester.pump();
        assert(tabs.controller.selection == TextSelection(0, 0) && !tabs.controller.canUndo);
        controller.undo();
        assert(controller.canUndo, "a hidden text is not edited");
        tabs.active.value = 0;
        tester.pump();
        assert(controller.selection == TextSelection(7, 7));
        controller.undo();
        tester.pump();
        assert(tabs.text == "one x");
        controller.undo();
        tester.pump();
        assert(tabs.text == "one two" && controller.selection == TextSelection(4, 7));
        controller.redo();
        controller.redo();
        tester.pump();
        assert(tabs.text == "one xyz" && !controller.canRedo);

        controller.selectAll();
        controller.cut();
        tester.pump();
        assert(tabs.text == "" && tester.runtime.clipboardText == "one xyz");
        controller.paste();
        controller.selectAll();
        controller.copy();
        tester.pump();
        assert(tabs.text == "one xyz");

        // A new text from the application drops the history.
        tabs.texts[0].value = "new";
        tester.pump();
        assert(!controller.canUndo && controller.selection.end <= 3);
    }

    unittest
    {
        // Typing is undone word by word; moving the caret starts a new step.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto tabs = new Tabs("", "");
        tabs.controllers[0].focus();
        tester.pumpWidget(tabs);
        foreach (c; "ab cd")
            tester.typeText([c]);
        tester.pump();
        tabs.controller.undo();
        assert(tabs.text == "ab ");
        tabs.controller.undo();
        assert(tabs.text == "" && !tabs.controller.canUndo);
        tabs.controller.redo();
        assert(tabs.text == "ab ");
        tester.typeText("x");
        tester.pressKey(Key.left);
        tester.pressKey(Key.right);
        tester.typeText("y");
        assert(tabs.text == "ab xy");
        tabs.controller.undo();
        assert(tabs.text == "ab x");
    }

    unittest
    {
        // Word, line and document movement and deletion.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto tabs = new Tabs("one two\nthree four", "");
        auto controller = tabs.controllers[0];
        controller.focus();
        tester.pumpWidget(tabs);
        size_t after(Key key, Modifiers modifiers)
        {
            tester.pressKey(key, modifiers);
            tester.pump();
            return controller.selection.cursor;
        }

        assert(after(Key.right, alt) == 3 && after(Key.right, ctrl) == 7);
        assert(after(Key.left, alt) == 4 && after(Key.left, meta) == 0);
        assert(after(Key.right, meta) == 7 && after(Key.down, meta) == 18);
        assert(after(Key.home, Modifiers.init) == 8 && after(Key.up, meta) == 0);
        assert(after(Key.end, ctrl) == 18 && after(Key.home, ctrl) == 0);
        assert(after(Key.end, shift) == 7 && controller.selection.anchor == 0);
        controller.select(18, 18);
        assert(after(Key.backspace, alt) == 14 && tabs.text == "one two\nthree ");
        assert(after(Key.backspace, meta) == 8 && tabs.text == "one two\n");
    }

    unittest
    {
        // Editor options: filling, numbers, tabs, indentation and highlights.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        auto tabs = new Tabs("  first word\nsecond", "");
        tabs.configure = (TextArea area) {
            area.fillHeight = true;
            area.framed = false;
            area.lineNumbers = true;
            area.tabText = "    ";
            area.autoIndent = true;
            area.font = testTheme().font;
            area.fontSize = 20;
            area.highlights = [TextRange(2, 7), TextRange(13, 15)];
        };
        auto controller = tabs.controllers[0];
        controller.select(12, 12);
        controller.focus();
        tester.pumpWidget(tabs);
        assert(tester.boundsOf((Widget w) => cast(TextArea) w !is null).height == 200);
        const marked = testTheme().colors.warning.withAlpha(0.35f);
        assert(tester.runtime.displayList.commands.count!(c => c.kind == CommandKind.fillRect
                && c.paint.color == marked) == 2);
        // Texts drawn: two numbers and two lines.
        assert(tester.runtime.displayList.commands.count!(c => c.kind == CommandKind.drawText) == 4);

        tester.pressKey(Key.enter);
        tester.pressKey(Key.tab);
        tester.pump();
        assert(tabs.text == "  first word\n      \nsecond");
        assert(tester.focusedWidget !is null, "Tab stays in the area");
        const string before = tabs.text;
        tester.pressKey(Key.tab, shift);
        assert(tabs.text == before);
    }

    unittest
    {
        // A menu button asks for its items each time it opens.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        int opened, chosen;
        auto button = new MenuButton("File", () {
            opened++;
            return [PopupMenuItem("New", () { chosen++; })];
        });
        tester.pumpWidget(new Align(button, Alignment.topLeft));
        foreach (round; 1 .. 3)
        {
            tester.tapWidget((Widget w) => cast(MenuButton) w !is null);
            tester.pump();
            assert(opened == round && tester.runtime.overlayCount == 1);
            tester.pressKey(Key.down);
            tester.pressKey(Key.enter);
            tester.pump();
            assert(chosen == round);
        }
    }

    unittest
    {
        // Toolbar buttons keep the focus; dialogs start on the default button.
        auto tester = WidgetTester(testTheme(), Size(300, 200));
        int clicks;
        auto tool = new Button("Tool", () { clicks++; }, ButtonStyle.plain, "tool");
        tool.keepsFocus = true;
        auto other = new Button("Other", () {}, ButtonStyle.primary, "other");
        tester.pumpWidget(new Column([tool, other]));
        tester.tapWidget((Widget w) => w.key == "other");
        tester.tapWidget((Widget w) => w.key == "tool");
        assert(clicks == 1 && tester.focusedWidget is other);

        auto save = new Button("Save", () {}, ButtonStyle.primary, "save");
        save.autofocus = true;
        tester.pumpWidget(new AlertDialog("Title", "Message", [
            new Button("Cancel", () {}), save
        ]));
        tester.pump();
        assert(tester.focusedWidget is save);
    }
}
