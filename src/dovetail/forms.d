/**
 * Form validation: ready-made validators, a controller that collects them, and
 * the `Form` wrapper.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.forms;

import dovetail.ui : Element, SingleChildElement, Widget;
import std.format : format;
import std.string : indexOf;

// ---------------------------------------------------------------------------
// Form validation
// ---------------------------------------------------------------------------

/// Returns `message` when `value` is empty or whitespace-only.
string validateRequired(string value, string message = "This field is required")
{
    foreach (c; value)
        if (c != ' ' && c != '\t' && c != '\n' && c != '\r')
            return "";
    return message;
}

/// Returns `message` unless `value` (when non-empty) looks like an email address.
string validateEmail(string value, string message = "Enter a valid email address")
{
    if (value.length == 0)
        return "";
    const at = value.indexOf("@");
    if (at <= 0 || at + 1 >= value.length)
        return message;
    const dot = value.indexOf(".", at + 1);
    if (dot <= at + 1 || dot + 1 >= value.length)
        return message;
    return "";
}

/// Returns `message` when `value` has fewer than `minLength` code points.
string validateMinLength(string value, int minLength, string message = "")
{
    size_t count = 0;
    size_t i = 0;
    while (i < value.length)
    {
        i++;
        while (i < value.length && (cast(ubyte) value[i] & 0xC0) == 0x80)
            i++;
        count++;
    }
    if (count >= cast(size_t) minLength)
        return "";
    return message.length > 0 ? message : format("Must be at least %d characters", minLength);
}

/**
 * Collects named validators for a form, validates them together, and exposes
 * the latest error message per field.
 */
final class FormController
{
    private string delegate()[string] _validators;
    private string[string] _errors;

    /// Registers or replaces the validator for `field`.
    void register(string field, string delegate() validator)
    {
        assert(field.length > 0, "dovetail.forms: FormController field name must not be empty");
        assert(validator !is null, "dovetail.forms: FormController validator must not be null");
        _validators[field] = validator;
    }

    /// Removes the validator and stored error for `field`.
    void unregister(string field)
    {
        _validators.remove(field);
        _errors.remove(field);
    }

    /// Runs every registered validator, stores non-empty errors, and returns
    /// true when there are none.
    bool validate()
    {
        _errors = null;
        foreach (field, validator; _validators)
        {
            const message = validator();
            if (message.length > 0)
                _errors[field] = message;
        }
        return _errors.length == 0;
    }

    /// True when the last {@link validate} call produced no errors.
    @property bool isValid() const
    {
        return _errors is null || _errors.length == 0;
    }

    /// Latest error message for `field`, or an empty string.
    string errorFor(string field) const
    {
        auto message = field in _errors;
        return message !is null ? *message : "";
    }

    /// All non-empty error messages from the last validation.
    string[] errors() const
    {
        string[] result;
        if (_errors !is null)
            foreach (message; _errors)
                result ~= message;
        return result;
    }
}

/**
 * Lightweight structural wrapper for form content. Pair with a
 * {@link FormController} (register validators against component signals) and
 * call `controller.validate()` from submit handlers/buttons.
 */
final class Form : Widget
{
    /// Form content.
    Widget child;
    /// Optional associated validation controller.
    FormController controller;

    /// Wraps `child` as a form.
    this(Widget child, FormController controller = null, string key = "")
    {
        assert(child !is null, "dovetail.forms: Form requires a child");
        super(key);
        this.child = child;
        this.controller = controller;
    }

    /// Creates the form element.
    override Element createElement()
    {
        return new FormElement(this);
    }
}

private final class FormElement : SingleChildElement
{
    this(Form widget)
    {
        super(widget);
    }

    override protected Widget childWidget()
    {
        return (cast(Form) widget).child;
    }
}
