import Foundation
import simd

// A6 bow stuck, A7 wet feet, A8 tripped by scarf, A9 gets a fright, A10 bad hair day, S1 bow theft, S3 fish stealing.
enum CoupleClipsStoryMore {
    static let all: [any PetReaction.Type] =
        SK.pair(BowStuckHer.self) + SK.pair(BowStuckHim.self)
        + SK.pair(WetFeetHer.self) + SK.pair(WetFeetHim.self)
        + SK.pair(ScarfHer.self) + SK.pair(ScarfHim.self)
        + SK.pair(FrightHer.self) + SK.pair(FrightHim.self)
        + SK.pair(HairDayHer.self) + SK.pair(HairDayHim.self)
        + SK.pair(BowTheftHer.self) + SK.pair(BowTheftHim.self)
        + SK.pair(FishStealHer.self) + SK.pair(FishStealHim.self)
        + SK.pair(FishBackHer.self) + SK.pair(FishBackHim.self)
}

// MARK: - A6 bow stuck

/// Her bow is snagged; he "helps", tugs, makes it worse; it pops off; she pouts, he fixes it gently.
enum BowStuckHer: PetReaction {
    static let name = "couple-bowstuck-her", title = "Couple: bow stuck (her)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.3 * on
        // she tilts her head, a bit worried, as he tugs (1.0 - 3.0): head yanked sideways
        let tug = SK.b(t, 1.0, 1.2, 2.8, 3.0)
        let pull = tug * (0.5 + 0.5 * SK.wv(t, 2.5))
        p.headRoll += -0.3 * pull
        p.rootRoll += -0.06 * pull
        p.eyeOpen = min(1.1, 1 - 0.3 * tug + 0.0)
        p.flipperRaiseL += 0.3 * tug; p.flipperRaiseR += 0.3 * tug
        p.squash += 0.02 * pull
        p.headPitch += 0.08 * tug
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 1.6, to: 3.0, x: -0.6, y: 0.4, size: 0.3)
        // pop at 3.0: bow flies up and away, she is startled, then pouts
        let pp = SK.pulse(t, 3.1, 0.15)
        p.rootY += 0.15 * pp
        p.eyeOpen += 0.15 * pp
        p.headRoll += 0.2 * pp
        SK.pop(&p, t, at: 3.05, life: 0.7, x: -0.5, y: 0.8, size: 0.6)
        if t > 3.0 && t < 4.3 {
            let u = (t - 3.0) / 1.3
            p.sprites += SK.bow(-0.2 - 0.4 * u, 0.6 + 1.3 * sin(u * .pi * 0.9), anchor: .head, size: 0.6, rot: u * 8, alpha: 1 - SK.s(u, 0.7, 1.0), z: 1.0)
        }
        let pout = SK.b(t, 3.4, 3.8, 4.8, 5.3)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.3 * pout)
        p.headPitch += 0.12 * pout
        p.squash -= 0.05 * pout
        p.headYaw += -0.25 * pout
        SK.crossed(&p, SK.b(t, 3.6, 3.9, 4.6, 5.0))
        SK.puffSprite(&p, t, .angerMark, .head, from: 3.5, to: 4.5, x: 0.6, y: 0.65, size: 0.35)
        // he fixes it gently: she relaxes, happy, a blush
        let fx = SK.b(t, 4.8, 5.1, 5.7, 5.95)
        p.happyEyes = max(p.happyEyes, fx)
        p.headRoll += -0.18 * fx
        p.headPitch += -0.05 * fx
        return p
    }
}

enum BowStuckHim: PetReaction {
    static let name = "couple-bowstuck-him", title = "Couple: bow stuck (him)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // "helps": reaches up with both flippers, tugs rhythmically, face scrunched
        let help = SK.b(t, 0.5, 0.9, 3.0, 3.2)
        p.flipperRaiseL += 1.4 * help; p.flipperRaiseR += 0.6 * help
        p.flipperSwingL += 0.3 * help
        let tug = SK.b(t, 1.0, 1.2, 2.8, 3.0)
        let pull = tug * (0.5 + 0.5 * SK.wv(t, 2.5))
        p.bodyLean += -0.2 * pull + 0.05 * help
        p.rootX += 0.1 * pull
        p.eyeOpen = 1 - 0.4 * tug
        p.beakOpen += 0.06 * tug
        p.rootY += 0.08 * help
        // pop: falls on his bottom backwards, bow in the air
        let fall = SK.b(t, 3.0, 3.15, 3.6, 4.0)
        p.rootRoll += -0.4 * fall
        p.rootY += -0.1 * fall
        p.eyeOpen += 0.2 * SK.b(t, 3.0, 3.1, 3.4, 3.7)
        p.flipperRaiseL += 1.0 * SK.b(t, 3.0, 3.1, 3.4, 3.7); p.flipperRaiseR += 1.0 * SK.b(t, 3.0, 3.1, 3.4, 3.7)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.5, to: 4.6, x: -0.5, y: 0.4, size: 0.3)
        // catches the bow (3.9), tiptoes back, gently re-ties it with careful flipper moves
        let ct = SK.b(t, 3.7, 3.95, 4.8, 5.1)
        p.flipperRaiseL += 0.7 * ct
        let care = SK.b(t, 4.8, 5.1, 5.7, 5.95)
        p.flipperRaiseL += 1.0 * care; p.flipperSwingL += 0.4 * care * SK.wv(t, 3)
        p.bodyLean += 0.08 * care
        p.happyEyes = max(p.happyEyes, 0.7 * care)
        p.headRoll += -0.1 * care
        if t > 3.9 && t < 5.2 {
            let a = SK.s(t, 3.9, 4.1) * (1 - SK.s(t, 4.9, 5.2))
            p.sprites += SK.bow(0.85, 1.3 + 0.1 * SK.wv(t, 2), anchor: .root, size: 0.55, rot: 0.2, alpha: a, z: 1.1)
        }
        return p
    }
}

// MARK: - A7 wet feet

enum WetFeetHer: PetReaction {
    static let name = "couple-wet-her", title = "Couple: wet feet (her)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.25 * on
        // steps into the puddle at 0.9: splash, eyes wide, then shivers (1.4 - 4.5)
        let st = SK.pulse(t, 0.95, 0.15)
        p.feetLiftL += 0.12 * st
        p.rootY += 0.03 * st
        p.eyeOpen += 0.15 * SK.b(t, 0.9, 1.0, 1.4, 1.7)
        let sh = SK.b(t, 1.3, 1.7, 4.3, 4.8)
        p.rootX += 0.015 * sh * SK.wv(t, 14)
        p.squash += 0.02 * sh * SK.wv(t, 14)
        p.flipperRaiseL += 0.2 * sh; p.flipperRaiseR += 0.2 * sh
        p.feetLiftL += 0.04 * sh * max(0, SK.wv(t, 3)); p.feetLiftR += 0.04 * sh * max(0, SK.wv(t, 3, .pi))
        p.eyeOpen = min(p.eyeOpen, 1 - 0.25 * SK.b(t, 1.8, 2.1, 4.0, 4.6))
        p.sprites.append(SK.sp(.puddle, .root, x: 0.0, y: 0.05, z: 1.2, size: 1.1, alpha: SK.s(t, 0.2, 0.5) * (1 - SK.s(t, 4.8, 5.6))))
        if t > 0.9 && t < 1.7 {
            let u = (t - 0.9) / 0.8
            for i in 0..<4 {
                p.sprites.append(SK.sp(.raindrop, .root, x: -0.3 + 0.2 * Double(i) + 0.15 * Hash.signed(i + 120), y: 0.1 + 0.6 * sin(u * .pi) * (0.6 + 0.4 * Hash.unit(i + 125)), z: 1.3, size: 0.22, alpha: 1 - u))
            }
        }
        if sh > 0.01 {
            p.sprites.append(SK.sp(.shiverLines, .head, x: -0.75, y: 0.0, z: 0.9, size: 0.45, alpha: sh * (0.6 + 0.4 * SK.wv(t, 5))))
            p.sprites.append(SK.sp(.shiverLines, .head, x: 0.75, y: 0.0, z: 0.9, size: 0.45, alpha: sh * (0.6 + 0.4 * SK.wv(t, 5)), flip: true))
        }
        // glares at his laugh (2.6 - 3.8), then melts as he warms her feet (4.3 +)
        SK.angry(&p, t, 2.6, 3.9, mark: true, scale: 0.7)
        let mt = SK.b(t, 4.5, 4.9, 5.6, 6.0)
        p.happyEyes = max(p.happyEyes, mt)
        p.squash += 0.03 * mt
        p.headRoll += 0.15 * mt
        p.flipperRaiseL += -0.4 * mt; p.flipperRaiseR += -0.4 * mt
        p.flipperSwingL += 0.5 * mt; p.flipperSwingR += 0.5 * mt
        SK.puffSprite(&p, t, .heart, .head, from: 4.8, to: 5.9, x: 0.4, y: 0.9, size: 0.3)
        return p
    }
}

enum WetFeetHim: PetReaction {
    static let name = "couple-wet-him", title = "Couple: wet feet (him)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        SK.laugh(&p, t, 1.7, 3.2)
        let pt = SK.b(t, 1.8, 2.1, 3.0, 3.3)
        p.flipperRaiseL += 0.8 * pt; p.flipperSwingL += 1.1 * pt
        // sees she is shivering/cross: gulps, then kneels (squash down), warms her feet with both flippers
        let g = SK.b(t, 3.2, 3.5, 3.9, 4.2)
        p.eyeOpen = min(p.eyeOpen, 1 + 0.1 * g)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.3, to: 4.3, x: -0.5, y: 0.35, size: 0.3)
        let kn = SK.b(t, 4.0, 4.5, 5.6, 6.0)
        p.bodyLean += 0.35 * kn
        p.squash -= 0.1 * kn
        p.rootX += 0.3 * kn
        p.rootY -= 0.05 * kn
        p.flipperRaiseL += 0.2 * kn; p.flipperRaiseR += 0.2 * kn
        p.flipperSwingL += 1.0 * kn + 0.2 * kn * SK.wv(t, 4); p.flipperSwingR += 1.0 * kn
        p.happyEyes = max(p.happyEyes, 0.8 * kn)
        p.headPitch += 0.2 * kn
        SK.puffSprite(&p, t, .heart, .head, from: 4.8, to: 5.9, x: 0.6, y: 0.7, size: 0.25)
        return p
    }
}

// MARK: - A8 tripped by scarf

enum ScarfHer: PetReaction {
    static let name = "couple-scarf-her", title = "Couple: scarf trip (her)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.4, 5.8)
        p.rootYaw = 0.25 * on
        // the long scarf trails; her feet tangle at 1.0 and she topples forward (face-plant), stays tangled
        let tg = SK.b(t, 0.8, 1.0, 1.2, 1.4)
        p.feetLiftL += 0.06 * tg
        let fall = SK.s(t, 1.1, 1.5) * (1 - SK.s(t, 3.8, 4.3))
        p.rootRoll += 0.0
        p.bodyLean += 0.8 * fall
        p.rootY += -0.35 * fall
        p.rootX += 0.15 * fall
        p.headPitch += 0.2 * fall
        p.flipperRaiseL += 1.4 * SK.pulse(t, 1.3, 0.25) + 0.3 * fall; p.flipperRaiseR += 1.4 * SK.pulse(t, 1.3, 0.25) + 0.3 * fall
        p.eyeOpen += 0.15 * SK.b(t, 1.0, 1.1, 1.5, 1.8)
        p.beakOpen += 0.15 * SK.b(t, 1.0, 1.1, 1.5, 1.8)
        p.feetLiftL += 0.1 * fall * max(0, SK.wv(t, 3)); p.feetLiftR += 0.1 * fall * max(0, SK.wv(t, 3, 1.5))
        p.sprites.append(SK.sp(.bigScarf, .root, x: 0.1 + 0.1 * fall, y: 0.9 - 0.45 * fall, z: 1.2, size: 1.4, rot: 0.0 - 0.2 * fall))
        SK.pop(&p, t, at: 1.55, life: 0.7, x: 0.7, y: 0.5, size: 0.6)
        SK.puffSprite(&p, t, .puff, .root, from: 1.5, to: 2.2, x: 0.5, y: 0.2, size: 0.5)
        // untangles (3.8 - 4.4): gets up fuming, then chases (director)
        SK.dizzy(&p, t, 1.7, 2.8, sway: 0.5)
        SK.angry(&p, t, 3.6, 5.6)
        p.headYaw += 0.4 * SK.b(t, 3.8, 4.2, 5.2, 5.6)
        p.rootYaw += 0.3 * SK.b(t, 4.0, 4.4, 5.2, 5.6)
        let un = SK.b(t, 3.7, 4.0, 4.4, 4.7)
        p.rootY += 0.0
        p.flipperRaiseL += 1.0 * un * SK.wv(t, 6)
        return p
    }
}

enum ScarfHim: PetReaction {
    static let name = "couple-scarf-him", title = "Couple: scarf trip (him)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.4, 5.8)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        p.eyeOpen += 0.12 * SK.b(t, 1.0, 1.2, 1.7, 2.0)
        p.rootY += 0.06 * SK.pulse(t, 1.35, 0.1)
        SK.laugh(&p, t, 1.8, 3.9)
        let rl = SK.b(t, 1.9, 2.2, 3.7, 4.0)
        p.rootRoll += 0.1 * rl * SK.wv(t, 1.9)
        p.flipperRaiseL += 0.8 * rl; p.flipperSwingL += 1.0 * rl
        // she gets up: he stops laughing, edges away, gulps; ready to run
        let g = SK.b(t, 3.8, 4.1, 5.3, 5.7)
        p.eyeOpen = min(p.eyeOpen, 1 + 0.12 * g)
        p.rootX += -0.1 * g
        p.rootYaw += -0.2 * g
        p.bodyLean += 0.1 * g
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.9, to: 5.6, x: -0.5, y: 0.35, size: 0.3)
        SK.puffSprite(&p, t, .exclamation, .head, from: 4.0, to: 5.0, x: 0.55, y: 0.7, size: 0.32)
        return p
    }
}

// MARK: - A9 gets a fright

enum FrightHer: PetReaction {
    static let name = "couple-fright-her", title = "Couple: fright (her)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.0, 5.4)
        p.rootYaw = 0.25 * on
        // a fake spider drops from above at 1.0 (swinging on a thread), she leaps into his arms at 1.3
        let leap = SK.b(t, 1.1, 1.3, 1.8, 2.2)
        p.rootY += 0.5 * SK.pulse(t, 1.4, 0.3)
        p.rootX += 0.45 * leap
        p.bodyLean += 0.1 * leap
        p.squash += 0.2 * SK.pulse(t, 1.4, 0.3)
        p.eyeOpen += 0.18 * SK.b(t, 1.0, 1.1, 2.2, 2.6)
        p.beakOpen += 0.2 * SK.b(t, 1.1, 1.2, 2.2, 2.5)
        p.flipperRaiseL += 1.5 * leap + 0.0; p.flipperRaiseR += 1.5 * leap
        p.flipperSwingL += 0.5 * leap
        p.feetLiftL += 0.15 * leap; p.feetLiftR += 0.15 * leap
        let drop = SK.s(t, 0.4, 1.0) * (1 - SK.s(t, 2.0, 2.4))
        if drop > 0.01 {
            p.sprites.append(SK.sp(.fakeSpider, .head, x: 0.2, y: 2.2 - 1.4 * SK.s(t, 0.4, 1.0) + 0.1 * SK.wv(t, 2), z: 1.1, size: 0.55, alpha: 1))
        }
        SK.pop(&p, t, at: 1.2, life: 0.8, x: 0.0, y: 1.0, size: 0.8)
        // realises it is fake; dismount; glare; pinch at 4.0
        let gl = SK.b(t, 2.6, 3.0, 4.6, 5.1)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.4 * gl)
        SK.angry(&p, t, 2.8, 5.2, scale: 0.9)
        let pi = SK.pulse(t, 4.0, 0.12) + SK.pulse(t, 4.35, 0.12)
        p.flipperRaiseL += 0.9 * SK.b(t, 3.6, 3.8, 4.5, 4.8); p.flipperSwingL += 1.1 * pi
        p.rootX += 0.1 * pi
        p.bodyLean += 0.1 * SK.b(t, 3.6, 3.8, 4.5, 4.8)
        if t > 4.0 && t < 4.9 {
            let u = (t - 4.0) / 0.9
            p.sprites.append(SK.sp(.impact, .root, x: 1.0, y: 1.2, z: 1.2, size: 0.4 + 0.3 * u, alpha: 1 - SK.s(u, 0.3, 1)))
        }
        return p
    }
}

enum FrightHim: PetReaction {
    static let name = "couple-fright-him", title = "Couple: fright (him)"
    static let duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.0, 5.4)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // dangles the spider on a thread (arm up holding it), grins; she lands on him: he staggers
        let hold = SK.b(t, 0.2, 0.5, 1.1, 1.4)
        p.flipperRaiseL += 1.3 * hold; p.flipperSwingL += 0.2 * hold
        p.happyEyes = max(p.happyEyes, 0.7 * SK.b(t, 0.4, 0.7, 1.1, 1.3))
        if hold > 0.01 { p.sprites.append(SK.sp(.fakeSpider, .root, x: 0.7, y: 2.3 - 1.0 * SK.s(t, 0.4, 1.0), z: 1.1, size: 0.5, alpha: hold * (1 - SK.s(t, 1.2, 1.4)))) }
        let land = SK.b(t, 1.3, 1.45, 2.4, 3.0)
        p.rootX += -0.15 * land
        p.rootY += -0.08 * land
        p.squash -= 0.08 * land
        p.bodyLean += -0.15 * land
        p.flipperRaiseL += 0.9 * land; p.flipperRaiseR += 0.9 * land
        p.eyeOpen += 0.1 * SK.b(t, 1.3, 1.4, 1.8, 2.2)
        SK.laugh(&p, t, 2.2, 3.7, amp: 1.0)
        // pinched at 4.1: ow, squash, eyes shut
        let ow = SK.b(t, 4.0, 4.1, 4.5, 4.9)
        p.squash -= 0.12 * ow
        p.eyeOpen = min(p.eyeOpen, 1 - 0.6 * ow)
        p.headPitch += 0.2 * ow
        p.rootX -= 0.1 * ow
        p.beakOpen += 0.15 * ow
        p.flipperRaiseL += 0.5 * ow; p.flipperRaiseR += 0.5 * ow
        SK.pop(&p, t, at: 4.1, life: 0.7, x: 0.6, y: 0.8, size: 0.6)
        return p
    }
}

// MARK: - A10 bad hair day

enum HairDayHer: PetReaction {
    static let name = "couple-hairday-her", title = "Couple: bad hair day (her)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.25 * on
        // gust (0.3 - 2.0): feathers/bow blown, body leans, head pushed around
        let wind = SK.b(t, 0.3, 0.7, 1.9, 2.4)
        p.rootRoll += 0.08 * wind * (0.7 + 0.3 * SK.wv(t, 2.6))
        p.rootX += -0.08 * wind
        p.headRoll += -0.2 * wind * (0.6 + 0.4 * SK.wv(t, 3.4))
        p.eyeOpen = min(p.eyeOpen, 1 - 0.4 * wind)
        p.flipperRaiseL += 0.5 * wind; p.flipperRaiseR += 0.4 * wind
        if wind > 0.01 {
            for i in 0..<3 {
                p.sprites.append(SK.sp(.windLines, .root, x: 0.6 + 0.2 * Double(i % 2), y: 0.6 + 0.6 * Double(i), z: 1.0, size: 0.8, alpha: wind * (0.6 + 0.4 * SK.wv(t, 4, Double(i)))))
            }
        }
        // sees a mess: horrified, pats her head (2.4 - 3.0), he teases with a comb; she grabs it (3.9)
        let pat = SK.b(t, 2.3, 2.6, 3.2, 3.5)
        p.flipperRaiseL += 1.3 * pat; p.flipperSwingL += 0.3 * pat * SK.wv(t, 5)
        p.eyeOpen += 0.1 * pat
        SK.angry(&p, t, 3.0, 4.4, mark: true, scale: 0.9)
        let gr = SK.b(t, 3.8, 4.0, 4.3, 4.6)
        p.flipperRaiseL += 1.0 * gr; p.flipperSwingL += 1.0 * gr
        p.rootX += 0.15 * gr
        p.bodyLean += 0.15 * gr
        // combs HIS feathers (4.6 - 5.8), satisfied
        let cb = SK.b(t, 4.6, 4.9, 5.7, 6.1)
        p.flipperRaiseL += 0.9 * cb; p.flipperSwingL += 0.4 * cb * SK.wv(t, 4)
        p.happyEyes = max(p.happyEyes, 0.8 * cb)
        p.headRoll += 0.12 * cb
        p.rootX += 0.1 * cb
        let comb = SK.s(t, 3.9, 4.1) * (1 - SK.s(t, 5.8, 6.1))
        if comb > 0.01 { p.sprites.append(SK.sp(.comb, .root, x: 0.9 + 0.2 * cb * SK.wv(t, 4), y: 1.4 + 0.2 * cb, z: 1.2, size: 0.5, rot: 0.5, alpha: comb)) }
        return p
    }
}

enum HairDayHim: PetReaction {
    static let name = "couple-hairday-him", title = "Couple: bad hair day (him)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // dangles a comb (offers it teasingly), snickers (1.8 - 3.8), she snatches it; he stands there, gets combed
        let off = SK.b(t, 1.6, 2.0, 3.7, 3.9)
        p.flipperRaiseL += 0.9 * off; p.flipperSwingL += 0.6 * off + 0.3 * off * SK.wv(t, 4)
        SK.laugh(&p, t, 2.2, 3.6, amp: 0.7)
        let comb = SK.s(t, 1.5, 1.8) * (1 - SK.s(t, 3.8, 4.0))
        if comb > 0.01 { p.sprites.append(SK.sp(.comb, .root, x: 0.9, y: 1.4, z: 1.2, size: 0.5, rot: -0.4, alpha: comb)) }
        let sn = SK.pulse(t, 3.95, 0.12)
        p.rootX += -0.1 * sn
        p.eyeOpen += 0.12 * sn
        // gets combed: eyes close happily, head rocks, ruffled tuft fixed
        let cb = SK.b(t, 4.6, 4.9, 5.7, 6.1)
        p.happyEyes = max(p.happyEyes, cb)
        p.headRoll += 0.15 * cb * SK.wv(t, 2.5)
        p.headPitch += 0.1 * cb
        p.squash += 0.02 * cb
        SK.puffSprite(&p, t, .sparkle, .head, from: 5.2, to: 6.0, x: 0.4, y: 0.7, size: 0.28)
        return p
    }
}

// MARK: - S1 bow theft

/// She notices her bow is gone, stares, then gets it back with a nod.
enum BowTheftHer: PetReaction {
    static let name = "couple-bowtheft-her", title = "Couple: bow theft (her)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.25 * on
        // he reaches from behind (0.8) and snatches: she jerks, pats the empty spot, turns and stares (flat face)
        let sn = SK.pulse(t, 1.0, 0.15)
        p.rootY += 0.12 * sn
        p.eyeOpen += 0.15 * sn
        p.headRoll += -0.2 * SK.b(t, 0.8, 1.0, 1.2, 1.5)
        let pat = SK.b(t, 1.4, 1.7, 2.3, 2.6)
        p.flipperRaiseL += 1.3 * pat; p.flipperSwingL += 0.3 * pat * SK.wv(t, 5)
        p.headYaw += 0.1 * pat
        SK.pop(&p, t, at: 1.2, life: 0.8, x: -0.4, y: 0.9, size: 0.7)
        let st = SK.b(t, 2.5, 2.9, 4.4, 4.9)
        p.headYaw += 0.45 * st
        p.rootYaw += 0.35 * st
        p.eyeOpen = min(p.eyeOpen, 1 - 0.35 * st)
        SK.crossed(&p, SK.b(t, 2.8, 3.1, 4.4, 4.9))
        SK.puffSprite(&p, t, .ellipsis, .head, from: 3.0, to: 4.6, x: 0.0, y: 0.95, size: 0.45)
        SK.angry(&p, t, 3.6, 4.9, mark: true, scale: 0.7)
        // he returns the bow with a bow: she takes it back, accepting nod, tiny smile
        let nd = SK.b(t, 4.9, 5.1, 5.6, 6.0)
        p.headPitch += 0.15 * nd
        p.happyEyes = max(p.happyEyes, 0.8 * nd)
        p.headRoll += -0.12 * nd
        let rt = SK.s(t, 4.8, 5.3)
        if rt > 0 && rt < 1 {
            p.sprites += SK.bow(0.9 - 1.2 * rt, 1.3 + 0.8 * rt, anchor: .root, size: 0.55, rot: rt * 3, alpha: 1, z: 1.1)
        }
        return p
    }
}

/// He steals the bow, wears it and struts like a model, then gives it back with a deep bow.
enum BowTheftHim: PetReaction {
    static let name = "couple-bowtheft-him", title = "Couple: bow theft (him)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // sneaks up (0.2 - 0.8), snatches (1.0) with a quick flipper, holds it up in triumph
        let sk = SK.b(t, 0.2, 0.5, 0.8, 1.0)
        p.bodyLean += 0.1 * sk
        p.rootX += 0.15 * sk
        p.flipperRaiseL += 1.3 * SK.b(t, 0.6, 0.9, 1.2, 1.5)
        p.flipperSwingL += 0.5 * SK.pulse(t, 1.0, 0.1)
        p.happyEyes = max(p.happyEyes, 0.8 * SK.b(t, 1.1, 1.4, 1.9, 2.2))
        // wears it on his head and struts (2.2 - 4.4): alternating hip sway, flipper on "hip", nose up
        let w = SK.b(t, 2.2, 2.5, 4.3, 4.7)
        p.rootRoll += 0.09 * w * SK.wv(t, 1.6)
        p.headRoll += 0.12 * w * SK.wv(t, 1.6, 1.0)
        p.headPitch += -0.15 * w
        p.rootY += 0.03 * w * abs(SK.wv(t, 1.6))
        p.flipperRaiseL += 0.5 * w; p.flipperRaiseR += 0.5 * w
        p.happyEyes = max(p.happyEyes, 0.8 * w)
        p.beakOpen += 0.04 * w
        p.feetLiftL += 0.05 * w * max(0, SK.wv(t, 1.6)); p.feetLiftR += 0.05 * w * max(0, SK.wv(t, 1.6, .pi))
        // gives it back with a deep bow (4.7 - 5.6)
        let bw = SK.b(t, 4.7, 5.1, 5.4, 5.9)
        p.bodyLean += 0.4 * bw
        p.headPitch += 0.25 * bw
        p.flipperRaiseL += 0.9 * bw; p.flipperSwingL += 0.9 * bw
        let own = SK.s(t, 1.1, 1.3) * (1 - SK.s(t, 4.6, 4.7))
        if own > 0.01 {
            let onHead = SK.s(t, 1.9, 2.4)
            let y = 1.5 + (0.75 - 1.5) * 0 + 0.0
            _ = y
            p.sprites += SK.bow(0.85 * (1 - onHead), (1.9 + 0.2 * SK.wv(t, 2)) * (1 - onHead) + 0.95 * onHead * 0 + 0.0, anchor: .root, size: 0.55, rot: 0.2, alpha: own * (1 - onHead), z: 1.1)
            if onHead > 0.01 { p.sprites += SK.bow(0.0, 0.85 + 0.3 * SK.wv(t, 1.6) * 0.0 + 0.05 * w * SK.wv(t, 1.6), anchor: .head, size: 0.6, rot: 0.15 * w * SK.wv(t, 1.6), alpha: own * onHead, z: 1.0) }
        }
        if bw > 0.01 { p.sprites += SK.bow(0.95, 1.25 - 0.1 * bw, anchor: .root, size: 0.55, rot: 0.3, alpha: bw, z: 1.1) }
        return p
    }
}

// MARK: - S3 fish stealing

/// She holds her fish and looks away; he swipes it; she notices (shock), then angry she chases (director).
enum FishStealHer: PetReaction {
    static let name = "couple-fishsteal-her", title = "Couple: fish stolen (her)"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.2, 4.6)
        p.rootYaw = -0.1 * on
        // looks away admiring the view (head away from him), fish in her left flipper hanging down
        let away = SK.b(t, 0.0, 0.3, 1.9, 2.3)
        p.headYaw += -0.6 * away
        p.happyEyes = max(p.happyEyes, 0.7 * away)
        p.rootRoll += 0.02 * away * SK.wv(t, 0.8)
        let hold = SK.b(t, 0.0, 0.2, 1.7, 1.9)
        p.flipperRaiseL += 0.5 * hold; p.flipperSwingL += 0.6 * hold
        if hold > 0.01 {
            p.sprites.append(SK.sp(.fish, .root, x: 0.85, y: 0.85, z: 1.1, size: 0.65, rot: 0.4, alpha: 1 - SK.s(t, 1.75, 1.8)))
        }
        // fish gone at 1.8: notices, spins around: shock, eyes wide, "!" then furious
        let sh = SK.b(t, 2.0, 2.2, 3.0, 3.3)
        p.headYaw += 0.9 * SK.s(t, 1.9, 2.2)
        p.rootYaw += 0.4 * SK.s(t, 1.9, 2.2)
        p.eyeOpen += 0.15 * sh
        p.beakOpen += 0.15 * sh
        p.flipperRaiseL += 0.8 * sh
        SK.pop(&p, t, at: 2.1, life: 0.8, x: 0.7, y: 0.8, size: 0.8)
        SK.angry(&p, t, 2.8, 4.5, mark: true, scale: 1.0)
        p.squash += 0.04 * SK.pulse(t, 3.2, 0.2)
        p.rootX += 0.1 * SK.b(t, 3.6, 3.9, 4.1, 4.4)
        p.bodyLean += 0.15 * SK.b(t, 3.6, 3.9, 4.1, 4.4)
        return p
    }
}

enum FishStealHim: PetReaction {
    static let name = "couple-fishsteal-him", title = "Couple: fish stolen (him)"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 4.2, 4.6)
        p.rootYaw = 0.45 * on
        p.headYaw = 0.3 * on
        // tiptoes in (0.2 - 1.4), swipes the fish (1.7), hides it behind his back, whistles innocently
        let tip = SK.b(t, 0.2, 0.5, 1.4, 1.7)
        p.rootX += 0.15 * tip
        p.bodyLean += 0.1 * tip
        p.feetLiftL += 0.06 * tip * max(0, SK.wv(t, 3)); p.feetLiftR += 0.06 * tip * max(0, SK.wv(t, 3, .pi))
        p.eyeOpen = 1 - 0.2 * tip
        let sw = SK.pulse(t, 1.75, 0.12)
        p.flipperRaiseL += 1.0 * SK.b(t, 1.4, 1.65, 1.85, 2.1)
        p.flipperSwingL += 1.0 * sw
        p.rootX += 0.1 * sw
        let inn = SK.b(t, 2.1, 2.4, 3.2, 3.5)
        p.happyEyes = max(p.happyEyes, 0.9 * inn)
        p.headPitch += -0.15 * inn
        p.beakOpen += 0.06 * inn
        p.rootX -= 0.15 * inn
        SK.puffSprite(&p, t, .note, .head, from: 2.3, to: 3.3, x: 0.0, y: 0.9, size: 0.3)
        // she turns: he yelps and bolts (director chases)
        let yl = SK.b(t, 3.0, 3.2, 4.0, 4.4)
        p.eyeOpen += 0.15 * yl
        p.rootY += 0.2 * SK.pulse(t, 3.15, 0.15)
        p.flipperRaiseL += 1.0 * yl; p.flipperRaiseR += 1.0 * yl
        p.rootYaw += -0.4 * yl
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.2, to: 4.4, x: -0.5, y: 0.35, size: 0.3)
        // fish: in his flipper at 1.75 (front), then behind his back (hidden, tail peeks out)
        if t > 1.7 {
            let hid = SK.s(t, 2.0, 2.4) * (1 - SK.s(t, 3.1, 3.3))
            p.sprites.append(SK.sp(.fish, .root, x: 0.9 - 1.1 * hid, y: 1.1 - 0.3 * hid, z: 1.1 - 1.3 * hid, size: 0.65, rot: -0.3, alpha: 1, front: hid < 0.5))
        }
        return p
    }
}

/// Gives the fish back, gets a pinch (her), ow (him).
enum FishBackHer: PetReaction {
    static let name = "couple-fishback-her", title = "Couple: fish returned (her)"
    static let duration = 4.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 3.6, 4.0)
        p.rootYaw = 0.35 * on
        SK.crossed(&p, SK.b(t, 0.1, 0.4, 1.1, 1.4))
        p.eyeOpen = 1 - 0.3 * SK.b(t, 0.1, 0.4, 1.2, 1.6)
        SK.angry(&p, t, 0.0, 1.5, mark: false, scale: 0.7)
        // takes the fish (1.5), pinches (2.0, 2.3), satisfied
        let tk = SK.b(t, 1.3, 1.6, 2.0, 2.3)
        p.flipperRaiseL += 0.8 * tk; p.flipperSwingL += 0.9 * tk
        let pi = SK.pulse(t, 2.15, 0.1) + SK.pulse(t, 2.5, 0.1)
        p.flipperRaiseL += 0.6 * SK.b(t, 2.0, 2.1, 2.6, 2.8); p.flipperSwingL += 1.2 * pi
        p.rootX += 0.1 * pi
        let ok = SK.b(t, 2.8, 3.1, 3.6, 3.9)
        p.happyEyes = max(p.happyEyes, 0.9 * ok)
        p.headRoll += 0.12 * ok
        p.flipperRaiseL += 0.6 * ok
        let fy = SK.s(t, 1.2, 1.6) * (1 - SK.s(t, 3.8, 3.95))
        if fy > 0.01 { p.sprites.append(SK.sp(.fish, .root, x: 1.1 - 0.3 * SK.s(t, 1.2, 1.7), y: 1.2 - 0.3 * SK.s(t, 1.5, 2.0), z: 1.1, size: 0.65, rot: 0.3, alpha: fy)) }
        SK.puffSprite(&p, t, .impact, .root, from: 2.1, to: 2.7, x: 1.0, y: 1.2, size: 0.45)
        return p
    }
}

enum FishBackHim: PetReaction {
    static let name = "couple-fishback-him", title = "Couple: fish returned (him)"
    static let duration = 4.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 3.6, 4.0)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // sheepish bow, offers the fish with both flippers
        let off = SK.b(t, 0.2, 0.6, 1.6, 2.0)
        p.bodyLean += 0.18 * off
        p.headPitch += 0.15 * off
        p.flipperRaiseL += 0.8 * off; p.flipperSwingL += 0.9 * off
        p.flipperRaiseR += 0.3 * off
        p.eyeOpen += 0.08 * off
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 0.4, to: 1.6, x: -0.5, y: 0.35, size: 0.3)
        let gone = SK.s(t, 1.2, 1.5)
        if (1 - gone) > 0.01 { p.sprites.append(SK.sp(.fish, .root, x: 1.0, y: 1.1, z: 1.1, size: 0.65, rot: -0.3, alpha: 1 - gone)) }
        // pinched twice: ow ow
        let ow = SK.pulse(t, 2.15, 0.12) + SK.pulse(t, 2.5, 0.12)
        p.squash -= 0.15 * ow
        p.eyeOpen = min(p.eyeOpen, 1 - 0.6 * ow)
        p.rootX -= 0.08 * ow
        p.beakOpen += 0.12 * ow
        p.headPitch += 0.2 * ow
        let sm = SK.b(t, 2.8, 3.1, 3.6, 3.9)
        p.happyEyes = max(p.happyEyes, 0.8 * sm)
        p.headRoll += -0.12 * sm
        p.flipperRaiseL += 0.3 * sm
        return p
    }
}
