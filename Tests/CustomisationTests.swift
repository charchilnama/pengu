import Foundation
import CoreGraphics

// Pure-logic tests for the panel customisation settings: defaults / reset / persistence, size scaling math, clamping to
// the screen, scaled physics, activity levels, idle-reaction scheduler, reduce-motion gating, fur quality.
nonisolated(unsafe) var failures = 0
func check(_ c: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if !c() { failures += 1; print("FAIL line \(line): \(msg)") }
}
func near(_ a: CGFloat, _ b: CGFloat, _ tol: CGFloat = 0.01) -> Bool { abs(a - b) <= tol }

struct Lcg { var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) } }

@main struct Tests {
    static func main() {
        // ---- defaults, clamping, reset
        let d = PetPrefs()
        check(d.sizePercent == 100 && d.scale == 1 && d.walkFactor == 1, "defaults size/speed")
        check(d.activity == .normal && d.idleReactions == .normal, "defaults behaviour")
        check(d.fallScenes && d.throwEffects && !d.reduceMotion && d.alwaysOnTop && d.allSpaces && d.furQuality == .auto, "defaults flags")
        var p = PetPrefs(); p.sizePercent = 10; check(p.scale == 0.6, "size clamps low"); p.sizePercent = 999; check(p.scale == 1.6, "size clamps high")
        p.walkSpeedPercent = 1; check(p.walkFactor == 0.5, "speed clamps low"); p.walkSpeedPercent = 900; check(p.walkFactor == 1.5, "speed clamps high")
        check(p.clamped.sizePercent == 160 && p.clamped.walkSpeedPercent == 150, "clamped()")

        var q = PetPrefs()
        q.sizePercent = 130; q.walkSpeedPercent = 70; q.activity = .lively; q.idleReactions = .often
        q.fallScenes = false; q.throwEffects = false; q.reduceMotion = true; q.alwaysOnTop = false; q.allSpaces = false; q.furQuality = .high
        var r = q; r.reset(.size)
        check(r.sizePercent == 100 && r.walkSpeedPercent == 70 && r.activity == .lively, "reset(size) touches only size")
        r = q; r.reset(.behaviour)
        check(r.walkSpeedPercent == 100 && r.activity == .normal && r.idleReactions == .normal && r.sizePercent == 130, "reset(behaviour)")
        r = q; r.reset(.effects)
        check(r.fallScenes && r.throwEffects && !r.reduceMotion && !r.alwaysOnTop, "reset(effects)")
        r = q; r.reset(.window); check(r.alwaysOnTop && r.allSpaces && r.furQuality == .high, "reset(window)")
        r = q; r.reset(.quality); check(r.furQuality == .auto && !r.allSpaces, "reset(quality)")
        r = q; for s in PetPrefs.Section.allCases { r.reset(s) }
        check(r == PetPrefs(), "reset all sections = defaults")

        // ---- persistence
        let suite = "pengu.test.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        check(PetPrefs.load(from: ud) == PetPrefs(), "empty store loads defaults")
        q.save(to: ud)
        check(PetPrefs.load(from: ud) == q, "save/load round trip")
        ud.set(5000.0, forKey: PetPrefs.Key.size); ud.set(99, forKey: PetPrefs.Key.activity); ud.set("x", forKey: PetPrefs.Key.fall)
        let bad = PetPrefs.load(from: ud)
        check(bad.sizePercent == 160 && bad.activity == .normal && bad.fallScenes == true && bad.throwEffects == q.throwEffects, "invalid values: clamp / default / keep valid")
        ud.removePersistentDomain(forName: suite)

        // ---- reduce-motion gating
        check(PetPrefs().allowsFallScenes && PetPrefs().allowsThrowEffects && PetPrefs().allowsSmallDropScene, "all allowed by default")
        var g = PetPrefs(); g.fallScenes = false
        check(!g.allowsFallScenes && g.allowsThrowEffects && g.allowsSmallDropScene, "fall scenes off only")
        g = PetPrefs(); g.throwEffects = false
        check(g.allowsFallScenes && !g.allowsThrowEffects, "throw effects off only")
        g = PetPrefs(); g.reduceMotion = true
        check(!g.allowsFallScenes && !g.allowsThrowEffects && !g.allowsSmallDropScene, "reduce motion disables all scenes")

        // ---- fur quality
        check(FurQuality.auto.shellScale(auto: 0.7) == 0.7 && FurQuality.low.shellScale(auto: 0.7) == 0.5
              && FurQuality.low.shellScale(auto: 0.5) == 0.5 && FurQuality.high.shellScale(auto: 0.5) == 1, "fur quality mapping")

        // ---- geometry scaling
        let base = PetGeometry.panelSize
        for k in [0.6, 1.0, 1.6] as [CGFloat] {
            PetGeometry.scale = k
            check(near(PetGeometry.windowSize.width, base.width * k) && near(PetGeometry.windowSize.height, base.height * k), "window size \(k)")
            check(near(PetGeometry.windowFeet.x, PetGeometry.windowSize.width / 2, 0.6), "feet centred \(k)")
            check(near(PetGeometry.windowFeet.y, PetGeometry.feetPoint.y * k), "feet y scales \(k)")
            let body = PetGeometry.windowBodyRect
            check(body.minX >= 0 && body.maxX <= PetGeometry.windowSize.width && body.maxY <= PetGeometry.windowSize.height && body.minY >= 0, "body inside window \(k)")
            check(PetGeometry.isOverWindowBody(CGPoint(x: body.midX, y: body.midY)), "hit centre \(k)")
            check(!PetGeometry.isOverWindowBody(CGPoint(x: body.minX - 3 * k, y: body.midY + body.height * 0.45)), "miss outside \(k)")
            // the hit area scales with the pet: the same design point is a hit at every size
            let dp = CGPoint(x: PetGeometry.bodyRect.midX + 20, y: PetGeometry.bodyRect.midY + 10)
            check(PetGeometry.isOverWindowBody(CGPoint(x: dp.x * k, y: dp.y * k)), "design point hit \(k)")
        }
        PetGeometry.scale = 1

        // ---- resize: bottom centre fixed, floor, clamping to the screen
        let vf = CGRect(x: 0, y: 25, width: 1440, height: 850)
        func resize(_ ox: CGFloat, _ oy: CGFloat, from a: CGFloat, to b: CGFloat, grounded: Bool) -> CGPoint {
            PetGeometry.scale = a; let of = PetGeometry.windowFeet
            PetGeometry.scale = b; let nf = PetGeometry.windowFeet, ns = PetGeometry.windowSize
            let floor = PetLogic.floorY(visibleMinY: vf.minY, feetY: nf.y)
            return PetLogic.resizedOrigin(origin: CGPoint(x: ox, y: oy), oldFeet: of, newFeet: nf, newSize: ns, visibleFrame: vf, floorY: floor, grounded: grounded)
        }
        PetGeometry.scale = 1
        let floor1 = PetLogic.floorY(visibleMinY: vf.minY, feetY: PetGeometry.windowFeet.y)
        let o = resize(600, floor1, from: 1, to: 1.6, grounded: true)
        PetGeometry.scale = 1.6
        check(near(o.x + PetGeometry.windowFeet.x, 600 + 100, 0.7), "feet centre x kept on grow: \(o.x + PetGeometry.windowFeet.x)")
        check(near(o.y, PetLogic.floorY(visibleMinY: vf.minY, feetY: PetGeometry.windowFeet.y)), "grounded: on the floor")
        // at the right edge: clamped inside the roaming range
        let edge = resize(vf.maxX - 200, floor1, from: 1, to: 1.6, grounded: true)
        let range = PetLogic.walkRange(visibleFrame: vf, panelWidth: 320)
        check(edge.x <= range.upperBound + 0.001 && edge.x >= range.lowerBound - 0.001, "clamped to the screen on the right: \(edge.x) in \(range)")
        let left = resize(-40, floor1, from: 1, to: 1.6, grounded: true)
        check(left.x >= range.lowerBound - 0.001, "clamped on the left")
        // airborne near the top: stays under the screen top, feet y kept when there is room
        PetGeometry.scale = 1
        let mid = resize(600, 400, from: 1, to: 1.6, grounded: false)
        PetGeometry.scale = 1.6
        check(near(mid.y + PetGeometry.windowFeet.y, 400 + PetGeometry.feetPoint.y, 0.7), "airborne: feet y kept")
        let top = resize(600, 840, from: 1, to: 1.6, grounded: false)
        check(top.y + 384 <= vf.maxY + 0.001, "never above the top of the screen: \(top.y)")
        // shrink then grow returns to the same place
        PetGeometry.scale = 1
        let a1 = resize(600, floor1, from: 1, to: 0.6, grounded: true)
        PetGeometry.scale = 0.6
        let feet06 = PetGeometry.windowFeet
        PetGeometry.scale = 1
        check(near(a1.x + feet06.x, 700, 0.7), "shrink keeps feet centre")
        PetGeometry.scale = 1

        // ---- scaled fall: same time, lengths and speeds scale
        func fall(scale k: CGFloat, height h: CGFloat, limit: CGFloat? = nil) -> (t: Double, speed: CGFloat) {
            var y = h * k, v: CGFloat = 0, t = 0.0
            while t < 20 {
                let s = PetLogic.fallStep(y: y, v: v, floorY: 0, dt: 1.0 / 240, speedLimit: limit.map { $0 * k }, scale: k)
                t += 1.0 / 240; y = s.y; v = s.v
                if let l = s.landedSpeed { return (t, l) }
            }
            return (t, 0)
        }
        let f1 = fall(scale: 1, height: 200), f16 = fall(scale: 1.6, height: 200), f06 = fall(scale: 0.6, height: 200)
        check(abs(f1.t - f16.t) < 0.01 && abs(f1.t - f06.t) < 0.01, "fall time independent of size: \(f1.t) \(f16.t) \(f06.t)")
        check(near(f16.speed / 1.6, f1.speed, 1.5) && near(f06.speed / 0.6, f1.speed, 1.5), "landing speed scales (design speed equal): \(f1.speed) \(f16.speed) \(f06.speed)")
        let p1 = fall(scale: 1, height: 400, limit: 90), p16 = fall(scale: 1.6, height: 400, limit: 90)
        check(abs(p1.t - p16.t) < 0.02 && near(p16.speed / 1.6, 90, 1), "parachute limit scales: \(p1) \(p16)")
        check(near(PetLogic.hopOffset(progress: 0.5, scale: 1.6), PetLogic.hopHeight * 1.6) && near(PetLogic.hopOffset(progress: 0.5), PetLogic.hopHeight), "hop height scales")

        // ---- scaled flight: self-similar (same time, same events, positions x scale)
        func flight(scale k: CGFloat) -> (t: Double, bounces: Int, x: CGFloat, y: CGFloat, evSpeeds: [CGFloat]) {
            let b = FlightBounds(xMin: 0, xMax: 4000 * k, floorY: 0, yMax: 2000 * k)
            var s = FlightState(x: 1500 * k, y: 300 * k, velocity: CGVector(dx: 500 * k, dy: 300 * k), bounds: b, scale: k)
            var sp: [CGFloat] = []
            var t = 0.0
            while s.phase != .settled && t < 30 {
                for e in PetFlight.step(&s, bounds: b, dt: 1.0 / 60) { if case .bounce(let v, _) = e { sp.append(v) } }
                t += 1.0 / 60
            }
            return (t, s.bounces, s.x, s.y, sp)
        }
        let fl1 = flight(scale: 1), fl16 = flight(scale: 1.6), fl06 = flight(scale: 0.6)
        check(abs(fl1.t - fl16.t) < 0.1 && abs(fl1.t - fl06.t) < 0.1, "flight time independent of size: \(fl1.t) \(fl16.t) \(fl06.t)")
        check(fl1.bounces == fl16.bounces && fl1.bounces == fl06.bounces && fl1.bounces > 0, "same bounce count \(fl1.bounces) \(fl16.bounces) \(fl06.bounces)")
        check(near(fl16.x / 1.6, fl1.x, 4) && near(fl06.x / 0.6, fl1.x, 4), "rest position scales: \(fl1.x) \(fl16.x) \(fl06.x)")
        check(fl1.evSpeeds.count == fl16.evSpeeds.count && zip(fl1.evSpeeds, fl16.evSpeeds).allSatisfy { near($0, $1, 3) }, "events report design speeds")
        // release speed cap scales
        let capB = FlightBounds(xMin: -1e5, xMax: 1e5, floorY: 0, yMax: 1e5)
        let capped = FlightState(x: 0, y: 100, velocity: CGVector(dx: 100000, dy: 0), bounds: capB, scale: 1.6)
        check(near(hypot(capped.vx, capped.vy), PetLogic.maxReleaseSpeed * 1.6, 0.5), "release cap scales")
        check(near(CGFloat(PetFlight.launchSpin(vx: 520 * 1.6, scale: 1.6)), CGFloat(PetFlight.launchSpin(vx: 520)), 1e-6), "launch spin is size independent")

        // ---- planning: speed factor, walking distance, activity level
        var rng = Lcg(s: 7)
        var walks = [0, 0, 0], rests = [0, 0, 0]
        for (i, lvl) in ActivityLevel.allCases.enumerated() {
            for _ in 0..<4000 {
                let pl = PetLogic.plan(x: 500, range: 0...1400, roaming: true, multiScreen: false, level: lvl) { rng.next() }
                if pl.activity == .walk { walks[i] += 1 }
                if pl.activity == .rest { rests[i] += 1 }
            }
        }
        check(walks[0] < walks[1] && walks[1] < walks[2], "walks increase with activity \(walks)")
        check(rests[0] > rests[1] && rests[1] > rests[2], "rests decrease with activity \(rests)")
        check(abs(Double(walks[1]) / 4000 - 0.55) < 0.03, "normal = original 55 % walks: \(walks[1])")
        check(ActivityLevel.calm.pauseFactor > 1 && ActivityLevel.lively.pauseFactor < 1, "pause factors")
        check(PetLogic.pauseDuration(roll: 0.5, level: .normal) == PetLogic.lerp(PetLogic.pauseBetween, 0.5), "normal pause unchanged")
        check(PetLogic.sleepDelay(minutes: 5, roll: 0.5, level: .calm) < PetLogic.sleepDelay(minutes: 5, roll: 0.5, level: .lively)
              && PetLogic.sleepDelay(minutes: 0, roll: 0.5, level: .calm) == .infinity, "sleep delay by level, Never stays never")
        func walkPlan(_ f: Double, scale k: CGFloat) -> PetPlan {
            var r = Lcg(s: 3)
            while true {
                let pl = PetLogic.plan(x: 500, range: 0...1400, roaming: true, multiScreen: false, speedFactor: f, scale: k) { r.next() }
                if pl.activity == .walk { return pl }
            }
        }
        let w50 = walkPlan(0.5, scale: 1), w100 = walkPlan(1, scale: 1), w150 = walkPlan(1.5, scale: 1)
        check(near(w50.speed * 2, w100.speed, 0.01) && near(w150.speed, w100.speed * 1.5, 0.01), "walk speed factor")
        check(PetLogic.walkSpeedRange.contains(w100.speed), "100 % within the original range")
        let w16 = walkPlan(1, scale: 1.6)
        check(abs(w16.targetX - 500) >= PetLogic.minWalkDistance * 1.6 - 0.01, "min walk distance scales")
        check(PetLogic.noticesCursor(distance: 200, scale: 1.6) && !PetLogic.noticesCursor(distance: 200), "notice distance scales")

        // ---- idle reaction scheduler
        var r1 = Lcg(s: 11)
        var off = IdleReactionScheduler(frequency: .off, random: { r1.next() })
        var fired = 0
        for _ in 0..<20000 { if off.tick(dt: 1, eligible: true) != nil { fired += 1 } }
        check(fired == 0, "Off never fires")
        for f in [IdleFrequency.rare, .normal, .often] {
            var rr = Lcg(s: UInt64(f.rawValue) * 99 + 5)
            var sch = IdleReactionScheduler(frequency: f, random: { rr.next() })
            var gaps: [Double] = [], since = 0.0
            var names = Set<String>()
            for _ in 0..<(60 * 3600) {
                since += 0.1
                if let n = sch.tick(dt: 0.1, eligible: true) { gaps.append(since); since = 0; names.insert(n) }
            }
            let iv = f.interval!
            check(gaps.count > 20, "\(f) fires: \(gaps.count)")
            check(gaps.allSatisfy { $0 >= iv.lowerBound - 0.15 && $0 <= iv.upperBound + 0.15 }, "\(f) gaps inside \(iv): \(gaps.min() ?? 0)...\(gaps.max() ?? 0)")
            check(names == Set(IdleReactionScheduler.reactions), "\(f) uses all four reactions: \(names)")
        }
        var rr = Lcg(s: 21)
        var sch = IdleReactionScheduler(frequency: .normal, random: { rr.next() })
        let before = sch.remaining
        for _ in 0..<5000 { _ = sch.tick(dt: 1, eligible: false) }
        check(sch.remaining == before, "clock does not run while not eligible (busy, walking, card open, asleep)")
        sch.setFrequency(.off)
        var any = false
        for _ in 0..<5000 { if sch.tick(dt: 1, eligible: true) != nil { any = true } }
        check(!any, "switching to Off stops it live")
        sch.setFrequency(.often)
        check(sch.remaining >= 18 && sch.remaining <= 40, "switching on re-rolls the delay: \(sch.remaining)")
        check(Set(IdleReactionScheduler.reactions) == ["stretch", "head-scratch", "love", "wink"], "reaction names")
        check(abs((IdleFrequency.normal.interval!.lowerBound + IdleFrequency.normal.interval!.upperBound) / 2 - 65) < 1, "Normal about one per 40-90 s")

        if failures == 0 { print("PASS customisation tests") } else { print("\(failures) FAILURES"); exit(1) }
    }
}
