import Foundation
import simd

// C5 hammer chase and C6 variants (stuck hammer, misses twice, shield, frying pan). She holds the weapon, he dodges.
enum CoupleClipsStoryHammer {
    static let all: [any PetReaction.Type] =
        SK.pair(HammerStartHim.self) + SK.pair(HammerStartHer.self)
        + SK.pair(HammerSmashHim.self) + SK.pair(HammerSmashHer.self)
        + SK.pair(HammerStuckHim.self) + SK.pair(HammerStuckHer.self)
        + SK.pair(HammerMissHim.self) + SK.pair(HammerMissHer.self)
        + SK.pair(HammerShieldHim.self) + SK.pair(HammerShieldHer.self)
        + SK.pair(PanHim.self) + SK.pair(PanHer.self)
}

private enum HK {
    /// Tool sprite held at the hand (handle end) pointing along `rot` (0 = head up, negative = clockwise toward the partner).
    static func tool(_ kind: SpriteKind, hand: (Double, Double), rot: Double, size: Double = 1.4, alpha: Double = 1) -> ReactionSprite {
        let d = (-sin(rot), cos(rot))
        return SK.sp(kind, .root, x: hand.0 + 0.5 * size * d.0, y: hand.1 + 0.5 * size * d.1, z: 1.1, size: size, rot: rot, alpha: alpha)
    }
    /// Swing progress: 0 raised and ready, 1 head on the floor in front (= the partner's spot).
    static func swingRot(_ s: Double) -> Double { 0.4 - 3.2 * s }
    /// Flipper pose of the arm holding a weapon: raised (s = 0) to forward-down (s = 1).
    static func arm(_ p: inout ReactionPose, _ s: Double, _ k: Double) {
        p.flipperRaiseL += (1.5 - 1.0 * s) * k
        p.flipperSwingL += (-0.3 + 1.2 * s) * k
        p.bodyLean += (-0.12 + 0.35 * s) * k
        p.rootX += 0.12 * s * k
    }
    static let hand = (1.0, 1.1)
    static func impact(_ p: inout ReactionPose, _ t: Double, at c: Double, x: Double = 1.45, y: Double = 0.2) {
        let u = (t - c) / 0.5
        guard u > 0, u < 1 else { return }
        p.sprites.append(SK.sp(.impact, .root, x: x, y: y, z: 1.2, size: 0.7 + 0.5 * Ease.smooth(u, 0, 0.5), rot: 0.3 * u, alpha: 1 - Ease.smooth(u, 0.35, 1)))
        p.sprites.append(SK.sp(.puff, .root, x: x - 0.4 + 0.8 * u, y: 0.15, z: 1.2, size: 0.4 + 0.3 * u, alpha: 0.8 * (1 - u)))
        p.sprites.append(SK.sp(.puff, .root, x: x + 0.1 + 0.9 * u, y: 0.15, z: 1.2, size: 0.35 + 0.3 * u, alpha: 0.8 * (1 - u)))
    }
    static func arc(_ p: inout ReactionPose, _ t: Double, from a: Double, to c: Double) {
        let u = (t - a) / (c - a + 0.2)
        guard u > 0, u < 1 else { return }
        p.sprites.append(SK.sp(.swingArc, .root, x: 1.0, y: 1.2, z: 1.0, size: 2.2, rot: 0, alpha: Ease.smooth(u, 0, 0.3) * (1 - Ease.smooth(u, 0.4, 1)), flip: false))
    }
    /// Flatten under a blow.
    static func squashed(_ p: inout ReactionPose, _ k: Double) {
        p.squash -= 0.5 * k
        p.rootWidth += 0.7 * k
        p.rootY -= 0.3 * k
        p.eyeOpen = min(p.eyeOpen, 1 - 0.3 * k)
    }
}

// MARK: - C5 hammer chase

/// He notices the hammer: wide eyes, "!", jump, gulp.
enum HammerStartHim: PetReaction {
    static let name = "couple-hammer-start-him", title = "Couple: hammer appears (him)"
    static let duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 2.0, 2.4)
        p.rootYaw = 0.45 * on
        p.headYaw = 0.3 * on
        let sh = SK.pulse(t, 0.6, 0.12)
        p.eyeOpen = 1 + 0.15 * SK.b(t, 0.5, 0.6, 2.0, 2.3)
        p.rootY = 0.3 * sh
        p.squash = 0.12 * sh - 0.05 * SK.b(t, 1.0, 1.3, 1.8, 2.2)
        p.flipperRaiseL = 1.1 * SK.b(t, 0.5, 0.7, 1.8, 2.2); p.flipperRaiseR = 1.1 * SK.b(t, 0.5, 0.7, 1.8, 2.2)
        p.flipperSwingL = 0.3 * SK.b(t, 0.8, 1.0, 1.8, 2.1) * SK.wv(t, 8)
        p.beakOpen = 0.18 * SK.b(t, 0.6, 0.75, 1.7, 2.1)
        p.rootX = -0.1 * SK.b(t, 0.8, 1.2, 1.9, 2.3)
        SK.pop(&p, t, at: 0.55, life: 0.9, x: 0.0, y: 1.0, size: 0.8)
        SK.puffSprite(&p, t, .exclamation, .head, from: 0.6, to: 1.6, x: 0.0, y: 1.05, size: 0.4)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 1.0, to: 2.2, x: -0.55, y: 0.35, size: 0.32)
        return p
    }
}

/// She pulls out a giant hammer in a puff of smoke and raises it, eyes narrowed, steaming.
enum HammerStartHer: PetReaction {
    static let name = "couple-hammer-start-her", title = "Couple: hammer appears (her)"
    static let duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 2.0, 2.4)
        p.rootYaw = 0.35 * on
        let grow = SK.s(t, 0.3, 0.8)
        let hold = SK.b(t, 0.3, 0.8, 2.0, 2.4)
        HK.arm(&p, 0, hold)
        p.flipperRaiseL += 0.15 * hold * SK.wv(t, 3)
        SK.angry(&p, t, 0.6, 2.2)
        p.headPitch += 0.08 * hold
        p.beakOpen = 0.08 * SK.b(t, 1.0, 1.2, 1.9, 2.2) * (0.5 + 0.5 * SK.wv(t, 8))
        if grow > 0.01 {
            let wob = 0.06 * SK.wv(t, 2)
            p.sprites.append(HK.tool(.hammer, hand: HK.hand, rot: HK.swingRot(0) + wob, size: 1.4 * grow, alpha: hold))
        }
        let pf = (t - 0.3) / 0.6
        if pf > 0, pf < 1 {
            p.sprites.append(SK.sp(.puff, .root, x: 0.7, y: 1.3, z: 1.2, size: 0.4 + 0.9 * pf, alpha: 1 - pf))
            p.sprites.append(SK.sp(.puff, .root, x: 1.1, y: 1.0, z: 1.2, size: 0.3 + 0.7 * pf, alpha: 0.8 * (1 - pf)))
        }
        return p
    }
}

/// Smashed flat: stars, then pops back like a spring.
enum HammerSmashHim: PetReaction {
    static let name = "couple-hammer-smash-him", title = "Couple: hammer smash (him)"
    static let duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.6, 5.0)
        p.rootYaw = 0.35 * on
        p.eyeOpen = 1 + 0.15 * SK.b(t, 0.2, 0.5, 0.8, 0.95)
        p.flipperRaiseL = 1.0 * SK.b(t, 0.3, 0.5, 0.8, 1.0); p.flipperRaiseR = 1.0 * SK.b(t, 0.3, 0.5, 0.8, 1.0)
        // 0.85 hit, flat until 3.0, spring back 3.0 - 3.7
        let flat = SK.s(t, 0.85, 0.92) * (1 - SK.s(t, 3.0, 3.25))
        HK.squashed(&p, flat)
        let spring = SK.b(t, 3.0, 3.35, 3.4, 3.9)
        p.squash += 0.25 * spring
        p.rootY += 0.25 * spring
        p.eyeOpen += 0.1 * SK.b(t, 3.0, 3.3, 3.6, 4.0)
        // dazed afterwards, then a sheepish grin
        SK.dizzy(&p, t, 0.9, 4.2, sway: 0.7)
        let sh = SK.b(t, 3.9, 4.2, 4.5, 4.9)
        p.happyEyes = max(p.happyEyes, sh * 0.8)
        p.headRoll += -0.15 * sh
        p.flipperRaiseL += 0.3 * sh
        SK.puffSprite(&p, t, .exclamation, .head, from: 0.2, to: 0.9, x: 0.0, y: 1.0, size: 0.35)
        return p
    }
}

enum HammerSmashHer: PetReaction {
    static let name = "couple-hammer-smash-her", title = "Couple: hammer smash (her)"
    static let duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.6, 5.0)
        p.rootYaw = 0.35 * on
        // wind-up 0.3 - 0.7 (raise further back), swing 0.7 - 0.9, hold, lift 2.6 - 3.2
        let wind = SK.b(t, 0.2, 0.7, 0.72, 0.74)
        let swing = SK.s(t, 0.7, 0.9) * (1 - SK.s(t, 2.4, 3.2))
        let hold = SK.b(t, 0.0, 0.2, 3.6, 4.0)
        HK.arm(&p, swing, hold)
        p.bodyLean += -0.1 * wind
        p.eyeOpen = 1 - 0.3 * SK.b(t, 0.0, 0.3, 3.0, 3.6)
        SK.angry(&p, t, 0.0, 2.4)
        HK.impact(&p, t, at: 0.9)
        HK.arc(&p, t, from: 0.68, to: 0.9)
        SK.pop(&p, t, at: 0.9, life: 0.8, x: 0.9, y: 0.8, size: 0.9, rot: 0.2)
        // satisfied: dusts flippers, smug, puffs
        let sat = SK.b(t, 3.1, 3.5, 4.5, 4.9)
        p.happyEyes = max(p.happyEyes, 0.9 * sat)
        p.headRoll += 0.12 * sat
        p.flipperSwingL += 0.5 * sat * SK.wv(t, 3.2); p.flipperSwingR += 0.5 * sat * SK.wv(t, 3.2, 2)
        p.flipperRaiseL += 0.3 * sat; p.flipperRaiseR += 0.3 * sat
        p.headPitch += -0.1 * sat
        SK.puffSprite(&p, t, .puff, .head, from: 3.3, to: 4.2, x: -0.7, y: 0.0, size: 0.4)
        let fade = 1 - SK.s(t, 3.2, 3.6)
        let swingNow = swing
        if fade > 0.01 {
            p.sprites.append(HK.tool(.hammer, hand: HK.hand, rot: HK.swingRot(swingNow) + 0.15 * wind, size: 1.4, alpha: fade))
        }
        return p
    }
}

// MARK: - C6a dodge, hammer stuck in the floor

enum HammerStuckHim: PetReaction {
    static let name = "couple-hammer-stuck-him", title = "Couple: dodge, hammer stuck (him)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.0, 5.4)
        p.rootYaw = 0.35 * on
        // dodge hop at 0.8: jump and sidestep away
        let hop = SK.b(t, 0.55, 0.85, 0.95, 1.4)
        p.rootY = 0.5 * SK.pulse(t, 0.85, 0.3)
        p.rootX = 0.3 * hop
        p.squash = 0.12 * SK.pulse(t, 0.85, 0.3) - 0.08 * SK.pulse(t, 1.2, 0.1)
        p.flipperRaiseL = 1.0 * SK.b(t, 0.5, 0.7, 1.0, 1.4); p.flipperRaiseR = 1.0 * SK.b(t, 0.5, 0.7, 1.0, 1.4)
        p.eyeOpen = 1 + 0.12 * SK.b(t, 0.4, 0.6, 1.2, 1.6)
        // watches her tug, snickers, claps
        p.headYaw = 0.35 * SK.b(t, 1.2, 1.5, 4.2, 4.8)
        SK.laugh(&p, t, 2.4, 4.0, amp: 0.8)
        let clap = SK.b(t, 4.0, 4.2, 4.8, 5.1)
        p.flipperSwingL += 0.5 * clap * SK.wv(t, 4); p.flipperSwingR += 0.5 * clap * SK.wv(t, 4)
        p.flipperRaiseL += 0.5 * clap; p.flipperRaiseR += 0.5 * clap
        p.happyEyes = max(p.happyEyes, clap)
        SK.puffSprite(&p, t, .exclamation, .head, from: 0.6, to: 1.2, x: 0.0, y: 1.0, size: 0.35)
        return p
    }
}

enum HammerStuckHer: PetReaction {
    static let name = "couple-hammer-stuck-her", title = "Couple: dodge, hammer stuck (her)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.0, 5.4)
        p.rootYaw = 0.3 * on
        // swing 0.6 - 0.85; stuck until 3.2, then yanked
        let swing = SK.s(t, 0.6, 0.85)
        // tugging 1.2 - 3.2
        let tug = SK.b(t, 1.1, 1.3, 3.0, 3.2)
        let strain = tug * (0.5 + 0.5 * SK.wv(t, 2.2))
        let hold = SK.b(t, 0.0, 0.2, 3.6, 3.7)
        HK.arm(&p, swing, hold)
        p.bodyLean += -0.28 * strain
        p.rootX += -0.1 * strain
        p.squash += 0.04 * strain
        p.eyeOpen = 1 - 0.3 * SK.b(t, 0.0, 0.3, 4.2, 4.8)
        SK.angry(&p, t, 0.2, 4.4)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 1.6, to: 3.0, x: -0.6, y: 0.4, size: 0.3)
        // yank at 3.2: tumbles backward on her bottom, hammer flies up
        let y = SK.b(t, 3.2, 3.35, 3.6, 4.0)
        p.rootRoll += 0.5 * y
        p.rootY += 0.3 * SK.pulse(t, 3.3, 0.15) - 0.15 * SK.b(t, 3.6, 3.8, 4.0, 4.4)
        p.rootX += -0.3 * y
        p.feetLiftL += 0.2 * y; p.feetLiftR += 0.25 * y
        SK.dizzy(&p, t, 3.7, 4.9, sway: 0.5)
        HK.impact(&p, t, at: 0.85)
        let fly = SK.s(t, 3.2, 4.0)
        let stuckA = t < 3.2 ? 1.0 : 1.0 - SK.s(t, 3.8, 4.1)
        if t < 3.2 {
            p.sprites.append(HK.tool(.hammer, hand: HK.hand, rot: HK.swingRot(swing) - 0.08 * strain * SK.wv(t, 4), size: 1.4, alpha: 1))
        } else if stuckA > 0.01 {
            p.sprites.append(SK.sp(.hammer, .root, x: 1.2 - 1.2 * fly, y: 0.9 + 3.0 * fly - 2.4 * fly * fly, z: 1.1, size: 1.4, rot: -2.4 + 8 * fly, alpha: stuckA))
        }
        return p
    }
}

// MARK: - C6b misses twice

enum HammerMissHim: PetReaction {
    static let name = "couple-hammer-miss-him", title = "Couple: she misses twice (him)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.3 * on
        // 1: limbo lean back at 1.0; 2: hop at 2.65; 3: sidestep + tongue out
        let l = SK.b(t, 0.7, 1.0, 1.15, 1.6)
        p.bodyLean -= 0.45 * l
        p.headPitch -= 0.2 * l
        p.rootY -= 0.1 * l
        p.eyeOpen += 0.12 * l
        let h = SK.pulse(t, 2.65, 0.3)
        p.rootY += 0.45 * h
        p.squash += 0.1 * h
        p.flipperRaiseL += 1.0 * h; p.flipperRaiseR += 1.0 * h
        let s = SK.b(t, 4.0, 4.3, 4.6, 5.0)
        p.rootX += 0.25 * s
        p.rootRoll += 0.15 * s
        // smug, tongue out ("bleh"), shrug
        let sm = SK.b(t, 4.4, 4.8, 5.4, 5.8)
        p.happyEyes = max(p.happyEyes, 0.9 * sm)
        p.beakOpen += 0.15 * sm
        p.headRoll += -0.2 * sm
        p.flipperRaiseL += 0.6 * sm; p.flipperRaiseR += 0.6 * sm
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 1.0, to: 2.0, x: -0.55, y: 0.3, size: 0.3)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 2.7, to: 3.7, x: -0.5, y: 0.4, size: 0.3)
        SK.puffSprite(&p, t, .sparkle, .head, from: 4.7, to: 5.5, x: 0.6, y: 0.6, size: 0.25)
        return p
    }
}

enum HammerMissHer: PetReaction {
    static let name = "couple-hammer-miss-her", title = "Couple: she misses twice (her)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.3 * on
        // swing i at c: 0.8, 2.4, 4.0 (third = tired flop); the hammer is raised again between swings
        var swing = 0.0
        for c in [0.8, 2.4] {
            swing += SK.s(t, c - 0.2, c) * (1 - SK.s(t, c + 0.5, c + 1.0))
        }
        swing += SK.s(t, 3.8, 4.1) * (1 - SK.s(t, 4.5, 5.0)) * 0.9
        let hold = SK.b(t, 0.0, 0.2, 5.1, 5.3)
        HK.arm(&p, min(1, swing), hold)
        // anger grows: steam bigger each miss
        let lvl = 1.0 + 0.5 * SK.s(t, 1.0, 1.1) + 0.7 * SK.s(t, 2.6, 2.7)
        SK.angry(&p, t, 0.2, 5.0, scale: lvl)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.2 * SK.s(t, 2.6, 2.7))
        p.squash += 0.04 * (SK.pulse(t, 1.0) + SK.pulse(t, 2.6))
        let stomp = SK.pulse(t, 1.7, 0.1) + SK.pulse(t, 1.95, 0.1)
        p.feetLiftL += 0.06 * stomp
        HK.impact(&p, t, at: 1.0)
        HK.impact(&p, t, at: 2.6)
        HK.arc(&p, t, from: 0.6, to: 1.0)
        HK.arc(&p, t, from: 2.2, to: 2.6)
        // exhausted at the end: bent over panting
        let ex = SK.b(t, 4.5, 4.9, 5.4, 5.9)
        p.bodyLean += 0.3 * ex
        p.headPitch += 0.2 * ex
        p.squash += -0.04 * ex + 0.03 * ex * SK.wv(t, 3)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 4.7, to: 5.6, x: -0.6, y: 0.2, size: 0.3)
        p.sprites.append(HK.tool(.hammer, hand: HK.hand, rot: HK.swingRot(min(1, swing)) + (swing > 0.85 ? -0.0 : 0), size: 1.4, alpha: hold))
        return p
    }
}

// MARK: - C6c shield

enum HammerShieldHim: PetReaction {
    static let name = "couple-hammer-shield-him", title = "Couple: shield (him)"
    static let duration = 4.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.4, 4.8)
        p.rootYaw = 0.3 * on
        // pulls out the shield 0.3-0.7, grin; blow at 1.0: rocked back, then smug
        let sh = SK.b(t, 0.3, 0.7, 3.4, 4.0)
        p.flipperRaiseL = 0.9 * sh; p.flipperSwingL = 0.6 * sh
        let blow = SK.pulse(t, 1.05, 0.25)
        p.rootX -= 0.18 * blow
        p.bodyLean -= 0.2 * blow
        p.squash -= 0.1 * blow
        p.eyeOpen = 1 + 0.15 * SK.b(t, 0.2, 0.5, 0.9, 1.1) - 0.5 * SK.pulse(t, 1.1, 0.12)
        let smug = SK.b(t, 1.8, 2.2, 3.8, 4.3)
        p.happyEyes = max(p.happyEyes, smug)
        p.headRoll += -0.15 * smug
        p.beakOpen += 0.08 * smug
        SK.laugh(&p, t, 2.6, 3.6, amp: 0.6)
        if sh > 0.01 {
            p.sprites.append(SK.sp(.shield, .root, x: 0.7 + 0.04 * blow, y: 1.1, z: 1.3, size: 1.5 * (0.6 + 0.4 * sh), rot: 0.0, alpha: min(1, sh * 1.5)))
        }
        SK.puffSprite(&p, t, .sparkle, .root, from: 1.0, to: 1.5, x: 1.0, y: 1.5, size: 0.4, rot: 0.4)
        return p
    }
}

enum HammerShieldHer: PetReaction {
    static let name = "couple-hammer-shield-her", title = "Couple: shield (her)"
    static let duration = 4.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.4, 4.8)
        p.rootYaw = 0.3 * on
        let swing = SK.s(t, 0.7, 0.95) * (1 - SK.s(t, 1.0, 1.2))      // bounces back off the shield
        let hold = SK.b(t, 0.0, 0.2, 3.0, 3.5)
        HK.arm(&p, swing, hold)
        SK.angry(&p, t, 0.1, 1.9)
        let recoil = SK.b(t, 1.0, 1.2, 1.5, 2.0)
        p.rootX -= 0.15 * recoil
        p.bodyLean -= 0.25 * recoil
        p.rootRoll += 0.18 * recoil
        p.eyeOpen += 0.1 * recoil
        SK.dizzy(&p, t, 1.4, 4.1, sway: 1.2)
        // finally: huffs
        SK.angry(&p, t, 3.6, 4.5, mark: false, scale: 0.8)
        HK.impact(&p, t, at: 1.0, x: 1.1, y: 1.1)
        SK.pop(&p, t, at: 1.0, life: 0.8, x: 0.9, y: 0.9, size: 0.8)
        let rot = HK.swingRot(swing)
        let fade = 1 - SK.s(t, 3.0, 3.5)
        if fade > 0.01 { p.sprites.append(HK.tool(.hammer, hand: HK.hand, rot: rot, size: 1.4, alpha: fade)) }
        return p
    }
}

// MARK: - C6d frying pan

enum PanHim: PetReaction {
    static let name = "couple-pan-him", title = "Couple: frying pan (him)"
    static let duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.0, 4.4)
        p.rootYaw = 0.35 * on
        p.eyeOpen = 1 + 0.15 * SK.b(t, 0.2, 0.4, 0.8, 1.0)
        // bonk at 0.9: head dips, eyes squeeze, a bump, then wobbles with stars and a goofy smile
        let bonk = SK.b(t, 0.9, 0.95, 1.3, 1.7)
        p.headPitch += 0.5 * bonk
        p.bodyLean += 0.2 * bonk
        p.squash -= 0.28 * bonk
        p.rootWidth += 0.15 * bonk
        p.eyeOpen = min(p.eyeOpen, 1 - 0.6 * bonk)
        SK.dizzy(&p, t, 1.0, 3.7, sway: 1.0)
        let sm = SK.b(t, 3.2, 3.5, 3.9, 4.3)
        p.happyEyes = max(p.happyEyes, 0.8 * sm)
        p.flipperRaiseL += 0.3 * sm
        SK.puffSprite(&p, t, .exclamation, .head, from: 0.3, to: 0.9, x: 0.0, y: 1.0, size: 0.35)
        return p
    }
}

enum PanHer: PetReaction {
    static let name = "couple-pan-her", title = "Couple: frying pan (her)"
    static let duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.0, 4.4)
        p.rootYaw = 0.35 * on
        let swing = SK.s(t, 0.55, 0.9) * (1 - SK.s(t, 1.6, 2.6))
        let hold = SK.b(t, 0.0, 0.2, 3.2, 3.8)
        HK.arm(&p, swing, hold)
        SK.angry(&p, t, 0.1, 1.9)
        // pan arcs overhead-to-front like a tennis swing
        let rot = 0.5 - 2.0 * swing
        let hand = (0.5, 1.4 - 0.4 * swing)
        let fade = 1 - SK.s(t, 2.8, 3.4)
        if fade > 0.01 { p.sprites.append(HK.tool(.fryingPan, hand: hand, rot: rot, size: 1.4, alpha: fade)) }
        HK.impact(&p, t, at: 0.9, x: 1.25, y: 1.7)
        HK.arc(&p, t, from: 0.6, to: 0.9)
        SK.pop(&p, t, at: 0.9, life: 0.8, x: 0.9, y: 1.0, size: 0.9)
        // smug flick of the hair, huff
        let sat = SK.b(t, 2.4, 2.8, 3.8, 4.2)
        p.happyEyes = max(p.happyEyes, 0.8 * sat)
        p.headRoll += 0.15 * sat
        p.headPitch -= 0.1 * sat
        p.flipperRaiseL += 0.3 * sat; p.flipperRaiseR += 0.3 * sat
        SK.puffSprite(&p, t, .puff, .head, from: 2.6, to: 3.4, x: -0.7, y: 0.0, size: 0.4)
        return p
    }
}
