/**
 * Lightweight animation primitives: easing curves and an animation
 * controller driven by the UI runtime's frame loop or `WidgetTester.pump(dt)`.
 *
 * Copyright (c) 2026 Liam Pegus
 * SPDX-License-Identifier: MIT
 */
module dovetail.animation;

import dovetail.reactive : Signal;
import std.math : PI, cos;

/// Easing curves applied to normalized animation progress in [0, 1].
enum Easing
{
    /// Constant speed.
    linear,
    /// Accelerates from zero velocity.
    easeInCubic,
    /// Decelerates to zero velocity.
    easeOutCubic,
    /// Accelerates then decelerates.
    easeInOutCubic,
    /// Quadratic acceleration from zero velocity.
    easeInQuad,
    /// Quadratic deceleration to zero velocity.
    easeOutQuad,
    /// Sinusoidal ease in/out.
    easeInOutSine,
    /// Overshooting ease-out (slight bounce past the target).
    easeOutBack,
}

/// Applies `easing` to `t` clamped to [0, 1].
double applyEasing(Easing easing, double t) @safe
{
    if (t <= 0)
        return 0;
    if (t >= 1)
        return 1;
    final switch (easing)
    {
    case Easing.linear:
        return t;
    case Easing.easeInCubic:
        return t * t * t;
    case Easing.easeOutCubic:
        {
            const double inv = 1 - t;
            return 1 - inv * inv * inv;
        }
    case Easing.easeInOutCubic:
        if (t < 0.5)
            return 4 * t * t * t;
        {
            const double inv = -2 * t + 2;
            return 1 - inv * inv * inv / 2;
        }
    case Easing.easeInQuad:
        return t * t;
    case Easing.easeOutQuad:
        return 1 - (1 - t) * (1 - t);
    case Easing.easeInOutSine:
        return -(cos(PI * t) - 1) / 2;
    case Easing.easeOutBack:
        {
            const double c1 = 1.70158;
            const double c3 = c1 + 1;
            const double inv = t - 1;
            return 1 + c3 * inv * inv * inv + c1 * inv * inv;
        }
    }
    assert(false);
}

/// Linear interpolation from `a` to `b` by `t` (t normally in [0, 1]).
double lerp(double a, double b, double t) @safe
{
    return a + (b - a) * t;
}

/**
 * Drives a value from 0 to 1 (`forward`) or 1 to 0 (`reverse`) over
 * `durationSeconds`, publishing eased values through the reactive
 * {@link value} signal so components observing it rebuild automatically.
 *
 * Register the controller with the UI runtime (`context.runtime.animate(controller)`)
 * so `App` ticks it every frame while active; in tests call
 * `WidgetTester.pump(elapsedSeconds)`. Ticking is manual/deterministic via
 * `tick(dtSeconds)`.
 */
final class AnimationController
{
    /// Current eased value in [0, 1].
    Signal!double value;
    /// Duration of a full 0→1 traversal in seconds. Must be positive.
    double durationSeconds;
    /// Easing curve applied to linear progress.
    Easing easing;
    /// Called when a forward/reverse run reaches its target.
    void delegate() onCompleted;

    private double _progress = 0;
    private int _direction = 1;
    private bool _running;

    /// Creates a controller at value 0 with the given duration and easing.
    this(double durationSeconds = 0.3, Easing easing = Easing.linear)
    {
        assert(durationSeconds > 0, "dovetail.animation: duration must be positive");
        this.durationSeconds = durationSeconds;
        this.easing = easing;
        this.value = new Signal!double(0);
    }

    /// True while advancing toward a target.
    @property bool isAnimating() const
    {
        return _running;
    }

    /// Linear progress in [0, 1] (before easing).
    @property double progress() const
    {
        return _progress;
    }

    /// Starts (or resumes) animating toward 1. Does nothing if already at 1.
    void forward()
    {
        _direction = 1;
        _running = _progress < 1;
    }

    /// Starts (or resumes) animating toward 0. Does nothing if already at 0.
    void reverse()
    {
        _direction = -1;
        _running = _progress > 0;
    }

    /// Stops at the current value without firing `onCompleted`.
    void stop()
    {
        _running = false;
    }

    /// Resets to 0 (stopped).
    void reset()
    {
        _running = false;
        _direction = 1;
        _progress = 0;
        value.value = 0;
    }

    /// Jumps to linear progress `target` (clamped to [0, 1]) and stops.
    void jumpTo(double target)
    {
        if (target < 0)
            target = 0;
        if (target > 1)
            target = 1;
        _progress = target;
        _running = false;
        value.value = applyEasing(easing, _progress);
    }

    /**
     * Advances by `dtSeconds` if running. Returns true when the controller was
     * running (even if this tick completes it). Updates `value` through the
     * signal and invokes `onCompleted` when the target is reached.
     */
    bool tick(double dtSeconds)
    {
        if (!_running)
            return false;
        if (!(dtSeconds > 0))
            return true;
        _progress += _direction * dtSeconds / durationSeconds;
        bool completed;
        if (_direction > 0 && _progress >= 1)
        {
            _progress = 1;
            _running = false;
            completed = true;
        }
        else if (_direction < 0 && _progress <= 0)
        {
            _progress = 0;
            _running = false;
            completed = true;
        }
        value.value = applyEasing(easing, _progress);
        if (completed && onCompleted !is null)
            onCompleted();
        return true;
    }
}

/**
 * A value that glides to a new target whenever the target changes, such as a
 * switch thumb. The first target is shown at once unless a start value is
 * given. Time comes from the caller; elements use `UiRuntime.transition`.
 */
struct Transition
{
    private double _from = 0;
    private double _to = 0;
    private double _start = 0;
    private double _end = 0;
    private bool _started;

    /// Creates a transition that already shows `initial`.
    this(double initial) @safe
    {
        jump(initial);
    }

    /// Shows `value` without animating.
    void jump(double value) @safe
    {
        _from = _to = value;
        _start = _end = 0;
        _started = true;
    }

    /// Value to show at time `now` while heading for `target`, reached
    /// `seconds` after it was first requested.
    double step(double target, double now, double seconds, Easing easing = Easing.easeOutCubic) @safe
    {
        if (!_started || !(seconds > 0))
        {
            jump(target);
            return target;
        }
        if (target != _to)
        {
            _from = valueAt(now, easing);
            _to = target;
            _start = now;
            _end = now + seconds;
        }
        return valueAt(now, easing);
    }

    /// True while the value has not reached its target at time `now`.
    bool isMoving(double now) const @safe
    {
        return now < _end;
    }

    private double valueAt(double now, Easing easing) const @safe
    {
        return isMoving(now) ? lerp(_from, _to, applyEasing(easing,
                (now - _start) / (_end - _start))) : _to;
    }
}

unittest
{
    Transition t;
    assert(t.step(5, 0, 1) == 5, "the first target is shown at once");
    assert(t.step(7, 1, 1, Easing.linear) == 5 && t.isMoving(1));
    assert(t.step(7, 1.5, 1, Easing.linear) == 6);
    // Turning around continues from the shown value.
    assert(t.step(5, 1.5, 1, Easing.linear) == 6);
    assert(t.step(5, 2, 1, Easing.linear) == 5.5);
    assert(t.step(5, 2.5, 1, Easing.linear) == 5 && !t.isMoving(2.5));
    assert(t.step(9, 3, 0) == 9, "no duration means no animation");
    auto from = Transition(0);
    assert(from.step(1, 0, 1) == 0);
}

unittest
{
    // Easing endpoints and symmetry.
    assert(applyEasing(Easing.linear, 0.25) == 0.25);
    foreach (easing; [
        Easing.linear, Easing.easeInCubic, Easing.easeOutCubic,
        Easing.easeInOutCubic, Easing.easeInQuad, Easing.easeOutQuad,
        Easing.easeInOutSine, Easing.easeOutBack
    ])
    {
        assert(applyEasing(easing, 0) == 0);
        assert(applyEasing(easing, 1) == 1);
        assert(applyEasing(easing, -5) == 0);
        assert(applyEasing(easing, 5) == 1);
        const mid = applyEasing(easing, 0.5);
        if (easing == Easing.easeOutBack)
            assert(mid >= 0 && mid <= 1.2);
        else
            assert(mid >= 0 && mid <= 1);
    }
    assert(applyEasing(Easing.easeInCubic, 0.5) == 0.125);
    assert(applyEasing(Easing.easeOutCubic, 0.5) == 0.875);
    assert(applyEasing(Easing.easeInOutCubic, 0.5) == 0.5);
    assert(applyEasing(Easing.easeInQuad, 0.5) == 0.25);
    assert(applyEasing(Easing.easeOutQuad, 0.5) == 0.75);
    assert(applyEasing(Easing.easeInOutSine, 0.5) > 0.49
            && applyEasing(Easing.easeInOutSine, 0.5) < 0.51);
    assert(applyEasing(Easing.easeOutBack, 0.7) > 0.7);
    assert(lerp(10, 20, 0.25) == 12.5);

    // Linear forward run with completion callback.
    auto controller = new AnimationController(1.0, Easing.linear);
    assert(controller.value.value == 0);
    assert(!controller.isAnimating);
    assert(!controller.tick(0.5), "inactive controller does not tick");
    int completions;
    controller.onCompleted = () { completions++; };
    controller.forward();
    assert(controller.isAnimating);
    assert(controller.tick(0.25));
    assert(controller.value.value == 0.25);
    assert(controller.progress == 0.25);
    assert(controller.tick(0.25));
    assert(controller.value.value == 0.5);
    assert(completions == 0);
    assert(controller.tick(1.0), "overshoot clamps to 1 and completes");
    assert(!controller.isAnimating);
    assert(controller.value.value == 1);
    assert(completions == 1);
    assert(!controller.tick(0.5));
    controller.forward();
    assert(!controller.isAnimating, "forward at 1 does not restart");

    // Reverse run.
    controller.reverse();
    assert(controller.isAnimating);
    assert(controller.tick(0.4));
    assert(controller.value.value > 0.59 && controller.value.value < 0.61);
    assert(controller.tick(0.6));
    assert(controller.value.value == 0);
    assert(completions == 2);
    assert(!controller.isAnimating);

    // Eased controller.
    auto eased = new AnimationController(2.0, Easing.easeInCubic);
    eased.forward();
    eased.tick(1.0);
    assert(eased.progress == 0.5);
    assert(eased.value.value == 0.125);

    // stop / reset / jumpTo.
    eased.stop();
    assert(!eased.isAnimating);
    eased.reset();
    assert(eased.progress == 0 && eased.value.value == 0);
    eased.jumpTo(2);
    assert(eased.progress == 1 && eased.value.value == 1);
    eased.jumpTo(-1);
    assert(eased.progress == 0 && eased.value.value == 0);
}
