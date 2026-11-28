import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

func vec(_ p: SitPose) -> [Double] { [p.drop, p.lean, p.feetRot, p.flipperSettle, p.squash, p.headPitch, p.eyeOpen, p.breath, p.depth] }

@main struct SitTests {
    static func main() {
        let dt = 1.0 / 30

        // --- sit down then stand up, continuity at 30 and 60 Hz
        for hz in [30.0, 60.0] {
            let d = 1 / hz
            var m = SitMotion(); var last = vec(SitPose())
            var maxStep = 0.0, bad = false, maxDepth = 0.0
            for i in 0..<Int(hz * 4) {
                let sitting = Double(i) * d > 0.3 && Double(i) * d < 2.2
                let p = m.update(dt: d, sitting: sitting)
                let v = vec(p); if !v.allSatisfy({ $0.isFinite }) { bad = true }
                if i > 0 { maxStep = max(maxStep, zip(v, last).map { abs($0 - $1) }.max()!) }
                last = v; maxDepth = max(maxDepth, p.depth)
            }
            check(!bad, "no NaN/inf sit cycle at \(Int(hz)) Hz")
            check(maxStep < 2.8 / hz, "sit/stand step bounded at \(Int(hz)) Hz (max \(String(format: "%.4f", maxStep)))")
            check(m.progress == 0, "back to standing at \(Int(hz)) Hz")
            check(abs(maxDepth - 1) < 1e-9, "full depth reached")
        }

        // --- a reversal in the middle of a transition is continuous
        do {
            var m = SitMotion(); var last = vec(SitPose()); var maxStep = 0.0
            for i in 0..<150 {
                let t = Double(i) * dt
                let sitting = t < 0.35 || (t > 0.5 && t < 0.62) || t > 0.8 && t < 1.5
                let v = vec(m.update(dt: dt, sitting: sitting))
                if i > 0 { maxStep = max(maxStep, zip(v, last).map { abs($0 - $1) }.max()!) }
                last = v
            }
            check(maxStep < 0.09, "interrupted transitions stay continuous (max \(String(format: "%.4f", maxStep)))")
        }

        // --- steady states have no transition extras
        do {
            var m = SitMotion(); var p = SitPose()
            for _ in 0..<120 { p = m.update(dt: dt, sitting: true) }
            check(abs(p.squash) < 1e-3 && p.depth == 1, "seated hold: no squash leftover")
            for _ in 0..<120 { p = m.update(dt: dt, sitting: false) }
            check(abs(p.squash) < 1e-3 && p.depth == 0 && p.drop == 0, "standing: no pose leftover")
        }

        // --- transition has anticipation and squash (not a plain ease)
        do {
            var m = SitMotion(); var minSq = 0.0, maxSq = 0.0
            for _ in 0..<60 { let p = m.update(dt: dt, sitting: true); minSq = min(minSq, p.squash); maxSq = max(maxSq, p.squash) }
            check(maxSq > 0.01 && minSq < -0.02, "sit-down has anticipation (+) and landing squash (-)")
        }

        // --- busy (clip / alert / mood playing): pose capped so it does not stack
        do {
            var m = SitMotion(); var p = SitPose()
            for _ in 0..<150 { p = m.update(dt: dt, sitting: true, busy: true) }
            check(p.depth <= SitMotion.busyDepth + 1e-3 && p.depth > 0.3, "busy caps depth at \(SitMotion.busyDepth) (got \(String(format: "%.2f", p.depth)))")
            for _ in 0..<150 { p = m.update(dt: dt, sitting: true, busy: false) }
            check(p.depth > 0.99, "depth recovers when the clip ends")
        }

        // --- reduce motion: no anticipation / squash, still reaches the pose, quick
        do {
            var m = SitMotion(); var maxAbsSq = 0.0; var steps = 0
            while m.progress < 1 && steps < 200 { let p = m.update(dt: dt, sitting: true, reduceMotion: true); maxAbsSq = max(maxAbsSq, abs(p.squash)); steps += 1 }
            check(maxAbsSq < 1e-6, "reduce motion: no squash extras")
            check(Double(steps) * dt < 0.6, "reduce motion: sits quickly (\(steps) frames)")
        }

        // --- bad dt never poisons the state
        do {
            var m = SitMotion(); _ = m.update(dt: .nan, sitting: true); _ = m.update(dt: -1, sitting: true); _ = m.update(dt: 5, sitting: true)
            check(vec(m.update(dt: dt, sitting: true)).allSatisfy { $0.isFinite }, "NaN / negative / huge dt handled")
        }

        // --- sitting composes with the groove layer's sitting mode: summed channels stay bounded and continuous
        do {
            var layer = GrooveLayer(); var m = SitMotion(); var now = 1000.0
            var lastSq = 0.0, maxStep = 0.0, maxSq = 0.0
            for i in 0..<300 {
                now += dt
                var b = BeatState(); b.bpm = 120; b.confidence = 0.9; b.energy = 0.7; b.stamp = now; b.lastBeatTime = now - now.truncatingRemainder(dividingBy: 0.5)
                let sitting = Double(i) * dt > 0.5
                let g = layer.update(GrooveLayer.Input(dt: dt, now: now, beat: b, active: true, mode: sitting ? .sitting : .standing))
                let sp = m.update(dt: dt, sitting: sitting)
                let sq = g.pose.squash + sp.squash
                if i > 0 { maxStep = max(maxStep, abs(sq - lastSq)) }
                lastSq = sq; maxSq = max(maxSq, abs(sq))
                if !sq.isFinite { check(false, "groove + sit finite") }
            }
            check(maxStep < 0.04 && maxSq < 0.15, "groove + sit squash bounded (step \(String(format: "%.4f", maxStep)), max \(String(format: "%.3f", maxSq)))")
        }

        // --- carry pendulum
        func run(_ vel: (Double) -> Double, secs: Double = 4, active: Bool = true, reduce: Bool = false, hz: Double = 30) -> [Double] {
            var p = CarryPendulum(); var out: [Double] = []
            for i in 0..<Int(secs * hz) { out.append(p.update(dt: 1 / hz, velX: vel(Double(i) / hz), active: active, reduceMotion: reduce)) }
            return out
        }
        let right = run { $0 > 1 && $0 < 2 ? 600 : 0 }
        let left = run { $0 > 1 && $0 < 2 ? -600 : 0 }
        let minR = right.min()!, maxR = right.max()!
        check(minR < -0.1, "dragging right tilts clockwise (negative roll), min \(String(format: "%.3f", minR))")
        check(left.max()! > 0.1, "dragging left tilts the other way")
        check(abs(minR + left.max()!) < 0.04, "sway is symmetric in velocity sign")
        check(right.allSatisfy { $0.isFinite && abs($0) <= CarryPendulum.maxTilt + CarryPendulum.idleSway + 1e-9 }, "sway bounded")
        check(maxR > 0.0, "damped pendulum overshoots back past zero")
        let tail = run({ $0 > 1 && $0 < 2 ? 600 : 0 }, secs: 8).suffix(30)
        check(tail.allSatisfy { abs($0) <= CarryPendulum.idleSway + 1e-3 }, "settles to the idle sway when the hand stops")
        for hz in [30.0, 60.0, 120.0] {
            let r = run({ $0 > 1 && $0 < 1.5 ? 2000 : 0 }, hz: hz)   // huge velocity clamps
            var ms = 0.0; for i in 1..<r.count { ms = max(ms, abs(r[i] - r[i - 1])) }
            check(ms < 0.08 && r.allSatisfy { abs($0) <= 0.36 }, "fast drag continuous and bounded at \(Int(hz)) Hz (step \(String(format: "%.3f", ms)))")
        }
        let off = run({ _ in 800 }, secs: 2, active: false)
        check(off.allSatisfy { abs($0) < 1e-9 }, "inactive (drag scene owns the sway): no double sway")
        var handoff = CarryPendulum(); var last = 0.0; var ms = 0.0
        for i in 0..<120 {
            let r = handoff.update(dt: dt, velX: 500, active: i < 40, reduceMotion: false)
            if i > 0 { ms = max(ms, abs(r - last)) }; last = r
        }
        check(ms < 0.05 && abs(last) < 0.01, "scene takes over smoothly (step \(String(format: "%.3f", ms)))")
        let rm = run({ $0 > 1 && $0 < 2 ? 600 : 0 }, reduce: true)
        check(rm.min()! > right.min()! * 0.5 && rm.allSatisfy { abs($0) < 0.12 }, "reduce motion: much smaller sway")
        let still = run({ _ in 0 }, reduce: true)
        check(still.suffix(60).allSatisfy { abs($0) < 1e-9 }, "reduce motion, hand still: no idle sway")
        let nan = run({ _ in .nan }, secs: 1)
        check(nan.allSatisfy { $0.isFinite }, "NaN velocity ignored")

        print(failures == 0 ? "PASS" : "FAILED: \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
