import Foundation

/// Lab-only clips for verifying ContactKit sign conventions (owned by the KITS work package). Not wired into the app:
/// tools/brainlab/react.sh adds `ContactLabClips.all` to `CoupleClips.all` for its private build until CoupleReactions.swift lists it.
enum ContactLabClips {
    static let all: [any PetReaction.Type] = [CtlSigns.self, CtlSigns2.self, CtlSigns3.self, CtlSigns4.self, CtlSigns5.self] + ContactLabAll.all
}

/// Step probe: every 0.5 s one channel is held at full value (segment 0 is neutral). Render with FPS=2 and read the frames in order.
enum CtlSigns: PetReaction {
    static let name = "ctl-signs"
    static let title = "Contact lab: sign probe"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        switch Int((t + 0.01) / 0.5) {
        case 1: p.flipperRaiseL = 1.2
        case 2: p.flipperRaiseR = 1.2
        case 3: p.flipperSwingL = 0.9
        case 4: p.flipperSwingR = 0.9
        case 5: p.rootYaw = 0.8
        case 6: p.rootX = 0.3
        case 7: p.headYaw = 0.6
        case 8: p.bodyLean = 0.35
        default: break
        }
        return p
    }
}

enum ContactLabAll { static let all: [any PetReaction.Type] = [CtlKit.self, Mirrored<CtlKit>.self] }

/// Second probe: combinations with the body turned toward the partner (yaw 0.9).
enum CtlSigns2: PetReaction {
    static let name = "ctl-signs2"
    static let title = "Contact lab: sign probe 2"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        switch Int((t + 0.01) / 0.5) {
        case 1: p.rootYaw = 0.9; p.flipperSwingR = 0.9
        case 2: p.rootYaw = 0.9; p.flipperSwingR = -0.9
        case 3: p.rootYaw = 0.9; p.flipperRaiseR = 1.0; p.flipperSwingR = 0.9
        case 4: p.rootYaw = 0.9; p.flipperRaiseL = 1.0; p.flipperSwingL = 0.9
        case 5: p.flipperRaiseL = 1.0; p.flipperSwingL = 0.9
        case 6: p.flipperRaiseL = 1.0; p.flipperSwingL = -0.9
        case 7: p.rootX = 0.9
        case 8: p.rootYaw = 0.9; p.rootX = 0.9; p.bodyLean = 0.3
        default: break
        }
        return p
    }
}

/// Third probe: yaw 0.6 (three-quarter view), flippers raised with both swing signs.
enum CtlSigns3: PetReaction {
    static let name = "ctl-signs3"
    static let title = "Contact lab: sign probe 3"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootYaw = 0.6
        switch Int((t + 0.01) / 0.5) {
        case 1: p.flipperRaiseL = 1.2
        case 2: p.flipperRaiseR = 1.2
        case 3: p.flipperRaiseL = 1.2; p.flipperSwingL = 0.9
        case 4: p.flipperRaiseL = 1.2; p.flipperSwingL = -0.9
        case 5: p.flipperRaiseR = 1.2; p.flipperSwingR = 0.9
        case 6: p.flipperRaiseR = 1.2; p.flipperSwingR = -0.9
        case 7: p.flipperSwingR = 0.9
        case 8: p.flipperSwingL = 0.9
        default: break
        }
        return p
    }
}

/// Fourth probe: near-profile (yaw 1.2) so flipper swing moves in the screen plane.
enum CtlSigns4: PetReaction {
    static let name = "ctl-signs4"
    static let title = "Contact lab: sign probe 4"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootYaw = 1.2
        switch Int((t + 0.01) / 0.5) {
        case 1: p.flipperSwingR = 1.2
        case 2: p.flipperSwingR = -1.2
        case 3: p.flipperRaiseR = 0.8; p.flipperSwingR = 1.2
        case 4: p.flipperRaiseR = 0.8; p.flipperSwingR = -1.2
        case 5: p.flipperRaiseR = 1.2
        case 6: p.flipperSwingL = 1.2
        case 7: p.flipperSwingL = -1.2
        case 8: p.flipperRaiseL = 1.2
        default: break
        }
        return p
    }
}

/// Fifth probe: yaw 0.45, reaching flipper (L = screen-right arm) with swing signs, roll signs.
enum CtlSigns5: PetReaction {
    static let name = "ctl-signs5"
    static let title = "Contact lab: sign probe 5"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootYaw = 0.45
        switch Int((t + 0.01) / 0.5) {
        case 1: p.flipperRaiseL = 1.3
        case 2: p.flipperRaiseL = 1.3; p.flipperSwingL = 0.6
        case 3: p.flipperRaiseL = 1.3; p.flipperSwingL = -0.6
        case 4: p.flipperRaiseL = 1.3; p.flipperRaiseR = 1.3
        case 5: p.rootRoll = 0.25
        case 6: p.headRoll = 0.4
        case 7: p.rootRoll = -0.25
        case 8: p.bodyLean = 0.35
        default: break
        }
        return p
    }
}

/// Every ContactKit fragment in turn (0.6 s each), both penguins play it mirrored. Preview: couple_gif.py <tag> ctl-kit --gap 90 --frames 24.
enum CtlKit: PetReaction {
    static let name = "ctl-kit"
    static let title = "Contact lab: kit tour"
    static let duration = 5.8
    static func pose(at t: Double) -> ReactionPose {
        let seg = Int(t / 0.6), u = t - Double(seg) * 0.6
        let a = BeatKit.hold(u, 0.05, 0.4, ramp: 0.15)
        var r = layer(seg, a, t)
        r.inFront = seg % 3 == 0 ? false : (seg % 3 == 1 ? true : nil)   // exercises couple_gif.py --front auto
        return r
    }
    private static func layer(_ seg: Int, _ a: Double, _ t: Double) -> ReactionPose {
        switch seg {
        case 0: return ContactKit.reachHead(partnerHeight: 0.5, a)
        case 1: return ContactKit.hugWrap(a)
        case 2: return ContactKit.holdFlippers(phase: 8 * t, a)
        case 3: return ContactKit.patHead(phase: 14 * t, a)
        case 4: return ContactKit.pokeSide(a)
        case 5: return ContactKit.slap(a)
        case 6: return ContactKit.bump(a)
        case 7: return ContactKit.leanToward(a)
        case 8: return ContactKit.turnToward(a, yaw: 1.0)
        default: return ReactionPose()
        }
    }
}
