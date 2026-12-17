import Foundation
import simd

// Clips for scenes W1-W16 and E11-E22 (cozy and extras), plus the general hug pair (couple-hug, couple-forgive).
// Clip contract: see Pet/CoupleEpisode.swift. Each clip is a PetReaction written for the partner on the SCREEN RIGHT and
// must be listed here TOGETHER with its `Mirrored<...>` twin. Part 2 and 3 live in CoupleClipsCosyB / CoupleClipsCosyC.

/// Shared tools for the cozy clips (namespaced so nothing clashes with other authors' files).
enum CosyKit {
    /// x of the point halfway between the two penguins, seen from the pet whose partner stands on its right.
    static let mid = 0.75

    static func on(_ t: Double, _ d: Double, _ ramp: Double = 0.45) -> Double { Ease.bump(t, 0, ramp, d - ramp, d) }

    /// Face the partner (screen right in the right-partner frame).
    static func toward(_ p: inout ReactionPose, _ a: Double, yaw: Double = 0.4) {
        p.rootYaw += yaw * a; p.headYaw += 0.3 * a; p.gazeX += 0.55 * a
    }

    /// Lean the body toward the partner (negative roll = top tips to the right).
    static func lean(_ p: inout ReactionPose, _ a: Double, roll: Double = 0.07, shift: Double = 0.1) {
        p.rootRoll -= roll * a; p.rootX += shift * a; p.headRoll -= 0.15 * a
    }

    static func spr(_ k: SpriteKind, _ a: SpriteAnchor = .root, x: Double, y: Double, z: Double = 0.9, size: Double,
                    alpha: Double = 1, rot: Double = 0, tint: SIMD3<Double> = SIMD3(1, 1, 1), front: Bool = true,
                    flip: Bool = false) -> ReactionSprite {
        ReactionSprite(kind: k, anchor: a, x: x, y: y, z: z, size: size, rotation: rot, alpha: alpha, tint: tint,
                       flipX: flip, front: front)
    }

    /// A stream of particles that spawn between t0 and t1, live `life` seconds and rise `dy`.
    static func rise(_ s: inout [ReactionSprite], _ kind: SpriteKind, t: Double, t0: Double, t1: Double, n: Int,
                     life: Double, anchor: SpriteAnchor = .root, x: Double, spread: Double, y0: Double, dy: Double,
                     size: Double, seed: Int, z: Double = 0.9, tint: SIMD3<Double> = SIMD3(1, 1, 1), gain: Double = 1) {
        for i in 0..<n {
            let start = t0 + (t1 - t0) * Double(i) / Double(max(1, n))
            let u = (t - start) / life
            guard u > 0, u < 1 else { continue }
            let fade = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.6, 1)) * gain
            let wx = x + spread * Hash.signed(seed + i * 5 + 1) + 0.08 * sin(u * 6 + Double(i))
            let sz = size * (0.75 + 0.5 * Hash.unit(seed + i * 5 + 2))
            s.append(spr(kind, anchor, x: wx, y: y0 + dy * u, z: z, size: sz, alpha: fade, rot: 0.3 * Hash.signed(seed + i * 5 + 3), tint: tint))
        }
    }

    /// Falling flakes or drops around the pet (looping).
    static func fall(_ s: inout [ReactionSprite], _ kind: SpriteKind, t: Double, n: Int, a: Double, life: Double,
                     x: Double, spread: Double, top: Double, size: Double, seed: Int, drift: Double = 0.2) {
        guard a > 0.01 else { return }
        for i in 0..<n {
            let h = Hash.unit(seed + i * 3)
            let u = ((t / life) + h).truncatingRemainder(dividingBy: 1)
            let wx = x + spread * Hash.signed(seed + i * 3 + 1) + drift * sin(u * 7 + Double(i))
            s.append(spr(kind, .root, x: wx, y: top * (1 - u) + 0.05, z: 0.4 + 0.8 * Hash.unit(seed + i * 3 + 2), size: size * (0.7 + 0.6 * h),
                         alpha: a * Ease.smooth(u, 0, 0.1) * (1 - Ease.smooth(u, 0.9, 1))))
        }
    }

    static func pulse(_ t: Double, _ c: Double, _ w: Double = 0.3) -> Double {
        Ease.smooth(t, c - 0.12, c) * (1 - Ease.smooth(t, c, c + w))
    }

    static func pair<R: PetReaction>(_ r: R.Type) -> [any PetReaction.Type] { [R.self, Mirrored<R>.self] }
    static func duo<S: CosyDuo>(_ s: S.Type) -> [any PetReaction.Type] {
        [Duo<S, CosyHim>.self, Mirrored<Duo<S, CosyHim>>.self, Duo<S, CosyHer>.self, Mirrored<Duo<S, CosyHer>>.self]
    }
}

/// A scene with a different pose for him and for her; clips are "<base>-him" / "<base>-her".
protocol CosyDuo {
    static var base: String { get }
    static var title: String { get }
    static var duration: Double { get }
    static var walks: Bool { get }
    static func pose(him: Bool, t: Double) -> ReactionPose
}
extension CosyDuo { static var walks: Bool { false } }
protocol CosySide { static var isHim: Bool { get }; static var suffix: String { get } }
enum CosyHim: CosySide { static let isHim = true; static let suffix = "-him" }
enum CosyHer: CosySide { static let isHim = false; static let suffix = "-her" }

enum Duo<S: CosyDuo, Side: CosySide>: PetReaction {
    static var name: String { S.base + Side.suffix }
    static var title: String { S.title + (Side.isHim ? " (him)" : " (her)") }
    static var duration: Double { S.duration }
    static var staysStill: Bool { !S.walks }
    static func pose(at t: Double) -> ReactionPose { S.pose(him: Side.isHim, t: t) }
}

enum CoupleClipsCosy {
    static let all: [any PetReaction.Type] =
        CosyKit.pair(CoupleHugReaction.self) + CosyKit.pair(CoupleForgiveReaction.self)
        + CosyKit.pair(CosySunsetReaction.self) + CosyKit.duo(CosyDanceLead.self) + CosyKit.pair(CosyScarfReaction.self)
        + CosyKit.duo(CosyHeartSnow.self) + CosyKit.duo(CosyPiggyback.self) + CosyKit.duo(CosyBlanketTug.self)
        + CosyKit.duo(CosyCocoa.self) + CosyKit.duo(CosyUmbrella.self)
        + CoupleClipsCosyB.all + CoupleClipsCosyC.all
}

// MARK: - general hug and forgive

/// Strong lean in, both flippers wrap around the partner, happy eyes, hearts. Symmetric.
enum CoupleHugReaction: PetReaction {
    static let name = "couple-hug"
    static let title = "Couple: hug"
    static let duration = 4.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.7)
        let hold = Ease.bump(t, 0.5, 1.1, 3.6, 4.3)
        CosyKit.toward(&p, a, yaw: 0.5)
        p.rootX = 0.3 * hold
        p.rootRoll = -0.1 * hold
        p.bodyLean = 0.06 * hold
        p.headRoll = -0.3 * hold
        p.headPitch = 0.08 * hold
        p.happyEyes = Ease.bump(t, 0.7, 1.1, 3.6, 4.2)
        p.flipperRaiseL = -0.9 * hold + 0.25 * Ease.bump(t, 0.1, 0.3, 0.4, 0.6)
        p.flipperRaiseR = -0.6 * hold
        p.flipperSwingL = 0.9 * hold
        p.flipperSwingR = 0.7 * hold
        let beat = CosyKit.pulse(t, 1.6) + CosyKit.pulse(t, 2.2) + CosyKit.pulse(t, 2.8)
        p.squash = 0.05 * beat - 0.03 * hold
        var s: [ReactionSprite] = []
        CosyKit.rise(&s, .heart, t: t, t0: 1.0, t1: 3.6, n: 7, life: 1.4, x: CosyKit.mid, spread: 0.3, y0: 1.9, dy: 1.1, size: 0.3, seed: 11)
        let g = Ease.bump(t, 0.5, 1.3, 3.5, 4.4)
        s.append(CosyKit.spr(.glow, x: CosyKit.mid, y: 1.5, z: -0.3, size: 2.4, alpha: 0.35 * g, tint: SIMD3(1, 0.6, 0.75), front: false))
        p.sprites = s
        return p
    }
}

/// She forgives: a long breath, the stiff face melts, a heart pops up, then a hug. Symmetric.
enum CoupleForgiveReaction: PetReaction {
    static let name = "couple-forgive"
    static let title = "Couple: forgive"
    static let duration = 5.6
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        let soft = Ease.smooth(t, 0.6, 1.8)
        let hug = Ease.bump(t, 2.3, 3.0, 4.8, 5.5)
        CosyKit.toward(&p, a * soft, yaw: 0.45)
        p.eyeOpen = 1 - 0.15 * Ease.bump(t, 0.1, 0.4, 0.8, 1.3)
        p.headPitch = 0.1 * Ease.bump(t, 0.2, 0.6, 1.0, 1.6)
        p.squash = -0.03 * Ease.bump(t, 0.3, 0.7, 0.9, 1.4) + 0.04 * Ease.bump(t, 1.0, 1.2, 1.3, 1.6)
        p.happyEyes = Ease.bump(t, 1.6, 2.2, 4.8, 5.4)
        p.rootX = 0.28 * hug
        p.rootRoll = -0.09 * hug
        p.headRoll = -0.28 * hug
        p.flipperRaiseL = -0.85 * hug
        p.flipperRaiseR = -0.55 * hug
        p.flipperSwingL = 0.85 * hug
        p.flipperSwingR = 0.65 * hug
        var s: [ReactionSprite] = []
        let h = CosyKit.pulse(t, 1.7, 0.7)
        if h > 0.01 { s.append(CosyKit.spr(.heart, .head, x: 0.55, y: 0.5 + 0.4 * Ease.smooth(t, 1.4, 2.4), z: 0.6, size: 0.4 * (0.6 + 0.6 * h), alpha: min(1, h * 1.5))) }
        CosyKit.rise(&s, .heart, t: t, t0: 2.8, t1: 4.6, n: 5, life: 1.3, x: CosyKit.mid, spread: 0.3, y0: 1.9, dy: 1.0, size: 0.28, seed: 31)
        CosyKit.rise(&s, .sparkle, t: t, t0: 2.4, t1: 3.4, n: 3, life: 0.8, x: CosyKit.mid, spread: 0.4, y0: 1.6, dy: 0.5, size: 0.2, seed: 37)
        p.sprites = s
        return p
    }
}

// MARK: - W1 sunset

/// Standing side by side, leaning together, an orange glow behind them and a heart that slowly grows.
enum CosySunsetReaction: PetReaction {
    static let name = "cosy-sunset"
    static let title = "Cosy: sunset stand"
    static let duration = 7.0
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.8)
        let sway = Ease.wave(t, hz: 0.25)
        CosyKit.toward(&p, a, yaw: 0.2)
        CosyKit.lean(&p, a, roll: 0.05, shift: 0.08)
        p.rootRoll += 0.02 * a * sway
        p.eyeOpen = 1 - 0.12 * a
        p.happyEyes = Ease.bump(t, 1.4, 2.0, 5.6, 6.6)
        p.flipperRaiseL = 0.15 * a; p.flipperRaiseR = 0.15 * a
        p.headPitch = -0.05 * a
        var s: [ReactionSprite] = []
        let g = Ease.bump(t, 0.2, 1.8, 5.8, 7.0)
        s.append(CosyKit.spr(.glow, x: CosyKit.mid, y: 1.6, z: -0.5, size: 4.2, alpha: 0.55 * g * (0.9 + 0.1 * Ease.wave(t, hz: 0.5)), tint: SIMD3(1.0, 0.6, 0.3), front: false))
        s.append(CosyKit.spr(.glow, x: CosyKit.mid, y: 1.2, z: -0.4, size: 2.4, alpha: 0.3 * g, tint: SIMD3(1.0, 0.45, 0.35), front: false))
        let hg = Ease.smooth(t, 2.0, 4.6) * (1 - Ease.smooth(t, 5.9, 6.8))
        if hg > 0.01 {
            let beat = CosyKit.pulse(t, 4.8, 0.4) + CosyKit.pulse(t, 5.3, 0.4)
            s.append(CosyKit.spr(.heart, x: CosyKit.mid, y: 2.35 + 0.1 * hg, size: 0.55 * hg * (1 + 0.12 * beat), alpha: hg))
        }
        CosyKit.rise(&s, .sparkle, t: t, t0: 2.0, t1: 5.5, n: 6, life: 1.4, x: CosyKit.mid, spread: 0.7, y0: 1.8, dy: 0.8, size: 0.16, seed: 51)
        p.sprites = s
        return p
    }
}

// MARK: - W2 dance (she leads)

private func danceMove(_ t: Double, amp: Double, hz: Double, wild: Double) -> ReactionPose {
    var p = ReactionPose()
    let beat = Ease.wave(t, hz: hz)
    let bounce = abs(Ease.wave(t, hz: hz))
    p.rootRoll = 0.09 * amp * beat
    p.rootX = 0.07 * amp * beat
    p.rootY = 0.05 * amp * bounce
    p.squash = 0.04 * amp * (bounce - 0.5)
    p.headRoll = -0.12 * amp * beat
    p.flipperRaiseL = (0.6 + 0.3 * wild * beat) * amp
    p.flipperRaiseR = (0.5 - 0.3 * wild * beat) * amp
    p.flipperSwingL = 0.35 * amp * wild * Ease.wave(t, hz: hz, phase: 1.2)
    p.flipperSwingR = 0.3 * amp * wild * Ease.wave(t, hz: hz, phase: -0.6)
    p.feetLiftL = 0.05 * amp * max(0, beat)
    p.feetLiftR = 0.05 * amp * max(0, -beat)
    p.happyEyes = 0.5 * amp
    return p
}

/// She steers with chin up and a confident sway; he follows a beat behind and a bit clumsily.
enum CosyDanceLead: CosyDuo {
    static let base = "cosy-dance"
    static let title = "Cosy: dance (she leads)"
    static let duration = 8.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let a = CosyKit.on(t, duration, 0.7)
        var p: ReactionPose
        if him {
            let tt = t - 0.3
            p = danceMove(tt, amp: a * 1.15, hz: 1.0, wild: 1.0)
            let slip = CosyKit.pulse(t, 4.2, 0.5)
            p.rootRoll += 0.12 * slip; p.squash += 0.05 * slip; p.eyeOpen = 1 + 0.15 * slip
            p.beakOpen = 0.05 * a
            CosyKit.toward(&p, a * 0.7, yaw: 0.35)
        } else {
            p = danceMove(t, amp: a, hz: 1.0, wild: 0.8)
            p.headPitch = -0.12 * a
            p.rootYaw = 0.25 * a * Ease.wave(t, hz: 0.5)
            p.flipperRaiseL = 0.9 * a
            p.flipperSwingL = 0.3 * a
            CosyKit.toward(&p, a * 0.5, yaw: 0.3)
            let spin = Ease.bump(t, 5.2, 5.4, 6.4, 6.7)
            p.rootYaw += 0.5 * spin * Ease.wave(t, hz: 2.5)
            p.rootY += 0.08 * spin
        }
        var s: [ReactionSprite] = []
        if !him {
            CosyKit.rise(&s, .note, t: t, t0: 0.8, t1: 7.0, n: 9, life: 1.8, x: CosyKit.mid, spread: 0.5, y0: 2.0, dy: 1.0, size: 0.3, seed: 71, gain: a)
        } else {
            CosyKit.rise(&s, .sparkle, t: t, t0: 3.0, t1: 6.0, n: 4, life: 1.0, anchor: .head, x: 0.4, spread: 0.3, y0: 0.2, dy: 0.5, size: 0.18, seed: 77)
        }
        p.sprites = s
        return p
    }
}

// MARK: - W3 shared scarf in snow

/// Both wrapped in one big scarf while snow drifts down; first a little shiver, then warm and happy.
enum CosyScarfReaction: PetReaction {
    static let name = "cosy-scarf"
    static let title = "Cosy: shared scarf"
    static let duration = 7.5
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.7)
        let cold = Ease.bump(t, 0.2, 0.6, 1.4, 2.0)
        let warm = Ease.smooth(t, 1.8, 3.0)
        CosyKit.toward(&p, a * warm, yaw: 0.25)
        CosyKit.lean(&p, a * warm, roll: 0.07, shift: 0.1)
        p.rootX += 0.012 * cold * Ease.wave(t, hz: 11)
        p.squash = -0.03 * cold
        p.flipperRaiseL = 0.2 * cold; p.flipperRaiseR = 0.2 * cold
        p.flipperSwingL = 0.5 * cold; p.flipperSwingR = 0.5 * cold
        p.happyEyes = Ease.bump(t, 2.5, 3.2, 6.4, 7.2)
        p.headRoll += 0.04 * a * Ease.wave(t, hz: 0.4)
        var s: [ReactionSprite] = []
        let sc = Ease.smooth(t, 0.8, 2.0) * (1 - Ease.smooth(t, 6.7, 7.4))
        if sc > 0.01 { s.append(CosyKit.spr(.bigScarf, x: CosyKit.mid, y: 1.4, z: 1.0, size: 1.7 * sc, alpha: sc)) }
        CosyKit.fall(&s, .snowflake, t: t, n: 12, a: a, life: 2.6, x: CosyKit.mid, spread: 1.7, top: 3.4, size: 0.15, seed: 90)
        if cold > 0.01 { s.append(CosyKit.spr(.shiverLines, .head, x: 0.0, y: 0.1, z: 0.8, size: 0.7, alpha: cold)) }
        CosyKit.rise(&s, .heart, t: t, t0: 3.4, t1: 6.0, n: 3, life: 1.5, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.9, size: 0.26, seed: 95)
        p.sprites = s
        return p
    }
}

// MARK: - W4 heart in the snow

/// He draws a heart in the snow with his foot while she watches; then she steps in and adds her initial.
enum CosyHeartSnow: CosyDuo {
    static let base = "cosy-heartsnow"
    static let title = "Cosy: heart in the snow"
    static let duration = 9.0
    /// Points of a heart outline, 0...1 along the path, in the ground area in front of the pair.
    private static func heartPoint(_ u: Double) -> (Double, Double) {
        let th = u * 2 * .pi
        let x = pow(sin(th), 3)
        let y = (13 * cos(th) - 5 * cos(2 * th) - 2 * cos(3 * th) - cos(4 * th)) / 16
        return (CosyKit.mid + 0.5 * x, 0.38 + 0.2 * y)
    }
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        var s: [ReactionSprite] = []
        let draw = Ease.bump(t, 0.8, 1.2, 5.0, 5.5)
        let prog = Ease.clamp01((t - 1.0) / 4.0)
        if him {
            p.bodyLean = 0.12 * draw
            p.headPitch = 0.2 * draw
            p.rootYaw = 0.35 * draw
            p.rootX = 0.1 * draw * Ease.wave(t, hz: 1.0)
            p.feetLiftR = 0.06 * draw * max(0, Ease.wave(t, hz: 2.0))
            p.feetRotR = -0.4 * draw * Ease.wave(t, hz: 2.0)
            p.flipperRaiseL = 0.3 * draw; p.flipperRaiseR = 0.3 * draw
            p.happyEyes = Ease.bump(t, 5.6, 6.0, 8.2, 8.9)
            p.squash = 0.05 * CosyKit.pulse(t, 6.3) 
            CosyKit.toward(&p, Ease.smooth(t, 5.5, 6.0) * a, yaw: 0.3)
            // footprints along the heart path
            let n = 22
            for i in 0..<n {
                let u = Double(i) / Double(n)
                guard prog > u else { continue }
                let (x, y) = heartPoint(u)
                s.append(CosyKit.spr(.footprints, x: x, y: y, z: 1.3, size: 0.14, alpha: 0.9 * Ease.smooth(prog - u, 0, 0.05), rot: 0.5 * Hash.signed(i)))
            }
        } else {
            let watch = Ease.bump(t, 0.6, 1.2, 4.6, 5.2)
            p.headPitch = 0.12 * watch
            p.headYaw = 0.25 * watch
            p.gazeX = 0.5 * watch
            p.rootYaw = 0.2 * watch
            p.flipperRaiseL = 0.3 * watch
            let imp = Ease.bump(t, 5.2, 5.6, 6.8, 7.2)   // she steps in and scribbles
            p.bodyLean = 0.1 * imp
            p.rootX = 0.2 * imp
            p.feetLiftL = 0.05 * imp * max(0, Ease.wave(t, hz: 2.5))
            p.feetRotL = -0.3 * imp * Ease.wave(t, hz: 2.5)
            p.headPitch += 0.18 * imp
            p.happyEyes = Ease.bump(t, 7.0, 7.4, 8.3, 8.9)
            CosyKit.toward(&p, Ease.smooth(t, 7.0, 7.6) * a, yaw: 0.3)
            p.squash += 0.05 * CosyKit.pulse(t, 7.4)
            let ini = Ease.smooth(t, 6.0, 7.0)
            if ini > 0.01 { s.append(CosyKit.spr(.sparkle, x: CosyKit.mid, y: 0.42, z: 1.4, size: 0.34 * ini, alpha: ini, rot: Double(ini) * 1.5)) }
            if Ease.smooth(t, 6.6, 7.4) > 0.01 {
                s.append(CosyKit.spr(.heart, x: CosyKit.mid, y: 0.4, z: 1.4, size: 0.22 * Ease.smooth(t, 6.6, 7.4), alpha: Ease.smooth(t, 6.6, 7.4)))
            }
        }
        let glow = Ease.bump(t, 5.4, 6.2, 8.2, 8.9)
        if him { CosyKit.rise(&s, .heart, t: t, t0: 6.0, t1: 8.0, n: 4, life: 1.2, x: CosyKit.mid, spread: 0.35, y0: 1.0, dy: 1.2, size: 0.26, seed: 112, gain: glow) }
        p.sprites = s
        return p
    }
}

// MARK: - W5 piggyback

/// She hops on his back; he carries her bobbing along (the walk itself is a walkTogether step), then she hops off.
enum CosyPiggyback: CosyDuo {
    static let base = "cosy-piggyback"
    static let title = "Cosy: piggyback"
    static let duration = 7.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.4)
        let up = Ease.smooth(t, 1.0, 1.6) * (1 - Ease.smooth(t, 5.4, 6.0))
        let ride = Ease.bump(t, 1.6, 2.0, 5.2, 5.6)
        let step = Ease.wave(t, hz: 2.2)
        var s: [ReactionSprite] = []
        if him {
            let crouch = Ease.bump(t, 0.5, 1.0, 1.6, 2.0) + Ease.bump(t, 5.0, 5.5, 5.8, 6.2)
            p.squash = -0.07 * crouch - 0.03 * up
            p.bodyLean = 0.09 * up + 0.05 * crouch
            p.rootRoll = 0.04 * up * step * 0.5
            p.rootY = 0.025 * ride * abs(step)
            p.feetLiftL = 0.05 * ride * max(0, step)
            p.feetLiftR = 0.05 * ride * max(0, -step)
            p.flipperRaiseL = 0.2 * up; p.flipperRaiseR = 0.2 * up
            p.flipperSwingL = -0.5 * up; p.flipperSwingR = -0.5 * up
            p.eyeOpen = 1 + 0.1 * crouch
            p.beakOpen = 0.05 * ride * max(0, step)
            p.headRoll = -0.1 * up
            p.happyEyes = Ease.bump(t, 6.0, 6.4, 6.7, 7.0)
            CosyKit.toward(&p, a * (1 - up), yaw: 0.3)
        } else {
            let jump = Ease.bump(t, 0.6, 1.0, 1.1, 1.5) + Ease.bump(t, 5.2, 5.6, 5.8, 6.2)
            p.rootY = 0.2 * jump + 0.09 * up
            p.rootX = 0.1 * jump
            p.rootRoll = 0.06 * up
            p.bodyLean = 0.1 * up
            p.headRoll = -0.2 * up
            p.happyEyes = Ease.bump(t, 1.3, 1.8, 6.0, 6.8)
            p.flipperRaiseL = -0.7 * up + 0.7 * jump
            p.flipperRaiseR = -0.5 * up + 0.7 * jump
            p.flipperSwingL = 0.6 * up
            p.flipperSwingR = 0.5 * up
            p.feetLiftL = 0.08 * up; p.feetLiftR = 0.08 * up
            p.beakOpen = 0.08 * ride * max(0, Ease.wave(t, hz: 0.9))
            CosyKit.toward(&p, a, yaw: 0.35)
            CosyKit.rise(&s, .heart, t: t, t0: 2.2, t1: 5.0, n: 4, life: 1.3, anchor: .head, x: 0.5, spread: 0.2, y0: 0.5, dy: 0.8, size: 0.24, seed: 130)
            CosyKit.rise(&s, .sparkle, t: t, t0: 0.9, t1: 1.6, n: 3, life: 0.6, x: 0.4, spread: 0.3, y0: 0.2, dy: 0.0, size: 0.18, seed: 133)
        }
        p.sprites = s
        return p
    }
}

// MARK: - W6 blanket tug

/// Sharing a blanket: he steals it all, she shivers, then yanks it back; they end up snuggled together.
enum CosyBlanketTug: CosyDuo {
    static let base = "cosy-blanket"
    static let title = "Cosy: blanket tug"
    static let duration = 10.0
    /// Blanket centre x (in his frame; her at +2 * mid) over time.
    private static func blanketX(_ t: Double) -> Double {
        let steal = Ease.smooth(t, 2.2, 3.0)
        let back = Ease.smooth(t, 5.0, 5.6)
        let share = Ease.smooth(t, 7.0, 7.8)
        var x = CosyKit.mid + (-0.25 - CosyKit.mid) * steal
        x += (1.9 - x) * back
        x += (CosyKit.mid - x) * share
        return x + 0.05 * Ease.bump(t, 5.0, 5.2, 5.6, 6.0) * Ease.wave(t, hz: 8)
    }
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        let cosy1 = Ease.bump(t, 0.5, 1.2, 2.0, 2.6)
        let cosy2 = Ease.bump(t, 7.2, 8.0, 9.2, 10.0)
        let steal = Ease.bump(t, 2.2, 2.8, 4.4, 5.0)
        let tug = Ease.bump(t, 4.8, 5.1, 5.8, 6.4)
        var s: [ReactionSprite] = []
        let bl = Ease.smooth(t, 0.4, 1.2) * (1 - Ease.smooth(t, 9.4, 10.0))
        if him {
            CosyKit.lean(&p, cosy1 + cosy2, roll: 0.05, shift: 0.08)
            p.happyEyes = max(Ease.bump(t, 0.7, 1.2, 2.0, 2.4), Ease.bump(t, 7.6, 8.2, 9.2, 9.9))
            p.rootX -= 0.06 * steal
            p.rootRoll += 0.05 * steal
            p.happyEyes = max(p.happyEyes, 0.8 * steal)
            p.beakOpen = 0.05 * steal
            p.flipperRaiseL = -0.7 * steal; p.flipperRaiseR = -0.7 * steal
            p.flipperSwingL = 0.5 * steal; p.flipperSwingR = 0.5 * steal
            // dragged by her yank
            p.rootX += 0.16 * tug; p.rootRoll -= 0.12 * tug; p.eyeOpen = 1 + 0.15 * tug
            p.squash += 0.05 * tug * Ease.wave(t, hz: 4)
            p.headYaw += 0.3 * tug
            s.append(CosyKit.spr(.blanket, x: blanketX(t), y: 1.05, z: 1.1, size: 1.9 * bl, alpha: bl))
            CosyKit.rise(&s, .heart, t: t, t0: 8.0, t1: 9.4, n: 3, life: 1.3, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.9, size: 0.26, seed: 150)
        } else {
            CosyKit.lean(&p, cosy1 + cosy2, roll: 0.05, shift: 0.08)
            CosyKit.toward(&p, a * 0.4, yaw: 0.25)
            p.happyEyes = max(Ease.bump(t, 0.7, 1.2, 2.0, 2.4), Ease.bump(t, 7.6, 8.2, 9.2, 9.9))
            let cold = Ease.bump(t, 3.0, 3.4, 4.5, 4.9)
            p.rootX += 0.012 * cold * Ease.wave(t, hz: 11)
            p.eyeOpen = 1 - 0.25 * cold
            p.headYaw += 0.35 * (steal - tug)
            p.gazeX += 0.6 * steal
            p.flipperRaiseL = 0.2 * cold; p.flipperRaiseR = 0.2 * cold
            p.flipperSwingL = 0.5 * cold; p.flipperSwingR = 0.5 * cold
            // yank: leans away to the right, flippers pull
            p.rootRoll += 0.15 * tug; p.rootX += 0.05 * tug
            p.flipperRaiseL += 0.8 * tug; p.flipperRaiseR += 0.8 * tug
            p.flipperSwingL += 0.5 * tug; p.flipperSwingR += 0.5 * tug
            p.beakOpen += 0.1 * tug
            p.eyeOpen -= 0.2 * tug
            if cold > 0.01 { s.append(CosyKit.spr(.shiverLines, .head, x: 0, y: 0.1, z: 0.8, size: 0.7, alpha: cold)) }
            if tug > 0.01 { s.append(CosyKit.spr(.angerMark, .head, x: 0.5, y: 0.6, z: 0.6, size: 0.3, alpha: tug)) }
            let smile = Ease.bump(t, 6.6, 7.2, 8.0, 8.4)
            p.happyEyes = max(p.happyEyes, smile)
        }
        p.sprites = s
        return p
    }
}

// MARK: - W7 hot cocoa

/// He stirs a mug of cocoa and offers it; she inspects, sips, gives a rare thumbs up, then they share it.
enum CosyCocoa: CosyDuo {
    static let base = "cosy-cocoa"
    static let title = "Cosy: hot cocoa"
    static let duration = 10.0
    private static func mugX(_ t: Double) -> Double {
        var x = 0.35
        x += (CosyKit.mid - x) * Ease.smooth(t, 2.4, 3.4)
        x += (1.15 - x) * Ease.smooth(t, 4.2, 5.0)
        x += (CosyKit.mid - x) * Ease.smooth(t, 6.8, 7.6)
        return x
    }
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let stir = Ease.bump(t, 0.3, 0.7, 2.2, 2.6)
        let offer = Ease.bump(t, 2.4, 3.2, 4.2, 4.8)
        let sip = Ease.bump(t, 4.6, 5.0, 5.7, 6.1)
        let thumbs = Ease.bump(t, 6.1, 6.5, 7.2, 7.6)
        let snug = Ease.bump(t, 7.4, 8.2, 9.2, 10.0)
        var s: [ReactionSprite] = []
        CosyKit.lean(&p, snug, roll: 0.05, shift: 0.08)
        p.happyEyes = max(Ease.bump(t, 7.8, 8.3, 9.2, 9.8), 0)
        if him {
            p.flipperRaiseL = 0.5 * stir - 0.35 * offer
            p.flipperSwingL = 0.5 * stir * Ease.wave(t, hz: 2.5) + 0.6 * offer
            p.flipperRaiseR = 0.4 * stir
            p.headPitch = 0.14 * stir
            p.bodyLean = 0.06 * offer
            CosyKit.toward(&p, offer + sip, yaw: 0.3)
            p.eyeOpen = 1 + 0.1 * sip
            p.squash = 0.04 * thumbs
            p.happyEyes = max(p.happyEyes, 0.9 * thumbs)
            let mx = mugX(t)
            let ms = Ease.smooth(t, 0.1, 0.5) * (1 - Ease.smooth(t, 9.4, 9.9))
            s.append(CosyKit.spr(.mug, x: mx, y: 1.0 + 0.1 * offer, z: 1.2, size: 0.55 * ms, alpha: ms))
            CosyKit.rise(&s, .steam, t: t, t0: 0.5, t1: 9.0, n: 12, life: 1.1, x: mx, spread: 0.05, y0: 1.35, dy: 0.6, size: 0.25, seed: 170, z: 1.2, gain: 0.8 * ms)
        } else {
            let look = Ease.bump(t, 2.8, 3.4, 4.4, 4.9)
            CosyKit.toward(&p, look + sip, yaw: 0.35)
            p.headPitch = 0.12 * look + 0.1 * Ease.bump(t, 3.4, 3.7, 4.2, 4.5) * Ease.wave(t, hz: 3)
            p.eyeOpen = 1 - 0.15 * look
            p.bodyLean = 0.05 * look
            p.beakOpen = 0.08 * sip
            p.headPitch -= 0.15 * sip
            p.squash = 0.03 * sip - 0.02 * look
            p.happyEyes = max(p.happyEyes, 0.9 * thumbs)
            p.flipperRaiseL = 1.35 * thumbs
            p.flipperSwingL = 0.1 * thumbs
            p.squash += 0.05 * thumbs
            if thumbs > 0.01 {
                s.append(CosyKit.spr(.sparkle, .head, x: 0.55, y: 0.9, z: 0.6, size: 0.3 * thumbs, alpha: thumbs, rot: 0.6))
            }
            CosyKit.rise(&s, .heart, t: t, t0: 7.8, t1: 9.0, n: 3, life: 1.2, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.8, size: 0.25, seed: 180)
        }
        p.sprites = s
        return p
    }
}

// MARK: - W8 one umbrella

/// Rain: she holds the umbrella over herself while he gets wet and sad, then she finally shares.
enum CosyUmbrella: CosyDuo {
    static let base = "cosy-umbrella"
    static let title = "Cosy: one umbrella"
    static let duration = 9.5
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let share = Ease.smooth(t, 5.0, 6.0)
        let sad = Ease.bump(t, 0.6, 1.2, 4.6, 5.6)
        let snug = Ease.bump(t, 6.0, 6.8, 8.6, 9.5)
        var s: [ReactionSprite] = []
        CosyKit.lean(&p, snug, roll: 0.05, shift: 0.08)
        if him {
            p.headPitch = 0.22 * sad
            p.eyeOpen = 1 - 0.2 * sad
            p.squash = -0.04 * sad
            p.flipperRaiseL = -0.05 * sad; p.flipperRaiseR = -0.05 * sad
            let shake = Ease.bump(t, 2.8, 3.0, 3.6, 3.9) * Ease.wave(t, hz: 8)
            p.rootRoll += 0.08 * shake
            p.headRoll += 0.2 * shake
            p.happyEyes = Ease.bump(t, 6.3, 6.9, 8.8, 9.4)
            p.gazeX += 0.5 * (1 - share) * sad
            CosyKit.fall(&s, .raindrop, t: t, n: 12, a: a * (1 - 0.8 * share), life: 0.7, x: 0, spread: 0.9, top: 3.4, size: 0.2, seed: 200, drift: 0.02)
            if sad > 0.01 { s.append(CosyKit.spr(.sweatDrop, .head, x: 0.5, y: 0.6, z: 0.6, size: 0.25, alpha: 0.8 * sad)) }
        } else {
            // she is dry and smug, then glances at him, huffs, and slides the umbrella over
            let smug = Ease.bump(t, 0.6, 1.2, 3.4, 4.0)
            p.headPitch = -0.12 * smug
            p.rootRoll += 0.02 * smug * Ease.wave(t, hz: 0.8)
            let glance = Ease.bump(t, 3.6, 4.0, 4.8, 5.2)
            CosyKit.toward(&p, glance + snug, yaw: 0.3)
            p.eyeOpen = 1 - 0.1 * smug
            p.squash += 0.04 * CosyKit.pulse(t, 4.6)   // huff
            p.beakOpen = 0.05 * glance
            p.happyEyes = Ease.bump(t, 6.3, 6.9, 8.8, 9.4)
            let ux = 0.02 + (CosyKit.mid - 0.02) * share
            let us = Ease.smooth(t, 0.2, 0.7) * (1 - Ease.smooth(t, 9.0, 9.5))
            s.append(CosyKit.spr(.umbrella, x: ux, y: 3.0, z: 0.7, size: 1.5 * us * (1 + 0.15 * share), alpha: us, rot: -0.1 * share))
            CosyKit.fall(&s, .raindrop, t: t, n: 5, a: a * 0.35 * (1 - share), life: 0.7, x: 0, spread: 0.9, top: 3.4, size: 0.2, seed: 220, drift: 0.02)
            CosyKit.rise(&s, .heart, t: t, t0: 6.6, t1: 8.4, n: 3, life: 1.2, x: CosyKit.mid, spread: 0.2, y0: 1.8, dy: 0.8, size: 0.24, seed: 230)
        }
        p.sprites = s
        return p
    }
}
