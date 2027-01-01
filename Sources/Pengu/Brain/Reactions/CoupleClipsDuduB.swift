import Foundation
import simd

/// Dudu-Bubu couple scenes, batch B (docs/COUPLE_DUDU_PLAN.md section 5: D5 flower gift, D6 share ice cream, D7 feed fish,
/// D8 share scarf). Rebuilt on BeatKit / ContactKit at the REAL gaps (D5 120 pt, D6 72 pt, D7 90 pt, D8 48 pt; the preview takes px = 2 x pt).
/// Every scene is a `CosyDuo`: "<base>-him" (left pet) and "<base>-her" (right pet, plays the mirrored twin), both written for a partner on the
/// screen RIGHT. Sprite x > 0 is toward the partner. A sprite is only drawn in its own window, so each shared prop is drawn by ONE pet.
/// Content time `u` = BeatKit.hitStop(t): every channel freezes for the hit-stops, `duration` = content + stops.
enum CoupleClipsDuduB {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DuduFlowerGift.self) + CosyKit.duo(DuduShareIceCream.self)
        + CosyKit.duo(DuduFeedFish.self) + CosyKit.duo(DuduShareScarf.self)
}

/// Tiny local helpers (BeatKit does the real timing work).
private enum K {
    /// Smooth keyframes (t, value), smoothstep between neighbours, clamped outside.
    static func key(_ t: Double, _ k: [(Double, Double)]) -> Double {
        guard let f = k.first, let l = k.last else { return 0 }
        if t <= f.0 { return f.1 }
        if t >= l.0 { return l.1 }
        for i in 1..<k.count where t <= k[i].0 {
            let a = k[i - 1], b = k[i]
            return a.1 + (b.1 - a.1) * BeatKit.ramp(t, a.0, b.0)
        }
        return l.1
    }
    static func h(_ t: Double, _ a: Double, _ b: Double, _ r: Double = 0.08) -> Double { BeatKit.hold(t, a, b, ramp: r) }
    static func arc(_ t: Double, _ a: Double, _ b: Double) -> Double { BeatKit.pulse(t, at: a, width: b - a) }
    static func pop(_ t: Double, _ a: Double, _ d: Double = 0.22) -> Double { BeatKit.overshoot(t, a, a + d) }
    static func sn(_ t: Double, _ hz: Double, _ ph: Double = 0) -> Double { sin(2 * .pi * hz * t + ph) }
    static func spr(_ k: SpriteKind, _ a: SpriteAnchor = .root, x: Double, y: Double, z: Double = 1.0, size: Double,
                    alpha: Double = 1, rot: Double = 0, front: Bool = true) -> ReactionSprite {
        CosyKit.spr(k, a, x: x, y: y, z: z, size: size, alpha: alpha, rot: rot, front: front)
    }
}

// MARK: - D5 flower gift (gap 120 pt)

enum DuduFlowerGift: CosyDuo {
    static let base = "dudu-flower-gift"
    static let title = "Dudu: flower gift"
    static let hits: [(at: Double, stop: Double)] = [(0.90, 0.08), (2.32, 0.08)]
    static let content = 3.10
    static var duration: Double { content + BeatKit.totalStop(hits) }
    static let G = 2.58                      // 240 px between the pet centres, model units

    static func hisX(_ u: Double) -> Double { K.key(u, [(0, 0), (0.5, 0.3), (2.6, 0.3), (3.05, 0)]) }
    static func herX(_ u: Double) -> Double { K.key(u, [(0, 0), (1.05, 0), (1.55, 0.3), (2.0, 0.3), (2.32, 0.6), (2.45, 0.6), (2.8, 0.3), (3.08, 0)]) }
    static func dist(_ u: Double) -> Double { G - hisX(u) - herX(u) }
    static let handover = 1.95
    /// Him in front until she dives in for the kiss.
    static func himFront(_ u: Double) -> Bool { u < 2.2 || u > 2.62 }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = him ? hisPose(u) : herPose(u)
        p.inFront = him ? himFront(u) : !himFront(u)
        return p
    }

    static func hisPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = hisX(u)
        // 0.0 to 0.8 shy shuffle in, flower hidden behind his back, worried brows, blush
        let shy = K.h(u, 0, 0.82, 0.12)
        p.rootY = 0.06 * (K.arc(u, 0.04, 0.27) + K.arc(u, 0.27, 0.5)) + 0.02 * shy * (1 - cos(u * 14))
        p.rootRoll = -0.08 * shy * K.sn(u, 2.2)
        p.headPitch = 0.14 * shy; p.gazeX = 0.5 * shy; p.headYaw = 0.2 * shy
        p.blush = 0.55 * shy; p.browL = -0.45 * shy; p.browR = -0.45 * shy
        let hide = K.h(u, 0, 0.7, 0.12)
        p.flipperSwingL = 0.7 * hide; p.flipperSwingR = 0.6 * hide
        // 0.55 to 0.9 anticipation: pulls in, then the reveal (hit-stop at 0.9)
        let an = BeatKit.anticipate(u, at: 0.9, pull: 0.2, snap: 0.07)
        let pull = max(0, -an)
        p.bodyLean -= 0.14 * pull; p.squash -= 0.07 * pull; p.headPitch -= 0.1 * pull
        // 0.9 to 2.0 holds the flower out toward her, turned toward her, hopeful and trembling
        let rev = K.h(u, 0.8, 1.9, 0.1)
        p = p.adding(ContactKit.turnToward(rev, yaw: 0.3))
        p.rootYaw += 0.25 * BeatKit.ramp(u, 0.8, 0.9) * (1 - BeatKit.ramp(u, 0.92, 1.3))   // the turn peaks at 0.55 on the reveal
        p.flipperRaiseL += 1.05 * rev; p.flipperSwingL -= 0.45 * rev
        p.bodyLean += 0.16 * rev + 0.05 * BeatKit.wobble(u, at: 0.9)
        p.headPitch += 0.1 * rev
        p.browL = -0.45 * shy + 0.3 * rev; p.browR = -0.45 * shy + 0.3 * rev
        p.eyeOpen *= 1 + 0.1 * K.h(u, 0.9, 1.5, 0.1)
        p.rootX += 0.008 * K.h(u, 1.0, 1.95, 0.1) * K.sn(u, 7)
        p.squash += 0.08 * BeatKit.hit(u, at: 0.9, stop: 0, decay: 0.2)
        // 1.95 to 2.4 she takes it: he gets nervous, blush up
        p.blush = max(p.blush, 0.8 * K.h(u, 1.8, 3.0, 0.2))
        let nerv = K.h(u, 1.95, 2.42, 0.1)
        p.browL -= 0.4 * nerv; p.browR -= 0.4 * nerv; p.gazeX += 0.3 * nerv
        // the kiss lands at 2.32, he feels it 0.10 s later: stunned pop, squeeze, pushed back, blush full
        let r = u - BeatKit.reactionDelay
        let k = BeatKit.hold(r, 2.32, 2.95, ramp: 0.05)
        p.squeeze = 0.6 * K.h(r, 2.32, 2.7, 0.06)
        p.blush = max(p.blush, k)
        p.headRoll += 0.3 * BeatKit.settle(r, at: 2.32, hz: 2.6, damp: 5)
        p.rootRoll += 0.1 * BeatKit.settle(r, at: 2.32, hz: 2.6, damp: 5)
        p.squash += 0.1 * BeatKit.hit(r, at: 2.32, stop: 0.05, decay: 0.12) - 0.05 * K.h(r, 2.45, 2.7, 0.1)
        p.rootYaw += 0.3 * K.h(u, 2.3, 2.95, 0.1)
        // 2.7 to 3.05 rubs the back of his head, goofy grin; ends flat
        let rub = K.h(u, 2.65, 2.97, 0.1)
        p.flipperRaiseR += 1.35 * rub; p.flipperSwingR += 0.3 * rub * K.sn(u, 5)
        p.happyEyes = max(p.happyEyes, 0.95 * K.h(u, 2.62, 2.98, 0.1))
        p.headRoll += 0.1 * rub * K.sn(u, 3)

        var s: [ReactionSprite] = []
        // the flower: peeking over his shoulder, then revealed and held out, then drifting toward her hand
        if u < handover {
            let reach = dist(handover) - 0.83
            let fx = K.key(u, [(0.8, -0.4), (0.9, 1.15), (1.25, 1.15), (handover, reach)])
            let pop = K.pop(u, 0.8, 0.13)
            let behind = 1 - BeatKit.ramp(u, 0.79, 0.84)
            if behind > 0.01 {
                s.append(K.spr(.flower, x: -0.45 + 0.04 * K.sn(u, 1.4) * 1, y: 1.25 + 0.04 * K.sn(u, 2.2), z: -0.6, size: 0.6 * behind,
                               alpha: behind, rot: 0.35 + 0.08 * K.sn(u, 1.8), front: false))
            }
            if u >= 0.8 {
                s.append(K.spr(.flower, x: fx, y: 1.2 + 0.03 * K.sn(u, 2.2), z: 1.0, size: 1.1 * pop, rot: -0.15 + 0.07 * K.sn(u, 2.5)))
            }
        }
        // one small heart pops over his head right after the kiss
        let hu = (r - 2.34) / 0.9
        if hu > 0 && hu < 1 {
            s.append(K.spr(.heartSmall, .head, x: 0.2, y: 0.8 + 0.4 * hu, z: 0.9, size: 0.2 * K.pop(r, 2.34, 0.2), alpha: 1 - BeatKit.ramp(hu, 0.55, 1)))
        }
        p.sprites = s
        return p
    }

    static func herPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = herX(u)
        // 0 to 1.0 unaware: looks the other way, bounces while humming
        let idle = K.h(u, 0, 1.0, 0.15)
        p.rootY = 0.03 * idle * (1 - cos(u * 8))
        p.headRoll = 0.08 * idle * K.sn(u, 0.4, 1); p.gazeX = -0.3 * idle; p.headYaw = -0.15 * idle
        p.rootRoll = 0.03 * idle * K.sn(u, 0.65)
        // 1.0 gasp (0.10 after the reveal): wide eyes, brows up, flippers to the beak, a little jump
        let r = u - BeatKit.reactionDelay
        let gasp = K.h(r, 0.9, 1.65, 0.07)
        p.browLift = 0.8 * gasp; p.browL = -0.3 * gasp; p.browR = -0.3 * gasp; p.eyeOpen *= 1 + 0.15 * K.h(r, 0.9, 1.4, 0.07)
        p.beakOpen = 0.22 * K.h(r, 0.9, 1.25, 0.06)
        p.flipperRaiseL += 0.5 * gasp; p.flipperRaiseR += 0.5 * gasp
        p.flipperSwingL -= 0.8 * gasp; p.flipperSwingR -= 0.8 * gasp
        p.gazeX += 0.7 * gasp; p.headYaw += 0.3 * gasp
        p.squash += 0.14 * K.h(r, 0.9, 1.1, 0.05) - 0.05 * K.h(r, 1.1, 1.3, 0.08)
        p.rootY += 0.1 * K.arc(r, 0.9, 1.2)
        p.rootYaw += 0.4 * K.h(r, 0.95, 2.9, 0.2)
        // 1.3 to 1.8 sniffs the flower: leans in, three small dips, eyes go to lines, blush ramps
        let lean = K.h(u, 1.3, 2.0, 0.15)
        let dips = max(0, sin(2 * .pi * 3.2 * (u - 1.3))) * K.h(u, 1.3, 1.85, 0.05)
        p.bodyLean += 0.1 * lean; p.headPitch += 0.22 * lean + 0.1 * dips
        p.squash -= 0.04 * dips
        p.lineEyes = 0.6 * K.h(u, 1.4, 1.95, 0.12)
        p.blush = 1.0 * BeatKit.ramp(u, 1.1, 1.9) * (1 - BeatKit.ramp(u, 2.9, 3.08))
        p.browLift = max(0, p.browLift - 0.5 * lean)
        // 1.75 to 2.05 takes the flower with her partner-side flipper
        let take = K.h(u, 1.7, 2.9, 0.15)
        p.flipperRaiseL += 0.9 * take; p.flipperSwingL -= 0.5 * take
        // 2.0 to 2.32 crouch, spring, peck at 2.32 (hit-stop), land; she turns her whole body to him
        let cr = K.h(u, 2.02, 2.14, 0.08)
        p.squash -= 0.14 * cr; p.squash += 0.12 * K.h(u, 2.14, 2.26, 0.05)
        let air = K.arc(u, 2.14, 2.58)
        p.rootY += 0.13 * air
        let kiss = K.h(u, 2.2, 2.55, 0.06)
        p = p.adding(ContactKit.turnToward(kiss, yaw: 0.6))
        p.headRoll -= 0.35 * kiss; p.headPitch += 0.12 * kiss
        p.bodyLean += 0.1 * air
        p.flipperRaiseR += 0.5 * air
        p.feetLiftR += 0.14 * K.arc(u, 2.3, 2.75)        // the classic leg pop
        p.squash -= 0.06 * K.arc(u, 2.5, 2.7)
        // 2.5 to 3.05 giggles, flower held under her beak with closed eyes, sways, settles
        let post = K.h(u, 2.5, 2.96, 0.1)
        p.happyEyes = 0.95 * K.h(u, 2.45, 2.78, 0.08)
        p.lineEyes = max(p.lineEyes, 0.7 * K.h(u, 2.7, 2.98, 0.1))
        p.rootRoll += 0.06 * post * K.sn(u, 3.2); p.headRoll -= 0.15 * post
        p.squash += 0.03 * post * K.sn(u, 8)
        p.flipperRaiseL += 0.25 * post

        var s: [ReactionSprite] = []
        // from the hand-over on she holds the flower (drawn by her only, no double): hand, then under her beak
        if u >= handover {
            let hold = BeatKit.ramp(u, handover, handover + 0.3)
            let near = K.h(u, 2.55, 3.1, 0.2)
            let fx = 0.83 + (0.55 - 0.83) * hold - 0.12 * near
            let fy = 1.2 + (1.1 - 1.2) * hold + 0.55 * near
            let out = 1 - BeatKit.ramp(u, 2.95, 3.1)
            s.append(K.spr(.flower, x: fx, y: fy + 0.02 * K.sn(u, 3), z: 1.0, size: 0.95 * out * (1 - 0.1 * hold), alpha: out, rot: -0.15 + 0.25 * near))
        }
        p.sprites = s
        return p
    }
}

// MARK: - D6 share ice cream (gap 72 pt)

enum DuduShareIceCream: CosyDuo {
    static let base = "dudu-share-icecream"
    static let title = "Dudu: share ice cream"
    static let hits: [(at: Double, stop: Double)] = [(1.30, 0.08), (2.55, 0.08)]
    static let content = 3.15
    static var duration: Double { content + BeatKit.totalStop(hits) }
    static let G = 1.61                      // 150 px

    // both step APART first (at 150 px the bodies overlap), lean in to lick, then lunge together for the bump
    static func hisX(_ u: Double) -> Double {
        K.key(u, [(0, 0), (0.35, -0.28), (2.2, -0.28), (2.55, -0.06), (2.75, -0.06), (3.1, 0)]) + 0.32 * lick(u, 1.30) + 0.34 * K.h(u, 1.8, 2.28, 0.1)
    }
    static func herX(_ u: Double) -> Double {
        K.key(u, [(0, 0), (0.35, -0.28), (2.2, -0.28), (2.55, -0.06), (2.75, -0.06), (3.1, 0)]) + 0.32 * lick(u, 0.85) + 0.12 * K.h(u, 1.8, 2.28, 0.1)
    }
    static func dist(_ u: Double) -> Double { G - hisX(u) - herX(u) }
    static func himFront(_ u: Double) -> Bool { true }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = him ? hisPose(u) : herPose(u)
        p.inFront = him ? himFront(u) : !himFront(u)
        return p
    }

    /// Dip of a licker's head, 0...1 around centre c.
    static func lick(_ u: Double, _ c: Double) -> Double { K.h(u, c - 0.2, c, 0.08) * (1 - BeatKit.ramp(u, c, c + 0.22)) }

    static func hisPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = hisX(u)
        // 0 to 0.5 the cone appears: he holds it with the partner-side flipper, eyes wide, brows up
        let hold = K.h(u, 0.15, 2.95, 0.2)
        p = p.adding(ContactKit.turnToward(K.h(u, 0.1, 3.0, 0.25), yaw: 0.4))
        p.flipperRaiseL += 0.7 * hold; p.flipperSwingL -= 0.55 * hold
        let see = K.h(u, 0.05, 0.9, 0.12)
        p.eyeOpen *= 1 + 0.13 * see; p.browLift = 0.6 * see; p.gazeY = -0.2 * see
        p.rootY = 0.03 * K.arc(u, 0.05, 0.4)
        // 0.45 to 1.1 she licks first, he waits like a puppy (brows sad, tiny hop on her lick)
        let wait = K.h(u, 0.55, 1.05, 0.1)
        p.browL -= 0.45 * wait; p.browR -= 0.45 * wait
        p.rootY += 0.03 * lick(u, 0.85)
        p.headRoll += 0.12 * wait * K.sn(u, 1.2)
        // 1.0 to 1.3 anticipation, lick at 1.30 (hit-stop: the cone swings into her beak)
        let an = BeatKit.anticipate(u, at: 1.30, pull: 0.16, snap: 0.06)
        let pull = max(0, -an)
        p.headPitch -= 0.14 * pull; p.bodyLean -= 0.06 * pull; p.squash -= 0.05 * pull
        p.headPitch += 0.32 * lick(u, 1.30) * 1.0
        p.beakOpen += 0.16 * K.h(u, 1.2, 1.3, 0.05)
        p.tongue = 0.8 * K.h(u, 1.24, 1.42, 0.05)
        p.rootYaw += 0.12 * K.h(u, 1.2, 1.8, 0.1)
        // 1.45 to 2.0 giggles at the smear (squash shake, happy eyes, beak open), 1.75 to 2.3 wipes it off her beak
        let gig = K.h(u, 1.42, 2.05, 0.08)
        p.squash += 0.045 * gig * K.sn(u, 9) + 0.04 * BeatKit.hit(u, at: 1.38, stop: 0, decay: 0.12)
        p.happyEyes = 1.0 * K.h(u, 1.45, 2.3, 0.1) * (1 - K.h(u, 2.2, 2.5, 0.1))
        p.beakOpen += 0.14 * gig
        p.rootRoll += 0.04 * gig * K.sn(u, 8)
        let wipe = K.h(u, 1.8, 2.28, 0.1)
        p = p.adding(ContactKit.reachHead(partnerHeight: 0, wipe))
        p.tongue = max(p.tongue, 0.9 * K.h(u, 1.95, 2.18, 0.05)); p.beakOpen += 0.12 * K.h(u, 1.92, 2.2, 0.05)
        p.rootX -= 0.34 * wipe                                       // already counted in hisX
        p.flipperSwingL += 0.3 * wipe * K.sn(u, 5.5)
        // 2.2 to 2.55 both lean back, then lunge at the cone: heads bump (hit-stop 2.55)
        let an2 = BeatKit.anticipate(u, at: 2.55, pull: 0.2, snap: 0.07)
        let pull2 = max(0, -an2)
        p.bodyLean -= 0.1 * pull2; p.squash -= 0.05 * pull2; p.rootRoll += 0.1 * pull2
        let bump = K.h(u, 2.5, 2.9, 0.06)
        p.rootRoll -= 0.08 * bump; p.headRoll -= 0.14 * bump
        p.headPitch += 0.05 * K.h(u, 2.46, 2.6, 0.06)
        p.beakOpen += 0.18 * K.h(u, 2.42, 2.56, 0.05)
        p.tongue = max(p.tongue, 0.7 * K.h(u, 2.44, 2.58, 0.05))
        // 2.6 to 3.1 shared laugh, cheeks together, then neutral
        let r = u - BeatKit.reactionDelay * 0.5
        p.squeeze = 0.5 * K.h(r, 2.55, 2.85, 0.06)
        p.blush = 0.8 * K.h(u, 2.2, 3.0, 0.2)
        p.happyEyes = max(p.happyEyes, 1.0 * K.h(u, 2.82, 3.03, 0.06))
        p.squash += 0.05 * K.h(u, 2.6, 2.95, 0.06) * K.sn(u, 9)

        var s: [ReactionSprite] = []
        // the cone: drawn by him only, held between the two pets; it leans away from each licker and is bitten away at the end
        let cx = dist(u) / 2
        let appear = K.pop(u, 0.05, 0.3)
        let eat = 1 - BeatKit.ramp(u, 2.95, 3.1)
        var rot = 0.04 * K.sn(u, 1.1)
        var shift = 0.0
        rot += 0.2 * lick(u, 0.85) * BeatKit.ramp(u, 0.6, 0.7)             // she licks, it tips away from her
        // his lick (1.30): the cone swings right into her beak and stays there while she freezes
        let smoosh = K.h(u, 1.24, 1.5, 0.05)
        let low = K.h(u, 1.75, 2.3, 0.12)                          // she holds it low while he wipes
        rot -= 0.3 * smoosh; shift += 0.45 * smoosh + 0.5 * low
        let bumpc = K.h(u, 2.5, 2.95, 0.06)
        let sq = 1 - 0.1 * K.h(u, 2.55, 2.75, 0.04)
        s.append(K.spr(.iceCream, x: cx + shift, y: 1.2 + 0.02 * K.sn(u, 2.4) + 0.06 * bumpc - 0.25 * low, z: 1.0, size: 1.3 * appear * eat * sq, alpha: eat, rot: rot))
        // one small heart at the shared laugh
        let hu = (u - 2.7) / 0.7
        if hu > 0 && hu < 1 {
            s.append(K.spr(.heartSmall, .root, x: dist(u) / 2, y: 2.6 + 0.3 * hu, z: 0.9, size: 0.2 * K.pop(u, 2.7, 0.2), alpha: 1 - BeatKit.ramp(hu, 0.5, 1)))
        }
        p.sprites = s
        return p
    }

    static func herPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = herX(u)
        // 0 to 0.5 holds the cone too, wide eyes, bouncy on her toes
        let hold = K.h(u, 0.15, 2.95, 0.2)
        p = p.adding(ContactKit.turnToward(K.h(u, 0.1, 3.0, 0.25), yaw: 0.4))
        p.flipperRaiseL += 0.7 * hold; p.flipperSwingL -= 0.55 * hold
        let see = K.h(u, 0.05, 0.85, 0.12)
        p.eyeOpen *= 1 + 0.13 * see; p.browLift = 0.6 * see; p.gazeY = -0.2 * see
        p.rootY = 0.015 * hold * (1 - cos(u * 9)) * K.h(u, 0, 1.2, 0.1) + 0.04 * K.arc(u, 0.05, 0.4)
        // 0.55 to 1.05 she licks first: windup, dip, tongue; happy
        let an0 = BeatKit.anticipate(u, at: 0.85, pull: 0.14, snap: 0.06)
        let pull0 = max(0, -an0) * K.h(u, 0, 0.95, 0.02)
        p.headPitch -= 0.12 * pull0; p.squash -= 0.05 * pull0
        p.headPitch += 0.34 * lick(u, 0.85)
        p.tongue = 0.85 * K.h(u, 0.8, 1.0, 0.05)
        p.happyEyes = 0.7 * K.h(u, 0.88, 1.2, 0.1)
        p.rootY += 0.06 * K.arc(u, 1.0, 1.3) * 0   // she has the dab coming, stays put
        // 1.30 the cone smashes into her beak (he reacts none, she 0.10 later): freezes, cross-eyed, lids down
        let r = u - BeatKit.reactionDelay
        let fr = K.h(r, 1.30, 1.85, 0.06)
        p.gazeY -= 0.9 * fr; p.eyeOpen *= 1 + 0.06 * fr; p.browL -= 0.1 * fr; p.browR -= 0.1 * fr
        p.browLift -= 0.3 * fr
        p.squash += 0.07 * BeatKit.hit(r, at: 1.30, stop: 0.05, decay: 0.1)
        p.headPitch -= 0.1 * fr; p.headRoll += 0.06 * fr * K.sn(u, 3)
        p.beakOpen += 0.06 * K.h(r, 1.30, 1.5, 0.05)
        // 1.75 to 2.3 he wipes: she scrunches (eyes to lines), blush 0.7, leans her head into the wipe
        let wipe = K.h(u, 1.8, 2.28, 0.1)
        p.lineEyes = 0.85 * wipe; p.blush = 0.8 * K.h(u, 1.7, 3.0, 0.2)
        p.headRoll -= 0.22 * wipe; p.headRoll += 0.05 * wipe * K.sn(u, 5.5)
        p.squash -= 0.04 * wipe
        // 2.2 to 2.55 lean back, then lunge: bump (hit-stop 2.55), the bump lands for both at the same time
        let an2 = BeatKit.anticipate(u, at: 2.55, pull: 0.2, snap: 0.07)
        let pull2 = max(0, -an2)
        p.bodyLean -= 0.1 * pull2; p.squash -= 0.05 * pull2; p.rootRoll += 0.1 * pull2
        let bump = K.h(u, 2.5, 2.9, 0.06)
        p.rootRoll -= 0.08 * bump; p.headRoll -= 0.14 * bump
        p.headPitch += 0.05 * K.h(u, 2.46, 2.6, 0.06)
        p.beakOpen += 0.18 * K.h(u, 2.42, 2.56, 0.05)
        p.tongue = max(p.tongue, 0.8 * K.h(u, 2.44, 2.58, 0.05))
        p.squeeze = 0.55 * K.h(u, 2.55, 2.85, 0.06)
        p.happyEyes = max(p.happyEyes, 1.0 * K.h(u, 2.82, 3.03, 0.06))
        p.squash += 0.06 * K.h(u, 2.6, 2.95, 0.06) * K.sn(u, 10)
        p.rootY += 0.08 * K.arc(u, 2.7, 3.0)

        var s: [ReactionSprite] = []
        // the cream dab on her beak: lands at the smash, gets wiped off during his sweep
        let dab = K.pop(u, 1.30, 0.15) * (1 - BeatKit.ramp(u, 1.95, 2.22))
        if dab > 0.01 { s.append(K.spr(.creamDab, .head, x: 0.12, y: -0.1, z: 0.9, size: 0.3 * dab)) }
        p.sprites = s
        return p
    }
}

// MARK: - D7 feed fish (gap 90 pt)

enum DuduFeedFish: CosyDuo {
    static let base = "dudu-feed-fish"
    static let title = "Dudu: feed fish"
    static let hits: [(at: Double, stop: Double)] = [(1.05, 0.08)]
    static let content = 3.25
    static var duration: Double { content + BeatKit.totalStop(hits) }
    static let G = 1.94                      // 180 px

    // the gap is already wide enough to see both: small steps, a lunge at the gulp, a lean toward her while he offers
    static func hisX(_ u: Double) -> Double { K.key(u, [(0, 0), (0.3, -0.25), (2.7, -0.25), (3.2, 0)]) + 0.45 * K.h(u, 0.98, 1.3, 0.06) + 0.25 * K.h(u, 1.9, 2.72, 0.1) }
    static func herX(_ u: Double) -> Double { K.key(u, [(0, 0), (0.3, -0.2), (2.7, -0.2), (3.2, 0)]) + 0.25 * K.h(u, 2.2, 2.72, 0.08) }
    static func dist(_ u: Double) -> Double { G - hisX(u) - herX(u) }
    /// Her in front while she offers; him in front from the gulp on (his fish is drawn in his window).
    static func himFront(_ u: Double) -> Bool { u >= 1.0 }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = him ? hisPose(u) : herPose(u)
        p.inFront = him ? himFront(u) : !himFront(u)
        return p
    }

    static func hisPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = hisX(u)
        // 0 to 0.3 notices the fish: eyes wide, brows up, takes a small step in
        let see = K.h(u, 0.1, 0.5, 0.1)
        p.eyeOpen *= 1 + 0.15 * see; p.browLift = 0.5 * see; p.squash += 0.06 * K.arc(u, 0.1, 0.4)
        p = p.adding(ContactKit.turnToward(K.h(u, 0.15, 1.5, 0.2), yaw: 0.45))
        // 0.3 to 0.85 hesitates: worried brows, head tilt, eyes bounce fish to her to fish
        let hes = K.h(u, 0.35, 0.9, 0.1)
        p.browL -= 0.5 * hes; p.browR -= 0.5 * hes
        p.headRoll += 0.24 * hes; p.gazeX += 0.25 * hes * K.sn(u, 1.6)
        p.gazeY -= 0.15 * hes
        // 0.85 to 1.05 anticipation: head pulled back, eyes squeezed shut; 1.05 gulp (hit-stop)
        let an = BeatKit.anticipate(u, at: 1.05, pull: 0.14, snap: 0.06)
        let pull = max(0, -an) * K.h(u, 0.4, 1.06, 0.01)
        p.headPitch -= 0.16 * pull; p.squash -= 0.06 * pull; p.bodyLean -= 0.05 * pull
        p.squeeze = 0.8 * K.h(u, 0.9, 1.3, 0.05)
        let gulp = K.h(u, 1.0, 1.25, 0.04)
        p.beakOpen = 1.0 * K.h(u, 0.98, 1.1, 0.03) + 0.0 * gulp
        p.headPitch -= 0.22 * gulp; p.bodyLean += 0.06 * gulp
        p.squash += 0.12 * BeatKit.hit(u, at: 1.05, stop: 0, decay: 0.1)
        p.rootYaw += 0.15 * K.h(u, 1.0, 1.3, 0.05)
        // 1.1 to 1.6 swallow bulge slides down (neck squash wave), eyes to happy, brows up, blush
        p.squash += 0.05 * K.arc(u, 1.12, 1.3) - 0.05 * K.arc(u, 1.3, 1.5) + 0.04 * K.arc(u, 1.5, 1.7)
        p.happyEyes = 1.0 * K.h(u, 1.3, 2.0, 0.08)
        p.browLift += 0.5 * K.h(u, 1.3, 1.9, 0.1); p.blush = 0.5 * K.h(u, 1.3, 3.1, 0.2)
        p.rootY += 0.06 * K.arc(u, 1.3, 1.6)
        // 1.6 to 2.1 reaches behind his back (turns away a touch), then presents the fish with a bow at 2.1
        let bk = K.h(u, 1.45, 1.8, 0.1)
        p.squash -= 0.07 * bk; p.rootYaw -= 0.3 * bk
        p.flipperSwingR += 0.8 * bk; p.flipperRaiseR += 0.3 * bk
        p.happyEyes = max(p.happyEyes, 0) * (1 - 0.5 * bk)
        let off = K.h(u, 1.9, 2.72, 0.1)
        p = p.adding(ContactKit.turnToward(off, yaw: 0.5))
        p.flipperRaiseL += 0.95 * off; p.flipperSwingL -= 0.55 * off
        p.bodyLean += 0.16 * off + 0.05 * BeatKit.wobble(u, at: 1.95)
        p.headPitch += 0.1 * off
        p.squash += 0.07 * K.arc(u, 1.88, 2.1)
        // 2.3 to 3.0 proud while she nibbles (brows soft up, grin); 2.95 tummy pat
        p.happyEyes = max(p.happyEyes, 0.95 * K.h(u, 2.15, 2.75, 0.1))
        p.browLift += 0.3 * K.h(u, 2.1, 2.75, 0.1)
        let pat = K.h(u, 2.72, 3.2, 0.07)
        p = p.adding(ContactKit.turnToward(pat, yaw: 0.45))
        p.flipperRaiseL += 0.1 * pat; p.flipperSwingL -= 1.1 * pat * (1 + 0.15 * K.sn(u, 6))
        p.flipperRaiseR += 0.1 * pat; p.flipperSwingR -= 1.1 * pat * (1 - 0.15 * K.sn(u, 6))
        p.lineEyes = 0.8 * K.h(u, 2.75, 3.2, 0.08); p.lidDroop = 0.3 * pat
                p.squash += 0.03 * pat * K.sn(u, 3)

        var s: [ReactionSprite] = []
        // fish 2: his gift, appears in his flipper at 2.1 (never before), she nibbles it to a bone, the bone drops away
        if u >= 1.95 && u < 3.05 {
            let pop = K.pop(u, 1.95, 0.22)
            let nib = 1.0 - 0.27 * BeatKit.ramp(u, 2.25, 2.33) - 0.27 * BeatKit.ramp(u, 2.43, 2.51) - 0.27 * BeatKit.ramp(u, 2.6, 2.68)
            let toHer = K.key(u, [(1.95, 0.85), (2.25, 1.3)])
            let fy = 1.28 + 0.02 * K.sn(u, 3)
            let bone = BeatKit.ramp(u, 2.68, 2.74)
            let fall = BeatKit.ramp(u, 2.8, 3.05)
            if bone < 1 {
                s.append(K.spr(.fish, x: toHer, y: fy, z: 1.0, size: 0.55 * pop * nib * (1 - bone), rot: 0.12 + 0.06 * K.sn(u, 5) * (1 - BeatKit.ramp(u, 2.15, 2.25))))
            }
            if bone > 0.01 {
                s.append(K.spr(.fishBone, x: toHer, y: fy - 0.7 * fall * fall, z: 1.0, size: 0.5 * bone, alpha: 1 - fall, rot: 0.12 - 0.5 * fall))
            }
        }
        p.sprites = s
        return p
    }

    static func herPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = herX(u)
        // 0 to 0.35 hops in proud, offering the fish with her partner-side flipper; bouncy
        let off = K.h(u, 0.1, 1.2, 0.15)
        p = p.adding(ContactKit.turnToward(K.h(u, 0.1, 1.55, 0.15), yaw: 0.5))
        p.flipperRaiseL += 0.85 * off; p.flipperSwingL -= 0.6 * off
        p.rootY = 0.05 * K.arc(u, 0.05, 0.37) + 0.012 * off * (1 - cos(u * 8))
        p.happyEyes = 0.6 * K.h(u, 0.3, 0.9, 0.1); p.browLift = 0.4 * K.h(u, 0.4, 0.9, 0.1)
        p.headRoll -= 0.1 * off + 0.05 * K.sn(u, 3)
        // 0.5 to 0.9 shakes the fish, pleading look (nods)
        p.headPitch += 0.08 * K.h(u, 0.5, 0.95, 0.1) * K.sn(u, 4)
        // 1.15 reacts (0.10 after the gulp): flippers clap, squeaky hop, brows up
        let r = u - BeatKit.reactionDelay
        let cl = K.h(r, 1.05, 1.85, 0.06)
        p.flipperRaiseL += 0.5 * cl * (0.5 + 0.5 * K.sn(u, 4.5)); p.flipperRaiseR += 0.7 * cl * (0.5 - 0.5 * K.sn(u, 4.5))
        p.flipperSwingL -= 0.6 * cl; p.flipperSwingR -= 0.6 * cl
        p.rootY += 0.08 * cl * (1 - cos(u * 14)) * 0.5
        p.happyEyes = max(p.happyEyes, 0.95 * K.h(r, 1.05, 1.9, 0.08))
        p.squeeze = 0.0
        p.browLift += 0.4 * K.h(r, 1.05, 1.6, 0.06)
        p.squash += 0.04 * cl * K.sn(u, 14)
        // 2.2 surprised by his gift (0.10 after the bow): eyes wide, blush, flippers to the cheeks
        let sur = K.h(u, 2.0, 2.35, 0.07)
        p.eyeOpen *= 1 + 0.15 * sur; p.squash += 0.1 * K.arc(u, 2.0, 2.25)
        p.flipperRaiseL += 0.6 * sur; p.flipperSwingL -= 0.8 * sur; p.flipperRaiseR += 0.6 * sur; p.flipperSwingR -= 0.8 * sur
        p.beakOpen += 0.1 * sur
        p.blush = 1.0 * K.h(u, 2.0, 2.95, 0.2)
        // 2.4 to 2.95 dainty nibbles at his fish, pinky flipper up, head bobs; 3 bites
        let nb = K.h(u, 2.2, 2.72, 0.08)
        p = p.adding(ContactKit.turnToward(nb, yaw: 0.45))
        p.headPitch += 0.15 * nb; p.bodyLean += 0.05 * nb
        p.flipperRaiseR += 0.8 * nb; p.flipperSwingR += 0.2 * nb
        p.flipperRaiseL += 0.45 * nb; p.flipperSwingL -= 0.6 * nb
        for c in [2.3, 2.48, 2.65] {
            let b = K.h(u, c - 0.08, c, 0.04) * (1 - BeatKit.ramp(u, c, c + 0.1))
            p.headPitch += 0.12 * b; p.beakOpen += 0.1 * b; p.squash -= 0.025 * b
        }
        p.happyEyes = max(p.happyEyes, 0.95 * K.h(u, 2.3, 2.75, 0.08))
        p.headRoll -= 0.12 * nb
        // 2.95 to 3.4 tummy pat, tiny burp-hop with a small puff, sleepy satisfied lids
        let pat = K.h(u, 2.72, 3.2, 0.07)
        p = p.adding(ContactKit.turnToward(pat, yaw: 0.45))
        p.flipperRaiseL += 0.1 * pat; p.flipperSwingL -= 1.1 * pat * (1 - 0.15 * K.sn(u, 6))
        p.flipperRaiseR += 0.1 * pat; p.flipperSwingR -= 1.1 * pat * (1 + 0.15 * K.sn(u, 6))
        p.lineEyes = 0.8 * K.h(u, 2.75, 3.2, 0.08); p.lidDroop = 0.3 * pat
        p.rootY += 0.1 * K.arc(u, 2.92, 3.16)
        p.squash += 0.08 * K.arc(u, 2.92, 3.12) - 0.04 * K.arc(u, 2.82, 2.92)

        var s: [ReactionSprite] = []
        // fish 1: held out by her (drawn by her only); at 1.05 it vanishes into his beak, no leftover
        if u < 1.2 {
            let pop = K.pop(u, 0.12, 0.25)
            let near = K.key(u, [(0.5, 0.0), (0.95, 1.0)])
            let tx = dist(u) - 0.42
            let fx = 0.85 + (tx - 0.85) * 0.55 * near
            let fy = 1.22 + 0.25 * near + 0.2 * BeatKit.ramp(u, 0.9, 1.04)
            let eaten = 1 - BeatKit.ramp(u, 1.03, 1.1)
            let wig = 0.18 * K.sn(u, 3.2) * (1 - near)
            s.append(K.spr(.fish, x: fx + (tx - fx) * BeatKit.ramp(u, 1.0, 1.05), y: fy + 0.03 * K.sn(u, 5), z: 1.0, size: 0.55 * pop * eaten, rot: 0.12 + wig))
        }
        // burp puff
        let pu = (u - 2.94) / 0.3
        if pu > 0 && pu < 1 { s.append(K.spr(.puff, .head, x: 0.42, y: -0.1 + 0.15 * pu, z: 0.8, size: 0.55 * sin(.pi * min(1, pu * 1.1)), alpha: 0.85 * (1 - pu))) }
        p.sprites = s
        return p
    }
}

// MARK: - D8 share scarf (gap 48 pt, front: him)

enum DuduShareScarf: CosyDuo {
    static let base = "dudu-share-scarf"
    static let title = "Dudu: share scarf"
    static let hits: [(at: Double, stop: Double)] = [(1.45, 0.08)]
    static let content = 3.25
    static var duration: Double { content + BeatKit.totalStop(hits) }
    static let G = 1.03                      // 96 px: the two bodies overlap, so they shuffle apart while cold

    // negative rootX = away from the partner
    static func hisX(_ u: Double) -> Double { K.key(u, [(0, 0), (0.3, -0.5), (1.0, -0.5), (1.6, -0.4), (2.7, -0.42), (3.2, 0)]) }
    static func herX(_ u: Double) -> Double { K.key(u, [(0, 0), (0.3, -0.5), (1.25, -0.5), (1.75, -0.4), (2.7, -0.42), (3.2, 0)]) }
    static func dist(_ u: Double) -> Double { G - hisX(u) - herX(u) }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = him ? hisPose(u) : herPose(u)
        p.inFront = him
        return p
    }

    /// Both shiver: quick shakes, arms hugging themselves, brows sad, eyes small.
    private static func shiver(_ p: inout ReactionPose, _ u: Double, _ a: Double, ph: Double) {
        let sh = sin(u * 52 + ph)
        p.rootX += 0.012 * a * sh
        p.squash += -0.05 * a + 0.015 * a * sh
        p.flipperRaiseL += 0.2 * a; p.flipperRaiseR += 0.2 * a
        p.flipperSwingL -= 0.9 * a; p.flipperSwingR -= 0.9 * a
        p.headPitch += 0.1 * a
        p.browL -= 0.4 * a; p.browR -= 0.4 * a; p.lidDroop += 0.25 * a
    }

    static func hisPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = hisX(u)
        // 0 to 1.0 shivers with the scarf around his own neck; at 0.55 he sees that she is freezing and turns to her
        shiver(&p, u, K.h(u, 0.15, 0.95, 0.12), ph: 0)
        let see = K.h(u, 0.55, 1.0, 0.1)
        p.gazeX += 0.6 * see; p.headYaw += 0.3 * see; p.browLift += 0.4 * see
        // 0.95 to 1.45 unwinds the scarf and tosses one end over her (anticipation, throw lands at 1.45 = hit-stop)
        let an = BeatKit.anticipate(u, at: 1.45, pull: 0.22, snap: 0.08)
        let pull = max(0, -an)
        p.bodyLean -= 0.1 * pull; p.squash -= 0.05 * pull; p.flipperRaiseL += 0.5 * pull; p.flipperSwingL += 0.6 * pull
        let toss = K.h(u, 1.15, 1.85, 0.1)
        p = p.adding(ContactKit.turnToward(K.h(u, 0.9, 2.9, 0.2), yaw: 0.5))
        p.flipperRaiseL += 1.0 * toss; p.flipperSwingL -= 0.8 * toss
        p.bodyLean += 0.1 * toss + 0.03 * BeatKit.wobble(u, at: 1.45)
        p.browLift += 0.2 * toss
        // 1.5 to 2.0 steps in, heads tilt together, relieved
        let sn = K.h(u, 1.6, 3.0, 0.3)
        p.rootRoll -= 0.08 * sn; p.headRoll -= 0.3 * sn; p.headYaw += 0.15 * sn
        // 1.95 to 2.7 exhales (steam), shiver stops, eyes go soft, blush
        p.lineEyes = 0.5 * K.h(u, 2.2, 2.9, 0.2); p.blush = 0.6 * K.h(u, 1.9, 3.0, 0.2)
        p.squash += 0.04 * K.arc(u, 2.05, 2.5) + 0.02 * sn * K.sn(u, 0.8)
        p.rootY += 0.03 * K.arc(u, 1.5, 1.8)
        // 2.7 to 3.2 slow blink, leans in, content
        let blink = K.h(u, 2.8, 3.1, 0.1)
        p.lineEyes = max(p.lineEyes, 0.9 * blink); p.lidDroop += 0.3 * blink
        p.happyEyes = max(p.happyEyes, 0.9 * K.h(u, 3.0, 3.18, 0.05))

        var s: [ReactionSprite] = []
        let a = K.h(u, 0.1, 1.0, 0.1)
        if a > 0.01 { s.append(K.spr(.shiverMarks, .head, x: -0.6, y: 0.1, z: 0.6, size: 0.45 * a, alpha: a)) }
        // the scarf: drawn by HIM only, one prop across both necks. His own neck first, then it stretches to her neck (left end fixed).
        let nl = -0.55, nr = 0.55                              // his own neck: left and right ends
        let reach = BeatKit.overshoot(u, 1.15, 1.45, c: 1.1) * (1 - BeatKit.ramp(u, 2.95, 3.2)) // out to her, back to him at the end
        let R = nr + (dist(u) + 0.45 - nr) * reach
        let w = R - nl, cx = (nl + R) / 2
        let hh = w / 2.6
        let drop = 0.06 * BeatKit.wobble(u, at: 1.45, hz: 3, damp: 5)
        let out = 1 - BeatKit.ramp(u, 3.12, 3.22)
        s.append(K.spr(.scarfLong, .root, x: cx, y: 1.3 - 0.05 * hh + drop + 0.01 * K.sn(u, 1.3), z: 1.0, size: hh, alpha: out,
                       rot: 0.05 * BeatKit.wobble(u, at: 1.45, hz: 2.5, damp: 4) + 0.02 * K.sn(u, 1.1)))
        // steam from the exhale
        let st = (u - 2.1) / 0.6
        if st > 0 && st < 1 { s.append(K.spr(.puff, .head, x: 0.4, y: -0.1 + 0.25 * st, z: 0.8, size: 0.3 * sin(.pi * min(1, st * 1.05)), alpha: 0.8 * (1 - st))) }
        p.sprites = s
        return p
    }

    static func herPose(_ u: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = herX(u)
        // 0 to 1.45 shivers harder and a touch later; at 0.45 she eyes his scarf hopefully
        shiver(&p, u, K.h(u, 0.2, 1.4, 0.12), ph: 1.3)
        p.rootY = 0.015 * K.h(u, 0.2, 1.4, 0.1) * (1 - cos(u * 11))
        let hope = K.h(u, 0.45, 1.3, 0.1)
        p.gazeX += 0.7 * hope; p.headYaw += 0.3 * hope
        // 1.55 the scarf lands (0.10 after the hit-stop): eyes pop wide, brows up, a jolt
        let r = u - BeatKit.reactionDelay
        let jolt = K.h(r, 1.45, 1.9, 0.05)
        p.eyeOpen *= 1 + 0.15 * K.h(r, 1.45, 1.85, 0.05); p.browLift += 0.7 * jolt
        p.squash += 0.1 * BeatKit.hit(r, at: 1.45, stop: 0.04, decay: 0.12)
        p.rootYaw += 0.5 * K.h(r, 1.45, 2.9, 0.12)
        p.headYaw += 0.2 * K.h(r, 1.45, 2.9, 0.12); p.gazeX += 0.5 * K.h(r, 1.45, 2.9, 0.12)
        // 1.7 to 2.0 steps in and tilts toward him, flippers let go of her sides, blush, steam, eyes to lines
        let sn = K.h(u, 1.75, 3.0, 0.3)
        p.rootRoll -= 0.08 * sn; p.headRoll -= 0.32 * sn
        p.blush = 0.8 * K.h(u, 1.8, 3.0, 0.2)
        p.lineEyes = 0.5 * K.h(u, 2.25, 2.95, 0.2)
        p.squash += 0.04 * K.arc(u, 2.15, 2.6)
        p.rootY += 0.06 * K.arc(u, 1.55, 1.9) + 0.03 * K.arc(u, 2.9, 3.15)
        // 2.7 to 3.2 slow blink, small happy wiggle, content
        let blink = K.h(u, 2.85, 3.12, 0.1)
        p.lineEyes = max(p.lineEyes, 0.9 * blink); p.lidDroop += 0.3 * blink
        p.happyEyes = max(p.happyEyes, 0.9 * K.h(u, 3.05, 3.2, 0.05))
        p.flipperRaiseL += 0.3 * K.h(u, 2.9, 3.15, 0.08)

        var s: [ReactionSprite] = []
        let a = K.h(u, 0.15, 1.4, 0.1)
        if a > 0.01 { s.append(K.spr(.shiverMarks, .head, x: -0.6, y: 0.1, z: 0.6, size: 0.45 * a, alpha: a)) }
        let st = (u - 2.2) / 0.6
        if st > 0 && st < 1 { s.append(K.spr(.puff, .head, x: 0.4, y: -0.1 + 0.25 * st, z: 0.8, size: 0.3 * sin(.pi * min(1, st * 1.05)), alpha: 0.8 * (1 - st))) }
        p.sprites = s
        return p
    }
}
