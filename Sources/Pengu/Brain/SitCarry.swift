import Foundation

// Two small pure pieces of the P0 polish pass, kept out of PenguinBrain so they can be unit tested (Tests/test-sit.sh):
//  - SitMotion: the sitting pose with a sit-down and stand-up transition (anticipation, squash, settle).
//  - CarryPendulum: the body sway while Pengu is carried, following the window's drag velocity.
// Neither touches the renderer: they return plain numbers the brain adds to its channels.

// MARK: - Sitting

/// Extra channels of the sitting pose this frame (all already weighted by the sit depth, 0 = standing).
struct SitPose: Equatable {
    /// Root drop in model units (belly on the ground), pitch (+ = lean back, see PenguinBrain: added to root x rotation).
    var drop = 0.0, lean = 0.0
    /// Feet rotation about x added to the walk / idle pose (negative = toes forward and up).
    var feetRot = 0.0
    /// Fraction (0...1) of the flipper rest angle removed (flippers hang closer to the sides).
    var flipperSettle = 0.0
    /// Transition squash/stretch (+ = taller). Added to the brain's squash.
    var squash = 0.0
    /// Head pitch (+ = down) and eye openness multiplier (settled, slightly sleepy eyes).
    var headPitch = 0.0, eyeOpen = 1.0
    /// Breathing amplitude weight (0...1): gentle belly breathing, slower than standing.
    var breath = 0.0
    /// 0 = standing ... 1 = fully seated (also the cross-fade weight for other layers).
    var depth = 0.0
}

/// Drives the sit-down / stand-up. `progress` runs 0 (standing) -> 1 (seated) at a fixed rate and the pose is a smooth
/// function of it, so a reversal in the middle is continuous (the transition extras are low-pass filtered).
struct SitMotion {
    static let downDuration = 0.8, upDuration = 0.6
    /// Cap on the depth while something else owns the body (a clip, an alert): the pose stays, but half as deep.
    static let busyDepth = 0.45

    private(set) var progress = 0.0
    private var goingDown = false
    private var antic = 0.0, land = 0.0, push = 0.0, crouch = 0.0, cap = 1.0

    var isMoving: Bool { progress > 0.0005 && progress < 0.9995 }
    var depth: Double { Self.shape(progress) * cap }

    static func shape(_ p: Double) -> Double { BrainMath.smoothstep(p) }

    /// `busy`: another clip / reaction is playing; the pose eases to `busyDepth` so nothing stacks. `reduceMotion`: no
    /// anticipation or squash, a plain quick ease.
    mutating func update(dt rawDt: Double, sitting: Bool, busy: Bool = false, reduceMotion: Bool = false) -> SitPose {
        let dt = BrainMath.clamp(rawDt.isFinite ? rawDt : 0, 0, 0.1)
        goingDown = sitting
        let rate = reduceMotion ? 1 / 0.35 : (sitting ? 1 / Self.downDuration : 1 / Self.upDuration)
        progress = BrainMath.clamp(progress + (sitting ? 1 : -1) * rate * dt, 0, 1)
        cap = BrainMath.approach(cap, busy ? Self.busyDepth : 1, rate: 6, dt: dt)

        let p = progress
        // Targets of the transition extras (functions of progress, direction picks which ones are alive).
        var tAntic = 0.0, tLand = 0.0, tPush = 0.0, tCrouch = 0.0
        if !reduceMotion {
            if goingDown {
                tAntic = sin(.pi * BrainMath.clamp(p / 0.25, 0, 1)) * (p < 0.25 ? 1 : 0)          // rise a little first
                tLand = sin(.pi * BrainMath.clamp((p - 0.45) / 0.55, 0, 1))                         // belly squash, then settle
            } else {
                tCrouch = sin(.pi * BrainMath.clamp((p - 0.7) / 0.3, 0, 1))                         // gather
                tPush = sin(.pi * BrainMath.clamp((1 - p) / 0.6, 0, 1))                             // stretch up
            }
        }
        antic = BrainMath.approach(antic, tAntic, rate: 18, dt: dt)
        land = BrainMath.approach(land, tLand, rate: 18, dt: dt)
        push = BrainMath.approach(push, tPush, rate: 18, dt: dt)
        crouch = BrainMath.approach(crouch, tCrouch, rate: 18, dt: dt)

        let d = depth
        var out = SitPose()
        out.depth = d
        out.drop = 0.085 * d
        out.lean = 0.12 * d
        out.feetRot = -0.5 * d
        out.flipperSettle = d
        out.headPitch = 0.05 * d
        out.eyeOpen = 1 - 0.1 * d
        out.breath = d
        // The extras are weighted by how much of a transition is going on, so a full-depth hold has none.
        out.squash = 0.045 * antic - 0.07 * land - 0.04 * crouch + 0.05 * push
        return out
    }

    /// Instant reset (sleep, drag, scene): no transition.
    mutating func reset(to seated: Bool = false) {
        progress = seated ? 1 : 0; goingDown = seated
        antic = 0; land = 0; push = 0; crouch = 0
    }
}

// MARK: - Carry sway

/// Damped pendulum for the body while Pengu hangs from the cursor. The target tilt follows the horizontal drag velocity
/// (body trails the hand: moving right tips the feet left = clockwise = negative root roll), with an under-damped spring
/// so it overshoots and settles instead of following rigidly. A tiny idle sway keeps a still hold alive.
/// Inactive while the drag scene swings the body itself (no double sway) and weaker with reduce motion.
struct CarryPendulum {
    static let omega = 6.0            // rad/s natural frequency
    static let zeta = 0.28            // damping ratio (under-damped: a visible overshoot)
    static let velScale = 700.0       // pt/s for a full tilt
    static let maxTilt = 0.32         // rad, hard bound on the output
    static let idleSway = 0.035       // rad, still-hold sway

    private(set) var angle = 0.0
    private var omegaDot = 0.0
    private var weight = 0.0
    private var clock = 0.0

    /// Returns the roll to add to the root (radians). `velX`: drag velocity in pt/s (+ = screen right).
    mutating func update(dt rawDt: Double, velX: Double, active: Bool, reduceMotion: Bool) -> Double {
        let dt = BrainMath.clamp(rawDt.isFinite ? rawDt : 0, 0, 0.1)
        weight = BrainMath.approach(weight, active ? 1 : 0, rate: active ? 8 : 10, dt: dt)
        clock += dt
        let amp = reduceMotion ? 0.3 : 1.0
        let v = velX.isFinite ? velX : 0
        let target = -BrainMath.clamp(v / Self.velScale, -1, 1) * Self.maxTilt * 0.8 * amp
        // Semi-implicit Euler in sub-steps keeps the spring stable at any dt.
        let steps = max(1, Int((dt / 0.004).rounded(.up)))
        let h = dt / Double(steps)
        for _ in 0..<steps {
            let acc = -Self.omega * Self.omega * (angle - target) - 2 * Self.zeta * Self.omega * omegaDot
            omegaDot += acc * h
            angle += omegaDot * h
        }
        angle = BrainMath.clamp(angle, -Self.maxTilt, Self.maxTilt)
        let idle = reduceMotion ? 0 : Self.idleSway * sin(clock * 2.2)
        return (angle + idle) * weight
    }

    mutating func reset() { angle = 0; omegaDot = 0; weight = 0 }
}
