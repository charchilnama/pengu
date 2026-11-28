import Foundation

/// Impatient waiting: a foot taps with a small impact, flippers alternate between a tucked "arms crossed" feel and a
/// "come on" flick, an "..." bubble above the head fills dot by dot, the eyes glance at the viewer then away and down
/// at an imaginary watch, an impatient sigh puff, then a hopeful perk-up.
enum WaitingReaction: PetReaction {
    static let name = "waiting"
    static let title = "Waiting"
    static let duration = 4.6

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let env = Ease.bump(t, 0.0, 0.3, 4.3, 4.6)

        // foot tap (right foot, screen left) 2.6 Hz during 0.3...2.5, then left foot a couple of taps
        let tapEnv = Ease.bump(t, 0.3, 0.45, 2.3, 2.5)
        let tapPh = max(0, sin(2 * .pi * 2.4 * t))      // lift
        p.feetLiftR = 0.2 * tapPh * tapEnv
        p.feetRotR = -0.5 * tapPh * tapEnv
        let tap2 = Ease.bump(t, 3.0, 3.1, 3.7, 3.8)
        let tap2Ph = max(0, sin(2 * .pi * 2.4 * t + 1))
        p.feetLiftL = 0.15 * tap2Ph * tap2

        // body bobs slightly with the tap, weight on the other side
        p.rootRoll = -0.03 * tapEnv * tapPh + 0.03 * tapEnv
        p.rootY = -0.02 * tapEnv * (1 - tapPh) * 0
        p.rootYaw = 0.05 * Ease.wave(t, hz: 0.3, phase: 1) * env

        // flippers: crossed (tucked) 0.4...1.9, flick "come on" 1.9...2.6, then relax
        let tuck = Ease.bump(t, 0.3, 0.6, 1.7, 2.0)
        let flick = Ease.bump(t, 2.0, 2.15, 3.0, 3.2)
        let fw = Ease.wave(t, hz: 3.2)
        p.flipperRaiseL = -0.45 * tuck + (0.95 + 0.3 * fw) * flick
        p.flipperRaiseR = -0.45 * tuck + (0.9 - 0.3 * fw) * flick
        p.flipperSwingL = -0.2 * tuck; p.flipperSwingR = -0.2 * tuck
        p.bodyLean = 0.02 * tuck

        // gaze: glance at viewer (centre/down), away, down at "watch", back to viewer
        let viewer = Ease.bump(t, 0.5, 0.75, 1.2, 1.45)
        let away = Ease.bump(t, 1.5, 1.7, 2.1, 2.3)
        let watch = Ease.bump(t, 2.3, 2.5, 2.95, 3.15)
        p.headYaw = -0.2 * away - 0.05 * viewer
        p.gazeX = -0.55 * away
        p.gazeY = 0.4 * viewer + 0.1 * away + 0.55 * watch
        p.headPitch = 0.1 * viewer + 0.14 * watch
        p.headRoll = 0.05 * Ease.wave(t, hz: 0.5) * env

        // sigh puff 3.2...3.8
        let inhale = Ease.bump(t, 3.1, 3.4, 3.45, 3.55)
        let exhale = Ease.bump(t, 3.5, 3.7, 3.9, 4.2)
        p.squash = 0.05 * inhale - 0.07 * exhale
        p.beakOpen = 0.09 * Ease.bump(t, 3.5, 3.6, 3.85, 4.0)
        p.headPitch += 0.12 * exhale
        p.eyeOpen = 1 + 0.08 * env - 0.3 * exhale
        // hopeful perk-up at the very end
        let perk = Ease.bump(t, 4.0, 4.2, 4.3, 4.55)
        p.squash += 0.04 * perk
        p.headPitch -= 0.1 * perk
        p.eyeOpen += 0.1 * perk
        p.flipperRaiseL += 0.3 * perk; p.flipperRaiseR += 0.3 * perk

        // sprites
        var s: [ReactionSprite] = []
        // speech bubble (thoughtBubble) above the head with three dark dots appearing one by one inside it
        let bx = 1.0, by = 1.4
        let eb = Ease.bump(t, 0.45, 0.8, 3.1, 3.45)
        let bbob = 0.04 * Ease.wave(t, hz: 0.9)
        if eb > 0.01 {
            s.append(ReactionSprite(kind: .thoughtBubble, x: bx, y: by + bbob, z: 0.3, size: 1.0 * (0.8 + 0.2 * eb), alpha: eb))
            for k in 0..<2 {
                let f = Double(k)
                let ta = Ease.smooth(t, 0.4 + 0.1 * f, 0.7 + 0.1 * f) * (1 - Ease.smooth(t, 3.1, 3.4))
                s.append(ReactionSprite(kind: .thoughtDot, x: 0.35 + 0.22 * f, y: 0.72 + 0.26 * f, z: 0.25,
                                        size: 0.13 + 0.05 * f, alpha: ta))
            }
            for i in 0..<3 {
                let born = 0.85 + 0.5 * Double(i)
                let k = Ease.smooth(t, born, born + 0.18) * (1 - Ease.smooth(t, 3.1 + 0.08 * Double(i), 3.4 + 0.08 * Double(i)))
                if k > 0.01 {
                    let pulse = 1 + 0.35 * Ease.bump(t, born + 0.1, born + 0.2, born + 0.25, born + 0.45)
                    let hop = 0.05 * Ease.bump(t, born + 0.1, born + 0.2, born + 0.25, born + 0.45)
                    s.append(ReactionSprite(kind: .thoughtDot, x: bx - 0.26 + 0.26 * Double(i), y: by + bbob - 0.02 + hop, z: 0.5,
                                            size: 0.2 * k * pulse, alpha: k * eb, tint: SIMD3(0.25, 0.2, 0.35)))
                }
            }
        }
        // taps: impact + a little dust puff at the foot on each touchdown
        if tapEnv > 0.05 {
            let k = floor(2.4 * t)
            let ph = 2.4 * t - k
            if ph < 0.3 {
                let a = 1 - ph / 0.3
                s.append(ReactionSprite(kind: .impact, anchor: .root, x: -0.55, y: 0.1, z: 0.9,
                                        size: 0.75 * (0.6 + 0.6 * ph / 0.3), alpha: a * tapEnv))
                let id = Int(k)
                s.append(ReactionSprite(kind: .puff, anchor: .root, x: -0.85 - 0.3 * ph, y: 0.12 + 0.2 * ph, z: 0.9,
                                        size: 0.2 + 0.2 * ph, rotation: Hash.signed(id), alpha: 0.5 * a * tapEnv))
            }
        }
        // "come on" flick emphasis: small impact marks beside the flippers
        let fl = Ease.bump(t, 2.0, 2.15, 3.0, 3.2)
        if fl > 0.3 {
            let pk = max(0, Ease.wave(t, hz: 3.2))
            s.append(ReactionSprite(kind: .impact, anchor: .root, x: 0.95, y: 1.5, z: 0.7, size: 0.4 * pk, rotation: 0.6, alpha: pk * fl * 0.8))
            s.append(ReactionSprite(kind: .impact, anchor: .root, x: -0.95, y: 1.4, z: 0.7, size: 0.3 * (1 - pk), rotation: -0.6, alpha: (1 - pk) * fl * 0.6))
        }
        // sigh puff, bigger and trailing
        for j in 0..<2 {
            let pu = (t - 3.5 - 0.1 * Double(j)) / 0.95
            if pu > 0 && pu < 1 {
                s.append(ReactionSprite(kind: .puff, x: 0.15 + 0.7 * pu + 0.2 * Double(j), y: 0.2 - 0.1 * pu + 0.25 * Double(j) * pu, z: 0.9,
                                        size: 0.45 + 0.5 * pu, rotation: 0.4 * Double(j), alpha: 0.9 * (1 - pu) * (1 - 0.2 * Double(j))))
            }
        }
        p.sprites = s.filter { $0.alpha > 0.002 }
        return p
    }
}
