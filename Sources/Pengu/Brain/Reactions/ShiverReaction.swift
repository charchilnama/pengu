import Foundation

/// Comedic fake-cold shiver (round 2): hunch with flippers hugging the body, a strong tremble with squash, a "brrr"
/// text shaking beside the head, snowflakes and breath puffs, a big shake-off that flings the flakes outward, then a
/// relieved sigh puff.
enum ShiverReaction: PetReaction {
    static let name = "shiver"
    static let title = "Shiver"
    static let duration = 3.0

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let tuck = Ease.bump(t, 0.0, 0.35, 2.0, 2.4)           // hunched, flippers hugging
        let trem = Ease.bump(t, 0.3, 0.8, 1.8, 2.05)           // tremble envelope
        let shake = Ease.bump(t, 1.95, 2.05, 2.3, 2.55)        // big brrr shake-off
        let sighIn = Ease.bump(t, 2.4, 2.55, 2.55, 2.65)
        let sigh = Ease.bump(t, 2.6, 2.7, 2.75, 3.0)

        let f12 = Ease.wave(t, hz: 12)
        let f9 = Ease.wave(t, hz: 9, phase: 1.3)
        let chatter = 0.5 + 0.5 * Ease.wave(t, hz: 10)
        let brr = Ease.wave(t, hz: 7)

        p.rootRoll = 0.06 * trem * f12 + 0.14 * shake * brr
        p.rootX = 0.025 * trem * f9 + 0.05 * shake * Ease.wave(t, hz: 7, phase: 1.6)
        p.rootYaw = 0.1 * shake * Ease.wave(t, hz: 7, phase: 0.8)
        p.squash = -0.08 * tuck + 0.05 * trem * Ease.wave(t, hz: 12, phase: 2) + 0.07 * sighIn - 0.06 * sigh
        p.bodyLean = 0.07 * tuck - 0.05 * sigh
        p.rootY = -0.012 * tuck + 0.015 * sighIn + 0.012 * trem * max(0, Ease.wave(t, hz: 12, phase: 1))

        p.headRoll = 0.06 * trem * f12 + 0.2 * shake * Ease.wave(t, hz: 7, phase: 0.4)
        p.headYaw = 0.25 * shake * Ease.wave(t, hz: 7, phase: 0.9)
        p.headPitch = 0.1 * tuck - 0.15 * sighIn + 0.12 * sigh

        p.eyeOpen = max(0.05, 1 - 0.65 * tuck - 0.3 * shake * (1 - tuck) - 0.3 * sigh)
        p.beakOpen = 0.18 * trem * chatter + 0.2 * sigh + 0.12 * shake * chatter

        // flippers hug the belly (negative raise) and tremble, then flap out in the shake-off
        let vib = 0.07 * trem * Ease.wave(t, hz: 14)
        p.flipperRaiseL = -0.25 * tuck + vib + 0.6 * shake
        p.flipperRaiseR = -0.25 * tuck - vib + 0.6 * shake
        p.flipperSwingL = 0.35 * tuck + 0.1 * trem * Ease.wave(t, hz: 13, phase: 1)
        p.flipperSwingR = 0.35 * tuck + 0.1 * trem * Ease.wave(t, hz: 13, phase: 2.5)

        p.feetLiftL = 0.014 * trem * max(0, Ease.wave(t, hz: 12))
        p.feetLiftR = 0.014 * trem * max(0, Ease.wave(t, hz: 12, phase: .pi))

        p.sprites = sprites(at: t, trem: trem)
        return p
    }

    private static func sprites(at t: Double, trem: Double) -> [ReactionSprite] {
        var out: [ReactionSprite] = []
        // "brrr" shaking harder as the cold peaks
        let brrA = Ease.bump(t, 0.35, 0.6, 2.0, 2.3)
        if brrA > 0.01 {
            let amp = 0.04 + 0.08 * trem
            out.append(ReactionSprite(kind: .brrr, anchor: .head,
                                      x: 0.85 + amp * Ease.wave(t, hz: 16), y: 1.05 + 0.6 * amp * Ease.wave(t, hz: 13, phase: 1),
                                      z: 0.3, size: 0.85, rotation: 0.12 + 0.14 * trem * Ease.wave(t, hz: 15), alpha: brrA))
        }
        // snowflakes: more, bigger
        for i in 0..<14 {
            let life = 1.0
            let birth = 0.45 + Double(i) * 0.1 + 0.05 * Hash.signed(i * 3 + 1)
            let a = t - birth
            guard a > 0, a < life else { continue }
            let u = a / life
            let side: Double = i % 2 == 0 ? 1 : -1
            let x = side * (0.6 + 0.9 * u) + 0.15 * Hash.signed(i * 7)
            let y = 1.0 + 0.6 * Hash.unit(i * 5) + 0.6 * u - 0.9 * u * u
            let alpha = Ease.smooth(u, 0, 0.12) * (1 - Ease.smooth(u, 0.7, 1))
            out.append(ReactionSprite(kind: .coldDrop, anchor: .root, x: x, y: y, z: 0.5,
                                      size: 0.45 + 0.15 * Hash.unit(i * 11), rotation: u * 3 * side, alpha: alpha))
        }
        // shake-off burst
        for i in 0..<12 {
            let a = t - (2.0 + Double(i) * 0.025)
            let life = 0.6
            guard a > 0, a < life else { continue }
            let u = a / life
            let ang = (Double(i) / 12) * 2 * .pi + 0.3 * Hash.signed(i + 40)
            let r = 0.5 + 1.0 * (1 - (1 - u) * (1 - u))
            out.append(ReactionSprite(kind: .coldDrop, anchor: .head, x: cos(ang) * r, y: 0.1 + sin(ang) * r * 0.8 - 0.2 * u * u,
                                      z: 0.4, size: 0.45 + 0.12 * Hash.unit(i + 60), rotation: u * 4 * (i % 2 == 0 ? 1 : -1),
                                      alpha: 1 - Ease.smooth(u, 0.5, 1)))
        }
        // breath puffs
        for i in 0..<5 {
            let life = 0.8
            let birth = 0.8 + Double(i) * 0.25
            let a = t - birth
            guard a > 0, a < life, birth < 2.0 else { continue }
            let u = a / life
            out.append(ReactionSprite(kind: .puff, anchor: .head, x: 0.3 + 0.6 * u + 0.05 * Hash.signed(i), y: -0.25 + 0.45 * u,
                                      z: 0.75, size: 0.3 + 0.3 * u, alpha: Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.5, 1))))
        }
        let sa = t - 2.6
        if sa > 0, sa < 0.39 {
            let u = sa / 0.4
            out.append(ReactionSprite(kind: .puff, anchor: .head, x: 0.4 + 0.5 * u, y: -0.3 + 0.2 * u, z: 0.75,
                                      size: 0.4 + 0.4 * u, alpha: Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.5, 1))))
        }
        return out
    }
}
