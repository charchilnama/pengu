import Foundation
import simd

/// Batch E scenes from the references: dudu-hammer-bonk, dudu-boxing-spar (plan D17, D18).
/// Written for the partner on the screen RIGHT (the `-her` clip is mirrored for the right-hand pet, like every other duo).
/// Reference timing: hit-bubu.gif (12 frames at 70 ms: raise, swing, hit, flat victim with > < eyes) and
/// bubu-dudu-punching-gloves (guard with angry brows, a squint, tongue-out jabs).
enum CoupleClipsDuduE {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DEHammerBonk.self) + CosyKit.duo(DEBoxingSpar.self)
}

/// Shared helpers for batch E.
enum DE {
    static let r = BeatKit.ramp
    /// 1 between a and b, eased by `rp` at both ends.
    static func hold(_ t: Double, _ a: Double, _ b: Double, _ rp: Double = 0.1) -> Double { BeatKit.hold(t, a, b, ramp: rp) }
    static func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    static func spr(_ k: SpriteKind, x: Double, y: Double, z: Double = 1.0, size: Double, rot: Double = 0, alpha: Double = 1,
                    anchor: SpriteAnchor = .root, flip: Bool = false, front: Bool = true,
                    tint: SIMD3<Double> = SIMD3(1, 1, 1)) -> ReactionSprite {
        ReactionSprite(kind: k, anchor: anchor, x: x, y: y, z: z, size: size, rotation: rot, alpha: alpha, tint: tint, flipX: flip, front: front)
    }

    /// Small pop-and-fade sprite (impact stars): grows with overshoot at `at`, fades over `life`.
    static func flash(_ s: inout [ReactionSprite], _ k: SpriteKind, u: Double, at: Double, life: Double = 0.4, x: Double, y: Double,
                      size: Double, rot: Double = 0, anchor: SpriteAnchor = .root, z: Double = 1.1) {
        let f = (u - at) / life
        guard f >= 0, f < 1 else { return }
        let sc = BeatKit.overshoot(u, at, at + 0.08, c: 2.2)
        s.append(spr(k, x: x, y: y, z: z, size: size * sc * (1 - 0.25 * f), rot: rot, alpha: 1 - BeatKit.ramp(f, 0.55, 1), anchor: anchor))
    }
}

// MARK: - D17 hammer bonk

/// She pulls out the mallet, winds up, and bonks him on the head twice (hit-bubu.gif). He flattens with > < eyes and a lump,
/// she keeps the grr face; afterwards he pops back up in tears, rubbing the bump, and she hides the hammer, guilty.
/// Gap 100 pt (about 2.15 model units between the two roots).
enum DEHammerBonk: CosyDuo {
    static let base = "dudu-hammer-bonk"
    static let title = "Dudu: hammer bonk"
    static let hits: [(at: Double, stop: Double)] = [(0.95, 0.09), (1.52, 0.07)]
    static let content = 2.44
    static let duration = content + BeatKit.totalStop(hits)

    static let gap = 2.15

    /// Hammer keyframes (content time): hand position in HER root frame (the sprite follows her rootX), hammer angle.
    /// rot 0 = head up; positive = head tilts back behind her; -2.65 = head down on his skull (forward, over the top).
    static let keys: [(t: Double, x: Double, y: Double, rot: Double)] = [
        (0.10, 0.70, 2.00, 0.30), (0.45, 0.75, 2.45, 0.50), (0.75, 0.55, 2.80, 0.95), (0.87, 0.55, 2.85, 1.05),
        (0.95, 1.20, 3.30, -2.65), (1.10, 1.20, 2.70, -2.65), (1.28, 1.20, 2.70, -2.65), (1.40, 0.65, 2.85, 0.70),
        (1.45, 0.55, 2.95, 0.95), (1.52, 1.20, 3.30, -2.65), (1.62, 1.20, 2.55, -2.65), (1.78, 1.20, 2.55, -2.65),
        (2.10, 0.20, 1.10, 0.50),
    ]
    static func hammer(_ u: Double) -> (x: Double, y: Double, rot: Double) {
        guard u > keys[0].t else { return (keys[0].x, keys[0].y, keys[0].rot) }
        for i in 1..<keys.count where u <= keys[i].t {
            let a = keys[i - 1], b = keys[i]
            let k = BeatKit.ramp(u, a.t, b.t)
            return (DE.lerp(a.x, b.x, k), DE.lerp(a.y, b.y, k), DE.lerp(a.rot, b.rot, k))
        }
        let l = keys[keys.count - 1]; return (l.x, l.y, l.rot)
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let ending = 1 - DE.r(u, 2.3, content)            // everything fades to neutral at the very end
        if him { himPose(&p, &s, u, ending) } else { herPose(&p, &s, u, ending) }
        p.sprites = s
        return p
    }

    /// Her root offset toward him (model units): a small step in, a lunge on each strike.
    static func herRootX(_ u: Double) -> Double {
        0.18 * DE.hold(u, 0.3, 1.95, 0.3) + 0.22 * (DE.r(u, 0.8, 0.95) * (1 - DE.r(u, 1.7, 1.95)))
    }
    /// His root offset (steps back when he notices).
    static func himRootX(_ u: Double) -> Double { -0.12 * DE.hold(u, 0.7, 0.95, 0.15) }

    // ---- she swings
    static func herPose(_ p: inout ReactionPose, _ s: inout [ReactionSprite], _ u: Double, _ ending: Double) {
        let turn = DE.hold(u, 0.0, 1.95, 0.35)
        p.rootYaw += 0.9 * turn
        p.headYaw += 0.25 * turn; p.gazeX += 0.55 * turn
        p.inFront = false
        // arm: raised while the hammer is up, drops with the strike
        let pull = DE.r(u, 0.45, 0.8) * (1 - DE.r(u, 0.88, 0.95))
        let strike = DE.r(u, 0.88, 0.95) * (1 - DE.r(u, 1.05, 1.25)) + DE.r(u, 1.44, 1.52) * (1 - DE.r(u, 1.75, 2.0))
        let up = DE.r(u, 0.12, 0.45) * (1 - DE.r(u, 1.8, 2.1))
        p.flipperRaiseL += 1.5 * up + 0.3 * pull
        p.flipperSwingL += -0.5 * up - 0.5 * strike
        p.flipperRaiseR += 0.5 * up
        p.rootX += herRootX(u)
        p.rootRoll += 0.1 * pull - 0.12 * strike
        p.bodyLean += -0.12 * pull + 0.22 * strike
        p.squash += -0.1 * pull + 0.06 * strike
        // anticipation crouch on the second wind-up
        let pull2 = DE.r(u, 1.28, 1.44) * (1 - DE.r(u, 1.47, 1.52))
        p.bodyLean += -0.1 * pull2; p.squash += -0.06 * pull2
        // follow-through wobble on every hit
        for c in [0.95, 1.52] { p.rootRoll += 0.04 * BeatKit.wobble(u, at: c, hz: 4, damp: 9); p.squash += 0.04 * BeatKit.settle(u, at: c, hz: 4, damp: 9) }
        // face: angry the whole time, tongue out with the effort, then guilty
        let grr = DE.hold(u, 0.1, 1.9, 0.15)
        p.browL += 1.0 * grr; p.browR += 1.0 * grr
        p.blush += 0.4 * grr
        p.tongue += 0.7 * (DE.hold(u, 0.94, 1.1, 0.04) + DE.hold(u, 1.5, 1.68, 0.04))
        p.beakOpen += 0.35 * (DE.hold(u, 0.94, 1.1, 0.04) + DE.hold(u, 1.5, 1.68, 0.04))
        let guilty = DE.hold(u, 1.9, content, 0.25)
        p.browL += -1.6 * guilty; p.browR += -1.6 * guilty     // cancels the angry brows, then sad
        p.headPitch += 0.18 * guilty; p.headYaw += -0.12 * guilty
        p.blush += 0.5 * guilty
        p.rootYaw += -0.35 * guilty
        p.feetRotL += 0.25 * guilty * sin(u * 9)
        p.eyeOpen -= 0.08 * guilty
    }

    static func spr(_ k: SpriteKind, x: Double, y: Double, z: Double, size: Double, rot: Double, alpha: Double, front: Bool = true) -> ReactionSprite {
        DE.spr(k, x: x, y: y, z: z, size: size, rot: rot, alpha: alpha, front: front)
    }

    // ---- he takes it
    static func himPose(_ p: inout ReactionPose, _ s: inout [ReactionSprite], _ u: Double, _ ending: Double) {
        p.inFront = true     // his window is on top: the hammer sprite is drawn by HIM (it must reach his head inside his own window)
        // watches her with a puzzled face, then braces
        let watch = DE.hold(u, 0.0, 1.9, 0.3)
        p.rootYaw += 0.45 * watch; p.headYaw += 0.2 * watch; p.gazeX += 0.5 * watch
        let notice = DE.hold(u, 0.45, 0.93, 0.12)
        p.eyeOpen += 0.15 * notice; p.browLift += 0.7 * notice
        p.headPitch += -0.1 * notice
        p.rootX += himRootX(u)
        p.flipperRaiseL += 0.25 * notice
        // hit 1 and hit 2: pre-compress at the blow, the full flatten arrives a reaction delay later
        let d = BeatKit.reactionDelay
        func squash(_ at: Double, _ depth: Double) -> Double {
            DE.r(u, at, at + 0.04) * 0.4 * depth + DE.r(u, at + d * 0.5, at + d + 0.05) * 0.6 * depth
        }
        let flat1 = squash(0.95, 1.0) * (1 - DE.r(u, 1.08, 1.4) * 0.45)
        let flat = u < 1.45 ? flat1 : DE.lerp(flat1, squash(1.52, 1.0), 1) // second blow pushes him fully flat
        let flatAll = max(flat, 0)
        let recover = DE.r(u, 1.95, 2.2)
        let amt = flatAll * (1 - recover)
        p.squash += -0.34 * amt
        p.rootWidth *= 1 + 0.16 * amt
        p.rootY += -0.16 * amt
        p.rootYaw += -0.5 * amt; p.headYaw += -0.2 * amt; p.gazeX += -0.5 * amt   // face the camera so the > < eyes read
        p.headPitch += 0.05 * amt
        for c in [0.95, 1.52] { p.rootRoll += 0.05 * BeatKit.wobble(u, at: c + d, hz: 4, damp: 8) }
        // pop back up with a springy overshoot
        let pop = BeatKit.overshoot(u, 1.95, 2.18, c: 3) - 1
        p.squash += 0.12 * (DE.r(u, 1.95, 2.12) * (1 - DE.r(u, 2.12, 2.3)))
        _ = pop
        // face
        let sq = DE.hold(u, 0.95 + d, 1.95, 0.05) * (1 - 0.0)
        p.squeeze = max(p.squeeze, sq)
        p.beakOpen += 0.25 * sq
        let cry = DE.hold(u, 2.0, content, 0.15)
        p.tear = max(p.tear, 1.0 * cry)
        p.browL += -1.0 * cry; p.browR += -1.0 * cry
        p.headPitch += 0.12 * cry
        p.lidDroop = max(p.lidDroop, 0.25 * cry)
        // rubbing the bump with the far flipper
        let rub = DE.hold(u, 2.05, content - 0.1, 0.12)
        p.flipperRaiseR += 1.75 * rub
        p.flipperSwingR += -0.2 * rub + 0.25 * rub * sin(u * 16)
        p.rootRoll += 0.04 * cry * sin(u * 6)
        // the hammer she swings, drawn by him in HIS window and mirrored (hand path is in her root frame, see `keys`)
        let appear = BeatKit.overshoot(u, 0.08, 0.3, c: 2.0)
        let hide = DE.r(u, 1.8, 2.15)
        if appear > 0.01, hide < 0.999 {
            let h = hammer(u)
            let size = 1.2 * appear
            let rot = -h.rot
            let d = (-sin(rot), cos(rot))
            let hx = gap - herRootX(u) - h.x - himRootX(u)
            s.append(DE.spr(.hammer, x: hx + 0.2 * size * d.0, y: h.y + 0.2 * size * d.1, z: 1.1, size: size, rot: rot,
                            alpha: 1 - DE.r(hide, 0.7, 1), front: true))
        }
        // sprites: a lump on the skull (he is always in front of it), crack stars at each blow, dust at the floor
        let lump = DE.r(u, 0.95 + d, 1.1) * ending
        if lump > 0.01 {
            s.append(DE.spr(.bumpLump, x: 0.15, y: 0.95 - 0.5 * amt, z: 0.6, size: 0.7 * lump, rot: 0.0, alpha: lump, anchor: .head))
        }
        for c in [0.95, 1.52] {
            DE.flash(&s, .hitStar, u: u, at: c, life: 0.35, x: 0.0, y: 0.95 - 0.35 * amt, size: 1.0, anchor: .head, z: 0.9)
            DE.flash(&s, .dustPuff, u: u, at: c + 0.04, life: 0.5, x: -0.8, y: 0.3, size: 0.55)
            DE.flash(&s, .dustPuff, u: u, at: c + 0.04, life: 0.5, x: 0.8, y: 0.3, size: 0.55, rot: 0)
        }
        // crack marks left on the head after the second blow
        let crack = DE.r(u, 1.6, 1.7) * ending
        if crack > 0.01 {
            s.append(DE.spr(.hitStar, x: -0.45, y: 0.65, z: 0.7, size: 0.22 * crack, rot: 0.3, alpha: 0.9 * crack, anchor: .head))
            s.append(DE.spr(.hitStar, x: 0.5, y: 0.7, z: 0.7, size: 0.18 * crack, rot: -0.4, alpha: 0.9 * crack, anchor: .head))
        }
    }
}

// MARK: - D18 boxing spar

/// Gloves on, hands up, bouncing footwork. He jabs (she snaps back), she counters (he snaps back), he lands a double jab,
/// she wobbles with dizzy stars, then both step back and tap gloves. Every glove is placed at its flipper TIP (`tip`), computed
/// from the flipperRaise values set below (tip table measured by rendering at rootYaw 0..0.3). Gap 150 px (the real side gap).
enum DEBoxingSpar: CosyDuo {
    static let base = "dudu-boxing-spar"
    static let title = "Dudu: boxing spar"
    /// (time, he punches, power)
    static let punches: [(at: Double, him: Bool, pw: Double)] = [(0.65, true, 1.0), (1.12, false, 1.0), (1.55, true, 1.0), (1.80, true, 1.3)]
    static let hits = punches.map { (at: $0.at, stop: $0.pw > 1.2 ? 0.09 : 0.06) }
    static let content = 2.62
    static let duration = content + BeatKit.totalStop(hits)

    /// Flipper tip position (root frame, near side, x toward the partner) for a raise value; swing barely moves it in front view.
    static func tip(_ raise: Double) -> (x: Double, y: Double) {
        let t: [(r: Double, x: Double, y: Double)] = [(0, 1.15, 0.85), (0.5, 1.22, 1.13), (0.9, 1.2, 1.38), (1.3, 1.15, 1.55), (1.7, 1.0, 1.65)]
        let r = min(1.7, max(0, raise))
        for i in 1..<t.count where r <= t[i].r {
            let k = (r - t[i - 1].r) / (t[i].r - t[i - 1].r)
            return (DE.lerp(t[i - 1].x, t[i].x, k), DE.lerp(t[i - 1].y, t[i].y, k))
        }
        return (t[4].x, t[4].y)
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        fighter(&p, &s, him: him, u: u)
        p.sprites = s
        return p
    }

    static func fighter(_ p: inout ReactionPose, _ s: inout [ReactionSprite], him: Bool, u: Double) {
        let live = DE.hold(u, 0.0, 2.5, 0.2)
        let tap = BeatKit.hold(u, 2.22, 2.5, ramp: 0.1)
        // stance: three-quarter toward the partner, angry brows, hands up
        p.rootYaw += 0.32 * live
        p.headYaw += 0.15 * live; p.gazeX += 0.45 * live
        let grr = DE.hold(u, 0.1, 2.2, 0.12)
        p.browL += grr; p.browR += grr
        p.blush += 0.4 * grr
        p.eyeOpen -= 0.5 * DE.hold(u, 0.3, 0.42, 0.04)           // the squint of the reference
        // bouncing footwork: hop every 0.36 s, alternate lean and feet, out of phase between the two
        let ph = 2 * .pi * u / 0.36 + (him ? 0 : .pi)
        let bob = live * (1 - 0.8 * tap)
        p.rootY += 0.08 * bob * max(0, sin(ph)); p.squash += -0.05 * bob * max(0, -sin(ph)) + 0.04 * bob * max(0, sin(ph))
        p.rootRoll += 0.07 * bob * sin(ph / 2); p.rootX += 0.05 * bob * sin(ph / 2)
        p.feetLiftL += 0.06 * bob * max(0, sin(ph)); p.feetLiftR += 0.06 * bob * max(0, -sin(ph))
        p.headRoll += 0.06 * bob * sin(ph / 2 + 0.5)
        var raiseL = 1.5 * live, raiseR = 1.5 * live, swingL = -0.2 * live, swingR = -0.2 * live
        var nearRot = 0.0, farRot = 0.0, nearNudge = 0.0
        for e in punches {
            if e.him == him {
                // my punch: wind-up (arm back, lean back), snap (arm out horizontal, body twists in, lunge), retract
                let a = BeatKit.anticipate(u, at: e.at, pull: 0.14, snap: 0.06)
                let ext = (u <= e.at ? a : 1.0) * (1 - DE.r(u, e.at + 0.04, e.at + 0.24))
                let reach = max(0, ext) * e.pw, wind = max(0, -ext)
                raiseL += -0.6 * reach + 0.2 * wind; swingL += -0.5 * reach + 0.4 * wind
                raiseR += 0.1 * reach - 0.1 * wind
                p.rootX += 0.26 * reach - 0.1 * wind
                p.rootYaw += 0.22 * reach - 0.2 * wind
                p.rootRoll += -0.09 * reach + 0.07 * wind
                p.bodyLean += 0.08 * reach - 0.1 * wind
                p.squash += 0.07 * reach - 0.08 * wind
                p.headYaw += 0.12 * reach
                p.tongue += 0.7 * DE.hold(u, e.at - 0.03, e.at + 0.22, 0.03)
                p.beakOpen += 0.3 * DE.hold(u, e.at - 0.03, e.at + 0.22, 0.03)
                nearRot += -1.3 * reach + 0.3 * wind; nearNudge += 0.0 * reach
                // contact star at the glove, speed lines along the arm
                DE.flash(&s, .hitStar, u: u, at: e.at, life: 0.32, x: 1.55, y: 1.5, size: 0.6 * e.pw, z: 1.3)
                DE.flash(&s, .speedLines, u: u, at: e.at - 0.1, life: 0.2, x: 0.95, y: 1.7, size: 0.55)
                if e.pw > 1.2 { DE.flash(&s, .dustPuff, u: u, at: e.at - 0.02, life: 0.45, x: -0.6, y: 0.3, size: 0.5) }
            } else {
                // the blow lands: after a reaction delay the head snaps away, body rocks back, arms fly up, > < and tongue
                let at = e.at + BeatKit.reactionDelay
                let hit = DE.r(u, at, at + 0.07) * (1 - DE.r(u, at + 0.1, at + 0.5)) * e.pw
                let w = BeatKit.wobble(u, at: at, hz: 4.5, damp: 7) * e.pw
                p.headYaw += -0.8 * hit; p.headRoll += 0.5 * hit + 0.12 * w
                p.rootX += -0.12 * hit; p.rootRoll += 0.15 * hit + 0.05 * w
                p.rootYaw += -0.25 * hit
                p.squash += -0.1 * hit + 0.03 * w
                p.squeeze = max(p.squeeze, DE.hold(u, at, at + 0.3, 0.05))
                p.tongue += 0.5 * DE.hold(u, at + 0.05, at + 0.35, 0.05)
                p.beakOpen += 0.25 * DE.hold(u, at + 0.05, at + 0.35, 0.05)
                raiseL += 0.25 * hit; raiseR += 0.25 * hit
            }
        }
        // she is dazed after the double jab: sways, dizzy stars (drawn above her own head), recovers
        if !him {
            let dz = DE.hold(u, 2.0, 2.3, 0.15)
            p.rootRoll += 0.2 * dz * sin(u * 14); p.headRoll += 0.2 * dz * sin(u * 14 + 1)
            p.lidDroop = max(p.lidDroop, 0.5 * dz)
            p.rootX += 0.05 * dz * sin(u * 14)
            if dz > 0.01 {
                s.append(DE.spr(.dizzyStars, x: 0.0, y: 0.95, z: 0.8, size: 0.9 * dz, rot: 0, alpha: dz, anchor: .head))
            }
        }
        // the puncher of the current (or next) blow is in front so the glove is never hidden; after the last blow he stays in front
        let cur = punches.first(where: { u <= $0.at + 0.35 }) ?? punches[punches.count - 1]
        p.inFront = cur.him == him
        // sportsmanship: both step back and tap gloves, relaxed smiles
        let t1 = BeatKit.hold(u, 2.2, 2.5, ramp: 0.12) * (1 - DE.r(u, 2.5, content))
        if t1 > 0.001 {
            raiseL += (1.0 - raiseL) * t1; swingL += (-0.5 - swingL) * t1
            nearRot += (-0.9 - nearRot) * t1; nearNudge += 0.1 * t1
            p.rootX += -0.3 * t1
            p.happyEyes = max(p.happyEyes, tap)
            p.browL -= 1.1 * tap; p.browR -= 1.1 * tap
            p.blush += 0.5 * tap
            p.headPitch += 0.12 * tap
            p.squash += 0.05 * BeatKit.pulse(u, at: 2.3, width: 0.25)
        }
        p.flipperRaiseL += raiseL; p.flipperRaiseR += raiseR
        p.flipperSwingL += swingL; p.flipperSwingR += swingR
        // gloves sit on the tips of the flippers just set
        let on = BeatKit.overshoot(u, 0.02, 0.22, c: 2.5) * (1 - DE.r(u, 2.5, content))
        if on > 0.01 {
            let n = tip(raiseL), f = tip(raiseR)
            s.append(DE.spr(.gloveR, x: -(f.x + 0.08), y: f.y + 0.1, z: 1.0, size: 0.66 * on, rot: farRot, alpha: min(1, on)))
            s.append(DE.spr(.gloveL, x: n.x + 0.12 + nearNudge, y: n.y + 0.08, z: 1.05, size: 0.66 * on, rot: nearRot, alpha: min(1, on)))
        }
    }
}
