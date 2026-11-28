import Foundation

/// Typing: a small, low laptop in front; the flippers rise above its top edge and tap in alternating strokes, key flashes
/// pop on every tap, code particles stream up toward a floating screen glow, the head lifts once to glance at the viewer,
/// then a satisfied finish.
enum TypingReaction: PetReaction {
    static let name = "typing"
    static let title = "Typing"
    static let duration = 3.8

    private static func tapPhase(_ t: Double) -> Double {
        2 * .pi * (2.8 * t + 0.25 * sin(2 * .pi * 0.9 * t) + 0.1 * sin(2 * .pi * 2.3 * t))
    }

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let work = Ease.smooth(t, 0.0, 0.4) * (1 - Ease.smooth(t, 3.2, 3.4))
        let satisfied = Ease.bump(t, 3.25, 3.5, 3.55, 3.8)
        let prop = Ease.smooth(t, 0.05, 0.4) * (1 - Ease.smooth(t, 3.45, 3.75))
        let glance = Ease.bump(t, 1.5, 1.75, 2.0, 2.25)         // one look up at the viewer
        let typing = work * (1 - glance)

        let ph = tapPhase(t)
        let tapL = pow(max(0, sin(ph)), 0.7)
        let tapR = pow(max(0, sin(ph + .pi)), 0.7)
        let sL = 0.85 + 0.15 * sin(t * 7.3), sR = 0.85 + 0.15 * sin(t * 6.1 + 1)
        // strokes: from hovering above the laptop edge (0.95) to a big tap peak (1.25)
        let hover = 0.95 * work
        p.flipperRaiseL = hover + 0.3 * tapL * sL * work - 0.25 * (1 - tapL) * work * 0
        p.flipperRaiseR = hover + 0.3 * tapR * sR * work
        p.flipperRaiseL -= 0.2 * (1 - tapL) * typing
        p.flipperRaiseR -= 0.2 * (1 - tapR) * typing
        p.flipperSwingL = 0.3 * work
        p.flipperSwingR = 0.3 * work

        p.headPitch = (0.2 + 0.05 * (tapL + tapR)) * typing - 0.15 * glance - 0.2 * satisfied
        p.headRoll = 0.03 * Ease.wave(t, hz: 0.7) * work + 0.08 * glance
        p.bodyLean = 0.1 * typing - 0.03 * glance - 0.05 * satisfied
        p.rootY = -0.01 * work
        p.squash = -0.02 * work + 0.06 * satisfied
        p.rootRoll = 0.02 * (tapL - tapR) * work

        let line = (t * 1.6).truncatingRemainder(dividingBy: 1)
        let sweep = Ease.smooth(line, 0.05, 0.12) * 2 - 1 - 2 * Ease.smooth(line, 0.8, 0.9)
        p.gazeX = 0.5 * sweep * typing
        p.gazeY = -0.3 * typing + 0.3 * glance
        p.headYaw = 0.08 * sweep * typing
        p.eyeOpen = 1 - 0.2 * typing + 0.2 * satisfied + 0.1 * glance
        p.beakOpen = 0.06 * satisfied

        // --- sprites ---
        var s: [ReactionSprite] = []
        // laptop low and small so the raised flippers read above its top edge
        s.append(ReactionSprite(kind: .laptopBack, anchor: .root, x: 0, y: 0.12, z: 1.05, size: 0.85, alpha: prop))
        // floating screen glow above the code stream
        let scr = Ease.bump(t, 0.4, 0.8, 3.1, 3.45)
        s.append(ReactionSprite(kind: .glow, anchor: .root, x: 0, y: 1.9, z: 0.95, size: 1.3 + 0.1 * sin(t * 5), alpha: 0.28 * scr,
                                tint: SIMD3(0.5, 0.85, 1)))
        // key flashes on every tap
        for side in 0..<2 {
            let ph0 = side == 0 ? ph : ph + .pi
            let cyc = floor(ph0 / (2 * .pi))
            let frac = (ph0 / (2 * .pi)) - cyc
            let age = (frac - 0.2) / 0.3
            if age > 0, age < 1, work > 0.3 {
                let id = Int(cyc) * 2 + side
                let x = (side == 0 ? 0.28 : -0.28) + 0.12 * Hash.signed(id)
                s.append(ReactionSprite(kind: .keyPress, anchor: .root, x: x, y: 0.2 + 0.12 * Hash.unit(id + 50), z: 1.15,
                                        size: 0.22 * (1 + 0.4 * age), alpha: (1 - age) * work))
            }
        }
        // code particles stream up toward the screen
        for i in 0..<14 {
            let born = 0.3 + 0.17 * Double(i)
            let u = (t - born) / 1.0
            guard u > 0, u < 1 else { continue }
            let kind: SpriteKind = i % 3 == 0 ? .note : (i % 3 == 1 ? .sparkle : .thoughtDot)
            let x0 = (i % 2 == 0 ? 1.0 : -1.0) * (0.75 + 0.35 * Hash.unit(i + 10))
            let x = x0 * (1 - 0.6 * u) + 0.08 * sin(u * 6 + Double(i))
            s.append(ReactionSprite(kind: kind, anchor: .root, x: x, y: 0.6 + 1.1 * u, z: 0.95,
                                    size: (kind == .thoughtDot ? 0.1 : 0.2) * (1 - 0.3 * u), rotation: 0.4 * Hash.signed(i),
                                    alpha: min(1, u * 6) * (1 - u) * 0.9,
                                    tint: kind == .thoughtDot ? SIMD3(0.4, 0.9, 0.6) : SIMD3(1, 1, 1)))
        }
        // satisfied finish sparkles
        for j in 0..<2 {
            let fu = (t - 3.25 - 0.1 * Double(j)) / 0.45
            if fu > 0, fu < 1 {
                s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: 0.55 - 1.1 * Double(j), y: 0.65 + 0.1 * Double(j), z: 0.5,
                                        size: 0.4 * (0.5 + fu), rotation: fu * 1.5, alpha: sin(fu * .pi)))
            }
        }
        p.sprites = s.filter { $0.alpha > 0.002 }
        return p
    }
}
