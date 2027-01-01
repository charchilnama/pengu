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
    /// The preview spacing is tight (the pair already almost touch at rest), so travel is scaled down.
    static let reach = 0.4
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

// MARK: - 1. cheek kiss (plan D1)

/// Him sneaks a kiss on her cheek: shy glance, pull-back, snap in, hit-stop, she freezes, blushes, melts behind a flipper,
/// peeks out. Ending: both look down shyly.
enum DuduCheekKiss: CosyDuo {
    static let base = "dudu-cheek-kiss"
    static let title = "Dudu: cheek kiss"
    static let content = 2.72
    static let duration = content + 0.08
    static let hits = [(at: 0.70, stop: 0.08)]
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        let k = DKA.k, R = BeatKit.ramp
        var s: [ReactionSprite] = []
        if him {
            let ant = BeatKit.anticipate(u, at: 0.70, pull: 0.22, snap: 0.08)
            let pull = max(0, -ant)
            let K = max(0, ant) * (1 - R(u, 1.5, 1.85))          // kiss amount
            let turn = R(u, 0.0, 0.3)
            p.rootYaw = 0.55 * turn
            p.headYaw = 0.2 * turn + 0.25 * K
            p.gazeX = 0.5 * turn
            p.rootX = 0.30 * K - 0.05 * pull
            p.rootRoll = -0.18 * K + 0.06 * pull
            p.headRoll = -0.25 * K + 0.1 * pull
            p.bodyLean = 0.1 * K - 0.08 * pull
            p.squash = -0.09 * pull + 0.1 * BeatKit.hit(u, at: 0.70, stop: 0, decay: 0.15) - 0.03 * K
            // shy bounce before, proud wiggle after, one hop, shy look down
            p.rootY = 0.04 * abs(sin(2 * .pi * 2.5 * t)) * BeatKit.hold(u, 0.05, 0.3) + 0.11 * BeatKit.pulse(u, at: 2.05, width: 0.38)
            let wig = BeatKit.hold(u, 1.55, 2.0, ramp: 0.15)
            p.rootRoll += 0.07 * wig * sin(2 * .pi * 2.4 * (u - 1.55))
            p.squash += 0.03 * wig * sin(2 * .pi * 4.8 * (u - 1.55))
            p.flipperRaiseL = 0.35 * wig * (0.6 + 0.4 * sin(2 * .pi * 2.4 * u))
            p.flipperRaiseR = 0.35 * wig * (0.6 - 0.4 * sin(2 * .pi * 2.4 * u))
            p.happyEyes = R(u, 0.70, 0.76) * (1 - R(u, 2.3, 2.45))
            p.beakOpen = 0.04 * K
            p.blush = 0.5 * R(u, 0.9, 1.3)
            let shy = R(u, 2.25, 2.55)
            p.headPitch = 0.22 * shy
            p.gazeY = -0.4 * shy
            p.rootYaw += -0.25 * shy
            if let m = DKA.pop(.heartSmall, t: u, s0: 0.70, s1: 1.55, x: 0.15, y: 1.25, size: 0.3, rot: 0.2) { s.append(m) }
            p.inFront = u > 0.5 && u < 1.3
        } else {
            let r = u - BeatKit.reactionDelay
            // unaware, then she turns toward him at the last second
            let notice = R(u, 0.42, 0.68)
            p.gazeX = -0.5 * (1 - R(u, 0.3, 0.45)) + 0.4 * notice
            p.headYaw = 0.3 * notice
            p.rootYaw = 0.6 * notice
            // freeze: pushed away a little, wide eyes, browLift, blush floods
            let fr = R(r, 0.70, 0.80)
            p.rootX = -0.05 * fr * (1 - R(u, 2.4, 2.7))
            p.headRoll = 0.16 * fr + 0.05 * BeatKit.settle(r, at: 0.8, hz: 3, damp: 7)
            p.headYaw += -0.35 * fr * (1 - R(u, 1.3, 1.6))
            p.browLift = 0.6 * fr * (1 - R(u, 1.3, 1.7))
            p.eyeOpen = 1 + 0.18 * fr * (1 - R(u, 1.3, 1.6))
            p.blush = R(r, 0.78, 1.0)
            p.squash = 0.12 * fr * (1 - R(u, 1.2, 1.4))
            p.flipperRaiseL = 0.45 * fr; p.flipperRaiseR = 0.45 * fr
            // melt: covers her face with the near flipper, shoulders shrug, eyes squeezed
            let m = R(u, 1.3, 1.65) * (1 - R(u, 2.1, 2.3))
            p.squeeze = 0.6 * m
            p.squash += -0.1 * m
            p.flipperRaiseL = 0.45 * fr * (1 - m) + 1.45 * m
            p.flipperSwingL = -0.9 * m
            p.flipperRaiseR = 0.45 * fr * (1 - m) + 1.3 * m
            p.flipperSwingR = -0.8 * m
            p.headPitch = 0.2 * m
            p.rootRoll += 0.05 * m * sin(2 * .pi * 2.2 * (u - 1.3))
            // peek: flipper drops a bit, one wide eye over it, looks at him
            let pk = R(u, 2.1, 2.3)
            p.flipperRaiseL += -0.35 * pk; p.flipperSwingL += 0.25 * pk
            p.eyeOpen *= 1 - 0.1 * pk
            p.gazeX += 0.5 * pk
            p.headRoll += -0.2 * pk
            p.rootYaw += 0.15 * pk
            // ending: look down shyly
            let dn = R(u, 2.35, 2.65)
            p.headPitch += 0.25 * dn; p.gazeY = -0.4 * dn; p.gazeX -= 0.5 * pk * dn
            p.lidDroop = 0.4 * dn
            p.inFront = u > 1.3 && u < 2.4 ? true : nil
        }
        p.sprites = s
        return p.weighted(R(t, 0, 0.08) * (1 - R(t, duration - 0.3, duration)))
    }
}

// MARK: - 2. head bonk + hug (plan D2)

/// Both step back, glare, charge and bonk heads (hit-stop, star, bumps), recoil dazed, he tears up and she giggles, then a tight hug.
enum DuduHeadBonk: CosyDuo {
    static let base = "dudu-head-bonk-hug"
    static let title = "Dudu: head bonk hug"
    static let content = 3.32
    static let duration = content + 0.08
    static let hits = [(at: 0.90, stop: 0.08)]
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        let k = DKA.k, R = BeatKit.ramp
        var s: [ReactionSprite] = []
        let hitT = 0.90
        let late = him ? 0.0 : 0.03                       // she starts a touch after him
        // position: step back, pull back, charge, recoil
        p.rootX = k(u, [(0, 0), (0.35, -0.25), (0.55 + late, -0.25), (0.72 + late, -0.36), (hitT, 0.1), (1.05, -0.08), (1.25, -0.14), (1.6, -0.06)])
        p.rootX += 0.04 * BeatKit.wobble(u, at: 1.05, hz: 3, damp: 6)
        let face = R(u, 0.05, 0.4)                          // facing each other, three-quarter view
        p.rootYaw = 0.75 * face * (1 - R(u, 1.5, 2.0)) + 0.5 * R(u, 1.9, 2.3)
        p.gazeX = 0.5 * face
        // charge: forward lean + flippers swept back
        let run = BeatKit.hold(u, 0.70 + late, hitT - 0.02, ramp: 0.05)
        p.bodyLean = -0.12 * BeatKit.hold(u, 0.5, 0.72, ramp: 0.1) + 0.22 * run
        p.flipperRaiseL = 0.7 * run; p.flipperRaiseR = 0.7 * run
        p.flipperSwingL = 0.8 * run; p.flipperSwingR = 0.8 * run          // positive = swept back
        p.squash = -0.1 * BeatKit.hold(u, 0.5, 0.72, ramp: 0.1) + 0.08 * run
        p.rootY = 0.06 * abs(sin(2 * .pi * 5 * t)) * run
        // determined brows then the hit
        let det = R(u, 0.1, 0.4) * (1 - R(u, hitT, hitT + 0.1))
        p.browL = 0.85 * det; p.browR = 0.85 * det
        let impact = BeatKit.hit(u, at: hitT, stop: 0, decay: 0.3)
        p.squash += -0.14 * impact
        p.headRoll = -0.3 * impact + 0.1 * BeatKit.wobble(u, at: 1.1, hz: 3, damp: 5)
        p.headPitch = 0.22 * impact - 0.1 * BeatKit.hold(u, 0.5, 0.72, ramp: 0.1)
        p.rootRoll = -0.1 * impact + (him ? 1 : -1) * 0.04 * BeatKit.wobble(u, at: 1.05, hz: 2.5, damp: 4)
        p.squeeze = R(u, hitT, hitT + 0.02) * (1 - R(u, 1.45, 1.6))
        // daze, then tears (him) / giggles (her)
        let af = R(u, 1.45, 1.7) * (1 - R(u, 2.2, 2.4))
        if him {
            p.tear = 0.55 * af; p.browL = -0.6 * af; p.browR = -0.6 * af
            p.headPitch += 0.12 * af
            p.eyeOpen = 1 + 0.05 * af
        } else {
            let g = BeatKit.hold(u, 1.5, 2.2, ramp: 0.15)
            p.happyEyes = g
            p.beakOpen = 0.1 * g * (0.5 + 0.5 * sin(2 * .pi * 5 * t))
            p.squash += 0.06 * g * sin(2 * .pi * 5 * t)
            p.rootY += 0.03 * g * abs(sin(2 * .pi * 2.5 * t))
            p.headPitch += -0.12 * g
        }
        // hug: arms wrap, sway once, hold, eyes closed
        let hg = R(u, 2.05, 2.55)
        p = p.adding(ContactKit.hugWrap(hg))
        p.rootX += -0.2 * hg
        let sway = R(u, 2.6, 2.8) * sin(2 * .pi * 0.9 * (u - 2.6))
        p.rootRoll += 0.05 * sway
        p.squash += 0.012 * hg * sin(2 * .pi * 1.8 * u)
        p.lineEyes = max(p.lineEyes, 0.55 * R(u, 2.4, 2.65))
        p.rootYaw = max(0, p.rootYaw)
        // props: one hit star (his window), dust + speed lines behind each runner, a bump on each head that fades in the hug
        if him, u >= hitT, u < hitT + 0.5 {
            let a = (u - hitT) / 0.5
            s.append(CosyKit.spr(.hitStar, .head, x: 0.75, y: 0.5, z: 1.0, size: 0.58 - 0.12 * a, alpha: 1 - R(a, 0.6, 1), rot: 0.15))
        }
        let dust = BeatKit.hold(u, 0.72 + late, hitT + 0.1, ramp: 0.05)
        if dust > 0.01 {
            let ph = (u - 0.72) * 5
            s.append(CosyKit.spr(.speedLines, .head, x: -0.6, y: -0.5, z: 0.5, size: 0.45, alpha: 0.8 * dust, front: false))
            s.append(CosyKit.spr(.dustPuff, .root, x: -0.1 - 0.08 * ph.truncatingRemainder(dividingBy: 1), y: 0.12, z: 0.9, size: 0.32, alpha: 0.7 * dust))
        }
        let bump = R(u, 1.0, 1.2) * (1 - 0.7 * R(u, 2.3, 3.0))
        if bump > 0.01 { s.append(CosyKit.spr(.bumpLump, .head, x: 0.42, y: 0.52, z: 0.9, size: 0.3 * bump, alpha: bump)) }
        if him { p.inFront = (u > 0.85 && u < 1.45) || u > 2.1 }
        p.sprites = s
        return p.weighted(R(t, 0, 0.08) * (1 - R(t, duration - 0.3, duration)))
    }
}
