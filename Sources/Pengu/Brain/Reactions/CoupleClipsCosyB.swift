import Foundation
import simd

// Clips W9-W16 (see CoupleClipsCosy.swift for the shared kit and the clip contract).

enum CoupleClipsCosyB {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(CosyStargaze.self) + CosyKit.duo(CosyLullaby.self) + CosyKit.duo(CosyPicnic.self)
        + CosyKit.duo(CosySnowman.self) + CosyKit.duo(CosyFishShare.self) + CosyKit.pair(CosyFireflies.self)
        + CosyKit.pair(CosyHandWalk.self) + CosyKit.duo(CosyWarmHug.self)
}

// MARK: - W9 stargazing

/// They lean back and look up together; he draws a heart constellation with his flipper; she smiles.
enum CosyStargaze: CosyDuo {
    static let base = "cosy-stars"
    static let title = "Cosy: stargazing"
    static let duration = 11.0
    private static let heartStars: [(Double, Double)] = [(0, -0.45), (-0.42, -0.1), (-0.45, 0.25), (-0.2, 0.45), (0, 0.22), (0.2, 0.45), (0.45, 0.25), (0.42, -0.1)]
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.8)
        let back = Ease.smooth(t, 0.4, 1.4) * (1 - Ease.smooth(t, 9.8, 10.8))
        p.bodyLean = -0.1 * back
        p.headPitch = -0.28 * back
        p.rootY = -0.02 * back
        CosyKit.lean(&p, back, roll: 0.05, shift: 0.07)
        p.eyeOpen = 1 + 0.1 * back
        p.flipperRaiseL = 0.12 * back; p.flipperRaiseR = 0.12 * back
        var s: [ReactionSprite] = []
        // scattered twinkling stars (both draw the same sky)
        for i in 0..<9 {
            let x = CosyKit.mid + 1.5 * Hash.signed(i * 3 + 400)
            let y = 3.1 + 0.8 * Hash.unit(i * 3 + 401)
            let tw = 0.5 + 0.5 * Ease.wave(t, hz: 0.5 + 0.3 * Hash.unit(i), phase: Double(i))
            s.append(CosyKit.spr(.star, x: x, y: y, z: -0.2, size: 0.14 + 0.1 * Hash.unit(i * 3 + 402), alpha: 0.8 * back * tw, front: false))
        }
        if him {
            let point = Ease.bump(t, 2.0, 2.6, 7.4, 8.2)
            p.flipperRaiseR = 1.4 * point
            p.flipperSwingR = 0.25 * point * Ease.wave(t, hz: 0.6)
            p.headYaw += 0.1 * Ease.bump(t, 8.0, 8.6, 9.6, 10.2)
            p.gazeX += 0.6 * Ease.bump(t, 8.0, 8.6, 9.6, 10.2)
            p.happyEyes = Ease.bump(t, 8.2, 8.8, 9.8, 10.6)
            for (i, st) in heartStars.enumerated() {
                let u = Ease.smooth(t, 2.8 + 0.5 * Double(i), 3.2 + 0.5 * Double(i)) * (1 - Ease.smooth(t, 9.4, 10.4))
                guard u > 0.01 else { continue }
                s.append(CosyKit.spr(.star, x: CosyKit.mid + st.0 * 1.3, y: 3.9 + st.1 * 0.9, z: -0.1, size: 0.26 * u, alpha: u, rot: Double(i), tint: SIMD3(1, 0.85, 0.95)))
            }
        } else {
            p.headYaw += 0.05 * Ease.wave(t, hz: 0.3)
            let see = Ease.bump(t, 6.0, 7.0, 9.4, 10.2)
            p.happyEyes = Ease.bump(t, 6.4, 7.2, 9.8, 10.6)
            p.headRoll += -0.1 * see
            p.flipperRaiseL += 0.3 * see
            CosyKit.rise(&s, .heart, t: t, t0: 7.5, t1: 9.5, n: 4, life: 1.3, x: CosyKit.mid, spread: 0.3, y0: 2.3, dy: 0.8, size: 0.26, seed: 420)
            CosyKit.rise(&s, .sparkle, t: t, t0: 7.0, t1: 9.0, n: 4, life: 1.0, anchor: .head, x: 0.2, spread: 0.5, y0: 0.5, dy: 0.5, size: 0.16, seed: 427)
        }
        _ = a
        p.sprites = s
        return p
    }
}

// MARK: - W10 lullaby

/// He hums her to sleep. She acts tough, fights it (head nods and snaps up), then dozes off leaning on him.
enum CosyLullaby: CosyDuo {
    static let base = "cosy-lullaby"
    static let title = "Cosy: lullaby"
    static let duration = 13.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.8)
        var s: [ReactionSprite] = []
        if him {
            let sing = Ease.bump(t, 0.8, 1.4, 10.4, 11.6)
            let sw = Ease.wave(t, hz: 0.35)
            CosyKit.toward(&p, a * 0.6, yaw: 0.3)
            p.rootRoll += 0.05 * sing * sw
            p.headRoll += -0.14 * sing + 0.07 * sing * sw
            p.happyEyes = Ease.bump(t, 1.2, 1.8, 11.0, 12.2)
            p.beakOpen = 0.06 * sing * max(0, Ease.wave(t, hz: 0.9))
            p.flipperRaiseL = 0.25 * sing
            p.flipperSwingL = 0.3 * sing * sw
            CosyKit.lean(&p, Ease.smooth(t, 8.0, 9.0) * a, roll: 0.04, shift: 0.06)
            CosyKit.rise(&s, .note, t: t, t0: 1.0, t1: 11.0, n: 10, life: 2.0, anchor: .head, x: 0.4, spread: 0.3, y0: 0.4, dy: 1.0, size: 0.3, seed: 500, gain: sing)
        } else {
            // 0-2 tough ("hmph", arms crossed), then sleepy nods that jerk awake, then asleep
            let tough = Ease.bump(t, 0.5, 1.0, 2.4, 3.2)
            CosyKit.toward(&p, tough * 0.6, yaw: 0.2)
            p.flipperRaiseL = -0.6 * tough; p.flipperRaiseR = -0.6 * tough
            p.flipperSwingL = 0.6 * tough; p.flipperSwingR = 0.6 * tough
            p.eyeOpen = 1 - 0.2 * tough
            p.headPitch = -0.08 * tough
            let drowsy = Ease.smooth(t, 2.4, 7.5)
            let nod = max(0, Ease.wave(t, hz: 0.28 + 0.1 * drowsy, phase: 0.5))
            let snap = Ease.bump(t, 4.9, 5.0, 5.2, 5.5) + Ease.bump(t, 7.2, 7.3, 7.5, 7.8)
            p.headPitch += (0.25 * nod * drowsy) * (1 - min(1, snap))
            p.eyeOpen = min(p.eyeOpen, 1 - 0.8 * drowsy * (1 - min(1, snap)))
            p.eyeOpen += 0.15 * min(1, snap)
            let asleep = Ease.smooth(t, 8.0, 9.4) * (1 - Ease.smooth(t, 12.0, 12.8))
            p.eyeOpen = p.eyeOpen * (1 - asleep) + 0.03 * asleep
            p.headRoll += -0.3 * asleep
            p.rootRoll += -0.08 * asleep
            p.rootX += 0.12 * asleep
            p.headPitch += 0.1 * asleep
            p.squash += -0.02 * asleep + 0.015 * asleep * Ease.wave(t, hz: 0.3)
            if asleep > 0.01 {
                CosyKit.rise(&s, .zzz, t: t, t0: 9.2, t1: 12.0, n: 4, life: 2.2, anchor: .head, x: 0.4, spread: 0.1, y0: 0.5, dy: 1.0, size: 0.34, seed: 520, gain: asleep)
            }
            let hint = Ease.bump(t, 3.0, 3.4, 4.0, 4.6)
            if hint > 0.01 { s.append(CosyKit.spr(.ellipsis, .head, x: 0.5, y: 0.6, z: 0.6, size: 0.3, alpha: hint)) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - W11 picnic

/// A picnic blanket, a basket, a fish sandwich and a flower in a cup: he serves, she nibbles, they munch side by side.
enum CosyPicnic: CosyDuo {
    static let base = "cosy-picnic"
    static let title = "Cosy: picnic"
    static let duration = 11.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        let offer = Ease.bump(t, 1.6, 2.2, 3.0, 3.6)
        let munch = Ease.bump(t, 3.6, 4.2, 9.2, 10.0)
        let chew = max(0, Ease.wave(t, hz: 2.2))
        var s: [ReactionSprite] = []
        CosyKit.toward(&p, a * 0.5, yaw: 0.25)
        CosyKit.lean(&p, Ease.smooth(t, 6.0, 7.0) * a, roll: 0.04, shift: 0.06)
        p.happyEyes = Ease.bump(t, 4.4, 5.0, 9.4, 10.2)
        p.beakOpen = 0.07 * munch * chew
        p.squash = 0.02 * munch * chew
        p.headPitch = 0.08 * munch * chew
        if him {
            p.flipperRaiseL = 0.4 * offer; p.flipperSwingL = 0.5 * offer
            p.bodyLean = 0.05 * offer
            let fx = 0.4 + (1.0 - 0.4) * Ease.smooth(t, 1.6, 2.4)
            let fs = Ease.smooth(t, 1.0, 1.4) * (1 - Ease.smooth(t, 3.6, 4.0))
            s.append(CosyKit.spr(.fish, x: fx, y: 1.0, z: 1.2, size: 0.5 * fs, alpha: fs, rot: 0.3))
            // props shared on the ground between them
            let pr = Ease.smooth(t, 0.2, 0.8) * (1 - Ease.smooth(t, 10.3, 10.9))
            s.append(CosyKit.spr(.blanket, x: CosyKit.mid, y: 0.35, z: 0.6, size: 1.3 * pr, alpha: pr, front: false))
            s.append(CosyKit.spr(.picnicBasket, x: CosyKit.mid - 0.15, y: 0.55, z: 1.0, size: 0.7 * pr, alpha: pr))
            s.append(CosyKit.spr(.flower, x: CosyKit.mid + 0.35, y: 0.5, z: 1.0, size: 0.4 * pr, alpha: pr))
            CosyKit.rise(&s, .heart, t: t, t0: 6.0, t1: 9.0, n: 3, life: 1.3, x: CosyKit.mid, spread: 0.2, y0: 2.1, dy: 0.8, size: 0.24, seed: 600)
        } else {
            let judge = Ease.bump(t, 2.4, 2.8, 3.8, 4.2)
            p.headPitch += 0.1 * judge
            p.eyeOpen = 1 - 0.15 * judge
            p.rootX += 0.04 * offer
            p.flipperRaiseL += 0.5 * Ease.bump(t, 5.0, 5.4, 5.8, 6.2)
            p.squash += 0.04 * CosyKit.pulse(t, 4.6)   // approving "mm"
            let fs = Ease.bump(t, 3.0, 3.4, 9.4, 10.2)
            s.append(CosyKit.spr(.fish, x: 0.35, y: 1.0, z: 1.2, size: 0.45 * fs, alpha: fs, rot: -0.3))
        }
        p.sprites = s
        return p
    }
}

// MARK: - W12 snowman

/// They build a snowman together; he gives it her bow, she gives it his tie; both step back and admire it.
enum CosySnowman: CosyDuo {
    static let base = "cosy-snowman"
    static let title = "Cosy: building a snowman"
    static let duration = 11.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        let work = Ease.bump(t, 0.5, 1.0, 5.6, 6.2)
        let pat = max(0, Ease.wave(t, hz: him ? 1.6 : 1.3, phase: him ? 0 : 1))
        let accessory = Ease.bump(t, him ? 6.4 : 7.4, him ? 6.9 : 7.9, him ? 7.2 : 8.2, him ? 7.7 : 8.7)
        let admire = Ease.bump(t, 8.8, 9.4, 10.2, 10.9)
        CosyKit.toward(&p, a * 0.6, yaw: 0.35)
        p.headPitch = 0.18 * work + 0.05 * accessory
        p.bodyLean = 0.08 * work + 0.06 * accessory
        p.flipperRaiseL = 0.5 * work * (0.6 + 0.4 * pat) + 0.8 * accessory
        p.flipperSwingL = 0.5 * work + 0.4 * accessory
        p.flipperRaiseR = 0.2 * work
        p.rootX = 0.1 * work * Ease.wave(t, hz: 0.8, phase: him ? 0 : 2) + 0.12 * accessory
        p.squash = -0.03 * work * pat
        p.happyEyes = admire
        CosyKit.lean(&p, admire, roll: 0.05, shift: 0.07)
        p.flipperRaiseL += 0.3 * admire; p.flipperRaiseR += 0.3 * admire
        var s: [ReactionSprite] = []
        if him {
            // the snowman grows in stages
            let g = 0.35 * Ease.smooth(t, 0.8, 2.2) + 0.35 * Ease.smooth(t, 2.4, 3.8) + 0.3 * Ease.smooth(t, 4.0, 5.2)
            let pop = 1 + 0.12 * (CosyKit.pulse(t, 2.2) + CosyKit.pulse(t, 3.8) + CosyKit.pulse(t, 5.2))
            let sm = Ease.smooth(t, 0.8, 1.4) * (1 - Ease.smooth(t, 10.4, 11.0))
            s.append(CosyKit.spr(.snowman, x: CosyKit.mid, y: 0.1 + 0.65 * g, z: 0.6, size: 1.5 * g * pop * sm, alpha: sm))
            let bow = Ease.smooth(t, 6.9, 7.3) * sm
            if bow > 0.01 { s.append(CosyKit.spr(.heart, x: CosyKit.mid - 0.2, y: 0.1 + 0.65 + 0.6, z: 1.0, size: 0.18 * bow, alpha: bow, tint: SIMD3(1, 0.5, 0.75))) }
            let tie = Ease.smooth(t, 7.9, 8.3) * sm
            if tie > 0.01 { s.append(CosyKit.spr(.sparkle, x: CosyKit.mid, y: 0.7, z: 1.0, size: 0.2 * tie, alpha: tie)) }
            CosyKit.fall(&s, .snowflake, t: t, n: 8, a: a, life: 2.6, x: CosyKit.mid, spread: 1.6, top: 3.4, size: 0.13, seed: 700)
            CosyKit.rise(&s, .heart, t: t, t0: 9.0, t1: 10.4, n: 3, life: 1.2, x: CosyKit.mid, spread: 0.3, y0: 2.4, dy: 0.7, size: 0.24, seed: 710)
        }
        p.sprites = s
        return p
    }
}

// MARK: - W13 sharing a fish

/// Each nibbles one end of the same fish and they meet in the middle, nose to nose; a bone is left.
enum CosyFishShare: CosyDuo {
    static let base = "cosy-fishshare"
    static let title = "Cosy: sharing a fish"
    static let duration = 9.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let eat = Ease.smooth(t, 1.2, 2.0) * (1 - Ease.smooth(t, 6.2, 6.8))
        let nibble = max(0, Ease.wave(t, hz: 2.0, phase: him ? 0 : 1.5))
        let meet = Ease.bump(t, 5.4, 6.2, 7.8, 8.6)
        CosyKit.toward(&p, a, yaw: 0.35)
        p.headPitch = 0.1 * eat
        p.beakOpen = 0.08 * eat * nibble + 0.1 * Ease.bump(t, 1.0, 1.4, 1.6, 2.0)
        p.squash = 0.02 * eat * nibble
        p.bodyLean = 0.04 * eat
        p.rootX = 0.2 * meet
        p.rootRoll = -0.06 * meet
        p.headRoll = -0.2 * meet
        p.eyeOpen = 1 + 0.12 * Ease.bump(t, 5.3, 5.6, 6.0, 6.4)
        p.happyEyes = Ease.bump(t, 6.4, 7.0, 8.0, 8.7)
        p.flipperRaiseL = 0.2 * eat; p.flipperRaiseR = 0.2 * eat
        var s: [ReactionSprite] = []
        if him {
            let fin = Ease.smooth(t, 0.6, 1.2) * (1 - Ease.smooth(t, 6.0, 6.5))
            let len = 1 - 0.85 * Ease.smooth(t, 1.4, 6.0)
            s.append(CosyKit.spr(.fish, x: CosyKit.mid, y: 1.3, z: 1.3, size: 1.2 * max(0.2, len) * fin, alpha: fin))
            let bone = Ease.smooth(t, 6.1, 6.5) * (1 - Ease.smooth(t, 8.2, 8.8))
            if bone > 0.01 { s.append(CosyKit.spr(.fishBone, x: CosyKit.mid, y: 1.0, z: 1.2, size: 0.4 * bone, alpha: bone, rot: -0.3 + 0.6 * Ease.smooth(t, 6.1, 8.0))) }
            let h = Ease.smooth(t, 5.8, 6.4) * (1 - Ease.smooth(t, 8.0, 8.8))
            s.append(CosyKit.spr(.heart, x: CosyKit.mid, y: 2.2 + 0.4 * Ease.smooth(t, 5.8, 8.4), z: 1.0, size: 0.4 * h, alpha: h))
        }
        p.sprites = s
        return p
    }
}

// MARK: - W14 fireflies

/// Fireflies drift around them; they watch quietly, eyes following a glowing dot; a soft glow.
enum CosyFireflies: PetReaction {
    static let name = "cosy-fireflies"
    static let title = "Cosy: fireflies"
    static let duration = 9.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.9)
        CosyKit.toward(&p, a * 0.4, yaw: 0.15)
        CosyKit.lean(&p, a, roll: 0.04, shift: 0.06)
        let sx = Ease.wave(t, hz: 0.16, phase: 0.5), sy = Ease.wave(t, hz: 0.11)
        p.gazeX += 0.5 * sx * a; p.gazeY += 0.3 * sy * a
        p.headYaw += 0.15 * sx * a
        p.headPitch += -0.1 * a + 0.05 * sy * a
        p.eyeOpen = 1 + 0.05 * a
        p.happyEyes = Ease.bump(t, 3.5, 4.5, 7.0, 8.6)
        var s: [ReactionSprite] = []
        let night = Ease.bump(t, 0.2, 1.4, 7.6, 8.9)
        s.append(CosyKit.spr(.glow, x: CosyKit.mid, y: 1.4, z: -0.5, size: 3.6, alpha: 0.18 * night, tint: SIMD3(0.5, 0.9, 0.5), front: false))
        for i in 0..<12 {
            let ph = Double(i) * 1.7
            let x = CosyKit.mid + 1.3 * Hash.signed(i * 4 + 800) + 0.35 * sin(t * (0.5 + 0.3 * Hash.unit(i)) + ph)
            let y = 0.7 + 2.2 * Hash.unit(i * 4 + 801) + 0.3 * sin(t * (0.7 + 0.2 * Hash.unit(i + 50)) + ph * 1.3)
            let blink = 0.5 + 0.5 * Ease.wave(t, hz: 0.35 + 0.25 * Hash.unit(i * 4 + 802), phase: ph)
            s.append(CosyKit.spr(.firefly, x: x, y: y, z: 0.5 + 0.8 * Hash.unit(i * 4 + 803), size: 0.2, alpha: night * blink))
        }
        p.sprites = s
        return p
    }
}

// MARK: - W15 hand-in-hand walk

/// Inner flippers join and swing gently; used before and after a walkTogether step (the walk itself is the director's).
enum CosyHandWalk: PetReaction {
    static let name = "cosy-handwalk"
    static let title = "Cosy: hold hands"
    static let duration = 3.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let reach = Ease.bump(t, 0.2, 0.9, 2.8, 3.3)
        let sw = Ease.wave(t, hz: 0.6)
        CosyKit.toward(&p, a * 0.5, yaw: 0.22)
        p.rootX = 0.05 * a
        p.flipperRaiseL = 0.4 * reach
        p.flipperSwingL = (0.8 + 0.25 * sw) * reach
        p.rootRoll = -0.02 * a + 0.015 * a * sw
        p.headRoll = -0.1 * a
        p.happyEyes = Ease.bump(t, 0.7, 1.2, 2.8, 3.2)
        var s: [ReactionSprite] = []
        let h = Ease.bump(t, 1.2, 1.7, 2.6, 3.2)
        s.append(CosyKit.spr(.heart, .head, x: 0.75, y: 0.9 + 0.2 * Ease.smooth(t, 1.2, 3.2), z: 0.5, size: 0.3 * h, alpha: h))
        p.sprites = s
        return p
    }
}

// MARK: - W16 warm-up hug

/// She shivers; he notices, steps up behind her and wraps her in a hug; she melts into it.
enum CosyWarmHug: CosyDuo {
    static let base = "cosy-warmhug"
    static let title = "Cosy: warm-up hug"
    static let duration = 8.5
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let shiver = Ease.bump(t, 0.3, 0.8, 3.0, 4.2)
        let hug = Ease.bump(t, 3.2, 4.2, 7.0, 8.2)
        var s: [ReactionSprite] = []
        if him {
            let notice = Ease.bump(t, 1.4, 1.7, 2.4, 3.0)
            p.eyeOpen = 1 + 0.15 * notice
            p.headYaw += 0.3 * notice
            p.gazeX += 0.6 * notice
            p.squash += 0.05 * notice
            CosyKit.toward(&p, Ease.smooth(t, 1.4, 2.0) * a, yaw: 0.4)
            p.rootX += 0.3 * hug
            p.bodyLean += 0.05 * hug
            p.rootRoll -= 0.08 * hug
            p.headRoll -= 0.2 * hug
            p.flipperRaiseL += -0.9 * hug; p.flipperRaiseR += -0.6 * hug
            p.flipperSwingL += 0.9 * hug; p.flipperSwingR += 0.7 * hug
            p.happyEyes = Ease.bump(t, 4.8, 5.4, 7.4, 8.2)
            if notice > 0.01 { s.append(CosyKit.spr(.exclamation, .head, x: 0.5, y: 0.7, z: 0.6, size: 0.35, alpha: notice)) }
        } else {
            p.rootX += 0.012 * shiver * Ease.wave(t, hz: 12)
            p.squash += -0.03 * shiver
            p.eyeOpen = 1 - 0.3 * shiver
            p.flipperRaiseL += -0.4 * shiver; p.flipperRaiseR += -0.4 * shiver
            p.flipperSwingL += 0.6 * shiver; p.flipperSwingR += 0.6 * shiver
            p.headPitch += 0.1 * shiver
            // melts into the hug
            p.rootX += 0.08 * hug
            p.rootRoll += 0.03 * hug
            p.headRoll += 0.12 * hug
            p.headYaw += 0.2 * hug
            p.happyEyes = Ease.bump(t, 4.4, 5.0, 7.4, 8.2)
            p.flipperRaiseL += 0.2 * hug; p.flipperRaiseR += 0.2 * hug
            p.squash += 0.03 * CosyKit.pulse(t, 4.6)
            if shiver > 0.01 { s.append(CosyKit.spr(.shiverLines, .head, x: 0, y: 0.1, z: 0.8, size: 0.7, alpha: shiver)) }
            CosyKit.rise(&s, .heart, t: t, t0: 5.0, t1: 7.2, n: 4, life: 1.3, x: CosyKit.mid, spread: 0.25, y0: 2.2, dy: 0.9, size: 0.26, seed: 900)
        }
        _ = a
        p.sprites = s
        return p
    }
}
