import Foundation
import simd

// C7 slip and tease, C8 slip and helped up, C9 he slips and she laughs.
enum CoupleClipsStorySlip {
    static let all: [any PetReaction.Type] =
        SK.pair(SlipHer.self) + SK.pair(SlipHim.self)
        + SK.pair(SlipHelpHer.self) + SK.pair(SlipHelpHim.self)
        + SK.pair(SlippedHim.self) + SK.pair(SlippedHer.self)
}

private enum SlipMood { case angry, helped, embarrassed }

private enum SlipK {
    static let slipAt = 1.1

    /// Whoever slips: a few steps, the peel, the fall, sits dazed, then reacts according to the mood.
    static func victim(_ t: Double, mood: SlipMood, dur: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, dur - 0.5, dur)
        p.rootYaw = 0.25 * on
        // little steps before the slip
        let walk = SK.b(t, 0.1, 0.3, slipAt - 0.2, slipAt)
        p.feetLiftL = 0.07 * walk * max(0, SK.wv(t, 2.2)); p.feetLiftR = 0.07 * walk * max(0, SK.wv(t, 2.2, .pi))
        p.rootY = 0.02 * walk * abs(SK.wv(t, 2.2))
        p.headYaw = 0.0
        let up = mood == .helped ? 3.4 : 3.0
        SK.slipFall(&p, t, slipAt, upAt: up)
        SK.dizzy(&p, t, slipAt + 0.5, up + 0.1, sway: 0.8)
        p.sprites.append(SK.sp(.bananaPeel, .root, x: 0.15 + 0.5 * SK.s(t, slipAt, slipAt + 0.3), y: 0.1 + 0.8 * SK.pulse(t, slipAt + 0.15, 0.2), z: 1.2, size: 0.55,
                               rot: 6 * SK.s(t, slipAt, slipAt + 0.6), alpha: 1 - SK.s(t, up + 0.8, up + 1.2)))
        SK.pop(&p, t, at: slipAt + 0.55, life: 0.7, x: 0.7, y: 0.5, size: 0.6)
        switch mood {
        case .angry:
            SK.angry(&p, t, up, dur - 0.1)
            SK.crossed(&p, SK.b(t, up + 0.4, up + 0.8, dur - 0.5, dur - 0.1))
            let flush = SK.b(t, up, up + 0.3, dur - 0.5, dur)
            p.headYaw += -0.35 * flush
            p.rootYaw += -0.4 * flush
        case .helped:
            // takes his flipper, is pulled up, brushes off, blushes
            let reach = SK.b(t, 2.1, 2.5, 3.8, 4.2)
            p.flipperRaiseL += 0.7 * reach; p.flipperSwingL += 0.9 * reach
            let brush = SK.b(t, 4.1, 4.3, 5.0, 5.3)
            p.flipperSwingL += 0.5 * brush * SK.wv(t, 4); p.flipperSwingR += 0.5 * brush * SK.wv(t, 4, 2)
            p.rootX += 0.1 * SK.b(t, 3.2, 3.6, 4.6, 5.0)
            p.happyEyes = max(p.happyEyes, SK.b(t, 4.3, 4.6, 5.2, 5.5))
            p.headRoll += -0.18 * SK.b(t, 4.3, 4.7, 5.1, 5.5)
            for i in 0..<3 {
                let u = (t - (4.5 + 0.3 * Double(i))) / 1.0
                guard u > 0, u < 1 else { continue }
                p.sprites.append(SK.sp(.heart, .head, x: 0.4 + 0.25 * Hash.signed(i + 80), y: 0.5 + 0.9 * u, z: 0.5, size: 0.22, rot: 0.2 * Hash.signed(i + 85), alpha: SK.s(u, 0, 0.2) * (1 - SK.s(u, 0.6, 1))))
            }
        case .embarrassed:
            // ashamed: hides the face, sweat, "..." and a sheepish shrug
            let sh = SK.b(t, up - 0.2, up + 0.3, dur - 0.5, dur - 0.1)
            p.headPitch += 0.3 * sh
            p.headRoll += 0.15 * sh
            p.flipperRaiseL += -0.9 * sh; p.flipperSwingL += 0.9 * sh
            p.eyeOpen = min(p.eyeOpen, 1 - 0.4 * sh)
            p.squash -= 0.04 * sh
            SK.puffSprite(&p, t, .sweatDrop, .head, from: up, to: dur - 0.3, x: -0.55, y: 0.35, size: 0.32)
            SK.puffSprite(&p, t, .ellipsis, .head, from: up + 0.3, to: dur - 0.4, x: 0.0, y: 0.95, size: 0.45)
        }
        return p
    }

    /// The partner who watches: gasps, then reacts according to the mood.
    static func watcher(_ t: Double, mood: SlipMood, dur: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = SK.b(t, 0.0, 0.3, dur - 0.5, dur)
        p.rootYaw = 0.35 * on
        p.headYaw = 0.3 * on
        let gasp = SK.b(t, slipAt + 0.0, slipAt + 0.2, slipAt + 0.6, slipAt + 0.9)
        p.eyeOpen = 1 + 0.15 * gasp
        p.rootY = 0.05 * SK.pulse(t, slipAt + 0.15, 0.1)
        switch mood {
        case .angry, .embarrassed:
            // laughs and points
            let pt = SK.b(t, slipAt + 0.5, slipAt + 0.8, 3.8, 4.2)
            p.flipperRaiseL += 0.8 * pt; p.flipperSwingL += 1.1 * pt
            p.rootX += 0.05 * pt * SK.wv(t, 5.5)
            SK.laugh(&p, t, slipAt + 0.7, mood == .angry ? 3.9 : 4.3)
            p.headRoll += -0.1 * pt
            p.sprites.append(SK.sp(.exclamation, .head, x: 0.55, y: 0.7, z: 0.9, size: 0.3, alpha: SK.b(t, slipAt, slipAt + 0.1, slipAt + 0.5, slipAt + 0.8)))
            if mood == .angry {
                // gulps when she gets up fuming, edges back
                let g = SK.b(t, 3.8, 4.1, dur - 0.5, dur - 0.1)
                p.eyeOpen = min(p.eyeOpen, 1 + 0.12 * g)
                p.rootX += -0.1 * g
                p.beakOpen += 0.05 * g
                SK.puffSprite(&p, t, .sweatDrop, .head, from: 3.9, to: dur - 0.2, x: -0.55, y: 0.35, size: 0.32)
            } else {
                // helps late: a small offer of the flipper
                let hp = SK.b(t, 4.4, 4.8, dur - 0.5, dur - 0.1)
                p.happyEyes = max(p.happyEyes, 0.5 * hp)
            }
        case .helped:
            let run = SK.b(t, slipAt + 0.3, slipAt + 0.7, 4.2, 4.8)
            p.rootX += 0.15 * run
            p.bodyLean += 0.12 * run
            let off = SK.b(t, 2.0, 2.4, 3.6, 4.0)
            p.flipperRaiseL += 0.7 * off; p.flipperSwingL += 0.9 * off
            let pull = SK.b(t, 3.1, 3.4, 3.7, 4.0)
            p.bodyLean -= 0.15 * pull
            p.squash += 0.04 * pull
            p.happyEyes = max(p.happyEyes, SK.b(t, 4.3, 4.6, dur - 0.5, dur - 0.1))
            p.headRoll += 0.15 * SK.b(t, 4.3, 4.7, dur - 0.5, dur - 0.1)
            p.eyeOpen += 0.1 * SK.b(t, 1.2, 1.4, 2.0, 2.4)
            SK.puffSprite(&p, t, .sweatDrop, .head, from: 1.3, to: 2.4, x: -0.5, y: 0.35, size: 0.3)
        }
        return p
    }
}

/// C7: she slips on a banana peel (stars), gets up cross.
enum SlipHer: PetReaction {
    static let name = "couple-slip-her", title = "Couple: she slips (her)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose { SlipK.victim(t, mood: .angry, dur: duration) }
}
/// C7: he laughs and points at her.
enum SlipHim: PetReaction {
    static let name = "couple-slip-him", title = "Couple: she slips (him)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose { SlipK.watcher(t, mood: .angry, dur: duration) }
}

/// C8: she slips, he helps her up, she blushes.
enum SlipHelpHer: PetReaction {
    static let name = "couple-slip-help-her", title = "Couple: slip, helped up (her)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose { SlipK.victim(t, mood: .helped, dur: duration) }
}
enum SlipHelpHim: PetReaction {
    static let name = "couple-slip-help-him", title = "Couple: slip, helped up (him)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose { SlipK.watcher(t, mood: .helped, dur: duration) }
}

/// C9: he slips, she laughs, he is embarrassed.
enum SlippedHim: PetReaction {
    static let name = "couple-slipped-him", title = "Couple: he slips (him)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose { SlipK.victim(t, mood: .embarrassed, dur: duration) }
}
enum SlippedHer: PetReaction {
    static let name = "couple-slipped-her", title = "Couple: he slips (her)"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose {
        var p = SlipK.watcher(t, mood: .embarrassed, dur: duration)
        // elegant giggle: covers her beak with a flipper
        let c = SK.b(t, 2.0, 2.4, 3.8, 4.2)
        p.flipperRaiseL += -0.5 * c; p.flipperSwingL += 0.7 * c
        return p
    }
}
