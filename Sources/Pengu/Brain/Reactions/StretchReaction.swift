import Foundation

/// Big morning stretch: small crouch, slow rise onto the toes, flippers sweep up and back, head tips back with a wide
/// yawn under a warm glow, a trembling held peak with sparkle trails drifting up, then a content puff and a satisfied
/// wiggle with a happy blink.
enum StretchReaction: PetReaction {
    static let name = "stretch"
    static let title = "Stretch"
    static let duration = 3.6

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let crouch = Ease.bump(t, 0.05, 0.4, 0.4, 0.85)
        let rise = Ease.bump(t, 0.4, 1.4, 2.1, 2.75)
        let yawn = Ease.bump(t, 0.8, 1.35, 1.95, 2.4)
        let peak = Ease.bump(t, 1.3, 1.5, 2.0, 2.2)
        let tremble = peak * Ease.wave(t, hz: 5.5) * 0.012

        p.squash = -0.06 * crouch + 0.13 * rise + tremble
        p.rootY = 0.07 * rise - 0.015 * crouch
        p.bodyLean = -0.07 * rise + 0.04 * crouch
        p.feetRotL = 0.45 * rise; p.feetRotR = 0.45 * rise
        p.feetLiftL = 0.025 * rise; p.feetLiftR = 0.025 * rise

        let up = 1.15 * rise - 0.15 * crouch
        p.flipperRaiseL = up + tremble * 3; p.flipperRaiseR = up - tremble * 3
        p.flipperSwingL = -0.5 * rise; p.flipperSwingR = -0.5 * rise

        p.headPitch = -0.38 * yawn + 0.08 * crouch
        p.headRoll = 0.06 * yawn * Ease.wave(t, hz: 0.8)
        p.beakOpen = 0.5 * yawn
        p.eyeOpen = 1 - 0.85 * yawn

        // settle: sag, then a satisfied side-to-side wiggle
        let settle = Ease.bump(t, 2.1, 2.4, 2.8, 3.1)
        p.squash += -0.04 * settle
        let shake = settle * Ease.wave(t, hz: 4.5)
        p.flipperRaiseL += 0.18 * shake; p.flipperRaiseR -= 0.18 * shake
        let wig = Ease.bump(t, 2.7, 2.85, 3.2, 3.5) * Ease.wave(t, hz: 3.2)
        p.rootRoll = 0.04 * shake + 0.07 * wig
        p.rootX = 0.03 * wig
        p.headYaw = 0.1 * shake + 0.1 * wig
        p.squash += 0.025 * Ease.bump(t, 2.7, 2.85, 3.2, 3.5) * Ease.wave(t, hz: 6.4, phase: 1)
        let blink = Ease.bump(t, 2.55, 2.7, 3.2, 3.4)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.9 * blink)
        p.happyEyes = 0.7 * Ease.bump(t, 2.5, 2.7, 3.2, 3.45)

        // warm glow, clearly visible
        let glow = 0.9 * Ease.bump(t, 0.6, 1.4, 2.2, 3.0) * (1 + 0.08 * Ease.wave(t, hz: 3, phase: 1))
        if glow > 0.005 {
            p.sprites.append(ReactionSprite(kind: .glow, anchor: .root, x: 0, y: 1.4, z: -0.3, size: 2.8, alpha: glow,
                                            tint: SIMD3(1, 0.82, 0.45), front: false))
        }
        // yawn puff: bigger, drifts up and out
        let pu = (t - 2.2) / 0.9
        if pu > 0 && pu < 1 {
            let a = Ease.smooth(pu, 0, 0.2) * (1 - Ease.smooth(pu, 0.5, 1))
            p.sprites.append(ReactionSprite(kind: .puff, anchor: .head, x: 0.2 + 0.45 * pu, y: -0.1 + 0.4 * pu, z: 0.8,
                                            size: 0.42 + 0.3 * pu, alpha: 0.9 * a))
        }
        // sparkle trails: each streak is a column of small sparkles rising and fading, born during the peak
        for c in 0..<4 {
            let side: Double = c % 2 == 0 ? 1 : -1
            let x0 = side * (0.9 + 0.3 * Hash.unit(c * 5 + 1))
            let birth = 1.4 + 0.22 * Double(c)
            for k in 0..<4 {
                let u = (t - (birth + 0.09 * Double(k))) / 0.8
                guard u > 0, u < 1 else { continue }
                let a = Ease.smooth(u, 0, 0.15) * (1 - Ease.smooth(u, 0.4, 1)) * (0.6 + 0.4 * Ease.wave(t, hz: 6, phase: Double(c + k)))
                let sz = (0.28 - 0.045 * Double(k)) * (1 - 0.3 * u)
                p.sprites.append(ReactionSprite(kind: .sparkle, anchor: .root, x: x0 + 0.1 * sin(u * 5 + Double(c)),
                                                y: 1.1 + 1.6 * u + 0.1 * Hash.signed(c * 5 + 2), z: 0.4,
                                                size: sz, rotation: u * 1.5, alpha: a))
            }
        }
        // happy twinkles around the head at the end
        for i in 0..<3 {
            let u = (t - (2.7 + 0.12 * Double(i))) / 0.6
            guard u > 0 && u < 1 else { continue }
            let a = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.55, 1)) * (0.6 + 0.4 * Ease.wave(t, hz: 6, phase: Double(i)))
            let side = i == 1 ? -1.0 : 1.0
            p.sprites.append(ReactionSprite(kind: .sparkle, anchor: .head, x: side * (0.65 + 0.2 * Hash.unit(i)),
                                            y: 0.35 + 0.3 * Double(i) + 0.2 * u, z: 0.4,
                                            size: 0.3 + 0.08 * Double(i % 2), rotation: u * 1.2, alpha: a))
        }
        p.sprites = p.sprites.filter { $0.alpha > 0.01 && $0.size > 0.01 }
        return p
    }
}
