import Foundation

@main struct BeatKitTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ ok: Bool, _ name: String) { if ok { print("  ok  \(name)") } else { print("  FAIL \(name)"); failed += 1 } }
    static func main() {
        let hits: [(at: Double, stop: Double)] = [(0.6, 0.08), (1.4, 0.05)]
        let total = BeatKit.totalStop(hits)
        check(abs(total - 0.13) < 1e-12, "totalStop")
        var prev = BeatKit.hitStop(0, hits: hits), mono = true, cont = true
        var t = 0.0
        while t < 3 {
            t += 0.001
            let u = BeatKit.hitStop(t, hits: hits)
            if u < prev - 1e-12 { mono = false }
            if abs(u - prev) > 0.0011 { cont = false }
            prev = u
        }
        check(mono, "hitStop monotone"); check(cont, "hitStop continuous (no jumps)")
        check(BeatKit.hitStop(0, hits: hits) == 0 && BeatKit.hitStop(0.5, hits: hits) == 0.5, "identity before the first hit")
        check(BeatKit.hitStop(0.6, hits: hits) == 0.6 && BeatKit.hitStop(0.66, hits: hits) == 0.6 && abs(BeatKit.hitStop(0.6799, hits: hits) - 0.6) < 1e-12, "frozen at the impact")
        check(abs(BeatKit.hitStop(0.78, hits: hits) - 0.70) < 1e-12, "shifted by stop after the hit")
        check(abs(BeatKit.hitStop(3.0, hits: hits) - (3.0 - total)) < 1e-12, "end = t - sum(stops)")
        check(BeatKit.hitStop(0.9, hits: []) == 0.9, "no hits is identity")
        check(BeatKit.hitStop(0.7, hits: [(0.6, 0.0)]) == 0.7, "zero stop is identity")
        let ts = stride(from: 0.0, through: 1.0, by: 0.005).map { $0 }
        check(ts.allSatisfy { BeatKit.anticipate($0, at: 0.5) >= -1 - 1e-12 && BeatKit.anticipate($0, at: 0.5) <= 1 + 1e-12 }, "anticipate in -1...1")
        check(BeatKit.anticipate(0, at: 0.5) == 0 && abs(BeatKit.anticipate(0.5, at: 0.5) - 1) < 1e-12 && abs(BeatKit.anticipate(0.44, at: 0.5) + 1) < 1e-9, "anticipate neutral start, -1 at wind-up, +1 at hit")
        var ac = true, p = BeatKit.anticipate(0, at: 0.5)
        for x in ts { let v = BeatKit.anticipate(x, at: 0.5); if abs(v - p) > 0.3 { ac = false }; p = v }
        check(ac, "anticipate continuous")
        check(BeatKit.hit(0.4, at: 0.5) == 0 && BeatKit.hit(0.54, at: 0.5) == 1 && BeatKit.hit(1.5, at: 0.5) == 0, "hit envelope neutral at ends, 1 during the stop")
        check(BeatKit.settle(0.4, at: 0.5) == 0 && abs(BeatKit.settle(0.5, at: 0.5) - 1) < 1e-12 && abs(BeatKit.settle(5, at: 0.5)) < 1e-6, "settle starts at 1 and dies out")
        check(BeatKit.wobble(0.5, at: 0.5) == 0 && abs(BeatKit.wobble(6, at: 0.5)) < 1e-6, "wobble neutral at ends")
        check(abs(BeatKit.overshoot(0, 0.2, 0.6)) < 1e-12 && abs(BeatKit.overshoot(1, 0.2, 0.6) - 1) < 1e-12 && ts.contains { BeatKit.overshoot($0, 0.2, 0.6) > 1.05 }, "overshoot goes past 1 and lands on 1")
        check(BeatKit.hold(0, 0.2, 0.8) == 0 && BeatKit.hold(0.5, 0.2, 0.8) == 1 && BeatKit.hold(1.0, 0.2, 0.8) == 0, "hold envelope")
        check(BeatKit.pulse(0.1, at: 0.2, width: 0.4) == 0 && abs(BeatKit.pulse(0.4, at: 0.2, width: 0.4) - 1) < 1e-12 && BeatKit.pulse(0.7, at: 0.2, width: 0.4) < 1e-12, "pulse")
        check(BeatKit.ramp(0, 0.1, 0.2) == 0 && BeatKit.ramp(1, 0.1, 0.2) == 1, "ramp ends")
        check(BeatKit.reactionDelay == 0.10, "reactionDelay")
        if failed > 0 { print("FAILED \(failed)"); exit(1) }
        print("beatkit tests passed")
    }
}
