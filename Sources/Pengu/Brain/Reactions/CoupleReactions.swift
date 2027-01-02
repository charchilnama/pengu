import Foundation
import simd

// Couple clips. Written for a partner standing on the SCREEN RIGHT; the pet on the right plays the mirrored "-l" version
// (`Mirrored<R>`). Played by both pets at the same time (CoupleDirector), so the two poses fit together.

/// Mirrors a clip left / right (partner on the left instead of the right). Name = base name + "-l".
enum Mirrored<R: PetReaction>: PetReaction {
    static var name: String { R.name + "-l" }
    static var title: String { R.title + " (partner left)" }
    static var duration: Double { R.duration }
    static var staysStill: Bool { R.staysStill }
    static func pose(at t: Double) -> ReactionPose {
        var p = R.pose(at: t)
        p.headYaw = -p.headYaw; p.headRoll = -p.headRoll; p.gazeX = -p.gazeX
        p.rootX = -p.rootX; p.rootRoll = -p.rootRoll; p.rootYaw = -p.rootYaw
        swap(&p.flipperRaiseL, &p.flipperRaiseR); swap(&p.flipperSwingL, &p.flipperSwingR)
        swap(&p.feetRotL, &p.feetRotR); swap(&p.feetLiftL, &p.feetLiftR)
        swap(&p.browL, &p.browR)
        for i in p.sprites.indices {
            p.sprites[i].x = -p.sprites[i].x
            p.sprites[i].rotation = -p.sprites[i].rotation
            p.sprites[i].flipX.toggle()
        }
        return p
    }
}

enum CoupleClips {
    /// Every couple clip (both versions), looked up by `ReactionCatalog.named`. Not shown in the menu list.
    static let all: [any PetReaction.Type] = [
        CoupleMeetReaction.self, Mirrored<CoupleMeetReaction>.self,
        CoupleNuzzleReaction.self, Mirrored<CoupleNuzzleReaction>.self,
        CoupleHoldReaction.self, Mirrored<CoupleHoldReaction>.self,
        CoupleWaveReaction.self, Mirrored<CoupleWaveReaction>.self,
    ] + CoupleClipsStory.all + CoupleClipsMishaps.all + CoupleClipsGames.all + CoupleClipsBoss.all + CoupleClipsCosy.all
        + CoupleClipsDuduA.all + CoupleClipsDuduB.all + CoupleClipsDuduC.all + CoupleClipsDuduD.all + CoupleClipsDuduE.all
        + FaceLabClips.all + ContactLabClips.all
        + [ScreenTurnPushReaction.self, Mirrored<ScreenTurnPushReaction>.self,
           ScreenTurnWatchReaction.self, Mirrored<ScreenTurnWatchReaction>.self]
        + ThrowClips.all
}

private func miniHeart(_ x: Double, _ y: Double, _ size: Double, _ alpha: Double, rot: Double = 0) -> ReactionSprite {
    ReactionSprite(kind: .heart, anchor: .head, x: x, y: y, z: 0.5, size: size, rotation: rot, alpha: alpha)
}

/// They spot each other: eyes go wide, a happy hop, a wave, a little heart pops up.
enum CoupleMeetReaction: PetReaction {
    static let name = "couple-meet"
    static let title = "Couple: meet"
    static let duration = 2.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.25, 2.2, 2.6)
        p.rootYaw = 0.5 * on
        p.headYaw = 0.35 * on
        p.gazeX = 0.8 * on
        p.eyeOpen = 1 + 0.15 * Ease.bump(t, 0.0, 0.15, 0.5, 0.7)
        p.happyEyes = Ease.bump(t, 0.7, 1.0, 2.2, 2.5)
        for (i, c) in [0.55, 1.05].enumerated() {
            let h = Ease.smooth(t, c - 0.15, c) * (1 - Ease.smooth(t, c, c + 0.2))
            p.rootY += 0.09 * h
            p.squash += 0.08 * h
            _ = i
        }
        let wave = Ease.bump(t, 1.2, 1.4, 2.2, 2.4)
        p.flipperRaiseL = 1.0 * wave
        p.flipperSwingL = 0.3 * wave * Ease.wave(t, hz: 3.2)
        p.beakOpen = 0.05 * Ease.bump(t, 0.6, 0.8, 1.6, 1.9)
        let h = Ease.bump(t, 1.3, 1.7, 2.1, 2.5)
        p.sprites = h > 0.01 ? [miniHeart(0.45, 0.55 + 0.25 * Ease.smooth(t, 1.3, 2.4), 0.3 * h, h)] : []
        return p
    }
}

/// Nuzzling: both lean toward each other with a gentle head tilt and rub, hearts drift up between them.
enum CoupleNuzzleReaction: PetReaction {
    static let name = "couple-nuzzle"
    static let title = "Couple: nuzzle"
    static let duration = 3.8
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.6, 3.2, 3.8)
        let rub = Ease.wave(t, hz: 1.1)
        p.rootYaw = 0.45 * on
        p.rootX = 0.14 * on + 0.015 * on * rub
        p.bodyLean = 0.05 * on
        p.headYaw = 0.4 * on
        p.headRoll = -0.3 * on + 0.07 * on * rub
        p.headPitch = 0.05 * on
        p.happyEyes = Ease.bump(t, 0.5, 0.9, 3.1, 3.6)
        p.squash = 0.02 * on
        p.flipperRaiseL = 0.25 * on
        p.flipperRaiseR = 0.25 * on
        var s: [ReactionSprite] = []
        for i in 0..<5 {
            let start = 0.9 + Double(i) * 0.5
            let u = (t - start) / 1.3
            guard u > 0, u < 1 else { continue }
            let fade = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.6, 1))
            s.append(miniHeart(0.5 + 0.2 * Hash.signed(i * 5 + 1) + 0.1 * sin(u * 6 + Double(i)), 0.3 + 1.4 * u,
                               0.2 + 0.14 * Hash.unit(i * 5 + 2), fade, rot: 0.3 * Hash.signed(i * 5 + 3)))
        }
        p.sprites = s
        return p
    }
}

/// Holding flippers: standing side by side facing a little toward each other, the inner flippers reach out and meet;
/// a heart floats above the joined flippers (each pet draws its half of the pulse).
enum CoupleHoldReaction: PetReaction {
    static let name = "couple-hold"
    static let title = "Couple: hold flippers"
    static let duration = 4.2
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.6, 3.6, 4.2)
        let reach = Ease.bump(t, 0.4, 1.0, 3.3, 3.9)
        let sway = Ease.wave(t, hz: 0.5)
        p.rootYaw = 0.35 * on
        p.rootRoll = -0.03 * on * sway
        p.rootX = 0.06 * on
        p.headYaw = 0.3 * on
        p.headRoll = -0.1 * on + 0.04 * on * sway
        p.happyEyes = Ease.bump(t, 0.6, 1.0, 3.5, 4.0)
        p.flipperRaiseL = 0.55 * reach
        p.flipperSwingL = 0.9 * reach
        let beat = Ease.smooth(t, 1.4, 1.5) * (1 - Ease.smooth(t, 1.5, 1.8)) + Ease.smooth(t, 2.0, 2.1) * (1 - Ease.smooth(t, 2.1, 2.4))
        p.squash = 0.03 * beat
        var s: [ReactionSprite] = []
        let h = Ease.bump(t, 1.0, 1.4, 3.2, 3.9)
        if h > 0.01 {
            s.append(miniHeart(0.75, 0.8 + 0.2 * Ease.smooth(t, 1.0, 3.9), 0.4 * h * (1 + 0.15 * beat), h))
        }
        p.sprites = s
        return p
    }
}

/// Goodbye wave with a happy face and a tiny heart.
enum CoupleWaveReaction: PetReaction {
    static let name = "couple-wave"
    static let title = "Couple: goodbye"
    static let duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.3, 2.0, 2.4)
        let wave = Ease.bump(t, 0.2, 0.45, 1.9, 2.2)
        p.rootYaw = 0.3 * on
        p.headYaw = 0.25 * on
        p.gazeX = 0.6 * on
        p.happyEyes = Ease.bump(t, 0.2, 0.5, 2.0, 2.3)
        p.flipperRaiseL = 1.25 * wave
        p.flipperSwingL = 0.35 * wave * Ease.wave(t, hz: 3.0)
        p.squash = 0.03 * wave * Ease.wave(t, hz: 3.0)
        let h = Ease.bump(t, 0.9, 1.2, 1.8, 2.3)
        p.sprites = h > 0.01 ? [miniHeart(0.5, 0.5 + 0.4 * Ease.smooth(t, 0.9, 2.3), 0.26 * h, h)] : []
        return p
    }
}
