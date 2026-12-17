import Foundation
import simd

// Clips for scenes C2-C9, A1-A10, S1, S3.
// Clip contract: see Pet/CoupleEpisode.swift. Each clip is a PetReaction written for the partner on the SCREEN RIGHT and
// must be listed here TOGETHER with its `Mirrored<...>` twin (`SK.pair`).
// Files: CoupleClipsStory (toolkit + C2-C5), CoupleClipsStoryHammer (C5-C6), CoupleClipsStorySlip (C7-C9),
// CoupleClipsStoryMishap (A1-A5), CoupleClipsStoryMore (A6-A10, S1, S3).
enum CoupleClipsStory {
    static let all: [any PetReaction.Type] =
        SK.pair(TeaseHim.self) + SK.pair(TeaseHer.self)
        + SK.pair(OfferFailHim.self) + SK.pair(OfferFailHer.self)
        + SK.pair(OfferHim.self) + SK.pair(OfferHer.self)
        + SK.pair(SitupsHim.self) + SK.pair(SitupsHer.self)
        + CoupleClipsStoryHammer.all + CoupleClipsStorySlip.all + CoupleClipsStoryMishap.all + CoupleClipsStoryMore.all
}

/// Shared helpers for the story clips (toolkit; internal so the CoupleClipsStory* files can use it).
enum SK {
    static func pair<R: PetReaction>(_ r: R.Type) -> [any PetReaction.Type] { [R.self, Mirrored<R>.self] }

    static func b(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { Ease.bump(t, a, b, c, d) }
    static func s(_ t: Double, _ a: Double, _ b: Double) -> Double { Ease.smooth(t, a, b) }
    /// Short peak at c (rises over w before, falls over w after).
    static func pulse(_ t: Double, _ c: Double, _ w: Double = 0.15) -> Double { Ease.smooth(t, c - w, c) * (1 - Ease.smooth(t, c, c + w)) }
    static func fract(_ x: Double) -> Double { x - floor(x) }
    static func wv(_ t: Double, _ hz: Double, _ ph: Double = 0) -> Double { Ease.wave(t, hz: hz, phase: ph) }

    static func sp(_ k: SpriteKind, _ a: SpriteAnchor = .head, x: Double = 0, y: Double = 0, z: Double = 0.9, size: Double = 0.4,
                   rot: Double = 0, alpha: Double = 1, tint: SIMD3<Double>? = nil, flip: Bool = false, front: Bool = true) -> ReactionSprite {
        var r = ReactionSprite(kind: k, anchor: a, x: x, y: y, z: z, size: size, rotation: rot, alpha: alpha)
        if let tint { r.tint = tint }
        r.flipX = flip; r.front = front
        return r
    }

    /// Loud pop text ("!" burst) that scales in and fades.
    static func pop(_ p: inout ReactionPose, _ t: Double, at a: Double, life: Double = 0.7, x: Double = 0.6, y: Double = 0.9, size: Double = 0.7, rot: Double = 0.15) {
        let u = (t - a) / life
        guard u > 0, u < 1 else { return }
        let sc = (1 + 0.25 * sin(u * .pi)) * Ease.smooth(u, 0, 0.15)
        p.sprites.append(sp(.popText, .head, x: x, y: y + 0.12 * u, z: 1.0, size: size * sc, rot: rot, alpha: 1 - Ease.smooth(u, 0.6, 1)))
    }

    /// A sprite that pops in at `a`, stays until `b`, and fades quickly.
    static func puffSprite(_ p: inout ReactionPose, _ t: Double, _ k: SpriteKind, _ anchor: SpriteAnchor, from a: Double, to b: Double,
                           x: Double, y: Double, size: Double, rot: Double = 0, z: Double = 1.0) {
        let k2 = b > a + 0.4 ? bump(t, a, a + 0.15, b - 0.2, b) : bump(t, a, a + 0.1, b - 0.1, b)
        guard k2 > 0.01 else { return }
        p.sprites.append(sp(k, anchor, x: x, y: y, z: z, size: size * (0.7 + 0.3 * k2), rot: rot, alpha: k2))
    }
    private static func bump(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { Ease.bump(t, a, b, c, d) }

    /// Cartoon bow (two hearts on their sides plus a knot) as three sprites, for the bow-theft scenes.
    static func bow(_ x: Double, _ y: Double, anchor: SpriteAnchor, size: Double, rot: Double = 0, alpha: Double = 1, z: Double = 0.9) -> [ReactionSprite] {
        let pink = SIMD3<Double>(1.0, 0.45, 0.7)
        let cr = cos(rot), sr = sin(rot)
        let off = size * 0.42
        func at(_ dx: Double, _ dy: Double) -> (Double, Double) { (x + dx * cr - dy * sr, y + dx * sr + dy * cr) }
        let l = at(-off, 0), r = at(off, 0)
        return [sp(.heart, anchor, x: l.0, y: l.1, z: z, size: size * 0.9, rot: rot + .pi / 2, alpha: alpha, tint: pink),
                sp(.heart, anchor, x: r.0, y: r.1, z: z, size: size * 0.9, rot: rot - .pi / 2, alpha: alpha, tint: pink),
                sp(.confettiCircle, anchor, x: x, y: y, z: z + 0.02, size: size * 0.35, rot: rot, alpha: alpha, tint: SIMD3(0.9, 0.3, 0.55))]
    }

    // ---- reusable moods (modify the pose in place)

    /// Hearty laugh: "^ ^" eyes, open beak, shaking belly.
    static func laugh(_ p: inout ReactionPose, _ t: Double, _ a: Double, _ b: Double, amp: Double = 1) {
        let k = Ease.bump(t, a, a + 0.2, b - 0.2, b)
        guard k > 0 else { return }
        let w = wv(t, 5.5)
        p.happyEyes = max(p.happyEyes, k)
        p.beakOpen += 0.14 * k * (0.5 + 0.5 * w)
        p.squash += 0.05 * amp * k * w
        p.rootY += 0.03 * amp * k * abs(w)
        p.headPitch -= 0.12 * k
        p.headRoll += 0.1 * k * wv(t, 2.7)
        p.flipperRaiseL += 0.15 * k * (0.5 + 0.5 * w); p.flipperRaiseR += 0.15 * k * (0.5 + 0.5 * w)
    }

    /// Puffed up and cross: narrowed eyes, puffed cheeks, steam from both sides, an anger mark.
    static func angry(_ p: inout ReactionPose, _ t: Double, _ a: Double, _ b: Double, mark: Bool = true, scale: Double = 1) {
        let k = Ease.bump(t, a, a + 0.25, b - 0.25, b)
        guard k > 0.001 else { return }
        p.eyeOpen = min(p.eyeOpen, 1 - 0.38 * k)
        p.squash -= 0.06 * k
        p.headPitch += 0.1 * k
        for i in 0..<2 {
            let u = fract(t * 1.3 + 0.5 * Double(i))
            p.sprites.append(sp(.steam, .head, x: i == 0 ? -0.5 : 0.5, y: 0.1 + 0.7 * u, z: 0.8, size: 0.5 * scale * (0.5 + 0.6 * u), alpha: k * (1 - u) * 0.9, flip: i == 1))
        }
        if mark {
            p.sprites.append(sp(.angerMark, .head, x: 0.6, y: 0.7, z: 1.0, size: 0.42 * scale * (1 + 0.15 * wv(t, 3)), rot: 0.2, alpha: k))
        }
    }

    /// Dizzy: stars circle above the head, swaying body.
    static func dizzy(_ p: inout ReactionPose, _ t: Double, _ a: Double, _ b: Double, sway: Double = 1) {
        let k = Ease.bump(t, a, a + 0.2, b - 0.3, b)
        guard k > 0.001 else { return }
        p.sprites.append(sp(.dizzyStars, .head, x: 0, y: 0.75, z: 0.9, size: 0.8, rot: t * 2.5, alpha: k))
        p.headRoll += 0.18 * sway * k * wv(t, 1.4)
        p.rootRoll += 0.08 * sway * k * wv(t, 1.4, 1.5)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.25 * k)
        p.gazeX += 0.5 * k * wv(t, 1.4, 1)
    }

    /// Crossed flippers across the chest (attitude).
    static func crossed(_ p: inout ReactionPose, _ k: Double) {
        p.flipperRaiseL += -0.95 * k; p.flipperRaiseR += -0.95 * k
        p.flipperSwingL += 0.55 * k; p.flipperSwingR += 0.55 * k
    }

    /// Foot tap (one foot).
    static func tap(_ p: inout ReactionPose, _ t: Double, _ a: Double, _ b: Double, hz: Double = 3) {
        let k = Ease.bump(t, a, a + 0.15, b - 0.15, b)
        p.feetLiftR += 0.07 * k * max(0, wv(t, hz))
        p.feetRotR += 0.25 * k * max(0, wv(t, hz))
    }

    /// Slipping and falling onto the bottom at `t0` (about 1.3 s): feet fly up, tumble, plop, stay seated until `up`.
    static func slipFall(_ p: inout ReactionPose, _ t: Double, _ t0: Double, upAt up: Double, dir: Double = -1) {
        let u = t - t0
        guard u > -0.0 else { return }
        let air = Ease.smooth(u, 0, 0.18) * (1 - Ease.smooth(u, 0.18, 0.55))
        let sit = Ease.smooth(u, 0.5, 0.65) * (1 - Ease.smooth(t, up, up + 0.5))
        let flail = air + 0.0
        p.rootRoll += dir * (0.7 * flail)
        p.rootY += 0.5 * air - 0.28 * sit
        p.bodyLean += -0.25 * air - 0.12 * sit
        p.eyeOpen = max(p.eyeOpen, 1) + 0.12 * air
        p.flipperRaiseL += 1.3 * air; p.flipperRaiseR += 1.3 * air
        p.flipperSwingL += 0.4 * air * wv(t, 6); p.flipperSwingR -= 0.4 * air * wv(t, 6)
        p.feetRotL -= 0.9 * air; p.feetRotR -= 0.9 * air
        p.feetLiftL += 0.25 * air; p.feetLiftR += 0.3 * air
        p.squash += -0.12 * sit + 0.08 * Ease.smooth(u, 0.5, 0.58) * (1 - Ease.smooth(u, 0.58, 0.8))
        p.rootWidth += 0.05 * sit
        let bounce = Ease.smooth(u, 0.5, 0.56) * (1 - Ease.smooth(u, 0.56, 0.9))
        p.headPitch += 0.15 * bounce
    }
}

// MARK: - C2 tease then anger

/// He pokes her twice and giggles, then gulps when he sees how cross she is.
enum TeaseHim: PetReaction {
    static let name = "couple-tease-him", title = "Couple: tease (him)"
    static let duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.4, 3.2, 3.7)
        p.rootYaw = 0.45 * on
        p.headYaw = 0.35 * on
        p.bodyLean = 0.08 * on
        p.headRoll = -0.12 * on
        // pokes at 0.8 and 1.3
        let k1 = SK.pulse(t, 0.8, 0.15), k2 = SK.pulse(t, 1.3, 0.15)
        let k = k1 + k2
        p.flipperRaiseL = 0.55 * SK.b(t, 0.4, 0.7, 1.5, 1.8)
        p.flipperSwingL = 1.0 * k
        p.rootX = 0.1 * k
        p.happyEyes = SK.b(t, 0.7, 0.95, 2.1, 2.5)
        p.beakOpen = 0.08 * SK.b(t, 0.7, 0.9, 2.0, 2.4)
        SK.laugh(&p, t, 1.6, 2.6, amp: 0.7)
        // gulp: wide eyes, sweat drop
        let g = SK.b(t, 2.6, 2.9, 3.4, 3.7)
        p.eyeOpen = 1 + 0.12 * g
        p.happyEyes *= 1 - g
        p.headPitch += 0.05 * g
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 2.7, to: 3.6, x: -0.55, y: 0.4, size: 0.34)
        SK.puffSprite(&p, t, .popText, .head, from: 0.85, to: 1.2, x: 0.7, y: 0.6, size: 0.5, rot: 0.2)
        return p
    }
}

/// She is poked, goes cross: puffed cheeks, steam, anger mark, foot tap, head shake, then turns her back and huffs.
enum TeaseHer: PetReaction {
    static let name = "couple-tease-her", title = "Couple: tease (her)"
    static let duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 1.6, 2.0)
        p.rootYaw = 0.3 * on
        p.eyeOpen = 1 + 0.12 * SK.b(t, 0.7, 0.85, 1.0, 1.2)
        // wobble from the pokes
        let k = SK.pulse(t, 0.85, 0.15) + SK.pulse(t, 1.35, 0.15)
        p.rootX = -0.06 * k
        p.rootRoll = 0.05 * k
        SK.angry(&p, t, 1.0, 3.3)
        // cross arms, tap, shake head "no", then turn away
        SK.crossed(&p, SK.b(t, 1.1, 1.5, 3.0, 3.5))
        SK.tap(&p, t, 1.5, 2.6)
        let shake = SK.b(t, 1.7, 1.9, 2.5, 2.7)
        p.headYaw += 0.45 * shake * SK.wv(t, 2.6)
        let away = SK.b(t, 2.4, 3.0, 3.2, 3.7)
        p.rootYaw += -1.0 * away
        p.headYaw += -0.3 * away
        p.bodyLean -= 0.04 * away
        SK.puffSprite(&p, t, .puff, .head, from: 3.0, to: 3.6, x: -0.7, y: 0.1, size: 0.4)
        return p
    }
}

// MARK: - C3 follow and make up

/// First try: he offers a flower with a little bow; she turns her back, the flower droops.
enum OfferFailHim: PetReaction {
    static let name = "couple-offer-fail-him", title = "Couple: offer flower, refused (him)"
    static let duration = 4.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.4, 3.4, 3.9)
        let bow = SK.b(t, 0.5, 0.9, 1.3, 1.7)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        p.flipperRaiseL = 0.6 * SK.s(t, 0.3, 0.8) * (1 - 0.7 * SK.s(t, 2.0, 3.0))
        p.flipperSwingL = 0.9 * SK.s(t, 0.3, 0.8) * (1 - 0.8 * SK.s(t, 2.2, 3.2))
        p.bodyLean = 0.15 * bow + 0.05 * on
        p.headPitch = 0.12 * bow
        p.happyEyes = 0.7 * SK.b(t, 0.8, 1.1, 1.6, 2.0)
        let sad = SK.b(t, 2.2, 2.7, 3.4, 3.9)
        p.eyeOpen = 1 - 0.3 * sad
        p.headPitch += 0.18 * sad
        p.headRoll += -0.15 * sad
        p.squash -= 0.04 * sad
        let droop = SK.s(t, 2.0, 3.0)
        let f = on > 0.01 ? SK.sp(.flower, .root, x: 0.95 - 0.1 * droop, y: 1.25 - 0.3 * droop, z: 1.0, size: 0.6, rot: -0.15 - 0.9 * droop, alpha: on) : nil
        if let f { p.sprites.append(f) }
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 2.6, to: 3.7, x: -0.55, y: 0.35, size: 0.3)
        return p
    }
}

/// She hmphs, turns away with crossed flippers and keeps her back to him; a tiny peek at the end.
enum OfferFailHer: PetReaction {
    static let name = "couple-offer-fail-her", title = "Couple: offer flower, refused (her)"
    static let duration = 4.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 3.4, 3.9)
        SK.crossed(&p, SK.b(t, 0.3, 0.7, 3.2, 3.8))
        let away = SK.b(t, 0.6, 1.3, 3.0, 3.8)
        p.rootYaw = 0.25 * on - 1.1 * away
        p.headYaw = -0.4 * away
        p.eyeOpen = 1 - 0.3 * SK.b(t, 0.5, 0.9, 3.0, 3.6)
        p.headPitch = -0.12 * SK.b(t, 0.6, 1.0, 3.0, 3.6)   // nose up
        SK.tap(&p, t, 1.4, 2.4, hz: 2.6)
        let sniff = SK.pulse(t, 0.9, 0.15)
        p.squash += 0.04 * sniff
        // sneaky peek at 3.0
        let peek = SK.b(t, 2.9, 3.1, 3.4, 3.7)
        p.headYaw += 0.7 * peek
        p.gazeX += 0.8 * peek
        p.eyeOpen += 0.1 * peek
        SK.puffSprite(&p, t, .puff, .head, from: 1.0, to: 1.6, x: -0.7, y: 0.0, size: 0.4)
        return p
    }
}

/// Second try, she melts: he offers the flower sweetly; she ignores, peeks, hesitates, takes it and hugs him. Hearts.
enum OfferHim: PetReaction {
    static let name = "couple-offer-him", title = "Couple: offer flower (him)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.4, 4.8, 5.3)
        let hug = SK.b(t, 3.2, 3.7, 4.7, 5.2)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        let hold = SK.s(t, 0.2, 0.7) * (1 - SK.s(t, 2.7, 3.0))
        p.flipperRaiseL = 0.65 * hold
        p.flipperSwingL = 0.95 * hold
        p.flipperRaiseR = 0.2 * hold
        // nervous wiggle while she ignores him
        p.rootRoll = 0.04 * SK.b(t, 0.8, 1.0, 2.0, 2.4) * SK.wv(t, 1.3)
        p.headRoll = -0.12 * SK.b(t, 0.5, 0.9, 2.6, 3.0) + 0.05 * SK.wv(t, 1.1) * SK.b(t, 0.8, 1.0, 2.2, 2.6)
        p.eyeOpen = 1 + 0.1 * SK.b(t, 2.0, 2.3, 2.6, 2.9)
        p.happyEyes = max(SK.b(t, 3.0, 3.4, 4.8, 5.2), 0)
        // hug: lean in, both flippers wrap
        p.rootX = 0.2 * hug
        p.bodyLean = 0.08 * hug
        p.headRoll += 0.2 * hug
        p.flipperRaiseL += -0.6 * hug; p.flipperRaiseR += -0.6 * hug
        p.flipperSwingL += 0.7 * hug; p.flipperSwingR += 0.7 * hug
        p.squash += 0.03 * hug * (1 + SK.wv(t, 1.2))
        if hold > 0.01 {
            p.sprites.append(SK.sp(.flower, .root, x: 0.95, y: 1.2 + 0.05 * SK.wv(t, 1.0), z: 1.0, size: 0.62, rot: -0.1 + 0.05 * SK.wv(t, 1.4), alpha: hold))
        }
        for i in 0..<4 {
            let st = 3.5 + Double(i) * 0.4
            let u = (t - st) / 1.2
            guard u > 0, u < 1 else { continue }
            p.sprites.append(SK.sp(.heart, .head, x: 0.4 + 0.3 * Hash.signed(i + 40), y: 0.5 + 1.2 * u, z: 0.5, size: 0.22 + 0.1 * Hash.unit(i + 45), rot: 0.25 * Hash.signed(i + 50), alpha: Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.6, 1))))
        }
        return p
    }
}

enum OfferHer: PetReaction {
    static let name = "couple-offer-her", title = "Couple: offer flower (her)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let hug = SK.b(t, 3.2, 3.7, 4.7, 5.2)
        let on = SK.b(t, 0.0, 0.4, 4.8, 5.3)
        // phase A: back turned / arms crossed (0 - 1.4); B: peek + hesitate (1.4 - 2.9); C: take flower + hug
        let cross = SK.b(t, 0.2, 0.6, 2.2, 3.0)
        SK.crossed(&p, cross)
        let away = SK.b(t, 0.2, 0.6, 1.5, 2.3)
        p.rootYaw = 0.3 * on - 0.9 * away
        p.headYaw = -0.3 * away
        p.headPitch = -0.1 * away
        p.eyeOpen = 1 - 0.25 * SK.b(t, 0.3, 0.6, 1.4, 2.0)
        // peek: look over the shoulder twice
        let peek = SK.pulse(t, 1.5, 0.2) + SK.pulse(t, 2.2, 0.25)
        p.headYaw += 0.8 * peek
        p.gazeX += 0.8 * peek
        p.eyeOpen += 0.15 * peek
        // hesitate: wiggle, softening
        p.squash += 0.02 * SK.b(t, 1.6, 2.0, 2.6, 2.9) * SK.wv(t, 3)
        p.happyEyes = SK.b(t, 2.9, 3.3, 4.8, 5.2)
        p.rootYaw += 0.8 * SK.s(t, 2.3, 3.0) * (away > 0 || t < 3 ? 1 : 0) * (1 - SK.s(t, 3.1, 3.2))
        // take + hug
        p.rootX = 0.1 * hug
        p.bodyLean = 0.06 * hug
        p.headRoll += -0.22 * hug
        p.flipperRaiseL += -0.6 * hug; p.flipperRaiseR += -0.6 * hug
        p.flipperSwingL += 0.7 * hug; p.flipperSwingR += 0.7 * hug
        let fl = SK.s(t, 2.9, 3.3)
        if fl > 0.01 {
            p.sprites.append(SK.sp(.flower, .root, x: 0.35, y: 1.0 + 0.15 * (1 - hug), z: 1.0, size: 0.55 * (0.8 + 0.2 * fl), rot: 0.2, alpha: fl * (1 - SK.s(t, 5.0, 5.3))))
        }
        for i in 0..<4 {
            let st = 3.4 + Double(i) * 0.4
            let u = (t - st) / 1.2
            guard u > 0, u < 1 else { continue }
            p.sprites.append(SK.sp(.heart, .head, x: -0.3 + 0.3 * Hash.signed(i + 60), y: 0.5 + 1.2 * u, z: 0.5, size: 0.22 + 0.1 * Hash.unit(i + 65), rot: 0.25 * Hash.signed(i + 70), alpha: Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.6, 1))))
        }
        return p
    }
}

// MARK: - C4 sit-ups and attitude

/// He does three sit-ups (counting with pop text, sweating), then flexes proudly.
enum SitupsHim: PetReaction {
    static let name = "couple-situps-him", title = "Couple: sit-ups (him)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.5, 5.6, 6.1)
        p.rootYaw = 0.2 * on
        // lying down between 0.4 and 4.4 with 3 reps
        let lie = SK.b(t, 0.2, 0.7, 4.7, 5.2)
        var rep = 0.0
        for i in 0..<3 {
            let c = 1.3 + Double(i) * 1.15
            rep += SK.b(t, c - 0.5, c, c + 0.05, c + 0.45)   // sit up at c
        }
        let down = lie * (1 - min(1, rep))
        p.rootRoll = -1.15 * down
        p.rootX = -0.75 * down
        p.rootY = -0.12 * down
        p.bodyLean = 0.2 * rep * lie
        p.headPitch = 0.2 * rep * lie
        p.flipperRaiseL = 0.5 * lie; p.flipperRaiseR = 0.5 * lie
        p.flipperSwingL = 0.6 * lie; p.flipperSwingR = 0.6 * lie
        p.eyeOpen = 1 - 0.25 * lie * (0.5 + 0.5 * SK.wv(t, 1.0))
        p.beakOpen = 0.1 * rep
        p.feetLiftL = 0.05 * lie; p.feetLiftR = 0.05 * lie
        for i in 0..<3 {
            let c = 1.3 + Double(i) * 1.15
            SK.pop(&p, t, at: c, life: 0.7, x: 0.0, y: 0.95, size: 0.55 + 0.08 * Double(i), rot: 0.1 * Double(i))
            SK.puffSprite(&p, t, .sweatDrop, .head, from: c + 0.1, to: c + 0.8, x: -0.55, y: 0.35 - 0.2 * Double(i), size: 0.28)
        }
        // flex
        let fx = SK.b(t, 4.9, 5.2, 5.8, 6.1)
        p.flipperRaiseL += 1.2 * fx; p.flipperRaiseR += 1.2 * fx
        p.flipperSwingL += -0.3 * fx; p.flipperSwingR += -0.3 * fx
        p.happyEyes = max(p.happyEyes, fx)
        p.squash += 0.1 * fx + 0.02 * fx * SK.wv(t, 4)
        p.rootY += 0.02 * fx
        if fx > 0.01 {
            for i in 0..<3 {
                let a = 0.8 + 1.1 * Double(i)
                p.sprites.append(SK.sp(.sparkle, .head, x: 0.9 * cos(a) , y: 0.3 + 0.8 * sin(a), z: 1.0, size: 0.25 * (0.6 + 0.4 * SK.wv(t, 4, Double(i))), rot: Double(i), alpha: fx))
            }
        }
        return p
    }
}

/// She stands with crossed flippers, looks away, taps her foot, rolls her eyes, sighs "hmph".
enum SitupsHer: PetReaction {
    static let name = "couple-situps-her", title = "Couple: sit-ups (her)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.5, 5.6, 6.1)
        SK.crossed(&p, SK.b(t, 0.2, 0.7, 5.4, 6.0))
        let away = SK.b(t, 0.3, 0.8, 5.0, 5.9)
        p.headYaw = -0.6 * away
        p.rootYaw = 0.1 * on - 0.2 * away
        p.headPitch = -0.12 * away
        p.eyeOpen = 1 - 0.3 * away
        SK.tap(&p, t, 1.0, 4.4, hz: 2.4)
        // eye roll at 3.0 - 4.0: gaze circle + head tilt
        let er = SK.b(t, 2.8, 3.1, 3.8, 4.1)
        p.gazeX += 0.9 * er * cos(t * 6)
        p.gazeY += 0.9 * er * sin(t * 6)
        p.headRoll += 0.15 * er
        // sigh
        let sg = SK.b(t, 4.3, 4.6, 5.0, 5.4)
        p.squash += 0.05 * sg
        p.headPitch += 0.15 * sg
        p.eyeOpen = min(p.eyeOpen, 1 - 0.4 * sg)
        SK.puffSprite(&p, t, .puff, .head, from: 4.4, to: 5.3, x: -0.8, y: 0.0, size: 0.5)
        SK.puffSprite(&p, t, .steam, .head, from: 4.5, to: 5.4, x: -0.6, y: 0.4, size: 0.4)
        SK.puffSprite(&p, t, .ellipsis, .head, from: 1.3, to: 2.6, x: 0.0, y: 0.95, size: 0.45)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 0.5, to: 1.4, x: 0.6, y: 0.3, size: 0.0)
        return p
    }
}
