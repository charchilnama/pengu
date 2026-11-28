import CoreGraphics
import Foundation

// Pure helpers for PenguinBrain (no rendering, no AppKit) so they can be unit-tested with plain swiftc.

enum BrainMath {
    static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, x)) }
    static func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
    static func smoothstep(_ x: Double) -> Double { let k = clamp(x, 0, 1); return k * k * (3 - 2 * k) }

    /// Frame-rate independent exponential smoothing: moves `current` toward `target`; `rate` is 1/seconds
    /// (about 63 % of the way after 1/rate s).
    static func approach(_ current: Double, _ target: Double, rate: Double, dt: Double) -> Double {
        current + (target - current) * (1 - exp(-max(0, rate) * max(0, dt)))
    }

    /// Cursor offset (points, y up) -> -1...1 per axis; `reach` points = ~76 % deflection (tanh).
    static func gaze(from offset: CGVector, reach: Double = 250) -> (x: Double, y: Double) {
        (tanh(Double(offset.dx) / reach), tanh(Double(offset.dy) / reach))
    }

    /// Rise over `attack` seconds, hold, fall over `release` seconds before `duration`. 0 outside [0, duration].
    static func envelope(_ t: Double, duration: Double, attack: Double, release: Double) -> Double {
        if t < 0 || t > duration { return 0 }
        let up = attack > 0 ? smoothstep(t / attack) : 1
        let down = release > 0 ? smoothstep((duration - t) / release) : 1
        return min(up, down)
    }

    /// Body squash (+ = taller, - = flatter) over hop progress 0...1: crouch, spring, stretch, landing squash.
    static func hopSquash(_ h: Double) -> Double {
        let keys: [(Double, Double)] = [(0, -0.12), (0.12, 0.09), (0.5, 0.06), (0.82, 0.02), (0.94, -0.13), (1, -0.13)]
        let x = clamp(h, 0, 1)
        for i in 1..<keys.count where x <= keys[i].0 {
            let (x0, y0) = keys[i - 1], (x1, y1) = keys[i]
            return lerp(y0, y1, smoothstep((x - x0) / (x1 - x0)))
        }
        return keys.last!.1
    }

    /// Smooth side-to-side oscillation over [0, duration]: `cycles` full swings, eased in/out. 0 outside.
    static func shake(_ t: Double, duration: Double, cycles: Double, attack: Double = 0.15, release: Double = 0.3) -> Double {
        envelope(t, duration: duration, attack: attack, release: release) * sin(2 * .pi * cycles * t / max(duration, 1e-6))
    }

    /// Body squash for the alert bounce over seconds `t`: quick crouch, stretch up, settle (0 after ~0.6 s).
    static func alertSquash(_ t: Double) -> Double {
        let keys: [(Double, Double)] = [(0, 0), (0.1, -0.10), (0.26, 0.10), (0.42, -0.03), (0.6, 0)]
        if t <= 0 { return 0 }
        for i in 1..<keys.count where t <= keys[i].0 {
            let (x0, y0) = keys[i - 1], (x1, y1) = keys[i]
            return lerp(y0, y1, smoothstep((t - x0) / (x1 - x0)))
        }
        return 0
    }

    /// Landing squash: `amp` (0...~0.3) as a damped spring `t` seconds after touchdown (returns negative = flatter).
    static func landingSquash(amp: Double, t: Double) -> Double {
        if t < 0 { return 0 }
        return -amp * exp(-7 * t) * cos(11 * t) * smoothstep(t / 0.04)
    }

    /// Landing squash amplitude from fall speed (pt/s).
    static func landingAmp(speed: Double) -> Double { clamp(0.05 + speed / 1800, 0.05, 0.28) }
}

/// Blink timer: a blink every 2.5...6 s (~0.14 s long), 20 % of them as a double blink.
struct BlinkScheduler {
    static let duration = 0.14
    private let random: () -> Double
    private var wait: Double
    private var blinkT: Double = -1
    private(set) var count = 0

    init(random: @escaping () -> Double) {
        self.random = random
        wait = 2.5 + random() * 3.5
    }

    /// Returns eye openness 1 -> 0 -> 1.
    mutating func update(dt: Double) -> Double {
        if blinkT < 0 {
            wait -= dt
            if wait <= 0 {
                blinkT = 0
                count += 1
                wait = random() < 0.2 ? 0.12 : 2.5 + random() * 3.5
            }
            return 1
        }
        blinkT += dt / Self.duration
        if blinkT >= 1 { blinkT = -1; return 1 }
        return abs(1 - 2 * blinkT)
    }
}

/// Fires every `interval` seconds (random in the range); `update` returns true on the frame it fires.
struct IntervalTimer {
    let range: ClosedRange<Double>
    private let random: () -> Double
    private var wait: Double
    init(range: ClosedRange<Double>, random: @escaping () -> Double) {
        self.range = range; self.random = random
        wait = range.lowerBound + random() * (range.upperBound - range.lowerBound)
    }
    mutating func update(dt: Double) -> Bool {
        wait -= dt
        if wait > 0 { return false }
        wait = range.lowerBound + random() * (range.upperBound - range.lowerBound)
        return true
    }
    mutating func reset() { wait = range.lowerBound + random() * (range.upperBound - range.lowerBound) }
}

/// Counts pokes in a sliding window: `poke(at:)` is true when this poke makes `threshold` within `window` seconds
/// (and then resets, so the next dizzy needs a fresh run of pokes).
struct PokeCounter {
    var window = 2.0
    var threshold = 3
    private var times: [Double] = []

    mutating func poke(at time: Double) -> Bool {
        times.removeAll { time - $0 > window }
        times.append(time)
        if times.count >= threshold { times.removeAll(); return true }
        return false
    }
    mutating func reset() { times.removeAll() }
}

/// Small deterministic RNG (seedable) for the brain's idle schedule.
func makeBrainRNG(seed: UInt32 = 7) -> () -> Double {
    var s = UInt64(seed)
    return {
        s = (s &* 1664525 &+ 1013904223) % 4294967296
        return Double(s) / 4294967296.0
    }
}
