import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch D. Clips are pure functions of time; see CoupleReactions.swift for the pattern.
/// Every scene is a CosyDuo (him / her), written for the partner standing on the screen right.
enum CoupleClipsDuduD {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DDHeartPopDance.self) + CosyKit.duo(DDTickleGiggle.self)
        + CosyKit.duo(DDFistBumpHeart.self) + CosyKit.duo(DDShyWiggle.self)
}

/// Small animation toolkit for batch D.
enum DD {
    static let mid = CosyKit.mid
    static let pi = Double.pi

    /// Smooth pulse: rises over [c-up, c], falls over [c, c+down].
    static func hit(_ t: Double, _ c: Double, up: Double = 0.08, down: Double = 0.3) -> Double {
        Ease.smooth(t, c - up, c) * (1 - Ease.smooth(t, c, c + down))
    }
    /// Damped oscillation after t0 (starts at 0, overshoots, settles): follow-through.
    static func ring(_ t: Double, _ t0: Double, hz: Double = 2.2, damp: Double = 4.5) -> Double {
        guard t > t0 else { return 0 }
        let u = t - t0
        return exp(-damp * u) * sin(2 * pi * hz * u)
    }
    /// Value goes 0 -> 1 on [a, b] with a back-out overshoot.
    static func back(_ t: Double, _ a: Double, _ b: Double, over: Double = 1.7) -> Double {
        let x = Ease.clamp01((t - a) / (b - a)); let c = over
        let y = x - 1
        return 1 + (c + 1) * y * y * y + c * y * y
    }
    /// Bouncy 0->1->0 hop for a phase 0...1.
    static func hop(_ f: Double) -> Double { sin(pi * f) }
    /// Squash right after landing (phase f since landing).
    static func land(_ f: Double) -> Double { Ease.smooth(f, 0, 0.07) * exp(-f * 7) }
    static func frac(_ x: Double) -> Double { x - floor(x) }

    /// Stretched hop train: returns (height, squash) for beat phase `ph` (in beats, 1 beat = one hop).
    static func bounce(_ ph: Double, h: Double, s: Double) -> (y: Double, sq: Double) {
        let f = frac(ph)
        let up = hop(f)
        return (h * up, s * (0.6 * up - 1.5 * land(f)))
    }

    static func on(_ t: Double, _ d: Double, _ r: Double = 0.2) -> Double { Ease.bump(t, 0, r, d - r, d) }

    static func spr(_ k: SpriteKind, x: Double, y: Double, size: Double, alpha: Double = 1, rot: Double = 0,
                    tint: SIMD3<Double> = SIMD3(1, 1, 1), z: Double = 0.9) -> ReactionSprite {
        CosyKit.spr(k, x: x, y: y, z: z, size: size, alpha: alpha, rot: rot, tint: tint)
    }

    /// A pop sprite: scales in with overshoot at t0, holds, fades by t1.
    static func pop(_ s: inout [ReactionSprite], _ k: SpriteKind, t: Double, t0: Double, t1: Double, x: Double, y: Double,
                    size: Double, rot: Double = 0, rise: Double = 0.15, tint: SIMD3<Double> = SIMD3(1, 1, 1), z: Double = 0.95) {
        guard t > t0, t < t1 else { return }
        let sc = back(t, t0, t0 + 0.28, over: 2.4)
        let fade = 1 - Ease.smooth(t, t1 - 0.3, t1)
        let wob = 1 + 0.06 * sin((t - t0) * 14) * exp(-(t - t0) * 2)
        s.append(spr(k, x: x, y: y + rise * Ease.smooth(t, t0, t1), size: size * sc * wob, alpha: fade, rot: rot, tint: tint, z: z))
    }

    /// Radial burst of small sprites around a point.
    static func burst(_ s: inout [ReactionSprite], _ k: SpriteKind, t: Double, t0: Double, life: Double = 0.7, n: Int,
                      x: Double, y: Double, radius: Double, size: Double, seed: Int, tint: SIMD3<Double> = SIMD3(1, 1, 1)) {
        let u = (t - t0) / life
        guard u > 0, u < 1 else { return }
        for i in 0..<n {
            let a = 2 * pi * (Double(i) / Double(n)) + 0.6 * Hash.signed(seed + i)
            let r = radius * (0.6 + 0.5 * Hash.unit(seed + 40 + i)) * (1 - pow(1 - u, 3))
            s.append(spr(k, x: x + r * cos(a), y: y + r * sin(a) * 0.9, size: size * (1 - 0.5 * u) * (0.8 + 0.4 * Hash.unit(seed + 80 + i)),
                         alpha: 1 - Ease.smooth(u, 0.5, 1), rot: a, tint: tint))
        }
    }

    static let pink = SIMD3<Double>(1, 0.55, 0.7)

    /// Look at the partner.
    static func face(_ p: inout ReactionPose, _ a: Double, yaw: Double = 0.4) { CosyKit.toward(&p, a, yaw: yaw) }

    /// Giggle shake: fast small body shakes plus open beak.
    static func giggle(_ p: inout ReactionPose, _ a: Double, _ t: Double, rate: Double = 7, mag: Double = 1) {
        guard a > 0.001 else { return }
        p.rootRoll += 0.06 * mag * a * sin(2 * pi * rate * t)
        p.rootX += 0.02 * mag * a * sin(2 * pi * rate * 1.3 * t + 1)
        p.headRoll += 0.16 * mag * a * sin(2 * pi * rate * 0.9 * t + 0.6)
        p.squash += 0.04 * mag * a * sin(2 * pi * rate * 2 * t)
        p.happyEyes = max(p.happyEyes, a)
        p.beakOpen += 0.14 * a * (0.55 + 0.45 * sin(2 * pi * rate * 1.1 * t))
    }
}

// MARK: - 1. heart pop dance

/// Little synchronized dance: anticipation crouch, bops with alternating mirrored flipper waves, two hip bumps,
/// then a big squash-and-pop into a heart pose with a heart sprite and sparkles.
enum DDHeartPopDance: CosyDuo {
    static let base = "dudu-heart-pop-dance"
    static let title = "Dudu: heart pop dance"
    static let duration = 6.0

    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let amp = him ? 0.8 : 1.2          // she is bouncier, he is slower
        let lag = him ? 0.07 : 0.0
        let tt = t - lag
        let a = DD.on(t, duration, 0.3)
        DD.face(&p, a * 0.7, yaw: 0.3)

        // 0 - 0.6 anticipation: little crouch and a look
        let ant = Ease.bump(t, 0.05, 0.4, 0.5, 0.65)
        p.squash -= 0.1 * ant; p.rootY -= 0.02 * ant; p.bodyLean += 0.05 * ant

        // 0.65 - 2.65 bops (beat = 0.5 s)
        let win = Ease.bump(t, 0.6, 0.7, 2.6, 2.8)
        let ph = (tt - 0.65) / 0.5
        if win > 0.001 {
            let b = DD.bounce(ph, h: 0.085 * amp, s: 0.11 * amp)
            p.rootY += b.y * win; p.squash += b.sq * win
            p.rootRoll += 0.05 * amp * win * sin(DD.pi * ph)
            p.headRoll += 0.2 * amp * win * sin(DD.pi * (ph + 0.2))       // head leads
            // flippers wave in alternation, a touch late (follow-through)
            let w1 = sin(DD.pi * (ph - 0.12))
            p.flipperRaiseL += 1.0 * amp * win * max(0, w1)
            p.flipperRaiseR += 1.0 * amp * win * max(0, -w1)
            p.flipperSwingL += 0.35 * win * max(0, w1) * sin(2 * DD.pi * 3 * t)
            p.flipperSwingR += 0.35 * win * max(0, -w1) * sin(2 * DD.pi * 3 * t)
            p.feetLiftL += 0.04 * win * max(0, sin(2 * DD.pi * ph))
            p.feetLiftR += 0.04 * win * max(0, -sin(2 * DD.pi * ph))
            p.happyEyes = max(p.happyEyes, 0.6 * win)
        }

        // 2.8 - 3.9 two hip bumps toward each other: wind up away, whack, ring
        for (i, c) in [3.05, 3.6].enumerated() {
            let c = c + lag * 0.5
            let wind = Ease.bump(t, c - 0.3, c - 0.12, c - 0.1, c)
            let slam = DD.hit(t, c, up: 0.07, down: 0.25)
            let r = DD.ring(t, c, hz: 2.6, damp: 5)
            p.rootX += -0.05 * wind + 0.1 * slam + 0.03 * r
            p.rootRoll += (0.08 * wind - 0.13 * slam) * (1 + 0.1 * Double(i)) - 0.05 * r
            p.squash += -0.07 * wind - 0.09 * slam + 0.05 * r
            p.headRoll += 0.12 * wind - 0.2 * slam - 0.1 * r
            p.beakOpen += 0.08 * slam
            p.flipperRaiseL += 0.5 * slam; p.flipperRaiseR += 0.5 * slam
        }
        let bumpHappy = Ease.bump(t, 2.9, 3.0, 3.9, 4.0)
        p.happyEyes = max(p.happyEyes, 0.8 * bumpHappy * (him ? 0.9 : 1))
        // sparks at bumps
        var s: [ReactionSprite] = []
        for c in [3.05, 3.6] {
            DD.burst(&s, .sparkle, t: t, t0: c, life: 0.5, n: 4, x: DD.mid, y: 0.75, radius: 0.35, size: 0.2, seed: Int(c * 10))
        }

        // 4.0 - 4.4 crouch (anticipation), 4.4 pop up into the heart
        let crouch = Ease.bump(t, 3.95, 4.3, 4.35, 4.45)
        p.squash -= 0.17 * crouch; p.rootY -= 0.04 * crouch
        p.flipperRaiseL -= 0.4 * crouch; p.flipperRaiseR -= 0.4 * crouch
        let jump = DD.hit(t, 4.55, up: 0.18, down: 0.35)
        p.rootY += 0.16 * jump; p.squash += 0.16 * jump
        let f = Ease.bump(t, 4.35, 4.65, 5.35, 5.8)
        let fo = f + 0.12 * DD.ring(t, 4.55, hz: 2.3, damp: 4) * (t < 5.3 ? 1 : 0)
        p.rootX += 0.08 * fo
        p.rootRoll -= 0.11 * fo
        p.headRoll -= 0.32 * fo
        p.headPitch += 0.05 * f
        p.flipperRaiseL += 2.3 * fo; p.flipperSwingL += 0.4 * f
        p.flipperRaiseR += 0.15 * f
        p.happyEyes = max(p.happyEyes, f)
        // heart pop sprite and sparkle ring
        DD.pop(&s, .heart, t: t, t0: 4.55, t1: 5.8, x: DD.mid, y: 2.7, size: 0.8, rise: 0.12, z: 0.95)
        DD.burst(&s, .sparkle, t: t, t0: 4.6, life: 0.9, n: 8, x: DD.mid, y: 2.7, radius: 0.85, size: 0.24, seed: 71)
        CosyKit.rise(&s, .heart, t: t, t0: 4.7, t1: 5.2, n: 4, life: 1.0, x: DD.mid, spread: 0.45, y0: 2.2, dy: 0.7, size: 0.2, seed: 9)
        let g = Ease.bump(t, 4.5, 4.8, 5.3, 5.8)
        s.append(CosyKit.spr(.glow, x: DD.mid, y: 1.9, z: -0.3, size: 2.2, alpha: 0.4 * g, tint: DD.pink, front: false))
        p.sprites = s
        return p
    }
}

// MARK: - 2. tickle giggle

/// She sneaks over and tickles his side; he squirms and giggles, flees, she follows, he tickles back, both collapse in bounces.
enum DDTickleGiggle: CosyDuo {
    static let base = "dudu-tickle-giggle"
    static let title = "Dudu: tickle giggle"
    static let duration = 6.0

    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let a = DD.on(t, duration, 0.3)
        DD.face(&p, a * 0.7, yaw: 0.3)

        // phase windows
        let tickle1 = Ease.bump(t, 0.95, 1.1, 2.05, 2.2)     // she tickles him
        let flee = DD.hit(t, 2.55, up: 0.35, down: 0.5)      // he runs away (peak 2.55)
        let chase = Ease.bump(t, 2.3, 2.7, 3.2, 3.5)
        let tickle2 = Ease.bump(t, 3.4, 3.5, 4.25, 4.4)      // he tickles back
        let collapse = Ease.bump(t, 4.35, 4.6, 5.5, 5.95)
        let poke = 0.5 + 0.5 * sin(2 * DD.pi * 5 * t)

        if !him {
            // HER: sneaky anticipation, tiptoe in, tickle, chase, squirm, collapse
            let sneak = Ease.bump(t, 0.1, 0.4, 0.75, 1.0)
            p.bodyLean -= 0.08 * sneak; p.eyeOpen -= 0.25 * sneak
            p.headRoll -= 0.18 * sneak
            p.flipperRaiseL += 0.5 * sneak
            let step = abs(sin(2 * DD.pi * 3.5 * t)) * Ease.bump(t, 0.4, 0.55, 0.9, 1.0)
            p.rootY += 0.025 * step
            p.rootX += 0.2 * Ease.smooth(t, 0.45, 1.0)                // tiptoe in
            p.rootX += 0.25 * chase * 0 + 0.15 * Ease.smooth(t, 2.35, 2.9) * (1 - Ease.smooth(t, 3.4, 3.8))  // chase
            // tickling flipper: pokes at the side, body leans in
            p.flipperRaiseL += (0.55 + 0.25 * poke) * tickle1
            p.flipperSwingL += (0.5 + 0.5 * poke) * tickle1
            p.bodyLean += 0.08 * tickle1; p.rootRoll -= 0.05 * tickle1
            p.happyEyes = max(p.happyEyes, 0.7 * tickle1)
            p.beakOpen += 0.1 * tickle1 * (0.5 + 0.5 * sin(2 * DD.pi * 6 * t))
            p.rootY += 0.02 * tickle1 * sin(2 * DD.pi * 5 * t)
            // chasing: little hops, arms out, tongue-in-cheek grin
            let hopP = abs(sin(2 * DD.pi * 3.5 * t)) * chase
            p.rootY += 0.05 * hopP; p.flipperRaiseL += 0.7 * chase; p.flipperRaiseR += 0.5 * chase
            p.bodyLean += 0.06 * chase; p.happyEyes = max(p.happyEyes, 0.6 * chase)
            // he tickles her back: she squirms
            DD.giggle(&p, tickle2, t, rate: 8, mag: 1.3)
            p.flipperRaiseL -= 0.5 * tickle2; p.flipperRaiseR -= 0.3 * tickle2
            p.rootX += 0.05 * tickle2
            // when he tickles she squeals up
            p.rootY += 0.04 * tickle2 * abs(sin(2 * DD.pi * 4 * t))
        } else {
            // HIM: oblivious, then startled, squirms, flees, squirms, tickles back
            let oblivious = Ease.bump(t, 0.0, 0.3, 0.9, 1.0)
            p.headRoll += 0.08 * oblivious * sin(2 * DD.pi * 1.2 * t)
            let startle = DD.hit(t, 1.0, up: 0.05, down: 0.25)
            p.rootY += 0.07 * startle; p.squash += 0.1 * startle; p.eyeOpen += 0.15 * startle
            p.rootX -= 0.05 * startle
            // squirm and giggle while tickled
            DD.giggle(&p, tickle1, t, rate: 7.5, mag: 1.4)
            p.flipperRaiseR -= 0.3 * tickle1
            p.flipperRaiseL -= 0.4 * tickle1
            p.rootRoll += 0.04 * tickle1 * sin(2 * DD.pi * 1.7 * t)
            p.rootX -= 0.05 * Ease.smooth(t, 1.1, 2.0) * (1 - Ease.smooth(t, 2.2, 2.5))
            p.rootY += 0.03 * tickle1 * abs(sin(2 * DD.pi * 3.7 * t))
            // flee: anticipation lean back, then a scoot away with hops
            let wind = Ease.bump(t, 2.05, 2.25, 2.3, 2.4)
            p.rootX += 0.05 * wind; p.bodyLean -= 0.1 * wind; p.squash -= 0.07 * wind
            let run = Ease.smooth(t, 2.35, 2.85) * (1 - Ease.smooth(t, 3.0, 3.5))
            p.rootX -= 0.15 * run
            let hp = abs(sin(2 * DD.pi * 3.5 * t)) * Ease.bump(t, 2.35, 2.5, 2.95, 3.2)
            p.rootY += 0.06 * hp; p.squash += 0.04 * hp; p.bodyLean += 0.12 * flee
            p.flipperRaiseL += 0.9 * flee * (0.7 + 0.3 * sin(2 * DD.pi * 6 * t))
            p.flipperRaiseR += 0.9 * flee * (0.7 + 0.3 * sin(2 * DD.pi * 6 * t + 1.5))
            p.rootYaw -= 0.6 * flee; p.headYaw -= 0.2 * flee
            p.eyeOpen += 0.2 * flee
            p.happyEyes = max(p.happyEyes, 0.5 * (1 - flee) * Ease.bump(t, 2.5, 2.9, 3.3, 3.5))
            // caught, then turn the tables: step in, wind up, tickle
            let step = Ease.smooth(t, 3.2, 3.5) * (1 - Ease.smooth(t, 4.3, 4.6))
            p.rootX += 0.3 * step
            let evil = Ease.bump(t, 3.0, 3.25, 3.35, 3.45)
            p.squash -= 0.06 * evil; p.eyeOpen -= 0.2 * evil
            p.flipperRaiseL += (0.6 + 0.3 * poke) * tickle2
            p.flipperSwingL += (0.4 + 0.6 * poke) * tickle2
            p.bodyLean += 0.1 * tickle2
            p.happyEyes = max(p.happyEyes, 0.8 * tickle2)
            p.beakOpen += 0.12 * tickle2 * (0.5 + 0.5 * sin(2 * DD.pi * 6 * t))
        }
        // beat-aligned sprites
        // tickle hits: tiny sparkle pops on the poked side, "ha" notes and exclamations
        if tickle1 > 0.01 {
            let hp = Int((t - 0.95) * 5)
            let on1 = tickle1
            s.append(DD.spr(.sparkle, x: 0.55 + 0.1 * Hash.signed(hp), y: 0.8 + 0.1 * Hash.signed(hp + 9), size: 0.2 * on1, alpha: on1 * (0.4 + 0.6 * poke)))
        }
        CosyKit.rise(&s, .note, t: t, t0: 1.1, t1: 2.0, n: 5, life: 0.9, x: 0.0, spread: 0.35, y0: 1.9, dy: 0.6, size: 0.24, seed: 21)
        if tickle2 > 0.01 {
            let hp = Int((t - 3.4) * 5)
            s.append(DD.spr(.sparkle, x: 0.55 + 0.1 * Hash.signed(hp + 3), y: 0.8, size: 0.2 * tickle2, alpha: tickle2 * (0.4 + 0.6 * poke)))
        }
        CosyKit.rise(&s, .note, t: t, t0: 3.5, t1: 4.3, n: 4, life: 0.9, x: 1.5, spread: 0.3, y0: 1.9, dy: 0.6, size: 0.24, seed: 33)
        if him { DD.pop(&s, .exclamation, t: t, t0: 1.0, t1: 1.6, x: 0.0, y: 2.1, size: 0.4, rise: 0.05) }

        // both collapse into happy bouncing
        if collapse > 0.001 {
            let ph = (t - 4.4) / (him ? 0.42 : 0.36)
            let b = DD.bounce(ph, h: him ? 0.07 : 0.1, s: him ? 0.1 : 0.13)
            p.rootY += b.y * collapse; p.squash += b.sq * collapse
            p.rootRoll += (him ? -1 : 1) * 0.07 * collapse * sin(DD.pi * ph)
            p.headRoll += 0.2 * collapse * sin(DD.pi * (ph + 0.2))
            p.flipperRaiseL += 0.8 * collapse * max(0, sin(DD.pi * (ph - 0.1)))
            p.flipperRaiseR += 0.8 * collapse * max(0, -sin(DD.pi * (ph - 0.1)))
            p.happyEyes = max(p.happyEyes, collapse)
            p.beakOpen += 0.12 * collapse * (0.6 + 0.4 * sin(2 * DD.pi * 5 * t))
            CosyKit.lean(&p, collapse * 0.5, roll: 0.06, shift: 0.0)
            p.rootX += 0.0
        }
        CosyKit.rise(&s, .heart, t: t, t0: 4.7, t1: 5.5, n: 5, life: 1.2, x: DD.mid, spread: 0.4, y0: 1.8, dy: 0.8, size: 0.26, seed: 41)
        DD.burst(&s, .sparkle, t: t, t0: 4.45, life: 0.8, n: 6, x: DD.mid, y: 1.3, radius: 0.7, size: 0.2, seed: 5)
        p.sprites = s
        return p
    }
}
