import Foundation

// Bossy / attitude clips B1-B13. Partner on the screen right (+x). She leads; he serves; it ends warm.

// MARK: B1 queen mode

/// Her: imperious pointing (away from him, toward the fish).
enum B1PointHer: PetReaction {
    static let name = "b1-point-her", title = "Queen: point (her)", duration = 2.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.4, 0.25)
        let pt = GK.win(t, 0.4, 2.1, 0.2)
        p.rootYaw = 0.15 * on
        p.headPitch = -0.12 * on; p.headYaw = -0.5 * pt
        p.flipperRaiseR = 1.3 * pt; p.flipperSwingR = 0.3 * pt
        p.flipperRaiseL = 0.1 * on; p.eyeOpen = 1 - 0.25 * on
        p.bodyLean = -0.05 * on; p.squash = 0.05 * on
        p.rootYaw += -0.4 * pt
        p.sprites = GK.txt(t, 0.5, x: -0.9, y: 3.0, size: 0.5, rot: -0.2)
        return p
    }
}

/// Him: salutes, scurries (the director walks him off).
enum B1PointHim: PetReaction {
    static let name = "b1-point-him", title = "Queen: point (him)", duration = 2.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.4, 0.25)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        let bow = GK.win(t, 0.4, 1.2, 0.2)
        p.bodyLean = 0.3 * bow; p.headPitch = 0.2 * bow
        let sal = GK.win(t, 1.2, 2.2, 0.15)
        p.flipperRaiseL = 1.2 * sal; p.flipperSwingL = 0.6 * sal
        p.eyeOpen = 1 + 0.1 * sal; p.squash = 0.08 * GK.hop(t, 1.3, 0.3)
        p.sprites = GK.sweat(t, 0.5, 1.4)
        return p
    }
}

/// Him: presents the fish, hopeful.
enum B1FishHim: PetReaction {
    static let name = "b1-fish-him", title = "Queen: fish (him)", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.25)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        let off = GK.win(t, 0.2, 3.2, 0.3)
        p.flipperRaiseL = 0.7 * off; p.flipperSwingL = 0.9 * off
        p.bodyLean = 0.2 * GK.win(t, 0.2, 1.0) + 0.1 * off
        p.headRoll = -0.1 * off + 0.05 * sin(t * 8) * GK.win(t, 1.0, 2.4)
        p.eyeOpen = 1 + 0.1 * GK.win(t, 1.2, 2.6)
        p.happyEyes = GK.win(t, 2.7, 3.6)
        p.squash = 0.06 * GK.hop(t, 2.8, 0.4)
        var s: [ReactionSprite] = []
        s.append(GK.sp(.fish, .root, x: 0.7, y: 1.1, z: 0.9, size: 0.8 * GK.pop(t, 0.15, 0.25) * (1 - Ease.smooth(t, 3.0, 3.4)), rot: 0.2 + 0.05 * sin(t * 6)))
        s += GK.sweat(t, 1.4, 2.4, side: -1)
        p.sprites = s
        return p
    }
}

/// Her: inspects the fish, sniffs, a small nod.
enum B1FishHer: PetReaction {
    static let name = "b1-fish-her", title = "Queen: fish (her)", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.25)
        p.rootYaw = 0.25 * on
        let look = GK.win(t, 0.3, 2.4, 0.2)
        p.headYaw = 0.4 * look; p.headPitch = 0.15 * look; p.bodyLean = 0.1 * look
        p.headRoll = 0.12 * sin(t * 2.5) * look
        p.eyeOpen = 1 - 0.3 * look
        p.beakOpen = 0.04 * GK.win(t, 1.0, 1.4)
        GK.attitude(&p, GK.win(t, 0.3, 2.4))
        let nod = GK.win(t, 2.4, 3.4, 0.1)
        p.headPitch += 0.3 * sin(Ease.clamp01((t - 2.4) / 1.0) * .pi * 2) * nod
        p.happyEyes = 0.7 * GK.win(t, 2.8, 3.6)
        var s: [ReactionSprite] = []
        s.append(GK.sp(.fish, .root, x: 0.75, y: 1.2, z: 0.9, size: 0.8 * GK.pop(t, 0.15, 0.25) * (1 - Ease.smooth(t, 3.0, 3.4)), rot: 0.2))
        s += GK.hearts(t, 2.9, 3.5, x: 0.3, n: 1)
        p.sprites = s
        return p
    }
}

// MARK: B2 photo shoot

/// Her: diva poses, then rejects the photo.
enum B2PhotoHer: PetReaction {
    static let name = "b2-photo-her", title = "Photo shoot: her", duration = 5.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.0, 0.3)
        let a = GK.win(t, 0.3, 1.6, 0.2), b = GK.win(t, 1.8, 2.7, 0.2)
        p.rootYaw = 0.2 * on
        p.headRoll = -0.3 * a + 0.3 * b; p.headYaw = 0.25 * a - 0.2 * b
        p.flipperRaiseL = 0.5 * a + 0.9 * b; p.flipperRaiseR = 0.6 * a
        p.flipperSwingL = 0.5 * b
        p.happyEyes = 0.8 * a + 0.8 * b
        p.squash = 0.06 * a + 0.05 * GK.hop(t, 1.9, 0.3)
        // flash at 1.6 and 2.8, then looks at the photo and frowns
        let frown = GK.win(t, 3.0, 4.8, 0.2)
        p.eyeOpen *= 1 - 0.35 * frown; p.headPitch = 0.1 * frown
        p.headRoll += 0.2 * sin(t * 12) * GK.win(t, 3.6, 4.4, 0.1)   // head shake
        p.flipperRaiseL += 0.3 * frown
        GK.attitude(&p, GK.win(t, 3.9, 4.9))
        var s = GK.angry(t, 3.6, 4.9)
        s += GK.sparkles(t, 0.4, 1.6, 1.8)
        let fl = GK.win(t, 1.55, 1.8, 0.04) + GK.win(t, 2.75, 3.0, 0.04)
        if fl > 0.01 { s.append(GK.sp(.cameraFlash, .root, x: 1.4, y: 1.5, z: 1.1, size: 2.4, alpha: fl)) }
        p.sprites = s
        return p
    }
}

/// Him: photographer; kneels for angles, takes shots, retakes.
enum B2PhotoHim: PetReaction {
    static let name = "b2-photo-him", title = "Photo shoot: him", duration = 5.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.0, 0.3)
        p.rootYaw = 0.45 * on; p.headYaw = 0.3 * on
        // holds both flippers up as a viewfinder
        let vf = GK.win(t, 0.2, 3.0, 0.2)
        p.flipperRaiseL = 0.8 * vf; p.flipperRaiseR = 0.8 * vf; p.flipperSwingL = 1.0 * vf; p.flipperSwingR = 1.0 * vf
        let crouch = GK.win(t, 0.8, 1.8, 0.2)
        p.squash = -0.1 * crouch; p.rootY = -0.1 * crouch; p.bodyLean = 0.1 * crouch
        p.eyeOpen = 1 - 0.5 * GK.win(t, 0.4, 1.6)   // squint
        let shot = GK.hop(t, 1.55, 0.25) + GK.hop(t, 2.75, 0.25)
        p.squash += 0.1 * shot
        let sad = GK.win(t, 3.2, 4.6, 0.2)
        p.headPitch = 0.2 * sad; p.eyeOpen = p.eyeOpen * (1 - sad) + 1.0 * sad
        p.rootYaw += -0.1 * sad
        let again = GK.win(t, 4.1, 4.9, 0.1)
        p.flipperRaiseL += 0.8 * again; p.flipperRaiseR += 0.8 * again
        p.happyEyes = 0.7 * GK.win(t, 0.3, 0.9) + 0.4 * again
        var s: [ReactionSprite] = GK.sweat(t, 3.4, 4.3, side: -1)
        let fl = GK.win(t, 1.55, 1.8, 0.04) + GK.win(t, 2.75, 3.0, 0.04)
        if fl > 0.01 { s.append(GK.sp(.cameraFlash, .root, x: 0.6, y: 1.4, z: 1.1, size: 1.2, alpha: fl)) }
        p.sprites = s
        return p
    }
}

// MARK: B3 boss inspection

/// Her: scrutinizes, fixes his bow tie, waves him off.
enum B3InspectHer: PetReaction {
    static let name = "b3-inspect-her", title = "Inspection: her", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        p.rootYaw = 0.3 * on
        let scan = GK.win(t, 0.3, 2.0, 0.2)
        p.headYaw = 0.4 * scan * sin(t * 2.6) + 0.1 * scan; p.headPitch = 0.12 * scan * sin(t * 1.3 + 1)
        p.eyeOpen = 1 - 0.3 * scan; p.bodyLean = 0.06 * scan
        GK.attitude(&p, scan)
        let fix = GK.win(t, 2.1, 3.3, 0.15)
        p.flipperRaiseL = 0.9 * fix + 0.3 * scan; p.flipperSwingL = 0.8 * fix + 0.05 * sin(t * 14) * fix
        p.bodyLean += 0.15 * fix; p.rootX = 0.12 * fix
        let wave = GK.win(t, 3.5, 4.7, 0.15)
        p.flipperRaiseL += 1.0 * wave; p.flipperSwingL += 0.5 * sin(t * 8) * wave
        p.headPitch -= 0.15 * wave; p.happyEyes = 0.7 * wave
        var s: [ReactionSprite] = []
        s += GK.sparkles(t, 2.9, 3.4, 3.5)
        p.sprites = s
        return p
    }
}

/// Him: stands at attention, gulps, bow tie gets fixed, salutes.
enum B3InspectHim: PetReaction {
    static let name = "b3-inspect-him", title = "Inspection: him", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        p.rootYaw = 0.1 * on
        let att = GK.win(t, 0.2, 3.5, 0.2)
        p.squash = 0.12 * att; p.headPitch = -0.1 * att
        GK.flippers(&p, l: -0.1 * att, r: -0.1 * att)
        p.eyeOpen = 1 + 0.08 * att
        p.gazeX = 0.5 * sin(t * 1.8) * att
        let gulp = GK.win(t, 1.4, 1.7, 0.08)
        p.squash += -0.05 * gulp
        p.headPitch += 0.15 * GK.win(t, 2.2, 3.2)    // chin down for the tie
        p.happyEyes = 0.8 * GK.win(t, 3.2, 3.5, 0.08)
        let sal = GK.win(t, 3.6, 4.8, 0.15)
        p.flipperRaiseL = 1.25 * sal; p.flipperSwingL = 0.6 * sal
        p.squash += 0.05 * GK.hop(t, 3.7, 0.3)
        var s = GK.sweat(t, 1.0, 2.0, side: -1)
        s += GK.sparkles(t, 2.9, 3.4, 2.0)
        p.sprites = s
        return p
    }
}

// MARK: B4 time-out corner

/// Her: points to the corner, stern.
enum B4SendHer: PetReaction {
    static let name = "b4-send-her", title = "Time-out: send (her)", duration = 3.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.8, 0.25)
        let pt = GK.win(t, 0.4, 2.5, 0.2)
        p.flipperRaiseR = 1.3 * pt; p.flipperSwingR = 0.3 * pt
        p.headYaw = -0.4 * pt; p.rootYaw = -0.3 * pt + 0.1 * on
        p.headPitch = -0.1 * pt; p.eyeOpen = 1 - 0.35 * pt
        p.flipperRaiseL = 0.1 * on; p.squash = 0.04 * on
        p.rootRoll = 0.04 * sin(t * 18) * GK.win(t, 0.5, 1.3)
        p.sprites = GK.angry(t, 0.5, 2.4, side: -1)
        return p
    }
}
/// Him: droops, ellipsis.
enum B4SendHim: PetReaction {
    static let name = "b4-send-him", title = "Time-out: send (him)", duration = 3.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.8, 0.25)
        p.rootYaw = 0.35 * on
        let sag = GK.win(t, 0.5, 2.6, 0.3)
        p.headPitch = 0.3 * sag; p.squash = -0.06 * sag; p.bodyLean = 0.15 * sag
        p.eyeOpen = 1 - 0.1 * sag
        GK.flippers(&p, l: -0.1 * sag, r: -0.1 * sag)
        p.headYaw = 0.25 * on
        var s: [ReactionSprite] = []
        let e = GK.win(t, 1.0, 2.8, 0.2)
        if e > 0.01 { s.append(GK.sp(.ellipsis, .head, x: -0.5, y: 0.7, z: 0.6, size: 0.4, alpha: e)) }
        p.sprites = s
        return p
    }
}

/// Him in the corner: peeks over his shoulder.
enum B4PeekHim: PetReaction {
    static let name = "b4-peek-him", title = "Time-out: peek (him)", duration = 3.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.0, 0.25)
        p.rootYaw = -0.9 * on     // facing the wall
        let peek = GK.win(t, 0.6, 1.2, 0.1) + GK.win(t, 1.8, 2.5, 0.1)
        p.headYaw = 1.0 * min(1, peek)
        p.gazeX = 0.8 * min(1, peek)
        p.headPitch = 0.1 * on - 0.08 * peek
        p.eyeOpen = 1 + 0.08 * peek
        p.squash = -0.03 * on
        p.sprites = []
        return p
    }
}
/// Her ignoring him: looks away, foot tap, secret glance.
enum B4PeekHer: PetReaction {
    static let name = "b4-peek-her", title = "Time-out: ignore (her)", duration = 3.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.0, 0.25)
        p.rootYaw = -0.5 * on; p.headYaw = -0.4 * on
        GK.attitude(&p, on)
        p.feetRotL = 0.35 * max(0, sin(t * 7)) * on; p.feetLiftL = 0.05 * max(0, sin(t * 7)) * on
        let glance = GK.win(t, 1.2, 1.7, 0.08) + GK.win(t, 2.3, 2.7, 0.08)
        p.headYaw += 0.8 * min(1, glance); p.gazeX = 0.9 * min(1, glance)
        p.happyEyes = 0.3 * GK.win(t, 2.4, 3.0)
        p.sprites = GK.angry(t, 0.2, 1.0, side: -1)
        return p
    }
}

/// Her: beckons him back.
enum B4CallHer: PetReaction {
    static let name = "b4-call-her", title = "Time-out: call (her)", duration = 2.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.4, 0.2)
        p.rootYaw = 0.2 * on; p.headYaw = 0.35 * on
        let beck = GK.win(t, 0.3, 2.0, 0.15)
        p.flipperRaiseL = 1.0 * beck; p.flipperSwingL = 0.5 + 0.4 * sin(t * 9) * beck
        p.happyEyes = 0.5 * GK.win(t, 1.0, 2.3); p.eyeOpen = 1 - 0.2 * on
        p.headRoll = -0.12 * on
        p.sprites = GK.hearts(t, 1.5, 2.2, x: 0.4, n: 1)
        return p
    }
}
/// Him: perks up, happy hop.
enum B4CallHim: PetReaction {
    static let name = "b4-call-him", title = "Time-out: call (him)", duration = 2.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 2.4, 0.2)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        p.eyeOpen = 1 + 0.15 * GK.win(t, 0.3, 1.0); p.squash = 0.1 * GK.win(t, 0.3, 0.8)
        let h = GK.hop(t, 0.8, 0.4) + GK.hop(t, 1.3, 0.4)
        p.rootY = 0.3 * h; p.squash += 0.06 * h
        GK.flippers(&p, l: 1.0 * GK.win(t, 0.8, 1.9), r: 1.0 * GK.win(t, 0.8, 1.9), swingL: 0.2 * sin(t * 14))
        p.happyEyes = GK.win(t, 0.9, 2.3)
        p.sprites = []
        return p
    }
}

// MARK: B5 command practice

/// Her: gives three commands, glares at the wrong one.
enum B5CommandHer: PetReaction {
    static let name = "b5-command-her", title = "Commands: her", duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 6.2, 0.3)
        p.rootYaw = 0.25 * on; p.headYaw = 0.25 * on
        GK.attitude(&p, 0.5 * on)
        var s: [ReactionSprite] = []
        for (i, c) in [0.5, 2.2, 3.9].enumerated() {
            let pt = GK.win(t, c, c + 0.8, 0.1)
            p.flipperRaiseL += 1.1 * pt; p.flipperSwingL += 0.4 * pt
            p.beakOpen += 0.1 * pt; p.squash += 0.05 * pt
            s += GK.txt(t, c + 0.05, x: -0.8, y: 3.0, size: 0.6 + 0.06 * Double(i), rot: i == 1 ? 0.25 : -0.2)
        }
        // wrong spin at 2.2..4.0 -> glare
        let gl = GK.win(t, 3.1, 3.9, 0.12)
        p.eyeOpen *= 1 - 0.25 * gl; p.headRoll += 0.15 * gl
        let nod = GK.win(t, 5.0, 6.0, 0.15)
        p.headPitch += 0.2 * sin(Ease.clamp01((t - 5.0) / 0.8) * .pi * 2) * nod
        p.happyEyes = 0.7 * GK.win(t, 5.3, 6.1)
        s += GK.angry(t, 3.1, 3.9)
        p.sprites = s
        return p
    }
}

/// Him: sit, spin (does a roll instead), roll.
enum B5CommandHim: PetReaction {
    static let name = "b5-command-him", title = "Commands: him", duration = 6.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 6.2, 0.3)
        p.rootYaw = 0.3 * on; p.headYaw = 0.3 * on
        p.eyeOpen = 1 + 0.08 * on
        // sit
        let sit = GK.win(t, 0.9, 2.0, 0.15)
        p.squash += -0.22 * sit; p.rootY -= 0.2 * sit; p.feetRotL += -0.6 * sit; p.feetRotR += -0.6 * sit
        p.happyEyes += 0.5 * sit
        // "spin" -> he rolls sideways instead
        let u = GK.prog(t, 2.8, 3.7)
        p.rootRoll += 2 * .pi * Ease.smooth(u, 0, 1) * (u < 1 ? 1 : 0)
        p.rootY += 0.4 * sin(Ease.clamp01(u) * .pi)
        // then spins correctly on the right command at 4.4
        let v = GK.prog(t, 4.4, 5.4)
        p.rootYaw += 2 * .pi * Ease.smooth(v, 0, 1) * (v < 1 ? 1 : 0)
        p.sprites = GK.sweat(t, 3.8, 4.5, side: -1)
        let ok = GK.win(t, 5.5, 6.2, 0.1)
        p.happyEyes += ok; p.squash += 0.05 * GK.hop(t, 5.5, 0.4)
        p.sprites += GK.hearts(t, 5.5, 6.0, x: 0.4, n: 1)
        return p
    }
}

// MARK: B6 shopping bags

/// Her: loads bags onto him, then helps.
enum B6BagsHer: PetReaction {
    static let name = "b6-bags-her", title = "Shopping: her", duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.8, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.3 * on
        var s: [ReactionSprite] = []
        for (i, c) in [0.4, 1.4, 2.3].enumerated() {
            let g = GK.win(t, c, c + 0.7, 0.1)
            p.flipperRaiseL += 0.9 * g; p.flipperSwingL += 0.7 * g; p.bodyLean += 0.1 * g
            p.rootX += 0.1 * g
            let u = GK.prog(t, c, c + 0.5)
            if u > 0 && u < 1 { s.append(GK.sp(.shoppingBag, .root, x: GK.lerp(0.5, 1.0, u), y: 1.2 + 0.3 * sin(u * .pi), z: 0.9, size: 0.7, rot: 0.1 * Double(i))) }
        }
        p.happyEyes = 0.6 * GK.win(t, 0.5, 2.8)
        let wob = GK.win(t, 3.3, 4.0, 0.1)
        p.eyeOpen += 0.12 * wob; GK.flippers(&p, l: 1.2 * wob, r: 1.2 * wob)
        s += GK.txt(t, 3.5, x: -0.8, y: 2.9, size: 0.55, rot: -0.2)
        let help = GK.win(t, 4.1, 5.6, 0.15)
        p.flipperRaiseL += 0.9 * help; p.flipperSwingL += 0.6 * help; p.rootX += 0.15 * help
        p.happyEyes += 0.6 * GK.win(t, 4.8, 5.7)
        s += GK.hearts(t, 4.8, 5.4, x: 0.4, n: 1)
        p.sprites = s
        return p
    }
}

/// Him: sags under the pile, stumbles, gets help.
enum B6BagsHim: PetReaction {
    static let name = "b6-bags-him", title = "Shopping: him", duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.8, 0.3)
        p.rootYaw = 0.3 * on; p.headYaw = 0.25 * on
        let n = [0.9, 1.9, 2.8].filter { t > $0 }.count
        let load = Ease.smooth(t, 0.4, 3.0) * (1 - Ease.smooth(t, 4.6, 5.4))
        p.squash = -0.1 * load; p.rootY = -0.06 * load; p.bodyLean = 0.1 * load
        p.eyeOpen = 1 + 0.1 * load - 0.2 * load * load
        p.rootRoll = 0.04 * sin(t * 3) * load
        let stum = GK.win(t, 3.3, 4.2, 0.1)
        p.rootRoll += 0.2 * sin((t - 3.3) * 9) * stum
        p.rootX = 0.1 * sin((t - 3.3) * 7) * stum
        p.beakOpen = 0.1 * stum
        p.headPitch = 0.1 * load - 0.1 * stum
        p.happyEyes = GK.win(t, 5.0, 5.8)
        var s: [ReactionSprite] = []
        let drop = 1 - Ease.smooth(t, 4.6, 5.4)
        for i in 0..<(n * 2) {   // two bags per load step
            let side = i % 2 == 0 ? 1.0 : -1.0
            let appear = GK.pop(t, [0.9, 0.9, 1.9, 1.9, 2.8, 2.8][min(i, 5)], 0.25)
            s.append(GK.sp(.shoppingBag, .root, x: side * (0.65 + 0.12 * Double(i / 2)), y: 0.9 - 0.3 * load + 0.5 * Double(i / 2) * 0.6, z: 0.9 + 0.01 * Double(i), size: 0.65 * appear, rot: side * -0.15 + 0.05 * sin(t * 4 + Double(i)), alpha: drop))
        }
        s += GK.sweat(t, 2.4, 4.0, side: -1)
        p.sprites = s
        return p
    }
}

// MARK: B7 snore war

/// Him: snores, gets a ball in the beak, wakes up cross-eyed.
enum B7SnoreHim: PetReaction {
    static let name = "b7-snore-him", title = "Snore war: him", duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.2, 0.3)
        p.rootYaw = 0.3 * on
        let sleep = GK.win(t, 0.2, 3.0, 0.3)
        let br = sin(t * 3.4)
        p.eyeOpen = 1 - 1.0 * sleep
        p.squash = (0.03 * br - 0.05) * sleep; p.headPitch = 0.25 * sleep
        p.beakOpen = (0.12 + 0.1 * max(0, br)) * sleep
        p.rootRoll = 0.03 * br * sleep
        // ball in beak at 3.0, wakes
        let wake = GK.win(t, 3.0, 5.0, 0.1)
        p.eyeOpen += 1.1 * wake; p.beakOpen = p.beakOpen * (1 - wake) + 0.15 * wake
        p.squash += 0.15 * GK.win(t, 3.0, 3.4, 0.05)
        p.rootY += 0.2 * GK.hop(t, 3.0, 0.35)
        p.gazeY = -0.4 * wake
        p.headRoll = 0.1 * sin(t * 7) * GK.win(t, 3.6, 4.6)
        var s: [ReactionSprite] = []
        for i in 0..<3 {
            let u = ((t * 0.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1))
            if sleep > 0.05 { s.append(GK.sp(.zzz, .head, x: 0.4 + 0.1 * u, y: 0.4 + 0.9 * u, z: 0.6, size: 0.2 + 0.18 * u, alpha: sleep * min(1, u * 4) * (1 - u))) }
        }
        let ball = GK.pop(t, 2.9, 0.15) * (1 - Ease.smooth(t, 4.8, 5.1))
        if ball > 0.01 { s.append(GK.sp(.ball, .head, x: 0.0, y: -0.25, z: 1.1, size: 0.4 * ball)) }
        s += GK.txt(t, 3.4, x: -0.5, y: 2.9, size: 0.45)
        p.sprites = s
        return p
    }
}

/// Her: ears covered, annoyed, stuffs the ball in his beak.
enum B7SnoreHer: PetReaction {
    static let name = "b7-snore-her", title = "Snore war: her", duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.2, 0.3)
        p.rootYaw = 0.2 * on
        let ears = GK.win(t, 0.5, 2.6, 0.2)
        p.flipperRaiseL = 0.9 * ears; p.flipperRaiseR = 0.9 * ears; p.flipperSwingL = 1.0 * ears; p.flipperSwingR = 1.0 * ears
        p.eyeOpen = 1 - 0.55 * ears
        p.headRoll = 0.06 * sin(t * 4) * ears
        p.rootRoll = 0.03 * sin(t * 3.4) * ears
        let lunge = GK.win(t, 2.6, 3.6, 0.1)
        p.rootX = 0.3 * lunge; p.bodyLean = 0.3 * lunge
        p.flipperRaiseL += 1.0 * lunge; p.flipperSwingL += 0.5 * lunge
        let sat = GK.win(t, 3.6, 5.0, 0.2)
        p.happyEyes = 0.8 * sat; p.headPitch = -0.1 * sat
        GK.attitude(&p, sat)
        var s: [ReactionSprite] = []
        s += GK.angry(t, 1.2, 2.6)
        let u = GK.prog(t, 2.6, 3.0)
        if u > 0 && u < 1 { s.append(GK.sp(.ball, .root, x: GK.lerp(0.5, 1.2, u), y: 1.9, z: 1.0, size: 0.4)) }
        p.sprites = s
        return p
    }
}

// MARK: B8 jealousy

/// Her: stomps over, shoos the cursor, pulls him close. (Shoo gesture aims at the camera / screen.)
enum B8JealousHer: PetReaction {
    static let name = "b8-jealous-her", title = "Jealous: her", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        let stomp = GK.win(t, 0.2, 1.4, 0.1)
        p.feetLiftL = 0.1 * max(0, sin(t * 9)) * stomp; p.feetLiftR = 0.1 * max(0, -sin(t * 9)) * stomp
        p.squash = 0.04 * sin(t * 9) * stomp
        p.eyeOpen = 1 - 0.35 * on
        p.headPitch = 0.1 * GK.win(t, 0.4, 2.8)   // glares down at the cursor
        p.gazeY = -0.6 * GK.win(t, 0.4, 2.8)
        p.rootYaw = 0.0
        let shoo = GK.win(t, 1.4, 2.8, 0.1)
        p.flipperRaiseR = 1.0 * shoo; p.flipperSwingR = 0.8 * shoo * (0.5 + 0.5 * sin(t * 10)) 
        p.flipperRaiseL = 0.4 * shoo
        p.bodyLean = 0.15 * shoo
        let hug = GK.win(t, 3.0, 4.7, 0.2)
        p.rootYaw += 0.5 * hug; p.headYaw += 0.35 * hug; p.rootX += 0.18 * hug; p.headRoll += -0.2 * hug
        p.flipperRaiseL += 0.6 * hug; p.flipperSwingL += 0.8 * hug
        p.happyEyes = 0.7 * hug
        p.eyeOpen = p.eyeOpen * (1 - hug) + hug
        var s: [ReactionSprite] = GK.angry(t, 0.3, 2.9)
        s += GK.hearts(t, 3.4, 4.4, x: 0.4, n: 2)
        p.sprites = s
        return p
    }
}

/// Him: watches, flustered and a bit pleased, gets pulled in.
enum B8JealousHim: PetReaction {
    static let name = "b8-jealous-him", title = "Jealous: him", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        p.rootYaw = 0.3 * on; p.headYaw = 0.3 * on
        let wat = GK.win(t, 0.3, 2.9, 0.2)
        p.eyeOpen = 1 + 0.1 * wat; p.headRoll = 0.15 * sin(t * 1.5) * wat
        p.squash = 0.05 * wat
        p.gazeX = 0.5 * wat
        let pull = GK.win(t, 3.0, 4.7, 0.2)
        p.rootX = -0.05 * pull; p.headRoll += 0.2 * pull; p.happyEyes = GK.win(t, 3.2, 4.6)
        p.squash += -0.04 * pull
        var s = GK.sweat(t, 1.0, 2.2, side: -1)
        s += GK.hearts(t, 3.6, 4.4, x: -0.2, n: 1)
        p.sprites = s
        return p
    }
}

// MARK: B9 silent treatment

/// Her: back turned, arms crossed, cracks a smile at the end.
enum B9SilentHer: PetReaction {
    static let name = "b9-silent-her", title = "Silent treatment: her", duration = 6.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 6.4, 0.3)
        let turn = GK.win(t, 0.2, 5.0, 0.3)
        p.rootYaw = -1.0 * turn; p.headYaw = -0.2 * turn
        GK.attitude(&p, turn)
        p.eyeOpen = 1 - 0.3 * turn
        // sneaky peeks at 2.0, 3.3
        let pk = GK.win(t, 1.9, 2.4, 0.08) + GK.win(t, 3.2, 3.7, 0.08)
        p.headYaw += 1.0 * min(1, pk); p.gazeX = 0.9 * min(1, pk)
        let tap = GK.win(t, 0.6, 4.6)
        p.feetRotL = 0.3 * max(0, sin(t * 6)) * tap
        // cracks a smile
        let crack = GK.win(t, 4.8, 6.4, 0.2)
        p.rootYaw += 0.9 * crack * 0.0
        p.happyEyes = 0.9 * crack; p.squash += 0.05 * GK.hop(t, 5.0, 0.3) + 0.03 * sin(t * 14) * crack
        p.rootYaw = -1.0 * turn * (1 - crack) + 0.3 * crack
        p.headYaw += 0.4 * crack
        _ = on
        var s: [ReactionSprite] = []
        s += GK.hearts(t, 5.0, 6.0, x: 0.3, n: 2)
        if turn > 0.5 && crack < 0.1 { s += GK.angry(t, 0.6, 1.4, side: -1) }
        p.sprites = s
        return p
    }
}

/// Him: tries funny things (wiggle, silly face, spin, dance).
enum B9SilentHim: PetReaction {
    static let name = "b9-silent-him", title = "Silent treatment: him", duration = 6.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 6.4, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.3 * on
        let wig = GK.win(t, 0.4, 1.6, 0.1)
        p.rootRoll += 0.15 * sin(t * 12) * wig; p.squash += 0.05 * sin(t * 12 + 1) * wig
        let face = GK.win(t, 1.7, 3.0, 0.1)
        p.headRoll += 0.4 * sin(t * 6) * face; p.beakOpen += 0.15 * face; p.eyeOpen *= 1 + 0.12 * face
        p.gazeX += 0.9 * sin(t * 8) * face
        let dance = GK.win(t, 3.1, 4.9, 0.1)
        p.rootY += 0.15 * max(0, sin(t * 8)) * dance
        GK.flippers(&p, l: 0.8 * dance, r: 0.8 * dance, swingL: 0.5 * sin(t * 8) * dance, swingR: -0.5 * sin(t * 8) * dance)
        p.rootRoll += 0.1 * sin(t * 4) * dance
        p.happyEyes += 0.6 * dance
        let sad = GK.win(t, 5.0, 5.5, 0.1)
        p.headPitch += 0.1 * sad
        p.happyEyes += GK.win(t, 5.6, 6.4)
        p.sprites = GK.sweat(t, 4.5, 5.4, side: -1)
        return p
    }
}

// MARK: B10 selfie battle

/// Her: poses for a selfie, gets photobombed, angry, then smiles together.
enum B10SelfieHer: PetReaction {
    static let name = "b10-selfie-her", title = "Selfie: her", duration = 5.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.4, 0.3)
        let pose1 = GK.win(t, 0.2, 5.2, 0.3)
        p.rootYaw = 0.15 * on; p.headRoll = -0.2 * pose1 + 0.05 * on
        p.flipperRaiseL = 1.1 * pose1; p.flipperSwingL = 0.3 * pose1
        p.happyEyes = 0.7 * GK.win(t, 0.3, 1.4)
        // photobomb flashes at 1.4 and 2.7, she gets angry
        let ang = GK.win(t, 1.5, 3.7, 0.15)
        p.eyeOpen = 1 - 0.4 * ang; p.happyEyes *= 1 - ang
        p.headRoll += 0.3 * ang; p.rootRoll = 0.05 * sin(t * 16) * ang
        p.bodyLean = 0.1 * GK.win(t, 2.9, 3.6)
        let smile = GK.win(t, 4.0, 5.4, 0.15)
        p.happyEyes += 0.9 * smile; p.rootX += 0.15 * smile; p.headYaw += 0.1 * smile; p.headRoll += 0.2 * smile
        var s: [ReactionSprite] = GK.angry(t, 1.5, 3.7)
        let fl = GK.win(t, 1.35, 1.6, 0.04) + GK.win(t, 2.65, 2.9, 0.04) + GK.win(t, 4.55, 4.85, 0.04)
        if fl > 0.01 { s.append(GK.sp(.cameraFlash, .root, x: 0.5, y: 2.0, z: 1.1, size: 1.4, alpha: min(1, fl))) }
        s += GK.hearts(t, 4.8, 5.4, x: 0.2, n: 1)
        p.sprites = s
        return p
    }
}

/// Him: photobombs with silly faces, then a proper smile.
enum B10SelfieHim: PetReaction {
    static let name = "b10-selfie-him", title = "Selfie: him", duration = 5.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.4, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.25 * on
        // sneaks in at 1.0-1.6 and 2.3-2.9
        let b1 = GK.win(t, 0.9, 1.8, 0.1), b2 = GK.win(t, 2.2, 3.1, 0.1)
        let bomb = min(1, b1 + b2)
        p.rootX = -0.2 * bomb; p.headRoll = 0.5 * bomb * sin(t * 8); p.beakOpen = 0.2 * bomb
        p.eyeOpen = 1 + 0.15 * bomb; p.gazeX = 0.9 * bomb * sin(t * 11)
        GK.flippers(&p, l: 1.2 * bomb, r: 1.2 * bomb, swingL: 0.4 * sin(t * 12) * bomb)
        p.squash = 0.08 * bomb
        let sad = GK.win(t, 3.2, 4.0, 0.1)
        p.headPitch += 0.2 * sad
        let smile = GK.win(t, 4.1, 5.4, 0.15)
        p.happyEyes = GK.win(t, 0.9, 1.8) * 0 + 1.0 * smile; p.rootX += 0.1 * smile; p.headRoll += -0.2 * smile
        var s: [ReactionSprite] = GK.sweat(t, 3.2, 4.0, side: -1)
        let fl = GK.win(t, 1.35, 1.6, 0.04) + GK.win(t, 2.65, 2.9, 0.04) + GK.win(t, 4.55, 4.85, 0.04)
        if fl > 0.01 { s.append(GK.sp(.cameraFlash, .root, x: 0.5, y: 2.0, z: 1.1, size: 1.4, alpha: min(1, fl))) }
        p.sprites = s
        return p
    }
}

// MARK: B11 snow throne

/// Her: sits on the throne, accepts the fish, regal wave.
enum B11ThroneHer: PetReaction {
    static let name = "b11-throne-her", title = "Throne: her", duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.8, 0.4)
        p.rootYaw = 0.15 * on
        let sit = GK.win(t, 0.3, 5.6, 0.4)
        p.rootY = -0.15 * sit; p.squash = -0.06 * sit; p.headPitch = -0.14 * sit
        p.eyeOpen = 1 - 0.25 * sit
        p.flipperRaiseR = 0.3 * sit; p.flipperSwingR = 0.2 * sit
        let acc = GK.win(t, 2.3, 3.5, 0.2)
        p.flipperRaiseL = 0.9 * acc; p.flipperSwingL = 0.7 * acc; p.headYaw = 0.4 * acc; p.headPitch += 0.15 * acc
        let wave = GK.win(t, 3.8, 5.4, 0.2)
        p.flipperRaiseL += 0.8 * wave; p.flipperSwingL += 0.3 * sin(t * 4) * wave
        p.happyEyes = 0.7 * GK.win(t, 3.0, 5.5)
        var s: [ReactionSprite] = []
        s.append(GK.sp(.throne, .root, x: 0.0, y: 1.5, z: -0.5, size: 3.4 * GK.pop(t, 0.1, 0.4) * (1 - Ease.smooth(t, 5.6, 5.95)), alpha: 1, back: true))
        s += GK.sparkles(t, 3.8, 5.0, 3.4)
        p.sprites = s
        return p
    }
}

/// Him: bows, brings a fish, fans her.
enum B11ThroneHim: PetReaction {
    static let name = "b11-throne-him", title = "Throne: him", duration = 6.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.8, 0.4)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        let bow = GK.win(t, 0.4, 1.3, 0.2)
        p.bodyLean = 0.4 * bow; p.headPitch = 0.2 * bow
        let off = GK.win(t, 1.6, 3.4, 0.2)
        p.flipperRaiseL = 0.8 * off; p.flipperSwingL = 0.9 * off; p.bodyLean += 0.1 * off
        let fan = GK.win(t, 3.6, 5.6, 0.2)
        p.flipperRaiseL += 0.9 * fan; p.flipperSwingL += 0.5 * sin(t * 9) * fan
        p.flipperRaiseR = 0.9 * fan; p.flipperSwingR = -0.5 * sin(t * 9) * fan
        p.rootRoll = 0.03 * sin(t * 4.5) * fan
        p.happyEyes = 0.8 * GK.win(t, 3.4, 5.8)
        var s: [ReactionSprite] = []
        s.append(GK.sp(.fish, .root, x: 0.75, y: 1.1, z: 0.9, size: 0.8 * GK.pop(t, 1.5, 0.25) * (1 - Ease.smooth(t, 3.2, 3.5))))
        if fan > 0.1 {
            var w = GK.sp(.windLines, .root, x: 0.9, y: 1.4, z: 0.9, size: 0.7, alpha: 0.7 * fan * (0.6 + 0.4 * sin(t * 9)))
            w.rotation = 0.2
            s.append(w)
        }
        p.sprites = s
        return p
    }
}

// MARK: B12 rule book

/// Her: holds up the rules, reads them out, turns the book the right way.
enum B12RulesHer: PetReaction {
    static let name = "b12-rules-her", title = "Rule book: her", duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.2, 0.3)
        p.rootYaw = 0.25 * on; p.headYaw = 0.2 * on
        let hold = GK.win(t, 0.3, 4.9, 0.25)
        p.flipperRaiseL = 1.0 * hold; p.flipperSwingL = 0.4 * hold
        p.flipperRaiseR = 0.35 * hold
        p.eyeOpen = 1 - 0.3 * hold
        p.beakOpen = 0.08 * max(0, sin(t * 9)) * GK.win(t, 0.8, 2.4)
        p.headPitch = -0.1 * hold
        let turn = GK.win(t, 2.6, 3.4, 0.1)
        p.rootRoll = 0.06 * turn; p.eyeOpen *= 1 - 0.1 * turn
        p.happyEyes = 0.7 * GK.win(t, 3.8, 5.0)
        var s: [ReactionSprite] = []
        let flip = Ease.smooth(t, 2.6, 3.3)
        // book starts upside-down for him (rotation pi), she turns it
        s.append(GK.sp(.ruleBook, .root, x: 0.75, y: 1.7 + 0.1 * sin(t * 3), z: 0.9, size: 1.2 * GK.pop(t, 0.3, 0.3) * (1 - Ease.smooth(t, 4.9, 5.2)), rot: .pi * (1 - flip) + 0.15 * flip))
        s += GK.angry(t, 2.0, 2.7)
        p.sprites = s
        return p
    }
}

/// Him: reads it upside-down, confused, then "ohh".
enum B12RulesHim: PetReaction {
    static let name = "b12-rules-him", title = "Rule book: him", duration = 5.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 5.2, 0.3)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        let read = GK.win(t, 0.5, 2.6, 0.2)
        p.headRoll = -1.1 * read + 0.2 * sin(t * 2) * read; p.eyeOpen = 1 - 0.3 * read
        p.headPitch = 0.1 * read; p.bodyLean = 0.1 * read
        let right = GK.win(t, 3.3, 4.3, 0.15)
        p.headRoll *= (1 - Ease.smooth(t, 2.6, 3.2))
        p.eyeOpen += 0.15 * right; p.squash = 0.12 * GK.hop(t, 3.3, 0.4)
        p.happyEyes = GK.win(t, 3.9, 5.1)
        p.headPitch += 0.2 * GK.win(t, 4.3, 5.0)
        var s: [ReactionSprite] = []
        let q = GK.win(t, 1.0, 2.6, 0.2)
        if q > 0.01 { s.append(GK.sp(.question, .head, x: -0.5, y: 0.6, z: 0.6, size: 0.45, rot: 0.2 * sin(t * 4), alpha: q)) }
        let ex = GK.win(t, 3.3, 4.2, 0.1)
        if ex > 0.01 { s.append(GK.sp(.exclamation, .head, x: -0.5, y: 0.6, z: 0.6, size: 0.45, alpha: ex)) }
        p.sprites = s
        return p
    }
}

// MARK: B13 pointed at the clock

/// Her: taps the foot, points at the clock, softens at the gift.
enum B13ClockHer: PetReaction {
    static let name = "b13-clock-her", title = "Clock: her", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        p.rootYaw = 0.25 * on
        let stern = GK.win(t, 0.2, 3.0, 0.2)
        p.feetRotL = 0.35 * max(0, sin(t * 7)) * stern; p.feetLiftL = 0.05 * max(0, sin(t * 7)) * stern
        p.flipperRaiseR = 1.2 * GK.win(t, 0.6, 2.4); p.flipperSwingR = 0.3 * GK.win(t, 0.6, 2.4)
        p.flipperRaiseL = 0.1 * stern
        p.headYaw = -0.2 * GK.win(t, 0.6, 1.6) + 0.35 * GK.win(t, 1.8, 3.0)
        p.eyeOpen = 1 - 0.35 * stern
        p.headPitch = -0.06 * stern
        let soft = GK.win(t, 3.1, 4.8, 0.2)
        p.eyeOpen = p.eyeOpen * (1 - soft) + 1.05 * soft
        p.happyEyes = 0.9 * soft; p.headRoll = -0.2 * soft; p.squash = 0.05 * GK.hop(t, 3.3, 0.3)
        var s: [ReactionSprite] = GK.angry(t, 0.5, 2.6)
        s.append(GK.sp(.clock, .head, x: -0.9, y: 0.9, z: 0.6, size: 0.9 * GK.pop(t, 0.4, 0.25) * (1 - Ease.smooth(t, 3.0, 3.3)), rot: 0.05 * sin(t * 6)))
        s += GK.hearts(t, 3.6, 4.4, x: 0.4, n: 2)
        p.sprites = s
        return p
    }
}

/// Him: sheepish, produces a tiny gift.
enum B13ClockHim: PetReaction {
    static let name = "b13-clock-him", title = "Clock: him", duration = 5.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.8, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.25 * on
        let shy = GK.win(t, 0.3, 2.6, 0.2)
        p.headPitch = 0.22 * shy; p.squash = -0.05 * shy; p.rootRoll = 0.03 * sin(t * 3) * shy
        GK.flippers(&p, l: 0.15 * shy, r: 0.15 * shy)
        p.eyeOpen = 1 - 0.05 * shy
        let gift = GK.win(t, 2.4, 4.6, 0.2)
        p.flipperRaiseL = 0.8 * gift; p.flipperSwingL = 0.9 * gift
        p.headPitch = p.headPitch * (1 - gift) - 0.05 * gift
        p.bodyLean += 0.12 * gift
        p.happyEyes = 0.7 * GK.win(t, 3.4, 4.8)
        p.squash += 0.06 * GK.hop(t, 3.5, 0.3)
        var s: [ReactionSprite] = GK.sweat(t, 0.8, 2.2, side: -1)
        s.append(GK.sp(.giftBox, .root, x: 0.7, y: 1.2, z: 0.9, size: 0.45 * GK.pop(t, 2.4, 0.25) * (1 - Ease.smooth(t, 4.4, 4.7))))
        s += GK.sparkles(t, 3.0, 4.4, 1.4)
        p.sprites = s
        return p
    }
}
