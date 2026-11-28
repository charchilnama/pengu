import Foundation

// Beat-driven dance pose (pure, no AppKit, no clocks). `BeatDancer` keeps its own beat clock (steered gently toward the
// analyzer's phase, so tempo drift and phase corrections never jump), turns the beat position into target channels
// (bob/squash down on the beat, sway every 2 beats, head nod, flipper swing, alternating feet, hops on strong bass hits)
// and runs every channel through a critically damped spring. `lock` (0...1) is how much of the beat dance to use; the
// brain blends it with the fixed `dance` clip via `ReactionPose.mixed`. Tests: Tests/test-beat.sh.

extension ReactionPose {
    /// Linear blend of two poses (w = 0 -> a, w = 1 -> b); sprites cross-fade by alpha.
    static func mixed(_ a: ReactionPose, _ b: ReactionPose, _ w: Double) -> ReactionPose {
        let w = Ease.clamp01(w)
        if w <= 0 { return a }
        if w >= 1 { return b }
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * w }
        var p = ReactionPose()
        p.headYaw = l(a.headYaw, b.headYaw); p.headPitch = l(a.headPitch, b.headPitch); p.headRoll = l(a.headRoll, b.headRoll)
        p.gazeX = l(a.gazeX, b.gazeX); p.gazeY = l(a.gazeY, b.gazeY)
        p.eyeOpen = l(a.eyeOpen, b.eyeOpen); p.happyEyes = l(a.happyEyes, b.happyEyes); p.beakOpen = l(a.beakOpen, b.beakOpen)
        p.flipperRaiseL = l(a.flipperRaiseL, b.flipperRaiseL); p.flipperRaiseR = l(a.flipperRaiseR, b.flipperRaiseR)
        p.flipperSwingL = l(a.flipperSwingL, b.flipperSwingL); p.flipperSwingR = l(a.flipperSwingR, b.flipperSwingR)
        p.squash = l(a.squash, b.squash); p.bodyLean = l(a.bodyLean, b.bodyLean)
        p.rootX = l(a.rootX, b.rootX); p.rootY = l(a.rootY, b.rootY)
        p.rootRoll = l(a.rootRoll, b.rootRoll); p.rootYaw = l(a.rootYaw, b.rootYaw)
        p.rootScale = l(a.rootScale, b.rootScale); p.rootWidth = l(a.rootWidth, b.rootWidth)
        p.feetRotL = l(a.feetRotL, b.feetRotL); p.feetRotR = l(a.feetRotR, b.feetRotR)
        p.feetLiftL = l(a.feetLiftL, b.feetLiftL); p.feetLiftR = l(a.feetLiftR, b.feetLiftR)
        var sp = a.sprites; for i in sp.indices { sp[i].alpha *= 1 - w }
        var sb = b.sprites; for i in sb.indices { sb[i].alpha *= w }
        p.sprites = sp + sb
        return p
    }
}

struct BeatDancer {
    struct Config: Sendable {
        /// Seconds the visual is pulled ahead of the analyzer's clock (tap + output latency + spring lag). Tune live.
        var lead = 0.05
        /// Confidence to start / keep the beat dance.
        var lockOn = 0.4, lockOff = 0.25
        var onDelay = 0.2, offDelay = 1.0
        var omega = 20.0                 // spring stiffness (rad/s); its group delay 2/omega is compensated in the clock
        var hopMinGap = 1.2
        var hopStrength = 0.65
    }

    private enum Ch: Int, CaseIterable {
        case rootX, rootY, rootRoll, squash, bodyLean, headPitch, headRoll, headYaw
        case flipRaiseL, flipRaiseR, flipSwingL, flipSwingR, liftL, liftR, rotL, rotR, happy
    }

    var config = Config()
    /// 0...1 how much beat dance is mixed in (smoothed; 0 = fixed dance only).
    private(set) var lock = 0.0
    /// True while the beat is considered locked (target for `lock`).
    private(set) var locked = false
    private var timer = 0.0
    private var beatPos = 0.0
    private var bpm = 120.0
    private var amp = 0.6
    private var x = [Double](repeating: 0, count: Ch.allCases.count)
    private var v = [Double](repeating: 0, count: Ch.allCases.count)
    private var hopY = 0.0, hopV = 0.0
    private var lastHits = 0
    private var lastHop = -1e9
    private var inited = false

    init(config: Config = Config()) { self.config = config }

    private static func spring(_ x: inout Double, _ v: inout Double, target: Double, omega w: Double, dt: Double) {
        let d = x - target
        let tmp = (v + w * d) * dt
        let e = exp(-w * dt)
        x = target + (d + tmp) * e
        v = (v - w * tmp) * e
    }

    /// Advance by `dt` seconds. `now` is on the analyzer's clock. `active` = beat dance allowed right now.
    mutating func update(dt: Double, now: Double, beat: BeatState, active: Bool) -> ReactionPose {
        let dt = min(max(dt, 0), 0.1)
        // lock hysteresis
        let good = active && beat.bpm > 0 && beat.confidence >= (locked ? config.lockOff : config.lockOn)
        if locked {
            if !active { locked = false; timer = 0 }
            else if good { timer = 0 }
            else { timer += dt; if timer >= config.offDelay { locked = false; timer = 0 } }
        } else {
            if good { timer += dt; if timer >= config.onDelay { locked = true; timer = 0; inited = false } }
            else { timer = 0 }
        }
        // lock weight: ramps over ~0.8 s, drops fast when something else takes over
        let rate = locked ? 2.0 : (active ? 2.0 : 4.0)
        lock = locked ? min(1, lock + rate * dt) : max(0, lock - rate * dt)

        // own beat clock
        if locked && beat.bpm > 0 {
            let nowL = now + config.lead
            if !inited || lock < 0.02 {
                beatPos = beat.beatsSince(nowL).rounded(.down) + beat.phase(at: nowL)   // phase aligned, count arbitrary
                bpm = beat.bpm; inited = true
                lastHits = beat.hitCount
            } else {
                bpm += (beat.bpm - bpm) * min(1, dt / 0.5)
                var err = beat.phase(at: nowL) - (beatPos - floor(beatPos))
                err -= err.rounded()                           // -0.5...0.5
                beatPos += err * min(1, dt * 2.0)              // gentle steering, never a jump
            }
        }
        if lock > 0 { beatPos += dt * bpm / 60 }

        // amplitude from loudness, tempered at fast tempi
        let level = locked ? min(1, 0.6 * beat.energy + 0.4 * beat.bass) : 0
        let speed = min(1, max(0.65, 130 / max(bpm, 60)))
        let ampT = (0.45 + 0.55 * level) * speed
        Self.spring(&amp, &ampV, target: ampT, omega: 4, dt: dt)

        // hop on strong bass hits (underdamped spring with a velocity kick)
        if locked && beat.hitCount != lastHits {
            lastHits = beat.hitCount
            if beat.hitStrength >= config.hopStrength && now - beat.hitTime < 0.3 && now - lastHop > config.hopMinGap {
                hopV += 0.55 + 0.35 * beat.hitStrength; lastHop = now
            }
        }
        let wh = 16.0, zeta = 0.5
        hopV += (-wh * wh * hopY - 2 * zeta * wh * hopV) * dt
        hopY += hopV * dt
        if hopY < 0 { hopY = 0; hopV = max(0, hopV) }

        // targets
        var tg = [Double](repeating: 0, count: Ch.allCases.count)
        if lock > 0 {
            // the spring delays everything by about 2/omega seconds: run the targets that much ahead
            let bp = beatPos + bpm / 60 * 2 / config.omega
            let p = bp - floor(bp)
            let c = cos(2 * .pi * p)                       // +1 on the beat
            let sway = sin(.pi * bp / 2)              // side changes every 2 beats
            let alt = sin(.pi * bp)                   // alternates every beat
            let a = amp
            tg[Ch.rootY.rawValue] = 0.035 * a * (0.5 - 0.5 * c)
            tg[Ch.squash.rawValue] = -0.08 * a * c
            tg[Ch.rootX.rawValue] = 0.032 * a * sway
            tg[Ch.rootRoll.rawValue] = 0.10 * a * sway
            tg[Ch.bodyLean.rawValue] = 0.04 * a * c
            tg[Ch.headPitch.rawValue] = 0.09 * a * c
            tg[Ch.headRoll.rawValue] = -0.12 * a * sway
            tg[Ch.headYaw.rawValue] = 0.12 * a * cos(.pi * bp / 2)
            tg[Ch.flipRaiseL.rawValue] = 0.45 + 0.25 * a * alt
            tg[Ch.flipRaiseR.rawValue] = 0.45 - 0.25 * a * alt
            tg[Ch.flipSwingL.rawValue] = 0.30 * a * cos(.pi * bp)
            tg[Ch.flipSwingR.rawValue] = -0.30 * a * cos(.pi * bp)
            tg[Ch.liftL.rawValue] = 0.04 * a * max(0, alt)
            tg[Ch.liftR.rawValue] = 0.04 * a * max(0, -alt)
            tg[Ch.rotL.rawValue] = -0.22 * a * max(0, alt)
            tg[Ch.rotR.rawValue] = -0.22 * a * max(0, -alt)
            tg[Ch.happy.rawValue] = 0.9
        }
        for i in 0..<x.count { Self.spring(&x[i], &v[i], target: tg[i], omega: config.omega, dt: dt) }

        var pose = ReactionPose()
        pose.rootX = x[Ch.rootX.rawValue]
        pose.rootY = x[Ch.rootY.rawValue] + hopY * 1.2
        pose.rootRoll = x[Ch.rootRoll.rawValue]
        pose.squash = x[Ch.squash.rawValue] + hopY * 1.0
        pose.bodyLean = x[Ch.bodyLean.rawValue]
        pose.headPitch = x[Ch.headPitch.rawValue]
        pose.headRoll = x[Ch.headRoll.rawValue]
        pose.headYaw = x[Ch.headYaw.rawValue]
        pose.flipperRaiseL = x[Ch.flipRaiseL.rawValue] + 1.5 * hopY
        pose.flipperRaiseR = x[Ch.flipRaiseR.rawValue] + 1.5 * hopY
        pose.flipperSwingL = x[Ch.flipSwingL.rawValue]
        pose.flipperSwingR = x[Ch.flipSwingR.rawValue]
        pose.feetLiftL = x[Ch.liftL.rawValue]; pose.feetLiftR = x[Ch.liftR.rawValue]
        pose.feetRotL = x[Ch.rotL.rawValue]; pose.feetRotR = x[Ch.rotR.rawValue]
        pose.happyEyes = x[Ch.happy.rawValue]
        return pose
    }

    private var ampV = 0.0
}
