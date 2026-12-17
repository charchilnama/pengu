import Foundation

// S2, S4-S16: his tricks and their games. Same format as CoupleClipsMishapsH.swift.
private typealias S = MX

enum CoupleClipsMishapsTricks {
    static let all: [any PetReaction.Type] =
        MX.pair(MxS2.self) + MX.pair(MxS4.self) + MX.pair(MxS5.self) + MX.pair(MxS6.self) + MX.pair(MxS7.self) + MX.pair(MxS8.self)
        + MX.pair(MxS9.self) + MX.solo(MxS9End.self) + MX.pair(MxS10.self) + MX.pair(MxS11.self) + MX.pair(MxS12.self) + MX.pair(MxS13.self)
        + MX.pair(MxS14.self) + MX.pair(MxS15.self) + MX.pair(MxS16.self)
}

/// S2 hide the bow: he hides her bow and acts innocent, but it sticks out of his flipper; she searches angrily.
enum MxS2: MXScene {
    static let base = "hide-bow", title = "Hide her bow", duration = 5.4
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.4)
        let sneak = S.win(t, 0.2, 1.2)
        let innocent = S.win(t, 1.2, 5.0)
        p.flipperRaiseR = -0.8 * (sneak + innocent) * 0.0
        p.flipperRaiseL = 0.3 * innocent; p.flipperSwingL = -0.9 * (sneak + innocent)
        p.headYaw -= 0.5 * innocent * (1 + 0.3 * S.wave(t, 0.5)); p.gazeY = 0.6 * innocent
        p.headPitch = -0.2 * innocent
        p.happyEyes = 0.9 * innocent
        p.beakOpen = 0.08 * innocent * max(0, S.wave(t, 3))
        p.rootRoll = 0.05 * innocent * S.wave(t, 1)
        p.squash = 0.03 * innocent
        let bow = S.win(t, 0.8, 5.2)
        p.sprites = [S.sp(.heart, .root, x: -0.15, y: 0.75, size: 0.3, z: -0.5, alpha: bow, rot: 0.5, tint: SIMD3(1, 0.5, 0.8), front: false)]
            + (S.win(t, 2.0, 5.0) > 0.01 ? [S.sp(.note, .head, x: 0.45, y: 0.45, size: 0.3, alpha: S.win(t, 2.0, 5.0))] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.4)
        let notice = S.win(t, 0.6, 1.8)
        let search = S.win(t, 1.8, 3.8)
        let accuse = S.win(t, 3.8, 5.2)
        p.flipperRaiseL = 1.2 * notice + 0.5 * search
        p.headRoll = 0.1 * notice
        p.headYaw += 0.5 * search * S.wave(t, 0.8)
        p.gazeX += 0.7 * search * S.wave(t, 0.8)
        p.eyeOpen = 1 + 0.1 * notice - 0.3 * accuse
        p.rootRoll = 0.05 * search * S.wave(t, 1.6)
        p.flipperRaiseR = 1.0 * accuse; p.flipperSwingR = 0.7 * accuse
        p.rootX = 0.08 * accuse
        p.sprites = S.bang(t, 0.6, 1.6) + S.question(t, 1.8, 3.6) + S.anger(t, 3.8, 5.2) + S.steam(t, 4.0, 5.2)
        return p
    }
}

extension MX {
    static func question(_ t: Double, _ a: Double, _ b: Double) -> [ReactionSprite] {
        let w = win(t, a, b)
        return w > 0.01 ? [sp(.question, .head, x: 0.4, y: 0.7, size: 0.45, z: 0.6, alpha: w, rot: 0.15 * wave(t, 1.5))] : []
    }
}

/// S4 mirror game: he copies her every move a beat late; she walks faster to lose him, he copies that too.
enum MxS4: MXScene {
    static let base = "mirror", title = "Mirror game", duration = 6.0
    private static func move(_ t: Double, _ lag: Double) -> ReactionPose {
        var p = ReactionPose()
        let u = t - lag
        let a = S.pulse(u, 1.0, 0.5), b = S.pulse(u, 2.0, 0.5), c = S.pulse(u, 3.0, 0.5)
        let fast = S.win(u, 3.8, 5.4)
        p.flipperRaiseL = 1.3 * a + 1.3 * c; p.flipperRaiseR = 1.3 * b + 1.3 * c
        p.headRoll = 0.3 * a - 0.3 * b
        p.rootRoll = 0.1 * a - 0.1 * b
        p.squash = 0.1 * c
        p.rootY = 0.15 * c
        p.rootX = 0.05 * fast * S.wave(u, 3)
        p.rootRoll += 0.08 * fast * S.wave(u, 3)
        p.feetLiftL = 0.1 * fast * max(0, S.wave(u, 3)); p.feetLiftR = 0.1 * fast * max(0, -S.wave(u, 3))
        p.flipperSwingL = 0.6 * fast * S.wave(u, 3); p.flipperSwingR = -0.6 * fast * S.wave(u, 3)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = move(t, 0); S.face(&p, t, duration, 0.5)
        let annoyed = S.win(t, 3.3, 5.6)
        p.eyeOpen = 1 - 0.25 * annoyed
        p.headYaw += 0.3 * annoyed
        p.sprites = S.sweat(t, 3.8, 5.6)
        return p
    }
    static func him(_ t: Double) -> ReactionPose {
        var p = move(t, 0.5); S.face(&p, t, duration, 0.5)
        p.happyEyes = 0.7 * S.win(t, 0.8, 5.4)
        p.sprites = []
        return p
    }
}

extension MX {
    static func sweat(_ t: Double, _ a: Double, _ b: Double) -> [ReactionSprite] {
        let w = win(t, a, b)
        return w > 0.01 ? [sp(.sweatDrop, .head, x: 0.5, y: 0.3, size: 0.3, z: 0.6, alpha: w)] : []
    }
}

/// S5 sneak scare: he jumps out; she jumps, then goes after him.
enum MxS5: MXScene {
    static let base = "sneak-scare", title = "Sneak scare", duration = 4.6
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose()
        let hide = S.win(t, 0.1, 1.3)
        let boo = S.pulse(t, 1.5, 0.3)
        let after = S.win(t, 1.6, 4.3)
        p.rootX = -0.35 * hide * (1 - S.sm(t, 1.2, 1.4))
        p.squash = -0.25 * hide + 0.3 * boo
        p.rootWidth = 1 - 0.12 * hide
        p.rootYaw = 0.5 * after; p.headYaw = 0.3 * after
        p.flipperRaiseL = 1.4 * boo + 0.5 * after; p.flipperRaiseR = 1.4 * boo + 0.5 * after
        p.rootY = 0.15 * boo
        p.eyeOpen = 1 + 0.15 * S.win(t, 1.3, 2.3)
        p.happyEyes = 0.9 * S.win(t, 2.2, 4.2)
        p.squash += 0.05 * after * S.wave(t, 7)
        p.beakOpen = 0.15 * S.win(t, 1.4, 2.0)
        p.sprites = S.bang(t, 1.4, 2.2, x: -0.4, y: 0.8)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let jump = S.pulse(t, 1.65, 0.3)
        let mad = S.win(t, 2.2, 4.3)
        p.rootY = 0.55 * jump
        p.squash = 0.2 * jump - 0.1 * S.pulse(t, 1.95, 0.15)
        p.flipperRaiseL = 1.5 * jump + 0.4 * mad; p.flipperRaiseR = 1.5 * jump
        p.eyeOpen = 1 + 0.15 * S.win(t, 1.5, 2.3) - 0.3 * mad
        p.beakOpen = 0.2 * S.win(t, 1.55, 2.2)
        p.rootRoll = -0.08 * mad * S.wave(t, 5)
        p.feetLiftL = 0.2 * jump; p.feetLiftR = 0.2 * jump
        p.sprites = S.bang(t, 1.55, 2.3, x: 0.4, y: 0.8) + S.anger(t, 2.4, 4.2) + S.steam(t, 2.8, 4.2)
        return p
    }
}

/// S6 fake flower: a spring pops out; she is unimpressed, then laughs.
enum MxS6: MXScene {
    static let base = "fake-flower", title = "Fake flower", duration = 5.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let offer = S.win(t, 0.2, 4.6)
        let pop = S.pulse(t, 1.6, 0.15)
        p.flipperRaiseL = -0.5 * offer; p.flipperRaiseR = -0.5 * offer
        p.flipperSwingL = 0.8 * offer; p.flipperSwingR = 0.8 * offer
        p.bodyLean = 0.1 * offer
        p.happyEyes = 0.8 * S.win(t, 0.3, 4.6)
        p.squash = 0.06 * S.win(t, 2.6, 4.6) * S.wave(t, 8) - 0.05 * pop
        p.beakOpen = 0.15 * S.win(t, 2.6, 4.4)
        let ext = S.sm(t, 1.5, 1.7)
        p.sprites = [S.sp(.springFlower, .root, x: 0.8, y: 0.85 + 0.35 * ext, size: 0.55 + 0.9 * ext, z: 1.0, alpha: offer)]
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let flat = S.win(t, 0.6, 2.8)
        let laugh = S.win(t, 2.6, 4.7)
        let boing = S.pulse(t, 1.6, 0.2)
        p.eyeOpen = 1 + 0.12 * boing - 0.4 * flat * (1 - laugh)
        p.rootX = -0.1 * boing
        p.headRoll = 0.1 * flat - 0.2 * laugh * S.wave(t, 2)
        p.flipperRaiseL = -0.4 * flat * (1 - laugh); p.flipperRaiseR = -0.4 * flat * (1 - laugh)
        p.flipperSwingL = 0.5 * flat * (1 - laugh); p.flipperSwingR = 0.5 * flat * (1 - laugh)
        p.happyEyes = 0.9 * laugh
        p.squash = 0.06 * laugh * S.wave(t, 7)
        p.beakOpen = 0.15 * laugh
        p.sprites = []
        return p
    }
}

/// S7 belly bump: he bumps her, she wobbles; she bumps back much harder and he rolls away.
enum MxS7: MXScene {
    static let base = "belly-bump", title = "Belly bump", duration = 5.2
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let bump1 = S.pulse(t, 0.9, 0.18)
        let back = S.sm(t, 2.5, 2.85)
        let spin = S.sm(t, 2.55, 3.4) * (1 - S.sm(t, 3.4, 3.7))
        p.rootX = 0.3 * bump1 - 0.5 * back * (1 - S.sm(t, 3.5, 4.4))
        p.squash = -0.1 * bump1 - 0.2 * S.pulse(t, 2.55, 0.15)
        p.happyEyes = 0.8 * S.win(t, 0.3, 2.3)
        p.eyeOpen = 1 + 0.12 * S.win(t, 2.4, 3.4)
        p.rootRoll = 6.0 * spin
        p.rootY = 0.2 * spin
        p.flipperRaiseL = 0.8 * S.win(t, 0.3, 1.2) + 1.2 * spin; p.flipperRaiseR = p.flipperRaiseL
        p.sprites = S.burst(t, 0.9, .impact, x: 0.9, y: 0.9, size: 0.45, n: 1, r: 0) + S.dizzy(t, 3.3, 4.7, y: 0.5)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let wob = S.win(t, 0.9, 2.0)
        let wind = S.win(t, 1.9, 2.5)
        let hit = S.pulse(t, 2.6, 0.2)
        p.rootRoll = -0.2 * wob * S.wave(t, 3) * (1 - wind)
        p.rootX = -0.12 * S.pulse(t, 1.0, 0.2) + 0.45 * hit - 0.1 * wind
        p.squash = 0.04 * wob - 0.1 * wind + 0.15 * hit
        p.eyeOpen = 1 + 0.1 * S.win(t, 0.9, 1.5) - 0.4 * wind
        p.flipperRaiseL = 0.8 * wob + 0.8 * hit; p.flipperRaiseR = 0.8 * wob
        p.bodyLean = 0.2 * hit
        p.happyEyes = 0.8 * S.win(t, 3.0, 4.8)
        p.sprites = S.burst(t, 2.6, .impact, x: 0.9, y: 0.9, size: 0.7, n: 1, r: 0) + S.bang(t, 0.9, 1.5) + S.anger(t, 2.0, 2.8)
        return p
    }
}

/// S8 cold flipper: an icy flipper on her back; she shrieks, shivers and scolds.
enum MxS8: MXScene {
    static let base = "cold-flipper", title = "Cold flipper", duration = 5.2
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.5)
        let sneak = S.win(t, 0.2, 1.5)
        let touch = S.win(t, 1.5, 2.4)
        let giggle = S.win(t, 2.2, 4.8)
        p.flipperRaiseL = 1.3 * (sneak + touch) * 0.8; p.flipperSwingL = 0.9 * touch
        p.rootX = 0.1 * touch
        p.bodyLean = 0.1 * sneak
        p.happyEyes = 0.7 * S.win(t, 0.3, 4.8)
        p.squash = 0.05 * giggle * S.wave(t, 7)
        p.beakOpen = 0.1 * giggle
        p.sprites = (sneak + touch > 0.01 ? [S.sp(.snowflake, .root, x: 0.9, y: 1.4 + 0.1 * S.wave(t, 3), size: 0.3, alpha: min(1, sneak + touch)),
                                           S.sp(.sparkle, .root, x: 1.1, y: 1.2, size: 0.25, alpha: min(1, sneak + touch) * max(0, S.wave(t, 4)))] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let shriek = S.pulse(t, 1.8, 0.3)
        let shiver = S.win(t, 1.9, 3.2)
        let scold = S.win(t, 3.2, 5.0)
        p.rootY = 0.4 * shriek
        p.squash = 0.2 * shriek
        p.flipperRaiseL = 1.5 * shriek + 1.0 * scold; p.flipperRaiseR = 1.5 * shriek
        p.flipperSwingL = 0.5 * scold * S.wave(t, 3)
        p.eyeOpen = 1 + 0.15 * S.win(t, 1.7, 2.4) - 0.4 * scold
        p.beakOpen = 0.25 * S.win(t, 1.7, 2.3) + 0.1 * scold * max(0, S.wave(t, 6))
        p.rootRoll = 0.05 * shiver * S.wave(t, 14) 
        p.squash += 0.03 * shiver * S.wave(t, 14)
        p.headRoll = -0.1 * scold * S.wave(t, 2)
        p.sprites = (shiver > 0.01 ? [S.sp(.shiverLines, .root, x: 0, y: 1.1, size: 1.8, z: 0.7, alpha: shiver)] : [])
            + S.bang(t, 1.7, 2.4) + S.anger(t, 3.3, 4.9)
        return p
    }
}

/// S9 tag: she taps him ("you're it") and he runs; the chase is a director step. `S9End` is the caught moment.
enum MxS9: MXScene {
    static let base = "tag", title = "Tag", duration = 3.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let hit = S.pulse(t, 0.9, 0.15)
        let go = S.win(t, 1.2, 2.8)
        p.rootX = -0.12 * hit
        p.eyeOpen = 1 + 0.15 * S.win(t, 0.9, 1.8)
        p.squash = 0.15 * S.pulse(t, 1.4, 0.2) - 0.1 * hit
        p.flipperRaiseL = 1.0 * go; p.flipperRaiseR = 1.0 * go
        p.happyEyes = 0.8 * S.win(t, 1.8, 2.8)
        p.rootYaw += -0.9 * S.sm(t, 1.9, 2.4) * 0.5
        p.sprites = S.bang(t, 0.9, 1.8, x: -0.4, y: 0.8)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let tap = S.pulse(t, 0.9, 0.2)
        let taunt = S.win(t, 1.1, 2.8)
        p.rootX = 0.2 * tap
        p.bodyLean = 0.2 * tap
        p.flipperRaiseL = 1.0 * tap + 0.8 * taunt; p.flipperSwingL = 0.5 * tap
        p.happyEyes = 0.7 * taunt
        p.squash = 0.06 * taunt * S.wave(t, 5)
        p.beakOpen = 0.12 * taunt
        p.headRoll = -0.15 * taunt
        p.sprites = S.bang(t, 1.0, 2.0, x: 0.45, y: 0.8)
        return p
    }
}
/// Tag, he slows down on purpose and gets caught: a happy squeeze, both hop.
enum MxS9End: MXScene {
    static let base = "tag-caught", title = "Tag: caught", duration = 3.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let on = S.win(t, 0.2, 2.8)
        let hop = abs(S.wave(t, 1.8)) * on
        p.happyEyes = 0.9 * on
        p.rootY = 0.18 * hop
        p.flipperRaiseL = 1.0 * on; p.flipperRaiseR = 1.0 * on
        p.rootX = 0.1 * on
        p.squash = 0.05 * hop
        p.sprites = (S.win(t, 0.8, 2.8) > 0.01 ? [S.sp(.heart, .head, x: 0.5, y: 0.5 + 0.3 * S.sm(t, 0.8, 2.8), size: 0.3, z: 0.5, alpha: S.win(t, 0.8, 2.8))] : [])
        return p
    }
}

/// S10 snowball fight: his snowball misses, hers hits; he is buried in snow and she smiles.
enum MxS10: MXScene {
    static let base = "snowball", title = "Snowball fight", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let throwA = S.pulse(t, 1.0, 0.3)
        let hit = S.pulse(t, 3.4, 0.15)
        let buried = S.win(t, 3.45, 5.5)
        p.flipperRaiseL = 1.5 * throwA; p.flipperSwingL = 0.9 * throwA
        p.bodyLean = 0.15 * throwA - 0.15 * hit
        p.rootX = -0.25 * hit
        p.eyeOpen = 1 - 0.3 * throwA - 0.6 * hit + 0.1 * S.win(t, 1.3, 2.2)
        p.squash = -0.2 * buried * (1 - S.sm(t, 4.6, 5.3)) + 0.1 * S.pulse(t, 5.0, 0.3)
        p.happyEyes = 0.5 * S.win(t, 5.0, 5.9)
        p.headRoll = 0.25 * S.pulse(t, 4.8, 0.3) * S.wave(t, 6)
        var s: [ReactionSprite] = []
        let u1 = (t - 1.1) / 0.6
        if u1 > 0, u1 < 1 { s.append(S.sp(.snowball, .root, x: 0.7 + 3.0 * u1, y: 1.4 + 0.3 * sin(.pi * u1), size: 0.35, z: 1.0)) }
        let u2 = (t - 2.5) / 0.9
        if u2 > 0, u2 < 1 { s.append(S.sp(.snowball, .root, x: 3.2 - 3.0 * u2, y: 1.2 - 0.3 * u2 * 0 + 0.3 * sin(.pi * u2), size: 0.4, z: 1.0)) }
        if buried > 0.01 { s.append(S.sp(.snowPile, .head, x: 0, y: 0.15, size: 1.1, z: 1.0, alpha: buried * (1 - S.sm(t, 4.6, 5.4)))) }
        p.sprites = s + S.burst(t, 3.4, .snowflake, anchor: .head, x: 0.1, y: 0.1, size: 0.3, n: 7, r: 1.0) + S.dizzy(t, 4.0, 5.0, y: 0.6)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let duck = S.pulse(t, 1.45, 0.3)
        let throwA = S.pulse(t, 2.6, 0.3)
        let smile = S.win(t, 3.8, 5.8)
        p.squash = -0.2 * duck
        p.bodyLean = 0.2 * duck + 0.2 * throwA
        p.flipperRaiseL = 1.5 * throwA; p.flipperSwingL = 0.9 * throwA
        p.eyeOpen = 1 + 0.1 * S.win(t, 1.0, 1.6) - 0.2 * throwA
        p.happyEyes = 0.9 * smile
        p.squash += 0.04 * smile * S.wave(t, 4)
        p.headRoll = -0.15 * smile
        var s: [ReactionSprite] = []
        let u1 = (t - 1.1) / 0.6
        if u1 > 0, u1 < 1 { s.append(S.sp(.snowball, .root, x: 3.2 - 3.4 * u1, y: 2.0, size: 0.35, z: 1.0)) }
        let u2 = (t - 2.65) / 0.7
        if u2 > 0, u2 < 1 { s.append(S.sp(.snowball, .root, x: 0.7 + 2.5 * u2, y: 1.2 + 0.3 * sin(.pi * u2), size: 0.4, z: 1.0)) }
        p.sprites = s
        return p
    }
}

/// S11 rock paper scissors: she always wins; he cheats, she catches him.
enum MxS11: MXScene {
    static let base = "rps", title = "Rock paper scissors", duration = 6.0
    private static func shake(_ t: Double) -> Double { max(0, S.wave(t, 2.5, -.pi / 2)) * S.win(t, 0.6, 2.2) }
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let sh = shake(t)
        let lose = S.win(t, 2.4, 3.6)
        let cheat = S.win(t, 3.6, 4.6)
        let caught = S.win(t, 4.6, 5.8)
        p.flipperRaiseL = 1.0 * sh + 0.5 * S.win(t, 0.6, 2.2); p.flipperSwingL = 0.3 * sh
        p.rootY = 0.05 * sh
        p.eyeOpen = 1 + 0.1 * S.win(t, 2.2, 2.8) - 0.2 * lose
        p.headPitch = 0.15 * lose
        p.flipperRaiseR = 1.0 * cheat; p.flipperSwingR = -0.5 * cheat
        p.headYaw += 0.4 * cheat * S.wave(t, 1.2)
        p.gazeX += 0.8 * cheat
        p.happyEyes = 0.7 * S.win(t, 3.9, 4.6)
        p.squash = -0.08 * caught
        p.sprites = (S.win(t, 0.6, 2.2) > 0.01 ? [S.sp(.ellipsis, .head, x: 0.5, y: 0.7, size: 0.4, alpha: S.win(t, 0.6, 2.2))] : [])
            + S.sweat(t, 4.6, 5.8)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let sh = shake(t)
        let win = S.win(t, 2.4, 3.8)
        let catchIt = S.win(t, 4.4, 5.8)
        p.flipperRaiseL = 1.0 * sh + 0.5 * S.win(t, 0.6, 2.2) + 1.3 * win; p.flipperSwingL = 0.3 * sh
        p.rootY = 0.05 * sh + 0.08 * S.pulse(t, 2.8, 0.2)
        p.happyEyes = 0.9 * win
        p.squash = 0.05 * win
        p.eyeOpen = 1 - 0.35 * catchIt
        p.flipperRaiseR = 1.0 * catchIt; p.flipperSwingR = 0.7 * catchIt
        p.headYaw += 0.2 * catchIt
        p.sprites = S.bang(t, 4.4, 5.4, x: 0.45, y: 0.8) + S.anger(t, 4.8, 5.8)
        return p
    }
}

/// S12 staring contest: silly faces; she holds out, loses with a tiny smile and hides it.
enum MxS12: MXScene {
    static let base = "staring", title = "Staring contest", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.8)
        let faces = S.win(t, 1.0, 5.4)
        let k = floor(t * 1.6)
        p.headRoll = 0.3 * faces * S.wave(t, 1.2)
        p.eyeOpen = 1 + 0.15 * faces * (k.truncatingRemainder(dividingBy: 2) == 0 ? 1 : -3)
        p.beakOpen = 0.3 * faces * max(0, S.wave(t, 2.4))
        p.headPitch = 0.15 * faces * S.wave(t, 1.9)
        p.squash = 0.06 * faces * S.wave(t, 2.4)
        p.flipperRaiseL = 0.8 * faces * max(0, S.wave(t, 2.4)); p.flipperRaiseR = 0.8 * faces * max(0, -S.wave(t, 2.4))
        p.happyEyes = 0.8 * S.win(t, 4.8, 5.8)
        p.sprites = []
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.8)
        let hold = S.win(t, 0.6, 4.4)
        let crack = S.win(t, 4.2, 5.8)
        p.eyeOpen = 1 + 0.15 * hold - 0.25 * crack
        p.rootRoll = 0.012 * hold * S.wave(t, 9) * S.sm(t, 2.5, 4.2)
        p.headRoll = -0.05 * hold + 0.2 * crack
        p.happyEyes = 0.7 * crack
        p.flipperRaiseL = 1.2 * crack; p.flipperSwingL = 0.9 * crack
        p.headPitch = 0.1 * crack
        p.squash = 0.03 * crack * S.wave(t, 6)
        p.sprites = (S.win(t, 1.5, 4.0) > 0.01 ? [S.sp(.sweatDrop, .head, x: 0.5, y: 0.3, size: 0.28, alpha: S.win(t, 2.5, 4.0))] : [])
        return p
    }
}

/// S13 hide and seek: she counts with her flippers over her eyes; he hides but pretends he wasn't.
enum MxS13: MXScene {
    static let base = "hide-seek", title = "Hide and seek", duration = 6.4
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let hide = S.win(t, 0.4, 3.6)
        let found = S.pulse(t, 3.9, 0.3)
        let pretend = S.win(t, 4.2, 6.2)
        p.rootX = -0.5 * hide * (1 - S.sm(t, 3.3, 3.8))
        p.squash = -0.25 * hide
        p.rootWidth = 1 - 0.15 * hide
        p.rootYaw = -0.5 * hide
        p.happyEyes = 0.7 * hide
        p.eyeOpen = 1 + 0.15 * found
        p.headYaw -= 0.5 * pretend; p.gazeY = 0.5 * pretend
        p.headPitch = -0.15 * pretend
        p.flipperSwingL = -0.5 * pretend
        p.beakOpen = 0.08 * pretend * max(0, S.wave(t, 3))
        p.sprites = (hide > 0.01 ? [S.sp(.ellipsis, .head, x: 0.4, y: 0.5, size: 0.3, alpha: hide * 0.6)] : [])
            + S.bang(t, 3.8, 4.5, x: -0.4, y: 0.8)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let cover = S.win(t, 0.1, 3.4)
        let seek = S.win(t, 3.4, 4.0)
        let find = S.win(t, 3.8, 6.2)
        p.flipperRaiseL = 1.6 * cover + 0.6 * seek; p.flipperRaiseR = 1.6 * cover
        p.flipperSwingL = 1.2 * cover; p.flipperSwingR = 1.2 * cover
        p.eyeOpen = 1 - 0.95 * cover
        p.headPitch = 0.1 * cover
        p.headRoll = -0.12 * S.wave(t, 1) * cover
        p.headYaw += 0.4 * seek * S.wave(t, 1.5)
        p.happyEyes = 0.6 * find
        p.flipperRaiseR += 1.0 * find
        p.flipperSwingR += 0.7 * find
        p.squash = 0.06 * S.pulse(t, 3.9, 0.2)
        var s: [ReactionSprite] = []
        let n = Int(min(3, max(0, floor(t / 1.0))))
        for i in 0..<n where cover > 0.01 {
            let u = t - Double(i + 1) * 1.0
            if u < 0.9 { s.append(S.sp(.ellipsis, .head, x: 0.4 + 0.25 * Double(i), y: 0.6 + 0.2 * Double(i), size: 0.3, alpha: cover * (1 - u))) }
        }
        p.sprites = s + S.bang(t, 3.8, 4.8, x: 0.45, y: 0.8)
        return p
    }
}

/// S14 tickle attack: he tickles her; she giggles, then gets serious and tickles back harder.
enum MxS14: MXScene {
    static let base = "tickle", title = "Tickle attack", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let tickle = S.win(t, 0.4, 2.2)
        let back = S.win(t, 3.3, 5.6)
        p.flipperRaiseL = 0.9 * tickle * (0.6 + 0.4 * S.wave(t, 9)); p.flipperRaiseR = 0.9 * tickle * (0.6 + 0.4 * S.wave(t, 9, 2))
        p.flipperSwingL = 0.9 * tickle; p.flipperSwingR = 0.9 * tickle
        p.rootX = 0.15 * tickle
        p.happyEyes = 0.8 * S.win(t, 0.4, 2.6) + 0.9 * back
        p.squash = 0.08 * back * S.wave(t, 9)
        p.rootRoll = 0.15 * back * S.wave(t, 7)
        p.beakOpen = 0.2 * back
        p.rootY = 0.05 * back * abs(S.wave(t, 8))
        p.sprites = back > 0.01 ? [S.sp(.sparkle, .head, x: -0.5, y: 0.4 + 0.1 * S.wave(t, 6), size: 0.3, alpha: back), S.sp(.sparkle, .head, x: 0.5, y: 0.5, size: 0.25, alpha: back * max(0, S.wave(t, 5)))] : []
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let giggle = S.win(t, 0.5, 2.4)
        let serious = S.win(t, 2.6, 3.4)
        let tickle = S.win(t, 3.3, 5.6)
        p.happyEyes = 0.9 * giggle
        p.squash = 0.08 * giggle * S.wave(t, 9)
        p.rootRoll = 0.1 * giggle * S.wave(t, 6)
        p.beakOpen = 0.2 * giggle
        p.eyeOpen = 1 - 0.35 * serious - 0.1 * tickle
        p.flipperRaiseL = 0.5 * giggle + 0.9 * tickle * (0.6 + 0.4 * S.wave(t, 11)); p.flipperRaiseR = 0.5 * giggle + 0.9 * tickle * (0.6 + 0.4 * S.wave(t, 11, 2))
        p.flipperSwingL = 0.9 * tickle; p.flipperSwingR = 0.9 * tickle
        p.rootX = 0.2 * tickle
        p.bodyLean = 0.15 * tickle
        p.sprites = giggle > 0.01 ? [S.sp(.sparkle, .head, x: 0.5, y: 0.4, size: 0.3, alpha: giggle), S.sp(.note, .head, x: -0.5, y: 0.6, size: 0.3, alpha: giggle * max(0, S.wave(t, 4)))] : []
        return p
    }
}

/// S15 whoopee cushion: "pffft" when she sits; she glares.
enum MxS15: MXScene {
    static let base = "whoopee", title = "Whoopee cushion", duration = 5.4
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.4)
        let plant = S.win(t, 0.2, 1.4)
        let snicker = S.win(t, 1.4, 3.6)
        let run = S.win(t, 3.6, 5.2)
        p.bodyLean = 0.2 * plant
        p.squash = -0.12 * plant + 0.05 * snicker * S.wave(t, 8)
        p.happyEyes = 0.9 * S.win(t, 1.0, 5.2)
        p.flipperRaiseR = 1.0 * snicker; p.flipperSwingR = 0.9 * snicker
        p.rootRoll = 0.1 * snicker * S.wave(t, 6)
        p.rootX = -0.3 * S.sm(t, 3.6, 4.5) * 0 
        p.flipperRaiseL = 1.2 * run; p.rootY = 0.08 * run * abs(S.wave(t, 4))
        p.sprites = (plant + snicker > 0.01 ? [S.sp(.whoopeeCushion, .root, x: 1.1, y: 0.15, size: 0.55, z: 0.8, alpha: min(1, S.win(t, 0.5, 3.6) + 0))] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.4)
        let sit = S.sm(t, 1.4, 1.9) * (1 - S.sm(t, 3.2, 3.6))
        let pffft = S.pulse(t, 2.0, 0.2)
        let glare = S.win(t, 2.4, 5.0)
        p.rootY = -0.25 * sit
        p.squash = -0.15 * sit + 0.1 * pffft
        p.eyeOpen = 1 + 0.15 * pffft - 0.4 * glare
        p.headYaw += 0.35 * glare
        p.flipperRaiseL = 1.0 * glare; p.flipperRaiseR = 1.0 * glare
        p.flipperSwingL = 0.6 * glare; p.flipperSwingR = 0.6 * glare
        p.rootRoll = -0.05 * glare * S.wave(t, 5)
        let puff = S.pulse(t, 2.1, 0.45)
        p.sprites = (puff > 0.01 ? [S.sp(.puff, .root, x: 0.5, y: 0.25, size: 0.7, z: 1.0, alpha: puff, tint: SIMD3(1, 0.95, 0.7))] : [])
            + S.bang(t, 2.0, 2.8) + S.anger(t, 2.8, 4.9) + S.steam(t, 3.0, 4.9)
        return p
    }
}

/// S16 paper plane: it bonks her head; she throws a bigger one back.
enum MxS16: MXScene {
    static let base = "paper-plane", title = "Paper plane", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let throwA = S.pulse(t, 0.9, 0.3)
        let hit = S.pulse(t, 4.4, 0.18)
        p.flipperRaiseL = 1.4 * throwA; p.flipperSwingL = 0.8 * throwA
        p.bodyLean = 0.15 * throwA - 0.2 * hit
        p.happyEyes = 0.8 * S.win(t, 1.0, 3.4)
        p.eyeOpen = 1 - 0.6 * hit
        p.rootX = -0.2 * hit
        p.headPitch = -0.3 * hit
        var s: [ReactionSprite] = []
        let u1 = (t - 1.0) / 0.8
        if u1 > 0, u1 < 1 { s.append(S.sp(.paperPlane, .root, x: 0.7 + 3.0 * u1, y: 1.7 + 0.2 * sin(.pi * u1), size: 0.4, z: 1.0, rot: -0.2)) }
        let u2 = (t - 3.1) / 1.3
        if u2 > 0, u2 < 1 { s.append(S.sp(.paperPlane, .root, x: 3.6 - 3.2 * u2, y: 2.4 - 0.5 * u2, size: 0.9, z: 1.0, rot: 0.25, flip: true)) }
        p.sprites = s + S.burst(t, 4.4, .impact, x: 0.4, y: 2.0, size: 0.5, n: 1, r: 0) + S.dizzy(t, 4.5, 5.6, y: 0.6)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let bonk = S.pulse(t, 1.75, 0.18)
        let glare = S.win(t, 1.9, 2.6)
        let fold = S.win(t, 2.4, 3.1)
        let throwA = S.pulse(t, 3.2, 0.3)
        p.headPitch = -0.3 * bonk
        p.rootX = -0.1 * bonk
        p.eyeOpen = 1 - 0.5 * bonk - 0.3 * (glare + fold)
        p.flipperRaiseL = 0.6 * fold + 1.6 * throwA; p.flipperRaiseR = 0.6 * fold
        p.flipperSwingL = 0.9 * throwA
        p.bodyLean = 0.25 * throwA
        p.happyEyes = 0.8 * S.win(t, 4.4, 5.8)
        p.squash = 0.04 * S.win(t, 4.4, 5.8) * S.wave(t, 5)
        var s: [ReactionSprite] = []
        let u1 = (t - 1.0) / 0.8
        if u1 > 0, u1 < 1 { s.append(S.sp(.paperPlane, .root, x: 3.0 - 2.6 * u1, y: 2.4 - 0.5 * u1, size: 0.4, z: 1.0, flip: true)) }
        let u2 = (t - 3.2) / 1.2
        if u2 > 0, u2 < 1 { s.append(S.sp(.paperPlane, .root, x: 0.8 + 3.0 * u2, y: 1.7 + 0.5 * u2, size: 0.9, z: 1.0, rot: 0.1)) }
        p.sprites = s + S.burst(t, 1.75, .impact, x: -0.1, y: 2.1, size: 0.5, n: 1, r: 0) + S.anger(t, 2.0, 2.9)
        return p
    }
}
