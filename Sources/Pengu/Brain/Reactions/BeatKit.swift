import Foundation

/// Timing helpers for couple scenes (docs/COUPLE_DUDU_PLAN.md WP3). Pure Foundation, pure functions of time.
///
/// Typical use inside a clip:
///     let hits = [(at: 0.62, stop: 0.08)]
///     let u = BeatKit.hitStop(t, hits: hits)              // freeze ALL channels for 0.08 s at the impact
///     let wind = BeatKit.anticipate(u, at: 0.62)          // -1 pull-back, then snap to +1 at 0.62
///     let after = BeatKit.settle(u, at: 0.62)             // damped wobble after the impact
/// The clip `duration` must include the sum of all stops. Times in `at` are CONTENT times (before the remap).
enum BeatKit {
    /// A partner starts to react this long after the actor's impact (about 3 frames at 30 fps).
    static let reactionDelay = 0.10

    @inline(__always) static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }

    /// 0 -> 1 smoothstep between a and b (clamped).
    static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let s = clamp01((t - a) / max(1e-9, b - a)); return s * s * (3 - 2 * s)
    }

    /// Wind-up then strike: 0 before `at - pull - snap`; eases to -1 over `pull` (the pull-back, ends at `at - snap`);
    /// then snaps up to +1 over `snap` (reached exactly at `at`); stays +1 afterwards. Multiply by an amplitude, and let
    /// `settle` / `overshoot` / `hold` take over after the hit. Continuous everywhere.
    static func anticipate(_ t: Double, at: Double, pull: Double = 0.12, snap: Double = 0.06) -> Double {
        let t0 = at - snap - pull, t1 = at - snap
        if t <= t0 { return 0 }
        if t < t1 { return -ramp(t, t0, t1) }
        return -1 + 2 * ramp(t, t1, at)
    }

    /// Impact envelope: 0 before `at`, 1 for `stop` seconds (the visible hold), then decays smoothly to 0 over `decay`.
    /// Use on the REMAPPED time to drive a flash / squash that should start at the hit, or on raw time to cover the freeze.
    static func hit(_ t: Double, at: Double, stop: Double = 0.08, decay: Double = 0.2) -> Double {
        if t < at { return 0 }
        if t <= at + stop { return 1 }
        return 1 - ramp(t, at + stop, at + stop + decay)
    }

    /// Time remap that freezes every channel at each impact. `hits` are (at, stop) in content time. Properties:
    /// monotone non-decreasing, continuous, identity before the first hit, `t - sum(stops)` after the last one.
    /// For raw time in [at, at+stop] the result is exactly `at`.
    static func hitStop(_ t: Double, hits: [(at: Double, stop: Double)]) -> Double {
        var shift = 0.0                       // total stop time already elapsed before the current hit
        for h in hits.sorted(by: { $0.at < $1.at }) {
            let start = h.at + shift          // raw time at which this freeze begins
            if t < start { return t - shift }
            if t <= start + h.stop { return h.at }
            shift += h.stop
        }
        return t - shift
    }

    /// Total duration added by the freezes (add it to the clip duration).
    static func totalStop(_ hits: [(at: Double, stop: Double)]) -> Double { hits.reduce(0) { $0 + $1.stop } }

    /// Damped spring that starts at 1 at `at` and rings to 0: exp(-damp u) cos(2 pi hz u). Use for secondary motion after a hit.
    static func settle(_ t: Double, at: Double, hz: Double = 3.5, damp: Double = 6) -> Double {
        if t < at { return 0 }
        let u = t - at
        return exp(-damp * u) * cos(2 * .pi * hz * u)
    }

    /// Same spring but starting at 0 (sine): a kick that swings out and back. Zero at `at`.
    static func wobble(_ t: Double, at: Double, hz: Double = 3.5, damp: Double = 6) -> Double {
        if t < at { return 0 }
        let u = t - at
        return exp(-damp * u) * sin(2 * .pi * hz * u)
    }

    /// 0 -> 1 over [a, b] with a back-ease overshoot (peaks about 1 + 0.1 * c / 1.7), ends exactly at 1.
    static func overshoot(_ t: Double, _ a: Double, _ b: Double, c: Double = 1.70158) -> Double {
        let s = clamp01((t - a) / max(1e-9, b - a)) - 1
        return 1 + (c + 1) * s * s * s + c * s * s
    }

    /// Envelope: 0 before `a`, rises over `ramp` seconds from `a`, holds 1, falls over `ramp` seconds from `b` to `b + ramp`.
    static func hold(_ t: Double, _ a: Double, _ b: Double, ramp r: Double = 0.08) -> Double {
        BeatKit.ramp(t, a, a + r) * (1 - BeatKit.ramp(t, b, b + r))
    }

    /// One smooth bump (0 -> 1 -> 0) centred in [at, at + width].
    static func pulse(_ t: Double, at: Double, width: Double) -> Double {
        let s = clamp01((t - at) / max(1e-9, width)); return sin(.pi * s) * sin(.pi * s)
    }
}
