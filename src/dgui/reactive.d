/**
 * Fine-grained reactive primitives: signals, computed values, subscriptions,
 * and batched notifications.
 *
 * Threading contract: reactive state is single-threaded. A signal and every
 * computed or listener that observes it must be created and used on the same
 * thread (the UI thread, once the UI runtime lands in M5).
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dgui.reactive;

/**
 * Handle to a signal listener registration.
 *
 * Call {@link Subscription.dispose} to stop receiving notifications. The
 * handle is a class reference, so copies share the same subscription and
 * disposal is idempotent.
 */
final class Subscription
{
    private void delegate() _dispose;
    private bool _disposed;

    package(dgui) this(void delegate() dispose)
    {
        _dispose = dispose;
    }

    /// True until {@link dispose} has been called.
    @property bool active() const
    {
        return !_disposed;
    }

    /// Cancels the subscription. Calling it more than once has no effect.
    void dispose()
    {
        if (_disposed)
            return;
        _disposed = true;
        auto dispose = _dispose;
        _dispose = null;
        if (dispose !is null)
            dispose();
    }
}

/**
 * Internal observer of reactive sources. Implemented by `Computed`.
 * Not part of the public API.
 */
package(dgui) interface ReactiveObserver
{
    /// Called when an observed source may have changed.
    void sourceChanged();

    /// Records that `source` was read during the current evaluation.
    void recordSource(ReactiveSource source);
}

/**
 * Internal dependency that observers can subscribe to. Implemented by
 * `Signal` and `Computed`. Not part of the public API.
 */
package(dgui) interface ReactiveSource
{
    /// Registers `observer` to be invalidated when this source changes.
    void attachObserver(ReactiveObserver observer);

    /// Removes a previously attached observer.
    void detachObserver(ReactiveObserver observer);
}

// Module-level reactive state. D module variables are thread-local, matching
// the single-thread contract above.
private ReactiveObserver _currentObserver;
private size_t _batchDepth;
private bool _flushing;
private void delegate()[] _pendingQueue;

/**
 * A mutable reactive value.
 *
 * Reading `value` during a `Computed` evaluation records a dependency on this
 * signal. Assigning a different value notifies computed dependents and
 * registers listeners. Assigning the value it already holds does nothing.
 *
 * `T` must be assignable and comparable with `==`.
 */
final class Signal(T) : ReactiveSource
{
    private struct ListenerEntry
    {
        ulong id;
        void delegate(T) callback;
    }

    private T _value;
    private T _notifiedValue;
    private uint _version;
    private ReactiveObserver[] _observers;
    private ListenerEntry[] _listeners;
    private ulong _nextListenerId = 1;
    private bool _pending;

    /// Creates a signal holding `initial`. Listeners are not called during
    /// construction.
    this(T initial)
    {
        _value = initial;
        _notifiedValue = initial;
    }

    /**
     * Current value.
     *
     * When read inside a `Computed` evaluation this registers a dependency on
     * the signal.
     */
    @property T value()
    {
        if (_currentObserver !is null)
            _currentObserver.recordSource(this);
        return _value;
    }

    /// Assigns a new value; equivalent to {@link set}.
    @property void value(T newValue)
    {
        set(newValue);
    }

    /**
     * Sets the value to `newValue`.
     *
     * Returns `true` if the value actually changed. Inside `batch`, the
     * returned value reflects the assignment but observer and listener
     * notifications are deferred until the outermost batch completes.
     */
    bool set(T newValue)
    {
        if (_value == newValue)
            return false;
        _value = newValue;
        if (_batchDepth > 0 || _flushing)
        {
            if (!_pending)
            {
                _pending = true;
                _pendingQueue ~= &this.deliverPending;
            }
        }
        else
        {
            deliver();
        }
        return true;
    }

    /**
     * Registers `listener` to be called with the new value whenever a changed
     * value is delivered (immediately, or at the end of a batch).
     *
     * Listeners are called in registration order during the outermost batch
     * flush. Disposing the returned subscription from inside a listener is
     * safe.
     */
    Subscription listen(F)(F listener)
    {
        const ulong id = _nextListenerId++;
        _listeners ~= ListenerEntry(id, (T value) { listener(value); });
        return new Subscription({ removeListener(id); });
    }

    /**
     * Number of times a changed value has been delivered to observers and
     * listeners. Useful for diagnostics and tests.
     */
    @property uint revision() const
    {
        return _version;
    }

    /// `ReactiveSource`: registers an observer. Duplicate registrations are
    /// ignored.
    void attachObserver(ReactiveObserver observer)
    {
        if (observer is null)
            return;
        foreach (existing; _observers)
        {
            if (existing is observer)
                return;
        }
        _observers ~= observer;
    }

    /// `ReactiveSource`: removes an observer. Unknown observers are ignored.
    void detachObserver(ReactiveObserver observer)
    {
        foreach (i, existing; _observers)
        {
            if (existing is observer)
            {
                _observers = _observers[0 .. i] ~ _observers[i + 1 .. $];
                return;
            }
        }
    }

    private void removeListener(ulong id)
    {
        foreach (i, entry; _listeners)
        {
            if (entry.id == id)
            {
                _listeners = _listeners[0 .. i] ~ _listeners[i + 1 .. $];
                return;
            }
        }
    }

    private void deliverPending()
    {
        _pending = false;
        deliver();
    }

    private void deliver()
    {
        if (_value == _notifiedValue)
            return;
        _notifiedValue = _value;
        _version++;

        // Iterate over snapshots so observers/listeners may mutate
        // registrations while being notified.
        foreach (observer; _observers.dup)
            observer.sourceChanged();
        foreach (entry; _listeners.dup)
            entry.callback(_value);
    }
}

/**
 * A lazily evaluated, cached value derived from reactive sources.
 *
 * `evaluate` is run on first read and again after any source read during the
 * previous evaluation changes. Dependencies are discovered dynamically, so a
 * computed that conditionally reads different signals only depends on the
 * signals used by its most recent evaluation.
 *
 * If `evaluate` throws, the exception propagates to the reader and the cached
 * state remains dirty so the next read retries.
 */
final class Computed(T) : ReactiveSource, ReactiveObserver
{
    private T delegate() _evaluate;
    private T _value;
    private bool _hasValue;
    private bool _dirty = true;
    private bool _evaluating;
    private ReactiveSource[] _sources;
    private ReactiveSource[] _collected;
    private ReactiveObserver[] _observers;

    /// Creates a computed value from `evaluate`. Nothing is evaluated until
    /// `value` is first read.
    this(T delegate() evaluate)
    {
        _evaluate = evaluate;
    }

    /**
     * Current value, recomputing first if any dependency changed since the
     * last evaluation. Reading this inside another `Computed` evaluation
     * registers a dependency on this computed.
     */
    @property T value()
    {
        if (_currentObserver !is null)
            _currentObserver.recordSource(this);
        if (_dirty || !_hasValue)
            recompute();
        return _value;
    }

    /// `ReactiveObserver`: marks this computed dirty and propagates
    /// invalidation to dependents.
    void sourceChanged()
    {
        if (!_dirty)
        {
            _dirty = true;
            foreach (observer; _observers.dup)
                observer.sourceChanged();
        }
    }

    /// `ReactiveObserver`: records a dependency read during evaluation.
    void recordSource(ReactiveSource source)
    {
        foreach (existing; _collected)
        {
            if (existing is source)
                return;
        }
        _collected ~= source;
    }

    /// `ReactiveSource`: registers a dependent observer.
    void attachObserver(ReactiveObserver observer)
    {
        if (observer is null)
            return;
        foreach (existing; _observers)
        {
            if (existing is observer)
                return;
        }
        _observers ~= observer;
    }

    /// `ReactiveSource`: removes a dependent observer.
    void detachObserver(ReactiveObserver observer)
    {
        foreach (i, existing; _observers)
        {
            if (existing is observer)
            {
                _observers = _observers[0 .. i] ~ _observers[i + 1 .. $];
                return;
            }
        }
    }

    private void recompute()
    {
        assert(!_evaluating, "dgui.reactive: cyclic Computed dependency");

        _evaluating = true;
        scope (exit)
            _evaluating = false;

        // Drop the previous dependency set before evaluating so dependencies
        // that are no longer read do not keep invalidating this computed.
        foreach (source; _sources)
            source.detachObserver(this);
        _sources = null;
        _collected = null;

        auto previousObserver = _currentObserver;
        _currentObserver = this;
        scope (exit)
        {
            _currentObserver = previousObserver;
            previousObserver = null;
        }

        _value = _evaluate();
        _hasValue = true;

        foreach (source; _collected)
            source.attachObserver(this);
        _sources = _collected;
        _collected = null;
        _dirty = false;
    }
}

/**
 * Runs `fn` and defers every signal notification (observer invalidation and
 * listener callbacks) until the outermost `batch` returns.
 *
 * Multiple assignments to the same signal inside one batch produce at most
 * one notification, carrying the final value. If the final value equals the
 * value at the time the batch started, listeners are not called at all.
 * Nested batches flush only when the outermost batch ends.
 *
 * If `fn` throws, the batch still flushes pending notifications and the
 * exception propagates. If a listener throws, the remaining signals are still
 * delivered and the first exception propagates afterwards.
 */
void batch(scope void delegate() fn)
{
    _batchDepth++;
    scope (exit)
    {
        _batchDepth--;
        if (_batchDepth == 0)
            flushPending();
    }
    fn();
}

private void flushPending()
{
    if (_flushing)
        return;
    _flushing = true;
    scope (exit)
        _flushing = false;

    // Every queued signal must be delivered even when a listener throws;
    // a dropped entry would leave its signal marked pending forever.
    Exception firstFailure;
    while (_pendingQueue.length > 0)
    {
        auto queued = _pendingQueue;
        _pendingQueue = null;
        foreach (pending; queued)
        {
            try
                pending();
            catch (Exception e)
            {
                if (firstFailure is null)
                    firstFailure = e;
            }
        }
    }
    if (firstFailure !is null)
        throw firstFailure;
}

/**
 * Internal UI-runtime support: runs `body` with `observer` receiving every
 * reactive source read (Signal/Computed) during the call. Component elements
 * use this to discover which sources their build depends on.
 */
package(dgui) void trackReads(ReactiveObserver observer, scope void delegate()
        body)
{
    auto previous = _currentObserver;
    _currentObserver = observer;
    scope (exit)
    {
        _currentObserver = previous;
        previous = null;
    }
    body();
}

unittest
{
    // Basic signal semantics.
    auto count = new Signal!int(0);
    assert(count.value == 0);
    assert(count.revision == 0);

    int[] seen;
    auto sub = count.listen((int v) => seen ~= v);
    assert(sub.active);

    assert(count.set(1));
    assert(count.value == 1);
    assert(seen == [1]);
    assert(count.revision == 1);

    // Assigning the same value is a no-op.
    assert(!count.set(1));
    assert(seen == [1]);
    assert(count.revision == 1);

    // Property syntax.
    count.value = 2;
    assert(count.value == 2);
    assert(seen == [1, 2]);

    // Subscriptions stop notifications and disposal is idempotent.
    sub.dispose();
    assert(!sub.active);
    sub.dispose();
    count.value = 3;
    assert(count.value == 3);
    assert(seen == [1, 2]);
    assert(count.revision == 3);

    // Listeners are called in registration order.
    auto ordered = new Signal!string("a");
    string[] order;
    auto s1 = ordered.listen((string v) => order ~= "first:" ~ v);
    auto s2 = ordered.listen((string v) => order ~= "second:" ~ v);
    ordered.value = "b";
    assert(order == ["first:b", "second:b"]);
    s1.dispose();
    ordered.value = "c";
    assert(order == ["first:b", "second:b", "second:c"]);
    s2.dispose();

    // A listener may dispose itself during notification.
    auto selfSignal = new Signal!int(0);
    int selfCalls;
    Subscription selfSub;
    int lastSelfValue;
    selfSub = selfSignal.listen((int v) {
        lastSelfValue = v;
        selfCalls++;
        selfSub.dispose();
    });
    selfSignal.value = 1;
    selfSignal.value = 2;
    assert(selfCalls == 1);
    assert(lastSelfValue == 1);
}

unittest
{
    // Batching coalesces notifications and delivers the final value.
    auto name = new Signal!string("idle");
    string[] seen;
    auto sub = name.listen((string v) => seen ~= v);

    batch({
        assert(name.set("working"));
        assert(name.value == "working");
        assert(seen.length == 0, "notifications must be deferred during batch");
        assert(name.set("done"));
        assert(!name.set("done"), "setting the same value inside a batch is a no-op");
    });
    assert(name.value == "done");
    assert(seen == ["done"]);
    assert(name.revision == 1);
    sub.dispose();

    // A batch that returns to the original value produces no notification.
    auto flag = new Signal!bool(false);
    int calls;
    auto flagSub = flag.listen((bool v) { assert(v == false); calls++; });
    batch({ flag.value = true; flag.value = false; });
    assert(calls == 0);
    assert(flag.revision == 0);
    flagSub.dispose();

    // Nested batches flush only at the outermost end.
    int nestedCalls;
    auto n = new Signal!int(0);
    auto nSub = n.listen((int v) { assert(v == 2); nestedCalls++; });
    batch({
        n.value = 1;
        batch({ n.value = 2; assert(nestedCalls == 0); });
        assert(nestedCalls == 0, "inner batch must not flush");
    });
    assert(nestedCalls == 1);
    assert(n.value == 2);
    nSub.dispose();

    // Listeners that assign other signals during a flush produce one
    // coalesced notification each.
    auto source = new Signal!int(0);
    auto derived = new Signal!int(0);
    int derivedCalls;
    derived.listen((int v) { assert(v == 6); derivedCalls++; });
    source.listen((int v) { derived.value = v * 2; derived.value = v * 3; });
    batch({ source.value = 1; source.value = 2; });
    assert(derived.value == 6);
    assert(derivedCalls == 1);
    assert(source.revision == 1);

    // An exception inside the batch still flushes pending changes.
    auto err = new Signal!int(0);
    int errCalls;
    err.listen((int v) { assert(v == 42); errCalls++; });
    bool caught;
    try
    {
        batch({ err.value = 42; throw new Exception("boom"); });
    }
    catch (Exception)
    {
        caught = true;
    }
    assert(caught);
    assert(errCalls == 1);
    assert(err.value == 42);
}

unittest
{
    // Computed values are lazy, cached, and recomputed on demand.
    auto first = new Signal!int(2);
    auto second = new Signal!int(3);
    int evaluations;
    auto sum = new Computed!int(() {
        evaluations++;
        return first.value + second.value;
    });

    assert(evaluations == 0, "computed must not evaluate before first read");
    assert(sum.value == 5);
    assert(evaluations == 1);
    assert(sum.value == 5);
    assert(evaluations == 1, "cached value must be reused");

    // A source change invalidates lazily.
    first.value = 10;
    assert(evaluations == 1, "recomputation must be deferred until read");
    assert(sum.value == 13);
    assert(evaluations == 2);

    // Writing the same value does not invalidate.
    first.value = 10;
    assert(sum.value == 13);
    assert(evaluations == 2);

    // Batching defers invalidation until the batch ends.
    batch({
        second.value = 20;
        first.value = 20;
        assert(sum.value == 13, "computed stays cached until batch flushes");
        assert(evaluations == 2);
    });
    assert(sum.value == 40);
    assert(evaluations == 3);
}

unittest
{
    // Computed values form chains without redundant work.
    auto base = new Signal!int(1);
    int doubleRuns;
    int quadrupleRuns;
    auto doubled = new Computed!int(() { doubleRuns++; return base.value * 2; });
    auto quadrupled = new Computed!int(() {
        quadrupleRuns++;
        return doubled.value * 2;
    });

    assert(quadrupled.value == 4);
    assert(doubleRuns == 1 && quadrupleRuns == 1);
    assert(quadrupled.value == 4);
    assert(doubleRuns == 1 && quadrupleRuns == 1);

    base.value = 5;
    assert(quadrupled.value == 20);
    assert(doubleRuns == 2 && quadrupleRuns == 2);
}

unittest
{
    // Dynamic dependencies: a conditional computed only tracks what it reads.
    auto useFirst = new Signal!bool(true);
    auto first = new Signal!int(1);
    auto second = new Signal!int(2);
    int evaluations;
    auto picked = new Computed!int(() {
        evaluations++;
        return useFirst.value ? first.value : second.value;
    });

    assert(picked.value == 1);
    assert(evaluations == 1);

    // Changing an unused source does not invalidate.
    second.value = 20;
    assert(evaluations == 1);
    assert(picked.value == 1);
    assert(evaluations == 1);

    // Switching branches swaps the dependency set.
    useFirst.value = false;
    assert(picked.value == 20);
    assert(evaluations == 2);

    first.value = 100;
    assert(evaluations == 2, "the dropped dependency must not invalidate");
    assert(picked.value == 20);
    assert(evaluations == 2);

    second.value = 30;
    assert(picked.value == 30);
    assert(evaluations == 3);
}

unittest
{
    // A computed may depend on another computed.
    auto flag = new Signal!bool(true);
    auto base = new Signal!int(10);
    auto innerUses = 0;
    auto inner = new Computed!int(() { innerUses++; return base.value + 1; });
    auto outer = new Computed!int(() { return flag.value ? inner.value * 2 : -1; });

    assert(outer.value == 22);
    assert(innerUses == 1);
    base.value = 20;
    assert(outer.value == 42);
    assert(innerUses == 2);

    flag.value = false;
    assert(outer.value == -1);
    base.value = 30;
    assert(outer.value == -1);
    assert(innerUses == 2, "outer no longer depends on inner");
}

unittest
{
    // Errors inside the evaluator propagate and leave the computed dirty.
    auto source = new Signal!int(1);
    auto shouldThrow = new Signal!bool(true);
    int attempts;
    auto risky = new Computed!int(() {
        attempts++;
        if (shouldThrow.value)
            throw new Exception("evaluation failed");
        return source.value;
    });

    bool caught;
    try
    {
        risky.value;
    }
    catch (Exception e)
    {
        caught = true;
    }
    assert(caught);
    assert(attempts == 1);

    shouldThrow.value = false;
    assert(risky.value == 1);
    assert(attempts == 2);
}

unittest
{
    // A throwing listener must not stop other signals from being delivered,
    // in this batch or in later ones.
    auto first = new Signal!int(0);
    auto second = new Signal!int(0);
    int seen = -1;
    bool shouldThrow = true;
    first.listen((int v) {
        if (shouldThrow)
            throw new Exception("listener failed");
    });
    second.listen((int v) { seen = v; });

    bool caught;
    try
        batch({ first.value = 1; second.value = 1; });
    catch (Exception e)
        caught = e.msg == "listener failed";
    assert(caught, "the listener's exception still propagates");
    assert(seen == 1);

    shouldThrow = false;
    batch({ second.value = 2; });
    assert(seen == 2, "later batches still deliver");
}
