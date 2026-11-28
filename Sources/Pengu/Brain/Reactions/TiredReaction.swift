import Foundation

/// Sleepy / drained (rate limit): eyes droop, a BIG yawn (head back, beak very wide, a large breath puff), a stretchy
/// sleepy eye rub with one flipper, the head nods off and jolts back (a startled catch), big Zzz float up, a droopy
/// sag and a final sleepy exhale.
enum TiredReaction: PetReaction {
    static let name = "tired"
    static let title = "Tired"
    static let duration = 4.9

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.5, 4.3, 4.9)
        let yawn = Ease.bump(t, 0.5, 1.2, 2.0, 2.4)
        let inhale = Ease.bump(t, 0.4, 0.9, 1.0, 1.2)
        // head nod-off: slow drop, then a fast jolt back up past neutral (catch) and a settle
        func nod(_ a: Double, _ depth: Double) -> Double {
            depth * Ease.smooth(t, a, a + 0.55) * (1 - Ease.smooth(t, a + 0.55, a + 0.7))
        }
        let nods = nod(3.0, 0.4) + nod(3.85, 0.26)
        let jolt = Ease.bump(t, 3.55, 3.62, 3.66, 3.9)   // startled catch after the first nod
        let rub = Ease.bump(t, 2.45, 2.8, 3.0, 3.3)      // eye rub

        p.headPitch = 0.1 * on - 0.46 * yawn + nods - 0.16 * jolt
        p.headRoll = 0.07 * on * Ease.wave(t, hz: 0.35) + 0.04 * nods + 0.12 * rub
        p.bodyLean = 0.04 * on - 0.04 * yawn + 0.05 * nods - 0.04 * jolt
        p.rootY = -0.02 * on - 0.012 * nods + 0.02 * yawn + 0.03 * jolt
        p.squash = -0.06 * on + 0.06 * inhale + 0.04 * yawn + 0.05 * jolt
        p.beakOpen = 1.15 * Ease.bump(t, 0.6, 1.2, 1.95, 2.35)

        let slowBlink = Ease.bump(t, 2.35, 2.5, 2.6, 2.8)
        let wideJolt = Ease.bump(t, 3.55, 3.62, 3.7, 3.85)
        p.eyeOpen = max(0.05, 1 - 0.5 * on - 0.25 * nods - 0.45 * yawn - 0.3 * slowBlink - 0.4 * rub + 0.5 * wideJolt)
        p.gazeY = -0.3 * on

        // flippers hang low; lift with the yawn; screen-right flipper (L) rubs the eye side
        let rubWave = rub * Ease.wave(t, hz: 2.2)
        p.flipperRaiseL = -0.2 * on + 0.45 * yawn + 0.1 * inhale + 0.95 * rub + 0.12 * rubWave
        p.flipperRaiseR = -0.2 * on + 0.45 * yawn + 0.1 * inhale
        p.flipperSwingL = 0.05 * on * Ease.wave(t, hz: 0.5) + 0.3 * rub
        p.flipperSwingR = 0.05 * on * Ease.wave(t, hz: 0.5, phase: 0.8)

        let exhale = Ease.bump(t, 4.2, 4.45, 4.6, 4.9)
        p.squash += -0.05 * exhale
        p.beakOpen += 0.3 * exhale
        p.headPitch += 0.05 * exhale

        // sprites
        let pu = (t - 1.6) / 1.0
        if pu > 0 && pu < 1 {
            let a = Ease.smooth(pu, 0, 0.2) * (1 - Ease.smooth(pu, 0.55, 1))
            p.sprites.append(ReactionSprite(kind: .puff, anchor: .head, x: 0.2 + 0.6 * pu, y: 0.25 + 0.5 * pu, z: 0.8,
                                            size: 0.65 + 0.45 * pu, alpha: a))
        }
        for i in 0..<3 {
            let u = (t - (2.9 + 0.42 * Double(i))) / 1.15
            guard u > 0 && u < 1 else { continue }
            let a = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.65, 1))
            p.sprites.append(ReactionSprite(kind: .zzz, anchor: .head, x: 0.5 + 0.22 * Double(i) + 0.08 * Ease.wave(t, hz: 1, phase: Double(i) * 2),
                                            y: 0.55 + 0.95 * u, z: 0.3, size: 0.4 + 0.25 * u + 0.05 * Double(i),
                                            rotation: -0.15 + 0.1 * Double(i), alpha: a))
        }
        let fu = (t - 4.25) / 0.6
        if fu > 0 && fu < 1 {
            let a = Ease.smooth(fu, 0, 0.25) * (1 - Ease.smooth(fu, 0.5, 1))
            p.sprites.append(ReactionSprite(kind: .puff, anchor: .head, x: -0.1 - 0.4 * fu, y: -0.1 + 0.2 * fu, z: 0.8,
                                            size: 0.35 + 0.2 * fu, alpha: 0.75 * a))
        }
        // jolt: tiny sweat-free startle lines (sparkles flick out either side of the head)
        let ju = (t - 3.58) / 0.35
        if ju > 0 && ju < 1 {
            for k in 0..<2 {
                let sd: Double = k == 0 ? 1 : -1
                p.sprites.append(ReactionSprite(kind: .sparkle, anchor: .head, x: sd * (0.75 + 0.2 * ju), y: 0.5, z: 0.4,
                                                size: 0.22 * (1 - ju), rotation: sd * ju, alpha: 1 - ju))
            }
        }
        return p
    }
}
