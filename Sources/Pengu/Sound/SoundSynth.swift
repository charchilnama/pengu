import Foundation

// Original sound effects, synthesized from maths at runtime (no samples, nothing from anywhere else).
// Pure and deterministic: `samples(for:)` returns mono Float samples at `sampleRate`, peak <= `peakLevel`.
// Tests: Tests/test-sounds.sh (length, peak, finite, silent edges).
enum SoundSynth {
    static let sampleRate = 44_100.0
    static let peakLevel: Float = 0.85

    static func samples(for id: SoundID) -> [Float] {
        var out: [Float]
        switch id {
        case .chirp:
            out = mix([(chirpNote(f0: 1500, f1: 2300, dur: 0.085), 0), (chirpNote(f0: 1800, f1: 2800, dur: 0.1), 0.095)])
        case .chime:
            out = mix([(bell(freq: 1046.5, dur: 0.9), 0), (bell(freq: 1568.0, dur: 0.95), 0.13)])
        case .attention:
            out = mix([(soft(freq: 880, dur: 0.16), 0), (soft(freq: 1174.7, dur: 0.22), 0.14)])
        case .blip:
            out = blip()
        case .whoosh:
            out = whoosh()
        case .thud:
            out = thud()
        case .pop:
            out = pop()
        case .step:
            out = step()
        }
        return finish(out)
    }

    // MARK: building blocks

    /// Same sound at another voice pitch (couple mode): linear resample, so it is also a bit shorter / longer.
    /// `pitch` 1 returns `samples(for:)` unchanged; clamped to 0.7...1.5.
    static func samples(for id: SoundID, pitch: Double) -> [Float] {
        let base = samples(for: id)
        let p = min(max(pitch.isFinite ? pitch : 1, 0.7), 1.5)
        if abs(p - 1) < 0.001 || base.count < 2 { return base }
        let n = max(2, Int(Double(base.count) / p))
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let x = Double(i) * p
            let j = min(Int(x), base.count - 2)
            let f = Float(min(x - Double(j), 1))
            out[i] = base[j] * (1 - f) + base[j + 1] * f
        }
        out[n - 1] = 0
        return out
    }

    private static func count(_ dur: Double) -> Int { Int(dur * sampleRate) }

    /// Rising sine chirp with a faint octave and a smooth envelope.
    private static func chirpNote(f0: Double, f1: Double, dur: Double) -> [Float] {
        let n = count(dur); var phase = 0.0
        return (0..<n).map { i in
            let t = Double(i) / Double(n)
            phase += 2 * .pi * (f0 + (f1 - f0) * t) / sampleRate
            let env = sin(.pi * min(t, 1)) * (1 - 0.3 * t)
            return Float((sin(phase) + 0.18 * sin(2 * phase)) * env * 0.7)
        }
    }

    /// Soft bell: fundamental + inharmonic partials, fast attack, exponential decay.
    private static func bell(freq: Double, dur: Double) -> [Float] {
        let n = count(dur)
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            let a = min(t / 0.006, 1)
            let s = sin(2 * .pi * freq * t) * exp(-t * 4.2)
                + 0.28 * sin(2 * .pi * freq * 2.76 * t) * exp(-t * 7.5)
                + 0.1 * sin(2 * .pi * freq * 5.4 * t) * exp(-t * 12)
            return Float(s * a * 0.6)
        }
    }

    /// Gentle tone with slow attack and release (no click, no sting).
    private static func soft(freq: Double, dur: Double) -> [Float] {
        let n = count(dur)
        return (0..<n).map { i in
            let t = Double(i) / Double(n)
            let env = pow(sin(.pi * t), 1.4)
            let ph = 2 * .pi * freq * Double(i) / sampleRate
            return Float((sin(ph) + 0.12 * sin(2 * ph)) * env * 0.6)
        }
    }

    /// Surprised blip: quick rise then a slightly longer fall.
    private static func blip() -> [Float] {
        let up = count(0.06), down = count(0.11); var phase = 0.0
        var out: [Float] = []
        for i in 0..<(up + down) {
            let f: Double
            let env: Double
            if i < up { let t = Double(i) / Double(up); f = 600 + 700 * t; env = min(t * 6, 1) }
            else { let t = Double(i - up) / Double(down); f = 1300 - 800 * t; env = 1 - t }
            phase += 2 * .pi * f / sampleRate
            // a touch of triangle character, softened
            out.append(Float((sin(phase) + 0.2 * sin(3 * phase)) * env * env * 0.6))
        }
        return out
    }

    /// Air whoosh: deterministic noise through a sweeping one-pole low-pass, swelling then fading.
    private static func whoosh() -> [Float] {
        let n = count(0.5); var rng = LCG(seed: 0x9E37); var lp = 0.0, lp2 = 0.0
        return (0..<n).map { i in
            let t = Double(i) / Double(n)
            let cutoff = 350 + 2600 * sin(.pi * t)
            let a = 1 - exp(-2 * .pi * cutoff / sampleRate)
            lp += a * (rng.next() * 2 - 1 - lp); lp2 += a * (lp - lp2)
            let env = pow(sin(.pi * t), 1.6)
            return Float(lp2 * env * 2.2)
        }
    }

    /// Soft landing thud: low sine dropping in pitch plus a very short muffled click.
    private static func thud() -> [Float] {
        let n = count(0.26); var phase = 0.0; var rng = LCG(seed: 0xB10C); var lp = 0.0
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            phase += 2 * .pi * (48 + 80 * exp(-t * 26)) / sampleRate
            let a = min(t / 0.003, 1)
            lp += 0.08 * (rng.next() * 2 - 1 - lp)
            let click = lp * exp(-t * 90) * 1.4
            return Float((sin(phase) * exp(-t * 15) + click) * a * 0.9)
        }
    }

    /// Pop: very short upward sweep, snappy decay, a tiny sparkle on top.
    private static func pop() -> [Float] {
        let n = count(0.2); var phase = 0.0
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            phase += 2 * .pi * (260 + 900 * (1 - exp(-t * 55))) / sampleRate
            let body = sin(phase) * exp(-t * 38)
            let sparkle = sin(2 * .pi * 2600 * t) * exp(-t * 60) * 0.18
            return Float((body + sparkle) * min(t / 0.002, 1) * 0.85)
        }
    }

    /// Tiny footstep tap.
    private static func step() -> [Float] {
        let n = count(0.05); var phase = 0.0
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            phase += 2 * .pi * (150 + 130 * exp(-t * 70)) / sampleRate
            return Float(sin(phase) * exp(-t * 75) * min(t / 0.001, 1) * 0.8)
        }
    }

    // MARK: helpers

    private static func mix(_ parts: [([Float], Double)]) -> [Float] {
        let total = parts.map { count($0.1) + $0.0.count }.max() ?? 0
        var out = [Float](repeating: 0, count: total)
        for (buf, offset) in parts {
            let o = count(offset)
            for (i, v) in buf.enumerated() { out[o + i] += v }
        }
        return out
    }

    /// Fade the first and last 3 ms (never a click), then scale so the peak is `peakLevel`.
    private static func finish(_ input: [Float]) -> [Float] {
        var s = input
        let fade = min(count(0.003), s.count / 2)
        for i in 0..<fade {
            let g = Float(i) / Float(max(fade, 1))
            s[i] *= g; s[s.count - 1 - i] *= g
        }
        let peak = s.reduce(0) { max($0, abs($1)) }
        guard peak > 0 else { return s }
        let k = peakLevel / peak
        return s.map { $0 * k }
    }

    private struct LCG {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}
