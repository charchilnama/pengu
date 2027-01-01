import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch C (D9 to D12 of docs/COUPLE_DUDU_PLAN.md), rebuilt on BeatKit / ContactKit.
/// Every scene is a CosyDuo (him / her, each with a Mirrored twin). All are written for the partner standing on the RIGHT.
/// He acts first, she reacts `BeatKit.reactionDelay` later. Props are drawn per pet inside the pet's own window.
enum CoupleClipsDuduC {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DuduHandHold.self) + CosyKit.duo(DuduHeartEyes.self)
        + CosyKit.duo(DuduNap.self) + CosyKit.duo(DuduBlanket.self)
}

/// Small helpers for batch C.
enum DCx {
    static func r(_ t: Double, _ a: Double, _ b: Double) -> Double { BeatKit.ramp(t, a, b) }
    /// 1 between a and b with soft edges of `e` seconds.
    static func h(_ t: Double, _ a: Double, _ b: Double, _ e: Double = 0.1) -> Double { BeatKit.hold(t, a, b, ramp: e) }
    /// Parabolic hop 0...1...0 between a and b.
    static func arc(_ t: Double, _ a: Double, _ b: Double) -> Double {
        guard t > a, t < b else { return 0 }
        let u = (t - a) / (b - a); return 4 * u * (1 - u)
    }
    /// Small heart that pops, floats up and fades (heartSmall artwork).
    static func heart(_ s: inout [ReactionSprite], _ t: Double, at c: Double, life: Double = 1.1, x: Double, y: Double, size: Double, rise: Double = 0.5) {
        let u = (t - c) / life
        guard u > 0, u < 1 else { return }
        let grow = BeatKit.overshoot(u, 0, 0.18) * min(1, u / 0.1)
        let fade = 1 - BeatKit.ramp(u, 0.6, 1)
        s.append(CosyKit.spr(.heartSmall, .root, x: x + 0.04 * sin(u * 8), y: y + rise * BeatKit.ramp(u, 0, 1), z: 1.0, size: size * grow, alpha: fade))
    }
}

// MARK: - D9. hand-hold stroll

/// Walking in place, inner flippers joined and swinging in step. Glance, both blush and look away together, a squeeze (hit-stop),
/// one big joined swing, then they stop with a small nod.
enum DuduHandHold: CosyDuo {
    static let base = "dudu-hand-hold-stroll"
    static let title = "Dudu: hand-hold stroll"
    static let hits = [(at: 2.0, stop: 0.08)]
    static let duration = 3.32 + BeatKit.totalStop(hits) + BeatKit.reactionDelay
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        let d = him ? 0.0 : BeatKit.reactionDelay
        let uu = BeatKit.hitStop(t - d, hits: hits)
        let amp = him ? 1.0 : 1.35                       // she bobs more
        let walk = DCx.r(u, 0.05, 0.45) * (1 - DCx.r(u, 2.75, 3.1))
        let a = DCx.r(u, 0.1, 0.5) * (1 - DCx.r(u, 2.85, 3.2))
        let ph = 2 * Double.pi * 1.7 * u                  // shared stride: they step together
        var p = ContactKit.holdFlippers(phase: ph, a)
        p.rootX -= 0.1 * a                                  // the windows already overlap at the real gap: do not close in further
        // feet alternate, body bobs on every step
        p.feetLiftL = 0.1 * amp * max(0, sin(ph)) * walk
        p.feetLiftR = 0.1 * amp * max(0, -sin(ph)) * walk
        p.flipperRaiseL += 0.25 * a; p.rootRoll += -0.03 * a
        p.rootY += 0.06 * amp * abs(sin(ph)) * walk
        p.rootRoll += 0.03 * amp * sin(ph) * walk
        p.flipperRaiseR += 0.1 * walk; p.flipperSwingR += -0.4 * sin(ph) * walk
        // glance at each other, then both snap away with a blush
        let glance = DCx.h(uu, 0.95, 1.9, 0.18)
        let away = DCx.h(uu, 1.35, 2.35, 0.1)
        p.rootYaw += 0.25 * glance - 0.22 * away
        p.headYaw += 0.3 * glance - 0.75 * away
        p.gazeX += 0.9 * glance - 1.9 * away
        p.headPitch += 0.18 * away
        p.headRoll += -0.14 * glance + 0.1 * away
        p.eyeOpen *= 1 + 0.12 * glance * (1 - away)
        p.browLift += 0.3 * glance * (1 - away)
        p.blush = 0.75 * DCx.r(uu, 1.0, 1.4) * (1 - DCx.r(uu, 2.9, 3.3))
        p.lidDroop = 0.25 * away
        // squeeze at 2.0: anticipation dip, then a stretch with squeezed happy eyes
        let ant = BeatKit.anticipate(uu, at: 2.0, pull: 0.14, snap: 0.05)
        let sq = BeatKit.hit(uu, at: 2.0, stop: 0, decay: 0.35)
        p.squash += 0.06 * min(0, ant) + 0.09 * sq
        p.flipperRaiseL += 0.3 * sq; p.flipperSwingL += -0.25 * sq
        p.squeeze = 0.6 * sq
        p.happyEyes = 0.85 * DCx.h(uu, 2.0, 2.75, 0.1)
        p.rootY += 0.06 * DCx.arc(uu, 2.0, 2.3)
        // one big joined swing, then they stop
        let sw = BeatKit.wobble(uu, at: 2.35, hz: 1.8, damp: 3.5)
        p.flipperSwingL += -0.8 * sw; p.rootRoll += -0.04 * sw
        p.headPitch += 0.2 * BeatKit.pulse(uu, at: 2.95, width: 0.32)
        // who is in front alternates every step
        if walk > 0.3 { p.inFront = him == (sin(ph / 2) > 0) }
        if him { DCx.heart(&p.sprites, u, at: 2.05, x: 0.95, y: 2.1, size: 0.5) }
        return p
    }
}

// MARK: - D10. heart-eyes stare

/// They notice each other and lock gaze (wide eyes, brows up, slow head tilt, blush). He looks away shyly, she giggles,
/// both peek back at the same instant (hit-stop), a mutual hop, then both look shyly down.
enum DuduHeartEyes: CosyDuo {
    static let base = "dudu-heart-eyes-stare"
    static let title = "Dudu: heart-eyes stare"
    static let hits = [(at: 1.8, stop: 0.08)]
    static let duration = 3.0 + BeatKit.totalStop(hits) + BeatKit.reactionDelay
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        let d = him ? 0.0 : BeatKit.reactionDelay
        let uu = BeatKit.hitStop(t - d, hits: hits)
        var p = ReactionPose()
        let env = 1 - DCx.r(uu, 2.65, 2.98)                    // everything relaxes to neutral at the end
        // notice: startle stretch with anticipation, then lock on
        let ant = BeatKit.anticipate(uu, at: 0.32, pull: 0.1, snap: 0.05)
        p.squash = 0.05 * min(0, ant) + 0.1 * BeatKit.hit(uu, at: 0.32, stop: 0, decay: 0.3)
        p.rootY = 0.07 * DCx.arc(uu, 0.32, 0.62)
        let turn = DCx.r(uu, 0.3, 0.8) * env
        p.rootYaw = 0.65 * turn
        p.headYaw = 0.25 * turn; p.gazeX = 0.85 * turn
        p.rootX = 0.05 * turn
        p.eyeOpen = 1 + 0.15 * turn
        p.browLift = 0.4 * turn
        // slow head tilt and blush ramp while the stare lasts
        p.headRoll = -0.22 * DCx.r(uu, 0.7, 1.3) * env
        p.blush = 0.85 * DCx.r(uu, 0.8, 1.6) * env
        p.happyEyes = 0.3 * DCx.h(uu, 1.0, 1.15, 0.15)
        // he looks away first (1.15), she giggles at 1.45
        let away = DCx.h(uu, 1.15, 1.75, 0.1)
        if him {
            p.headYaw -= 0.75 * away; p.gazeX -= 1.9 * away; p.headPitch += 0.22 * away
            p.rootYaw -= 0.35 * away; p.lidDroop = 0.3 * away; p.squeeze = 0.35 * away
            p.flipperRaiseL += 0.25 * away; p.flipperSwingL += -0.7 * away
            p.flipperRaiseR += 0.25 * away; p.flipperSwingR += -0.7 * away
            p.rootRoll += -0.03 * away * sin(2 * .pi * 5 * uu)
        } else {
            let gig = DCx.h(uu, 1.45, 1.9, 0.1)
            p.rootY += 0.06 * gig * abs(sin(2 * .pi * 4 * uu))
            p.squash += 0.05 * gig * sin(2 * .pi * 8 * uu)
            p.headRoll += 0.2 * gig * sin(2 * .pi * 4 * uu)
            p.happyEyes = max(p.happyEyes, 0.9 * gig)
            p.flipperRaiseL += 0.5 * gig; p.flipperRaiseR += 0.5 * gig
            p.beakOpen += 0.12 * gig
        }
        // both snap back at 1.8 (the freeze), eyes wide, brows up
        let pk = BeatKit.hit(uu, at: 1.8, stop: 0, decay: 0.4)
        let snap = BeatKit.overshoot(uu, 1.72, 1.8)
        if him { p.headYaw += 0.75 * away * 0 + 0.4 * pk; p.gazeX += 1.2 * pk }
        p.eyeOpen *= 1 + 0.2 * pk * env
        p.browLift += 0.5 * pk
        p.rootYaw += 0.25 * pk
        _ = snap
        // mutual hop (2.1), then the shy look down
        let ant2 = BeatKit.anticipate(uu, at: 2.15, pull: 0.1, snap: 0.05)
        p.squash += 0.07 * min(0, ant2) + 0.08 * DCx.h(uu, 2.15, 2.3, 0.1)
        p.rootY += 0.3 * DCx.arc(uu, 2.15, 2.55)
        let up = DCx.h(uu, 2.15, 2.4, 0.1)
        p.flipperRaiseL += 0.9 * up; p.flipperRaiseR += 0.9 * up
        p.happyEyes = max(p.happyEyes, 0.9 * DCx.h(uu, 2.15, 2.5, 0.08))
        let down = DCx.h(uu, 2.55, 2.85, 0.12)
        p.headPitch += 0.32 * down; p.gazeY -= 1.0 * down; p.lidDroop = max(p.lidDroop, 0.7 * down)
        p.headYaw -= 0.15 * down
        p.blush = max(p.blush, 0.9 * down)
        p.inFront = !him
        if him { DCx.heart(&p.sprites, u, at: 1.85, x: 0.95, y: 2.2, size: 0.5) }
        return p
    }
}

// MARK: - D11. back-to-back nap

/// Backs together, leaning, eyes closed, slow breathing. He slumps against her, she wakes for one beat, catches him and props him up.
enum DuduNap: CosyDuo {
    static let base = "dudu-back-to-back-nap"
    static let title = "Dudu: back-to-back nap"
    static let hits = [(at: 1.95, stop: 0.08)]
    static let duration = 3.32 + BeatKit.totalStop(hits) + BeatKit.reactionDelay
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        let d = him ? 0.0 : BeatKit.reactionDelay
        let uu = BeatKit.hitStop(t - d, hits: hits)
        var p = ReactionPose()
        let env = DCx.r(u, 0.0, 0.55) * (1 - DCx.r(u, 3.0, 3.32))     // settled in / out
        // turn away so the backs meet, lean together, heads droop
        p.rootYaw = -0.8 * env
        p.rootX = (him ? 0.2 : 0.1) * env
        p.rootRoll = -0.09 * env
        p.headRoll = -0.1 * env
        p.headPitch = 0.22 * env
        p.headYaw = 0.0
        let sleep = DCx.r(u, 0.35, 0.75) * (1 - DCx.r(u, 2.05, 2.2)) + (him ? DCx.r(u, 2.4, 2.8) * (1 - DCx.r(u, 3.0, 3.3)) : 0)
        p.lineEyes = 0.9 * sleep
        p.eyeOpen = 1 - 0.1 * env
        p.browLift = -0.2 * env
        let breathe = sin(2 * .pi * 0.85 * u + (him ? 0 : .pi))
        p.squash = 0.03 * breathe * env - 0.03 * env
        p.flipperRaiseL = -0.1 * env; p.flipperRaiseR = -0.1 * env
        p.flipperSwingR = 0.2 * env; p.flipperSwingL = 0.2 * env
        // he slides down toward her (contact at 1.95)
        let hitEnv = BeatKit.hit(u, at: 1.95, stop: 0, decay: 0.45)
        if him {
            let slide = DCx.r(u, 1.4, 1.95) * (1 - DCx.r(u, 2.05, 2.5))
            p.rootRoll += -0.14 * slide + 0.12 * BeatKit.wobble(u, at: 2.05, hz: 2.5, damp: 6) * 0
            p.rootX += 0.1 * slide
            p.rootY += -0.1 * slide
            p.headPitch += 0.2 * slide; p.headRoll += -0.12 * slide
            p.flipperRaiseL += 0.35 * slide; p.flipperRaiseR += 0.35 * slide
            p.rootRoll += 0.12 * BeatKit.settle(u, at: 2.1, hz: 2.2, damp: 5) * (DCx.r(u, 2.1, 2.12))
            p.lidDroop = 0.5 * DCx.r(u, 2.4, 2.8) * (1 - DCx.r(u, 3.0, 3.3))
            p.happyEyes = 0.35 * DCx.r(u, 2.5, 2.9) * (1 - DCx.r(u, 3.0, 3.3))
        } else {
            // she is pushed (at the contact), wakes and catches him
            let push = DCx.r(u, 1.4, 1.95) * (1 - DCx.r(u, 2.0, 2.3))
            p.rootX += -0.1 * push
            p.rootRoll += 0.06 * push
            let wake = DCx.h(uu, 1.95, 2.45, 0.08)
            p.rootYaw += 0.5 * wake
            p.headYaw += 0.75 * wake; p.gazeX += 1.2 * wake
            p.eyeOpen *= 1 + 0.2 * wake
            p.browLift += 0.6 * wake
            p.lineEyes *= (1 - wake)
            p.rootX += 0.14 * wake
            p.rootRoll += -0.08 * wake
            p.flipperRaiseL += 1.1 * wake; p.flipperSwingL += -0.4 * wake
            p.squash += 0.07 * hitEnv
            p.rootY += 0.04 * hitEnv
            p.lidDroop = 0.5 * DCx.r(uu, 2.45, 2.85) * (1 - DCx.r(uu, 3.0, 3.3))
            p.happyEyes = 0.4 * DCx.r(uu, 2.5, 2.9) * (1 - DCx.r(uu, 3.0, 3.3))
            p.lineEyes = max(p.lineEyes, 0.8 * DCx.r(uu, 2.45, 2.7) * (1 - DCx.r(uu, 2.75, 2.9)) * 0)
        }
        if u < 2.0 || u > 2.55 { p.inFront = him } else { p.inFront = !him }              // the slump is visible; she covers him after the catch
        // two tiny z, one each (on the side away from the partner)
        let zz = DCx.r(u, 0.8, 1.1) * (1 - DCx.r(u, 1.9, 2.1))
        if zz > 0.01 {
            let rise = 0.35 * BeatKit.ramp(u, 0.8, 2.0)
            p.sprites.append(CosyKit.spr(.zzz, .head, x: -0.6, y: 0.8 + rise, z: 1.0, size: 0.36, alpha: zz * (him ? 1 : 0.8)))
        }
        let zz2 = DCx.r(u, 2.7, 3.0) * (1 - DCx.r(u, 3.1, 3.3))
        if zz2 > 0.01, him { p.sprites.append(CosyKit.spr(.zzz, .head, x: -0.6, y: 0.8 + 0.2 * BeatKit.ramp(u, 2.7, 3.3), z: 1.0, size: 0.36, alpha: zz2)) }
        return p
    }
}

// MARK: - D12. blanket peek

/// ONE blanket, drawn by him only. He shakes it open, wraps it over her and himself, both shiver then relax, he peeks over the top
/// edge, eyes dart to her, she pops up beside him giggling, they pull it down to the chin together, blink and lean head on head.
enum DuduBlanket: CosyDuo {
    static let base = "dudu-blanket-peek"
    static let title = "Dudu: blanket peek"
    static let hits = [(at: 2.25, stop: 0.08)]
    static let duration = 3.32 + BeatKit.totalStop(hits) + BeatKit.reactionDelay

    /// Smooth keyframe track (value, no overshoot).
    static func key(_ t: Double, _ k: [(Double, Double)]) -> Double {
        guard let f = k.first, let l = k.last else { return 0 }
        if t <= f.0 { return f.1 }
        if t >= l.0 { return l.1 }
        for i in 1..<k.count where t <= k[i].0 { return k[i - 1].1 + (k[i].1 - k[i - 1].1) * BeatKit.ramp(t, k[i - 1].0, k[i].0) }
        return l.1
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        let uu = BeatKit.hitStop(t - (him ? 0 : BeatKit.reactionDelay), hits: hits)
        var p = ReactionPose()
        let tuck = DCx.r(u, 3.12, 3.32)                          // end: the blanket is tucked away
        let env = 1 - DCx.r(uu, 3.1, 3.32)
        let shake = DCx.h(uu, 0.9, 1.65, 0.1)
        let relax = DCx.h(uu, 1.65, 2.9, 0.15)
        let peekH = DCx.h(u, 2.0, 2.7, 0.12)                    // his peek over the top edge
        let peekB = DCx.h(uu, 2.0, 2.7, 0.12)
        let pull = DCx.h(uu, 2.75, 3.12, 0.1)
        let lean = DCx.h(uu, 2.95, 3.15, 0.12)
        // 1. he holds the bundle up and shakes it open; both turn toward each other for the wrap
        if him {
            let b = DCx.h(u, 0.05, 0.8, 0.1)
            p.flipperRaiseL = 0.9 * b; p.flipperRaiseR = 0.9 * b
            p.flipperSwingL = -0.4 * b * (1 + 0.3 * sin(2 * .pi * 5 * u)); p.flipperSwingR = -0.4 * b
            p.squash = 0.05 * b * sin(2 * .pi * 5 * u)
        }
        let wrapT = DCx.h(uu, 0.45, 1.2, 0.15)
        p.rootYaw = 0.55 * wrapT; p.headYaw = 0.2 * wrapT; p.gazeX = 0.6 * wrapT
        p.rootX = 0.1 * wrapT
        // 2. shiver, then relax with blush and happy eyes
        let sh = sin(2 * .pi * 9 * uu)
        p.rootRoll += 0.035 * shake * sh
        p.squash += 0.02 * shake * sin(2 * .pi * 18 * uu)
        p.beakOpen = 0.12 * shake * abs(sin(2 * .pi * 8 * uu))
        p.lidDroop = 0.35 * shake; p.squeeze = 0.3 * shake
        p.browL = -0.6 * shake; p.browR = -0.6 * shake
        p.blush = 0.85 * DCx.r(uu, 1.65, 2.0) * (1 - DCx.r(uu, 2.95, 3.3))
        p.happyEyes = 0.85 * relax * (1 - peekB * 0.7)
        p.squash += -0.03 * relax
        // 3. peek: he sinks so the top edge rises over his head, eyes dart; she ducks then pops up beside him, giggling
        if him {
            p.rootY += -0.16 * peekH
            p.headPitch += 0.1 * peekH
            let dart = DCx.h(u, 2.05, 2.15, 0.05) * -1.0 + BeatKit.overshoot(u, 2.15, 2.25) * DCx.h(u, 2.15, 2.75, 0.06)
            p.gazeX += 1.1 * dart
            p.eyeOpen *= 1 + 0.15 * peekH
            p.browLift += 0.4 * peekH
            p.happyEyes = max(0, p.happyEyes - 0.85 * peekH)
        } else {
            p.rootY += -0.14 * DCx.h(uu, 2.0, 2.3, 0.08) + 0.1 * DCx.h(uu, 2.3, 2.75, 0.06)
            let pop = BeatKit.overshoot(uu, 2.3, 2.4)
            p.squash += 0.08 * pop * DCx.h(uu, 2.3, 2.7, 0.08)
            let g = DCx.h(uu, 2.35, 2.9, 0.08)
            p.rootRoll += 0.05 * g * sin(2 * .pi * 7 * uu)
            p.headRoll += 0.12 * g * sin(2 * .pi * 7 * uu)
            p.squeeze = max(p.squeeze, 0.6 * g); p.happyEyes = max(0, 0.9 * g)
            p.gazeX -= 0.0
        }
        p.blush = max(p.blush, 0.9 * DCx.h(uu, 2.3, 3.0, 0.1))
        // pull down together
        p.flipperRaiseL += 0.6 * pull; p.flipperRaiseR += 0.6 * pull
        p.flipperSwingL += -0.3 * pull; p.flipperSwingR += -0.3 * pull
        p.squash += 0.03 * BeatKit.wobble(uu, at: 2.95, hz: 3, damp: 6)
        // 4. unique ending: slow blink, heads lean on each other
        p.lineEyes = max(p.lineEyes, 0.95 * BeatKit.pulse(uu, at: 2.95, width: 0.3))
        p.headRoll += -0.3 * lean; p.rootRoll += -0.08 * lean; p.rootX += 0.05 * lean
        p.happyEyes = max(p.happyEyes, 0.6 * lean)
        p.squash += 0.015 * sin(2 * .pi * 2.2 * uu + (him ? 0 : 1)) * env * (1 - shake)
        p.headRoll += 0.05 * sin(2 * .pi * 1.3 * uu + (him ? 0 : 2)) * env * (1 - lean)
        p.rootRoll += 0.02 * sin(2 * .pi * 1.1 * uu + (him ? 0 : 1.5)) * env * (1 - shake) * (1 - lean)
        p.inFront = him
        // shiver marks, each pet draws its own inside its window
        if shake > 0.01 {
            p.sprites.append(CosyKit.spr(.shiverMarks, .root, x: -0.55, y: 1.95, z: 1.0, size: 0.55, alpha: shake * (0.6 + 0.4 * sh)))
        }
        // the one blanket (his sprite): bundle -> flap open -> wrap -> rises to the chest -> top edge lifts over his head -> pulled down -> tucked
        if him {
            let pop = BeatKit.overshoot(u, 0.0, 0.15)
            let open = BeatKit.overshoot(u, 0.2, 0.55, c: 1.0)
            let wrap = key(u, [(0.5, 0), (0.95, 1)])
            let rise = key(u, [(0.95, 0), (1.3, 1)])
            let lift = DCx.h(u, 2.0, 2.7, 0.15)
            let down = DCx.h(u, 2.75, 3.12, 0.12)
            let size = (0.4 + 0.62 * open) * pop * (1 - 0.88 * tuck) * (1 - 0.06 * down)
            let x = 0.75 - 0.2 * wrap
            var y = 1.9 - 0.85 * wrap - 0.15 * rise + 0.5 * lift - 0.3 * down - 1.0 * tuck
            // secondary motion: the top edge lags and the cloth waves after each move
            let lag = BeatKit.wobble(u, at: 0.55, hz: 3.2, damp: 4) + BeatKit.wobble(u, at: 2.0, hz: 3.2, damp: 4) + BeatKit.wobble(u, at: 2.75, hz: 3.2, damp: 4)
            y += 0.04 * lag
            let flap = 0.22 * DCx.h(u, 0.1, 0.6, 0.1) * sin(2 * .pi * 5 * u)
            let sway = 0.03 * sin(2 * .pi * 1.4 * u) * DCx.h(u, 1.3, 3.0, 0.2) + 0.03 * DCx.h(u, 2.95, 3.12, 0.1) * sin(2 * .pi * 2 * u)
            let rot = flap + 0.08 * lag + sway + 0.03 * shake * sh
            p.sprites.append(CosyKit.spr(.blanketDrape, .root, x: x, y: y, z: 1.2, size: size, rot: rot))
            DCx.heart(&p.sprites, u, at: 2.45, x: 0.95, y: 2.55, size: 0.4)
        }
        return p
    }
}
