import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch A. Clips are pure functions of time; see CoupleReactions.swift for the pattern.
/// Scenes: cheek kiss, head bonk + hug (here), big squeeze, sorry hug (CoupleClipsDuduA2.swift).
enum CoupleClipsDuduA {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DuduCheekKiss.self) + CosyKit.duo(DuduHeadBonk.self) + CoupleClipsDuduA2.all
}

/// Authoring helpers for the batch-A scenes.
enum DKA {
    /// Piecewise smooth curve through (time, value) keys; add keys past the target for overshoot and settle.
    static func k(_ t: Double, _ pts: [(Double, Double)]) -> Double {
        guard let f = pts.first, let l = pts.last else { return 0 }
        if t <= f.0 { return f.1 }
        if t >= l.0 { return l.1 }
        for i in 1..<pts.count where t < pts[i].0 {
            let a = pts[i - 1], b = pts[i]
            return a.1 + (b.1 - a.1) * Ease.smooth(t, a.0, b.0)
        }
        return l.1
    }
    /// Damped spring wobble that starts at t0 (zero at t0), `hz` cycles per second.
    static func ring(_ t: Double, _ t0: Double, hz: Double = 3, decay: Double = 4) -> Double {
        guard t > t0 else { return 0 }
        let u = t - t0
        return exp(-decay * u) * sin(2 * .pi * hz * u)
    }
    /// Fades in over `a`, out over `b`, in the window [s, e].
    static func win(_ t: Double, _ s: Double, _ e: Double, _ a: Double = 0.12, _ b: Double = 0.2) -> Double {
        Ease.smooth(t, s, s + a) * (1 - Ease.smooth(t, e - b, e))
    }
    static let pink = SIMD3<Double>(1, 0.55, 0.7)

    /// Radial burst of `n` sprites from (x, y) starting at t0.
    static func burst(_ s: inout [ReactionSprite], _ kind: SpriteKind, t: Double, t0: Double, n: Int, life: Double = 0.8,
                      anchor: SpriteAnchor = .head, x: Double, y: Double, reach: Double = 0.5, size: Double = 0.25,
                      z: Double = 0.9, seed: Int, tint: SIMD3<Double> = SIMD3(1, 1, 1)) {
        let u = (t - t0) / life
        guard u > 0, u < 1 else { return }
        let out = 1 - (1 - u) * (1 - u)
        for i in 0..<n {
            let a = 2 * .pi * (Double(i) + 0.4 * Hash.signed(seed + i)) / Double(n)
            let r = reach * (0.7 + 0.5 * Hash.unit(seed + i * 3))
            let sz = size * (0.7 + 0.5 * Hash.unit(seed + i * 7)) * (0.6 + 0.4 * Ease.smooth(u, 0, 0.15))
            s.append(CosyKit.spr(kind, anchor, x: x + r * out * cos(a), y: y + r * out * sin(a), z: z, size: sz,
                                 alpha: 1 - Ease.smooth(u, 0.55, 1), rot: 0.4 * Hash.signed(seed + i * 11), tint: tint))
        }
    }
    /// A sprite that pops in with an overshoot (scale 0 -> 1.25 -> 1) and fades out.
    static func pop(_ kind: SpriteKind, t: Double, s0: Double, s1: Double, anchor: SpriteAnchor = .head,
                    x: Double, y: Double, z: Double = 1.0, size: Double, rot: Double = 0,
                    tint: SIMD3<Double> = SIMD3(1, 1, 1)) -> ReactionSprite? {
        guard t > s0, t < s1 else { return nil }
        let u = (t - s0) / 0.25
        let sc = u >= 1 ? 1 : (u < 0.6 ? 1.25 * Ease.smooth(u, 0, 0.6) : 1.25 - 0.25 * Ease.smooth(u, 0.6, 1))
        return CosyKit.spr(kind, anchor, x: x, y: y, z: z, size: size * sc, alpha: 1 - Ease.smooth(t, s1 - 0.25, s1),
                           rot: rot, tint: tint)
    }
}

// MARK: - 1. cheek kiss

enum DuduCheekKiss: CosyDuo {
    static let base = "dudu-cheek-kiss"
    static let title = "Dudu: cheek kiss"
    static let duration = 4.6
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let k = DKA.k
        let face = k(t, [(0, 0), (0.4, 0.8), (3.8, 0.6), (4.6, 0)])
        CosyKit.toward(&p, face * 0.6, yaw: 0.35)
        var s: [ReactionSprite] = []
        if him {
            // 0.5-0.95 shy wind-up (lean back, crouch), 0.95-1.2 snap in, kiss held to 1.75, springy retreat
            p.rootX = k(t, [(0, 0), (0.5, 0), (0.95, -0.07), (1.2, 0.34), (1.3, 0.3), (1.75, 0.31), (2.05, -0.03), (2.3, 0.01), (2.6, 0)])
            p.bodyLean = k(t, [(0, 0), (0.5, 0), (0.95, -0.1), (1.2, 0.14), (1.75, 0.12), (2.1, -0.05), (2.4, 0)])
            p.rootRoll = k(t, [(0, 0), (0.95, 0.07), (1.2, -0.16), (1.75, -0.15), (2.1, 0.06), (2.5, 0)])
            p.headRoll = k(t, [(0, 0), (0.95, 0.15), (1.2, -0.3), (1.75, -0.3), (2.1, 0.1), (2.5, 0)])
            p.headYaw += k(t, [(0, 0), (1.2, 0.25), (1.75, 0.25), (2.1, 0)])
            p.squash = k(t, [(0, 0), (0.5, 0), (0.95, -0.1), (1.18, 0.12), (1.3, -0.05), (1.75, -0.03), (1.95, 0.05), (2.2, 0)])
            p.happyEyes = k(t, [(0, 0), (1.05, 0), (1.15, 1), (1.8, 1), (2.0, 0.2), (2.3, 0)])
            p.beakOpen = 0.04 * DKA.win(t, 1.15, 1.8)
            p.flipperRaiseL = k(t, [(0, 0), (0.95, 0.3), (1.2, 0.6), (1.75, 0.6), (2.1, 0)])
            p.flipperRaiseR = p.flipperRaiseL * 0.6
            // shy: head ducked, flipper over the face, wiggle
            let shy = k(t, [(2.0, 0), (2.4, 1), (4.0, 1), (4.5, 0)])
            let wig = DKA.ring(t, 2.3, hz: 2.2, decay: 0.5)
            p.headPitch += 0.28 * shy
            p.headRoll += (0.12 + 0.06 * Ease.wave(t, hz: 1.8)) * shy
            p.flipperRaiseL += 0.5 * shy
            p.flipperSwingL += 1.3 * shy
            p.eyeOpen = 1 - 0.55 * shy * (0.5 + 0.5 * Ease.wave(t, hz: 0.9, phase: 1))
            p.happyEyes = max(p.happyEyes, 0.6 * shy)
            p.rootRoll += 0.07 * wig * shy + 0.03 * shy * Ease.wave(t, hz: 1.8)
            p.squash += 0.025 * shy * Ease.wave(t, hz: 3.6)
            p.rootX += -0.04 * shy
            // smooch pop + tiny heart burst
            DKA.burst(&s, .heart, t: t, t0: 1.2, n: 5, anchor: .head, x: 0.55, y: 0.3, reach: 0.45, size: 0.22, seed: 11)
            if let m = DKA.pop(.sparkle, t: t, s0: 1.2, s1: 1.8, x: 0.6, y: 0.0, size: 0.3) { s.append(m) }
            CosyKit.rise(&s, .heart, t: t, t0: 2.6, t1: 3.8, n: 3, life: 1.1, anchor: .head, x: 0.0, spread: 0.25,
                         y0: 0.7, dy: 0.8, size: 0.2, seed: 21)
        } else {
            // she holds still until the smooch, freezes wide-eyed, melts, blushes, giggles
            p.rootX = k(t, [(0, 0), (1.0, 0), (1.14, -0.07), (1.3, -0.05), (2.2, -0.05), (2.55, 0.03), (2.8, 0)])
            p.rootRoll = k(t, [(0, 0), (1.0, 0), (1.14, 0.06), (2.2, 0.04), (2.6, -0.04), (2.9, 0)])
            p.squash = k(t, [(0, 0), (1.0, 0), (1.12, 0.16), (1.3, 0.1), (2.1, 0.1), (2.4, -0.12), (2.65, 0.06), (2.9, 0.0)])
            p.eyeOpen = k(t, [(0, 1), (1.0, 1), (1.1, 1.18), (2.15, 1.18), (2.4, 1)])
            p.headRoll += k(t, [(0, 0), (1.0, 0), (1.12, 0.12), (2.2, 0.12), (2.6, 0.32), (3.8, 0.32), (4.4, 0)])
            p.headYaw += k(t, [(1.0, 0), (1.14, -0.25), (2.2, -0.25), (2.6, 0)])
            p.headPitch += k(t, [(2.2, 0), (2.6, 0.12), (3.8, 0.12), (4.4, 0)])
            p.happyEyes = k(t, [(0, 0), (2.2, 0), (2.5, 1), (3.9, 1), (4.3, 0)])
            // frozen: flippers stiff and out; melting: both flippers rise to the cheeks and wiggle
            let stiff = k(t, [(1.0, 0), (1.12, 1), (2.15, 1), (2.4, 0)])
            let cheeks = k(t, [(2.2, 0), (2.6, 1), (4.0, 1), (4.5, 0)])
            p.flipperRaiseL = 0.7 * stiff + 0.9 * cheeks
            p.flipperRaiseR = 0.7 * stiff + 0.9 * cheeks
            p.flipperSwingL = 0.6 * cheeks + 0.15 * cheeks * Ease.wave(t, hz: 2.4)
            p.flipperSwingR = 0.6 * cheeks - 0.15 * cheeks * Ease.wave(t, hz: 2.4)
            let gig = DKA.win(t, 2.9, 4.0, 0.2, 0.3)
            p.squash += 0.05 * gig * Ease.wave(t, hz: 3.2)
            p.rootY = 0.04 * gig * abs(Ease.wave(t, hz: 1.6))
            p.rootRoll += 0.05 * gig * Ease.wave(t, hz: 1.6)
            // blush: hearts at the cheeks pulsing; big hearts rise
            let pulse = 1 + 0.15 * Ease.wave(t, hz: 2)
            let b = DKA.win(t, 2.35, 4.2, 0.3, 0.4)
            if b > 0.01 {
                s.append(CosyKit.spr(.heart, .head, x: 0.38, y: -0.15, z: 1.0, size: 0.2 * pulse * b, alpha: 0.9 * b, rot: 0.2, tint: DKA.pink))
                s.append(CosyKit.spr(.heart, .head, x: -0.38, y: -0.15, z: 1.0, size: 0.2 * pulse * b, alpha: 0.9 * b, rot: -0.2, tint: DKA.pink))
            }
            CosyKit.rise(&s, .heart, t: t, t0: 2.4, t1: 3.9, n: 6, life: 1.3, anchor: .head, x: 0.05, spread: 0.3,
                         y0: 0.55, dy: 1.0, size: 0.3, seed: 31)
            if let m = DKA.pop(.exclamation, t: t, s0: 1.1, s1: 1.9, x: -0.05, y: 0.75, size: 0.4) { s.append(m) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - 2. head bonk + rocking hug

enum DuduHeadBonk: CosyDuo {
    static let base = "dudu-head-bonk-hug"
    static let title = "Dudu: head bonk hug"
    static let duration = 5.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let k = DKA.k
        let bonk = 0.9
        var s: [ReactionSprite] = []
        // run-up: crouch (anticipation), charge, impact squash, rebound, dizzy wobble
        let startT = him ? 0.35 : 0.2
        p.rootX = k(t, [(0, 0), (startT, 0), (startT + 0.25, -0.1), (bonk, 0.3), (bonk + 0.12, 0.2), (bonk + 0.35, 0.02), (bonk + 0.6, 0.08), (1.9, 0.08), (2.2, 0)])
        p.rootY = (him ? 0.05 : 0.09) * abs(Ease.wave(t, hz: him ? 3 : 4)) * DKA.win(t, startT + 0.25, bonk - 0.05, 0.05, 0.05)
        p.bodyLean = k(t, [(0, 0), (startT, 0), (startT + 0.25, -0.12), (bonk - 0.1, 0.25), (bonk + 0.1, -0.1), (bonk + 0.5, 0.0)])
        p.rootRoll = k(t, [(0, 0), (bonk - 0.05, 0), (bonk + 0.05, -0.12), (bonk + 0.3, 0.08), (bonk + 0.6, 0)]) + 0.05 * DKA.ring(t, bonk + 0.2, hz: 2.5, decay: 2.5)
        p.squash = k(t, [(0, 0), (startT + 0.25, -0.1), (bonk - 0.12, 0.1), (bonk, -0.3), (bonk + 0.15, 0.12), (bonk + 0.35, -0.04), (bonk + 0.6, 0)])
        p.headPitch = k(t, [(0, 0), (bonk - 0.05, 0), (bonk + 0.05, -0.3), (bonk + 0.3, 0.1), (bonk + 0.7, 0)])
        p.headRoll = k(t, [(0, 0), (bonk, 0), (bonk + 0.1, -0.35), (bonk + 0.4, 0.15), (bonk + 0.8, 0.0)]) + 0.1 * DKA.ring(t, bonk + 0.4, hz: 2, decay: 1.2) * DKA.win(t, bonk, 2.0, 0.1, 0.3)
        // eyes squeezed shut on impact, dazed, then both burst out laughing
        let daze = DKA.win(t, bonk, 1.9, 0.05, 0.3)
        p.eyeOpen = 1 - 0.85 * k(t, [(bonk - 0.05, 0), (bonk, 1), (bonk + 0.3, 1), (bonk + 0.5, 0.2), (bonk + 0.7, 0)])
        p.gazeX = 0.5 * daze * Ease.wave(t, hz: 1.7)
        p.beakOpen = 0.08 * daze
        let toward = k(t, [(0, 0), (0.2, 1), (4.6, 1), (5, 0)])
        p.rootYaw += 0.35 * toward; p.headYaw += 0.2 * toward
        // flippers: wind-up back while running, flail on impact
        let run = DKA.win(t, startT + 0.2, bonk, 0.1, 0.05)
        p.flipperRaiseL = 0.6 * run; p.flipperRaiseR = 0.6 * run
        p.flipperSwingL = -0.7 * run + 0.5 * daze * Ease.wave(t, hz: 2.5)
        p.flipperSwingR = -0.7 * run - 0.5 * daze * Ease.wave(t, hz: 2.5)
        // laugh: wobble with the head thrown back, tight rocking hug
        let laugh = DKA.win(t, 1.9, 2.9, 0.15, 0.3)
        let lf = him ? 3.0 : 4.2
        p.squash += (him ? 0.06 : 0.09) * laugh * Ease.wave(t, hz: lf)
        p.headPitch += -0.18 * laugh
        p.beakOpen = max(p.beakOpen, 0.12 * laugh * (0.5 + 0.5 * Ease.wave(t, hz: lf)))
        p.happyEyes = max(laugh, k(t, [(2.6, 0), (2.9, 1), (4.4, 1), (4.8, 0)]))
        p.rootY += 0.05 * laugh * abs(Ease.wave(t, hz: lf / 2))
        let hug = k(t, [(2.5, 0), (3.0, 1), (4.35, 1), (4.8, 0)])
        let rock = Ease.wave(t, hz: 0.9)
        p.rootX += 0.22 * hug
        p.rootRoll += -0.1 * hug + 0.07 * hug * rock
        p.headRoll += -0.3 * hug
        p.bodyLean += 0.06 * hug
        p.squash += -0.03 * hug + 0.015 * hug * Ease.wave(t, hz: 1.8)
        p.flipperRaiseL += -0.9 * hug; p.flipperRaiseR += -0.6 * hug
        p.flipperSwingL += 0.9 * hug; p.flipperSwingR += 0.7 * hug
        // sprites: impact star burst, dizzy stars circling, laughing sparkles, rising hearts
        DKA.burst(&s, .star, t: t, t0: bonk, n: 6, life: 0.7, anchor: .head, x: 0.6, y: 0.5, reach: 0.55, size: 0.28, seed: 41)
        if let m = DKA.pop(.impact, t: t, s0: bonk, s1: bonk + 0.5, x: 0.6, y: 0.45, size: 0.55) { s.append(m) }
        let dz = DKA.win(t, bonk + 0.25, 1.9, 0.15, 0.3)
        if dz > 0.01 {
            for i in 0..<3 {
                let a = 2 * .pi * (Double(i) / 3 + t * 0.9)
                s.append(CosyKit.spr(.star, .head, x: 0.25 * cos(a), y: 0.7 + 0.08 * sin(a), z: 0.9, size: 0.2, alpha: dz, rot: a))
            }
        }
        DKA.burst(&s, .sparkle, t: t, t0: 2.0, n: 4, life: 0.9, anchor: .head, x: 0.0, y: 0.6, reach: 0.6, size: 0.2, seed: 51)
        CosyKit.rise(&s, .heart, t: t, t0: 3.0, t1: 4.4, n: him ? 5 : 7, life: 1.3, anchor: .head, x: 0.5, spread: 0.3,
                     y0: 0.4, dy: 1.1, size: 0.28, seed: him ? 61 : 71)
        p.sprites = s
        return p
    }
}
