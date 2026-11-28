import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

let dt = 1.0 / 30

/// Channel vector of a pose (the ones the layer drives).
func chans(_ p: ReactionPose) -> [Double] {
    [p.rootX, p.rootY, p.rootRoll, p.squash, p.bodyLean, p.headPitch, p.headRoll, p.headYaw,
     p.flipperRaiseL, p.flipperRaiseR, p.flipperSwingL, p.flipperSwingR, p.happyEyes]
}
func finite(_ p: ReactionPose) -> Bool { chans(p).allSatisfy { $0.isFinite } }

/// A locked beat at `bpm` on the uptime-like clock `now`.
func beat(_ bpm: Double, now: Double, conf: Double = 0.9, energy: Double = 0.7) -> BeatState {
    var b = BeatState()
    b.bpm = bpm; b.confidence = conf; b.energy = energy; b.bass = energy
    b.lastBeatTime = now - (now.truncatingRemainder(dividingBy: 60 / bpm)); b.stamp = now
    return b
}

func ctx(_ edit: (inout GrooveContext) -> Void = { _ in }) -> GrooveContext {
    var c = GrooveContext(); c.musicPlaying = true; edit(&c); return c
}

struct Run {
    var layer = GrooveLayer()
    var now = 1000.0
    var last = ReactionPose()
    var maxStep = [Double](repeating: 0, count: 13)
    var maxAbs = [Double](repeating: 0, count: 13)
    var bad = false
    var out = GrooveLayer.Output()
    mutating func step(bpm: Double = 120, conf: Double = 0.9, active: Bool = true, mode: GrooveMode = .walking,
                       intensity: Double = 1, reduce: Bool = false, yield: Double = 1, energy: Double = 0.7) {
        now += dt
        var i = GrooveLayer.Input(dt: dt, now: now, beat: beat(bpm, now: now, conf: conf, energy: energy), active: active, mode: mode)
        i.intensity = intensity; i.reduceMotion = reduce; i.standYield = yield
        out = layer.update(i)
        let c = chans(out.pose), l = chans(last)
        for k in 0..<c.count { maxStep[k] = max(maxStep[k], abs(c[k] - l[k])); maxAbs[k] = max(maxAbs[k], abs(c[k])) }
        if !finite(out.pose) { bad = true }
        last = out.pose
    }
    mutating func resetStats() { maxStep = [Double](repeating: 0, count: 13); maxAbs = maxStep }
    var peak: Double { maxAbs.prefix(12).max() ?? 0 }
    var peakStep: Double { maxStep.max() ?? 0 }
}

@main enum GrooveTests {
    static func main() {
    print("gate")
    do {
        check(GrooveGate.allows(ctx()), "music playing, calm -> allowed")
        check(!GrooveGate.allows(GrooveContext()), "no music -> off")
        check(!GrooveGate.allows(ctx { $0.prefOn = false }), "pref off -> off")
        for (name, e) in [("sleeping", { (c: inout GrooveContext) in c.sleeping = true }),
                          ("carried (drag / flight / fall)", { $0.carried = true }),
                          ("hopping", { $0.hopping = true }),
                          ("scene", { $0.sceneOn = true }),
                          ("poke / dizzy", { $0.reacting = true }),
                          ("yawn", { $0.yawning = true }),
                          ("needsYou / alert / finished / error", { $0.agentAttention = true }),
                          ("agent card open", { $0.cardOpen = true }),
                          ("other reaction clip", { $0.otherClip = true })] as [(String, (inout GrooveContext) -> Void)] {
            check(!GrooveGate.allows(ctx(e)), "\(name) -> off")
        }
    }

    print("amplitude / gating per state")
    do {
        var peaks: [GrooveMode: Double] = [:]
        for m in GrooveMode.allCases {
            var r = Run()
            for _ in 0..<150 { r.step(mode: m) }
            r.resetStats()
            for _ in 0..<150 { r.step(mode: m) }
            peaks[m] = r.peak
            check(!r.bad && r.peak > 0.01 && r.peak < 0.5, "\(m): active, peak \(String(format: "%.3f", r.peak)) in (0.01, 0.5)")
            check(r.out.weight > 0.99 && r.out.beatLocked, "\(m): weight 1, beat locked")
        }
        var sit = Run(), walk = Run()
        for _ in 0..<300 { sit.step(mode: .sitting); walk.step(mode: .walking) }
        // sitting: only head / sway; no flipper swing, no lift
        sit.resetStats(); for _ in 0..<120 { sit.step(mode: .sitting) }
        check(sit.maxAbs[10] == 0 && sit.maxAbs[11] == 0 && sit.maxAbs[1] == 0, "sitting: no flipper swing, no root lift")
        check(sit.maxAbs[5] > 0.02, "sitting: head bob present (\(String(format: "%.3f", sit.maxAbs[5])))")
        // inactive: nothing at all
        var off = Run()
        for _ in 0..<90 { off.step(active: false) }
        check(off.peak == 0, "inactive from the start: pose stays exactly zero")
        // fixed standing yield 0 -> nothing
        var y0 = Run(); for _ in 0..<200 { y0.step(mode: .standing, yield: 0) }
        check(y0.peak == 0, "standing with yield 0 (beat dance / fixed dance owns it): zero")
        // intensity ordering
        func pk(_ inten: Double, _ reduce: Bool = false) -> Double {
            var r = Run(); for _ in 0..<200 { r.step(mode: .standing, intensity: inten, reduce: reduce) }
            r.resetStats(); for _ in 0..<120 { r.step(mode: .standing, intensity: inten, reduce: reduce) }; return r.peak
        }
        check(pk(0.75) < pk(1.0) && pk(1.0) < pk(1.2), "intensity: Calm < Normal < Lively")
        check(pk(1.0, true) < 0.3 * pk(1.0), "reduce motion: well under 30% of normal (\(String(format: "%.3f", pk(1.0, true))) vs \(String(format: "%.3f", pk(1.0))))")
        // energy scales the beat amplitude
        func pe(_ e: Double) -> Double {
            var r = Run(); for _ in 0..<250 { r.step(mode: .standing, energy: e) }
            r.resetStats(); for _ in 0..<120 { r.step(mode: .standing, energy: e) }; return r.peak
        }
        check(pe(0.1) < pe(0.95), "song energy: quiet < loud")
    }

    print("free sway (no beat lock)")
    do {
        var r = Run()
        for _ in 0..<200 { r.step(conf: 0.0, mode: .standing) }
        r.resetStats(); for _ in 0..<150 { r.step(conf: 0.0, mode: .standing) }
        check(!r.out.beatLocked && r.out.weight > 0.99, "no beat: layer active but not locked")
        check(r.peak > 0.01 && r.peak < 0.25 && !r.bad, "gentle sway amplitude \(String(format: "%.3f", r.peak))")
        check(abs(r.out.bpm - 88) < 1, "free tempo ~88 BPM, independent of the song (\(String(format: "%.1f", r.out.bpm)))")
    }

    print("crossfade continuity")
    do {
        // steady-state per-frame step at 120 BPM is the reference
        var steady = 0.0
        for m in GrooveMode.allCases {
            var ref = Run(); for _ in 0..<300 { ref.step(mode: m) }
            ref.resetStats(); for _ in 0..<120 { ref.step(mode: m) }
            steady = max(steady, ref.peakStep)
        }
        var r = Run()
        func go(_ n: Int, _ f: (inout Run) -> Void) { for _ in 0..<n { f(&r) } }
        r.resetStats()
        go(150) { $0.step(mode: .walking) }                           // fade in
        go(150) { $0.step(mode: .standing) }                          // walk -> stand
        go(150) { $0.step(mode: .sitting) }                           // stand -> sit
        go(100) { $0.step(mode: .walking) }                           // sit -> walk (rapid)
        go(5) { $0.step(active: false, mode: .walking) }              // gate off mid-groove (needsYou, drag...)
        go(60) { $0.step(active: false, mode: .walking) }
        go(100) { $0.step(mode: .standing, yield: 0.0) }              // beat dance takes over the stand
        go(60) { $0.step(mode: .standing, yield: 1.0) }
        go(90) { $0.step(conf: 0.0, mode: .standing) }                // beat lost -> free sway
        go(90) { $0.step(conf: 0.9, mode: .standing) }                // beat found again
        go(60) { $0.step(conf: 0.9, mode: .walking, reduce: true) }   // reduce motion toggled live
        go(60) { $0.step(conf: 0.9, mode: .walking, reduce: false) }
        check(!r.bad, "all channels finite through the whole sequence")
        check(r.peakStep < 0.045, "max per-frame step over transitions \(String(format: "%.4f", r.peakStep)) < 0.045 (steady state \(String(format: "%.4f", steady)))")
        check(r.peakStep < 2.2 * steady + 0.005, "transitions are no jumpier than 2.2x the steady groove")
        // fade-in starts from exactly zero and has no first-frame jump
        var f = Run(); f.step(mode: .standing)
        check(f.peak < 0.002, "first active frame is still ~0 (\(f.peak))")
        // gate off: pose is zero after the 0.25 s fade
        var g = Run(); for _ in 0..<150 { g.step() }
        for _ in 0..<12 { g.step(active: false) }
        check(g.peak > 0 && g.out.weight == 0 && chans(g.out.pose).allSatisfy { $0 == 0 }, "gate off: pose exactly zero after 0.4 s")
        var h = Run(); for _ in 0..<150 { h.step() }
        for _ in 0..<5 { h.step(active: false) }
        check(h.out.weight < 0.5 && h.out.weight > 0, "gate off: crossfade still in progress after 0.17 s (no hard cut)")
        // master fade times
        var a = Run(); var n = 0
        while a.out.weight < 0.999 && n < 300 { a.step(); n += 1 }
        check(Double(n) * dt > 0.7 && Double(n) * dt < 0.95, "fade-in takes about 0.8 s (\(Double(n) * dt))")
        var b2 = Run(); for _ in 0..<200 { b2.step() }
        n = 0; while b2.out.weight > 0 && n < 300 { b2.step(active: false); n += 1 }
        check(Double(n) * dt > 0.2 && Double(n) * dt < 0.4, "fade-out takes about 0.25 s (\(Double(n) * dt))")
    }

    print("bounded / finite (hostile inputs)")
    do {
        var r = Run()
        let nasty: [(Double, Double, Double)] = [(.nan, 0.9, 0.5), (120, .nan, 0.5), (.infinity, 0.9, 0.5), (120, 0.9, .nan),
                                                  (-50, 0.9, 5), (1e9, 2, -3), (0, 0, 0), (120, 0.9, 1)]
        for _ in 0..<40 {
            for (bpm, conf, en) in nasty {
                r.now += dt
                var b = beat(120, now: r.now); b.bpm = bpm; b.confidence = conf; b.energy = en; b.bass = en
                var i = GrooveLayer.Input(dt: dt, now: r.now, beat: b, active: true, mode: GrooveMode.allCases.randomElement()!)
                i.intensity = [-1, 0, 1, 7, .nan].randomElement()!
                let o = r.layer.update(i)
                if !finite(o.pose) { r.bad = true }
                if chans(o.pose).contains(where: { abs($0) > 1.0 }) { r.bad = true }
            }
        }
        check(!r.bad, "NaN / inf / negative / huge inputs: output finite and |channel| < 1")
        var d = GrooveLayer()
        var i = GrooveLayer.Input(dt: 5, now: 0, beat: beat(120, now: 0), active: true, mode: .standing)
        var o = d.update(i); i.dt = -3; o = d.update(i); i.dt = .nan; o = d.update(i)
        check(finite(o.pose), "huge / negative / NaN dt tolerated")
        // very long run: clock stays finite
        var lr = Run(); for _ in 0..<(30 * 3600) { lr.step(mode: .standing) }
        check(!lr.bad && lr.out.beatPos.isFinite && lr.out.beatPos < 1e7, "1 h at 30 fps: finite, clock bounded (\(lr.out.beatPos))")
    }

    print("lock hysteresis")
    do {
        var r = Run()
        for _ in 0..<5 { r.step() }
        check(!r.out.beatLocked, "not locked after 0.17 s of good beat")
        for _ in 0..<30 { r.step() }
        check(r.out.beatLocked, "locked after ~0.5 s")
        for _ in 0..<15 { r.step(conf: 0.1) }
        check(r.out.beatLocked, "short confidence dip (0.5 s) keeps the lock")
        for _ in 0..<30 { r.step(conf: 0.1) }
        check(!r.out.beatLocked, "lost after >1 s below 0.3")
        var s = Run(); for _ in 0..<60 { s.step() }; s.step(active: false)
        check(!s.out.beatLocked, "gate off drops the lock immediately")
        // tempo follows the analyzer smoothly
        var t = Run(); for _ in 0..<120 { t.step(bpm: 100) }
        var maxJump = 0.0; var prev = t.out.bpm
        for _ in 0..<90 { t.step(bpm: 150); maxJump = max(maxJump, abs(t.out.bpm - prev)); prev = t.out.bpm }
        check(abs(t.out.bpm - 150) < 3 && maxJump < 4, "tempo 100 -> 150 BPM glides (max per-frame change \(String(format: "%.2f", maxJump)) BPM)")
    }

    print("walk cadence")
    do {
        let c = WalkCadence()
        let lo = c.bounds.lowerBound, hi = c.bounds.upperBound
        // plan: step-per-beat ratio and clamping for many tempi and base rates
        var allIn = true
        for bpm in stride(from: 60.0, through: 180.0, by: 5) {
            for base in [0.75, 1.0, 1.35] {
                var cc = WalkCadence()
                var stepPhase = 0.0, beatPos = 0.0, mul = 1.0
                var minM = 10.0, maxM = 0.0
                for _ in 0..<(30 * 20) {
                    mul = cc.update(dt: dt, enabled: true, bpm: bpm, beatPos: beatPos, stepPhase: stepPhase, baseRate: base)
                    stepPhase += dt * 3.2 * base * mul
                    beatPos += dt * bpm / 60
                    minM = min(minM, mul); maxM = max(maxM, mul)
                }
                if minM < lo - 1e-9 || maxM > hi + 1e-9 || !mul.isFinite { allIn = false }
            }
        }
        check(allIn, "multiplier stays inside \(String(format: "%.2f", lo))...\(String(format: "%.2f", hi)) for 60-180 BPM at base rates 0.75/1/1.35")
        // lock: when unclamped, foot contacts end up on the beat
        for bpm in [96.0, 120.0, 150.0, 170.0] {
            var cc = WalkCadence(); var sp = 0.3, bp = 0.0, mul = 1.0
            let (k, raw) = WalkCadence.plan(bpm: bpm, baseRate: 1)
            for _ in 0..<(30 * 40) {
                mul = cc.update(dt: dt, enabled: true, bpm: bpm, beatPos: bp, stepPhase: sp, baseRate: 1)
                sp += dt * 3.2 * mul; bp += dt * bpm / 60
            }
            var err = sp - k * bp; err -= err.rounded()
            let inRange = raw >= 0.85 && raw <= 1.2
            if inRange { check(abs(err) < 0.06, "\(Int(bpm)) BPM (k=\(k), raw \(String(format: "%.2f", raw))): foot contacts on the beat, phase error \(String(format: "%.3f", err)) steps") }
            else { check(mul <= hi && mul >= lo, "\(Int(bpm)) BPM (raw \(String(format: "%.2f", raw))): clamped to \(String(format: "%.2f", mul)), no phase lock needed") }
        }
        // smooth across a tempo change
        var cc = WalkCadence(); var sp = 0.0, bp = 0.0, prev = 1.0, maxD = 0.0, mul = 1.0
        for f in 0..<(30 * 40) {
            let bpm = f < 600 ? 100.0 : (f < 900 ? 160.0 : 75.0)
            mul = cc.update(dt: dt, enabled: true, bpm: bpm, beatPos: bp, stepPhase: sp, baseRate: 1)
            maxD = max(maxD, abs(mul - prev) / dt); prev = mul
            sp += dt * 3.2 * mul; bp += dt * bpm / 60
        }
        check(maxD <= 0.5 + 1e-9, "tempo changes 100 -> 160 -> 75: multiplier slew <= 0.5/s (max \(String(format: "%.3f", maxD))/s)")
        // enable / disable glides back to 1
        var e = WalkCadence(); var m = 1.0
        for _ in 0..<150 { m = e.update(dt: dt, enabled: true, bpm: 140, beatPos: 0.2, stepPhase: 0, baseRate: 1) }
        let held = m
        var maxStep2 = 0.0
        for _ in 0..<150 { let n2 = e.update(dt: dt, enabled: false, bpm: 140, beatPos: 0.2, stepPhase: 0, baseRate: 1); maxStep2 = max(maxStep2, abs(n2 - m)); m = n2 }
        check(held != 1 && abs(m - 1) < 0.01 && maxStep2 < 0.02, "disabled: glides back to 1 (was \(String(format: "%.3f", held)), per-frame step <= \(String(format: "%.4f", maxStep2)))")
        // no beat / hostile input -> 1
        var z = WalkCadence(); var zm = 1.0
        for bpm in [0.0, .nan, .infinity, -5, 1e9, 20] { for _ in 0..<60 { zm = z.update(dt: dt, enabled: true, bpm: bpm, beatPos: .nan, stepPhase: .infinity, baseRate: 1) } }
        check(zm == 1, "no / invalid beat -> multiplier exactly 1")
        var big = WalkCadence(); let bm = big.update(dt: 100, enabled: true, bpm: 140, beatPos: 0, stepPhase: 0, baseRate: 1)
        check(abs(bm - 1) <= 0.5 * 0.1 + 1e-9, "dt is clamped: one huge frame cannot jump the multiplier")
        // step-per-beat ratio picks the least change
        check(WalkCadence.plan(bpm: 120, baseRate: 1).k == 2 || abs(WalkCadence.plan(bpm: 120, baseRate: 1).raw - 1) < 0.4, "plan picks a sensible ratio")
    }

    print("roaming eagerness")
    do {
        check(GrooveRoam.pauseFactor(grooving: true, reduceMotion: false) == 0.8, "music + groove: pauses 20% shorter")
        check(GrooveRoam.pauseFactor(grooving: false, reduceMotion: false) == 1, "no music / pref off: unchanged")
        check(GrooveRoam.pauseFactor(grooving: true, reduceMotion: true) == 1, "reduce motion: unchanged")
        check(GrooveLogic.intensity(activityIndex: 0) < GrooveLogic.intensity(activityIndex: 1) && GrooveLogic.intensity(activityIndex: 1) < GrooveLogic.intensity(activityIndex: 2), "activity -> intensity monotone")
        check(GrooveLogic.intensity(activityIndex: 99) == GrooveLogic.intensity(activityIndex: 2) && GrooveLogic.intensity(activityIndex: -4) == GrooveLogic.intensity(activityIndex: 0), "activity index clamped")
        let d = UserDefaults(suiteName: "groove-test-\(UUID().uuidString)")!
        check(MusicPrefs.grooveEnabled(d), "pref default on")
        d.set(false, forKey: MusicPrefs.grooveKey)
        check(!MusicPrefs.grooveEnabled(d) && MusicPrefs.grooveKey == "pengu.pref.musicGroove", "pref key pengu.pref.musicGroove read live")
    }

    print("ReactionPose.add")
    do {
        var base = ReactionPose(); base.headPitch = 0.1; base.happyEyes = 0.2; base.sprites = [ReactionSprite(kind: .heart)]
        var l = ReactionPose(); l.headPitch = 0.05; l.happyEyes = 0.5; l.rootY = 0.01
        let s = ReactionPose.add(base, l)
        check(abs(s.headPitch - 0.15) < 1e-12 && s.happyEyes == 0.5 && s.rootY == 0.01 && s.sprites.count == 1 && s.eyeOpen == 1, "sums motion channels, keeps sprites")
    }

    print(failures == 0 ? "PASS" : "FAILED (\(failures))")
    exit(failures == 0 ? 0 : 1)

    }
}
