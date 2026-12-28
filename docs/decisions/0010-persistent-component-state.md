# ADR 0010 — Persistent component state

- Status: Proposed
- Date: 2026-12-28

## Context

Component state lives in fields of the `Component` widget. When a parent
rebuilds, its `build` usually writes `new Child()`. Reconciliation keeps the
child's element but replaces its widget, so the new instance's fresh signals
replace the old ones. A counter showing 1 goes back to 0 when an unrelated
signal in the parent changes.

Today the only remedy is to create the child once in the parent's constructor
and return the same instance. That works for fixed children, but is awkward for
dynamic lists and for children whose configuration changes.

## Options

1. **Element-owned state through `BuildContext` (recommended).** Add
   `context.state!T(factory)`. The first call for an element runs `factory` and
   stores the result on the element; later builds return the same object, and
   unmounting releases it.

   ```d
   private final class CounterState
   {
       Signal!int count;

       this()
       {
           count = new Signal!int(0);
       }
   }

   override Widget build(BuildContext context)
   {
       auto state = context.state!CounterState(() => new CounterState());
       return new Button(state.count.value.to!string, () { state.count.value++; });
   }
   ```

   One state object per component avoids call-order rules. The change is
   additive: existing components keep working and can move one at a time.
2. **Separate `StatefulComponent` and `State` classes**, as in Flutter. Clear
   ownership and room for lifecycle hooks, but two classes per component.
3. **Keep the first instance and copy configuration into it.** No new API for
   callers, but every component must implement the copy, and a forgotten field
   silently goes stale.
4. **Document the current rule only.** No work, but the common way of writing a
   component stays wrong.

## Consequences of option 1

- `BuildContext` gains an internal reference to its element.
- State follows element identity: a changed `key` or type starts fresh.
- Examples, templates and the cookbook move to `context.state`.
- Tests must cover parent rebuilds, keyed reorder, key changes and unmount.
