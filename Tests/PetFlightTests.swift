import Foundation
import CoreGraphics

// Pure-logic tests for release classification, velocity estimation and throw-flight physics.
nonisolated(unsafe) var failures = 0
func check(_ c: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if !c() { failures += 1; print("FAIL line \(line): \(msg)") }
}

struct SplitMix: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@main struct Tests {
    static func samples(_ v: CGVector, from p0: CGPoint, t0: Double, count: Int, dt: Double, jitter: CGFloat = 0,
                        rng: inout SplitMix) -> [PetLogic.PointerSample] {
        (0..<count).map { i in
            let t = t0 + Double(i) * dt
            let jx = jitter == 0 ? 0 : CGFloat.random(in: -jitter...jitter, using: &rng)
            let jy = jitter == 0 ? 0 : CGFloat.random(in: -jitter...jitter, using: &rng)
            return PetLogic.PointerSample(t: t, p: CGPoint(x: p0.x + v.dx * CGFloat(t - t0) + jx, y: p0.y + v.dy * CGFloat(t - t0) + jy))
        }
    }

    static func main() {
        var rng = SplitMix(s: 42)
        // Classification
        check(PetLogic.classifyRelease(speed: 0) == .drop, "0 drop")
        check(PetLogic.classifyRelease(speed: 224.9) == .drop, "224.9 drop")
        check(PetLogic.classifyRelease(speed: 225) == .throw, "225 throw")
        check(PetLogic.classifyRelease(speed: 1149) == .throw, "1149 throw")
        check(PetLogic.classifyRelease(speed: 1150) == .rocket, "1150 rocket")
        check(PetLogic.classifyRelease(speed: 5000) == .rocket, "5000 rocket")

        // Velocity estimation
        let v0 = CGVector(dx: 600, dy: -300)
        let s1 = samples(v0, from: CGPoint(x: 100, y: 500), t0: 10, count: 7, dt: 1.0 / 60, rng: &rng)
        let e1 = PetLogic.releaseVelocity(samples: s1, now: s1.last!.t)
        check(abs(e1.dx - 600) < 1 && abs(e1.dy + 300) < 1, "constant velocity \(e1)")
        // old samples outside the window are ignored (pointer was slow, then fast)
        let slow = samples(CGVector(dx: 10, dy: 0), from: .zero, t0: 0, count: 10, dt: 1.0 / 60, rng: &rng)
        let fast = samples(v0, from: CGPoint(x: 50, y: 50), t0: 1.0, count: 7, dt: 1.0 / 60, rng: &rng)
        let e2 = PetLogic.releaseVelocity(samples: slow + fast, now: fast.last!.t)
        check(abs(e2.dx - 600) < 1, "window ignores old samples \(e2)")
        // stale: pointer stopped 0.5 s before release
        let e3 = PetLogic.releaseVelocity(samples: s1, now: s1.last!.t + 0.5)
        check(e3 == .zero, "stale -> zero")
        check(PetLogic.releaseVelocity(samples: [], now: 1) == .zero, "empty")
        check(PetLogic.releaseVelocity(samples: [s1[0]], now: s1[0].t) == .zero, "single")
        check(PetLogic.releaseVelocity(samples: [s1[0], s1[1]], now: s1[1].t) == .zero, "span under 20 ms")
        // jitter robustness (0.5 pt noise on a 800 pt/s flick)
        var worst: CGFloat = 0
        for _ in 0..<300 {
            let v = CGVector(dx: CGFloat.random(in: -900...900, using: &rng), dy: CGFloat.random(in: -900...900, using: &rng))
            let s = samples(v, from: CGPoint(x: 300, y: 300), t0: 5, count: 7, dt: 1.0 / 60, jitter: 0.5, rng: &rng)
            let e = PetLogic.releaseVelocity(samples: s, now: s.last!.t)
            worst = max(worst, hypot(e.dx - v.dx, e.dy - v.dy))
        }
        check(worst < 60, "jitter error \(worst)")
        // cap
        let huge = samples(CGVector(dx: 9000, dy: 0), from: .zero, t0: 0, count: 7, dt: 1.0 / 60, rng: &rng)
        let eh = PetLogic.releaseVelocity(samples: huge, now: huge.last!.t)
        check(abs(hypot(eh.dx, eh.dy) - PetLogic.maxReleaseSpeed) < 0.5, "cap \(eh)")

        // Fall speed limit
        var y: CGFloat = 800, v: CGFloat = 0
        for _ in 0..<120 { let r = PetLogic.fallStep(y: y, v: v, floorY: 0, dt: 1.0 / 60, speedLimit: 90); y = r.y; v = r.v }
        check(v <= 90.001 && v > 89, "limit v \(v)")
        let free = PetLogic.fallStep(y: 800, v: 1000, floorY: 0, dt: 1.0 / 60)
        check(free.v > 1000, "no limit unchanged")

        // Bounds
        let vf = CGRect(x: 0, y: 80, width: 1440, height: 800)
        let body = CGRect(x: 60, y: 20, width: 80, height: 180)
        let floorY: CGFloat = 70
        let b = FlightBounds.make(visibleFrame: vf, body: body, floorY: floorY)
        check(b.xMin == -60 && b.xMax == 1440 - 140 && b.yMax == 880 - 200, "bounds \(b)")
        let c = b.clamp(x: -999, y: 99999)
        check(c.x == b.xMin && c.y == b.yMax, "clamp")
        let tiny = FlightBounds.make(visibleFrame: CGRect(x: 0, y: 0, width: 10, height: 10), body: body, floorY: 70)
        check(tiny.xMax >= tiny.xMin && tiny.yMax >= tiny.floorY, "tiny bounds sane")

        // Contact: energy never increases, normal speed shrinks by restitution
        for _ in 0..<2000 {
            var s = FlightState(x: 500, y: floorY, velocity: .zero, bounds: b)
            s.vx = CGFloat.random(in: -900...900, using: &rng)
            s.vy = CGFloat.random(in: -1500 ... -1, using: &rng)
            s.spin = Double.random(in: -12...12, using: &rng)
            let before = PetFlight.kinetic(s), vin = -s.vy
            var ev: [FlightEvent] = []
            PetFlight.contact(&s, nx: 0, ny: 1, surface: .floor, dt: 1.0 / 120, events: &ev)
            check(PetFlight.kinetic(s) <= before + 1e-6, "floor contact adds energy")
            check(s.vy >= 0 && s.vy <= vin * PetFlight.restitution + 1e-3, "rebound speed \(s.vy) from \(vin)")
        }
        // Bounce apexes shrink monotonically
        do {
            var s = FlightState(x: 500, y: 600, velocity: .zero, bounds: b)
            var apexes: [CGFloat] = []
            var lastVy: CGFloat = 0
            var settled = false
            for _ in 0..<(60 * 20) {
                let ev = PetFlight.step(&s, bounds: b, dt: 1.0 / 60)
                if lastVy > 0 && s.vy <= 0 { apexes.append(s.y) }
                lastVy = s.vy
                if ev.contains(.settled) { settled = true; break }
            }
            check(settled, "vertical drop settles")
            check(apexes.count >= 2, "bounces happened \(apexes.count)")
            for i in 1..<max(1, apexes.count) { check(apexes[i] < apexes[i - 1], "apex not decreasing \(apexes)") }
        }

        // Wall / ceiling decisions
        func hit(_ nx: CGFloat, _ ny: CGFloat, _ surf: PetFlight.Surface, speed: CGFloat) -> (FlightState, [FlightEvent]) {
            var s = FlightState(x: 500, y: 300, velocity: .zero, bounds: b)
            s.vx = -nx * speed; s.vy = -ny * speed
            var ev: [FlightEvent] = []
            PetFlight.contact(&s, nx: nx, ny: ny, surface: surf, dt: 1.0 / 120, events: &ev)
            return (s, ev)
        }
        let w1 = hit(1, 0, .wall, speed: 326)
        check(w1.1 == [.wallSplat(side: -1)] && w1.0.phase == .stuckWall(side: -1), "left splat")
        let w2 = hit(-1, 0, .wall, speed: 400)
        check(w2.1 == [.wallSplat(side: 1)], "right splat")
        let w3 = hit(1, 0, .wall, speed: 300)
        check(w3.0.phase == .flying && w3.0.vx > 0 && w3.1.count == 1, "soft wall bounces")
        if case .bounce(let sp, let n) = w3.1[0] { check(sp == 300 && n == CGVector(dx: 1, dy: 0), "bounce payload") } else { check(false, "bounce event") }
        let c1 = hit(0, -1, .ceiling, speed: 330)
        check(c1.1 == [.ceilingBonk] && c1.0.phase == .stuckCeiling, "bonk")
        let c2 = hit(0, -1, .ceiling, speed: 200)
        check(c2.0.phase == .flying && c2.0.vy < 0, "soft ceiling bounces")
        let f1 = hit(0, 1, .floor, speed: 2000)
        check(f1.0.phase == .flying, "floor never sticks")
        // stuck wall slides down then releases
        var sw = w1.0
        var done = false
        for _ in 0..<(120 * 3) {
            _ = PetFlight.step(&sw, bounds: b, dt: 1.0 / 120)
            if sw.phase == .flying { done = true; break }
        }
        check(done && sw.vx > 0, "wall stick releases away from wall")
        var sc = c1.0
        done = false
        for _ in 0..<(120 * 3) {
            _ = PetFlight.step(&sc, bounds: b, dt: 1.0 / 120)
            if sc.phase == .flying { done = true; break }
        }
        check(done && sc.vy < 0, "ceiling stick releases downward")

        // Randomised flights: stay inside bounds, always settle well before the hard cap
        var maxT = 0.0
        var settledCount = 0
        let trials = 3000
        for i in 0..<trials {
            let frame = i % 2 == 0 ? vf : CGRect(x: -1920, y: 0, width: 1920, height: 1080)
            let bb = FlightBounds.make(visibleFrame: frame, body: body, floorY: frame.minY - body.minY + 2)
            let x0 = CGFloat.random(in: bb.xMin...bb.xMax, using: &rng)
            let y0 = CGFloat.random(in: bb.floorY...bb.yMax, using: &rng)
            let sp = CGFloat.random(in: 225...1650, using: &rng)
            let ang = Double.random(in: 0..<(2 * .pi), using: &rng)
            let vel = CGVector(dx: sp * CGFloat(cos(ang)), dy: sp * CGFloat(sin(ang)))
            var s = FlightState(x: x0, y: y0, velocity: vel, bounds: bb)
            var ok = false
            var steps = 0
            while steps < 60 * 20 {
                let dt = i % 3 == 0 ? 1.0 / 30 : 1.0 / 60
                let ev = PetFlight.step(&s, bounds: bb, dt: dt)
                steps += 1
                check(s.x >= bb.xMin - 1e-3 && s.x <= bb.xMax + 1e-3 && s.y >= bb.floorY - 1e-3 && s.y <= bb.yMax + 1e-3,
                      "left bounds \(s.x),\(s.y) \(bb)")
                if ev.contains(.settled) { ok = true; break }
            }
            check(ok, "never settled: trial \(i) v=\(vel)")
            if ok { settledCount += 1 }
            maxT = max(maxT, s.t)
            check(s.t < PetFlight.hardTimeCap, "needed the hard cap: trial \(i) t=\(s.t)")
            check(s.phase == .settled && s.y == bb.floorY && s.vx == 0 && s.vy == 0, "final state")
        }
        print("flights settled \(settledCount)/\(trials), longest \(String(format: "%.2f", maxT)) s")
        check(maxT < 10, "longest flight \(maxT)")

        // Feel statistics under the current PetFlight.Tuning: NaN-free, bounded, sane bounce counts, settle-time distribution,
        // at 60 / 100 / 160 % pet size (time must not change with size; lengths and speeds scale).
        var medianBySize: [Double] = []
        for scale: CGFloat in [0.6, 1.0, 1.6] {
            var times: [Double] = [], floorBounces: [Int] = []
            var splats = 0, bonks = 0
            let n = 1500
            for i in 0..<n {
                let bb = FlightBounds.make(visibleFrame: vf, body: body, floorY: 70)
                let sp = CGFloat.random(in: 225...1650, using: &rng) * scale
                let ang = Double.random(in: 0..<(2 * .pi), using: &rng)
                var s = FlightState(x: CGFloat.random(in: bb.xMin...bb.xMax, using: &rng), y: CGFloat.random(in: bb.floorY...bb.yMax, using: &rng),
                                    velocity: CGVector(dx: sp * CGFloat(cos(ang)), dy: sp * CGFloat(sin(ang))), bounds: bb, scale: scale)
                var done = false
                var st = false, bk = false
                for _ in 0..<(60 * 20) {
                    let ev = PetFlight.step(&s, bounds: bb, dt: i % 2 == 0 ? 1.0 / 60 : 1.0 / 30)
                    check(s.x.isFinite && s.y.isFinite && s.vx.isFinite && s.vy.isFinite && s.spin.isFinite, "NaN/inf in flight")
                    check(s.x >= bb.xMin - 1e-3 && s.x <= bb.xMax + 1e-3 && s.y >= bb.floorY - 1e-3 && s.y <= bb.yMax + 1e-3, "left bounds at scale \(scale)")
                    for e in ev { if case .wallSplat = e { st = true }; if case .ceilingBonk = e { bk = true } }
                    if ev.contains(.settled) { done = true; break }
                }
                check(done, "no settle at scale \(scale)")
                times.append(s.t); floorBounces.append(s.bounces)
                if st { splats += 1 }; if bk { bonks += 1 }
            }
            times.sort()
            let med = times[n / 2], p90 = times[n * 9 / 10], mx = times.last!
            let meanB = Double(floorBounces.reduce(0, +)) / Double(n), maxB = floorBounces.max()!
            print(String(format: "scale %.1f: settle median %.2f p90 %.2f max %.2f s; floor bounces mean %.1f max %d; splat %.0f%% bonk %.0f%%",
                         Double(scale), med, p90, mx, meanB, maxB, 100 * Double(splats) / Double(n), 100 * Double(bonks) / Double(n)))
            check(mx < 8, "settle max \(mx) at scale \(scale)")
            check(maxB <= 12, "bounce count \(maxB)")
            check(med > 0.8 && med < 4.5, "median settle \(med)")
            medianBySize.append(med)
        }
        check(abs(medianBySize[0] - medianBySize[2]) < 1.5, "settle time should be roughly size independent \(medianBySize)")

        // Reference throws (printed for tuning; coarse sanity bounds): peak height above the floor and time to settle.
        func ref(_ name: String, _ vx: CGFloat, _ vy: CGFloat, y0: CGFloat = 70) -> (peak: CGFloat, t: Double) {
            var s = FlightState(x: 600, y: y0, velocity: CGVector(dx: vx, dy: vy), bounds: b)
            var peak: CGFloat = 0
            for _ in 0..<(120 * 20) { let e = PetFlight.step(&s, bounds: b, dt: 1.0 / 120); peak = max(peak, s.y - b.floorY); if e.contains(.settled) { break } }
            print(String(format: "  %@ v=(%.0f,%.0f): peak %.0f pt, settle %.2f s", name, Double(vx), Double(vy), Double(peak), s.t))
            return (peak, s.t)
        }
        let up400 = ref("toss up", 0, 400), up800 = ref("toss up", 0, 800)
        _ = ref("arc45 400", 283, 283); _ = ref("arc45 800", 566, 566); _ = ref("flat 600", 600, 0, y0: 200)
        check(up400.peak > 60 && up400.peak < 100, "400 pt/s toss peak \(up400.peak)")
        check(up800.peak > 250 && up800.peak < 340, "800 pt/s toss peak \(up800.peak)")
        check(PetFlight.gravity >= 900 && PetFlight.gravity <= 1100, "gravity in the intended range")

        if failures == 0 { print("PASS pet flight tests") } else { print("\(failures) FAILURES"); exit(1) }
    }
}
