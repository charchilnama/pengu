import Foundation
import CoreGraphics

// Pure throw-flight physics for the pet window (no AppKit): ballistic arc, spin, bounces, wall splat, ceiling bonk.
// Tuned from tools/brainlab/out/proto/drag-throw.html (400x480 px canvas = 2x the 200x240 pt window).
// Coordinates: panel origin, points, y up. Spin: rad/s, positive = clockwise on screen.

/// Where the panel origin may go (the body stays inside the visible frame of the pet's screen).
struct FlightBounds: Equatable {
    var xMin: CGFloat
    var xMax: CGFloat
    /// Panel origin y that puts the feet on the floor.
    var floorY: CGFloat
    var yMax: CGFloat

    /// `body` = the body rectangle inside the panel (PetGeometry.bodyRect).
    static func make(visibleFrame vf: CGRect, body: CGRect, floorY: CGFloat) -> FlightBounds {
        let xMin = vf.minX - body.minX
        let xMax = max(xMin, vf.maxX - body.maxX)
        let yMax = max(floorY, vf.maxY - body.maxY)
        return FlightBounds(xMin: xMin, xMax: xMax, floorY: floorY, yMax: yMax)
    }

    func clamp(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(x: min(max(x, xMin), xMax), y: min(max(y, floorY), yMax))
    }
}

enum FlightEvent: Equatable {
    case bounce(speed: CGFloat, normal: CGVector)
    case wallSplat(side: Int)
    case ceilingBonk
    case settled
}

struct FlightState: Equatable {
    enum Phase: Equatable { case flying, stuckWall(side: Int), stuckCeiling, settled }

    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var spin: Double
    var phase: Phase = .flying
    var stuckT: Double = 0
    var t: Double = 0
    var bounces = 0
    var maxImpact: CGFloat = 0
    var onFloor = false
    /// Pet size factor: lengths and speeds below scale with it (time does not). Events report DESIGN speeds (real / scale).
    var scale: CGFloat = 1

    init(x: CGFloat, y: CGFloat, velocity: CGVector, bounds: FlightBounds, scale: CGFloat = 1) {
        self.scale = scale
        let p = bounds.clamp(x: x, y: y)
        self.x = p.x
        self.y = p.y
        let sp = hypot(velocity.dx, velocity.dy)
        let cap = PetLogic.maxReleaseSpeed * scale
        let k = sp > cap ? cap / sp : 1
        vx = velocity.dx * k
        vy = velocity.dy * k
        spin = PetFlight.launchSpin(vx: velocity.dx * k, scale: scale)
    }
}

enum PetFlight {
    /// ALL feel constants of a throw in one place. Lengths and speeds are DESIGN points (they are multiplied by the pet
    /// size factor at run time, time is not), angles in rad, times in seconds. Tweak here; the tests re-measure the arcs.
    /// History: 27 Nov first version gravity 650 / restitution 0.55 ("too floaty"); retuned below.
    enum Tuning {
        // --- the arc
        /// Gravity of a throw (pt/s^2). The prototype used 1300 px/s^2 = 650 pt/s^2 and felt floaty on screen; ~1000 gives
        /// a flat throw a ~0.5 s hang and a 800 pt/s upward toss a ~320 pt peak. (The straight drop uses 2400, PetLogic.)
        static let gravity: CGFloat = 1000
        /// Linear air drag (1/s). Low: it only trims very long arcs. Raise for a "thicker air" feel.
        static let airDrag: Double = 0.08
        /// Spin decay in the air (1/s).
        static let spinDrag: Double = 0.12
        // --- landing
        /// Share of the normal speed kept after a bounce. Lower = deader, heavier landing.
        static let restitution: CGFloat = 0.45
        /// Normal speeds below this do not bounce (and make no event below `eventSpeed`).
        static let minBounceSpeed: CGFloat = 55
        /// Impact speed (pt/s) from which a `.bounced` event (impact visuals, dizzy) is reported.
        static let eventSpeed: CGFloat = 60
        /// Sliding friction on the floor: constant part (pt/s^2) and exponential part (1/s). Higher = stops sooner.
        static let floorDecel: CGFloat = 260
        static let floorExp: Double = 0.7
        // --- walls and ceiling
        /// Hard hit into a wall / ceiling (pt/s): sticks (splat / bonk). Same threshold as the dizzy rule.
        static let stickSpeed: CGFloat = 325
        static let wallStickHold: Double = 0.4     // stuck on the wall before it starts to slide
        static let wallStickMax: Double = 1.25     // released after this long even if still up
        static let wallSlideGravity: CGFloat = 0.3 // share of gravity while sliding down the wall
        static let ceilingStick: Double = 0.7
        // --- body and end of the flight
        /// Radius of the rolling disc used to couple spin and sliding (pt).
        static let bodyRadius: CGFloat = 38
        /// Settled when resting on the floor slower than these (pt/s; spin as |spin| * radius).
        static let restVy: CGFloat = 22
        static let restVx: CGFloat = 20
        static let restSurface: CGFloat = 30
        /// Hard cap of one flight (s): after this the pet is put on the floor. Normal flights end in < ~5 s.
        static let hardTimeCap: Double = 12
        /// Integration step (s).
        static let maxStep: Double = 1.0 / 120
    }

    static let gravity = Tuning.gravity
    static let airDrag = Tuning.airDrag
    static let spinDrag = Tuning.spinDrag
    static let restitution = Tuning.restitution
    static let minBounceSpeed = Tuning.minBounceSpeed
    static let eventSpeed = Tuning.eventSpeed
    static let stickSpeed = Tuning.stickSpeed
    static let bodyRadius = Tuning.bodyRadius
    static let floorDecel = Tuning.floorDecel
    static let floorExp = Tuning.floorExp
    static let wallStickHold = Tuning.wallStickHold
    static let wallStickMax = Tuning.wallStickMax
    static let wallSlideGravity = Tuning.wallSlideGravity
    static let ceilingStick = Tuning.ceilingStick
    static let restVy = Tuning.restVy
    static let restVx = Tuning.restVx
    static let restSurface = Tuning.restSurface
    static let hardTimeCap = Tuning.hardTimeCap
    static let maxStep = Tuning.maxStep

    static func launchSpin(vx: CGFloat, scale: CGFloat = 1) -> Double {
        Double(min(max(vx / (130 * scale), -12), 12))
    }

    /// Translational + rotational kinetic energy per unit mass (solid disc), for tests.
    static func kinetic(_ s: FlightState) -> Double {
        let r = Double(bodyRadius * s.scale)
        return 0.5 * Double(s.vx * s.vx + s.vy * s.vy) + 0.25 * r * r * s.spin * s.spin
    }

    /// Advance by `dt` (sub-stepped internally). Returns the events that happened.
    static func step(_ s: inout FlightState, bounds b: FlightBounds, dt: Double) -> [FlightEvent] {
        var events: [FlightEvent] = []
        var left = dt
        while left > 1e-9 && s.phase != .settled {
            let h = min(left, maxStep)
            left -= h
            sub(&s, bounds: b, dt: h, events: &events)
        }
        return events
    }

    private static func sub(_ s: inout FlightState, bounds b: FlightBounds, dt: Double, events: inout [FlightEvent]) {
        s.t += dt
        let d = CGFloat(dt)
        let k = s.scale
        switch s.phase {
        case .settled:
            return
        case .stuckWall(let side):
            s.stuckT += dt
            s.spin = 0
            s.vx = 0
            s.x = side < 0 ? b.xMin : b.xMax
            if s.stuckT > wallStickHold {
                s.vy -= gravity * k * wallSlideGravity * d
                s.y += s.vy * d
            }
            if s.y <= b.floorY { s.y = b.floorY }
            if s.stuckT > wallStickMax || s.y <= b.floorY {
                let nx: CGFloat = side < 0 ? 1 : -1
                s.phase = .flying
                s.vx = nx * 35 * k
                s.vy = max(s.vy, -200 * k)
                s.spin = Double(-nx) * 1.5
            }
        case .stuckCeiling:
            s.stuckT += dt
            s.spin = 0
            s.vx = 0
            s.vy = 0
            s.y = b.yMax
            if s.stuckT > ceilingStick {
                s.phase = .flying
                s.vy = -15 * k
                s.spin = 1.5
            }
        case .flying:
            s.onFloor = false
            s.vy -= gravity * k * d
            let drag = CGFloat(exp(-airDrag * dt))
            s.vx *= drag
            s.vy *= drag
            s.spin *= exp(-spinDrag * dt)
            s.x += s.vx * d
            s.y += s.vy * d
            if s.y < b.floorY { s.y = b.floorY; contact(&s, nx: 0, ny: 1, surface: .floor, dt: dt, events: &events) }
            if s.y > b.yMax { s.y = b.yMax; contact(&s, nx: 0, ny: -1, surface: .ceiling, dt: dt, events: &events) }
            if s.x < b.xMin { s.x = b.xMin; contact(&s, nx: 1, ny: 0, surface: .wall, dt: dt, events: &events) }
            if s.x > b.xMax { s.x = b.xMax; contact(&s, nx: -1, ny: 0, surface: .wall, dt: dt, events: &events) }
            if s.phase == .flying, s.onFloor,
               abs(s.vy) < restVy * k, abs(s.vx) < restVx * k, abs(CGFloat(s.spin)) * bodyRadius * k < restSurface * k {
                settle(&s, bounds: b, events: &events)
            } else if s.t > hardTimeCap, s.phase == .flying {
                s.y = b.floorY
                settle(&s, bounds: b, events: &events)
            }
        }
    }

    private static func settle(_ s: inout FlightState, bounds b: FlightBounds, events: inout [FlightEvent]) {
        s.vx = 0; s.vy = 0; s.spin = 0; s.y = b.floorY
        s.phase = .settled
        events.append(.settled)
    }

    enum Surface { case floor, ceiling, wall }

    /// Collision response against a surface with inward normal (nx, ny). Exposed (internal) for tests.
    static func contact(_ s: inout FlightState, nx: CGFloat, ny: CGFloat, surface: Surface, dt: Double,
                        events: inout [FlightEvent]) {
        let k = s.scale
        let vn = s.vx * nx + s.vy * ny
        let hit = -vn
        if surface == .floor { s.onFloor = true }
        guard hit > 0 else { return }
        if surface != .floor && hit >= stickSpeed * k {
            s.maxImpact = max(s.maxImpact, hit / k)
            s.vx = 0; s.vy = 0; s.spin = 0; s.stuckT = 0
            if surface == .wall {
                s.phase = .stuckWall(side: nx > 0 ? -1 : 1)
                events.append(.wallSplat(side: nx > 0 ? -1 : 1))
            } else {
                s.phase = .stuckCeiling
                events.append(.ceilingBonk)
            }
            return
        }
        let e: CGFloat = hit > minBounceSpeed * k ? restitution : 0
        s.vx -= (1 + e) * vn * nx
        s.vy -= (1 + e) * vn * ny
        // Friction at the contact point couples slip with spin (rolling). Clockwise-positive spin:
        // slip = v.t + spin*R, with t = (-ny, nx). Dissipative (a fraction of a full stick impulse).
        let tx = -ny, ty = nx
        let radius = bodyRadius * k
        let slip = s.vx * tx + s.vy * ty + CGFloat(s.spin) * radius
        let f = -slip * CGFloat(min(1, 14 * dt)) / 3
        s.vx += f * tx
        s.vy += f * ty
        s.spin += Double(2 * f / radius)
        if surface == .floor {
            let sp = abs(s.vx)
            let dv = min(sp, floorDecel * k * CGFloat(dt))
            s.vx -= (s.vx >= 0 ? 1 : -1) * dv
            s.vx *= CGFloat(exp(-floorExp * dt))
            s.spin *= exp(-2.5 * dt)
            s.bounces += hit >= eventSpeed * k ? 1 : 0
        }
        if hit >= eventSpeed * k {
            s.maxImpact = max(s.maxImpact, hit / k)
            events.append(.bounce(speed: hit / k, normal: CGVector(dx: nx, dy: ny)))
        }
    }
}
