import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

// Deterministic noise.
struct RNG { var s: UInt64 = 0x1234_5678_9ABC_DEF1
    mutating func next() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; return Float(Int64(bitPattern: s >> 11) % 2_000_001) / 1_000_000 - 1 } }

/// Synthetic music: kick on every beat (sine sweep 150->50 Hz, 0.18 s), snare noise on beats 2 and 4, hi-hats on 8ths
/// (differentiated noise, 25 ms), steady background noise. Returns samples and the true beat times.
func track(bpm: Double, seconds: Double, startAt: Double, sr: Double, rng: inout RNG, snare: Bool = true,
           noise: Float = 0.02) -> (samples: [Float], beats: [Double]) {
    let n = Int(seconds * sr)
    var out = [Float](repeating: 0, count: n)
    let period = 60 / bpm
    var beats: [Double] = []
    var k = 0
    while true {
        let tb = Double(k) * period
        if tb >= seconds - 0.2 { break }
        beats.append(startAt + tb)
        let i0 = Int(tb * sr)
        let kl = Int(0.18 * sr)
        var phase = 0.0
        for j in 0..<kl where i0 + j < n {
            let t = Double(j) / sr
            let f = 50 + 100 * exp(-t * 30)
            phase += 2 * .pi * f / sr
            out[i0 + j] += Float(0.8 * exp(-t * 22) * sin(phase))
        }
        if snare && k % 2 == 1 {
            let sl = Int(0.12 * sr)
            for j in 0..<sl where i0 + j < n { out[i0 + j] += 0.25 * Float(exp(-Double(j) / sr * 30)) * rng.next() }
        }
        for h in 0..<2 {                      // hats on the beat and the off-beat (8ths)
            let ih = i0 + Int(Double(h) * period / 2 * sr)
            let hl = Int(0.025 * sr)
            var prev: Float = 0
            for j in 0..<hl where ih + j < n {
                let x = rng.next(); out[ih + j] += 0.12 * (x - prev) * Float(exp(-Double(j) / sr * 120)); prev = x
            }
        }
        k += 1
    }
    for i in 0..<n { out[i] += noise * rng.next() }
    return (out, beats)
}

func nearest(_ t: Double, in beats: [Double]) -> Double {
    beats.min(by: { abs($0 - t) < abs($1 - t) }) ?? .nan
}

@main enum BeatTests {
    static func main() {
        let sr = 48000.0
        var rng = RNG()
        let an = BeatAnalyzer(sampleRate: sr)

        struct Seg { var label: String; var bpm: Double; var seconds: Double }
        let segs = [Seg(label: "90", bpm: 90, seconds: 22), Seg(label: "120", bpm: 120, seconds: 22),
                    Seg(label: "140", bpm: 140, seconds: 22), Seg(label: "silence", bpm: 0, seconds: 8),
                    Seg(label: "tempo change to 105", bpm: 105, seconds: 22)]
        var all: [Float] = []
        var segStart: [Double] = []
        var trueBeats: [[Double]] = []
        var t0 = 0.0
        for s in segs {
            segStart.append(t0)
            if s.bpm == 0 {
                var x = [Float](repeating: 0, count: Int(s.seconds * sr))
                for i in 0..<x.count { x[i] = 0.002 * rng.next() }     // near-silent room noise
                all += x; trueBeats.append([])
            } else {
                let r = track(bpm: s.bpm, seconds: s.seconds, startAt: t0, sr: sr, rng: &rng)
                all += r.samples; trueBeats.append(r.beats)
            }
            t0 += s.seconds
        }

        // run in realistic 1024 sample chunks, polling the state every ~33 ms like the brain
        var states: [(t: Double, s: BeatState)] = []
        var cost: [Double] = []
        let chunk = 1024
        var nextPoll = 0.0
        var nan = false
        var i = 0
        while i + chunk <= all.count {
            let end = Double(i + chunk) / sr
            let a = DispatchTime.now().uptimeNanoseconds
            all.withUnsafeBufferPointer { an.process($0.baseAddress! + i, count: chunk, endTime: end) }
            let b = DispatchTime.now().uptimeNanoseconds
            cost.append(Double(b - a) / 1000)
            if end >= nextPoll { states.append((end, an.state)); nextPoll = end + 1.0 / 30 }
            let s = an.state
            for v in [s.bpm, s.confidence, s.energy, s.bass, s.lastBeatTime, s.stamp, s.hitStrength] where !v.isFinite { nan = true }
            i += chunk
        }
        check(!nan, "no NaN/inf in any BeatState field")

        let sorted = cost.sorted()
        let mean = cost.reduce(0, +) / Double(cost.count)
        let budget = 1024 / sr * 1e6
        print(String(format: "  timing: %d buffers of %d samples (%.1f ms audio each): mean %.1f us, p99 %.1f us, max %.1f us (%.2f%% of real time)",
                     cost.count, chunk, budget / 1000, mean, sorted[Int(Double(sorted.count) * 0.99)], sorted.last!, mean / budget * 100))
        check(mean < 0.05 * budget, "mean analysis cost < 5% of real time")
        check(sorted.last! < 0.5 * budget, "worst buffer < 50% of the buffer duration")

        for (si, s) in segs.enumerated() where s.bpm > 0 {
            let a = segStart[si], b = a + s.seconds
            // lock-in time: first moment the BPM is within 3% and confidence >= 0.4
            let lock = states.first(where: { $0.t >= a && $0.t < b && abs($0.s.bpm / s.bpm - 1) < 0.03 && $0.s.confidence >= 0.4 })
            let lockT = lock.map { $0.t - a } ?? .infinity
            print(String(format: "  [%@ BPM] lock-in after %.1f s", s.label, lockT))
            let win = states.filter { $0.t >= b - 6 && $0.t < b - 0.3 }
            let bpmOK = win.allSatisfy { abs($0.s.bpm / s.bpm - 1) < 0.03 }
            let maxDev = win.map { abs($0.s.bpm / s.bpm - 1) }.max() ?? 1
            check(bpmOK, String(format: "%@: BPM within 3%% for the last 6 s (worst %.2f%%, last %.1f)", s.label, maxDev * 100, win.last?.s.bpm ?? 0))
            check(win.allSatisfy { $0.s.confidence >= 0.4 }, String(format: "%@: confidence >= 0.4 (min %.2f)", s.label, win.map { $0.s.confidence }.min() ?? 0))
            check(lockT < 12, "\(s.label): lock-in under 12 s")
            // phase: predicted last beat vs the nearest true beat
            let errs = win.map { w -> Double in
                let e = w.s.lastBeatTime - nearest(w.s.lastBeatTime, in: trueBeats[si])
                return e
            }
            let absE = errs.map { abs($0) }
            let mae = absE.reduce(0, +) / Double(absE.count)
            let bias = errs.reduce(0, +) / Double(errs.count)
            print(String(format: "  [%@] beat phase error: mean abs %.1f ms, bias %+.1f ms, max abs %.1f ms", s.label, mae * 1000, bias * 1000, (absE.max() ?? 0) * 1000))
            check((absE.max() ?? 1) < 0.06, "\(s.label): beat phase within 60 ms of true beats")
        }

        // silence
        let si = 3
        let a = segStart[si], b = a + segs[si].seconds
        let sil = states.filter { $0.t >= a + 3 && $0.t < b }
        check(!sil.isEmpty && sil.allSatisfy { $0.s.confidence < 0.1 }, String(format: "silence: confidence low after 3 s (max %.3f)", sil.map { $0.s.confidence }.max() ?? -1))
        check(sil.allSatisfy { $0.s.energy < 0.05 }, "silence: energy ~ 0")
        let live = states.filter { $0.t >= segStart[2] + 10 && $0.t < segStart[3] }
        check(live.map { $0.s.energy }.max() ?? 0 > 0.4, "music: energy reaches > 0.4")
        check(live.last?.s.hitCount ?? 0 > 10, "music: bass hits counted")

        // noise only must not lock
        let an2 = BeatAnalyzer(sampleRate: sr)
        var noise = [Float](repeating: 0, count: Int(15 * sr))
        for k in 0..<noise.count { noise[k] = 0.1 * rng.next() }
        var maxConf = 0.0
        var j = 0
        while j + chunk <= noise.count {
            noise.withUnsafeBufferPointer { an2.process($0.baseAddress! + j, count: chunk, endTime: Double(j + chunk) / sr) }
            if j > Int(6 * sr) { maxConf = max(maxConf, an2.state.confidence) }
            j += chunk
        }
        check(maxConf < 0.3, String(format: "steady white noise: confidence stays low (max %.2f)", maxConf))

        // 44.1 kHz works too
        let sr2 = 44100.0
        let an3 = BeatAnalyzer(sampleRate: sr2)
        let r3 = track(bpm: 128, seconds: 16, startAt: 0, sr: sr2, rng: &rng)
        var k3 = 0
        var s3 = BeatState()
        while k3 + 512 <= r3.samples.count {
            r3.samples.withUnsafeBufferPointer { an3.process($0.baseAddress! + k3, count: 512, endTime: Double(k3 + 512) / sr2) }
            k3 += 512
            if Double(k3) / sr2 < 14.0 { s3 = an3.state }
        }
        let e3 = abs(s3.lastBeatTime - nearest(s3.lastBeatTime, in: r3.beats))
        check(abs(s3.bpm / 128 - 1) < 0.03 && s3.confidence > 0.4, String(format: "44.1 kHz, 512-sample chunks: 128 BPM -> %.1f (conf %.2f)", s3.bpm, s3.confidence))
        check(e3 < 0.06, String(format: "44.1 kHz phase error %.1f ms", e3 * 1000))

        // tempo sweep: several tempi from cold start, each with a fresh analyzer (octave errors show up here)
        var sweepBad: [String] = []
        for bpm in [65.0, 75, 85, 100, 110, 128, 150, 160, 175] {
            let a = BeatAnalyzer(sampleRate: sr)
            let r = track(bpm: bpm, seconds: 20, startAt: 0, sr: sr, rng: &rng)
            var q = 0
            var worst = 0.0, worstPh = 0.0
            while q + chunk <= r.samples.count {
                r.samples.withUnsafeBufferPointer { a.process($0.baseAddress! + q, count: chunk, endTime: Double(q + chunk) / sr) }
                q += chunk
                let t = Double(q) / sr
                if t > 12 && t < 18 {
                    worst = max(worst, abs(a.state.bpm / bpm - 1))
                    worstPh = max(worstPh, abs(a.state.lastBeatTime - nearest(a.state.lastBeatTime, in: r.beats)))
                }
            }
            print(String(format: "  sweep %.0f BPM: worst BPM error %.2f%%, worst phase error %.1f ms", bpm, worst * 100, worstPh * 1000))
            if worst >= 0.03 || worstPh >= 0.06 { sweepBad.append(String(format: "%.0f", bpm)) }
        }
        check(sweepBad.isEmpty, "tempo sweep 65-175 BPM all within 3% and 60 ms (bad: \(sweepBad))")

        poseTests()

        if failures > 0 { print("FAILED: \(failures)"); exit(1) }
        print("beat analysis tests passed")
    }
}

// MARK: dance pose

func channels(_ p: ReactionPose) -> [Double] {
    [p.headYaw, p.headPitch, p.headRoll, p.happyEyes, p.flipperRaiseL, p.flipperRaiseR, p.flipperSwingL, p.flipperSwingR,
     p.squash, p.bodyLean, p.rootX, p.rootY, p.rootRoll, p.rootYaw, p.feetRotL, p.feetRotR, p.feetLiftL, p.feetLiftR]
}

func beatState(now: Double, bpm: Double, conf: Double, anchor: Double, energy: Double = 0.7, hits: Int = 0, hitTime: Double = 0) -> BeatState {
    var s = BeatState()
    s.bpm = bpm; s.confidence = conf; s.stamp = now; s.energy = energy; s.bass = energy
    let per = 60 / bpm
    s.lastBeatTime = anchor + ((now - anchor) / per).rounded(.down) * per
    s.hitCount = hits; s.hitStrength = hits > 0 ? 0.9 : 0; s.hitTime = hitTime
    return s
}

func poseTests() {
    print("dance pose")
    let dt = 1.0 / 30
    // A: steady lock, 40 s, with a strong bass hit every 2 s
    var d = BeatDancer()
    var prev = channels(.neutral)
    var maxStep = 0.0, bad = false, maxAbs = [Double](repeating: 0, count: 18)
    var minY = 1.0, hopSeen = 0.0
    var t = 0.0
    var lockT = -1.0
    for f in 0..<(30 * 40) {
        t = Double(f) * dt
        let hits = Int(t / 2)
        let st = beatState(now: t, bpm: 120, conf: 0.9, anchor: 0.123, hits: hits, hitTime: Double(hits) * 2)
        let p = d.update(dt: dt, now: t, beat: st, active: true)
        let c = channels(p)
        if c.contains(where: { !$0.isFinite }) { bad = true }
        if d.lock >= 0.999 && lockT < 0 { lockT = t }
        if t > 5 {
            for i in c.indices { maxAbs[i] = max(maxAbs[i], abs(c[i])) }
            minY = min(minY, p.rootY); hopSeen = max(hopSeen, p.rootY)
        }
        if t > 5 { for i in c.indices { maxStep = max(maxStep, abs(c[i] - prev[i])) } }
        prev = c
    }
    // timing: the crouch (most negative squash within each beat) lands `lead` plus a little before the true beat
    do {
        var dd = BeatDancer(); var offs: [Double] = []
        let h = 1.0 / 240
        var best = (1.0, 0.0)
        for f in 0..<(240 * 20) {
            let tt = Double(f) * h
            let y = dd.update(dt: h, now: tt, beat: beatState(now: tt, bpm: 120, conf: 0.9, anchor: 0.123), active: true).squash
            if tt > 8 {
                let cyc = ((tt - 0.123 + 0.25) / 0.5).rounded(.down)        // cycle index, boundaries mid-way between beats
                if y < best.0 && Int(cyc) == Int(((best.1 - 0.123 + 0.25) / 0.5).rounded(.down)) { best = (y, tt) }
                else if Int(cyc) != Int(((best.1 - 0.123 + 0.25) / 0.5).rounded(.down)) {
                    if best.0 < 0 { offs.append(best.1 - (0.123 + 0.5 * (cyc - 1))) }
                    best = (y, tt)
                }
            }
        }
        let mo = offs.isEmpty ? 9 : offs.reduce(0, +) / Double(offs.count)
        check(offs.count > 10 && mo < 0.0 && mo > -0.1, String(format: "pose: crouch lands %.0f ms before the true beat (design: lead %.0f ms minus spring delay error)", mo * 1000, BeatDancer.Config().lead * 1000))
    }
    check(!bad, "pose: all channels finite")
    check(lockT > 0 && lockT < 3, String(format: "pose: lock reaches 1 after %.1f s", lockT))
    check(maxAbs[10] < 0.05 && maxAbs[11] < 0.12 && maxAbs[12] < 0.15 && maxAbs[8] < 0.12 && maxAbs[1] < 0.15 && maxAbs[2] < 0.15 && maxAbs[0] < 0.15,
          String(format: "pose: body channels bounded (rootX %.3f rootY %.3f roll %.3f squash %.3f pitch %.3f)", maxAbs[10], maxAbs[11], maxAbs[12], maxAbs[8], maxAbs[1]))
    check(maxAbs[4] < 1.2 && maxAbs[5] < 1.2 && maxAbs[6] < 0.5 && maxAbs[14] < 0.3 && maxAbs[16] < 0.06, "pose: flippers and feet bounded")
    check(minY > -0.001, String(format: "pose: never sinks below rest (min rootY %.4f, max %.3f incl. hops)", minY, hopSeen))
    check(maxStep < 0.12, String(format: "pose: no jumps at 30 fps, largest single-frame change %.3f", maxStep))

    // B: blend continuity with the fixed dance clip, confidence appears at 4 s and vanishes at 14 s (hysteresis in action)
    d = BeatDancer()
    var fixedT = 0.0
    var prevMix = channels(.neutral), prevFixed = channels(.neutral)
    var worstRatio = 0.0, mixStep = 0.0, fixedStep = 0.0
    var sawBlend = false, lockWhenOff = 1.0
    for f in 0..<(30 * 24) {
        t = Double(f) * dt
        fixedT = (fixedT + dt).truncatingRemainder(dividingBy: DanceReaction.duration)
        let fixed = DanceReaction.pose(at: fixedT)
        let conf = (t >= 4 && t < 14) ? 0.85 : 0.1
        let bp = d.update(dt: dt, now: t, beat: beatState(now: t, bpm: 124, conf: conf, anchor: 0.3), active: true)
        let mix = ReactionPose.mixed(fixed, bp, d.lock)
        let cm = channels(mix), cf = channels(fixed)
        if d.lock > 0.05 && d.lock < 0.95 { sawBlend = true }
        for i in cm.indices {
            let sm = abs(cm[i] - prevMix[i]), sf = abs(cf[i] - prevFixed[i])
            if f > 0 { mixStep = max(mixStep, sm); fixedStep = max(fixedStep, sf) }
            // a blend may not move a channel much faster than the two ingredients do on their own
            worstRatio = max(worstRatio, sm - 1.6 * max(sf, 0.05))
        }
        prevMix = cm; prevFixed = cf
        if t > 22 { lockWhenOff = d.lock }
    }
    check(sawBlend, "blend: lock ramps through intermediate values")
    check(worstRatio <= 0, String(format: "blend: no channel jumps beyond its ingredients (largest single-frame change %.3f, fixed clip alone %.3f)", mixStep, fixedStep))
    check(lockWhenOff < 0.01, "blend: falls back to the fixed dance after confidence drops")

    // C: tempo drift (124 -> 131 BPM) and an analyzer phase slip of 0.3 beat mid-way must not jump the pose
    d = BeatDancer()
    prev = channels(.neutral)
    var anchor = 0.3
    var driftStep = 0.0
    for f in 0..<(30 * 30) {
        t = Double(f) * dt
        let bpm = 124 + 7 * min(1, max(0, (t - 10) / 10))
        if f == 30 * 20 { anchor += 0.3 * 60 / bpm }
        let p = d.update(dt: dt, now: t, beat: beatState(now: t, bpm: bpm, conf: 0.8, anchor: anchor), active: true)
        let c = channels(p)
        if t > 5 { for i in c.indices { driftStep = max(driftStep, abs(c[i] - prev[i])) } }
        prev = c
    }
    check(driftStep < 0.12, String(format: "drift: tempo ramp and 0.3-beat phase slip stay smooth (largest step %.3f)", driftStep))

    // D: gating - active == false drops the beat dance quickly; a short confidence dip does not
    d = BeatDancer()
    for f in 0..<(30 * 6) { t = Double(f) * dt; _ = d.update(dt: dt, now: t, beat: beatState(now: t, bpm: 120, conf: 0.9, anchor: 0), active: true) }
    let before = d.lock
    for f in 0..<15 { t = 6 + Double(f) * dt; _ = d.update(dt: dt, now: t, beat: beatState(now: t, bpm: 120, conf: 0.05, anchor: 0), active: true) }
    check(before > 0.99 && d.lock > 0.99, "gate: a 0.5 s confidence dip keeps the beat dance")
    for f in 0..<20 { t = 6.5 + Double(f) * dt; _ = d.update(dt: dt, now: t, beat: beatState(now: t, bpm: 120, conf: 0.9, anchor: 0), active: false) }
    check(d.lock < 0.05, "gate: inactive (card open, sleeping, ...) drops it within ~0.6 s")
}
