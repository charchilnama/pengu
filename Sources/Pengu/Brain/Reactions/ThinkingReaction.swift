import Foundation

/// Thinking: classic thinker. The flipper comes up to the chin, head tilts toward it and toward a thought bubble that
/// shows a "?", then "...", then a lightbulb "aha!" with a big glow, sparkle burst and a hop. Slow pacing sway.
enum ThinkingReaction: PetReaction {
    static let name = "thinking"
    static let title = "Thinking"
    static let duration = 4.6

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let settle = Ease.smooth(t, 0.0, 0.6)
        let ponder = settle * (1 - Ease.smooth(t, 3.0, 3.35))
        let sway = Ease.wave(t, hz: 0.4) * ponder
        let pace = Ease.wave(t, hz: 0.55, phase: 0.5) * ponder
        let dip = Ease.bump(t, 2.95, 3.12, 3.12, 3.3)           // anticipation crouch
        let hop = Ease.bump(t, 3.3, 3.5, 3.55, 3.9)
        let up = Ease.bump(t, 3.25, 3.5, 3.8, 4.4)

        p.headRoll = 0.3 * ponder + 0.05 * sway
        p.headPitch = -0.1 * ponder + 0.03 * Ease.wave(t, hz: 0.6, phase: 1) * ponder
        p.headYaw = 0.16 * ponder + 0.05 * sway
        p.gazeX = 0.55 * ponder
        p.gazeY = 0.55 * ponder
        let hand = Ease.smooth(t, 0.2, 0.9) * (1 - Ease.smooth(t, 3.0, 3.3))
        let tap = 0.05 * Ease.wave(t, hz: 1.1) * hand        // finger-tap at the chin
        p.flipperRaiseL = 0.72 * hand + tap
        p.flipperSwingL = 1.0 * hand
        p.flipperRaiseR = -0.25 * ponder
        p.rootRoll = -0.09 * ponder + 0.03 * sway           // lean toward the chin flipper
        p.bodyLean = 0.05 * ponder
        p.rootX = 0.05 * pace
        p.rootYaw = 0.06 * pace
        let blink = Ease.bump(t, 1.75, 1.95, 2.0, 2.25)
        p.eyeOpen = 1 - (0.08 + 0.92 * blink) * ponder
        p.squash = -0.07 * dip + 0.12 * up
        p.rootY = 0.1 * hop
        if t > 3.0 { p.eyeOpen = 1.0 + 0.15 * up }
        p.beakOpen = 0.1 * Ease.bump(t, 3.3, 3.4, 3.6, 3.8)
        p.flipperRaiseL += 0.55 * up
        p.flipperRaiseR += 0.6 * up

        // --- sprites ---
        var s: [ReactionSprite] = []
        let bx = 1.05, by = 1.35
        let bubble = Ease.smooth(t, 0.35, 0.8) * (1 - Ease.smooth(t, 4.05, 4.4))
        for i in 0..<3 {
            let a = Ease.smooth(t, 0.2 + 0.12 * Double(i), 0.45 + 0.12 * Double(i)) * (1 - Ease.smooth(t, 4.0, 4.3))
            let f = Double(i)
            s.append(ReactionSprite(kind: .thoughtDot, x: 0.3 + 0.2 * f, y: 0.55 + 0.2 * f, z: 0.2,
                                    size: 0.12 + 0.04 * f, alpha: a))
        }
        // second tiny dot trail on the other side, a little later
        for i in 0..<2 {
            let a = Ease.smooth(t, 0.9 + 0.15 * Double(i), 1.15 + 0.15 * Double(i)) * (1 - Ease.smooth(t, 3.0, 3.3))
            s.append(ReactionSprite(kind: .thoughtDot, x: -0.45 - 0.2 * Double(i), y: 0.75 + 0.18 * Double(i), z: 0.2,
                                    size: 0.09 + 0.03 * Double(i), alpha: a * 0.8 + 0, tint: SIMD3(0.8, 0.85, 1)))
        }
        let bob = 0.03 * Ease.wave(t, hz: 0.5)
        let pop = 0.8 + 0.2 * Ease.smooth(t, 0.35, 0.8)
        s.append(ReactionSprite(kind: .thoughtBubble, x: bx, y: by + bob, z: 0.3, size: 1.3 * pop, alpha: bubble))
        func g(_ a: Double, _ b: Double) -> Double { Ease.bump(t, a, a + 0.15, b - 0.15, b) }
        let qA = g(0.8, 1.95), eA = g(1.9, 3.0), bA = g(3.05, 4.2)
        let wob = 0.1 * Ease.wave(t, hz: 1.0)
        s.append(ReactionSprite(kind: .question, x: bx, y: by + bob + 0.02, z: 0.4, size: 0.65, rotation: wob, alpha: qA))
        // a tiny second "?" floating off the bubble
        let q2 = g(1.3, 2.3)
        s.append(ReactionSprite(kind: .question, x: -0.55, y: 1.15 + 0.1 * Ease.wave(t, hz: 0.7), z: 0.4, size: 0.3,
                                rotation: -0.25 + wob, alpha: q2 * 0.8))
        s.append(ReactionSprite(kind: .ellipsis, x: bx, y: by + bob + 0.02, z: 0.4,
                                size: 0.36 * (1 + 0.06 * Ease.wave(t, hz: 1.6)), alpha: eA))
        let ahaT = t - 3.05
        if ahaT > 0 && bA > 0 {
            let flash = Ease.bump(t, 3.05, 3.2, 3.4, 4.2)
            let gl = 1 + 0.1 * Ease.wave(t, hz: 3)
            s.append(ReactionSprite(kind: .glow, x: bx, y: by + bob, z: 0.35, size: 2.6 * gl, alpha: 0.75 * flash, tint: SIMD3(1, 0.95, 0.55)))
            s.append(ReactionSprite(kind: .glow, anchor: .head, x: 0, y: 0.1, z: 0.1, size: 2.4, alpha: 0.28 * flash,
                                    tint: SIMD3(1, 0.95, 0.6), front: false))
            let sc = 0.62 + 0.28 * Ease.bump(t, 3.05, 3.25, 3.3, 3.6) + 0.04 * Ease.wave(t, hz: 4)
            s.append(ReactionSprite(kind: .lightbulb, x: bx, y: by + bob + 0.02, z: 0.45, size: sc, alpha: bA))
            for i in 0..<12 {
                let born = 3.15 + 0.045 * Double(i)
                let u = (t - born) / 1.0
                guard u > 0, u < 1 else { continue }
                let ang = Double(i) / 12 * 2 * .pi + Hash.signed(i) * 0.25
                let r = 0.4 + (0.5 + 0.35 * Hash.unit(i + 20)) * (1 - (1 - u) * (1 - u))
                s.append(ReactionSprite(kind: i % 3 == 0 ? .star : .sparkle, x: min(1.6, bx + cos(ang) * r), y: by + 0.05 + sin(ang) * r * 0.9, z: 0.5,
                                        size: (0.3 + 0.12 * Hash.unit(i + 40)) * (1 - 0.5 * u), rotation: ang + u * 2,
                                        alpha: (1 - u) * (0.7 + 0.3 * Ease.wave(t, hz: 6, phase: Double(i)))))
            }
        }
        p.sprites = s.filter { $0.alpha > 0.002 }
        return p
    }
}
