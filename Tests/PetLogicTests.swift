import Foundation
import CoreGraphics

// Pure-logic tests for PetLogic. Built by test-pet-logic.sh.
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
    static func main() {
        let vf = CGRect(x: 0, y: 80, width: 1440, height: 800)
        // walkRange
        let r = PetLogic.walkRange(visibleFrame: vf, panelWidth: 140)
        check(r.lowerBound == -28 && r.upperBound == 1440 - 140 + 28, "walkRange \(r)")
        let tiny = PetLogic.walkRange(visibleFrame: CGRect(x: 0, y: 0, width: 50, height: 50), panelWidth: 140)
        check(tiny.lowerBound <= tiny.upperBound, "walkRange tiny")
        // floor
        check(PetLogic.floorY(visibleMinY: 80, feetY: 20) == 62, "floorY")
        // stepToward
        var s = PetLogic.stepToward(0, target: 100, speed: 50, dt: 0.5)
        check(s.x == 25 && !s.arrived, "step")
        s = PetLogic.stepToward(90, target: 100, speed: 50, dt: 0.5)
        check(s.x == 100 && s.arrived, "arrive")
        s = PetLogic.stepToward(100, target: 0, speed: 50, dt: 1.0 / 60)
        check(s.x < 100 && s.x > 99, "step left constant speed")
        // clamp
        let o = PetLogic.clampDragOrigin(CGPoint(x: -500, y: 5000), panelSize: CGSize(width: 140, height: 180),
                                         visibleFrame: vf, margin: 24, floorY: 62)
        check(o.x == 24 && o.y == 880 - 180 - 24, "clamp hi \(o)")
        let o2 = PetLogic.clampDragOrigin(CGPoint(x: 5000, y: -5), panelSize: CGSize(width: 140, height: 180),
                                          visibleFrame: vf, margin: 24, floorY: 62)
        check(o2.x == 1440 - 140 - 24 && o2.y == 62, "clamp lo \(o2)")
        // direction
        check(PetLogic.direction(from: 0, to: 5, keeping: -1) == 1, "dir right")
        check(PetLogic.direction(from: 5, to: 0, keeping: 1) == -1, "dir left")
        check(PetLogic.direction(from: 5, to: 5, keeping: -1) == -1, "dir keep")
        // hop
        check(PetLogic.hopOffset(progress: 0) == 0 && abs(PetLogic.hopOffset(progress: 0.5) - 28) < 1e-9
              && abs(PetLogic.hopOffset(progress: 1)) < 1e-9, "hop arc")
        // fall
        var y: CGFloat = 600, v: CGFloat = 0, landed: CGFloat? = nil, steps = 0, maxV: CGFloat = 0
        while landed == nil && steps < 10000 {
            let f = PetLogic.fallStep(y: y, v: v, floorY: 62, dt: 1.0 / 60)
            y = f.y; v = f.v; landed = f.landedSpeed; steps += 1
            if landed == nil { maxV = max(maxV, v) }
        }
        check(landed != nil && y == 62, "lands")
        check((landed ?? 0) <= 1400 && maxV <= 1400, "fall capped")
        let short = PetLogic.fallStep(y: 70, v: 0, floorY: 62, dt: 1.0 / 60)
        check(short.landedSpeed == nil && short.y < 70, "short fall continues")
        // cursor / sleep
        check(PetLogic.noticesCursor(distance: 129) && !PetLogic.noticesCursor(distance: 131), "notice")
        check(PetLogic.isCursorActive(distance: 100, moved: 5) && !PetLogic.isCursorActive(distance: 100, moved: 0)
              && !PetLogic.isCursorActive(distance: 400, moved: 5), "cursor active")
        check(PetLogic.sleepDelay(roll: 0) == 180 && PetLogic.sleepDelay(roll: 1) == 300, "sleepDelay")
        // user-chosen sleep time (panel setting): minutes +/- 15 %, 0 = never
        check(abs(PetLogic.sleepDelay(minutes: 5, roll: 0.5) - 300) < 1e-9, "sleepDelay 5 min middle")
        check(abs(PetLogic.sleepDelay(minutes: 5, roll: 0) - 255) < 1e-9 && abs(PetLogic.sleepDelay(minutes: 5, roll: 1) - 345) < 1e-9, "sleepDelay 5 min range")
        check(PetLogic.sleepDelay(minutes: 0, roll: 0.3) == .infinity, "sleepDelay never")
        check(!PetLogic.shouldSleep(idleFor: 1e9, delay: .infinity, cursorDistance: 1000), "never sleeps with an infinite delay")
        check(PetLogic.shouldSleep(idleFor: 200, delay: 180, cursorDistance: 500), "sleeps")
        check(!PetLogic.shouldSleep(idleFor: 100, delay: 180, cursorDistance: 500), "not yet")
        check(!PetLogic.shouldSleep(idleFor: 200, delay: 180, cursorDistance: 100), "cursor near")
        // activity weights
        check(PetLogic.nextActivity(roll: 0.1, roaming: true) == .walk
              && PetLogic.nextActivity(roll: 0.6, roaming: true) == .lookAround
              && PetLogic.nextActivity(roll: 0.8, roaming: true) == .hop
              && PetLogic.nextActivity(roll: 0.95, roaming: true) == .rest, "activity buckets")
        check(PetLogic.nextActivity(roll: 0.1, roaming: false) != .walk, "no walk when roaming off")
        // walk target
        var g = SplitMix(s: 42)
        for _ in 0..<2000 {
            let x = CGFloat.random(in: r, using: &g)
            let t = PetLogic.walkTarget(from: x, range: r, side: Double.random(in: 0..<1, using: &g),
                                        pos: Double.random(in: 0..<1, using: &g))
            check(t != nil && abs(t! - x) >= 80 - 1e-6 && r.contains(t!), "walkTarget \(x) \(String(describing: t))")
        }
        check(PetLogic.walkTarget(from: 0, range: 0...70, side: 0.5, pos: 0.5) == nil, "no room")
        // plan with seeded RNG
        var counts: [PetActivity: Int] = [:]
        var rng = SplitMix(s: 7)
        for _ in 0..<5000 {
            let p = PetLogic.plan(x: 500, range: r, roaming: true, multiScreen: true) { Double.random(in: 0..<1, using: &rng) }
            counts[p.activity, default: 0] += 1
            switch p.activity {
            case .walk: check((40...55).contains(p.speed) && abs(p.targetX - 500) >= 80, "walk plan")
            case .lookAround: check((2...5).contains(p.duration), "look dur")
            case .rest: check((3...8).contains(p.duration), "rest dur")
            default: break
            }
        }
        let walkish = Double((counts[.walk] ?? 0) + (counts[.travel] ?? 0)) / 5000
        let travelShare = Double(counts[.travel] ?? 0) / Double((counts[.walk] ?? 0) + (counts[.travel] ?? 0))
        check(abs(walkish - 0.55) < 0.04, "walk share \(walkish)")
        check(abs(travelShare - 0.15) < 0.04, "travel share \(travelShare)")
        var rng2 = SplitMix(s: 7)
        let single = PetLogic.plan(x: 500, range: r, roaming: true, multiScreen: false) { Double.random(in: 0..<1, using: &rng2) }
        check(single.activity != .travel, "no travel single screen")
        // easing
        check(PetLogic.easeInOut(0) == 0 && PetLogic.easeInOut(1) == 1 && PetLogic.easeInOut(0.5) == 0.5, "ease")

        if failures == 0 { print("PASS PetLogicTests") } else { print("\(failures) FAILURE(S)"); exit(1) }
    }
}
