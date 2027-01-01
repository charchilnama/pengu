import Foundation

/// Lab-only clips that show one face channel each (react:face-angry ...). Owned by the ENGINE-FACE work package.
enum FaceLabClips {
    static let all: [any PetReaction.Type] = [FaceAngry.self, FaceSqueeze.self, FaceSadTears.self, FaceTongue.self,
                                              FaceBlush.self, FaceLineEyes.self, FaceSurprise.self]

    /// 1 while the face is held (fade in 0.3 s, hold, fade out 0.4 s) over the 2.4 s clip.
    fileprivate static func hold(_ t: Double) -> Double { Ease.bump(t, 0.2, 0.5, 1.9, 2.3) }
    /// Small head motion so the face is judged while it moves.
    fileprivate static func sway(_ p: inout ReactionPose, _ t: Double, _ k: Double, amp: Double = 0.06) {
        p.headYaw = amp * sin(t * 2.6) * k
        p.headRoll = amp * 0.7 * sin(t * 2.1 + 1) * k
    }
}

enum FaceAngry: PetReaction {
    static let name = "face-angry", title = "Face: angry", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.browL = 1 * k; p.browR = 1 * k; p.blush = 0.5 * k
        p.headPitch = 0.1 * k; p.squash = -0.03 * k
        FaceLabClips.sway(&p, t, k, amp: 0.035)
        return p
    }
}
enum FaceSqueeze: PetReaction {
    static let name = "face-squeeze", title = "Face: squeeze", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.squeeze = k; p.beakOpen = 0.35 * k; p.browLift = 0.0
        p.squash = -0.06 * k
        FaceLabClips.sway(&p, t, k)
        return p
    }
}
enum FaceSadTears: PetReaction {
    static let name = "face-sad-tears", title = "Face: sad tears", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.browL = -1 * k; p.browR = -1 * k; p.tear = k; p.lidDroop = 0.25 * k
        p.headPitch = 0.16 * k; p.eyeOpen = 1
        FaceLabClips.sway(&p, t, k, amp: 0.025)
        return p
    }
}
enum FaceTongue: PetReaction {
    static let name = "face-tongue", title = "Face: tongue", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.beakOpen = 0.9 * k; p.tongue = k; p.happyEyes = 0.0; p.lineEyes = 0.0
        p.headRoll = 0.12 * k + 0.05 * sin(t * 5) * k
        FaceLabClips.sway(&p, t, k * 0.3)
        return p
    }
}
enum FaceBlush: PetReaction {
    static let name = "face-blush", title = "Face: blush", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.blush = k; p.headPitch = 0.12 * k; p.gazeX = -0.5 * k; p.gazeY = -0.4 * k
        FaceLabClips.sway(&p, t, k, amp: 0.04)
        return p
    }
}
enum FaceLineEyes: PetReaction {
    static let name = "face-lineeyes", title = "Face: line eyes", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.lineEyes = k; p.browL = 0.35 * k; p.browR = 0.35 * k
        FaceLabClips.sway(&p, t, k, amp: 0.03)
        return p
    }
}
enum FaceSurprise: PetReaction {
    static let name = "face-surprise", title = "Face: surprise", duration = 2.4
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose(); let k = FaceLabClips.hold(t)
        p.browLift = 1 * k
        p.beakOpen = 0.45 * k; p.eyeOpen = 1 + 0.12 * k; p.squash = 0.05 * k
        FaceLabClips.sway(&p, t, k, amp: 0.02)
        return p
    }
}
