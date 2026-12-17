import Foundation

// H1-H13: his mishaps. Each scene: `him` = what he does, `her` = how she reacts. Both for a partner on the screen right.
private typealias S = MX

/// H1 showing off backfires: a flip, lands on his head; she laughs, then rolls her eyes.
enum MxH1: MXScene {
    static let base = "show-flip", title = "Showing off", duration = 5.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let crouch = S.pulse(t, 0.6, 0.35)
        let flip = S.sm(t, 0.9, 1.7)
        let back = S.sm(t, 3.5, 4.2)
        p.squash = -0.18 * crouch
        p.flipperRaiseL = 0.9 * S.win(t, 0.4, 1.6); p.flipperRaiseR = p.flipperRaiseL
        p.rootRoll = .pi * (flip - back)
        p.rootY = 0.45 * sin(.pi * min(1, flip)) * (t < 1.7 ? 1 : 0) + 1.2 * S.win(t, 1.5, 3.6) * (1 - back) * S.sm(t, 1.5, 1.8)
        let kick = S.win(t, 1.9, 3.4) * S.wave(t, 5)
        p.feetRotL = 0.5 * kick; p.feetRotR = -0.5 * kick
        p.eyeOpen = 1 - 0.7 * S.win(t, 1.7, 3.3)
        p.happyEyes = 0.8 * S.win(t, 0.5, 1.6)
        p.sprites = S.dizzy(t, 1.9, 3.5, y: -0.1) + S.burst(t, 1.75, .impact, x: 0, y: 0.2, size: 0.4, n: 1, r: 0)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let gasp = S.win(t, 0.9, 1.9)
        let laugh = S.win(t, 2.0, 3.3)
        let roll = S.win(t, 3.4, 4.6)
        p.eyeOpen = 1 + 0.15 * gasp - 0.35 * roll
        p.happyEyes = 0.9 * laugh
        p.squash = 0.05 * laugh * S.wave(t, 7)
        p.headRoll = -0.2 * laugh * S.wave(t, 2) + 0.2 * roll
        p.beakOpen = 0.15 * laugh
        p.gazeY = 0.9 * roll * S.sm(t, 3.5, 3.9)
        p.headPitch = -0.15 * roll
        p.flipperRaiseL = 0.6 * laugh + 0.2 * roll
        p.flipperRaiseR = 0.3 * roll
        p.sprites = S.bang(t, 0.9, 1.7) + (S.win(t, 4.0, 4.9) > 0.01 ? [S.sp(.puff, .head, x: 0.4, y: 0.1, size: 0.4, alpha: S.win(t, 4.0, 4.9))] : [])
        return p
    }
}

/// H2 flower and the bee: he brings a flower, a bee chases him around; she sighs.
enum MxH2: MXScene {
    static let base = "bee-chase", title = "Flower and the bee", duration = 5.2
    private static func bee(_ t: Double) -> ReactionSprite? {
        let a = S.sm(t, 0.9, 1.2) * (1 - S.sm(t, 4.4, 5.0))
        guard a > 0.01 else { return nil }
        let w = 7.0 * t
        return S.sp(.bee, .head, x: 0.9 * cos(w) + 0.3, y: 0.2 + 0.5 * sin(1.3 * w), size: 0.42, z: 0.9, alpha: a, flip: cos(w) < 0)
    }
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let proud = S.win(t, 0.2, 1.0)
        let panic = S.win(t, 1.1, 4.3)
        p.flipperRaiseL = 0.6 * proud + 1.2 * panic * (0.5 + 0.5 * S.wave(t, 5))
        p.flipperRaiseR = 0.6 * proud + 1.0 * panic * (0.5 + 0.5 * S.wave(t, 5, 2))
        p.happyEyes = 0.7 * proud
        p.eyeOpen = 1 + 0.15 * panic
        p.rootX = 0.35 * panic * S.wave(t, 0.9)
        p.rootRoll = 0.22 * panic * S.wave(t, 2.4)
        p.rootY = 0.12 * panic * abs(S.wave(t, 3))
        p.headRoll = 0.25 * panic * S.wave(t, 3.5)
        p.feetLiftL = 0.1 * panic * max(0, S.wave(t, 3)); p.feetLiftR = 0.1 * panic * max(0, -S.wave(t, 3))
        p.sprites = [S.sp(.flower, .root, x: 0.85, y: 1.0 + 0.1 * panic * S.wave(t, 4), size: 0.7, rot: 0.15 * panic * S.wave(t, 4))]
            + (bee(t).map { [$0] } ?? [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let watch = S.win(t, 1.0, 4.3)
        let sigh = S.win(t, 4.0, 5.0)
        p.headYaw += 0.3 * watch * S.wave(t, 0.9)
        p.gazeX += 0.6 * watch * S.wave(t, 0.9)
        p.eyeOpen = 1 - 0.3 * sigh
        p.headPitch = 0.2 * sigh
        p.flipperRaiseL = 0.9 * sigh; p.flipperSwingL = 0.6 * sigh
        p.squash = 0.04 * sigh
        p.sprites = (sigh > 0.01 ? [S.sp(.puff, .head, x: 0.45, y: 0.1, size: 0.4, alpha: sigh)] : [])
            + (bee(t).map { [$0] } ?? [])
        return p
    }
}

/// H3 fish too heavy: he drags a giant fish; she finally takes the big end.
enum MxH3: MXScene {
    static let base = "fish-heavy", title = "Fish too heavy", duration = 5.6
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.6)
        let strain = S.win(t, 0.4, 3.6)
        let lift = S.win(t, 3.6, 5.2)
        let pull = S.wave(t, 1.1)
        p.bodyLean = -0.18 * strain * (1 + 0.4 * pull) + 0.05 * lift
        p.rootX = -0.25 * strain * (0.5 + 0.5 * pull) * (1 - lift)
        p.squash = -0.08 * strain
        p.flipperRaiseL = -0.3 * strain; p.flipperRaiseR = -0.3 * strain
        p.flipperSwingL = 0.7 * strain; p.flipperSwingR = 0.7 * strain
        p.eyeOpen = 1 - 0.4 * strain + 0.4 * lift
        p.happyEyes = 0.6 * S.win(t, 4.4, 5.4)
        p.beakOpen = 0.12 * strain * max(0, S.wave(t, 2))
        p.feetRotL = 0.3 * strain * max(0, pull); p.feetRotR = 0.3 * strain * max(0, -pull)
        let sweat = S.win(t, 1.0, 3.6)
        p.sprites = [S.sp(.fish, .root, x: 1.0 + 0.1 * pull * strain, y: 0.35, size: 2.0, z: 0.9, rot: 0.1 - 0.15 * lift)]
            + (sweat > 0.01 ? [S.sp(.sweatDrop, .head, x: -0.5, y: 0.2 - 0.2 * S.sm(t, 1.0, 3.6), size: 0.3, alpha: sweat)] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let look = S.win(t, 0.2, 3.3)
        let help = S.win(t, 3.3, 5.3)
        p.eyeOpen = 1 - 0.3 * look
        p.headRoll = -0.15 * look
        p.flipperRaiseL = 0.9 * look * 0.3 + 1.0 * help
        p.flipperSwingL = 0.8 * help
        p.bodyLean = 0.12 * help
        p.rootX = 0.12 * help
        p.happyEyes = 0.7 * S.win(t, 4.3, 5.3)
        p.sprites = [S.sp(.fish, .root, x: 1.3, y: 0.4, size: 2.0, z: 0.9, alpha: help, rot: 0.1 - 0.12 * help)]
            + (look > 0.01 ? [S.sp(.sweatDrop, .head, x: 0.5, y: 0.35, size: 0.28, alpha: look * (1 - help))] : [])
        return p
    }
}

/// H4 wrong gift: a rock, "diamond"; she is unimpressed, then almost smiles.
enum MxH4: MXScene {
    static let base = "rock-gift", title = "Wrong gift", duration = 5.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let offer = S.win(t, 0.4, 4.4)
        let bow = S.pulse(t, 1.2, 0.5)
        p.flipperRaiseL = -0.6 * offer; p.flipperRaiseR = -0.6 * offer
        p.flipperSwingL = 0.8 * offer; p.flipperSwingR = 0.8 * offer
        p.bodyLean = 0.2 * bow; p.headPitch = 0.2 * bow
        p.happyEyes = 0.85 * S.win(t, 0.5, 4.3)
        p.rootX = 0.1 * offer
        p.sprites = [S.sp(.rock, .root, x: 0.7, y: 0.85, size: 0.5, z: 1.0, alpha: offer)]
            + (S.wave(t, 3) > 0.3 ? [S.sp(.sparkle, .root, x: 0.95, y: 1.15, size: 0.28, z: 1.1, alpha: offer)] : [])
            + (S.win(t, 3.6, 4.6) > 0.01 ? [S.sp(.sweatDrop, .head, x: -0.5, y: 0.2, size: 0.3, alpha: S.win(t, 3.6, 4.6))] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let flat = S.win(t, 0.6, 4.4)
        let soft = S.sm(t, 3.4, 4.0) * (1 - S.sm(t, 4.4, 4.9))
        p.eyeOpen = 1 - 0.45 * flat * (1 - soft)
        p.headRoll = 0.12 * flat
        p.gazeX += 0.3 * S.win(t, 1.0, 2.2)
        p.flipperRaiseL = -0.5 * flat; p.flipperRaiseR = -0.5 * flat
        p.flipperSwingL = 0.6 * flat; p.flipperSwingR = 0.6 * flat
        p.headPitch = 0.1 * flat
        p.happyEyes = 0.5 * soft
        p.squash = 0.03 * soft
        p.sprites = S.win(t, 1.4, 2.6) > 0.01 ? [S.sp(.ellipsis, .head, x: 0.5, y: 0.6, size: 0.45, alpha: S.win(t, 1.4, 2.6))] : []
        return p
    }
}

/// H5 burnt cooking: smoke, a black lump with a bow; she tastes it and makes a face.
enum MxH5: MXScene {
    static let base = "burnt-cooking", title = "Burnt cooking", duration = 5.6
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let cough = S.win(t, 0.4, 2.0)
        let serve = S.win(t, 2.4, 5.2)
        p.flipperRaiseL = 1.0 * cough * (0.5 + 0.5 * S.wave(t, 4)) - 0.5 * serve
        p.flipperRaiseR = -0.5 * serve
        p.flipperSwingR = 0.8 * serve
        p.squash = 0.04 * cough * S.wave(t, 6)
        p.eyeOpen = 1 - 0.5 * cough
        p.beakOpen = 0.1 * cough * max(0, S.wave(t, 6))
        p.happyEyes = 0.85 * S.win(t, 2.6, 5.1)
        p.bodyLean = 0.1 * serve
        let smoke = (0..<5).map { i -> ReactionSprite in
            let u = ((t * 0.5 + Double(i) * 0.2).truncatingRemainder(dividingBy: 1))
            return S.sp(.puff, .head, x: 0.9 + 0.2 * Hash.signed(i), y: -0.3 + 1.6 * u, size: 0.5 + 0.3 * u, alpha: 0.7 * S.win(t, 0.1, 2.6) * (1 - u),
                        tint: SIMD3(0.35, 0.33, 0.33))
        }
        p.sprites = smoke + (serve > 0.01 ? [S.sp(.rock, .root, x: 0.75, y: 0.9, size: 0.45, z: 1.0, alpha: serve, tint: SIMD3(0.2, 0.2, 0.2)),
                                             S.sp(.heart, .root, x: 0.75, y: 1.2, size: 0.18, z: 1.1, alpha: serve, tint: SIMD3(0.4, 0.5, 1))] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let lean = S.win(t, 2.6, 3.6)
        let yuck = S.win(t, 3.6, 5.3)
        p.bodyLean = 0.15 * lean
        p.headPitch = 0.2 * lean - 0.2 * yuck
        p.beakOpen = 0.12 * lean + 0.1 * yuck * max(0, S.wave(t, 5))
        p.eyeOpen = 1 - 0.7 * yuck + 0.1 * lean
        p.headRoll = -0.25 * yuck
        p.squash = -0.06 * yuck
        p.flipperRaiseL = 0.9 * yuck; p.flipperSwingL = 0.6 * yuck
        p.rootX = -0.08 * yuck
        p.sprites = (yuck > 0.01 ? [S.sp(.sweatDrop, .head, x: 0.5, y: 0.3, size: 0.3, alpha: yuck),
                                    S.sp(.puff, .head, x: 0.55, y: -0.2, size: 0.35, alpha: yuck * 0.7, tint: SIMD3(0.4, 0.4, 0.4))] : [])
        return p
    }
}

/// H6 forgot the date: she waits with a clock; he rushes in with flowers and a cake and falls on it.
enum MxH6: MXScene {
    static let base = "late-date", title = "Forgot the date", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let run = S.win(t, 0.2, 2.6)
        let fall = S.sm(t, 2.5, 2.9)
        let up = S.sm(t, 4.4, 5.3)
        let hop = abs(S.wave(t, 3.5))
        p.rootX = -0.5 * (1 - S.sm(t, 0.2, 2.2))
        p.bodyLean = 0.15 * run + 0.6 * fall * (1 - up)
        p.rootY = 0.1 * run * hop - 0.12 * fall * (1 - up)
        p.flipperRaiseL = 0.8 * run; p.flipperRaiseR = 0.8 * run
        p.flipperSwingL = -0.6 * run * S.wave(t, 3.5); p.flipperSwingR = 0.6 * run * S.wave(t, 3.5)
        p.eyeOpen = 1 + 0.12 * run - 0.3 * fall * (1 - up)
        p.happyEyes = 0.7 * S.win(t, 0.3, 2.3) + 0.5 * S.win(t, 4.8, 5.8)
        p.feetRotL = 0.5 * run * max(0, S.wave(t, 3.5)); p.feetRotR = 0.5 * run * max(0, -S.wave(t, 3.5))
        let items = S.win(t, 0.2, 2.6)
        let splat = S.win(t, 2.8, 5.0)
        p.sprites = (items > 0.01 ? [S.sp(.bouquet, .root, x: 0.7, y: 1.0, size: 0.8, alpha: items), S.sp(.cake, .root, x: -0.6, y: 0.9, size: 0.6, alpha: items)] : [])
            + (splat > 0.01 ? [S.sp(.splat, .head, x: 0.1, y: -0.1, size: 0.9, z: 1.0, alpha: splat, tint: SIMD3(1, 0.85, 0.9))] : [])
            + S.dizzy(t, 3.2, 4.6, y: 0.6)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.5)
        let wait = S.win(t, 0.2, 2.5)
        let see = S.win(t, 2.4, 3.2)
        let sigh = S.win(t, 3.2, 4.8)
        let smile = S.win(t, 4.8, 5.9)
        let tap = max(0, S.wave(t, 2.5))
        p.feetLiftL = 0.1 * wait * tap
        p.flipperRaiseL = -0.6 * wait; p.flipperRaiseR = -0.6 * wait
        p.flipperSwingL = 0.7 * wait; p.flipperSwingR = 0.7 * wait
        p.eyeOpen = 1 - 0.3 * wait + 0.2 * see - 0.2 * sigh
        p.headRoll = 0.15 * wait - 0.1 * sigh
        p.headPitch = 0.15 * sigh
        p.happyEyes = 0.8 * smile
        p.squash = 0.04 * smile
        p.sprites = [S.sp(.clock, .head, x: -0.6, y: 0.5, size: 0.55, alpha: S.win(t, 0.2, 3.0))]
            + (sigh > 0.01 ? [S.sp(.puff, .head, x: 0.45, y: 0.1, size: 0.4, alpha: sigh)] : [])
        return p
    }
}

/// H7 sleepwalking: he sleepwalks into her (zzz), she wakes him with a bonk.
enum MxH7: MXScene {
    static let base = "sleepwalk", title = "Sleepwalking", duration = 5.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let walk = S.win(t, 0.2, 2.8)
        let wake = S.sm(t, 3.1, 3.3)
        let bonk = S.pulse(t, 3.0, 0.2)
        p.eyeOpen = (1 - 0.9 * walk) * (1 - wake) + wake * (1 + 0.15 * S.win(t, 3.2, 4.3))
        p.flipperRaiseL = -0.9 * walk * (1 - wake); p.flipperRaiseR = -0.9 * walk * (1 - wake)
        p.flipperSwingL = 1.1 * walk * (1 - wake); p.flipperSwingR = 1.1 * walk * (1 - wake)
        p.bodyLean = 0.08 * walk
        p.rootX = 0.3 * S.sm(t, 0.2, 2.8) * (1 - S.sm(t, 3.2, 3.8)) + 0.04 * walk * S.wave(t, 2)
        p.rootRoll = 0.05 * walk * S.wave(t, 1.2)
        p.squash = -0.2 * bonk * 2
        p.rootWidth = 1 + 0.15 * bonk
        p.headRoll = 0.1 * walk * S.wave(t, 0.8)
        var s = S.dizzy(t, 3.1, 4.5, y: 0.5)
        if walk * (1 - wake) > 0.01 { s.append(S.sp(.zzz, .head, x: 0.4, y: 0.7 + 0.15 * S.wave(t, 1), size: 0.5, alpha: walk * (1 - wake))) }
        p.sprites = s + S.bang(t, 3.3, 4.4)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let hit = S.sm(t, 2.5, 2.8) * (1 - S.sm(t, 3.4, 4.2))
        let bonk = S.pulse(t, 3.0, 0.15)
        p.rootX = -0.2 * S.pulse(t, 2.8, 0.4)
        p.eyeOpen = 1 + 0.12 * S.win(t, 2.6, 3.3) - 0.3 * S.win(t, 3.3, 4.6)
        p.flipperRaiseL = 1.5 * S.win(t, 2.7, 3.5) - 0.4 * bonk
        p.flipperSwingL = -0.4 + 0.9 * bonk
        p.bodyLean = 0.1 * hit
        p.headRoll = -0.12 * S.win(t, 3.4, 4.6)
        p.happyEyes = 0
        p.sprites = S.bang(t, 2.5, 3.2) + S.burst(t, 3.0, .impact, x: 0.9, y: 1.4, size: 0.5, n: 1, r: 0)
            + S.anger(t, 3.3, 4.5)
        return p
    }
}

/// H8 flower rocket: he launches a flower with a rocket, it goes wrong; he ends up sooty and fluffy; she forgives.
enum MxH8: MXScene {
    static let base = "flower-rocket", title = "Flower rocket", duration = 5.8
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.5)
        let prep = S.win(t, 0.2, 1.6)
        let boom = S.pulse(t, 2.6, 0.2)
        let after = S.win(t, 2.7, 5.5)
        p.flipperRaiseL = 0.4 * prep - 0.2 * after; p.flipperRaiseR = 0.4 * prep
        p.squash = -0.1 * S.pulse(t, 1.7, 0.4) + 0.25 * boom - 0.05 * after
        p.rootWidth = 1 + 0.25 * after * (1 + 0.1 * S.wave(t, 5))
        p.rootY = 0.3 * boom
        p.rootRoll = 0.1 * after * S.wave(t, 1.5)
        p.eyeOpen = 1 + 0.15 * S.win(t, 1.4, 2.6) + 0.1 * after
        p.happyEyes = 0.5 * S.win(t, 4.6, 5.6)
        p.headPitch = 0.1 * after
        let lift = S.sm(t, 1.8, 2.5)
        let rk = (t < 2.6) ? [S.sp(.rocket, .root, x: 0.9, y: 0.4 + 2.2 * lift * lift, size: 0.9 + 0.1 * lift, z: 0.9, alpha: S.win(t, 0.2, 2.65),
                                  rot: -0.1 * lift)] : []
        let sparks = S.burst(t, 2.65, .sparkle, x: 0.4, y: 1.8, size: 0.35, n: 6, r: 1.1) + S.burst(t, 2.65, .puff, x: 0, y: 1.0, size: 0.6, n: 5, r: 0.9, tint: SIMD3(0.3, 0.3, 0.3))
        let soot = after > 0.01 ? [S.sp(.puff, .head, x: 0, y: 0.1, size: 1.1, z: 0.9, alpha: 0.5 * after * (1 - S.sm(t, 4.2, 5.5)), tint: SIMD3(0.15, 0.15, 0.15))] : []
        p.sprites = rk + sparks + soot + S.dizzy(t, 3.0, 4.4, y: 0.5)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let watch = S.win(t, 0.8, 2.6)
        let flinch = S.pulse(t, 2.65, 0.3)
        let sigh = S.win(t, 3.0, 4.6)
        let smile = S.win(t, 4.6, 5.6)
        p.eyeOpen = 1 + 0.1 * watch - 0.4 * sigh
        p.gazeY = 0.5 * watch
        p.headPitch = -0.15 * watch + 0.2 * sigh
        p.rootY = 0.05 * flinch
        p.squash = -0.08 * flinch
        p.flipperRaiseL = 0.8 * sigh; p.flipperSwingL = 0.5 * sigh
        p.happyEyes = 0.8 * smile
        p.sprites = (sigh > 0.01 ? [S.sp(.puff, .head, x: 0.45, y: 0.1, size: 0.4, alpha: sigh)] : []) + S.bang(t, 2.55, 3.1)
        return p
    }
}

/// H9 wrong-foot dance: he steps on her foot and keeps apologizing.
enum MxH9: MXScene {
    static let base = "wrong-foot", title = "Wrong-foot dance", duration = 5.4
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let dance = S.win(t, 0.2, 2.2)
        let oops = S.win(t, 2.2, 5.2)
        let step = S.wave(t, 1.6)
        p.rootRoll = 0.1 * dance * step
        p.rootX = 0.12 * dance * S.wave(t, 0.8)
        p.flipperRaiseL = 0.8 * dance; p.flipperRaiseR = 0.4 * dance
        p.feetLiftL = 0.1 * dance * max(0, step); p.feetLiftR = 0.1 * dance * max(0, -step)
        p.happyEyes = 0.7 * dance
        let bow = max(0, S.wave(t, 1.3, 1.5)) * oops
        p.bodyLean = 0.28 * bow; p.headPitch = 0.2 * bow
        p.eyeOpen = 1 + 0.12 * oops
        p.squash = -0.05 * bow
        p.sprites = S.bang(t, 2.2, 2.9, x: 0.4, y: 0.7) + (oops > 0.01 ? [S.sp(.sweatDrop, .head, x: -0.5, y: 0.25, size: 0.3, alpha: oops)] : [])
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let dance = S.win(t, 0.2, 2.1)
        let ouch = S.win(t, 2.1, 4.0)
        let accept = S.win(t, 4.0, 5.2)
        let step = S.wave(t, 1.6)
        p.rootRoll = -0.1 * dance * step
        p.flipperRaiseL = 0.4 * dance; p.flipperRaiseR = 0.4 * dance
        p.happyEyes = 0.6 * dance + 0.5 * accept
        p.feetLiftL = 0.4 * ouch * (0.8 + 0.2 * S.wave(t, 4)) + 0.1 * dance * max(0, -step)
        p.rootY = 0.04 * ouch * abs(S.wave(t, 3))
        p.rootRoll += 0.12 * ouch * S.wave(t, 3)
        p.eyeOpen = 1 + 0.15 * S.win(t, 2.1, 2.7) - 0.5 * S.win(t, 2.7, 4.0)
        p.beakOpen = 0.1 * ouch
        p.flipperRaiseR += 0.8 * ouch
        p.squash = 0.03 * accept
        p.sprites = S.bang(t, 2.1, 3.0, x: 0.4, y: 0.7) + S.steam(t, 3.0, 3.9)
        return p
    }
}

/// H10 trap fail: he builds a trap to catch her fish and catches himself.
enum MxH10: MXScene {
    static let base = "trap-fail", title = "Trap fail", duration = 5.4
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.4)
        let sneak = S.win(t, 0.2, 2.0)
        let net = S.sm(t, 2.3, 2.7)
        let struggle = S.win(t, 2.8, 4.8)
        p.bodyLean = 0.2 * sneak; p.squash = -0.1 * sneak - 0.12 * net * (1 - S.sm(t, 4.6, 5.2))
        p.feetLiftL = 0.08 * sneak * max(0, S.wave(t, 2)); p.feetLiftR = 0.08 * sneak * max(0, -S.wave(t, 2))
        p.happyEyes = 0.5 * sneak
        p.eyeOpen = 1 + 0.15 * S.pulse(t, 2.7, 0.3) - 0.2 * struggle
        p.rootRoll = 0.12 * struggle * S.wave(t, 4)
        p.rootX = 0.1 * struggle * S.wave(t, 3)
        p.flipperRaiseL = 0.9 * struggle * (0.5 + 0.5 * S.wave(t, 5)); p.flipperRaiseR = 0.9 * struggle * (0.5 + 0.5 * S.wave(t, 5, 1.5))
        p.sprites = [S.sp(.net, .root, x: 0, y: 2.8 - 1.9 * net * net, size: 2.6, z: 1.0, alpha: S.win(t, 0.4, 5.0) * (t > 1.9 ? 1 : 0))]
            + S.bang(t, 2.5, 3.4, x: 0.5, y: 0.7) + S.dizzy(t, 4.0, 5.2, y: 0.5)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let see = S.win(t, 2.3, 3.0)
        let laugh = S.win(t, 3.0, 5.1)
        p.eyeOpen = 1 + 0.15 * see
        p.happyEyes = 0.9 * laugh
        p.squash = 0.06 * laugh * S.wave(t, 7)
        p.headRoll = -0.2 * laugh * S.wave(t, 2)
        p.beakOpen = 0.15 * laugh
        p.flipperRaiseL = 0.7 * laugh; p.flipperRaiseR = 0.4 * laugh
        p.sprites = S.bang(t, 2.3, 3.0, x: 0.4, y: 0.7, .exclamation)
        return p
    }
}

/// H11 too many flowers: a huge bouquet blocks his view and he walks into a wall; she pulls him out.
enum MxH11: MXScene {
    static let base = "flower-wall", title = "Too many flowers", duration = 5.6
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let walk = S.win(t, 0.2, 2.2)
        let hit = S.sm(t, 2.2, 2.35) * (1 - S.sm(t, 2.5, 3.0))
        let stuck = S.win(t, 2.35, 3.6)
        let pull = S.sm(t, 3.6, 3.9)
        p.rootX = -0.4 * (1 - S.sm(t, 0.2, 2.2)) + 0.12 * hit - 0.3 * stuck * 0.3 + 0.35 * (S.sm(t, 3.5, 3.9) * (1 - S.sm(t, 4.2, 4.8))) * 0
        p.bodyLean = 0.1 * walk - 0.35 * hit * 1.0 + 0.3 * stuck * 0 - 0.1 * pull
        p.rootWidth = 1 - 0.15 * stuck * (1 - pull)
        p.squash = -0.1 * stuck * (1 - pull) + 0.1 * pull * (1 - S.sm(t, 4.0, 4.6))
        p.headRoll = 0.12 * walk * S.wave(t, 2)
        p.flipperRaiseL = 0.5 * walk; p.flipperRaiseR = 0.5 * walk
        p.eyeOpen = 1 + 0.12 * pull
        p.happyEyes = 0.7 * S.win(t, 4.4, 5.4)
        p.feetLiftL = 0.08 * walk * max(0, S.wave(t, 2.2)); p.feetLiftR = 0.08 * walk * max(0, -S.wave(t, 2.2))
        let fall = S.sm(t, 4.0, 4.6)
        p.sprites = [S.sp(.bouquet, .root, x: 0.15, y: 1.4 - 1.0 * fall, size: 2.6, z: 1.2, alpha: S.sm(t, 0, 0.5), rot: 0.1 * S.wave(t, 2) * walk + 0.3 * fall)]
            + S.burst(t, 2.25, .impact, x: 0.9, y: 1.3, size: 0.5, n: 1, r: 0) + S.dizzy(t, 2.6, 3.6, y: 0.6)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let see = S.win(t, 2.2, 3.0)
        let pull = S.win(t, 3.0, 4.2)
        let end = S.win(t, 4.3, 5.4)
        p.eyeOpen = 1 + 0.1 * see - 0.3 * end
        p.flipperRaiseL = 0.8 * pull; p.flipperSwingL = 0.8 * pull
        p.bodyLean = -0.15 * pull * S.sm(t, 3.3, 3.7) * (1 - S.sm(t, 3.9, 4.2))
        p.rootX = -0.1 * pull
        p.headRoll = -0.12 * end
        p.happyEyes = 0.6 * end
        p.squash = 0.03 * end
        p.sprites = S.bang(t, 2.2, 3.0, x: 0.4, y: 0.7)
        return p
    }
}

/// H12 lost in thought: he follows a butterfly and wanders off; she drags him back by the flipper.
enum MxH12: MXScene {
    static let base = "butterfly", title = "Lost in thought", duration = 6.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration, 0.3)
        let dream = S.win(t, 0.2, 3.2)
        let yank = S.sm(t, 3.2, 3.5)
        let drift = S.sm(t, 0.4, 3.2)
        let bx = 0.5 + 0.8 * S.wave(t, 0.7), by = 0.4 + 0.3 * S.wave(t, 1.3)
        p.rootX = -0.5 * drift * (1 - yank) + 0.06 * S.wave(t, 0.9) * dream
        p.rootYaw -= 0.6 * dream * (1 - yank)
        p.headYaw += 0.2 * dream * S.wave(t, 0.7, 0.5)
        p.gazeX = 0.6 * S.wave(t, 0.7) * dream
        p.gazeY = 0.5 * dream
        p.headRoll = 0.2 * dream * S.wave(t, 0.7)
        p.happyEyes = 0.6 * dream
        p.flipperRaiseL = 0.3 * dream; p.flipperRaiseR = 0.3 * dream
        p.squash = -0.1 * S.pulse(t, 3.4, 0.3) + 0.1 * S.pulse(t, 3.2, 0.2)
        p.eyeOpen = 1 + 0.15 * S.win(t, 3.3, 4.3)
        p.happyEyes += 0.7 * S.win(t, 4.6, 5.8)
        p.sprites = [S.sp(.butterfly, .head, x: bx, y: by, size: 0.45, z: 0.8, alpha: S.win(t, 0.2, 3.4), rot: 0.2 * S.wave(t, 3), flip: S.wave(t, 0.7, .pi / 2) < 0)]
            + S.bang(t, 3.3, 4.3)
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let notice = S.win(t, 1.5, 3.0)
        let pull = S.win(t, 2.8, 3.9)
        let end = S.win(t, 4.0, 5.6)
        p.eyeOpen = 1 - 0.35 * notice
        p.flipperRaiseL = 0.6 * notice + 0.8 * pull
        p.flipperSwingL = 0.5 * pull
        p.rootX = -0.15 * pull * S.sm(t, 3.0, 3.4)
        p.bodyLean = -0.15 * pull
        p.headPitch = 0.15 * end
        p.headRoll = -0.15 * end
        p.happyEyes = 0.5 * S.win(t, 4.6, 5.8)
        p.sprites = (end > 0.01 ? [S.sp(.puff, .head, x: 0.45, y: 0.1, size: 0.4, alpha: end)] : [])
        return p
    }
}

/// H13 sneeze back: he sneezes and blows the flower away; she scolds him.
enum MxH13: MXScene {
    static let base = "sneeze-flower", title = "Sneeze back", duration = 5.0
    static func him(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let offer = S.win(t, 0.2, 1.6)
        let windup = S.sm(t, 1.0, 1.8) * (1 - S.sm(t, 1.8, 1.9))
        let achoo = S.pulse(t, 1.95, 0.25)
        let shame = S.win(t, 2.8, 4.8)
        p.headPitch = -0.35 * windup + 0.45 * achoo + 0.2 * shame
        p.bodyLean = -0.1 * windup + 0.2 * achoo
        p.squash = 0.12 * windup - 0.12 * achoo
        p.eyeOpen = 1 - 0.9 * (windup + achoo) * 0.9 - 0.2 * shame
        p.beakOpen = 0.25 * windup + 0.2 * achoo
        p.flipperRaiseL = -0.5 * offer + 0.4 * achoo; p.flipperRaiseR = p.flipperRaiseL
        p.flipperSwingL = 0.7 * offer; p.flipperSwingR = 0.7 * offer
        p.happyEyes = 0.7 * offer * (1 - windup)
        p.rootX = -0.08 * achoo
        let u = (t - 1.95) / 1.6
        var s: [ReactionSprite] = []
        let held = S.win(t, 0.2, 1.95)
        if held > 0.01 { s.append(S.sp(.flower, .root, x: 0.8, y: 0.95, size: 0.6, z: 1.0, alpha: held)) }
        if u > 0, u < 1 {
            for i in 0..<5 {
                let sp = 1.0 + 0.5 * Hash.unit(i)
                s.append(S.sp(.flower, .root, x: 0.8 + 2.4 * u * sp, y: 0.95 + 0.7 * sin(u * 3) + 0.4 * Hash.signed(i + 9) * u, size: 0.3 - 0.1 * Hash.unit(i + 3),
                              z: 1.0, alpha: 1 - S.sm(u, 0.6, 1), rot: u * 8 * Hash.signed(i + 5)))
            }
        }
        s += S.burst(t, 2.0, .puff, x: 0.9, y: 1.7, size: 0.35, n: 3, r: 0.7)
        p.sprites = s
        return p
    }
    static func her(_ t: Double) -> ReactionPose {
        var p = ReactionPose(); S.face(&p, t, duration)
        let hit = S.pulse(t, 2.3, 0.3)
        let scold = S.win(t, 2.7, 4.8)
        p.rootX = -0.1 * hit
        p.eyeOpen = 1 + 0.1 * S.win(t, 1.8, 2.5) - 0.4 * scold
        p.squash = -0.06 * hit
        p.flipperRaiseL = 1.1 * scold; p.flipperSwingL = 0.5 * scold * S.wave(t, 3)
        p.headRoll = -0.1 * scold * S.wave(t, 2.2)
        p.headYaw += 0.1 * scold * S.wave(t, 3)
        p.beakOpen = 0.12 * scold * max(0, S.wave(t, 6))
        p.sprites = S.anger(t, 2.8, 4.6) + S.bang(t, 2.2, 2.8)
        return p
    }
}
