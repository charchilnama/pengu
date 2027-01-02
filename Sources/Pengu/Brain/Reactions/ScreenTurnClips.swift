import Foundation

// The "turn this screen" routine (CoupleDirector.turnScreen). Written for the wall / partner on the SCREEN RIGHT.

/// The visitor shoves the screen edge: three quick heaves, each bigger; the screen turns on the third (`turnAt`), then a proud hop.
/// Written on a 3.8 s timeline and played at double speed.
enum ScreenTurnPushReaction: PetReaction {
    static let name = "couple-turn-push"
    static let title = "Couple: turn the screen"
    static let duration = 1.9
    static let turnAt = 1.25
    static func pose(at time: Double) -> ReactionPose {
        let t = time * 2
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.3, 2.6, 2.9)
        // Wind up back, then slam forward and hold.
        var heave = 0.0, windUp = 0.0
        for (start, power) in [(0.35, 0.6), (1.1, 0.8), (1.9, 1.0)] {
            windUp += power * Ease.bump(t, start - 0.1, start, start + 0.05, start + 0.15)
            heave += power * Ease.bump(t, start + 0.1, start + 0.22, start + 0.52, start + 0.68)
        }
        p.rootYaw = 0.5 * on
        p.headYaw = 0.1 * on
        p.gazeX = 0.7 * on
        p.rootX = on * (0.08 + 0.22 * heave - 0.08 * windUp)
        p.bodyLean = on * (0.28 * heave - 0.1 * windUp)
        p.squash = on * (-0.08 * heave + 0.05 * windUp)
        p.flipperSwingL = on * (-0.9 - 0.5 * heave)
        p.flipperSwingR = p.flipperSwingL
        p.flipperRaiseL = 0.35 * on
        p.flipperRaiseR = 0.35 * on
        p.browL = 0.7 * on; p.browR = 0.7 * on
        p.squeeze = Ease.clamp01(heave) * on
        p.blush = 0.6 * Ease.smooth(t, 1.0, 2.4) * on
        p.feetRotL = 0.25 * heave * on * Ease.wave(t, hz: 5)
        p.feetRotR = -p.feetRotL
        // Done: happy hop and a wave.
        let done = Ease.bump(t, 2.85, 3.05, 3.5, 3.75)
        p.happyEyes = done
        p.rootY = 0.22 * Ease.bump(t, 2.9, 3.1, 3.12, 3.32)
        p.flipperRaiseL += 1.0 * done
        p.flipperRaiseR += 1.0 * done
        if heave > 0.25 {
            p.sprites = [ReactionSprite(kind: .sweatDrop, anchor: .head, x: -0.75, y: 0.25 - 0.3 * Ease.clamp01(heave), z: 0.5,
                                        size: 0.26, alpha: Ease.clamp01(heave))]
        }
        return p
    }
}

/// The one who lives on that screen watches, wobbles when it turns, then laughs.
enum ScreenTurnWatchReaction: PetReaction {
    static let name = "couple-turn-watch"
    static let title = "Couple: watch the screen turn"
    static let duration = 1.9
    static func pose(at time: Double) -> ReactionPose {
        let t = time * 2
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.4, 3.4, 3.8)
        p.rootYaw = 0.5 * on
        p.headYaw = 0.35 * on
        p.gazeX = 0.9 * on
        let wobble = Ease.bump(t, 2.45, 2.55, 2.85, 3.1)
        p.eyeOpen = 1 + 0.15 * wobble
        p.beakOpen = 0.12 * wobble
        p.rootRoll = 0.16 * wobble * Ease.wave(t, hz: 3)
        p.flipperRaiseL = 0.8 * wobble
        p.flipperRaiseR = 0.8 * wobble
        p.happyEyes = Ease.bump(t, 3.0, 3.15, 3.5, 3.75)
        p.squash = 0.04 * p.happyEyes * Ease.wave(t, hz: 5)
        return p
    }
}
