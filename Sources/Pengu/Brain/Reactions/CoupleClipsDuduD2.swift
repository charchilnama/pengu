import Foundation
import simd

// Batch D, scenes D15 and D16 (see CoupleClipsDuduD.swift for the helpers `DD`).

// MARK: - D15 fist bump

/// Fist bump that goes wrong twice: she swings and he yanks his flipper away (speed lines), she swings again, he ducks and she
/// stumbles past him. A deadpan stare, then a perfect bump (hit-stop, hit star), flippers stay locked, and both strike a
/// cool pose (chin up, half lids, brows down). No spin.
enum DDFistBumpHeart: CosyDuo {
    static let base = "dudu-fist-bump-heart"
    static let title = "Dudu: fist bump"
    static let hits: [(at: Double, stop: Double)] = [(2.05, 0.08)]
    static let duration = 3.2 + BeatKit.totalStop(hits)

    /// Turn almost to profile and punch forward with the camera-side arm (R): in profile the partner-side arm L is hidden, so the
    /// visible fist is flipperRaiseR swung forward (negative swing), seen in the gap between the bodies.
    static func reach(_ p: inout ReactionPose, _ a: Double, x: Double) {
        p.flipperRaiseR += 0.7 * a; p.flipperSwingR -= 1.3 * a
        p.rootX += x * a; p.rootYaw += 0.85 * a; p.rootRoll -= 0.04 * a; p.headYaw -= 0.1 * a; p.gazeX += 0.3 * a
        p.bodyLean += 0.05 * a
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        DD.turn(&p, DD.env(u, 0.0, 0.25, 2.9, 3.2) * 0.5, yaw: 0.3)
        // ready: both set a flipper out, determined brows
        let ready = DD.env(u, 0.05, 0.25, 0.45, 0.6)
        p.flipperRaiseR += 0.5 * ready; p.flipperSwingR -= 0.4 * ready; DD.angry(&p, ready, 0.5)

        if !him {
            // HER swings (miss 1 at 0.55, miss 2 at 1.3): wind-up, big forward jab into nothing
            for (c, big) in [(0.55, 0.0), (1.3, 1.0)] {
                let pull = max(0, -BeatKit.anticipate(u, at: c, pull: 0.14 + 0.04 * big, snap: 0.05))
                let jb = DD.env(u, c - 0.05, c, c + 0.08, c + 0.28)
                p.flipperRaiseR += 0.5 * pull; p.flipperSwingR += 0.9 * pull; p.rootYaw += 0.4 * pull; p.rootX -= 0.08 * pull; p.squash -= 0.08 * pull
                reach(&p, jb * (0.85 + 0.15 * big), x: 0.16 + 0.1 * big)
            }
            DD.angry(&p, DD.env(u, 0.4, 0.5, 0.65, 0.85), 0.7)
            p.inFront = DD.env(u, 0.35, 0.5, 1.0, 1.1) > 0.5 || DD.env(u, 1.15, 1.25, 1.8, 1.9) > 0.5 ? true : nil
            // stumble forward after miss 2 (carried by the swing), recovers by 1.9
            let stm = DD.env(u, 1.38, 1.52, 1.62, 1.95)
            p.rootX += 0.22 * stm; p.bodyLean += 0.14 * stm; p.rootRoll -= 0.2 * stm
            p.feetLiftL += 0.07 * stm * max(0, sin(2 * DD.pi * 5 * u)); p.feetLiftR += 0.07 * stm * max(0, -sin(2 * DD.pi * 5 * u))
            DD.shock(&p, stm); p.headPitch += 0.15 * stm
            p.rootYaw += 0.4 * BeatKit.wobble(u, at: 1.4, hz: 2.5, damp: 4)
            // embarrassed after miss 1 (reacts to his yank at 0.65)
            let emb = DD.env(u, 0.7, 0.78, 0.95, 1.1)
            p.eyeOpen *= 1 - 0.3 * emb; p.headRoll += 0.15 * emb; p.squash -= 0.05 * emb
            if u > 0.55, u < 0.95 {
                let k = (u - 0.55) / 0.4
                s.append(DD.spr(.speedLines, x: 0.5, y: 1.2, size: 0.55 * (0.8 + 0.3 * k), alpha: 1 - DD.ramp(k, 0.3, 1), rot: 0.3))
            }
        } else {
            // HIM: yanks the flipper back at 0.65 (0.1 late), ducks at 1.4, then both lock at 2.05
            let yank = DD.env(u, 0.6, 0.66, 0.85, 1.05)
            p.rootX -= 0.16 * yank; p.rootRoll += 0.18 * yank; p.flipperRaiseR -= 0.2 * yank; p.flipperSwingR += 1.0 * yank
            p.squash -= 0.06 * yank; DD.shock(&p, yank); p.rootYaw -= 0.2 * yank
            let smug = DD.env(u, 0.85, 0.95, 1.2, 1.35)
            DD.tongue(&p, smug); p.happyEyes = max(p.happyEyes, 0.5 * smug)
            let duck = DD.env(u, 1.25, 1.4, 1.6, 1.85)
            p.squash -= 0.28 * duck; p.rootY -= 0.05 * duck; p.headPitch += 0.3 * duck; p.rootYaw -= 0.3 * duck
            DD.squeeze(&p, duck * 0.7)
            let ps = BeatKit.wobble(u, at: 1.62, hz: 3, damp: 6)
            p.headRoll += 0.15 * ps
            let gape = DD.env(u, 1.72, 1.8, 1.95, 2.05)
            p.eyeOpen *= 1 - 0.3 * gape; p.browLift -= 0.5 * gape
            if u > 1.42, u < 1.8 {
                let k = (u - 1.42) / 0.38
                s.append(DD.spr(.speedLines, x: 0.35, y: 1.0, size: 0.55, alpha: 1 - DD.ramp(k, 0.3, 1), rot: 0.0))
            }
            p.inFront = DD.env(u, 1.95, 2.03, 2.8, 2.9) > 0.5 ? true : nil
        }
        // stare-down, then both wind up together
        let stare = DD.env(u, 1.65, 1.78, 1.95, 2.0)
        DD.angry(&p, stare, 0.9); p.lidDroop = max(p.lidDroop, 0.5 * stare)
        let pull = max(0, -BeatKit.anticipate(u, at: 2.05, pull: 0.2, snap: 0.07))
        p.flipperRaiseR += 0.5 * pull; p.flipperSwingR += 1.0 * pull; p.rootYaw += 0.4 * pull; p.rootX -= 0.1 * pull; p.squash -= 0.1 * pull
        p.bodyLean -= 0.08 * pull; DD.angry(&p, pull, 1.0)
        // the bump: both flippers meet (contact held 2.05 .. 2.55)
        let bump = DD.env(u, 2.0, 2.05, 2.5, 2.65)
        reach(&p, bump, x: 0.2)
        let ring = BeatKit.wobble(u, at: 2.05, hz: 3, damp: 6)
        p.rootRoll += 0.05 * ring; p.squash += 0.06 * ring
        DD.angry(&p, DD.env(u, 2.05, 2.12, 2.6, 2.8), 0.7)
        p.rootY += 0.04 * DD.jab(u, 2.2, up: 0.1, down: 0.2)
        if him {
            let sp = (u - 2.05) / 0.45
            if sp > 0, sp < 1 {
                s.append(DD.spr(.hitStar, x: DD.mid, y: 1.15, size: 0.6 * BeatKit.overshoot(u, 2.05, 2.16, c: 2) * (1 - 0.2 * sp),
                                alpha: 1 - DD.ramp(sp, 0.5, 1)))
            }
        }
        // cool pose after the release: chin up, chest out, half lids, one flipper held down and back, hold, back to neutral
        let cool = DD.ramp(u, 2.5, 2.75) * (1 - DD.ramp(u, 3.0, 3.2))
        p.headPitch -= 0.22 * cool; p.bodyLean -= 0.1 * cool; p.lidDroop = max(p.lidDroop, 0.55 * cool)
        p.rootRoll += 0.07 * cool; p.rootYaw += 0.15 * cool
        DD.angry(&p, cool, 0.4)
        p.flipperRaiseL -= 0.2 * cool; p.flipperRaiseR += 0.35 * cool
        p.sprites = s
        return p
    }
}

// MARK: - D16 shy wiggle

/// He does a silly wiggle dance to cheer her up. She is deadpan (half lids, flippers down, head tilt, foot tap), cracks with a
/// pfft (hit-stop), he freezes blushing and hides his face behind a flipper, she joins in bigger with the mirror wiggle, he
/// joins in shyly, both wiggle in sync once and stop on a beat.
enum DDShyWiggle: CosyDuo {
    static let base = "dudu-shy-wiggle"
    static let title = "Dudu: shy wiggle"
    static let hits: [(at: Double, stop: Double)] = [(1.6, 0.08)]
    static let duration = 3.4 + BeatKit.totalStop(hits)

    /// Whole-body shimmy at `hz`, strength `w` 0...1.
    static func wiggle(_ p: inout ReactionPose, _ w: Double, _ t: Double, mag: Double, hz: Double, ph0: Double = 0) {
        guard w > 0.001 else { return }
        let x = 2 * DD.pi * hz * t + ph0
        p.rootRoll += 0.17 * mag * w * sin(x)
        p.rootX += 0.06 * mag * w * sin(x - 0.5)
        p.bodyLean += 0.14 * w
        p.headRoll -= 0.22 * mag * w * sin(x - 0.6)
        p.rootY += 0.025 * mag * w * abs(sin(x))
        p.squash += 0.05 * mag * w * sin(2 * x)
        p.flipperRaiseL += 0.8 * w + 0.4 * mag * w * sin(x - 1.0)
        p.flipperRaiseR += 0.8 * w - 0.4 * mag * w * sin(x - 1.0)
        p.feetLiftL += 0.04 * w * max(0, sin(x)); p.feetLiftR += 0.04 * w * max(0, -sin(x))
        p.happyEyes = max(p.happyEyes, 0.7 * w)
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let hz = 2.7
        // end: sync wiggle 2.35 .. 2.95, stop on a beat at 3.0 (settle), release to neutral by 3.4
        let sync = DD.env(u, 2.4, 2.55, 2.95, 3.0)
        let fin = DD.ramp(u, 2.98, 3.08) * (1 - DD.ramp(u, 3.2, 3.4))
        let fring = BeatKit.wobble(u, at: 3.0, hz: 3, damp: 6) * (1 - DD.ramp(u, 3.2, 3.4))

        if him {
            let ant = DD.env(u, 0.0, 0.25, 0.3, 0.42)
            p.squash -= 0.12 * ant; p.bodyLean -= 0.08 * ant; p.flipperRaiseL += 0.5 * ant; p.flipperRaiseR += 0.5 * ant
            DD.angry(&p, ant, 0.6)
            let w1 = DD.env(u, 0.35, 0.5, 1.55, 1.7)
            wiggle(&p, w1, u, mag: 1.0, hz: hz)
            DD.tongue(&p, w1 * 0.8)
            p.rootYaw += 0.4 * w1
            let peek = DD.jab(u, 1.1, up: 0.1, down: 0.25)
            p.headYaw += 0.3 * peek; p.browLift += 0.5 * peek
            // freezes at her pfft (reacts 0.1 late), blush, hides behind the flipper
            let fr = DD.env(u, 1.7, 1.78, 2.35, 2.6)
            p.eyeOpen *= 1 + 0.15 * DD.jab(u, 1.74, up: 0.04, down: 0.15)
            p.rootY += 0.07 * DD.jab(u, 1.76, up: 0.04, down: 0.2); p.squash += 0.1 * DD.jab(u, 1.76, up: 0.04, down: 0.2)
            p.blush = max(p.blush, fr)
            p.flipperRaiseL += 0.35 * fr; p.flipperRaiseR += 0.35 * fr; p.flipperSwingL -= 1.0 * fr; p.flipperSwingR -= 1.0 * fr   // hands clasped in front
            p.headPitch += 0.3 * fr; p.rootRoll += 0.08 * fr; p.rootYaw -= 0.9 * fr; p.squash -= 0.08 * fr
            p.lidDroop = max(p.lidDroop, 0.4 * fr); p.gazeX += 0.6 * fr; p.browLift += 0.5 * fr
            p.lineEyes = max(p.lineEyes, 0.0)
            // peeks over the flipper, then joins in shyly (smaller), sync wiggle
            let pk = DD.jab(u, 2.2, up: 0.1, down: 0.15)
            p.headPitch -= 0.2 * pk; p.gazeX += 0.5 * pk; p.eyeOpen *= 1 + 0.1 * pk
            wiggle(&p, sync, u, mag: 1.15, hz: hz * 1.1, ph0: 0.3)
            p.blush = max(p.blush, 0.7 * sync)
            p.rootYaw += 0.4 * sync
            p.inFront = DD.env(u, 0.1, 0.2, 0.95, 1.05) > 0.5 || DD.env(u, 2.5, 2.6, 3.4, 3.5) > 0.5 ? true : nil
        } else {
            let cross = DD.env(u, 0.1, 0.4, 1.4, 1.62)
            p.flipperRaiseL -= 0.6 * cross; p.flipperRaiseR -= 0.6 * cross
            p.flipperSwingL -= 0.9 * cross; p.flipperSwingR -= 0.9 * cross      // crossed in front
            p.headRoll += 0.3 * cross; p.headYaw -= 0.1 * cross
            p.lineEyes = max(p.lineEyes, 0.7 * cross); p.lidDroop = max(p.lidDroop, 0.5 * cross)
            p.rootRoll += 0.03 * cross; p.rootYaw += 0.3 * cross
            p.feetLiftL += 0.045 * cross * max(0, sin(2 * DD.pi * 2.0 * u))         // foot tap
            // mouth twitch building up to the crack
            let tw = DD.env(u, 1.15, 1.25, 1.55, 1.6)
            p.beakOpen += 0.06 * tw * (0.5 + 0.5 * sin(2 * DD.pi * 9 * u))
            p.rootY += 0.012 * tw * sin(2 * DD.pi * 11 * u)
            // pfft at 1.6 (hit-stop), giggle, joins in bigger
            let burst = DD.jab(u, 1.6, up: 0.05, down: 0.25)
            p.rootY += 0.09 * burst; p.squash += 0.12 * burst; p.headPitch += 0.1 * burst
            let gig = DD.env(u, 1.6, 1.68, 2.15, 2.4)
            DD.giggle(&p, gig, u, rate: 7.5, mag: 1.4); DD.squeeze(&p, gig); DD.tongue(&p, gig * 0.5)
            p.flipperRaiseL += 0.7 * gig; p.flipperRaiseR += 0.7 * gig
            p.rootYaw += 0.45 * gig
            p.blush = max(p.blush, 0.5 * gig)
            wiggle(&p, DD.env(u, 2.1, 2.3, 2.95, 3.0), u, mag: 1.55, hz: hz * 1.1, ph0: 0.3)
            p.rootYaw += 0.5 * DD.env(u, 2.1, 2.3, 2.95, 3.1)
            p.inFront = DD.env(u, 1.05, 1.15, 2.4, 2.5) > 0.5 ? true : nil
        }
        // sync stop: both lean toward each other and strike a happy pose with a tiny bounce
        CosyKit.lean(&p, fin, roll: 0.09, shift: 0.14)
        p.rootRoll -= 0.05 * fring; p.rootX += 0.03 * fring; p.headRoll -= 0.2 * fin
        p.flipperRaiseL += 1.7 * fin
        p.happyEyes = max(p.happyEyes, fin)
        p.rootYaw += 0.4 * fin
        p.blush = max(p.blush, 0.6 * fin)
        p.squash += 0.05 * DD.jab(u, 3.0, up: 0.05, down: 0.2)
        p.sprites = s
        return p
    }
}
