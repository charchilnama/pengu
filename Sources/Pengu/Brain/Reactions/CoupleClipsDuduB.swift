import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch B. Clips are pure functions of time; see CoupleReactions.swift for the pattern.
/// Every scene is a `CosyDuo`: "<base>-him" (left pet) and "<base>-her" (right pet, plays the mirrored twin). Both are written
/// for a partner standing on the screen RIGHT. Shared props are drawn by him only.
enum CoupleClipsDuduB {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DuduFlowerGift.self) + CosyKit.duo(DuduShareIceCream.self)
        + CosyKit.duo(DuduFeedFish.self) + CosyKit.duo(DuduShareScarf.self)
}

/// Small animation toolkit for the Dudu scenes.
enum DB {
    /// Distance between the two pet centres in model units (preview 150 px).
    static let G = 1.2

    static func key(_ t: Double, _ k: [(Double, Double)]) -> Double {
        guard let f = k.first, let l = k.last else { return 0 }
        if t <= f.0 { return f.1 }
        if t >= l.0 { return l.1 }
        for i in 1..<k.count where t <= k[i].0 {
            let a = k[i - 1], b = k[i]
            return a.1 + (b.1 - a.1) * Ease.smooth(t, a.0, b.0)
        }
        return l.1
    }
    /// 0 before t0, then rises to 1 with overshoot and rings out (anticipation-free spring).
    static func settle(_ t: Double, _ t0: Double, f: Double = 2.2, d: Double = 5) -> Double {
        if t < t0 { return 0 }
        let u = t - t0
        return 1 - exp(-d * u) * cos(2 * .pi * f * u)
    }
    /// One smooth hop: 0 -> 1 -> 0 between a and b.
    static func arc(_ t: Double, _ a: Double, _ b: Double) -> Double {
        guard t > a, t < b else { return 0 }
        let u = (t - a) / (b - a); return 4 * u * (1 - u)
    }
    /// Pulse with soft attack and release.
    static func pulse(_ t: Double, _ a: Double, _ b: Double, _ c: Double) -> Double {
        Ease.smooth(t, a, b) * (1 - Ease.smooth(t, b, c))
    }
    /// Pop-in scale with overshoot (0 -> ~1.2 -> 1).
    static func pop(_ t: Double, _ t0: Double, _ d: Double = 0.3) -> Double {
        if t < t0 { return 0 }
        let u = min(1, (t - t0) / d)
        return 1 + 0.25 * sin(u * .pi) * (1 - u) * 2 - (1 - u) * (1 - u) * (1 - u) * 1.0
    }
    /// Heart that pops, floats up and fades. Position relative to the anchor.
    static func heart(_ s: inout [ReactionSprite], _ t: Double, at c: Double, life: Double = 1.1, anchor: SpriteAnchor = .head,
                      x: Double, y: Double, size: Double, drift: Double = 0.5, sway: Double = 0.06, rot: Double = 0, z: Double = 0.9) {
        let u = (t - c) / life
        guard u > 0, u < 1 else { return }
        let sc = pop(t, c, 0.22)
        let fade = 1 - Ease.smooth(u, 0.6, 1)
        s.append(CosyKit.spr(.heart, anchor, x: x + sway * sin(u * 7 + x * 9), y: y + drift * Ease.smooth(u, 0, 1), z: z,
                             size: size * sc, alpha: fade, rot: rot + 0.15 * sin(u * 6)))
    }
}

// MARK: - 1. flower gift

enum DuduFlowerGift: CosyDuo {
    static let base = "dudu-flower-gift"
    static let title = "Dudu: flower gift"
    static let duration = 5.8

    /// Her sniff dips (three quick ones).
    private static func sniff(_ t: Double) -> Double { max(0, sin(2 * .pi * 3.3 * (t - 2.55))) * Ease.bump(t, 2.5, 2.6, 3.3, 3.45) }

    static func hisX(_ t: Double) -> Double {
        // three shy steps, then back home at the end
        let u = Ease.clamp01((t - 0.35) / 1.3), n = floor(u * 3), f = u * 3 - n
        let go = u >= 1 ? 1.0 : (n + Ease.smooth(f, 0, 0.75)) / 3
        return 0.3 * go * (1 - Ease.smooth(t, 4.7, 5.7))
    }
    static func herX(_ t: Double) -> Double {
        let lean = 0.14 * DB.pulse(t, 2.2, 2.6, 3.9)
        let hop = 0.34 * Ease.smooth(t, 4.2, 4.5) * (1 - Ease.smooth(t, 4.65, 5.1))
        return lean + hop
    }
    static func herY(_ t: Double) -> Double {
        0.08 * DB.arc(t, 1.9, 2.2) + 0.3 * DB.arc(t, 4.15, 4.6) + 0.08 * DB.arc(t, 5.0, 5.35) + 0.03 * DB.arc(t, 4.8, 5.0)
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        him ? hisPose(t) : herPose(t)
    }

    static func hisPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.4)
        let walk = DB.pulse(t, 0.3, 0.45, 1.7)
        let u = Ease.clamp01((t - 0.35) / 1.3), f = u * 3 - floor(u * 3)
        let step = walk * sin(.pi * min(1, f / 0.75)) * (f < 0.75 ? 1 : 0)
        p.rootX = hisX(t)
        p.rootY = 0.04 * step
        p.rootRoll = -0.05 * walk * sin(.pi * 2 * u * 3 * 0.5 + 0.3) // waddle
        p.feetLiftL = 0.05 * step * (floor(u * 3).truncatingRemainder(dividingBy: 2) == 0 ? 1 : 0)
        p.feetLiftR = 0.05 * step * (floor(u * 3).truncatingRemainder(dividingBy: 2) == 1 ? 1 : 0)
        // shy: head down, eyes toward her, flippers tucked behind (hiding the flower)
        let shy = DB.pulse(t, 0.0, 0.3, 1.9)
        p.headPitch = 0.14 * shy
        p.gazeX = 0.5 * shy
        p.headYaw = 0.25 * shy
        p.rootYaw = 0.3 * on
        let hide = DB.pulse(t, 0.0, 0.25, 1.8)
        p.flipperSwingL = -0.7 * hide; p.flipperSwingR = -0.5 * hide
        p.flipperRaiseL = 0.1 * hide
        // anticipation crouch then bow-and-present with overshoot
        let crouch = DB.pulse(t, 1.55, 1.85, 2.0)
        p.squash = -0.1 * crouch + 0.07 * DB.pulse(t, 1.95, 2.05, 2.3)
        p.bodyLean = -0.05 * crouch + 0.3 * DB.settle(t, 1.95, f: 2.0, d: 7) * (1 - Ease.smooth(t, 3.25, 3.7))
        p.headPitch += 0.12 * DB.settle(t, 2.0, f: 2.0, d: 7) * (1 - Ease.smooth(t, 3.25, 3.7))
        let present = DB.settle(t, 1.95, f: 2.2, d: 6) * (1 - Ease.smooth(t, 3.3, 3.8))
        p.flipperSwingL += 1.0 * present
        p.flipperRaiseL += 0.45 * present
        p.flipperRaiseR += 0.2 * present
        // nervous tremble while holding it out
        p.rootX += 0.006 * Ease.bump(t, 2.3, 2.4, 3.2, 3.4) * sin(t * 42)
        p.gazeX += 0.3 * present
        p.eyeOpen = 1 + 0.1 * DB.pulse(t, 2.4, 2.55, 2.9)
        // after the gift: blushing, rubs the back of his head
        let blush = DB.pulse(t, 3.5, 3.8, 4.5)
        p.happyEyes = max(DB.pulse(t, 3.45, 3.75, 4.9), 0) * 0.9
        p.headRoll += 0.2 * blush * sin(t * 6)
        p.flipperRaiseR += 1.2 * blush; p.flipperSwingR += 0.3 * blush * sin(t * 9)
        p.rootRoll += 0.05 * blush * sin(t * 4.5)
        // the kiss lands: pushed back, pop, wobble
        let kiss = DB.settle(t, 4.48, f: 2.6, d: 6)
        let kisson = Ease.smooth(t, 4.48, 4.6) * (1 - Ease.smooth(t, 4.5, 5.6))
        p.squash += 0.1 * DB.pulse(t, 4.47, 4.55, 4.75) - 0.04 * DB.pulse(t, 4.75, 4.9, 5.2)
        p.headRoll += 0.3 * (kiss - 1 * 0) * kisson * 0.0 + 0.32 * kisson * cos(2 * .pi * 2.4 * max(0, t - 4.48)) * exp(-3 * max(0, t - 4.48))
        p.rootRoll += 0.08 * kisson * cos(2 * .pi * 2.4 * max(0, t - 4.48)) * exp(-3 * max(0, t - 4.48))
        p.eyeOpen += 0.15 * DB.pulse(t, 4.45, 4.5, 4.7)
        p.happyEyes = max(p.happyEyes, 0.9 * DB.pulse(t, 4.7, 4.95, 5.6))
        p.headYaw += 0.1 * on

        var s: [ReactionSprite] = []
        // the flower: peeking from behind his back, revealed, held out, then handed over
        let hx = hisX(t)
        let hide0 = 1 - Ease.smooth(t, 1.9, 2.0)
        let peek = 0.04 * sin(t * 9) * Ease.bump(t, 0.4, 0.6, 1.5, 1.7)
        let toHer = Ease.smooth(t, 3.3, 3.8)
        let taken = DB.G - herX(t) - hx - 0.42  // her flipper, in his frame
        let held = 0.62
        let fx = (held + (taken - held) * toHer) + (-1.0 + 1.0) * 0
        let fy = 0.95 + 0.07 * toHer
        let wob = 0.08 * sin(t * 7) * (1 - toHer)
        if t < 1.95 {
            // behind his back: a bit of petals showing over his shoulder
            s.append(CosyKit.spr(.flower, x: -0.42 + peek, y: 1.15, z: -0.6, size: 0.55 * 1.0, rot: 0.35 + 0.1 * sin(t * 5), front: false))
        } else {
            let sc = DB.pop(t, 1.95, 0.25)
            s.append(CosyKit.spr(.flower, x: fx, y: fy + 0.04 * sin(t * 6) * (1 - toHer), z: 1.0, size: 0.62 * sc, rot: -0.15 + wob))
        }
        _ = hide0
        // small hearts: his blush, then the kiss burst
        DB.heart(&s, t, at: 3.9, anchor: .head, x: 0.1, y: 0.7, size: 0.2, drift: 0.4)
        for i in 0..<3 {
            DB.heart(&s, t, at: 4.5 + 0.12 * Double(i), life: 1.0, anchor: .head, x: -0.25 + 0.3 * Double(i), y: 0.75, size: 0.24 + 0.05 * Double(i % 2), drift: 0.55, rot: 0.3 * Double(i - 1))
        }
        p.sprites = s
        return p
    }

    static func herPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.4)
        p.rootX = herX(t); p.rootY = herY(t)
        // bouncy idle, gaze away, humming
        let idle = DB.pulse(t, 0.0, 0.3, 1.8)
        p.rootRoll = 0.03 * idle * sin(t * 4)
        p.rootY += 0.012 * idle * (1 - cos(t * 8))
        p.headRoll = 0.08 * idle * sin(t * 2.5 + 1)
        p.gazeX = -0.25 * idle
        p.rootYaw = 0.25 * on
        // the gasp: eyes wide, stretch, flippers fly to the beak
        let gasp = DB.pulse(t, 1.85, 1.95, 3.15)
        p.eyeOpen = 1 + 0.18 * DB.pulse(t, 1.85, 1.95, 2.6)
        p.squash = 0.14 * DB.pulse(t, 1.85, 1.98, 2.25) - 0.04 * DB.pulse(t, 2.25, 2.4, 2.6)
        p.beakOpen = 0.2 * DB.pulse(t, 1.88, 1.98, 2.4)
        p.flipperRaiseL = 0.45 * gasp; p.flipperRaiseR = 0.45 * gasp
        p.flipperSwingL = 0.95 * gasp; p.flipperSwingR = 0.95 * gasp
        p.gazeX += 0.7 * gasp
        p.headYaw = 0.35 * on
        // sniff: lean toward the flower, head dips, tiny squashes
        let lean = DB.pulse(t, 2.25, 2.55, 3.4)
        let sn = sniff(t)
        p.bodyLean = 0.1 * lean
        p.headPitch = 0.22 * lean + 0.1 * sn
        p.squash += -0.04 * sn
        p.beakOpen += 0.03 * sn
        p.rootRoll += -0.05 * lean
        // swoon: sways, cheek flippers, happy eyes, dizzy head roll
        let sw = DB.pulse(t, 3.3, 3.6, 4.05)
        p.happyEyes = 0.95 * DB.pulse(t, 3.25, 3.5, 5.3)
        p.headRoll += -0.3 * sw + 0.05 * sw * sin(t * 5)
        p.rootRoll += 0.06 * sw * sin(t * 4.5 + 0.5)
        p.flipperRaiseL += 0.5 * DB.pulse(t, 3.25, 3.5, 4.0)
        p.flipperRaiseR += 0.55 * DB.pulse(t, 3.25, 3.5, 4.0)
        p.flipperSwingL += 0.7 * DB.pulse(t, 3.25, 3.5, 4.0); p.flipperSwingR += 0.7 * DB.pulse(t, 3.25, 3.5, 4.0)
        p.squash += 0.04 * sw * sin(t * 4)
        // peck-hop: crouch, spring, kiss, land
        let cr = DB.pulse(t, 3.9, 4.05, 4.2)
        p.squash += -0.14 * cr + 0.12 * DB.pulse(t, 4.15, 4.25, 4.45)
        let air = DB.arc(t, 4.15, 4.6)
        p.bodyLean += 0.16 * air - 0.06 * cr
        p.headPitch += 0.15 * DB.pulse(t, 4.35, 4.5, 4.62)
        p.headRoll += -0.1 * air
        p.flipperRaiseL += 0.55 * air; p.flipperRaiseR += 0.55 * air
        p.flipperSwingL += 0.5 * DB.pulse(t, 4.2, 4.3, 4.6); p.flipperSwingR += 0.3 * DB.pulse(t, 4.2, 4.3, 4.6)
        p.feetLiftR = 0.14 * DB.pulse(t, 4.4, 4.5, 4.9)  // the classic leg pop
        p.happyEyes = max(p.happyEyes, 0.0)
        p.squash += 0.1 * DB.pulse(t, 4.62, 4.68, 4.85) * -1
        // aftermath: giggly bounces
        p.rootRoll += 0.06 * DB.pulse(t, 4.9, 5.1, 5.5) * sin(t * 12)
        p.flipperRaiseL += 0.4 * DB.pulse(t, 4.7, 4.85, 5.4); p.flipperRaiseR += 0.4 * DB.pulse(t, 4.7, 4.85, 5.4)
        p.headRoll += -0.2 * DB.pulse(t, 4.7, 4.9, 5.5)

        var s: [ReactionSprite] = []
        // swoon hearts (her head, rising)
        for i in 0..<5 {
            DB.heart(&s, t, at: 3.3 + 0.17 * Double(i), life: 1.1, anchor: .head, x: -0.35 + 0.2 * Double(i), y: 0.7, size: 0.22 + 0.06 * Hash.unit(i), drift: 0.7, rot: 0.25 * Hash.signed(i))
        }
        DB.heart(&s, t, at: 4.6, life: 1.1, anchor: .head, x: 0.55, y: 0.4, size: 0.32, drift: 0.5)
        p.sprites = s
        return p
    }
}

// MARK: - 2. share an ice cream

enum DuduShareIceCream: CosyDuo {
    static let base = "dudu-share-icecream"
    static let title = "Dudu: share ice cream"
    static let duration = 5.2

    static func x(_ t: Double) -> Double { 0.2 * DB.pulse(t, 0.0, 0.7, 4.4) * (1 - Ease.smooth(t, 4.4, 5.1)) }
    static func lick(_ t: Double, _ c: Double) -> Double { DB.pulse(t, c - 0.18, c, c + 0.22) }  // dip amount 0..1

    static func pose(him: Bool, t: Double) -> ReactionPose {
        him ? hisPose(t) : herPose(t)
    }

    static func hisPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.5)
        let come = DB.pulse(t, 0.0, 0.7, 4.5)
        p.rootX = x(t)
        p.rootYaw = 0.4 * on; p.headYaw = 0.25 * on; p.gazeX = 0.5 * on
        p.rootRoll = -0.04 * come
        // flipper holds the cone
        let hold = DB.pulse(t, 0.3, 0.7, 4.4)
        p.flipperRaiseL = 0.5 * hold; p.flipperSwingL = 0.9 * hold
        p.flipperRaiseR = 0.1 * hold
        // licks at 1.2 and 2.45, big hungry first look
        let wait = DB.pulse(t, 0.7, 0.9, 1.1)
        p.headPitch = -0.1 * wait
        p.eyeOpen = 1 + 0.12 * wait
        for (c, amp) in [(1.2, 1.0), (2.5, 1.1)] {
            let l = lick(t, c)
            p.headPitch += 0.3 * amp * l
            p.bodyLean += 0.05 * l
            p.squash += -0.04 * l + 0.04 * DB.pulse(t, c + 0.2, c + 0.3, c + 0.55)
            p.beakOpen += 0.14 * DB.pulse(t, c - 0.1, c - 0.02, c + 0.1)
            p.happyEyes = max(p.happyEyes, 0.5 * DB.pulse(t, c + 0.1, c + 0.3, c + 0.7))
        }
        // hers: he watches and waits (small bounce when she licks)
        let hl = lick(t, 1.9) + lick(t, 3.0)
        p.rootY += 0.025 * hl
        // the smear: surprise, then giggle (shoulder shake), covers beak
        let gig = DB.pulse(t, 3.3, 3.5, 4.15)
        p.squash += 0.045 * gig * sin(t * 50) + 0.03 * DB.pulse(t, 3.2, 3.3, 3.5)
        p.happyEyes = max(p.happyEyes, 0.95 * DB.pulse(t, 3.3, 3.5, 4.8))
        p.headRoll += 0.15 * gig
        p.flipperRaiseR += 0.5 * gig; p.flipperSwingR += 0.9 * gig
        // wipe: leans in, sweeps the free flipper over her face twice
        let wp = DB.pulse(t, 3.75, 3.9, 4.45)
        p.rootX += 0.07 * wp
        p.bodyLean += 0.08 * wp
        p.flipperRaiseR += (0.5 - 0.5) * 0 + 0.9 * wp
        p.flipperSwingR += (0.5 + 0.35 * sin(t * 18)) * wp - 0.9 * gig * wp
        p.happyEyes = max(p.happyEyes, 0.0)
        // heart pop beat: little hop together
        p.rootY += 0.1 * DB.arc(t, 4.5, 4.9)
        p.squash += 0.08 * DB.pulse(t, 4.45, 4.55, 4.75) - 0.05 * DB.pulse(t, 4.4, 4.45, 4.5)

        var s: [ReactionSprite] = []
        // shared ice cream, held between them, drawn by him only. It dips toward the licker and wobbles.
        let d = DB.G - x(t) * 2
        let toHer = Ease.smooth(t, 3.7, 4.0) * (1 - Ease.smooth(t, 4.4, 4.5))
        var cx = d * 0.5 + d * 0.12 * toHer
        let cy = 1.15 + 0.03 * sin(t * 3)
        var rot = 0.0
        for (c, dir) in [(1.2, -1.0), (1.9, 1.0), (2.5, -1.0), (3.0, 1.0)] {
            let l = lick(t, c)
            rot += dir * 0.18 * l * -1  // tips away from the licker
            cx += -dir * 0.03 * l
        }
        rot += 0.04 * sin(t * 4.3)
        let appear = DB.pop(t, 0.35, 0.35)
        let gone = 1 - Ease.smooth(t, 4.5, 4.95)
        s.append(CosyKit.spr(.iceCream, x: cx, y: cy, z: 1.0, size: 0.85 * appear * gone, rot: rot))
        // sparkles at each lick
        for c in [1.2, 1.9, 2.5, 3.0] {
            let u = (t - c) / 0.5
            if u > 0 && u < 1 {
                s.append(CosyKit.spr(.sparkle, x: cx, y: cy + 0.35, z: 1.1, size: 0.22 * sin(u * .pi), alpha: 1 - u, rot: u * 2))
            }
        }
        // heart pop at the end, in the middle between the faces
        DB.heart(&s, t, at: 4.55, life: 0.9, anchor: .root, x: d * 0.5, y: 2.2, size: 0.45, drift: 0.5, sway: 0.03)
        DB.heart(&s, t, at: 4.7, life: 0.9, anchor: .root, x: d * 0.5 - 0.25, y: 2.0, size: 0.25, drift: 0.5)
        DB.heart(&s, t, at: 4.78, life: 0.9, anchor: .root, x: d * 0.5 + 0.28, y: 2.05, size: 0.22, drift: 0.5)
        p.sprites = s
        return p
    }

    static func herPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.5)
        p.rootX = x(t)
        p.rootYaw = 0.4 * on; p.headYaw = 0.25 * on; p.gazeX = 0.5 * on
        let hold = DB.pulse(t, 0.3, 0.7, 4.4)
        p.flipperRaiseL = 0.5 * hold; p.flipperSwingL = 0.9 * hold
        // bouncy: waits on her toes, bounces every lick of his
        p.rootY = 0.015 * hold * (1 - cos(t * 9)) + 0.04 * (lick(t, 1.2) + lick(t, 2.5))
        p.headRoll = 0.12 * hold * sin(t * 2.2)
        p.rootRoll = -0.03 * hold
        for c in [1.9, 3.0] {
            let l = lick(t, c)
            p.headPitch += 0.32 * l
            p.bodyLean += 0.05 * l
            p.squash += -0.05 * l + 0.05 * DB.pulse(t, c + 0.2, c + 0.3, c + 0.55)
            p.beakOpen += 0.15 * DB.pulse(t, c - 0.1, c - 0.02, c + 0.1)
            p.happyEyes = max(p.happyEyes, 0.6 * DB.pulse(t, c + 0.1, c + 0.3, c + 0.7))
            p.rootY += 0.05 * DB.arc(t, c + 0.15, c + 0.45)
        }
        // smear: freezes, eyes wide, then scrunches while he wipes
        let fr = DB.pulse(t, 3.1, 3.2, 3.8)
        p.eyeOpen = 1 + 0.1 * fr
        p.headPitch += -0.08 * fr
        p.squash += 0.05 * DB.pulse(t, 3.1, 3.18, 3.3)
        p.gazeY -= 0.4 * fr
        let wipe = DB.pulse(t, 3.75, 3.9, 4.45)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.75 * wipe)
        p.headRoll += -0.22 * wipe + 0.06 * wipe * sin(t * 18)
        p.squash += -0.04 * wipe
        p.rootX += -0.03 * wipe
        // delighted after
        p.happyEyes = max(p.happyEyes, 0.95 * DB.pulse(t, 4.4, 4.55, 5.0))
        p.rootY += 0.12 * DB.arc(t, 4.5, 4.9)
        p.squash += 0.08 * DB.pulse(t, 4.45, 4.55, 4.75) - 0.06 * DB.pulse(t, 4.35, 4.42, 4.5)
        p.flipperRaiseL += 0.5 * DB.pulse(t, 4.4, 4.6, 4.9); p.flipperRaiseR += 0.9 * DB.pulse(t, 4.4, 4.6, 4.9)

        var s: [ReactionSprite] = []
        // smear on the beak: pops on at 3.1, wiped off at 3.95
        let sm = DB.pop(t, 3.05, 0.2) * (1 - Ease.smooth(t, 3.85, 4.05))
        if sm > 0.01 {
            s.append(CosyKit.spr(.splat, .head, x: 0.34, y: -0.1, z: 0.75, size: 0.2 * sm, tint: SIMD3(1, 0.95, 0.97)))
        }
        p.sprites = s
        return p
    }
}

// MARK: - 3. feed fish

enum DuduFeedFish: CosyDuo {
    static let base = "dudu-feed-fish"
    static let title = "Dudu: feed fish"
    static let duration = 6.0

    static func herX(_ t: Double) -> Double { 0.2 * DB.pulse(t, 0.1, 0.6, 5.0) * (1 - Ease.smooth(t, 5.0, 5.9)) }
    static func hisX(_ t: Double) -> Double { 0.14 * DB.pulse(t, 0.4, 1.0, 5.0) * (1 - Ease.smooth(t, 5.0, 5.9)) }

    static func pose(him: Bool, t: Double) -> ReactionPose { him ? hisPose(t) : herPose(t) }

    static func hisPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.5)
        p.rootX = hisX(t)
        p.rootYaw = 0.35 * on; p.headYaw = 0.25 * on; p.gazeX = 0.5 * on
        // notices the fish: eyes wide, head tilts, hesitates (held beat)
        let notice = DB.pulse(t, 0.7, 0.85, 1.4)
        p.eyeOpen = 1 + 0.15 * DB.pulse(t, 0.7, 0.8, 1.3)
        p.squash = 0.08 * DB.pulse(t, 0.7, 0.8, 1.0)
        p.headRoll = 0.28 * DB.pulse(t, 0.95, 1.1, 1.45)
        p.gazeY = -0.2 * notice
        // wind-up then big gulp
        let wind = DB.pulse(t, 1.3, 1.55, 1.7)
        p.headPitch = -0.12 * wind
        p.squash += -0.06 * wind
        p.bodyLean = -0.05 * wind
        let gulp = DB.pulse(t, 1.65, 1.8, 2.3)
        p.headPitch += 0.28 * gulp
        p.bodyLean += 0.1 * gulp
        p.beakOpen = 0.42 * DB.pulse(t, 1.55, 1.75, 1.95) + 0.03 * DB.pulse(t, 1.95, 2.0, 2.3)
        p.squash += 0.12 * DB.pulse(t, 1.7, 1.78, 1.95) - 0.06 * DB.pulse(t, 1.95, 2.05, 2.2)
        // the throat gulp, a bump going down twice
        p.squash += 0.04 * DB.pulse(t, 2.05, 2.15, 2.3) + 0.04 * DB.pulse(t, 2.3, 2.4, 2.55)
        // happy wiggle
        let wig = DB.pulse(t, 2.1, 2.3, 3.1)
        p.happyEyes = 1.0 * DB.pulse(t, 2.0, 2.2, 5.5)
        p.rootRoll = 0.13 * wig * sin(t * 20)
        p.rootY += 0.03 * wig * (1 - cos(t * 20))
        p.flipperRaiseL = 0.9 * wig * (0.6 + 0.4 * sin(t * 20)); p.flipperRaiseR = 0.9 * wig * (0.6 - 0.4 * sin(t * 20))
        p.headRoll += 0.1 * wig * sin(t * 20 + 1)
        // pulls a fish from behind, presents it with a small bow
        let bk = DB.pulse(t, 3.0, 3.2, 3.4)
        p.squash += -0.07 * bk + 0.07 * DB.pulse(t, 3.4, 3.5, 3.7)
        p.bodyLean += -0.04 * bk + 0.18 * DB.settle(t, 3.4, f: 2.2, d: 6) * (1 - Ease.smooth(t, 4.9, 5.4))
        let off = DB.settle(t, 3.4, f: 2.2, d: 6) * (1 - Ease.smooth(t, 4.9, 5.4))
        p.flipperRaiseL += 0.55 * off; p.flipperSwingL += 0.95 * off
        p.headPitch += 0.1 * off
        p.rootX += 0.1 * DB.pulse(t, 3.3, 3.6, 5.0) * 1.0
        p.happyEyes = max(p.happyEyes, 1.0 * DB.pulse(t, 3.4, 3.6, 5.5))
        // proud little hop at the end
        p.rootY += 0.1 * DB.arc(t, 5.05, 5.45)
        p.flipperRaiseR += 0.8 * DB.pulse(t, 4.9, 5.1, 5.5)
        p.squash += 0.06 * DB.pulse(t, 5.05, 5.2, 5.45)

        var s: [ReactionSprite] = []
        let d1 = DB.G - herX(t) - hisX(t)
        // fish 1: held out by her, rises to his beak and is gulped
        if t < 2.1 {
            let appear = DB.pop(t, 0.3, 0.3)
            let near = Ease.smooth(t, 1.25, 1.65)
            let fx = (d1 - 0.42) + (0.5 - (d1 - 0.42)) * near
            let fy = 0.95 + 0.7 * near
            let eaten = 1 - Ease.smooth(t, 1.78, 2.02)
            let wig = 0.2 * sin(t * 13) * (1 - near)
            s.append(CosyKit.spr(.fish, x: fx, y: fy + 0.03 * sin(t * 8), z: 1.0, size: 0.5 * appear * eaten, rot: 0.15 + wig))
        }
        DB.heart(&s, t, at: 2.4, life: 1.0, anchor: .head, x: 0.3, y: 0.7, size: 0.22)
        DB.heart(&s, t, at: 2.65, life: 1.0, anchor: .head, x: -0.3, y: 0.7, size: 0.25)
        // fish 2: his gift to her, she nibbles it down to a bone
        if t >= 3.2 {
            let hand = (0.62, 0.95)
            let toHer = Ease.smooth(t, 3.55, 3.9)
            let d2 = DB.G - herX(t) - hisX(t)
            let fx = hand.0 + (d2 - 0.55 - hand.0) * toHer
            let appear = DB.pop(t, 3.25, 0.25)
            let nib = 1.0 - 0.28 * Ease.smooth(t, 4.0, 4.1) - 0.28 * Ease.smooth(t, 4.35, 4.45) - 0.26 * Ease.smooth(t, 4.7, 4.8)
            let bone = Ease.smooth(t, 4.8, 4.9)
            s.append(CosyKit.spr(.fish, x: fx, y: 1.0 + 0.04 * sin(t * 6), z: 1.0, size: 0.5 * appear * nib * (1 - bone), rot: 0.15 + 0.1 * sin(t * 11) * (1 - toHer)))
            if bone > 0.01 {
                s.append(CosyKit.spr(.fishBone, x: fx, y: 1.0 + 0.04 * sin(t * 6), z: 1.0, size: 0.4 * bone * (1 - Ease.smooth(t, 5.4, 5.8)), alpha: 1 - Ease.smooth(t, 5.4, 5.8), rot: 0.15))
            }
        }
        DB.heart(&s, t, at: 4.95, life: 1.0, anchor: .root, x: DB.G / 2 - hisX(t) - herX(t) * 0.5, y: 2.3, size: 0.4, drift: 0.5)
        DB.heart(&s, t, at: 5.1, life: 1.0, anchor: .root, x: DB.G / 2 - 0.25, y: 2.1, size: 0.22, drift: 0.5)
        p.sprites = s
        return p
    }

    static func herPose(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.5)
        p.rootX = herX(t)
        p.rootYaw = 0.35 * on; p.headYaw = 0.25 * on; p.gazeX = 0.5 * on
        // offering: bouncy, proud, flipper out
        let of = DB.pulse(t, 0.2, 0.5, 1.9)
        p.flipperRaiseL = 0.8 * of; p.flipperSwingL = 0.9 * of
        p.rootY = 0.03 * DB.arc(t, 0.2, 0.5) + 0.012 * of * (1 - cos(t * 8))
        p.headRoll = -0.1 * of + 0.06 * of * sin(t * 3)
        p.happyEyes = 0.6 * DB.pulse(t, 0.3, 0.6, 1.5)
        // watching him gulp: both flippers clap, hops
        let cl = DB.pulse(t, 1.9, 2.0, 3.0)
        p.flipperRaiseL += 0.5 * cl * (0.5 + 0.5 * sin(t * 25)); p.flipperRaiseR += 0.7 * cl * (0.5 - 0.5 * sin(t * 25))
        p.flipperSwingL += 0.8 * cl; p.flipperSwingR += 0.8 * cl
        p.rootY += 0.07 * cl * (1 - cos(t * 14)) * 0.5
        p.happyEyes = max(p.happyEyes, 0.95 * DB.pulse(t, 1.95, 2.1, 3.1))
        p.squash += 0.04 * cl * sin(t * 14)
        // surprised, a little shy
        let sur = DB.pulse(t, 3.3, 3.45, 3.75)
        p.eyeOpen = 1 + 0.15 * sur
        p.squash += 0.1 * DB.pulse(t, 3.3, 3.42, 3.7)
        p.flipperRaiseL += 0.5 * sur; p.flipperSwingL += 0.9 * sur; p.flipperRaiseR += 0.5 * sur; p.flipperSwingR += 0.9 * sur
        p.beakOpen += 0.1 * sur
        // delicate nibbles: small bites, head dips, pinky flipper up
        let nb = DB.pulse(t, 3.85, 3.95, 4.9)
        p.headPitch = 0.18 * nb
        p.bodyLean += 0.05 * nb
        p.rootX += 0.05 * nb
        p.flipperRaiseR += 0.7 * nb; p.flipperSwingR += -0.3 * nb
        p.flipperRaiseL += 0.45 * nb; p.flipperSwingL += 0.9 * nb
        for c in [4.0, 4.35, 4.7] {
            let b = DB.pulse(t, c - 0.12, c, c + 0.12)
            p.headPitch += 0.1 * b
            p.beakOpen += 0.06 * b
            p.squash += -0.025 * b
        }
        p.happyEyes = max(p.happyEyes, 0.95 * DB.pulse(t, 3.9, 4.1, 5.5))
        p.headRoll += -0.15 * nb
        // joy: wiggle and hop with him
        let joy = DB.pulse(t, 4.9, 5.05, 5.5)
        p.rootRoll = 0.08 * joy * sin(t * 16)
        p.rootY += 0.13 * DB.arc(t, 5.05, 5.5)
        p.squash += 0.07 * DB.pulse(t, 5.05, 5.2, 5.45) - 0.05 * DB.pulse(t, 4.95, 5.0, 5.05)
        p.flipperRaiseL += 0.7 * joy; p.flipperRaiseR += 0.7 * joy
        p.sprites = []
        return p
    }
}

// MARK: - 4. share a scarf

enum DuduShareScarf: CosyDuo {
    static let base = "dudu-share-scarf"
    static let title = "Dudu: share scarf"
    static let duration = 5.6

    static func x(_ t: Double) -> Double { 0.3 * Ease.smooth(t, 0.55, 1.2) * (1 - Ease.smooth(t, 4.95, 5.55)) }

    static func pose(him: Bool, t: Double) -> ReactionPose { shared(him: him, t: t) }

    static func shared(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = CosyKit.on(t, duration, 0.3)
        let sgn = him ? 1.0 : -1.0   // her frame is mirrored: negate roll to sway the same way on screen
        let dl = him ? 0.0 : 0.12     // she is a bit more bouncy / a touch late
        // shivering alone then together
        let cold = DB.pulse(t, 0.0, 0.15, 2.2)
        let sh = sin(t * 46 + (him ? 0 : 1.3))
        p.rootX = x(t) + 0.01 * cold * sh
        p.squash = -0.05 * cold + 0.015 * cold * sh
        p.flipperRaiseL = -0.4 * cold; p.flipperRaiseR = -0.4 * cold
        p.flipperSwingL = 0.9 * cold; p.flipperSwingR = 0.9 * cold    // hugging themselves
        p.headPitch = 0.12 * cold
        p.eyeOpen = 1 - 0.25 * cold
        p.rootYaw = 0.25 * on * Ease.smooth(t, 0.3, 1.0)
        // stepping closer: little hop-steps
        let st = DB.arc(t, 0.55 + dl * 0.3, 0.9 + dl * 0.3)
        p.rootY = 0.05 * st
        // scarf lands: a jolt, flippers drop
        let wrap = DB.pulse(t, 1.15, 1.3, 1.6)
        p.squash += 0.06 * wrap
        p.bodyLean += -0.04 * wrap
        // big exhale and melt: shoulders sink, breath puff, relax
        let melt = Ease.smooth(t, 2.2 + dl * 0.3, 2.9)
        p.squash += -0.05 * DB.pulse(t, 2.2, 2.4, 2.8) + 0.03 * DB.pulse(t, 2.8, 2.95, 3.3)
        p.eyeOpen = min(p.eyeOpen, 1) + 0.0
        // snuggle: heads roll toward each other, leaning shoulders in
        let sn = Ease.smooth(t, 2.6, 3.3) * (1 - Ease.smooth(t, 4.8, 5.4))
        p.rootX += 0.04 * sn
        p.rootRoll += -0.07 * sn
        p.headRoll += -0.34 * sn
        p.headYaw += 0.2 * sn
        p.bodyLean += 0.02 * sn
        // look at each other: eyes wide a beat, then happy
        let look = DB.pulse(t, 3.3, 3.45, 3.75)
        p.gazeX += 0.9 * look
        p.eyeOpen += 0.12 * look
        p.happyEyes = 1.0 * DB.pulse(t, 3.7, 3.9, 5.1)
        // slow shared sway
        let sway = DB.pulse(t, 3.0, 3.4, 5.0)
        p.rootRoll += sgn * 0.035 * sway * sin(t * 2.6 + 0.6) * 1.0
        p.squash += 0.02 * sway * sin(t * 5.2 - dl)
        p.flipperRaiseL += 0.0
        _ = melt
        // flippers relax from self-hug
        // blush giggle bounce when hearts come
        p.rootY += 0.04 * DB.arc(t, 3.9 + dl, 4.2 + dl) + 0.03 * DB.arc(t, 4.3 + dl, 4.55 + dl)

        var s: [ReactionSprite] = []
        // shiver lines
        let shv = DB.pulse(t, 0.05, 0.2, 2.1)
        if shv > 0.01 { s.append(CosyKit.spr(.shiverLines, .head, x: 0.0, y: 0.1, z: 0.8, size: 0.7, alpha: shv)) }
        if him {
            // scarf: wraps both necks, drawn by him; scales to the distance, flaps once when it lands
            let d = DB.G - 2 * x(t)
            let sc = DB.pop(t, 1.05, 0.4)
            let fall = 0.25 * (1 - Ease.smooth(t, 1.05, 1.45))
            let rot = 0.12 * exp(-4 * max(0, t - 1.15)) * sin(t * 18) + 0.01 * sin(t * 2.4)
            let out = 1 - Ease.smooth(t, 5.1, 5.5)
            s.append(CosyKit.spr(.bigScarf, x: d * 0.5 + 0.0, y: 1.55 - fall + 0.0, z: 1.0, size: (0.95 + 1.15 * d) * sc * out, alpha: out, rot: rot))
        }
        // warm puffs from the beak at the big exhale
        let u = (t - 2.35) / 0.8
        if u > 0 && u < 1 {
            s.append(CosyKit.spr(.puff, .head, x: 0.4, y: -0.1 + 0.2 * u, z: 0.8, size: 0.35 * sin(u * .pi * 0.6 + 0.2), alpha: 0.8 * (1 - u)))
        }
        // hearts rising between them
        for i in 0..<4 {
            DB.heart(&s, t, at: 3.7 + 0.28 * Double(i) + (him ? 0 : 0.14), life: 1.3, anchor: .head, x: 0.35 + 0.12 * Hash.signed(i + (him ? 0 : 9)),
                     y: 0.55, size: 0.2 + 0.07 * Hash.unit(i + 3), drift: 0.9, rot: 0.3 * Hash.signed(i + 2))
        }
        p.sprites = s
        return p
    }
}
