import Foundation

/// Contact pose fragments for couple scenes (docs/COUPLE_DUDU_PLAN.md WP2). Each helper returns a `ReactionPose` meant to be
/// combined with `ReactionPose.adding(_:)`, written for a penguin whose partner stands on the screen RIGHT. The partner (or the
/// other side) plays the `Mirrored<R>` twin, which flips every left/right channel, so author only the right-hand version.
/// `a` is an amount 0...1 (0 = neutral fragment; drive it with BeatKit envelopes). Values are tuned for the real 150 px preview
/// gap and for gaps of about 40 to 120 pt; a fragment never leaves the 200 x 240 pt window at a = 1 for rootX up to 0.55.
///
/// SIGN CONVENTIONS, verified by rendering (Contact lab clips `ctl-signs` ... `ctl-signs5`, `ctl-kit`), partner on the screen RIGHT:
///  - rootX > 0      moves the body toward the partner. 0.30 model units is about 28 px (14 pt) at 2x; 1.0 is about 93 px.
///  - rootYaw > 0    turns the FACE toward the partner (screen right). 0.45 = three-quarter view, 0.8 = about 45 degrees from
///                   the camera with the far eye still visible, 1.2 = nearly profile. Use 0.5...1.2 so bodies visibly turn.
///  - headYaw > 0, gazeX > 0   look toward the partner.
///  - rootRoll < 0, headRoll < 0   tilt the top TOWARD the partner (positive tilts away; measured by silhouette centroids).
///  - bodyLean > 0   pitches forward (toward the camera, away from the plane); it is NOT a sideways lean, use rootRoll for that.
///  - flipperRaiseL  is the SCREEN-RIGHT arm (the penguin's left) = the arm on the partner side. flipperRaiseR is the far arm.
///                   Raise > 0 lifts the arm up and out. A raised flipper is short: it only reaches about the body edge, so
///                   contact needs rootX >= 0.3 as well.
///  - flipperSwing   is rotation about the body x axis, the same sign on both sides. NEGATIVE = forward (the facing direction, so
///                   toward the partner once rootYaw > 0); POSITIVE = backward. (The older comment in ReactionCore says the
///                   opposite; the render shows negative = forward.) The effect is subtle in a front view and visible from
///                   about rootYaw 0.45 up. In near profile (yaw >= 0.9) the arm nearest the camera is the penguin's right arm
///                   (R) and the partner-side arm L is hidden behind the chest, so do not turn past 0.6 when an arm must be seen.
/// Practical rule: arms toward the partner = L (raise 1.0 to 1.6, swing -0.3 to -0.9) with rootYaw 0.3 to 0.6.
enum ContactKit {
    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    /// Turn the body to face the partner (not only the head). `yaw` 0.5...1.2.
    static func turnToward(_ a: Double, yaw: Double = 0.8) -> ReactionPose {
        var p = ReactionPose()
        p.rootYaw = min(1.2, max(0.5, yaw)) * a
        p.headYaw = 0.12 * a; p.gazeX = 0.5 * a
        return p
    }

    /// Lean the whole body toward the partner without moving the feet much (soft contact: nuzzle, shy lean).
    static func leanToward(_ a: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootRoll = -0.20 * a; p.rootX = 0.14 * a
        p.headRoll = -0.14 * a; p.headYaw = 0.18 * a; p.gazeX = 0.4 * a
        p.rootYaw = 0.25 * a
        return p
    }

    /// Reach the partner-side arm toward the partner's head; `partnerHeight` 0 = same height, 1 = much taller (arm goes higher).
    static func reachHead(partnerHeight: Double = 0, _ a: Double = 1) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.34 * a; p.rootYaw = 0.5 * a; p.rootRoll = -0.08 * a
        p.flipperRaiseL = (1.0 + 0.5 * min(1, max(0, partnerHeight))) * a
        p.flipperSwingL = -0.5 * a
        p.headYaw = 0.25 * a; p.gazeX = 0.5 * a; p.gazeY = 0.2 * a
        return p
    }

    /// Both arms around the partner (a hug, seen from the side). Pair with the partner's `hugWrap` so the bodies meet.
    static func hugWrap(_ a: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.46 * a; p.rootYaw = 0.45 * a; p.rootRoll = -0.12 * a
        p.flipperRaiseL = 1.35 * a; p.flipperRaiseR = 1.0 * a
        p.flipperSwingL = -0.7 * a; p.flipperSwingR = -0.7 * a
        p.headRoll = -0.2 * a; p.headYaw = 0.2 * a; p.bodyLean = 0.1 * a
        p.squash = -0.03 * a
        return p
    }

    /// Holding flippers: partner-side arm held out low and swaying with `phase` (radians, e.g. 2 pi * hz * t), bodies close.
    static func holdFlippers(phase: Double, _ a: Double = 1) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.3 * a; p.rootYaw = 0.35 * a
        p.flipperRaiseL = (0.75 + 0.08 * sin(phase)) * a
        p.flipperSwingL = (-0.45 + 0.12 * cos(phase)) * a
        p.rootRoll = (-0.05 + 0.03 * sin(phase)) * a
        p.headYaw = 0.2 * a; p.gazeX = 0.4 * a
        return p
    }

    /// Patting the partner's head: arm up, the flipper bobs with `phase`.
    static func patHead(phase: Double, _ a: Double = 1) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.32 * a; p.rootYaw = 0.5 * a; p.rootRoll = -0.06 * a
        p.flipperRaiseL = (1.5 + 0.12 * sin(phase)) * a
        p.flipperSwingL = (-0.4 + 0.25 * sin(phase)) * a
        p.headYaw = 0.2 * a; p.gazeX = 0.4 * a
        return p
    }

    /// A quick poke in the partner's side: arm jabs forward and low.
    static func pokeSide(_ a: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.26 * a; p.rootYaw = 0.55 * a; p.rootRoll = -0.06 * a
        p.flipperRaiseL = 0.55 * a; p.flipperSwingL = -0.9 * a
        p.headYaw = 0.2 * a; p.gazeX = 0.4 * a
        return p
    }

    /// A slap / smack: big sweep with the partner-side arm and a turn into it.
    static func slap(_ a: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.32 * a; p.rootYaw = 0.65 * a; p.rootRoll = -0.14 * a
        p.flipperRaiseL = 1.6 * a; p.flipperSwingL = -0.9 * a
        p.bodyLean = 0.1 * a; p.headYaw = 0.3 * a; p.gazeX = 0.5 * a
        return p
    }

    /// A body or head bump into the partner: the whole body moves in, the head tips toward them.
    static func bump(_ a: Double) -> ReactionPose {
        var p = ReactionPose()
        p.rootX = 0.5 * a; p.rootYaw = 0.35 * a; p.rootRoll = -0.18 * a
        p.headRoll = -0.3 * a; p.headYaw = 0.25 * a; p.bodyLean = 0.08 * a
        return p
    }

    /// Human-readable summary of the verified signs (print it from a lab, keep in sync with the header above).
    static let verify = """
    ContactKit signs (partner on the screen RIGHT): rootX+ toward, rootYaw+ toward (use 0.5...1.2), headYaw+ / gazeX+ toward,
    rootRoll- / headRoll- tilt the top toward, flipperRaiseL = partner-side arm (raise+ = up/out), flipperSwing NEGATIVE = forward.
    """

    /// Sanity check of the fragments against the documented signs. Returns failure messages (empty = ok).
    static func selfCheck() -> [String] {
        var bad: [String] = []
        func need(_ ok: Bool, _ m: String) { if !ok { bad.append(m) } }
        let all: [(String, ReactionPose)] = [("reachHead", reachHead(partnerHeight: 1)), ("hugWrap", hugWrap(1)), ("holdFlippers", holdFlippers(phase: 0.7)),
            ("patHead", patHead(phase: 0.7)), ("pokeSide", pokeSide(1)), ("slap", slap(1)), ("bump", bump(1)), ("leanToward", leanToward(1)), ("turnToward", turnToward(1))]
        for (n, p) in all {
            need(p.rootX >= 0 && p.rootYaw >= 0 && p.headYaw >= 0, "\(n): moves / turns / looks toward the partner (+)")
            need(p.rootRoll <= 0 && p.headRoll <= 0, "\(n): tilts toward the partner (-)")
            need(p.flipperSwingL <= 0 && p.flipperSwingR <= 0, "\(n): swings forward (-)")
            need(p.flipperRaiseL >= 0 && p.flipperRaiseR >= 0, "\(n): raise is up/out (+)")
            need(abs(p.rootX) <= 0.55, "\(n): rootX within the window")
            let z = { () -> ReactionPose in switch n { case "reachHead": return reachHead(partnerHeight: 1, 0); case "hugWrap": return hugWrap(0); case "holdFlippers": return holdFlippers(phase: 0.7, 0)
                case "patHead": return patHead(phase: 0.7, 0); case "pokeSide": return pokeSide(0); case "slap": return slap(0); case "bump": return bump(0)
                case "leanToward": return leanToward(0); default: return turnToward(0) } }()
            need(z == ReactionPose(), "\(n): a = 0 is the neutral pose")
        }
        need(turnToward(1).rootYaw >= 0.5 && turnToward(1, yaw: 5).rootYaw <= 1.2, "turnToward yaw stays in 0.5...1.2")
        return bad
    }
}
