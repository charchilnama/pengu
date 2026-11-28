import Foundation

/// Puzzled head scratch: the flipper (screen right) lifts to the head and scratches in bigger strokes while the head
/// tilts and the eyes look up and aside. An "hmm" speech bubble pops beside the head, two "?" pop and wobble, a small
/// sweat drop slides down the side of the face; then the flipper lowers and a slow blink settles it.
enum HeadScratchReaction: PetReaction {
    static let name = "head-scratch"
    static let title = "Scratch head"
    static let duration = 3.4

    /// Pop-in scale with overshoot: 0 before `s`, ~1 after ~0.3 s, back to 0 over [e, e + 0.3].
    private static func pop(_ t: Double, _ s: Double, _ e: Double) -> Double {
        let u = Ease.clamp01((t - s) / 0.32)
        let over = u < 1 ? (1 - pow(1 - u, 3)) * (1 + 0.25 * sin(u * .pi)) : 1
        return over * (1 - Ease.smooth(t, e, e + 0.3))
    }

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let up = Ease.bump(t, 0.05, 0.55, 2.7, 3.15)           // flipper raised
        let scratchEnv = Ease.bump(t, 0.65, 0.85, 2.3, 2.6)     // strokes
        let tilt = Ease.bump(t, 0.1, 0.65, 2.8, 3.25)           // head tilt toward the flipper
        let scr = Ease.wave(t, hz: 4.5)

        p.flipperRaiseL = 1.19 * up + 0.1 * scratchEnv * scr
        p.flipperSwingL = 0.9 * up + 0.3 * scratchEnv * Ease.wave(t, hz: 4.5, phase: 1.4)
        p.headRoll = -0.48 * tilt + 0.07 * scratchEnv * scr
        p.headYaw = 0.15 * tilt
        p.headPitch = -0.1 * tilt
        p.gazeX = 0.3 * tilt - 0.35 * Ease.bump(t, 1.4, 1.7, 1.9, 2.3)
        p.gazeY = -0.55 * tilt
        p.bodyLean = -0.02 * tilt
        p.rootRoll = -0.05 * tilt
        p.rootX = 0.02 * scratchEnv * scr
        p.squash = -0.01 * tilt
        p.eyeOpen = 1 + 0.06 * tilt
        p.beakOpen = 0.1 * Ease.bump(t, 1.0, 1.08, 1.15, 1.23) + 0.08 * Ease.bump(t, 1.5, 1.58, 1.65, 1.73)
        let blink = Ease.bump(t, 2.95, 3.08, 3.12, 3.28)
        p.eyeOpen *= 1 - 0.95 * blink

        var s: [ReactionSprite] = []
        let hm = pop(t, 0.8, 2.75)
        if hm > 0.01 {
            s.append(ReactionSprite(kind: .hmm, x: -0.55, y: 1.0 + 0.04 * Ease.wave(t, hz: 0.8), z: 0.7,
                                    size: 0.65 * hm, rotation: 0.1 + 0.03 * Ease.wave(t, hz: 1.3), alpha: min(1, hm)))
        }
        let qs: [(s: Double, e: Double, x: Double, y: Double, sz: Double, ph: Double)] = [
            (1.15, 2.9, 0.55, 1.35, 0.7, 0), (1.6, 2.85, 0.95, 0.85, 0.5, 1.7)]
        for q in qs {
            let k = pop(t, q.s, q.e)
            if k > 0.01 {
                let w = 0.3 * Ease.wave(t, hz: 2.2, phase: q.ph) * Ease.smooth(t, q.s, q.s + 0.4)
                s.append(ReactionSprite(kind: .question, x: q.x, y: q.y + 0.05 * Ease.wave(t, hz: 1.1, phase: q.ph),
                                        z: 0.7, size: q.sz * k, rotation: w, alpha: min(1, k)))
            }
        }
        let sd0 = 0.9, sdU = (t - sd0) / 1.5
        if sdU > 0 && sdU < 1 {
            let a = Ease.smooth(sdU, 0, 0.15) * (1 - Ease.smooth(sdU, 0.7, 1))
            s.append(ReactionSprite(kind: .sweatDrop, x: -0.72, y: 0.55 - 0.45 * sdU * sdU, z: 0.6,
                                    size: 0.4 * (0.6 + 0.4 * Ease.smooth(sdU, 0, 0.2)), alpha: a))
        }
        p.sprites = s
        return p
    }
}
