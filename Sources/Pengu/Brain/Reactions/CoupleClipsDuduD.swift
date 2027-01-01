import Foundation
import simd

/// Dudu-Bubu style cute couple scenes, batch D (rebuilt on BeatKit / ContactKit, docs/COUPLE_DUDU_PLAN.md D13 to D16).
/// Every scene is a CosyDuo (him / her), written for the partner standing on the screen right.
enum CoupleClipsDuduD {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(DDHeartPopDance.self) + CosyKit.duo(DDTickleGiggle.self)
        + CosyKit.duo(DDFistBumpHeart.self) + CosyKit.duo(DDShyWiggle.self)
}

/// Small helpers shared by batch D (the heavy lifting is BeatKit and ContactKit).
enum DD {
    static let mid = CosyKit.mid
    static let pi = Double.pi

    static func ramp(_ t: Double, _ a: Double, _ b: Double) -> Double { BeatKit.ramp(t, a, b) }
    /// 0 -> 1 on [a, b], hold, 1 -> 0 on [c, d].
    static func env(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { ramp(t, a, b) * (1 - ramp(t, c, d)) }
    /// A quick jab: rises over `up`, falls over `down`, peak 1 exactly at c.
    static func jab(_ t: Double, _ c: Double, up: Double = 0.06, down: Double = 0.16) -> Double { ramp(t, c - up, c) * (1 - ramp(t, c, c + down)) }
    /// Eye blink dip centred at c (1 = closed).
    static func blink(_ t: Double, _ c: Double, w: Double = 0.11) -> Double { BeatKit.pulse(t, at: c - w / 2, width: w) }

    static func spr(_ k: SpriteKind, x: Double, y: Double, size: Double, alpha: Double = 1, rot: Double = 0,
                    tint: SIMD3<Double> = SIMD3(1, 1, 1), z: Double = 0.9) -> ReactionSprite {
        CosyKit.spr(k, x: x, y: y, z: z, size: size, alpha: alpha, rot: rot, tint: tint)
    }

    /// A sprite that pops in with overshoot at t0, holds and fades by t1.
    static func pop(_ s: inout [ReactionSprite], _ k: SpriteKind, t: Double, t0: Double, t1: Double, x: Double, y: Double,
                    size: Double, rot: Double = 0, rise: Double = 0.1, z: Double = 0.95) {
        guard t > t0, t < t1 else { return }
        let sc = BeatKit.overshoot(t, t0, t0 + 0.2, c: 2.4)
        let fade = 1 - ramp(t, t1 - 0.25, t1)
        s.append(spr(k, x: x, y: y + rise * ramp(t, t0, t1), size: size * sc, alpha: fade, rot: rot, z: z))
    }

    /// Face the partner with the whole body (real rootYaw, 0.5 ... 1.2).
    static func turn(_ p: inout ReactionPose, _ a: Double, yaw: Double = 0.7) {
        p = p.adding(ContactKit.turnToward(a, yaw: yaw))
    }

    // Face beats, amount 0...1.
    static func angry(_ p: inout ReactionPose, _ a: Double, _ v: Double = 0.9) { p.browL += v * a; p.browR += v * a; p.headPitch += 0.05 * a }
    static func shock(_ p: inout ReactionPose, _ a: Double) { p.browLift += 0.8 * a; p.eyeOpen *= 1 + 0.2 * a; p.beakOpen += 0.1 * a }
    static func squeeze(_ p: inout ReactionPose, _ a: Double) { p.squeeze = max(p.squeeze, a) }
    static func tongue(_ p: inout ReactionPose, _ a: Double) { p.tongue = max(p.tongue, a); p.beakOpen += 0.12 * a }

    /// Giggle shake: fast small body shakes, open beak, closed happy eyes.
    static func giggle(_ p: inout ReactionPose, _ a: Double, _ t: Double, rate: Double = 7, mag: Double = 1) {
        guard a > 0.001 else { return }
        p.rootRoll += 0.07 * mag * a * sin(2 * pi * rate * t)
        p.rootX += 0.02 * mag * a * sin(2 * pi * rate * 1.3 * t + 1)
        p.headRoll += 0.14 * mag * a * sin(2 * pi * rate * 0.9 * t + 0.6)
        p.squash += 0.04 * mag * a * sin(2 * pi * rate * 2 * t)
        p.happyEyes = max(p.happyEyes, a)
        p.beakOpen += 0.14 * a * (0.55 + 0.45 * sin(2 * pi * rate * 1.1 * t))
    }
}

// MARK: - D13 heart pop dance

/// Both bop to a 0.4 s beat (she leads, he is 0.1 s late, flipper waves mirror each other), she shoulder-bumps him
/// (hit-stop), he is knocked and bumps back harder, then both crouch, pop and lean into a heart made of their bodies
/// (inner flippers meeting overhead), hold, double blink, release.
enum DDHeartPopDance: CosyDuo {
    static let base = "dudu-heart-pop-dance"
    static let title = "Dudu: heart pop dance"
    static let hits: [(at: Double, stop: Double)] = [(1.3, 0.08)]
    static let duration = 3.4 + BeatKit.totalStop(hits)

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let lag = him ? 0.1 : 0.0
        let uu = u - lag

        // look at each other all the way through
        DD.turn(&p, DD.env(u, 0.0, 0.3, 3.0, 3.4) * 0.5, yaw: 0.5)

        // anticipation squat, then bops on the 0.4 s beat
        let ant = BeatKit.pulse(u, at: 0.0, width: 0.26)
        p.squash -= 0.12 * ant; p.flipperRaiseL -= 0.2 * ant; p.flipperRaiseR -= 0.2 * ant
        let win = DD.env(u, 0.18, 0.3, 1.0, 1.14)
        if win > 0.001 {
            let amp = him ? 0.85 : 1.2
            let ph = (uu - 0.2) / 0.4
            let f = ph - floor(ph)
            let up = sin(DD.pi * f)
            let land = BeatKit.wobble(f, at: 0, hz: 2.5, damp: 5)
            p.rootY += 0.1 * amp * win * up
            p.squash += amp * win * (0.1 * up - 0.06 * max(0, -land))
            p.rootRoll -= 0.07 * amp * win * sin(DD.pi * ph)           // sway toward / away
            p.headRoll += 0.2 * amp * win * sin(DD.pi * (ph + 0.2))
            let w1 = sin(DD.pi * (ph - 0.1))                           // alternating flipper waves (mirror-image on the other pet)
            p.flipperRaiseL += 1.2 * amp * win * max(0, w1)
            p.flipperRaiseR += 1.2 * amp * win * max(0, -w1)
            p.feetLiftL += 0.04 * win * max(0, sin(2 * DD.pi * ph)); p.feetLiftR += 0.04 * win * max(0, -sin(2 * DD.pi * ph))
            if him { DD.tongue(&p, win * max(0, sin(DD.pi * ph)) * 0.9) } else { p.happyEyes = max(p.happyEyes, 0.8 * win); p.beakOpen += 0.08 * win * up }
            p.blush = max(p.blush, 0.5 * win)
        }

        // bump 1 at 1.3 (she acts), he reacts at 1.4. bump 2 at 1.75 (he acts, harder), she reacts at 1.85
        if !him {
            let pull = max(0, -BeatKit.anticipate(u, at: 1.3, pull: 0.16, snap: 0.06))
            let hit = DD.env(u, 1.26, 1.3, 1.45, 1.75)
            p.rootX -= 0.1 * pull; p.rootRoll += 0.14 * pull; p.squash -= 0.1 * pull; DD.angry(&p, pull, 0.7)
            p = p.adding(ContactKit.bump(0.6 * hit))
            p.rootYaw += 0.45 * hit
            DD.tongue(&p, hit); p.browLift += 0.5 * hit
            p.inFront = DD.env(u, 1.1, 1.26, 1.6, 1.7) > 0.5 ? true : nil
            // knocked by his counter bump
            let kn = DD.env(u, 1.84, 1.9, 2.0, 2.3)
            let wob = BeatKit.wobble(u, at: 1.86, hz: 2.8, damp: 5)
            p.rootX -= 0.16 * kn; p.rootRoll += 0.3 * kn + 0.1 * wob; p.squash -= 0.12 * kn; p.rootYaw += 0.25 * kn
            DD.squeeze(&p, kn); p.beakOpen += 0.1 * kn
        } else {
            let kn = DD.env(u, 1.4, 1.44, 1.6, 1.9)
            let wob = BeatKit.wobble(u, at: 1.42, hz: 2.6, damp: 5)
            p.rootX -= 0.14 * kn; p.rootRoll += 0.26 * kn + 0.1 * wob; p.squash -= 0.1 * kn
            DD.shock(&p, kn); DD.squeeze(&p, kn * 0.6); p.headPitch += 0.12 * kn
            let pull = max(0, -BeatKit.anticipate(u, at: 1.75, pull: 0.16, snap: 0.06))
            let hit = DD.env(u, 1.72, 1.75, 1.9, 2.1)
            p.rootX -= 0.08 * pull; p.rootRoll += 0.14 * pull; p.squash -= 0.1 * pull; DD.angry(&p, pull, 1.0)
            p = p.adding(ContactKit.bump(0.7 * hit))
            p.rootYaw += 0.5 * hit
            DD.tongue(&p, hit); DD.angry(&p, hit * 0.5, 0.6)
            p.inFront = DD.env(u, 1.6, 1.72, 2.0, 2.1) > 0.5 ? true : nil
        }
        // contact puff, one star where the bodies meet (drawn by him)
        if him {
            let sp = (u - 1.3) / 0.5
            if sp > 0, sp < 1 {
                s.append(DD.spr(.hitStar, x: DD.mid, y: 0.95, size: 0.5 * BeatKit.overshoot(u, 1.3, 1.4, c: 2) * (1 - 0.3 * sp),
                                alpha: 1 - DD.ramp(sp, 0.4, 1)))
            }
        }

        // crouch (1.98 - 2.25), pop at 2.3 into the heart, hold, double blink, release
        let crouch = DD.env(u, 1.98, 2.15, 2.22, 2.3)
        p.squash -= 0.2 * crouch; p.rootY -= 0.03 * crouch
        p.flipperRaiseL -= 0.3 * crouch; p.flipperRaiseR -= 0.3 * crouch
        let jump = DD.jab(u, 2.36, up: 0.1, down: 0.22)
        p.rootY += 0.16 * jump; p.squash += 0.18 * jump
        let hf = DD.ramp(u, 2.28, 2.5) * (1 - DD.ramp(u, 2.95, 3.4))
        let hring = BeatKit.wobble(u, at: 2.4, hz: 2.4, damp: 5) * (1 - DD.ramp(u, 2.9, 3.2))
        // bodies lean together at the base, heads tip in, inner flipper arcs overhead to meet the partner's
        p.rootX += (him ? 0.14 : -0.22) * hf; p.rootRoll -= 0.28 * hf + 0.06 * hring; p.headRoll -= 0.3 * hf + 0.08 * hring
        p.rootYaw += 0.2 * hf
        p.flipperRaiseL += 1.9 * hf; p.flipperRaiseR += 1.9 * hf
        p.rootYaw -= 0.12 * hf
        p.blush = max(p.blush, 0.9 * hf); p.browLift += 0.4 * hf
        if hf > 0.3 { p.inFront = him ? false : true }
        let blinkAmt = max(DD.blink(u, 2.62), DD.blink(u, 2.82)) * hf
        p.eyeOpen *= 1 - 0.95 * blinkAmt
        if him {
            DD.pop(&s, .heartSmall, t: u, t0: 2.4, t1: 3.1, x: DD.mid, y: 3.1, size: 0.45, rise: 0.1)
        }
        p.sprites = s
        return p
    }
}

// MARK: - D14 tickle giggle

/// She sneaks in and pokes his side twice (hit-stop on the first), he startles and squirms, bolts one step away, she follows
/// a beat later, he turns and tickles back (hit-stop), she squeals, both bounce, then flop sideways laughing and recover.
enum DDTickleGiggle: CosyDuo {
    static let base = "dudu-tickle-giggle"
    static let title = "Dudu: tickle giggle"
    static let hits: [(at: Double, stop: Double)] = [(0.6, 0.08), (2.15, 0.08)]
    static let duration = 3.3 + BeatKit.totalStop(hits)

    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        var s: [ReactionSprite] = []
        let flop = DD.env(u, 2.95, 3.1, 3.1, 3.3)          // laughing flop at the end (recovers by 3.3)
        let fl = BeatKit.hold(u, 2.75, 3.0, ramp: 0.15) * (1 - DD.ramp(u, 3.0, 3.3))
        _ = flop

        if !him {
            // HER: sly sneak, anticipation, two pokes, chase a beat late, squeal when tickled, bounce, flop
            let sneak = DD.env(u, 0.0, 0.15, 0.4, 0.5)
            p.bodyLean -= 0.05 * sneak; p.flipperRaiseL += 0.5 * sneak; p.headRoll -= 0.15 * sneak
            DD.angry(&p, sneak, 0.9); p.happyEyes = max(p.happyEyes, 0.3 * sneak); DD.tongue(&p, sneak * 0.5)
            p.rootX += 0.14 * DD.ramp(u, 0.05, 0.42)
            p.feetLiftL += 0.05 * max(0, sin(2 * DD.pi * 3.5 * u)) * sneak
            p.feetLiftR += 0.05 * max(0, -sin(2 * DD.pi * 3.5 * u)) * sneak
            let pull = max(0, -BeatKit.anticipate(u, at: 0.6, pull: 0.14, snap: 0.05))
            p.rootX -= 0.06 * pull; p.flipperSwingL += 0.5 * pull; p.flipperRaiseL += 0.4 * pull; p.squash -= 0.06 * pull
            // two pokes: contact at 0.6 (stop) and 0.92
            let j1 = DD.env(u, 0.55, 0.6, 0.66, 0.78)
            let j2 = DD.jab(u, 0.92, up: 0.06, down: 0.2)
            let jk = max(j1, j2 * 0.9)
            p = p.adding(ContactKit.pokeSide(jk))
            p.rootYaw += 0.35 * jk
            DD.tongue(&p, jk * 0.8); DD.angry(&p, jk, 0.9)
            p.inFront = DD.env(u, 0.4, 0.55, 1.25, 1.4) > 0.5 ? true : nil
            // follow after he bolts at 1.4 (a beat late)
            let chase = DD.env(u, 1.5, 1.62, 1.95, 2.1)
            p.rootX += 0.4 * DD.ramp(u, 1.5, 1.85) * (1 - DD.ramp(u, 2.3, 2.9))
            let hp = abs(sin(2 * DD.pi * 3.3 * u)) * chase
            p.rootY += 0.06 * hp; p.squash += 0.04 * hp
            p.flipperRaiseL += 0.8 * chase; p.flipperRaiseR += 0.6 * chase; p.bodyLean += 0.07 * chase
            p.happyEyes = max(p.happyEyes, 0.6 * chase); DD.angry(&p, chase * 0.8, 0.7)
            // squeals when he tickles back (reacts 0.1 after 2.15)
            let sq = DD.env(u, 2.25, 2.3, 2.9, 3.05)
            DD.giggle(&p, sq, u, rate: 9, mag: 1.4); DD.squeeze(&p, sq)
            p.flipperRaiseL -= 0.5 * sq; p.flipperRaiseR += 0.5 * sq
            p.rootX -= 0.1 * sq
            p.rootYaw += 0.3 * sq
            p.browLift += 0.5 * sq
            p.rootY += 0.05 * sq * abs(sin(2 * DD.pi * 4 * u))
            p.tear = max(p.tear, 0.4 * sq)        // laughing tears
        } else {
            // HIM: oblivious, startled hop at the poke (reacts 0.1 late), squirm, bolt, evil grin, tickle back
            let obl = DD.env(u, 0.0, 0.2, 0.5, 0.62)
            p.headYaw -= 0.35 * obl; p.gazeX -= 0.5 * obl
            p.rootRoll += 0.04 * obl * sin(2 * DD.pi * 1.5 * u)
            p.rootYaw -= 0.25 * obl
            p.happyEyes = max(p.happyEyes, 0.25 * obl)
            let st = DD.jab(u, 0.72, up: 0.05, down: 0.25)
            p.rootY += 0.1 * st; p.squash += 0.14 * st; DD.shock(&p, st); p.rootYaw += 0.45 * st
            let sq = DD.env(u, 0.78, 0.86, 1.2, 1.35)
            DD.giggle(&p, sq, u, rate: 9.5, mag: 1.6); DD.squeeze(&p, sq)
            p.flipperRaiseL -= 0.5 * sq; p.flipperRaiseR -= 0.4 * sq
            p.rootX -= 0.05 * sq; p.rootRoll += 0.08 * sq; p.tear = max(p.tear, 0.3 * sq)
            // bolt: pull back, dash one step away at 1.4
            let wind = max(0, -BeatKit.anticipate(u, at: 1.4, pull: 0.14, snap: 0.05))
            p.bodyLean -= 0.1 * wind; p.squash -= 0.1 * wind; p.rootX += 0.04 * wind; DD.shock(&p, wind)
            let away = DD.ramp(u, 1.35, 1.55) * (1 - DD.ramp(u, 1.85, 2.15))
            p.rootX -= 0.5 * away
            p.rootYaw -= 0.6 * DD.env(u, 1.32, 1.45, 1.6, 1.8)
            let run = DD.env(u, 1.4, 1.5, 1.6, 1.7)
            p.rootY += 0.05 * abs(sin(2 * DD.pi * 4 * u)) * run; p.squash += 0.04 * run
            p.flipperRaiseL += 0.9 * run; p.flipperRaiseR += 0.9 * run
            p.bodyLean += 0.1 * run
            if u > 1.38, u < 1.85 {
                let k = (u - 1.38) / 0.47
                s.append(DD.spr(.dustPuff, x: 0.1 - 0.3 * k, y: 0.3, size: 0.5 * (0.6 + 0.6 * k), alpha: 0.9 * (1 - DD.ramp(k, 0.4, 1)), z: 0.6))
            }
            // turn and face her: evil brows, step back in, tickle at 2.15
            let evil = DD.env(u, 1.7, 1.85, 2.15, 2.2)
            p.squash -= 0.06 * evil; DD.angry(&p, evil, 1.0); p.headRoll -= 0.1 * evil
            p.rootYaw += 0.3 * evil
            let wind2 = max(0, -BeatKit.anticipate(u, at: 2.15, pull: 0.16, snap: 0.06))
            p.rootX -= 0.04 * wind2; p.squash -= 0.1 * wind2; p.flipperSwingL += 0.5 * wind2
            let tk = DD.env(u, 2.1, 2.15, 2.8, 2.95)
            let flurry = 0.7 + 0.3 * sin(2 * DD.pi * 7 * u)
            p = p.adding(ContactKit.pokeSide(tk * flurry))
            p.rootX += 0.22 * DD.ramp(u, 1.95, 2.15) * (1 - DD.ramp(u, 2.85, 3.1))
            DD.tongue(&p, tk); DD.angry(&p, tk * 0.6, 0.6)
            p.inFront = DD.env(u, 2.0, 2.05, 2.5, 2.55) > 0.5 ? true : nil
        }
        // both bounce, then flop sideways (away from each other) laughing, then recover
        let col = DD.env(u, 2.7, 2.8, 2.95, 3.05)
        if col > 0.001 {
            let ph = (u - 2.7) / 0.33
            p.rootY += (him ? 0.08 : 0.11) * col * abs(sin(DD.pi * ph)); p.squash += 0.05 * col * sin(2 * DD.pi * ph)
            p.flipperRaiseL += 0.8 * col * max(0, sin(DD.pi * ph)); p.flipperRaiseR += 0.8 * col * max(0, -sin(DD.pi * ph))
        }
        if fl > 0.001 {
            p.rootRoll += 0.48 * fl; p.rootX -= 0.1 * fl; p.rootY -= 0.04 * fl; p.squash -= 0.06 * fl
            p.happyEyes = max(p.happyEyes, fl); p.beakOpen += 0.1 * fl
            p.flipperRaiseL += 1.1 * fl; p.flipperRaiseR += 1.1 * fl
            p.rootRoll += 0.04 * fl * sin(2 * DD.pi * 9 * u)
            p.tear = max(p.tear, 0.5 * fl)
        }
        p.sprites = s
        return p
    }
}
