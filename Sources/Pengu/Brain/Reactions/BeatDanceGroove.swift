import Foundation

// Groove layer: a small, tasteful, ADDITIVE beat pose that rides on top of whatever calm base pose is playing
// (walking, standing in the gaps between dances, sitting) while music plays. Pure (no AppKit, no clocks): the brain
// feeds it the music/beat state and a context every frame and adds the returned `ReactionPose` to its reaction pose.
//
//  * `GrooveGate`   when the layer may run at all (sleeping, dragging, flying, scenes, other clips, needsYou, open card...).
//  * `GrooveLayer`  own beat clock (steered to the analyzer when the beat is locked, a slow tempo-free sway otherwise),
//                   per-state weights (walk / stand / sit) that cross-fade, a master weight (0.8 s in, 0.25 s out) and
//                   critically damped springs on every channel, so nothing pops at state transitions.
//  * `WalkCadence`  nudges the walk-cycle rate toward the beat (step on the beat) within hard limits, slewed and smoothed.
//  * `GrooveRoam`   the tiny "a bit more eager to walk while music plays" factor used by the roaming loop.
// The existing full beat dance (BeatDance.swift) still owns the standing pose while the beat is locked and Pengu stands;
// the layer yields there (`standYield`). Tests: Tests/test-groove.sh.

extension ReactionPose {
    /// `base` with the motion channels of `layer` added (sprites, eye openness and everything else stay `base`'s;
    /// happy eyes take the larger value like the brain does).
    static func add(_ base: ReactionPose, _ layer: ReactionPose) -> ReactionPose {
        var p = base
        p.headYaw += layer.headYaw; p.headPitch += layer.headPitch; p.headRoll += layer.headRoll
        p.flipperRaiseL += layer.flipperRaiseL; p.flipperRaiseR += layer.flipperRaiseR
        p.flipperSwingL += layer.flipperSwingL; p.flipperSwingR += layer.flipperSwingR
        p.squash += layer.squash; p.bodyLean += layer.bodyLean
        p.rootX += layer.rootX; p.rootY += layer.rootY; p.rootRoll += layer.rootRoll
        p.happyEyes = max(p.happyEyes, layer.happyEyes)
        return p
    }
}

enum GrooveMode: Int, CaseIterable, Sendable { case walking, standing, sitting }

/// Everything the gate needs to know; the brain fills it from its own state each frame.
struct GrooveContext: Equatable, Sendable {
    var prefOn = true            // "Groove while walking and resting"
    var musicPlaying = false
    var sleeping = false
    var carried = false          // dragging, thrown, flying, falling
    var hopping = false
    var sceneOn = false          // fall / drag scene
    var reacting = false         // poke shake, dizzy, wobble
    var yawning = false
    var agentAttention = false   // alert, finished, error animation, needsYou (permission / question waiting)
    var cardOpen = false
    var otherClip = false        // any reaction clip other than the music dance itself
}

enum GrooveGate {
    /// True when the layer may be on right now.
    static func allows(_ c: GrooveContext) -> Bool {
        c.prefOn && c.musicPlaying && !c.sleeping && !c.carried && !c.hopping && !c.sceneOn && !c.reacting
            && !c.yawning && !c.agentAttention && !c.cardOpen && !c.otherClip
    }
}

enum GrooveLogic {
    /// Intensity from the activity pref (Calm / Normal / Lively), as a plain index 0/1/2.
    static func intensity(activityIndex: Int) -> Double { [0.75, 1.0, 1.2][min(max(activityIndex, 0), 2)] }
    /// Reduce motion: much smaller (not zero: a tiny sway keeps it alive) and no cadence nudge.
    static let reduceMotionScale = 0.2
}

/// "A bit more eager to walk while music plays": a factor on the pause between roaming activities (0.8 = 20 % shorter
/// pauses). Calm / Normal / Lively keep their own base pauses; reduce motion and a disabled groove leave it at 1.
enum GrooveRoam {
    static func pauseFactor(grooving: Bool, reduceMotion: Bool) -> Double { grooving && !reduceMotion ? 0.8 : 1 }
}

// MARK: - Layer

struct GrooveLayer {
    struct Config: Sendable {
        var lead = 0.05                       // seconds the visual is pulled ahead of the analyzer clock
        var lockOn = 0.5, lockOff = 0.3
        var onDelay = 0.5, offDelay = 1.0
        var fadeIn = 0.8, fadeOut = 0.25      // master crossfade (s)
        var modeRamp = 0.5                    // walk <-> stand <-> sit weight cross-fade (s)
        var omega = 16.0                      // channel spring stiffness (rad/s)
        var freeBpm = 88.0                    // tempo of the gentle sway used when no beat is locked
    }

    struct Input {
        var dt: Double
        var now: Double                       // analyzer clock (systemUptime)
        var beat: BeatState
        var active: Bool                      // GrooveGate.allows
        var mode: GrooveMode
        var intensity = 1.0                   // activity pref
        var reduceMotion = false
        /// 0...1 how much the standing pose may be groove (0 while the full beat dance / the fixed dance clip owns it).
        var standYield = 1.0
    }

    struct Output {
        var pose = ReactionPose()
        var weight = 0.0                      // master weight 0...1
        var beatLocked = false
        var bpm = 0.0
        var beatPos = 0.0                     // own clock, integer = on the beat 
    }

    private enum Ch: Int, CaseIterable {
        case rootX, rootY, rootRoll, squash, lean, headPitch, headRoll, headYaw, raise, raiseAlt, swing, happy
    }

    var config = Config()
    private(set) var weight = 0.0
    private(set) var locked = false
    private(set) var lockW = 0.0
    private var modeW = [Double](repeating: 0, count: GrooveMode.allCases.count)
    private var yieldS = 1.0
    private var timer = 0.0
    private var beatPos = 0.0
    private var bpm = 88.0
    private var inited = false
    private var amp = 0.4, ampV = 0.0
    private var x = [Double](repeating: 0, count: Ch.allCases.count)
    private var v = [Double](repeating: 0, count: Ch.allCases.count)

    init(config: Config = Config()) { self.config = config; bpm = config.freeBpm }

    private static func spring(_ x: inout Double, _ v: inout Double, target: Double, omega w: Double, dt: Double) {
        let d = x - target
        let tmp = (v + w * d) * dt
        let e = exp(-w * dt)
        x = target + (d + tmp) * e
        v = (v - w * tmp) * e
    }
    private static func slew(_ v: Double, to t: Double, rate: Double) -> Double {
        t > v ? min(t, v + rate) : max(t, v - rate)
    }
    private static func finite(_ x: Double, _ lo: Double, _ hi: Double, _ d: Double = 0) -> Double {
        x.isFinite ? min(max(x, lo), hi) : d
    }

    /// Forget all motion state (the layer restarts from rest next frame).
    mutating func reset() { self = GrooveLayer(config: config) }

    mutating func update(_ i: Input) -> Output {
        let dt = Self.finite(i.dt, 0, 0.1)
        let bpmIn = Self.finite(i.beat.bpm, 0, 400)
        let conf = Self.finite(i.beat.confidence, 0, 1)

        // lock hysteresis (the same shape as BeatDancer)
        let good = i.active && bpmIn > 0 && conf >= (locked ? config.lockOff : config.lockOn)
        if locked {
            if !i.active { locked = false; timer = 0 }
            else if good { timer = 0 }
            else { timer += dt; if timer >= config.offDelay { locked = false; timer = 0 } }
        } else {
            if good { timer += dt; if timer >= config.onDelay { locked = true; timer = 0; inited = false } }
            else { timer = 0 }
        }
        lockW = Self.slew(lockW, to: locked ? 1 : 0, rate: dt / config.fadeIn)

        // master + per-state weights (cross-fades, no pops)
        if weight <= 0 { yieldS = Self.finite(i.standYield, 0, 1, 1) }   // starting up: no blip when something else owns the stand
        weight = Self.slew(weight, to: i.active ? 1 : 0, rate: dt / (i.active ? config.fadeIn : config.fadeOut))
        for m in GrooveMode.allCases {
            modeW[m.rawValue] = Self.slew(modeW[m.rawValue], to: m == i.mode ? 1 : 0, rate: dt / config.modeRamp)
        }
        yieldS = Self.slew(yieldS, to: Self.finite(i.standYield, 0, 1, 1), rate: dt / 0.4)

        // own beat clock: locked = steered toward the analyzer, otherwise a slow free sway
        if locked {
            let nowL = i.now + config.lead
            if !inited {
                beatPos = i.beat.beatsSince(nowL).rounded(.down) + i.beat.phase(at: nowL)
                inited = true
            } else {
                var err = i.beat.phase(at: nowL) - (beatPos - floor(beatPos))
                err -= err.rounded()
                beatPos += err * min(1, dt * 2.0)
            }
        }
        let target = locked ? bpmIn : config.freeBpm
        bpm += (target - bpm) * min(1, dt / (locked ? 0.5 : 2.5))
        bpm = Self.finite(bpm, 40, 220, config.freeBpm)
        if weight > 0 || locked { beatPos += dt * bpm / 60 }
        if !beatPos.isFinite { beatPos = 0 }
        if beatPos > 1e6 { beatPos -= 1e6.rounded(.down) }

        // amplitude: song energy when locked, a fixed gentle value otherwise
        let level = Self.finite(0.6 * i.beat.energy + 0.4 * i.beat.bass, 0, 1)
        let speed = min(1, max(0.65, 130 / max(bpm, 60)))
        let beatAmp = (0.45 + 0.55 * level) * speed
        let ampT = 0.4 + (beatAmp - 0.4) * lockW
        Self.spring(&amp, &ampV, target: ampT, omega: 4, dt: dt)
        let scale = Self.finite(i.intensity, 0, 2, 1) * (i.reduceMotion ? GrooveLogic.reduceMotionScale : 1)
        let a = amp * scale

        // targets per state, mixed by the state weights (the springs delay by about 2/omega: run the clock ahead)
        let bp = beatPos + bpm / 60 * 2 / config.omega
        let p = bp - floor(bp)
        let c = cos(2 * .pi * p)                // +1 on the beat
        let sway = sin(.pi * bp / 2)            // side changes every 2 beats
        let alt = sin(.pi * bp)                 // alternates every beat
        let yw = cos(.pi * bp / 2)
        var tg = [Double](repeating: 0, count: Ch.allCases.count)
        func add(_ w: Double, _ ch: Ch, _ val: Double) { tg[ch.rawValue] += w * val }

        let wk = modeW[GrooveMode.walking.rawValue]
        if wk > 0 {                             // walking: bob on the beat, nod, small flipper swing
            add(wk, .rootY, 0.016 * a * (0.5 - 0.5 * c)); add(wk, .squash, -0.04 * a * c); add(wk, .lean, 0.02 * a * c)
            add(wk, .headPitch, 0.07 * a * c); add(wk, .headRoll, 0.03 * a * sway)
            add(wk, .raise, 0.10 * a * (0.5 + 0.5 * c)); add(wk, .swing, 0.08 * a * alt)
        }
        let st = modeW[GrooveMode.standing.rawValue] * yieldS
        if st > 0 {                             // standing between dances: gentle sway and bounce
            add(st, .rootX, 0.022 * a * sway); add(st, .rootY, 0.02 * a * (0.5 - 0.5 * c)); add(st, .rootRoll, 0.07 * a * sway)
            add(st, .squash, -0.06 * a * c); add(st, .lean, 0.03 * a * c)
            add(st, .headPitch, 0.08 * a * c); add(st, .headRoll, -0.10 * a * sway); add(st, .headYaw, 0.06 * a * yw)
            add(st, .raise, 0.12 * a * (0.5 + 0.5 * c)); add(st, .raiseAlt, 0.10 * a * alt); add(st, .swing, 0.10 * a * cos(.pi * bp))
            add(st, .happy, 0.5)
        }
        let sit = modeW[GrooveMode.sitting.rawValue]
        if sit > 0 {                            // sitting: head bob and a little sway only
            add(sit, .rootX, 0.012 * a * sway); add(sit, .rootRoll, 0.05 * a * sway); add(sit, .squash, -0.025 * a * c)
            add(sit, .headPitch, 0.07 * a * c); add(sit, .headRoll, -0.09 * a * sway); add(sit, .headYaw, 0.05 * a * yw)
            add(sit, .raise, 0.05 * a * (0.5 + 0.5 * c)); add(sit, .happy, 0.45)
        }
        if weight <= 0 && !i.active {           // fully faded out: drop the spring state
            for k in 0..<x.count { x[k] = 0; v[k] = 0 }
            tg = [Double](repeating: 0, count: tg.count)
        }
        for k in 0..<x.count { Self.spring(&x[k], &v[k], target: tg[k], omega: config.omega, dt: dt) }

        let w = weight
        var pose = ReactionPose()
        pose.rootX = w * x[Ch.rootX.rawValue]; pose.rootY = w * x[Ch.rootY.rawValue]
        pose.rootRoll = w * x[Ch.rootRoll.rawValue]; pose.squash = w * x[Ch.squash.rawValue]
        pose.bodyLean = w * x[Ch.lean.rawValue]
        pose.headPitch = w * x[Ch.headPitch.rawValue]; pose.headRoll = w * x[Ch.headRoll.rawValue]
        pose.headYaw = w * x[Ch.headYaw.rawValue]
        pose.flipperRaiseL = w * (x[Ch.raise.rawValue] + x[Ch.raiseAlt.rawValue])
        pose.flipperRaiseR = w * (x[Ch.raise.rawValue] - x[Ch.raiseAlt.rawValue])
        pose.flipperSwingL = w * x[Ch.swing.rawValue]; pose.flipperSwingR = -w * x[Ch.swing.rawValue]
        pose.happyEyes = w * x[Ch.happy.rawValue]
        return Output(pose: pose, weight: weight, beatLocked: locked, bpm: bpm, beatPos: beatPos)
    }
}

// MARK: - Walk cadence

/// Nudges the walk-cycle rate toward the beat. The walk cycle has 3.2 steps/s at rate 1 (`PenguinPoses.walk`: 1.6 full
/// cycles/s, a foot lands every half cycle). With a locked beat it picks the step-per-beat ratio k in {1/2, 1, 2} that
/// needs the smallest change, clamps the rate multiplier to [minMul, maxMul] (so the feet never run far from the ground
/// speed), and, when the clamp did not bite, trims the multiplier a few percent to pull the foot contacts onto the beat.
/// The result is smoothed (time constant + slew limit) so tempo changes and lock / unlock never jerk the walk.
struct WalkCadence {
    struct Config: Sendable {
        var stepsPerSecond = 3.2              // PenguinPoses.walk at rate 1
        var minMul = 0.82, maxMul = 1.22
        var phaseGain = 0.35, phaseLimit = 0.08
        var tau = 0.6                         // smoothing time constant (s)
        var maxSlew = 0.5                     // max change of the multiplier per second
    }
    var config = Config()
    private(set) var multiplier = 1.0

    init(config: Config = Config()) { self.config = config }

    /// Best step-per-beat ratio and the (unclamped) rate multiplier it would need.
    static func plan(bpm: Double, baseRate: Double, stepsPerSecond: Double = 3.2) -> (k: Double, raw: Double) {
        let base = max(stepsPerSecond * max(baseRate, 0.1), 0.1)
        var best = (k: 1.0, raw: bpm / 60 / base)
        for k in [0.5, 1.0, 2.0] {
            let m = bpm * k / 60 / base
            if abs(log(max(m, 1e-6))) < abs(log(max(best.raw, 1e-6))) { best = (k, m) }
        }
        return best
    }

    /// - bpm: locked tempo (0 = none), beatPos: the groove layer's clock (integer = on the beat),
    ///   stepPhase: the animator's walk step phase (integer = a foot lands), baseRate: the user's walk-speed rate.
    /// Returns the multiplier to apply to the base walk rate this frame.
    mutating func update(dt rawDt: Double, enabled: Bool, bpm: Double, beatPos: Double, stepPhase: Double, baseRate: Double) -> Double {
        let dt = min(max(rawDt.isFinite ? rawDt : 0, 0), 0.1)
        var target = 1.0
        if enabled && bpm.isFinite && bpm >= 40 && bpm <= 220 && beatPos.isFinite && stepPhase.isFinite {
            let (k, raw) = Self.plan(bpm: bpm, baseRate: baseRate, stepsPerSecond: config.stepsPerSecond)
            let m = min(max(raw, config.minMul), config.maxMul)
            target = m
            if abs(raw - m) < 0.03 {          // the clamp did not bite: lock the foot contacts to the beat
                var err = stepPhase - k * beatPos
                err -= err.rounded()          // -0.5...0.5 steps
                target = m * (1 + min(max(-err * config.phaseGain, -config.phaseLimit), config.phaseLimit))
            }
            target = min(max(target, config.minMul * 0.92), config.maxMul * 1.08)
        }
        let step = (target - multiplier) * min(1, dt / config.tau)
        let lim = config.maxSlew * dt
        multiplier += min(max(step, -lim), lim)
        if !multiplier.isFinite { multiplier = 1 }
        return multiplier
    }

    /// Bounds the multiplier can ever take.
    var bounds: ClosedRange<Double> { (config.minMul * 0.92)...(config.maxMul * 1.08) }
}
