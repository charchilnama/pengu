import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch C. Clips are pure functions of time; see CoupleReactions.swift for the pattern.
/// Every scene is a CosyDuo (him / her, each with a Mirrored twin). All are written for the partner standing on the RIGHT.
enum CoupleClipsDuduC {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DuduHandHold.self) + CosyKit.duo(DuduHeartEyes.self)
        + CosyKit.duo(DuduNap.self) + CosyKit.duo(DuduBlanket.self)
}

/// Animation helpers: springy keyframe tracks give anticipation, overshoot and follow-through without hand tuning.
enum DKit {
    /// Damped spring step 0 -> 1 starting at t0 (overshoots, then settles).
    static func spring(_ t: Double, _ t0: Double, f: Double = 11, z: Double = 5.5) -> Double {
        let u = t - t0
        guard u > 0 else { return 0 }
        return 1 - exp(-z * u) * (cos(f * u) + (z / f) * sin(f * u))
    }
    /// Track starting at 0; each key (time, value) is a new target reached with a spring.
    static func sp(_ t: Double, _ keys: [(Double, Double)], f: Double = 11, z: Double = 5.5) -> Double {
        var prev = 0.0, v = 0.0
        for (kt, kv) in keys { v += (kv - prev) * spring(t, kt, f: f, z: z); prev = kv }
        return v
    }
    /// Smoothstep interpolation between keys (no overshoot); holds the first and last value.
    static func ki(_ t: Double, _ keys: [(Double, Double)]) -> Double {
        guard let f = keys.first, let l = keys.last else { return 0 }
        if t <= f.0 { return f.1 }
        if t >= l.0 { return l.1 }
        for i in 1..<keys.count where t <= keys[i].0 {
            let a = keys[i - 1], b = keys[i]
            return a.1 + (b.1 - a.1) * Ease.smooth(t, a.0, b.0)
        }
        return l.1
    }
    /// Parabolic hop 0...1...0 between t0 and t1.
    static func arc(_ t: Double, _ t0: Double, _ t1: Double) -> Double {
        guard t > t0, t < t1 else { return 0 }
        let u = (t - t0) / (t1 - t0); return 4 * u * (1 - u)
    }
    /// Heart pop: scale overshoots then eases away, rising. Returns the sprite or nil.
    static func pop(_ k: SpriteKind, t: Double, at t0: Double, life: Double = 1.3, anchor: SpriteAnchor = .head,
                    x: Double, y: Double, rise: Double = 0.7, size: Double, z: Double = 1.0, rot: Double = 0) -> ReactionSprite? {
        let u = (t - t0) / life
        guard u > 0, u < 1 else { return nil }
        let grow = min(1.0, 1 + 0.35 * sin(min(u / 0.18, 1) * .pi)) * min(1, u / 0.14)
        let fade = 1 - Ease.smooth(u, 0.6, 1)
        return CosyKit.spr(k, anchor, x: x + 0.05 * sin(u * 9), y: y + rise * Ease.smooth(u, 0, 1), z: z, size: size * grow, alpha: fade, rot: rot)
    }
    /// Pink blush patches on both cheeks (head anchor).
    static func blush(_ a: Double) -> [ReactionSprite] {
        guard a > 0.01 else { return [] }
        let tint = SIMD3<Double>(1, 0.35, 0.5)
        return [-1.0, 1.0].map { s in
            CosyKit.spr(.glow, .head, x: 0.3 * s, y: -0.08, z: 0.95, size: 0.34, alpha: 0.75 * a, tint: tint)
        }
    }
}

// MARK: - 1. hand-in-hand stroll

/// Side by side, inner flippers touching and swinging together; a glance, both blush and look away at once, a squeeze, hearts.
enum DuduHandHold: CosyDuo {
    static let base = "dudu-hand-hold-stroll"
    static let title = "Dudu: hand-hold stroll"
    static let duration = 5.2
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let amp = him ? 0.8 : 1.3                 // she bobs more, he plods
        let stride = 1.6                          // steps per second, shared so the held flippers swing together
        let ph = Double.pi * stride * t
        let walk = Ease.bump(t, 0.15, 0.7, 4.0, 4.7)
        let close = Ease.bump(t, 0.1, 0.8, 4.2, 4.9)
        p.rootX = 0.2 * close
        p.rootY = 0.06 * amp * abs(sin(ph)) * walk
        p.rootRoll = -0.05 * amp * sin(ph) * walk
        p.squash = 0.02 * amp * cos(2 * ph) * walk
        // held hands: inner flipper (L) out toward the partner and swinging with the stride, outer one swings opposite
        p.flipperRaiseL = 0.75 * close + 0.05 * sin(ph)
        p.flipperSwingL = 0.3 * sin(ph - 0.4) * walk
        p.flipperRaiseR = 0.12 * walk
        p.flipperSwingR = -0.45 * sin(ph) * walk
        // glance at each other, then both snap away blushing at the same moment
        let look = DKit.sp(t, [(1.35, 1), (2.45, 0.9), (2.55, -1), (3.9, 0)], f: 12, z: 6)
        p.headYaw = 0.5 * look
        p.gazeX = 0.8 * look
        p.headRoll = -0.1 * max(0, look) + 0.12 * min(0, look)
        p.headPitch = 0.12 * Ease.bump(t, 2.5, 2.8, 3.5, 3.9)
        let shy = Ease.bump(t, 2.5, 2.7, 3.7, 4.2)
        p.happyEyes = 0.7 * Ease.bump(t, 3.2, 3.4, 4.2, 4.6)
        p.eyeOpen = 1 + 0.1 * Ease.bump(t, 1.35, 1.5, 2.4, 2.5)
        // squeeze: small anticipation dip, then a joyful stretch and hop
        let sq = DKit.sp(t, [(3.2, -0.09), (3.45, 0.1), (3.9, 0)], f: 13, z: 7)
        p.squash += sq
        p.rootY += 0.14 * amp * DKit.arc(t, 3.45, 3.95)
        p.flipperSwingL += 0.35 * sq
        var s = DKit.blush(shy)
        for (i, c) in [2.6, 3.0, 3.5, 3.85].enumerated() {
            let sign = (i % 2 == 0) ? 1.0 : -1.0
            if let h = DKit.pop(.heart, t: t, at: c + (him ? 0 : 0.08), anchor: .root, x: 0.7 + 0.18 * sign, y: 2.3, rise: 0.8, size: him ? 0.3 : 0.34, rot: 0.2 * sign) { s.append(h) }
        }
        if him {   // sparkles at the moment the hands squeeze
            for (i, ox) in [-0.15, 0.1, 0.3].enumerated() {
                if let sp = DKit.pop(.sparkle, t: t, at: 3.45 + 0.07 * Double(i), life: 0.7, anchor: .root, x: CosyKit.mid + ox, y: 1.2, rise: 0.3, size: 0.26) { s.append(sp) }
            }
        }
        p.sprites = s
        return p
    }
}

// MARK: - 2. heart-eyes stare

/// They notice each other, turn slowly, gaze with heart eyes, he looks away blushing, she giggles, both peek back and hop.
enum DuduHeartEyes: CosyDuo {
    static let base = "dudu-heart-eyes-stare"
    static let title = "Dudu: heart-eyes stare"
    static let duration = 6.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        // notice: little startle stretch with anticipation dip
        let start = him ? 0.4 : 0.3
        p.squash = DKit.sp(t, [(start - 0.12, -0.06), (start, 0.14), (start + 0.35, 0)], f: 13, z: 7)
        p.rootY = 0.07 * DKit.arc(t, start, start + 0.38)
        p.eyeOpen = 1 + 0.15 * Ease.bump(t, start, start + 0.15, 3.0, 3.3)
        // slow turn toward each other, head leads the body
        let turn = DKit.ki(t, [(0.9, 0), (2.0, 1), (4.1, 1), (4.5, 0)])
        let headLead = DKit.ki(t, [(0.7, 0), (1.6, 1), (4.1, 1), (4.5, 0)])
        p.rootYaw = 0.4 * turn
        p.headYaw = 0.35 * headLead
        p.gazeX = 0.7 * headLead
        p.rootX = 0.2 * Ease.bump(t, 1.0, 2.0, 4.2, 4.8)
        // long gaze: heart eyes pulse, then he looks away (3.3), she giggles
        let gaze = Ease.bump(t, 2.0, 2.3, 3.25, 3.4)
        let gaze2 = Ease.bump(t, 4.35, 4.5, 5.2, 5.5)
        let away = DKit.sp(t, [(3.3, 1), (4.1, 0)], f: 12, z: 6)
        p.headYaw -= 0.8 * away * (him ? 1.0 : 0.0)
        p.headPitch += 0.25 * away * (him ? 1.0 : 0.0)
        p.gazeX -= 1.2 * away * (him ? 1 : 0)
        p.happyEyes = (him ? 0.8 : 0.9) * Ease.bump(t, 3.35, 3.5, 4.0, 4.2)
        if him {
            // fiddling flippers: tiny fast rubs in front of the belly
            let fid = Ease.bump(t, 3.4, 3.6, 4.0, 4.2)
            p.flipperSwingL = 0.55 * fid + 0.12 * fid * sin(2 * .pi * 5 * t)
            p.flipperSwingR = 0.55 * fid - 0.12 * fid * sin(2 * .pi * 5 * t)
            p.flipperRaiseL = -0.2 * fid; p.flipperRaiseR = -0.2 * fid
            p.rootRoll = -0.04 * fid * sin(2 * .pi * 2.2 * t)
        } else {
            let gig = Ease.bump(t, 3.35, 3.5, 4.1, 4.3)
            p.rootY += 0.07 * gig * abs(sin(2 * .pi * 3.2 * t))
            p.squash += 0.05 * gig * sin(2 * .pi * 6.4 * t)
            p.headRoll += 0.18 * gig * sin(2 * .pi * 3.2 * t)
            p.flipperRaiseL += 0.5 * gig * (0.6 + 0.4 * sin(2 * .pi * 3.2 * t))
            p.flipperRaiseR += 0.5 * gig * (0.6 + 0.4 * sin(2 * .pi * 3.2 * t))
            p.happyEyes = max(p.happyEyes, 0.85 * Ease.bump(t, 3.4, 3.5, 4.1, 4.3))
        }
        // peek back at the same moment, then the happy hop
        let peek = DKit.sp(t, [(4.35, 1), (4.5, 1)], f: 12, z: 6)
        p.headRoll += 0.12 * (him ? 1 : -1) * 0 + 0.0 * peek
        let hopT = 4.95
        let crouch = DKit.sp(t, [(4.7, -0.14), (hopT, 0.16), (hopT + 0.55, 0)], f: 12, z: 6.5)
        p.squash += crouch
        p.rootY += 0.4 * DKit.arc(t, hopT, hopT + 0.62)
        let up = Ease.bump(t, hopT, hopT + 0.2, hopT + 0.5, hopT + 0.8)
        p.flipperRaiseL += 1.0 * up; p.flipperRaiseR += 1.0 * up
        p.happyEyes = max(p.happyEyes, 0.9 * Ease.bump(t, hopT - 0.05, hopT + 0.1, 5.7, 5.95))
        p.beakOpen = 0.25 * Ease.bump(t, hopT, hopT + 0.15, hopT + 0.5, hopT + 0.7)
        var s: [ReactionSprite] = []
        // heart eyes
        let pulse = 1 + 0.18 * sin(2 * .pi * 2.4 * t)
        for (gA, tag) in [(gaze, 0), (gaze2 * 0, 1)] where gA > 0.01 {
            for sx in [-1.0, 1.0] {
                s.append(CosyKit.spr(.heart, .head, x: 0.2 * sx + 0.05 * Double(tag), y: 0.12, z: 1.0, size: 0.24 * pulse * gA, alpha: gA))
            }
        }
        // floating hearts drifting up during the gaze and the reunion
        CosyKit.rise(&s, .heart, t: t, t0: 2.2, t1: 3.2, n: 3, life: 1.5, anchor: .root, x: him ? 0.55 : 0.6, spread: 0.25, y0: 2.5, dy: 0.9, size: 0.26, seed: him ? 710 : 760)
        s.append(CosyKit.spr(.glow, .root, x: 0.7, y: 1.6, z: -0.3, size: 2.2, alpha: 0.28 * Ease.bump(t, 2.0, 2.6, 3.2, 3.5), tint: SIMD3(1, 0.6, 0.75), front: false))
        s += DKit.blush(Ease.bump(t, 3.4, 3.6, 4.4, 4.7))
        for (i, c) in [hopT + 0.02, hopT + 0.1, hopT + 0.18].enumerated() {
            let dx = [-0.3, 0.05, 0.35][i]
            if let h = DKit.pop(.heart, t: t, at: c, anchor: .root, x: 0.55 + dx, y: 2.4, rise: 0.8, size: 0.3, rot: 0.2 * dx / 0.3) { s.append(h) }
        }
        if let st = DKit.pop(.sparkle, t: t, at: hopT + 0.1, life: 0.8, anchor: .head, x: him ? -0.5 : 0.5, y: 0.4, rise: 0.2, size: 0.3) { s.append(st) }
        p.sprites = s
        return p
    }
}

// MARK: - 3. back-to-back nap

/// Leaning on each other, heads drooping, breathing in alternation; one slides, the other catches them.
enum DuduNap: CosyDuo {
    static let base = "dudu-back-to-back-nap"
    static let title = "Dudu: back-to-back nap"
    static let duration = 6.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let settle = Ease.bump(t, 0.2, 1.4, 4.9, 5.7)      // everything sleepy
        let breathe = sin(2 * .pi * 0.42 * t + (him ? 0 : .pi))
        // lean on each other: tops tip together
        p.rootRoll = -0.1 * settle
        p.rootX = 0.17 * settle
        p.headRoll = -0.22 * settle
        // heads droop slowly with a little nod
        let nod = 0.5 + 0.5 * sin(2 * .pi * 0.21 * t + (him ? 0.4 : 2.0))
        p.headPitch = (0.28 + 0.07 * nod) * settle
        p.eyeOpen = 1 - 1.0 * Ease.smooth(t, 0.4, 1.3) * (1 - Ease.smooth(t, 5.0, 5.7))
        p.squash = 0.03 * breathe * settle - 0.03 * settle
        p.flipperRaiseL = -0.15 * settle + 0.03 * breathe * settle
        p.flipperRaiseR = -0.15 * settle + 0.03 * breathe * settle
        p.happyEyes = 0.45 * Ease.bump(t, 4.3, 4.9, 5.1, 5.6)
        // the slide: he slumps down toward her, she gets pushed, wakes, catches him and props him back up
        let slide = him ? DKit.sp(t, [(2.3, 1), (3.3, 0)], f: 7, z: 4.5) : 0
        let slump = him ? Ease.bump(t, 2.2, 3.0, 3.1, 3.5) : 0
        if him {
            p.rootRoll -= 0.2 * slump + 0.05 * slide
            p.rootX += 0.2 * slump
            p.rootY -= 0.04 * slump
            p.bodyLean += 0.1 * slump
            p.headPitch += 0.18 * slump
            p.flipperRaiseL += 0.5 * slump; p.flipperRaiseR += 0.5 * slump
            p.eyeOpen = max(0, p.eyeOpen) + 0.0
        } else {
            let push = Ease.bump(t, 2.3, 2.9, 3.0, 3.4)
            let wake = Ease.bump(t, 2.7, 2.85, 3.3, 3.6)
            let catchA = DKit.sp(t, [(2.95, 1), (3.5, 0)], f: 11, z: 6)
            p.rootRoll += 0.08 * push - 0.07 * catchA
            p.rootX -= 0.1 * push
            p.eyeOpen += 0.75 * wake
            p.headRoll += 0.16 * wake
            p.headYaw += 0.4 * wake; p.gazeX += 0.6 * wake
            p.flipperRaiseL += 0.9 * catchA; p.flipperSwingL += 0.4 * catchA
            p.squash += 0.05 * Ease.bump(t, 2.7, 2.8, 2.9, 3.1)
            p.happyEyes = max(p.happyEyes, 0.5 * Ease.bump(t, 3.6, 3.9, 4.9, 5.5))
        }
        var s: [ReactionSprite] = []
        let asleep = Ease.bump(t, 1.2, 1.8, 2.2, 2.6) + Ease.bump(t, 3.8, 4.3, 5.2, 5.7)
        if him {
            CosyKit.rise(&s, .zzz, t: t, t0: 1.3, t1: 5.0, n: 4, life: 2.0, anchor: .head, x: -0.3, spread: 0.06, y0: 0.5, dy: 0.8, size: 0.3, seed: 810, gain: min(1, asleep))
        } else {
            CosyKit.rise(&s, .zzz, t: t, t0: 1.6, t1: 5.0, n: 4, life: 2.0, anchor: .head, x: 0.3, spread: 0.06, y0: 0.5, dy: 0.8, size: 0.26, seed: 860, gain: min(1, asleep))
            if let h = DKit.pop(.heart, t: t, at: 4.0, life: 1.8, anchor: .root, x: -CosyKit.mid * 0.0 - 0.6, y: 2.5, rise: 0.7, size: 0.34) { s.append(h) }
        }
        if him, let st = DKit.pop(.sparkle, t: t, at: 3.4, life: 0.7, anchor: .root, x: 0.7, y: 1.9, rise: 0.15, size: 0.22) { s.append(st) }
        p.sprites = s
        return p
    }
}

// MARK: - 4. blanket peek

/// One blanket, only the faces peek out: look left, right, at each other, giggle, duck under, pop up with a beak boop.
enum DuduBlanket: CosyDuo {
    static let base = "dudu-blanket-peek"
    static let title = "Dudu: blanket peek"
    static let duration = 6.4
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let snug = Ease.bump(t, 0.1, 0.7, 5.6, 6.2)
        p.rootX = 0.22 * snug
        p.flipperRaiseL = -0.4 * snug; p.flipperRaiseR = -0.4 * snug
        // look left, right, at each other (head snaps with overshoot)
        let look = DKit.sp(t, [(1.0, -1), (1.9, 1), (2.8, 1.05), (3.0, 0)], f: 12, z: 6.5)
        let lag = him ? 0.0 : 0.0
        p.headYaw = 0.45 * look
        p.gazeX = 0.9 * look
        p.headRoll = 0.1 * look
        // at each other: both lean in, then giggle-shake
        let giggle = Ease.bump(t, 3.0, 3.15, 3.7, 3.9)
        p.headRoll += 0.1 * giggle * sin(2 * .pi * 7 * t)
        p.rootRoll = 0.04 * giggle * sin(2 * .pi * 7 * t + (him ? 0 : 1.5)) * (him ? 0.8 : 1.3)
        p.squash += 0.04 * giggle * sin(2 * .pi * 14 * t)
        p.happyEyes = 0.85 * Ease.bump(t, 3.0, 3.2, 3.7, 3.9)
        // retreat under the blanket: fast duck, a held beat, then the bounce back
        let duck = DKit.sp(t, [(3.95, 1), (4.1, 1), (4.2, 1)], f: 12, z: 6)
        let hide = DKit.sp(t, [(3.9, -0.1), (4.05, 1), (4.7, 1), (4.85, -0.18), (5.2, 0)], f: 12, z: 6)
        p.squash += 0.6 * min(0, -hide) * 0 - 0.28 * max(0, min(1, hide)) + 0.2 * min(0, hide) * 0
        if hide < 0 { p.squash += -hide * 0.8 }
        // boop of beaks: both head toward the middle and bump, then wiggle
        let boop = DKit.sp(t, [(5.05, 1), (5.45, 0)], f: 15, z: 7)
        p.headYaw += 0.3 * boop; p.gazeX += 0.5 * boop
        p.rootX += 0.07 * boop
        p.headRoll -= 0.18 * boop
        p.happyEyes = max(p.happyEyes, 0.9 * Ease.bump(t, 5.05, 5.2, 5.8, 6.1))
        _ = (duck, lag)
        var s: [ReactionSprite] = []
        if him {
            // single shared blanket drawn once, in front of both bodies, lifts to cover the heads while they hide
            let bl = Ease.bump(t, 0.0, 0.6, 5.8, 6.3)
            let lift = Ease.smooth(t, 3.85, 4.05) * (1 - Ease.smooth(t, 4.75, 4.95)) * 0.5
            let wob = 0.02 * sin(2 * .pi * 7 * t) * Ease.bump(t, 3.0, 3.15, 3.7, 3.9)
            s.append(CosyKit.spr(.blanket, .root, x: 0.75, y: 0.95 + lift + wob, z: 1.2, size: 2.0 * bl, alpha: bl))
        }
        if him { for (i, c) in [5.1].enumerated() { _ = i; if let h = DKit.pop(.heart, t: t, at: c, anchor: .root, x: 0.7, y: 2.4, rise: 0.8, size: 0.4) { s.append(h) } } }
        else if let h = DKit.pop(.heart, t: t, at: 5.2, anchor: .root, x: 0.45, y: 2.4, rise: 0.7, size: 0.26, rot: -0.2) { s.append(h) }
        if let sp = DKit.pop(.sparkle, t: t, at: 5.1, life: 0.7, anchor: .root, x: 0.75, y: 2.1, rise: 0.2, size: 0.26) { s.append(sp) }
        p.sprites = s
        return p
    }
}
