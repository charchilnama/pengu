import Foundation
import simd

// Batch D, scenes 3 and 4 (see CoupleClipsDuduD.swift for the toolkit `DD`).

// MARK: - 3. fist bump heart

/// A high-five that goes wrong, wrong, then perfect: two misses, a wind-up, a slap with a spark that turns into holding
/// flippers with a heart, then she does a victory spin.
enum DDFistBumpHeart: CosyDuo {
    static let base = "dudu-fist-bump-heart"
    static let title = "Dudu: fist bump heart"
    static let duration = 6.2

    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let a = DD.on(t, duration, 0.3)
        DD.face(&p, a * 0.8, yaw: 0.35)
        let sgn = him ? 1.0 : -1.0

        // attempt 1 (peak 0.9): he is high and early, she is low; they whiff and spin a bit
        // attempt 2 (peak 2.3): she is early and stumbles, he is late
        func swing(_ c: Double, up: Double, down: Double, reach: Double, lift: Double, step: Double) {
            let wind = Ease.bump(t, c - 0.45, c - 0.2, c - 0.15, c - 0.02)
            let hit = DD.hit(t, c, up: 0.1, down: down)
            p.flipperRaiseL += lift * hit - 0.5 * wind
            p.flipperSwingL += reach * hit - 0.7 * wind
            p.bodyLean -= 0.08 * wind
            p.rootX += step * hit - 0.04 * wind
            p.squash -= 0.05 * wind
        }
        // first miss
        swing(0.95, up: 0.1, down: 0.35, reach: 0.9, lift: him ? 1.9 : 0.25, step: him ? 0.05 : 0.03)
        let m1 = DD.hit(t, 1.1, up: 0.1, down: 0.5)
        let r1 = DD.ring(t, 1.05, hz: 2.0, damp: 3.5)
        p.rootYaw += sgn * -0.5 * m1 * (him ? 1 : 0.6)
        p.rootRoll += (him ? -0.12 : 0.08) * m1 + 0.04 * r1
        p.headRoll += 0.2 * sgn * r1
        p.eyeOpen += 0.15 * m1
        // second miss (she goes first and stumbles forward)
        swing(2.4, up: 0.1, down: 0.35, reach: 0.9, lift: him ? 0.3 : 1.7, step: him ? 0.03 : 0.08)
        let m2 = DD.hit(t, 2.55, up: 0.1, down: 0.5)
        let r2 = DD.ring(t, 2.5, hz: 2.2, damp: 3.5)
        p.rootRoll += (him ? 0.05 : -0.15) * m2 + 0.05 * r2
        p.bodyLean += (him ? 0.02 : 0.12) * m2
        p.rootY += (him ? 0 : 0.05) * m2 * abs(sin(2 * DD.pi * 3 * t))
        p.headPitch += 0.15 * m2
        // deadpan beat after the misses (3.0 - 3.45): droopy flippers, side-eye
        let stare = Ease.bump(t, 2.9, 3.05, 3.45, 3.6)
        p.eyeOpen -= 0.25 * stare; p.headYaw += 0.1 * stare
        p.flipperRaiseL -= 0.2 * stare; p.flipperRaiseR -= 0.2 * stare
        p.squash -= 0.03 * stare
        // the real one: big wind-up 3.5-3.9 (arm back), slap at 4.0
        let wind = Ease.bump(t, 3.5, 3.85, 3.9, 4.0)
        p.flipperRaiseL += 0.5 * wind; p.flipperSwingL -= 1.0 * wind
        p.bodyLean -= 0.12 * wind; p.squash -= 0.12 * wind; p.rootX -= 0.05 * wind
        let slam = DD.hit(t, 4.05, up: 0.1, down: 0.25)
        let lock = Ease.bump(t, 4.0, 4.1, 5.0, 5.4)
        p.flipperRaiseL += 1.15 * (lock * 0.85 + slam * 0.15)
        p.flipperSwingL += 1.0 * lock
        p.rootX += 0.12 * lock + 0.05 * slam
        p.rootRoll -= 0.07 * lock + 0.04 * DD.ring(t, 4.05, hz: 2.5, damp: 4)
        p.squash -= 0.1 * slam
        p.bodyLean += 0.05 * lock
        p.happyEyes = max(p.happyEyes, Ease.bump(t, 4.1, 4.3, 5.2, 5.6))
        p.headRoll -= 0.2 * Ease.bump(t, 4.15, 4.45, 5.1, 5.5)
        p.rootY += 0.05 * DD.hit(t, 4.2, up: 0.1, down: 0.3)

        // her victory spin 5.0-5.9: little crouch, pop with a full turn, arms up
        if !him {
            let crouch = Ease.bump(t, 4.85, 5.05, 5.1, 5.18)
            p.squash -= 0.12 * crouch; p.flipperRaiseR -= 0.2 * crouch
            let spin = Ease.smooth(t, 5.12, 5.85)
            p.rootYaw += (t < 5.85 ? 2 * DD.pi * spin : 0) * sgn * 0
            p.rootYaw += t < 5.85 ? 2 * DD.pi * spin : 0
            let air = DD.hit(t, 5.4, up: 0.28, down: 0.3)
            p.rootY += 0.14 * air; p.squash += 0.14 * air
            let arms = Ease.bump(t, 5.1, 5.3, 5.8, 6.1)
            p.flipperRaiseL += 1.0 * arms; p.flipperRaiseR += 1.7 * arms
            p.happyEyes = max(p.happyEyes, arms)
            p.beakOpen += 0.1 * arms
            DD.burst(&s, .sparkle, t: t, t0: 5.5, life: 0.8, n: 6, x: 0.0, y: 1.9, radius: 0.55, size: 0.2, seed: 91)
        } else {
            // he wobbles in awe and claps a bit
            let awe = Ease.bump(t, 5.2, 5.4, 5.9, 6.1)
            p.eyeOpen += 0.1 * awe; p.headRoll += 0.15 * awe * sin(2 * DD.pi * 1.5 * t)
            p.flipperRaiseR += 0.7 * awe * (0.5 + 0.5 * sin(2 * DD.pi * 4 * t))
            p.rootY += 0.03 * awe * abs(sin(2 * DD.pi * 2 * t))
            p.happyEyes = max(p.happyEyes, awe)
        }

        // sprites
        let hx = DD.mid + 0.0
        if him {
            DD.pop(&s, .sweatDrop, t: t, t0: 1.15, t1: 1.9, x: -0.25, y: 2.05, size: 0.3, rise: -0.1)
            DD.pop(&s, .question, t: t, t0: 2.65, t1: 3.4, x: -0.1, y: 2.15, size: 0.32, rise: 0.08)
        } else {
            DD.pop(&s, .exclamation, t: t, t0: 2.5, t1: 3.0, x: 0.0, y: 2.1, size: 0.32, rise: 0.05)
            DD.pop(&s, .sweatDrop, t: t, t0: 2.8, t1: 3.5, x: 0.25, y: 2.0, size: 0.28, rise: -0.1)
        }
        // whiff swish at each miss (swing arc between them)
        for c in [0.95, 2.4] {
            let u = (t - c) / 0.35
            if u > 0, u < 1 {
                s.append(DD.spr(.swingArc, x: DD.mid - 0.2, y: 1.0 + 0.3 * (c < 2 ? 1 : -0.4), size: 0.5, alpha: 0.5 * (1 - u), rot: him ? 0.3 : -0.3))
            }
        }
        // the spark
        let sp = (t - 4.05) / 0.5
        if sp > 0, sp < 1 {
            s.append(DD.spr(.impact, x: hx, y: 1.15, size: 0.9 * DD.back(t, 4.05, 4.2, over: 2) * (1 - 0.4 * sp), alpha: 1 - Ease.smooth(sp, 0.4, 1), rot: 0.2))
        }
        DD.burst(&s, .star, t: t, t0: 4.05, life: 0.7, n: 7, x: hx, y: 1.2, radius: 0.7, size: 0.22, seed: 17, tint: SIMD3(1, 0.95, 0.5))
        DD.pop(&s, .heart, t: t, t0: 4.35, t1: 5.5, x: hx, y: 2.7, size: 0.7, rise: 0.15)
        CosyKit.rise(&s, .heart, t: t, t0: 4.6, t1: 5.5, n: 4, life: 1.0, x: hx, spread: 0.4, y0: 1.7, dy: 0.6, size: 0.18, seed: 51)
        p.sprites = s
        return p
    }
}

// MARK: - 4. shy wiggle

/// He does a silly butt-wiggle to cheer her up. She is unimpressed (flippers down, head tilt), cracks, giggles, joins in
/// with a bigger wiggle, and the two end in a synchronized heart pose.
enum DDShyWiggle: CosyDuo {
    static let base = "dudu-shy-wiggle"
    static let title = "Dudu: shy wiggle"
    static let duration = 6.4

    /// Butt wiggle: body bent forward, rolling side to side with the head counter-swinging and feet stepping.
    static func wiggle(_ p: inout ReactionPose, _ w: Double, _ t: Double, mag: Double, hz: Double, ph0: Double = 0) {
        guard w > 0.001 else { return }
        let x = 2 * DD.pi * hz * t + ph0
        p.rootRoll += 0.16 * mag * w * sin(x)
        p.rootX += 0.06 * mag * w * sin(x - 0.5)                  // hips swing a hair behind the roll
        p.bodyLean += 0.2 * w
        p.headRoll -= 0.22 * mag * w * sin(x - 0.6)               // head counter-swings
        p.headPitch -= 0.1 * w
        p.rootY += 0.025 * mag * w * abs(sin(x))
        p.squash += 0.04 * mag * w * sin(2 * x)
        p.flipperRaiseL += 0.8 * w + 0.35 * mag * w * sin(x - 1.0)
        p.flipperRaiseR += 0.8 * w - 0.35 * mag * w * sin(x - 1.0)
        p.feetLiftL += 0.04 * w * max(0, sin(x)); p.feetLiftR += 0.04 * w * max(0, -sin(x))
        p.happyEyes = max(p.happyEyes, 0.7 * w)
    }

    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let a = DD.on(t, duration, 0.3)
        DD.face(&p, a * 0.6, yaw: 0.25)
        let hz = 2.6

        if him {
            // 0.2 - 0.7 anticipation (hip cock back), 0.7 - 2.6 wiggle for her, a loud "pfft" at 2.5 startles him,
            // 2.7 - 3.6 hyped-up double time, 3.9 - 4.6 synchronized wiggle, finish with heart pose
            let ant = Ease.bump(t, 0.15, 0.55, 0.6, 0.75)
            p.squash -= 0.1 * ant; p.bodyLean -= 0.1 * ant; p.flipperRaiseL += 0.5 * ant; p.flipperRaiseR += 0.5 * ant
            p.headRoll += 0.15 * ant
            let w1 = Ease.bump(t, 0.7, 0.9, 2.5, 2.75)
            wiggle(&p, w1, t, mag: 1.0, hz: hz)
            // checks on her: head pops up between wiggles, hopeful eyes
            let peek = DD.hit(t, 1.7, up: 0.1, down: 0.2)
            p.headPitch += 0.2 * peek; p.headYaw += 0.3 * peek; p.eyeOpen += 0.12 * peek
            // startled pop at her giggle
            let sur = DD.hit(t, 2.75, up: 0.06, down: 0.3)
            p.rootY += 0.08 * sur; p.squash += 0.12 * sur; p.eyeOpen += 0.2 * sur
            // hyped wiggle
            let w2 = Ease.bump(t, 3.0, 3.2, 4.4, 4.7)
            wiggle(&p, w2, t, mag: 1.35, hz: hz * 1.15)
        } else {
            // HER: arms crossed look (flippers hugged to the body), tilt away, half lidded
            let cross = Ease.bump(t, 0.2, 0.7, 2.2, 2.55)
            p.flipperRaiseL -= 0.7 * cross; p.flipperRaiseR -= 0.7 * cross
            p.flipperSwingL += 0.9 * cross; p.flipperSwingR += 0.9 * cross
            p.headRoll += 0.3 * cross; p.headYaw -= 0.35 * cross; p.gazeX -= 0.6 * cross
            p.eyeOpen -= 0.45 * cross; p.bodyLean -= 0.03 * cross
            p.rootRoll += 0.03 * cross
            // slow disapproving breath and a tiny sniff of resistance at 1.6
            let sniff = DD.hit(t, 1.5, up: 0.08, down: 0.4)
            p.squash += 0.04 * sniff; p.headPitch += 0.1 * sniff
            // resistance cracks: the corner twitches (1.9 - 2.3) then she bursts at 2.5
            let twitch = Ease.bump(t, 1.9, 2.0, 2.4, 2.5)
            p.beakOpen += 0.05 * twitch * (0.5 + 0.5 * sin(2 * DD.pi * 7 * t))
            p.rootX += 0.01 * twitch * sin(2 * DD.pi * 9 * t)
            let burst = DD.hit(t, 2.55, up: 0.06, down: 0.35)
            p.rootY += 0.07 * burst; p.squash += 0.1 * burst
            let gig = Ease.bump(t, 2.5, 2.6, 3.4, 3.7)
            DD.giggle(&p, gig, t, rate: 7, mag: 1.4)
            p.flipperRaiseL += 0.5 * gig; p.flipperRaiseR += 0.5 * gig
            p.headYaw += 0.35 * Ease.smooth(t, 2.5, 3.0) * (1 - Ease.smooth(t, 3.7, 4.0)) // turns back to him
            // joins in with a bigger, bouncier wiggle
            let w2 = Ease.bump(t, 3.3, 3.55, 4.4, 4.7)
            wiggle(&p, w2, t, mag: 1.6, hz: hz * 1.15, ph0: 0.8)
            p.rootY += 0.04 * w2 * abs(sin(2 * DD.pi * hz * 1.15 * t / 2))
        }
        // final synchronized pose 4.7 - 5.9: heads together, inner flipper up, happy
        let fin = Ease.bump(t, 4.55, 4.95, 5.6, 6.1)
        let fring = DD.ring(t, 4.8, hz: 2.3, damp: 4)
        CosyKit.lean(&p, fin, roll: 0.08, shift: 0.07)
        p.rootX += 0.04 * fring
        p.headRoll -= 0.2 * fin + 0.08 * fring
        p.flipperRaiseL += 1.7 * fin
        p.happyEyes = max(p.happyEyes, fin)
        p.squash += 0.04 * DD.hit(t, 4.85, up: 0.1, down: 0.2)
        p.rootY += 0.05 * DD.hit(t, 4.85, up: 0.15, down: 0.25)

        // sprites
        if him {
            CosyKit.rise(&s, .note, t: t, t0: 0.9, t1: 2.4, n: 4, life: 1.0, x: 0.0, spread: 0.35, y0: 1.9, dy: 0.6, size: 0.24, seed: 61)
            CosyKit.rise(&s, .sparkle, t: t, t0: 3.1, t1: 4.2, n: 5, life: 0.7, x: 0.0, spread: 0.4, y0: 1.2, dy: 0.5, size: 0.2, seed: 62)
        } else {
            DD.pop(&s, .ellipsis, t: t, t0: 0.9, t1: 2.2, x: 0.05, y: 2.05, size: 0.4, rise: 0.0)
            DD.pop(&s, .sweatDrop, t: t, t0: 1.4, t1: 2.2, x: 0.3, y: 1.9, size: 0.2, rise: -0.1)
            CosyKit.rise(&s, .note, t: t, t0: 2.6, t1: 3.4, n: 4, life: 0.9, x: 0.0, spread: 0.35, y0: 1.9, dy: 0.6, size: 0.24, seed: 63)
            CosyKit.rise(&s, .sparkle, t: t, t0: 3.5, t1: 4.2, n: 4, life: 0.7, x: 0.0, spread: 0.4, y0: 1.2, dy: 0.5, size: 0.2, seed: 64)
        }
        DD.pop(&s, .heart, t: t, t0: 4.85, t1: 6.2, x: DD.mid, y: 2.7, size: 0.75, rise: 0.12)
        CosyKit.rise(&s, .heart, t: t, t0: 5.0, t1: 5.7, n: 5, life: 1.0, x: DD.mid, spread: 0.45, y0: 2.2, dy: 0.7, size: 0.2, seed: 65)
        DD.burst(&s, .sparkle, t: t, t0: 4.9, life: 0.8, n: 7, x: DD.mid, y: 2.7, radius: 0.8, size: 0.22, seed: 66)
        p.sprites = s
        return p
    }
}
