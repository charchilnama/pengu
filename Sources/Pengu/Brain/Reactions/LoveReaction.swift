import Foundation

/// Smitten: happy "^ ^" eyes and a dreamy tilt, a pink halo glows behind. The flippers swing in and clasp together at
/// the chest, a heart is held between them at the peak (pulsing with two heartbeats), then the flippers open and the
/// heart floats up while a stream of hearts and sparkles drifts around the head.
enum LoveReaction: PetReaction {
    static let name = "love"
    static let title = "Love"
    static let duration = 3.4

    private static func beat(_ t: Double, _ c: Double) -> Double {
        Ease.smooth(t, c - 0.12, c) * (1 - Ease.smooth(t, c, c + 0.28))
    }

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.4, 2.9, 3.4)
        p.happyEyes = Ease.bump(t, 0.1, 0.4, 2.95, 3.3)
        let sway = Ease.wave(t, hz: 0.7, phase: -0.4)
        p.headRoll = on * (0.28 + 0.07 * sway)
        p.headPitch = -0.08 * on
        p.headYaw = 0.08 * on * sway
        p.rootRoll = on * (-0.06 + 0.06 * sway)
        p.rootX = on * 0.04 * sway
        p.bodyLean = 0.04 * on
        let b1 = beat(t, 1.0), b2 = beat(t, 1.55)
        let b = b1 + b2
        p.squash = 0.07 * b - 0.02 * on
        p.rootY = 0.02 * b
        // flippers: a small outward anticipation, then swing in together over the chest (strong negative raise), hold, open
        let wind = Ease.bump(t, 0.1, 0.35, 0.4, 0.6)
        let clasp = Ease.bump(t, 0.4, 0.85, 2.2, 2.7)
        let flutter = Ease.bump(t, 1.2, 1.4, 2.0, 2.2) * Ease.wave(t, hz: 3.5)
        let r = 0.3 * wind - 0.95 * clasp + 0.07 * flutter
        p.flipperRaiseL = r
        p.flipperRaiseR = r
        p.flipperSwingL = 0.55 * clasp
        p.flipperSwingR = 0.55 * clasp
        p.beakOpen = 0.04 * on
        p.feetLiftL = 0.012 * on * max(0, sway)
        p.feetLiftR = 0.012 * on * max(0, -sway)

        var s: [ReactionSprite] = []
        let halo = Ease.bump(t, 0.1, 0.6, 2.9, 3.4)
        s.append(ReactionSprite(kind: .glow, anchor: .root, x: 0, y: 1.5, z: -0.3, size: 2.6,
                                alpha: 0.42 * halo * (0.85 + 0.15 * Ease.wave(t, hz: 1.4)),
                                tint: SIMD3(1.0, 0.55, 0.75), front: false))
        // heart held between the flippers (lower chest, below the face), then floats up and away
        let pop = Ease.smooth(t, 0.7, 1.0)
        let held = 1 - Ease.smooth(t, 2.3, 3.0)
        if pop > 0.01 && held > 0.01 {
            let pulse = 1 + 0.22 * b1 + 0.22 * b2
            let over = 1 + 0.3 * sin(.pi * Ease.clamp01((t - 0.7) / 0.3))
            let float = Ease.smooth(t, 2.2, 3.0)
            s.append(ReactionSprite(kind: .heart, anchor: .root, x: 0, y: 0.95 + 0.15 * pop + 0.9 * float, z: 0.95,
                                    size: 0.5 * pop * pulse * over, rotation: 0.1 * sway, alpha: held))
            // little sparkle burst at the moment it appears
            for k in 0..<4 {
                let u = (t - 0.95) / 0.5
                guard u > 0, u < 1 else { continue }
                let a = Double(k) * .pi / 2 + .pi / 4
                let rr = 0.35 + 0.35 * u
                s.append(ReactionSprite(kind: .sparkle, anchor: .root, x: rr * cos(a), y: 1.1 + rr * sin(a), z: 1.0,
                                        size: 0.2 * (1 - u), rotation: u * 2, alpha: 1 - u))
            }
        }
        // stream of hearts rising around the head
        for i in 0..<13 {
            let start = 0.8 + Double(i) * 0.1 + 0.06 * Hash.signed(i * 7 + 1)
            let life = 1.0 + 0.3 * Hash.unit(i * 7 + 2)
            let u = (t - start) / life
            guard u > 0, u < 1 else { continue }
            let side: Double = (i % 2 == 0) ? 1 : -1
            let x0 = side * (0.55 + 0.5 * Hash.unit(i * 7 + 3))
            let drift = 0.25 * Hash.signed(i * 7 + 4) * u + 0.12 * sin(u * 6 + Double(i))
            let size = 0.18 + 0.22 * Hash.unit(i * 7 + 5)
            let fade = Ease.smooth(u, 0, 0.15) * (1 - Ease.smooth(u, 0.65, 1))
            s.append(ReactionSprite(kind: .heart, anchor: .head, x: x0 + drift, y: -0.2 + 1.9 * u, z: 0.5,
                                    size: size * (0.6 + 0.4 * Ease.smooth(u, 0, 0.2)),
                                    rotation: 0.35 * Hash.signed(i * 7 + 6) + 0.15 * sin(u * 8 + Double(i)), alpha: fade))
        }
        for i in 0..<9 {
            let start = 0.5 + Double(i) * 0.24
            let life = 0.8 + 0.3 * Hash.unit(i * 11 + 1)
            let u = (t - start) / life
            guard u > 0, u < 1 else { continue }
            let ang = Hash.unit(i * 11 + 2) * 2 * .pi + u * 1.6
            let rr = 0.95 + 0.25 * Hash.unit(i * 11 + 3)
            let tw = 0.5 + 0.5 * sin(u * 14 + Double(i))
            let fade = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.7, 1))
            s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: rr * cos(ang), y: 0.35 + 0.7 * sin(ang) + 0.2 * u, z: 0.55,
                                    size: (0.2 + 0.18 * Hash.unit(i * 11 + 4)) * (0.6 + 0.4 * tw),
                                    rotation: u * 2, alpha: fade * (0.6 + 0.4 * tw)))
        }
        p.sprites = s.filter { $0.alpha > 0.01 && $0.size > 0.01 }
        return p
    }
}
