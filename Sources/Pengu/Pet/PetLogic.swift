import Foundation
import CoreGraphics

// Portions adapted from Coucou (MIT, © Louis Raillé): walkRange, clampOrigin, stepToward,
// fall velocity and the activity-roll idea (DesktopMochiLogic.swift).

/// What Pengu does next while roaming.
enum PetActivity: Equatable {
    case walk, lookAround, hop, rest
    /// Eased move to another screen.
    case travel
}

/// A planned activity with its parameters.
struct PetPlan: Equatable {
    var activity: PetActivity
    /// Seconds (lookAround / rest). Walks and hops are driven by distance / fixed duration.
    var duration: Double = 0
    /// Walk target (panel origin x). Unused for other activities.
    var targetX: CGFloat = 0
    /// Walk speed in pt/s.
    var speed: CGFloat = 0
}

/// Pure pet logic (no AppKit): fully unit-testable.
enum PetLogic {
    // MARK: Constants
    static let walkSpeedRange: ClosedRange<CGFloat> = 40...55
    static let minWalkDistance: CGFloat = 80
    static let hopDuration: Double = 0.55
    static let hopHeight: CGFloat = 28
    static let travelDuration: Double = 0.9
    static let travelChance: Double = 0.15
    static let noticeDistance: CGFloat = 130
    static let sleepCursorDistance: CGFloat = 150
    static let sleepDelayRange: ClosedRange<Double> = 180...300
    static let lookDuration: ClosedRange<Double> = 2...5
    static let restDuration: ClosedRange<Double> = 3...8
    static let pauseBetween: ClosedRange<Double> = 0.4...1.2
    static let dragMargin: CGFloat = 24
    static let dragThreshold: CGFloat = 3
    static let gravity: CGFloat = 2400
    static let maxFallSpeed: CGFloat = 1400
    static let floorLift: CGFloat = 2

    // MARK: Geometry

    /// Panel origin y that puts the feet (at `feetY` above the panel bottom) on the bottom of `visibleMinY`.
    static func floorY(visibleMinY: CGFloat, feetY: CGFloat) -> CGFloat {
        visibleMinY - feetY + floorLift
    }

    /// Range of panel origin x that keeps the body on screen (0.2 panel-width edge allowance).
    static func walkRange(visibleFrame: CGRect, panelWidth: CGFloat) -> ClosedRange<CGFloat> {
        let edge = panelWidth * 0.2
        let lo = visibleFrame.minX - edge
        let hi = max(lo, visibleFrame.maxX - panelWidth + edge)
        return lo...hi
    }

    static func stepToward(_ x: CGFloat, target: CGFloat, speed: CGFloat, dt: Double) -> (x: CGFloat, arrived: Bool) {
        let maxStep = speed * CGFloat(dt)
        let d = target - x
        if abs(d) <= maxStep { return (target, true) }
        return (x + (d > 0 ? maxStep : -maxStep), false)
    }

    /// Clamp a panel origin to `visibleFrame` with `margin` at the sides and top; y never goes below `floorY`.
    static func clampDragOrigin(_ o: CGPoint, panelSize: CGSize, visibleFrame: CGRect,
                                margin: CGFloat, floorY: CGFloat) -> CGPoint {
        let xHi = max(visibleFrame.minX + margin, visibleFrame.maxX - panelSize.width - margin)
        let yHi = max(floorY, visibleFrame.maxY - panelSize.height - margin)
        return CGPoint(x: min(max(o.x, visibleFrame.minX + margin), xHi),
                       y: min(max(o.y, floorY), yHi))
    }

    static func clamp(_ x: CGFloat, to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(x, range.lowerBound), range.upperBound)
    }

    static func direction(from x: CGFloat, to target: CGFloat, keeping last: CGFloat) -> CGFloat {
        target > x ? 1 : (target < x ? -1 : last)
    }

    // MARK: Motion curves

    /// Hop arc height at progress 0...1 (sine).
    static func hopOffset(progress: Double, scale: CGFloat = 1) -> CGFloat {
        hopHeight * scale * CGFloat(sin(Double.pi * min(max(progress, 0), 1)))
    }

    static func easeInOut(_ t: Double) -> Double {
        let c = min(max(t, 0), 1)
        return c * c * (3 - 2 * c)
    }

    /// Fall integration. `y` is the panel origin y, `v` the downward speed. Returns the landing speed when touched down.
    /// `speedLimit` (parachute, hat...) clamps the downward speed when non-nil.
    /// `scale` = pet size factor: lengths and speeds scale, time does not (a 160 % pet falls the same way, bigger).
    /// All speeds here (`v`, `speedLimit`, the landing speed) are real window pt/s.
    static func fallStep(y: CGFloat, v: CGFloat, floorY: CGFloat, dt: Double,
                         speedLimit: CGFloat? = nil, scale: CGFloat = 1) -> (y: CGFloat, v: CGFloat, landedSpeed: CGFloat?) {
        var nv = min(v + gravity * scale * CGFloat(dt), maxFallSpeed * scale)
        if let lim = speedLimit { nv = min(nv, max(0, lim)) }
        let ny = y - nv * CGFloat(dt)
        if ny <= floorY { return (floorY, 0, nv) }
        return (ny, nv, nil)
    }

    // MARK: Release (drop / throw / rocket)

    /// Release speed (pt/s) from which a release is a throw / a rocket. (Prototype drag-throw.html: 450 / 2300 px/s at 2x.)
    static let throwSpeed: CGFloat = 225
    static let rocketSpeed: CGFloat = 1150
    /// Release velocity cap (pt/s).
    static let maxReleaseSpeed: CGFloat = 1650
    /// Window of recent pointer samples used for the release velocity (seconds).
    static let velocityWindow: Double = 0.1

    enum ReleaseKind: Equatable { case drop, `throw`, rocket }

    static func classifyRelease(speed: CGFloat) -> ReleaseKind {
        if speed >= rocketSpeed { return .rocket }
        if speed >= throwSpeed { return .throw }
        return .drop
    }

    struct PointerSample: Equatable {
        var t: Double
        var p: CGPoint
    }

    /// Pointer velocity (pt/s, screen coordinates, y up) from recent samples: least-squares slope of x(t) and y(t)
    /// over the samples within `window` of `now`. Fewer than 2 samples or a span under 20 ms gives zero (a pointer
    /// that stopped before release is not a throw). The length is capped at `maxReleaseSpeed`.
    static func releaseVelocity(samples: [PointerSample], now: Double, window: Double = velocityWindow) -> CGVector {
        let s = samples.filter { now - $0.t <= window && $0.t <= now + 0.001 }
        guard s.count >= 2, let first = s.first, let last = s.last, last.t - first.t >= 0.02 else { return .zero }
        // A pointer that stopped well before the release: the newest sample is stale.
        guard now - last.t <= window * 0.6 else { return .zero }
        let n = Double(s.count)
        let mt = s.reduce(0) { $0 + $1.t } / n
        let mx = s.reduce(0) { $0 + Double($1.p.x) } / n
        let my = s.reduce(0) { $0 + Double($1.p.y) } / n
        var stt = 0.0, stx = 0.0, sty = 0.0
        for q in s {
            let dt = q.t - mt
            stt += dt * dt
            stx += dt * (Double(q.p.x) - mx)
            sty += dt * (Double(q.p.y) - my)
        }
        guard stt > 1e-9 else { return .zero }
        var v = CGVector(dx: CGFloat(stx / stt), dy: CGFloat(sty / stt))
        let sp = hypot(v.dx, v.dy)
        if sp > maxReleaseSpeed { v = CGVector(dx: v.dx * maxReleaseSpeed / sp, dy: v.dy * maxReleaseSpeed / sp) }
        return v
    }

    // MARK: Resize (pet size setting)

    /// New panel origin after the pet window changes size, keeping the feet (bottom centre) where they were, the pet on
    /// the floor when `grounded`, and the whole window inside `visibleFrame` horizontally (same edge allowance as
    /// roaming) and under the top of the screen. `floorY` is the origin y with the feet on the floor at the NEW size.
    static func resizedOrigin(origin: CGPoint, oldFeet: CGPoint, newFeet: CGPoint, newSize: CGSize,
                              visibleFrame: CGRect, floorY: CGFloat, grounded: Bool) -> CGPoint {
        let fx = origin.x + oldFeet.x, fy = origin.y + oldFeet.y
        let range = walkRange(visibleFrame: visibleFrame, panelWidth: newSize.width)
        let x = clamp(fx - newFeet.x, to: range)
        if grounded { return CGPoint(x: x, y: floorY) }
        let yHi = max(floorY, visibleFrame.maxY - newSize.height)
        return CGPoint(x: x, y: min(max(fy - newFeet.y, floorY), yHi))
    }

    /// Pause between activities, stretched or shortened by the activity level.
    static func pauseDuration(roll: Double, level: ActivityLevel) -> Double {
        lerp(pauseBetween, roll) * level.pauseFactor
    }

    // MARK: Cursor and sleep

    static func noticesCursor(distance: CGFloat, scale: CGFloat = 1) -> Bool { distance < noticeDistance * scale }

    /// Cursor activity near the pet (resets the sleep clock): close and actually moving.
    static func isCursorActive(distance: CGFloat, moved: CGFloat, scale: CGFloat = 1) -> Bool {
        distance < sleepCursorDistance * scale && moved > 1
    }

    /// Quiet time before falling asleep for a user-chosen number of minutes (0 = never), +/- 15 % so it is not mechanical.
    static func sleepDelay(minutes: Int, roll: Double, level: ActivityLevel = .normal) -> Double {
        guard minutes > 0 else { return .infinity }
        return Double(minutes) * 60 * (0.85 + 0.3 * roll) * level.sleepFactor
    }

    static func sleepDelay(roll: Double) -> Double {
        sleepDelayRange.lowerBound + roll * (sleepDelayRange.upperBound - sleepDelayRange.lowerBound)
    }

    static func shouldSleep(idleFor: Double, delay: Double, cursorDistance: CGFloat, scale: CGFloat = 1) -> Bool {
        idleFor >= delay && cursorDistance >= sleepCursorDistance * scale
    }

    // MARK: Activity choice (roll in 0..<1)

    static func lerp(_ r: ClosedRange<Double>, _ roll: Double) -> Double {
        r.lowerBound + roll * (r.upperBound - r.lowerBound)
    }

    /// Weighted pick (see `ActivityLevel` for the cut points). Normal, roaming: walk 55 %, look 20 %, hop 10 %, rest 15 %.
    /// Not roaming: no walking.
    static func nextActivity(roll: Double, roaming: Bool, level: ActivityLevel = .normal) -> PetActivity {
        if roaming {
            let c = level.roamingCuts
            if roll < c.walk { return .walk }
            if roll < c.look { return .lookAround }
            if roll < c.hop { return .hop }
            return .rest
        }
        let c = level.stationaryCuts
        if roll < c.look { return .lookAround }
        if roll < c.rest { return .rest }
        return .hop
    }

    /// Walk target at least `minWalkDistance` from `x` within `range`; nil when there is no room.
    /// `side` and `pos` are rolls in 0..<1.
    static func walkTarget(from x: CGFloat, range: ClosedRange<CGFloat>, side: Double, pos: Double,
                           minDistance: CGFloat = minWalkDistance) -> CGFloat? {
        let leftHi = min(x - minDistance, range.upperBound)
        let rightLo = max(x + minDistance, range.lowerBound)
        let leftLen = max(0, leftHi - range.lowerBound)
        let rightLen = max(0, range.upperBound - rightLo)
        let total = leftLen + rightLen
        guard total > 0 else { return nil }
        let p = CGFloat(side) * total
        if p < leftLen || rightLen == 0 {
            return range.lowerBound + CGFloat(pos) * leftLen
        }
        return rightLo + CGFloat(pos) * rightLen
    }

    /// Plans the next activity. `roll` supplies uniform randoms in 0..<1 (inject for tests).
    /// `level` = activity level, `speedFactor` = walking speed setting (1 = 100 %), `scale` = pet size factor.
    /// The planned walk speed is in DESIGN pt/s (multiply by `scale` for the real window speed); the walk distance
    /// limit scales with the pet.
    static func plan(x: CGFloat, range: ClosedRange<CGFloat>, roaming: Bool,
                     multiScreen: Bool, level: ActivityLevel = .normal, speedFactor: Double = 1,
                     scale: CGFloat = 1, roll: () -> Double) -> PetPlan {
        switch nextActivity(roll: roll(), roaming: roaming, level: level) {
        case .walk:
            if multiScreen && roll() < travelChance { return PetPlan(activity: .travel) }
            if let t = walkTarget(from: x, range: range, side: roll(), pos: roll(), minDistance: minWalkDistance * scale) {
                let s = (walkSpeedRange.lowerBound + CGFloat(roll()) * (walkSpeedRange.upperBound - walkSpeedRange.lowerBound)) * CGFloat(speedFactor)
                return PetPlan(activity: .walk, targetX: t, speed: s)
            }
            return PetPlan(activity: .lookAround, duration: lerp(lookDuration, roll()))
        case .lookAround: return PetPlan(activity: .lookAround, duration: lerp(lookDuration, roll()))
        case .rest: return PetPlan(activity: .rest, duration: lerp(restDuration, roll()))
        case .hop: return PetPlan(activity: .hop)
        case .travel: return PetPlan(activity: .travel)
        }
    }
}
