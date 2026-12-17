import Foundation

// Slapstick clips X1-X10. Partner on the screen right (+x). He always bounces back.

// MARK: X1 mallet versus shield

/// Him: shield up, takes a whack, peeks over it.
enum X1ShieldHim: PetReaction {
    static let name = "x1-shield-him", title = "Shield: him", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        let sh = GK.pop(t, 0.2, 0.3) * (1 - Ease.smooth(t, 3.9, 4.2))
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        p.eyeOpen = 1 + 0.12 * GK.win(t, 0.9, 1.6)
        // two hits at 1.3 and 3.2
        let h1 = GK.win(t, 1.3, 1.9, 0.05), h2 = GK.win(t, 3.2, 3.8, 0.05)
        p.rootX = -0.18 * (h1 + h2) + 0.03 * sin(t * 40) * (h1 + h2)
        p.squash = -0.1 * (h1 + h2)
        p.bodyLean = -0.1 * sh + 0.1 * GK.win(t, 2.0, 2.8)
        GK.flippers(&p, l: 0.9 * sh, r: 0.3 * sh, swingL: 0.6 * sh)
        p.headRoll = -0.25 * GK.win(t, 2.0, 2.9)   // peeks over the shield
        p.gazeX = 0.6 * on
        var s: [ReactionSprite] = []
        if sh > 0.01 {
            let rot = -0.1 + 0.12 * sin(t * 40) * (h1 + h2)
            s.append(GK.sp(.shield, .root, x: 0.6 - 0.15 * (h1 + h2), y: 1.3, z: 0.9, size: 1.3 * sh, rot: rot, alpha: min(1, sh * 2)))
        }
        s += GK.impact(t, 1.25, x: 0.7, y: 1.7); s += GK.impact(t, 3.15, x: 0.7, y: 1.7)
        s += GK.sweat(t, 1.6, 2.4, side: -1)
        p.sprites = s
        return p
    }
}

/// Her: builds a bigger hammer and whacks again.
enum X1ShieldHer: PetReaction {
    static let name = "x1-shield-her", title = "Mallet: her", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        let w1 = GK.strike(t, 0.1, 1.3, 2.0), w2 = GK.strike(t, 2.5, 3.2, 3.9)
        let w = w1 + w2
        let big = GK.pop(t, 2.0, 0.5)    // the bigger hammer
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        GK.flippers(&p, l: 1.2 * max(0, w), r: 1.0 * max(0, w))
        p.flipperSwingL = -0.5 * min(0, w); p.flipperSwingR = -0.5 * min(0, w)
        p.bodyLean = -0.12 * max(0, w) + 0.3 * -min(0, w)
        p.rootX = 0.12 * -min(0, w) - 0.1 * GK.win(t, 1.35, 1.8, 0.05)
        p.squash = 0.06 * max(0, w)
        p.eyeOpen = 1 - 0.3 * GK.win(t, 1.6, 2.5)
        p.headRoll = 0.1 * sin(t * 18) * GK.win(t, 1.5, 2.1)
        var s: [ReactionSprite] = []
        let hs = (1.2 + 0.7 * big)
        if t < 4.1 {
            s.append(GK.sp(.hammer, .root, x: 0.75, y: 1.45 + 0.35 * w, z: 0.8, size: hs, rot: 0.9 * w - 0.1, alpha: GK.win(t, 0.1, 4.0, 0.25)))
            let arc = GK.win(t, 1.1, 1.4, 0.06) + GK.win(t, 3.0, 3.3, 0.06)
            if arc > 0.01 { s.append(GK.sp(.swingArc, .root, x: 1.0, y: 1.6, z: 0.95, size: 1.6, rot: -0.3, alpha: arc)) }
        }
        s += GK.angry(t, 1.5, 2.8)
        s += GK.impact(t, 1.3, x: 1.2, y: 1.0, size: 0.8)
        p.sprites = s
        return p
    }
}

/// Him: pillow instead of a shield; the hammer goes "poof".
enum X1PillowHim: PetReaction {
    static let name = "x1-pillow-him", title = "Pillow: him", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.3)
        let hit = GK.win(t, 1.4, 1.8, 0.05)
        p.rootYaw = 0.4 * on; p.headYaw = 0.25 * on
        p.eyeOpen = 1 - 0.7 * GK.win(t, 0.8, 1.6, 0.1)   // eyes squeezed shut
        p.happyEyes = GK.win(t, 2.2, 3.5)
        p.squash = -0.05 * hit; p.rootX = -0.06 * hit
        GK.flippers(&p, l: 0.7 * on, r: 0.4 * on, swingL: 0.6 * on)
        p.headRoll = 0.15 * GK.win(t, 2.2, 3.4)
        var s: [ReactionSprite] = []
        s.append(GK.sp(.blanket, .root, x: 0.55, y: 1.1, z: 0.9, size: 0.9 * GK.pop(t, 0.2, 0.3) * (1 - Ease.smooth(t, 3.4, 3.7)) * (1 - 0.15 * hit), rot: 0.2))
        s += GK.impact(t, 1.4, x: 0.9, y: 1.2, size: 0.5)
        s += GK.hearts(t, 2.6, 3.4, x: 0.5, n: 2)
        p.sprites = s
        return p
    }
}

/// Her: the swing is soft, she stares, melts.
enum X1PillowHer: PetReaction {
    static let name = "x1-pillow-her", title = "Pillow: her", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.3)
        let w = GK.strike(t, 0.1, 1.4, 2.0)
        p.rootYaw = 0.4 * on; p.headYaw = 0.25 * on
        GK.flippers(&p, l: 1.2 * max(0, w), r: 1.0 * max(0, w))
        p.bodyLean = -0.1 * max(0, w) - 0.25 * min(0, w)
        p.eyeOpen = 1 + 0.1 * GK.win(t, 1.5, 2.2)
        p.headPitch = 0.1 * GK.win(t, 2.0, 2.6)
        p.happyEyes = GK.win(t, 2.9, 3.6)
        p.rootYaw += 0.1 * GK.win(t, 2.4, 3.6)
        var s: [ReactionSprite] = []
        if t < 3.2 {
            let drop = Ease.smooth(t, 2.0, 2.6)
            s.append(GK.sp(.hammer, .root, x: 0.75, y: 1.45 + 0.35 * w - 0.5 * drop, z: 0.8, size: 1.9, rot: 0.9 * w - 0.1 - 0.4 * drop, alpha: GK.win(t, 0.1, 3.1, 0.2)))
        }
        s += GK.hearts(t, 2.9, 3.6, x: 0.2, n: 2)
        p.sprites = s
        return p
    }
}

// MARK: X2 frying pan

/// Her: swings the pan, "bong".
enum X2PanHer: PetReaction {
    static let name = "x2-pan-her", title = "Frying pan: her", duration = 3.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.0, 0.25)
        let w = GK.strike(t, 0.1, 1.1, 1.7)
        p.rootYaw = 0.45 * on; p.headYaw = 0.3 * on
        GK.flippers(&p, l: 1.3 * max(0, w), r: 0.8 * max(0, w))
        p.flipperSwingL = -0.8 * min(0, w)
        p.bodyLean = -0.12 * max(0, w) - 0.35 * min(0, w)
        p.rootX = -0.15 * min(0, w)
        p.eyeOpen = 1 - 0.3 * GK.win(t, 0.5, 1.0)
        p.happyEyes = GK.win(t, 2.0, 2.9)
        p.squash = 0.04 * GK.hop(t, 2.2, 0.4)
        var s: [ReactionSprite] = []
        if t < 3.0 {
            s.append(GK.sp(.fryingPan, .root, x: 0.8, y: 1.5 + 0.4 * w, z: 0.8, size: 1.0, rot: 1.0 * w, alpha: GK.win(t, 0.1, 3.0, 0.2)))
        }
        s += GK.impact(t, 1.1, x: 1.3, y: 1.2, size: 0.8)
        s += GK.angry(t, 0.3, 1.5)
        p.sprites = s
        return p
    }
}

/// Him: sees the pan, gets bonked flat, pops back.
enum X2PanHim: PetReaction {
    static let name = "x2-pan-him", title = "Frying pan: him", duration = 3.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.0, 0.25)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        p.eyeOpen = 1 + 0.15 * GK.win(t, 0.2, 1.1, 0.1)
        p.headPitch = -0.1 * GK.win(t, 0.3, 1.0)
        p.squash = 0.12 * GK.win(t, 0.3, 1.0)
        GK.flippers(&p, l: 0.7 * GK.win(t, 0.3, 1.0), r: 0.7 * GK.win(t, 0.3, 1.0))
        GK.flatten(&p, t, hit: 1.1, hold: 1.9, pop: 2.3)
        p.rootRoll = 0.08 * sin(t * 20) * GK.win(t, 1.1, 1.9)
        p.eyeOpen *= 1 - 0.4 * GK.win(t, 1.2, 2.2)
        var s: [ReactionSprite] = []
        s += GK.impact(t, 1.1, x: 0.3, y: 2.3, size: 0.9)
        s += GK.txt(t, 1.12, x: -0.6, y: 2.6)
        s += GK.stars(t, 1.3, 2.7)
        p.sprites = s
        return p
    }
}

// MARK: X3 rolling snowball

/// Him: snowball rolls over him, covers him in snow, passes by.
enum X3SnowHim: PetReaction {
    static let name = "x3-snow-him", title = "Snowball: him", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = -0.25 * on; p.headYaw = -0.3 * on
        let look = GK.win(t, 0.3, 1.0)
        p.eyeOpen = 1 + 0.15 * look; p.squash = 0.1 * look
        GK.flippers(&p, l: 0.9 * look, r: 0.9 * look)
        p.rootRoll = 0.05 * sin(t * 24) * look
        GK.flatten(&p, t, hit: 1.2, hold: 2.5, pop: 3.0)
        let shake = GK.win(t, 3.1, 4.0, 0.1)
        p.headRoll = 0.3 * sin(t * 22) * shake
        p.rootRoll += 0.12 * sin(t * 22) * shake
        p.eyeOpen *= 1 - 0.5 * GK.win(t, 1.3, 3.0)
        var s: [ReactionSprite] = []
        // the ball rolls in from behind (-x), over him, out toward the partner
        let u = GK.prog(t, 0.2, 2.4)
        if u > 0 && u < 1 {
            let big = GK.lerp(1.2, 2.5, Ease.smooth(u, 0, 0.55))
            s.append(GK.sp(.snowball, .root, x: GK.lerp(-3.2, 3.4, u), y: 0.1 + big * 0.5, z: 1.1, size: big, rot: -u * 14))
        }
        s += GK.impact(t, 1.2, x: 0.0, y: 1.4, size: 0.8)
        for i in 0..<5 {
            let v = GK.prog(t, 3.0 + 0.08 * Double(i), 3.9)
            if v > 0 && v < 1 {
                s.append(GK.sp(.snowflake, .root, x: 0.9 * Hash.signed(i), y: 1.6 + 0.9 * v + 0.3 * Hash.unit(i + 9), z: 0.7, size: 0.28, rot: v * 4, alpha: 1 - v))
            }
        }
        s += GK.stars(t, 1.5, 2.8)
        p.sprites = s
        return p
    }
}

/// Her: points and shouts, hops over the ball when it arrives, giggles.
enum X3SnowHer: PetReaction {
    static let name = "x3-snow-her", title = "Snowball: her", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = -0.15 * on
        let point = GK.win(t, 0.2, 1.3)
        p.flipperRaiseR = 1.2 * point; p.flipperSwingR = 0.3 * point
        p.headYaw = -0.4 * point + 0.2 * on
        p.eyeOpen = 1 + 0.15 * point
        p.beakOpen = 0.1 * GK.win(t, 0.4, 1.0)
        let hp = GK.hop(t, 2.2, 0.5)
        p.rootY = 0.5 * hp; p.squash = 0.12 * hp
        GK.flippers(&p, l: 0.8 * hp, r: 0.8 * hp)
        p.happyEyes = GK.win(t, 2.9, 4.1)
        p.squash += 0.05 * sin(t * 14) * GK.win(t, 3.0, 3.9)
        var s: [ReactionSprite] = []
        let u = GK.prog(t, 1.8, 3.4)
        if u > 0 && u < 1 {
            s.append(GK.sp(.snowball, .root, x: GK.lerp(-3.0, 3.4, u), y: 1.3, z: 1.1, size: 2.5, rot: -u * 14))
        }
        s += GK.txt(t, 0.4, x: -0.8, y: 2.9, size: 0.6, rot: -0.2)
        p.sprites = s
        return p
    }
}

// MARK: X4 flower cannon

/// Him: fires a flower salvo with "pew" gestures.
enum X4CannonHim: PetReaction {
    static let name = "x4-cannon-him", title = "Flower cannon: him", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = 0.45 * on; p.headYaw = 0.3 * on
        p.headRoll = -0.15 * on
        var recoil = 0.0
        var s: [ReactionSprite] = []
        for k in 0..<4 {
            let a = 0.8 + 0.5 * Double(k)
            let r = GK.win(t, a, a + 0.25, 0.04)
            recoil += r
            let u = GK.prog(t, a, a + 0.9)
            if u > 0 && u < 1 {
                let kind: SpriteKind = k % 2 == 0 ? .flower : .springFlower
                s.append(GK.sp(kind, .root, x: GK.lerp(0.6, 3.6, u), y: 1.4 + 0.8 * sin(u * .pi) + 0.1 * Double(k), z: 0.8, size: 0.4, rot: u * 9, alpha: 1 - Ease.smooth(u, 0.85, 1)))
            }
            let pf = GK.prog(t, a, a + 0.3)
            if pf > 0 && pf < 1 { s.append(GK.sp(.puff, .root, x: 0.8, y: 1.3, z: 0.9, size: 0.45 * (0.6 + pf), alpha: 1 - pf)) }
        }
        GK.flippers(&p, l: 0.9 * on, r: 0.2 * on, swingL: 0.8 * on)
        p.rootX = -0.08 * recoil; p.squash = -0.05 * recoil
        p.happyEyes = GK.win(t, 2.8, 4.1)
        p.squash += 0.04 * GK.hop(t, 3.0, 0.35)
        p.sprites = s
        return p
    }
}

/// Her: buried in flowers, stunned, then smiles.
enum X4CannonHer: PetReaction {
    static let name = "x4-cannon-her", title = "Flower cannon: her", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = -0.1 * on
        let bury = GK.win(t, 1.3, 3.0, 0.5)
        p.eyeOpen = 1 + 0.12 * GK.win(t, 0.5, 1.2) - 0.6 * GK.win(t, 1.4, 2.0, 0.1)
        p.rootRoll = 0.05 * sin(t * 10) * bury
        p.squash = -0.05 * bury
        p.headRoll = 0.2 * GK.win(t, 2.1, 3.0)
        p.happyEyes = GK.win(t, 3.0, 4.1)
        GK.flippers(&p, l: 0.4 * GK.win(t, 3.0, 4.0), r: 0.4 * GK.win(t, 3.0, 4.0))
        var s: [ReactionSprite] = []
        for k in 0..<4 {   // incoming flowers
            let a = 0.8 + 0.5 * Double(k) + 0.9
            let u = GK.prog(t, a - 0.6, a)
            if u > 0 && u < 1 { s.append(GK.sp(k % 2 == 0 ? .flower : .springFlower, .root, x: GK.lerp(-3.0, -0.2, u), y: 1.3 + 0.2 * Double(k), z: 0.8, size: 0.4, rot: u * 9)) }
        }
        // flower pile builds over her
        let n = Int(10 * GK.prog(t, 1.2, 2.3))
        let pileOut = 1 - Ease.smooth(t, 3.2, 3.9)
        for i in 0..<n {
            let a = Hash.signed(i + 100)
            s.append(GK.sp(i % 3 == 0 ? .bouquet : .flower, .root, x: 0.55 * a, y: 0.3 + 2.2 * Hash.unit(i + 120), z: 0.9 + 0.01 * Double(i), size: 0.5, rot: 0.6 * Hash.signed(i + 140), alpha: pileOut))
        }
        s += GK.stars(t, 2.2, 3.2)
        s += GK.hearts(t, 3.2, 4.0, x: 0.3, n: 3)
        p.sprites = s
        return p
    }
}

// MARK: X5 banana-peel chain

/// Him: steps on the peel, slides into her, both slide.
enum X5SlipHim: PetReaction {
    static let name = "x5-slip-him", title = "Banana slip: him", duration = 4.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.0, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.25 * on
        let slip = GK.prog(t, 0.7, 1.1)
        let air = GK.win(t, 0.7, 1.3, 0.15)
        p.rootY = 0.5 * air; p.rootRoll = -0.7 * air + 0.0 * slip
        GK.flippers(&p, l: 1.2 * air, r: 1.2 * air, swingL: 0.5 * sin(t * 18) * air)
        p.feetRotL = -0.6 * air; p.feetRotR = 0.6 * air
        p.eyeOpen = 1 + 0.15 * GK.win(t, 0.6, 1.5)
        // slides toward her, bump at 1.7, both slide on
        let slide = Ease.smooth(t, 1.1, 1.7) * 0.5 + Ease.smooth(t, 1.9, 3.0) * 0.3 - Ease.smooth(t, 3.2, 4.0) * 0.8
        p.rootX = slide
        let lie = GK.win(t, 1.1, 3.4, 0.15)
        p.rootRoll += -1.35 * lie
        p.rootY += -0.3 * lie
        p.bodyLean = 0.2 * GK.win(t, 3.2, 3.9)
        var s: [ReactionSprite] = []
        let peel = 1 - Ease.smooth(t, 3.4, 3.9)
        s.append(GK.sp(.bananaPeel, .root, x: 0.15 + 0.5 * Ease.smooth(t, 1.1, 1.7), y: 0.15, z: 0.8, size: 0.45 * GK.pop(t, 0.1, 0.2), rot: 0.2 + 0.6 * slip, alpha: peel))
        s += GK.impact(t, 1.7, x: 0.9, y: 1.0, size: 0.7)
        s += GK.stars(t, 2.0, 3.4, y: 1.4, size: 0.55)
        p.sprites = s
        return p
    }
}

/// Her: sees it coming, gets hit, slides along with him, annoyed.
enum X5SlipHer: PetReaction {
    static let name = "x5-slip-her", title = "Banana slip: her", duration = 4.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.0, 0.3)
        p.rootYaw = -0.2 * on
        let look = GK.win(t, 0.5, 1.6)
        p.eyeOpen = 1 + 0.15 * look; p.headYaw = -0.3 * look
        GK.flippers(&p, l: 0.5 * look, r: 0.5 * look)
        let hit = GK.win(t, 1.7, 3.4, 0.12)
        p.rootRoll = 0.9 * hit; p.rootY = -0.2 * hit
        p.rootX = 0.5 * Ease.smooth(t, 1.75, 2.2) * (1 - Ease.smooth(t, 3.3, 4.0)) + 0.3 * Ease.smooth(t, 1.9, 3.0)
        p.eyeOpen *= 1 - 0.6 * GK.win(t, 1.8, 2.6)
        GK.attitude(&p, GK.win(t, 3.0, 4.0))
        var s: [ReactionSprite] = []
        s += GK.stars(t, 2.0, 3.2, y: 1.6, size: 0.55)
        s += GK.angry(t, 3.0, 4.0)
        p.sprites = s
        return p
    }
}

// MARK: X6 tug of war

/// Shared tug-of-war body for both penguins. `sign` flips the lean; `strong` is her extra stubbornness.
private func tugPose(_ t: Double, her: Bool) -> ReactionPose {
    var p = ReactionPose()
    let on = GK.win(t, 0.1, 4.0, 0.3)
    p.rootYaw = 0.5 * on; p.headYaw = 0.3 * on
    let pull = GK.win(t, 0.5, 2.6, 0.2)
    let strain = sin(t * (her ? 16 : 13)) * pull
    p.bodyLean = -0.25 * pull; p.rootX = -0.12 * pull - 0.03 * strain
    GK.flippers(&p, l: 0.8 * pull, r: 0.8 * pull, swingL: 0.6 * pull)
    p.eyeOpen = 1 - 0.5 * pull; p.beakOpen = 0.08 * pull
    p.rootRoll = 0.04 * strain
    // snap at 2.6: both tumble backwards, dizzy
    let fall = GK.win(t, 2.6, 3.7, 0.12)
    p.rootRoll += -0.9 * fall * (her ? 1 : 1)
    p.rootY += 0.3 * GK.win(t, 2.6, 2.9, 0.1) - 0.15 * fall
    p.rootX += -0.3 * fall
    p.eyeOpen *= 1 - 0.4 * fall
    GK.flippers(&p, l: 1.3 * fall, r: 1.3 * fall)
    return p
}

/// Him: tug of war.
enum X6TugHim: PetReaction {
    static let name = "x6-tug-him", title = "Tug of war: him", duration = 4.2
    static func pose(at t: Double) -> ReactionPose {
        var p = tugPose(t, her: false)
        var s: [ReactionSprite] = []
        let before = 1 - Ease.smooth(t, 2.6, 2.65)
        if before > 0.01 {
            s.append(GK.sp(.fish, .root, x: 0.7, y: 1.1, z: 0.9, size: 0.9 * GK.pop(t, 0.1, 0.25), rot: 0.05 * sin(t * 13), alpha: before))
        } else {
            let u = GK.prog(t, 2.6, 3.9)
            s.append(GK.sp(.fish, .root, x: 0.5 - 0.5 * u, y: 1.1 - 0.3 * u, z: 0.9, size: 0.55, rot: 0.6 * u, alpha: 1 - Ease.smooth(u, 0.8, 1)))
        }
        s += GK.stars(t, 3.0, 4.0, y: 1.6, size: 0.5)
        s += GK.impact(t, 2.6, x: 0.8, y: 1.1, size: 0.5)
        p.sprites = s
        return p
    }
}

/// Her: tug of war, she is fiercer.
enum X6TugHer: PetReaction {
    static let name = "x6-tug-her", title = "Tug of war: her", duration = 4.2
    static func pose(at t: Double) -> ReactionPose {
        var p = tugPose(t, her: true)
        p.headRoll += 0.08 * sin(t * 9) * GK.win(t, 0.5, 2.6)
        var s: [ReactionSprite] = []
        let before = 1 - Ease.smooth(t, 2.6, 2.65)
        if before > 0.01 {
            s.append(GK.sp(.fish, .root, x: 0.7, y: 1.1, z: 0.9, size: 0.9 * GK.pop(t, 0.1, 0.25), rot: -0.05 * sin(t * 16), alpha: before))
        } else {
            let u = GK.prog(t, 2.6, 3.9)
            s.append(GK.sp(.fishBone, .root, x: 0.5 - 0.5 * u, y: 1.1 - 0.3 * u, z: 0.9, size: 0.55, rot: -0.6 * u, alpha: 1 - Ease.smooth(u, 0.8, 1)))
        }
        s += GK.stars(t, 3.0, 4.0, y: 1.6, size: 0.5)
        s += GK.angry(t, 0.8, 2.6)
        p.sprites = s
        return p
    }
}

// MARK: X7 anvil

/// Him: an anvil drops next to him and misses.
enum X7AnvilHim: PetReaction {
    static let name = "x7-anvil-him", title = "Anvil: him", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.3)
        p.rootYaw = 0.3 * on
        let startle = GK.win(t, 1.4, 2.2, 0.08)
        p.rootX = -0.25 * startle; p.rootY = 0.3 * GK.hop(t, 1.35, 0.4)
        p.eyeOpen = 1 + 0.15 * startle; p.squash = 0.15 * startle
        GK.flippers(&p, l: 1.1 * startle, r: 1.1 * startle)
        p.headPitch = -0.2 * GK.win(t, 0.8, 1.4)
        p.gazeX = 0.5 * GK.win(t, 2.2, 3.4)
        p.headYaw = 0.5 * GK.win(t, 2.2, 3.4)
        p.headRoll = 0.15 * GK.win(t, 2.4, 3.4)
        var s: [ReactionSprite] = []
        let fall = GK.prog(t, 0.8, 1.55)
        let land = t >= 1.55
        let y = land ? 0.6 : GK.lerp(6.0, 0.6, fall * fall)
        s.append(GK.sp(.anvil, .root, x: 1.0, y: y, z: 0.8, size: 1.2, alpha: GK.win(t, 0.8, 3.7, 0.15) * (land ? 1 : Ease.smooth(fall, 0, 0.1))))
        s += GK.impact(t, 1.55, x: 1.0, y: 0.4, size: 0.9)
        let dust = GK.prog(t, 1.55, 2.4)
        if dust > 0 && dust < 1 { s.append(GK.sp(.puff, .root, x: 1.0, y: 0.5 + 0.3 * dust, z: 0.9, size: 0.7 * (0.5 + dust), alpha: 0.8 * (1 - dust))) }
        s += GK.sweat(t, 2.0, 3.0, side: -1)
        s += GK.txt(t, 1.6, x: -0.7, y: 2.7, size: 0.5, rot: -0.2)
        p.sprites = s
        return p
    }
}

/// Her: stares at the sky, then at him with a smirk.
enum X7AnvilHer: PetReaction {
    static let name = "x7-anvil-her", title = "Anvil: her", duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 3.6, 0.3)
        p.rootYaw = 0.25 * on
        let up = GK.win(t, 0.6, 2.4, 0.3)
        p.headPitch = -0.35 * up; p.gazeY = 0.8 * up
        p.eyeOpen = 1 + 0.1 * up
        p.beakOpen = 0.06 * up
        p.rootY = 0.04 * GK.hop(t, 1.6, 0.3)
        let sm = GK.win(t, 2.4, 3.6, 0.2)
        p.headYaw = 0.35 * sm; p.headPitch += 0.05 * sm; p.eyeOpen *= 1 - 0.3 * sm
        p.happyEyes = 0.5 * sm
        GK.attitude(&p, sm)
        var s: [ReactionSprite] = []
        s += GK.sweat(t, 1.7, 2.6, side: -1)
        s += GK.txt(t, 1.6, x: -0.8, y: 2.9, size: 0.45, rot: 0.2)
        p.sprites = s
        return p
    }
}

// MARK: X8 pie fight

/// Him: throws a pie, later takes a bigger one in the face.
enum X8PieHim: PetReaction {
    static let name = "x8-pie-him", title = "Pie fight: him", duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.4, 0.3)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on
        let w = GK.strike(t, 0.1, 0.8, 1.2)
        GK.flippers(&p, l: 1.1 * max(0, w), r: 0.2, swingL: -0.6 * min(0, w))
        p.bodyLean = -0.1 * max(0, w) + 0.2 * -min(0, w)
        p.happyEyes = GK.win(t, 0.9, 1.8)
        p.squash = 0.06 * GK.hop(t, 1.0, 0.4)
        // takes the big pie at 2.8
        let hit = GK.win(t, 2.8, 4.0, 0.08)
        p.rootX = -0.15 * GK.win(t, 2.8, 3.1, 0.05)
        p.eyeOpen = 1 - 0.7 * hit
        p.headRoll = 0.1 * sin(t * 6) * GK.win(t, 3.2, 4.0)
        GK.flippers(&p, l: 0.7 * GK.win(t, 3.3, 4.0), r: 0.0)
        var s: [ReactionSprite] = []
        let u = GK.prog(t, 0.8, 1.2)
        if t < 0.8 { s.append(GK.sp(.pie, .root, x: 0.7, y: 1.4 + 0.5 * w, z: 0.9, size: 0.5 * GK.pop(t, 0.05, 0.2), rot: 0.5 * w)) }
        else if u < 1 { s.append(GK.sp(.pie, .root, x: GK.lerp(0.7, 3.2, u), y: 1.4 + 0.3 * sin(u * .pi), z: 0.9, size: 0.5, rot: u * 8)) }
        let inc = GK.prog(t, 2.4, 2.8)
        if inc > 0 && inc < 1 { s.append(GK.sp(.pie, .root, x: GK.lerp(3.4, 0.2, inc), y: 2.0 - 0.1 * inc, z: 1.0, size: 1.1, rot: -inc * 8)) }
        if hit > 0.01 {
            s.append(GK.sp(.splat, .head, x: 0.0, y: 0.0, z: 1.0, size: 1.3, alpha: hit * (1 - GK.prog(t, 3.3, 4.0) * 0.3)))
            s.append(GK.sp(.pie, .head, x: 0.0, y: 0.1 - 0.4 * GK.prog(t, 3.0, 4.0), z: 1.05, size: 0.5, alpha: 1 - Ease.smooth(t, 2.8, 3.1)))
        }
        s += GK.txt(t, 2.82, x: -0.6, y: 2.9, size: 0.55, rot: -0.15)
        p.sprites = s
        return p
    }
}

/// Her: gets pied, wipes her face, grabs a bigger pie, throws it back.
enum X8PieHer: PetReaction {
    static let name = "x8-pie-her", title = "Pie fight: her", duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.4, 0.3)
        p.rootYaw = 0.35 * on; p.headYaw = 0.2 * on
        let hit = GK.win(t, 1.2, 1.9, 0.06)
        p.rootX = -0.12 * GK.win(t, 1.2, 1.45, 0.05)
        p.eyeOpen = 1 - 0.7 * hit
        let wipe = GK.win(t, 1.7, 2.3, 0.15)
        p.flipperRaiseL = 1.0 * wipe; p.flipperSwingL = 0.5 * sin(t * 16) * wipe
        p.headRoll = 0.1 * wipe
        let w = GK.strike(t, 2.0, 2.8, 3.2)
        p.flipperRaiseL += 1.2 * max(0, w); p.flipperRaiseR = 1.0 * max(0, w)
        p.flipperSwingL += -0.6 * min(0, w)
        p.bodyLean = -0.15 * max(0, w) - 0.25 * min(0, w)
        p.eyeOpen *= 1 - 0.3 * GK.win(t, 1.9, 2.7)
        p.happyEyes = GK.win(t, 3.3, 4.3)
        p.squash = 0.06 * GK.hop(t, 3.3, 0.4)
        var s: [ReactionSprite] = []
        let inc = GK.prog(t, 0.8, 1.2)
        if inc > 0 && inc < 1 { s.append(GK.sp(.pie, .root, x: GK.lerp(-3.0, 0.2, inc), y: 2.0, z: 1.0, size: 0.5, rot: inc * 8)) }
        if hit > 0.01 {
            s.append(GK.sp(.splat, .head, x: 0.0, y: 0.0, z: 1.0, size: 1.1, alpha: hit * (1 - 0.6 * GK.prog(t, 1.7, 2.3))))
        }
        if t > 2.0 && t < 2.8 {
            s.append(GK.sp(.pie, .root, x: 0.75, y: 1.5 + 0.5 * w, z: 0.9, size: 1.1 * GK.pop(t, 2.0, 0.2), rot: 0.5 * w))
        } else if t >= 2.8 {
            let u = GK.prog(t, 2.8, 3.3)
            if u < 1 { s.append(GK.sp(.pie, .root, x: GK.lerp(0.7, 3.4, u), y: 1.4 + 0.3 * sin(u * .pi), z: 0.9, size: 1.1, rot: u * 8)) }
        }
        s += GK.angry(t, 1.7, 2.8)
        p.sprites = s
        return p
    }
}

// MARK: X9 glass door

/// Door pane drawn with the glow sprite (light blue) plus sparkles. `a` fade window.
private func glassDoor(_ t: Double, _ a: Double, _ b: Double, bonk: Double?) -> [ReactionSprite] {
    let w = GK.win(t, a, b, 0.2)
    guard w > 0.01 else { return [] }
    var out: [ReactionSprite] = []
    var g = GK.sp(.glow, .root, x: 0.95, y: 1.4, z: 0.7, size: 3.0, alpha: 0.35 * w)
    g.tint = SIMD3<Double>(0.6, 0.85, 1.0)
    out.append(g)
    let gl = 0.5 + 0.5 * sin(t * 3)
    out.append(GK.sp(.sparkle, .root, x: 1.0, y: 2.3, z: 0.75, size: 0.35, alpha: 0.8 * w * gl))
    out.append(GK.sp(.sparkle, .root, x: 0.9, y: 0.7, z: 0.75, size: 0.25, alpha: 0.8 * w * (1 - gl)))
    if let bonk { out += GK.impact(t, bonk, x: 0.8, y: 1.9, size: 0.7) }
    return out
}

/// Him: walks into the door, sticks to it, slides down.
enum X9DoorHim: PetReaction {
    static let name = "x9-door-him", title = "Glass door: him", duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.4, 0.3)
        p.rootYaw = 0.25 * on
        // waddle forward, bonk at 1.2
        let walk = Ease.smooth(t, 0.2, 1.2) * 0.35
        let back = Ease.smooth(t, 1.3, 1.6)
        p.rootX = walk - 0.45 * back * (1 - Ease.smooth(t, 3.5, 4.3))
        p.squash = 0.04 * sin(t * 12) * GK.win(t, 0.2, 1.2)
        p.rootRoll = 0.04 * sin(t * 12) * GK.win(t, 0.2, 1.2)
        let stuck = GK.win(t, 1.2, 2.0, 0.05)
        p.rootWidth = 1 + 0.25 * stuck; p.squash -= 0.1 * stuck
        p.headPitch = -0.2 * GK.win(t, 1.3, 2.4)
        let dizzy = GK.win(t, 1.5, 3.2)
        p.eyeOpen = 1 - 0.5 * dizzy
        p.rootRoll += 0.25 * GK.win(t, 2.0, 3.0) * sin(t * 4)
        GK.flippers(&p, l: 0.4 * stuck, r: 0.4 * stuck)
        p.rootY = -0.15 * GK.win(t, 2.0, 3.2)
        p.headYaw = 0.5 * GK.win(t, 3.2, 4.2)   // looks at her
        p.gazeX = 0.8 * GK.win(t, 3.2, 4.2)
        var s = glassDoor(t, 0.3, 3.4, bonk: 1.2)
        s += GK.stars(t, 1.6, 3.0)
        s += GK.sweat(t, 3.4, 4.3, side: -1)
        p.sprites = s
        return p
    }
}

/// Her: smirks, then tries the door herself.
enum X9DoorHer: PetReaction {
    static let name = "x9-door-her", title = "Glass door: her", duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.4, 0.3)
        p.rootYaw = 0.3 * on; p.headYaw = 0.2 * on
        let sm = GK.win(t, 0.9, 2.2, 0.2)
        p.happyEyes = 0.7 * sm; p.rootRoll = 0.04 * sin(t * 18) * GK.win(t, 1.3, 2.0)
        p.squash = 0.04 * sin(t * 18) * GK.win(t, 1.3, 2.0)
        p.headRoll = -0.15 * sm
        GK.attitude(&p, GK.win(t, 0.6, 2.4))
        // her turn: walks up (2.4-3.2), bonk at 3.3
        let walk = Ease.smooth(t, 2.4, 3.3) * 0.35
        let back = Ease.smooth(t, 3.4, 3.7)
        p.rootX = walk - 0.4 * back * (1 - Ease.smooth(t, 4.0, 4.5))
        let stuck = GK.win(t, 3.3, 4.0, 0.05)
        p.rootWidth = 1 + 0.25 * stuck; p.squash -= 0.1 * stuck
        p.eyeOpen = 1 - 0.5 * GK.win(t, 3.4, 4.3)
        p.headPitch = -0.2 * GK.win(t, 3.4, 4.3)
        var s = glassDoor(t, 2.2, 4.5, bonk: 3.3)
        s += GK.stars(t, 3.6, 4.5, y: 2.6, size: 0.5)
        p.sprites = s
        return p
    }
}

// MARK: X10 lightning

/// Him: struck by lightning, frizzy and charred, shakes it off.
enum X10BoltHim: PetReaction {
    static let name = "x10-bolt-him", title = "Lightning: him", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = 0.3 * on
        p.headPitch = -0.15 * GK.win(t, 0.4, 1.0)    // glances up at the dark sky
        let zap = GK.win(t, 1.1, 2.0, 0.04)
        p.squash = 0.12 * sin(t * 55) * zap
        p.rootWidth = 1 + 0.12 * zap + 0.04 * sin(t * 60) * zap
        GK.flippers(&p, l: 1.4 * zap, r: 1.4 * zap, swingL: 0.3 * sin(t * 40) * zap, swingR: 0.3 * sin(t * 44) * zap)
        p.eyeOpen = 1 + 0.15 * zap
        p.beakOpen = 0.18 * zap
        p.rootY = 0.12 * zap
        p.feetRotL = 0.5 * zap; p.feetRotR = -0.5 * zap
        let cough = GK.win(t, 2.1, 3.0, 0.1)
        p.rootRoll += 0.1 * sin(t * 25) * GK.win(t, 3.0, 4.0)
        p.headRoll = 0.35 * sin(t * 22) * GK.win(t, 3.0, 4.0) + 0.1 * cough
        p.rootWidth += 0.05 * GK.win(t, 2.0, 3.0)
        p.eyeOpen *= 1 - 0.4 * GK.win(t, 2.1, 3.0)
        p.squash += -0.04 * GK.win(t, 2.0, 3.0)
        var s: [ReactionSprite] = []
        let flash = GK.win(t, 1.0, 1.35, 0.04)
        if flash > 0.01 {
            s.append(GK.sp(.lightningBolt, .root, x: 0.0, y: 3.4, z: 0.8, size: 4.2, alpha: flash))
            var g = GK.sp(.glow, .root, x: 0, y: 1.4, z: 1.0, size: 4.0, alpha: 0.8 * flash); g.tint = SIMD3<Double>(1, 1, 0.8)
            s.append(g)
        }
        let sm = GK.win(t, 1.6, 3.4, 0.3)
        if sm > 0.01 {
            for i in 0..<3 {
                let v = (t * 0.6 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                var puff = GK.sp(.puff, .head, x: 0.2 * Hash.signed(i + 50), y: 0.5 + 0.9 * v, z: 0.6, size: 0.35 + 0.3 * v, alpha: 0.7 * sm * (1 - v))
                puff.tint = SIMD3<Double>(0.25, 0.25, 0.28)
                s.append(puff)
            }
        }
        for i in 0..<4 {
            let v = GK.prog(t, 3.0 + 0.05 * Double(i), 3.9)
            if v > 0 && v < 1 { s.append(GK.sp(.puff, .root, x: 0.9 * Hash.signed(i + 60), y: 1.5 + 0.5 * Hash.signed(i + 70), z: 0.9, size: 0.3, alpha: 0.6 * (1 - v))) }
        }
        s += GK.stars(t, 2.0, 3.0)
        p.sprites = s
        return p
    }
}

/// Her: jumps back, hand over beak, then giggles.
enum X10BoltHer: PetReaction {
    static let name = "x10-bolt-her", title = "Lightning: her", duration = 4.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = GK.win(t, 0.1, 4.2, 0.3)
        p.rootYaw = 0.3 * on; p.headYaw = 0.25 * on
        let jump = GK.hop(t, 1.1, 0.5)
        p.rootY = 0.45 * jump; p.squash = 0.15 * jump
        p.rootX = -0.2 * Ease.smooth(t, 1.1, 1.5) * (1 - Ease.smooth(t, 3.4, 4.0))
        p.eyeOpen = 1 + 0.15 * GK.win(t, 1.0, 1.9)
        GK.flippers(&p, l: 1.1 * GK.win(t, 1.1, 1.8), r: 1.1 * GK.win(t, 1.1, 1.8))
        let cover = GK.win(t, 1.9, 3.3, 0.2)
        p.flipperRaiseL = 0.8 * cover + p.flipperRaiseL * (1 - cover); p.flipperSwingL += 0.8 * cover
        p.happyEyes = 0.8 * GK.win(t, 2.2, 4.1)
        p.squash += 0.06 * sin(t * 16) * GK.win(t, 2.3, 3.5)
        p.headRoll = 0.1 * GK.win(t, 2.4, 3.8)
        var s: [ReactionSprite] = []
        let flash = GK.win(t, 1.0, 1.35, 0.04)
        if flash > 0.01 { var g = GK.sp(.glow, .root, x: 1.2, y: 1.4, z: 1.0, size: 3.5, alpha: 0.5 * flash); g.tint = SIMD3<Double>(1, 1, 0.8); s.append(g) }
        s += GK.txt(t, 1.2, x: -0.7, y: 2.9, size: 0.55, rot: -0.2)
        p.sprites = s
        return p
    }
}
