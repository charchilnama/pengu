import Foundation
import simd

// A1 ice-cream drop, A2 stuck in the snow, A3 dizzy spin, A4 hiccups, A5 sneeze (bow flies off).
enum CoupleClipsStoryMishap {
    static let all: [any PetReaction.Type] =
        SK.pair(IceCreamHer.self) + SK.pair(IceCreamHim.self)
        + SK.pair(SnowHer.self) + SK.pair(SnowHim.self)
        + SK.pair(SpinHer.self) + SK.pair(SpinHim.self)
        + SK.pair(HiccupHer.self) + SK.pair(HiccupHim.self)
        + SK.pair(SneezeHer.self) + SK.pair(SneezeHim.self)
}

// MARK: - A1 ice-cream drop

/// She licks her ice cream happily, the scoop falls with a splat, she freezes, glares, and melts when he gives her his.
enum IceCreamHer: PetReaction {
    static let name = "couple-icecream-her", title = "Couple: ice cream drops (her)"
    static let duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.9, 6.4)
        p.rootYaw = 0.25 * on
        // lick lick (0.3 - 1.4)
        let lick = SK.b(t, 0.3, 0.5, 1.4, 1.7)
        p.headPitch += 0.15 * lick * (0.5 + 0.5 * SK.wv(t, 3))
        p.happyEyes = max(p.happyEyes, 0.9 * lick)
        p.flipperRaiseL += 0.7 * lick; p.flipperSwingL += 0.8 * lick
        p.beakOpen += 0.1 * lick * max(0, SK.wv(t, 3))
        // drop at 1.7, splat at 2.0
        let drop = SK.s(t, 1.7, 2.0)
        let held = 1 - SK.s(t, 1.65, 1.7)
        if held > 0.01 { p.sprites.append(SK.sp(.iceCream, .root, x: 0.65, y: 1.5 + 0.03 * SK.wv(t, 3), z: 1.1, size: 0.7, rot: -0.1, alpha: 1)) }
        if drop > 0, t < 2.0 { p.sprites.append(SK.sp(.iceCream, .root, x: 0.65 + 0.1 * drop, y: 1.5 - 1.4 * drop * drop, z: 1.1, size: 0.55, rot: -0.1 - 1.5 * drop)) }
        let splat = SK.s(t, 2.0, 2.1) * (1 - SK.s(t, 5.0, 5.6))
        if splat > 0.01 { p.sprites.append(SK.sp(.splat, .root, x: 0.7, y: 0.1, z: 1.1, size: 0.7 * (0.8 + 0.2 * SK.s(t, 2.0, 2.3)), alpha: splat)) }
        // empty-handed shock, glare
        let shock = SK.b(t, 2.0, 2.15, 2.6, 2.9)
        p.eyeOpen = 1 + 0.15 * shock
        p.beakOpen += 0.15 * shock
        p.flipperRaiseL += 0.5 * shock
        p.squash += 0.08 * shock
        let gl = SK.b(t, 2.8, 3.2, 4.0, 4.4)
        p.eyeOpen = min(p.eyeOpen, 1 - 0.45 * gl)
        p.headPitch += 0.1 * gl
        SK.angry(&p, t, 3.0, 4.3, mark: true, scale: 0.8)
        SK.crossed(&p, SK.b(t, 3.1, 3.5, 3.9, 4.4))
        // his scoop arrives (4.3), she melts
        let take = SK.s(t, 4.4, 4.9)
        if take > 0.01 { p.sprites.append(SK.sp(.iceCream, .root, x: 1.5 - 0.85 * take, y: 1.45, z: 1.1, size: 0.7, rot: -0.1, alpha: 1 - SK.s(t, 5.9, 6.3))) }
        let melt = SK.b(t, 4.5, 4.9, 5.9, 6.3)
        p.happyEyes = max(p.happyEyes, melt)
        p.headRoll += 0.2 * melt
        p.squash += 0.02 * melt
        p.flipperRaiseL += 0.7 * SK.b(t, 4.6, 4.9, 5.9, 6.3); p.flipperSwingL += 0.8 * SK.b(t, 4.6, 4.9, 5.9, 6.3)
        for i in 0..<4 {
            let u = (t - (4.9 + 0.3 * Double(i))) / 1.1
            guard u > 0, u < 1 else { continue }
            p.sprites.append(SK.sp(.heart, .head, x: -0.3 + 0.7 * Hash.unit(i + 90), y: 0.5 + 1.0 * u, z: 0.5, size: 0.22, rot: 0.2 * Hash.signed(i + 95), alpha: SK.s(u, 0, 0.2) * (1 - SK.s(u, 0.6, 1))))
        }
        return p
    }
}

enum IceCreamHim: PetReaction {
    static let name = "couple-icecream-him", title = "Couple: ice cream drops (him)"
    static let duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.9, 6.4)
        p.rootYaw = 0.35 * on
        p.headYaw = 0.3 * on
        // his own scoop in his flipper, he nibbles it, then laughs when hers drops
        let offer = SK.s(t, 4.0, 4.5) * (1 - SK.s(t, 4.9, 5.3))
        let hold = SK.b(t, 0.0, 0.3, 5.0, 5.4)
        p.flipperRaiseL += 0.7 * hold
        p.flipperSwingL += 0.5 * hold + 0.5 * offer
        SK.laugh(&p, t, 2.0, 3.3)
        let po = SK.pulse(t, 2.05, 0.2)
        p.eyeOpen += 0.1 * po
        if hold > 0.01 {
            p.sprites.append(SK.sp(.iceCream, .root, x: 0.65 + 0.85 * offer, y: 1.45 + 0.03 * SK.wv(t, 3), z: 1.1, size: 0.7, rot: -0.1, alpha: hold * (1 - SK.s(t, 4.7, 4.95))))
        }
        // sees her glare: sweat, bows and offers
        let gl = SK.b(t, 3.2, 3.5, 4.0, 4.4)
        p.eyeOpen = min(p.eyeOpen, 1 + 0.1 * gl)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.3, to: 4.4, x: -0.55, y: 0.35, size: 0.3)
        let bow = SK.b(t, 3.9, 4.2, 4.9, 5.3)
        p.bodyLean += 0.15 * bow
        p.headPitch += 0.1 * bow
        p.happyEyes = max(p.happyEyes, 0.8 * SK.b(t, 4.9, 5.2, 5.9, 6.3))
        p.headRoll += -0.12 * SK.b(t, 4.9, 5.2, 5.9, 6.3)
        return p
    }
}

// MARK: - A2 stuck in the snow

enum SnowHer: PetReaction {
    static let name = "couple-snow-her", title = "Couple: stuck in the snow (her)"
    static let duration = 7.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 6.6, 7.0)
        p.rootYaw = 0.3 * on
        // runs up and dives head-first at 1.2: body upside-down, only the feet stick out of the snow
        let dive = SK.s(t, 0.9, 1.5) * (1 - SK.s(t, 4.0, 4.5))
        p.rootRoll = -3.14 * dive
        p.rootY = 2.4 * dive
        p.rootX = 0.0
        p.flipperRaiseL += 0.8 * dive; p.flipperRaiseR += 0.8 * dive
        let kick = SK.b(t, 1.8, 2.1, 3.9, 4.2)
        p.feetLiftL += 0.18 * kick * max(0, SK.wv(t, 3.2)); p.feetLiftR += 0.18 * kick * max(0, SK.wv(t, 3.2, .pi))
        p.rootRoll += 0.12 * kick * SK.wv(t, 3.2)
        // she gets poked at 2.5, 3.0 (wiggles harder)
        p.rootX += 0.05 * (SK.pulse(t, 2.6) + SK.pulse(t, 3.1))
        // pile of snow in front of her head / body
        let pile = SK.s(t, 0.9, 1.4) * (1 - SK.s(t, 4.4, 4.9))
        if pile > 0.01 {
            p.sprites.append(SK.sp(.snowPile, .world, x: 0.0, y: 0.5, z: 1.4, size: 1.7 * (0.5 + 0.5 * pile), alpha: pile))
        }
        for i in 0..<8 {
            let u = (t - 1.3 - 0.07 * Double(i)) / 0.9
            guard u > 0, u < 1 else { continue }
            p.sprites.append(SK.sp(.snowflake, .root, x: 0.45 + 0.9 * Hash.signed(i + 100) * u, y: 0.4 + 1.1 * u - 0.9 * u * u, z: 1.5, size: 0.2, alpha: 1 - u))
        }
        // pops out at 4.4 furious, snow on the head
        let pop = SK.pulse(t, 4.5, 0.25)
        p.rootY += 0.5 * pop
        p.squash += 0.1 * pop
        let snow = SK.b(t, 4.4, 4.6, 6.2, 6.6)
        if snow > 0.01 { p.sprites.append(SK.sp(.snowPile, .head, x: 0.0, y: 0.5, z: 0.7, size: 0.55, alpha: snow)) }
        SK.angry(&p, t, 4.5, 6.6)
        SK.crossed(&p, SK.b(t, 4.9, 5.3, 6.0, 6.6))
        p.headYaw += -0.4 * SK.b(t, 5.0, 5.5, 6.0, 6.6)
        // gets the flower with a huff, melts a bit at the end
        p.eyeOpen += 0.0
        SK.puffSprite(&p, t, .snowflake, .head, from: 4.5, to: 5.5, x: 0.5, y: 0.2, size: 0.25)
        return p
    }
}

enum SnowHim: PetReaction {
    static let name = "couple-snow-him", title = "Couple: stuck in the snow (him)"
    static let duration = 7.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 6.6, 7.0)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        p.eyeOpen = 1 + 0.12 * SK.b(t, 1.0, 1.3, 1.8, 2.1)
        // laughs, pokes the feet twice (flipper swing), snaps a photo (camera flash)
        SK.laugh(&p, t, 1.9, 3.3, amp: 0.8)
        let pk = SK.pulse(t, 2.6, 0.15) + SK.pulse(t, 3.1, 0.15)
        p.flipperRaiseL += 0.5 * SK.b(t, 2.3, 2.5, 3.2, 3.4)
        p.flipperSwingL += 1.0 * pk
        p.rootX += 0.08 * pk
        let ph = SK.b(t, 3.4, 3.6, 3.95, 4.15)
        p.flipperRaiseL += 1.0 * ph; p.flipperRaiseR += 1.0 * ph
        p.flipperSwingL += 0.6 * ph; p.flipperSwingR += 0.6 * ph
        p.happyEyes = max(p.happyEyes, ph)
        let fl = SK.pulse(t, 3.9, 0.1)
        if fl > 0.01 {
            p.sprites.append(SK.sp(.cameraFlash, .root, x: 0.7, y: 1.3, z: 1.4, size: 1.6 * fl + 0.3, alpha: fl))
        }
        // she pops out: he jumps back, gulps, then digs a flower out
        let sc = SK.b(t, 4.4, 4.6, 5.2, 5.6)
        p.rootX -= 0.2 * sc
        p.rootY += 0.35 * SK.pulse(t, 4.5, 0.2)
        p.eyeOpen += 0.15 * sc
        p.flipperRaiseL += 1.0 * SK.pulse(t, 4.5, 0.4); p.flipperRaiseR += 1.0 * SK.pulse(t, 4.5, 0.4)
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 4.7, to: 6.2, x: -0.55, y: 0.35, size: 0.32)
        let fo = SK.b(t, 5.6, 5.9, 6.4, 6.8)
        p.flipperRaiseL += 0.6 * fo; p.flipperSwingL += 0.9 * fo
        p.bodyLean += 0.12 * fo
        if fo > 0.01 { p.sprites.append(SK.sp(.flower, .root, x: 0.95, y: 1.2, z: 1.0, size: 0.6, rot: -0.1, alpha: fo)) }
        return p
    }
}

// MARK: - A3 dizzy spin

enum SpinHer: PetReaction {
    static let name = "couple-spin-her", title = "Couple: dizzy spin (her)"
    static let duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 6.0, 6.4)
        p.rootYaw = 0.25 * on
        // spins three turns (0.5 - 2.6), stops wobbling; pushed at 3.4 for 1.5 turns, bumps the wall at 4.7
        let sp1 = SK.s(t, 0.5, 2.6)
        let sp2 = SK.s(t, 3.4, 4.6)
        let total = 0.25 * on + (3 * 2 * .pi) * sp1 + (1 * 2 * .pi) * sp2
        p.rootYaw = atan2(sin(total), cos(total))
        let spin = SK.b(t, 0.5, 0.8, 2.4, 2.7) + SK.b(t, 3.4, 3.6, 4.5, 4.7)
        p.flipperRaiseL += 1.0 * spin; p.flipperRaiseR += 1.0 * spin
        p.happyEyes = max(p.happyEyes, 0.9 * SK.b(t, 0.6, 1.0, 2.2, 2.7))
        p.rootRoll += 0.1 * spin * SK.wv(t, 1.2)
        p.rootX += -0.5 * SK.s(t, 3.5, 4.6) * (1 - SK.s(t, 4.7, 5.1))
        SK.dizzy(&p, t, 2.4, 6.0, sway: 1.5)
        // wall bump at 4.7
        let bump = SK.pulse(t, 4.75, 0.12)
        p.rootX += -0.15 * bump
        p.squash -= 0.15 * bump
        p.rootWidth += 0.15 * bump
        if t > 4.65 && t < 5.5 {
            let u = (t - 4.65) / 0.8
            p.sprites.append(SK.sp(.impact, .root, x: -0.9, y: 1.2, z: 1.2, size: 0.8 + 0.4 * u, alpha: 1 - SK.s(u, 0.4, 1)))
        }
        SK.angry(&p, t, 5.2, 6.3)
        return p
    }
}

enum SpinHim: PetReaction {
    static let name = "couple-spin-him", title = "Couple: dizzy spin (him)"
    static let duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 6.0, 6.4)
        p.rootYaw = 0.4 * on
        p.headYaw = 0.3 * on
        // claps along, then pushes her at 3.2 (leans, flipper out), laughs, runs when she gets cross
        let cl = SK.b(t, 0.6, 0.9, 2.5, 2.8)
        p.flipperRaiseL += 0.6 * cl; p.flipperRaiseR += 0.6 * cl
        p.flipperSwingL += 0.4 * cl * SK.wv(t, 4); p.flipperSwingR -= 0.4 * cl * SK.wv(t, 4)
        p.happyEyes = max(p.happyEyes, 0.8 * cl)
        p.headRoll += 0.15 * cl * SK.wv(t, 1.5)
        let push = SK.b(t, 3.0, 3.3, 3.5, 3.8)
        p.bodyLean += 0.2 * push
        p.rootX += 0.15 * push
        p.flipperRaiseL += 0.8 * push; p.flipperSwingL += 1.2 * push
        p.eyeOpen += 0.1 * SK.b(t, 3.0, 3.2, 3.6, 3.9)
        SK.laugh(&p, t, 3.8, 5.0)
        let gulp = SK.b(t, 5.0, 5.3, 6.0, 6.3)
        p.eyeOpen = min(p.eyeOpen, 1 + 0.12 * gulp)
        p.rootX -= 0.15 * gulp
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 5.1, to: 6.3, x: -0.55, y: 0.35, size: 0.32)
        SK.puffSprite(&p, t, .exclamation, .head, from: 5.0, to: 5.8, x: 0.55, y: 0.7, size: 0.32)
        return p
    }
}

// MARK: - A4 hiccups

enum HiccupHer: PetReaction {
    static let name = "couple-hiccup-her", title = "Couple: hiccups (her)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.2 * on
        // hic at 0.7, 1.5, 2.3, 3.0 (hiccup = quick jolt up with "hic" pop)
        var jolt = 0.0
        for c in [0.7, 1.5, 2.3, 3.0] {
            let k = SK.pulse(t, c, 0.1)
            jolt += k
            if k > 0.01 || (t > c && t < c + 0.5) {
                let u = (t - c) / 0.5
                if u > 0, u < 1 {
                    p.sprites.append(SK.sp(.popText, .head, x: 0.6, y: 0.75 + 0.2 * u, z: 1.0, size: 0.5 * (1 + 0.2 * sin(u * .pi)), rot: 0.15, alpha: 1 - SK.s(u, 0.5, 1)))
                }
            }
        }
        p.rootY += 0.18 * jolt
        p.squash += 0.15 * jolt
        p.headPitch -= 0.15 * jolt
        p.flipperRaiseL += 0.4 * jolt; p.flipperRaiseR += 0.4 * jolt
        p.eyeOpen = 1 + 0.1 * jolt
        // BOO at 3.5: leaps (arms up, eyes wide), lands, hiccups gone
        let leap = SK.pulse(t, 3.65, 0.35)
        p.rootY += 0.7 * leap
        p.squash += 0.2 * leap
        p.flipperRaiseL += 1.4 * leap; p.flipperRaiseR += 1.4 * leap
        p.eyeOpen += 0.15 * SK.b(t, 3.5, 3.6, 4.0, 4.4)
        p.beakOpen += 0.2 * SK.b(t, 3.5, 3.6, 3.9, 4.2)
        p.rootX += 0.15 * SK.b(t, 3.5, 3.8, 4.0, 4.4)
        SK.pop(&p, t, at: 3.55, life: 0.7, x: 0.0, y: 1.0, size: 0.8)
        // relieved: thanks him, happy; then bonks him at 5.0
        let th = SK.b(t, 4.4, 4.7, 5.0, 5.3)
        p.happyEyes = max(p.happyEyes, th)
        p.flipperRaiseL += -0.6 * th; p.flipperRaiseR += -0.6 * th
        p.flipperSwingL += 0.6 * th; p.flipperSwingR += 0.6 * th
        p.headRoll += 0.15 * th
        let bonk = SK.pulse(t, 5.25, 0.12)
        p.flipperRaiseL += 1.2 * bonk
        p.flipperSwingL += 1.3 * bonk
        p.bodyLean += 0.15 * bonk
        p.rootX += 0.15 * bonk
        SK.angry(&p, t, 5.1, 6.0, mark: true, scale: 0.8)
        if t > 5.2 && t < 5.8 {
            let u = (t - 5.2) / 0.6
            p.sprites.append(SK.sp(.impact, .root, x: 1.3, y: 1.6, z: 1.2, size: 0.6 + 0.4 * u, alpha: 1 - SK.s(u, 0.4, 1)))
        }
        return p
    }
}

enum HiccupHim: PetReaction {
    static let name = "couple-hiccup-him", title = "Couple: hiccups (him)"
    static let duration = 6.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.8, 6.2)
        p.rootYaw = 0.35 * on
        p.headYaw = 0.3 * on
        // watches the hiccups with a concerned face, then gets an idea (lightbulb), sneaks back, jumps out
        p.headRoll += -0.12 * SK.b(t, 0.6, 1.0, 2.6, 3.0)
        p.eyeOpen += 0.08 * SK.b(t, 0.6, 1.0, 2.6, 3.0)
        let idea = SK.b(t, 2.6, 2.8, 3.1, 3.3)
        SK.puffSprite(&p, t, .lightbulb, .head, from: 2.4, to: 3.2, x: 0.0, y: 0.95, size: 0.5)
        p.flipperRaiseL += 0.8 * idea
        let sneak = SK.b(t, 2.9, 3.2, 3.4, 3.5)
        p.rootX += -0.2 * sneak
        p.bodyLean += 0.1 * sneak
        p.rootY += 0.03 * sneak * abs(SK.wv(t, 5))
        // BOO at 3.5: pounces with arms raised, big grin
        let boo = SK.b(t, 3.4, 3.55, 3.9, 4.3)
        p.rootX += 0.3 * boo
        p.rootY += 0.2 * SK.pulse(t, 3.55, 0.2)
        p.flipperRaiseL += 1.5 * boo; p.flipperRaiseR += 1.5 * boo
        p.beakOpen += 0.2 * boo
        p.eyeOpen += 0.1 * boo
        p.squash += 0.12 * boo
        // pleased with himself, then ow when she bonks him at 5.3
        let pl = SK.b(t, 4.1, 4.4, 5.0, 5.3)
        p.happyEyes = max(p.happyEyes, pl)
        let ow = SK.b(t, 5.3, 5.4, 5.7, 6.0)
        p.squash -= 0.2 * ow
        p.rootWidth += 0.1 * ow
        p.headPitch += 0.3 * ow
        p.eyeOpen = min(p.eyeOpen, 1 - 0.6 * ow)
        p.rootX -= 0.1 * ow
        SK.dizzy(&p, t, 5.3, 6.15, sway: 0.6)
        return p
    }
}

// MARK: - A5 sneeze, bow flies off

private enum SneezeK {
    /// Flying bow (anchored to the head of the sneezer) and where it ends up: x = 1.2 toward the partner.
    static func bowFlight(_ t: Double) -> (x: Double, y: Double, rot: Double, a: Double)? {
        guard t >= 1.5 && t < 4.7 else { return nil }
        if t < 2.3 {
            let u = (t - 1.5) / 0.8
            return (-0.3 + 1.6 * u, 0.55 + 1.3 * sin(u * .pi) - 0.0, u * 9, 1)
        }
        return nil
    }
}

enum SneezeHer: PetReaction {
    static let name = "couple-sneeze-her", title = "Couple: sneeze (her)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.25 * on
        // wind-up: head back, squash tall, eyes shut, beak open (0.4 - 1.4), AH... AH... AH-CHOO at 1.5
        let w = SK.b(t, 0.3, 1.4, 1.45, 1.6)
        p.headPitch += -0.3 * w
        p.squash += 0.15 * w * (0.7 + 0.3 * SK.wv(t, 6))
        p.eyeOpen = min(p.eyeOpen, 1 - 0.7 * w)
        p.beakOpen += 0.2 * w
        p.flipperRaiseL += 0.4 * w; p.flipperRaiseR += 0.4 * w
        let ch = SK.b(t, 1.45, 1.55, 1.8, 2.2)
        p.headPitch += 0.5 * ch
        p.bodyLean += 0.25 * ch
        p.squash -= 0.12 * ch
        p.eyeOpen = min(p.eyeOpen, 1 - 0.8 * ch)
        p.beakOpen += 0.12 * ch
        if t > 1.5 && t < 2.2 {
            let u = (t - 1.5) / 0.7
            p.sprites.append(SK.sp(.puff, .head, x: 0.9 + 0.5 * u, y: -0.2, z: 1.0, size: 0.5 + 0.5 * u, alpha: 1 - u))
            p.sprites.append(SK.sp(.puff, .head, x: 1.1 + 0.5 * u, y: -0.35, z: 1.0, size: 0.35 + 0.4 * u, alpha: 0.8 * (1 - u)))
        }
        SK.pop(&p, t, at: 1.55, life: 0.8, x: 0.8, y: 0.6, size: 0.8)
        // the bow flies off to him (1.5 - 2.3)
        if let f = SneezeK.bowFlight(t) { p.sprites += SK.bow(f.x, f.y, anchor: .head, size: 0.7, rot: f.rot, alpha: f.a, z: 1.0) }
        // she watches him wear it: shocked, then fumes (3.2+), lunges at 4.4 and snatches it back
        let sh = SK.b(t, 2.0, 2.4, 3.3, 3.6)
        p.eyeOpen += 0.12 * sh
        p.headPitch += -0.05 * sh
        SK.angry(&p, t, 3.2, 5.4)
        SK.crossed(&p, SK.b(t, 3.2, 3.6, 4.1, 4.3))
        let sn = SK.b(t, 4.2, 4.4, 4.6, 5.0)
        p.rootX += 0.3 * sn
        p.bodyLean += 0.25 * sn
        p.flipperRaiseL += 1.4 * sn; p.flipperSwingL += 1.0 * sn
        // bow back on her head, a smug huff
        let bk = SK.b(t, 4.8, 5.0, 5.5, 5.9)
        p.headRoll += -0.15 * bk
        p.headPitch += -0.12 * bk
        p.happyEyes = max(p.happyEyes, 0.6 * bk)
        return p
    }
}

enum SneezeHim: PetReaction {
    static let name = "couple-sneeze-him", title = "Couple: sneeze (him)"
    static let duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, 5.6, 6.0)
        p.rootYaw = 0.35 * on
        p.headYaw = 0.3 * on
        // catches the bow at 2.2 (snap with flipper), puts it on, and imitates her: crossed flippers, hair flick, sass
        let ca = SK.b(t, 1.8, 2.1, 2.4, 2.7)
        p.flipperRaiseL += 1.0 * ca; p.flipperSwingL += 0.6 * ca
        p.eyeOpen += 0.1 * SK.b(t, 1.5, 1.7, 2.1, 2.4)
        p.rootX += 0.1 * ca
        let imi = SK.b(t, 2.6, 3.0, 4.0, 4.5)
        SK.crossed(&p, imi)
        p.headRoll += 0.25 * imi * SK.wv(t, 1.1)
        p.headPitch += -0.15 * imi
        p.rootRoll += 0.08 * imi * SK.wv(t, 1.1, 1.5)
        p.happyEyes = max(p.happyEyes, 0.7 * imi)
        p.beakOpen += 0.05 * imi * (0.5 + 0.5 * SK.wv(t, 3))
        p.feetLiftL += 0.04 * imi * max(0, SK.wv(t, 2.2)); p.feetLiftR += 0.04 * imi * max(0, SK.wv(t, 2.2, .pi))
        // she lunges at 4.4: he squeaks, the bow flies back
        let sq = SK.b(t, 4.3, 4.45, 4.8, 5.2)
        p.eyeOpen += 0.15 * sq
        p.rootX -= 0.15 * sq
        p.bodyLean -= 0.2 * sq
        p.flipperRaiseL += 0.9 * sq; p.flipperRaiseR += 0.9 * sq
        SK.pop(&p, t, at: 4.4, life: 0.7, x: 0.0, y: 1.0, size: 0.6)
        let hold = SK.s(t, 2.2, 2.45) * (1 - SK.s(t, 4.4, 4.5))
        if hold > 0.01 {
            let rot = 0.15 * SK.wv(t, 1.1) * imi
            p.sprites += SK.bow(0.0, 0.75, anchor: .head, size: 0.65, rot: rot, alpha: hold, z: 1.0)
        }
        if t > 4.4 && t < 5.0 {
            let u = (t - 4.4) / 0.6
            p.sprites += SK.bow(0.0 + 0.7 * u, 0.75 + 0.5 * sin(u * .pi), anchor: .head, size: 0.65, rot: u * 6, alpha: 1 - SK.s(u, 0.8, 1), z: 1.0)
        }
        SK.puffSprite(&p, t, .sweatDrop, .head, from: 4.6, to: 5.7, x: -0.55, y: 0.35, size: 0.3)
        return p
    }
}
