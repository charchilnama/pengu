import Foundation

// Clips for scenes X1-X10 and B1-B13.
// Clip contract: see Pet/CoupleEpisode.swift. Each clip is a PetReaction written for the partner on the SCREEN RIGHT and
// must be listed here TOGETHER with its `Mirrored<...>` twin. The clips live in CoupleClipsGamesX.swift (slapstick)
// and CoupleClipsGamesB.swift (bossy); small shared helpers are in the `GK` kit below.
enum CoupleClipsGames {
    static let all: [any PetReaction.Type] = x + b

    private static func pair<R: PetReaction>(_ r: R.Type) -> [any PetReaction.Type] { [r, Mirrored<R>.self] }

    private static let x: [any PetReaction.Type] =
        pair(X1ShieldHim.self) + pair(X1ShieldHer.self) + pair(X1PillowHim.self) + pair(X1PillowHer.self)
        + pair(X2PanHim.self) + pair(X2PanHer.self)
        + pair(X3SnowHim.self) + pair(X3SnowHer.self)
        + pair(X4CannonHim.self) + pair(X4CannonHer.self)
        + pair(X5SlipHim.self) + pair(X5SlipHer.self)
        + pair(X6TugHim.self) + pair(X6TugHer.self)
        + pair(X7AnvilHim.self) + pair(X7AnvilHer.self)
        + pair(X8PieHim.self) + pair(X8PieHer.self)
        + pair(X9DoorHim.self) + pair(X9DoorHer.self)
        + pair(X10BoltHim.self) + pair(X10BoltHer.self)

    private static let b: [any PetReaction.Type] =
        pair(B1PointHim.self) + pair(B1PointHer.self) + pair(B1FishHim.self) + pair(B1FishHer.self)
        + pair(B2PhotoHim.self) + pair(B2PhotoHer.self)
        + pair(B3InspectHim.self) + pair(B3InspectHer.self)
        + pair(B4SendHim.self) + pair(B4SendHer.self) + pair(B4PeekHim.self) + pair(B4PeekHer.self)
        + pair(B4CallHim.self) + pair(B4CallHer.self)
        + pair(B5CommandHim.self) + pair(B5CommandHer.self)
        + pair(B6BagsHim.self) + pair(B6BagsHer.self)
        + pair(B7SnoreHim.self) + pair(B7SnoreHer.self)
        + pair(B8JealousHim.self) + pair(B8JealousHer.self)
        + pair(B9SilentHim.self) + pair(B9SilentHer.self)
        + pair(B10SelfieHim.self) + pair(B10SelfieHer.self)
        + pair(B11ThroneHim.self) + pair(B11ThroneHer.self)
        + pair(B12RulesHim.self) + pair(B12RulesHer.self)
        + pair(B13ClockHim.self) + pair(B13ClockHer.self)
}

/// Shared helpers for the games / bossy clips. Partner is on the +x side (screen right).
enum GK {
    typealias P = ReactionPose
    typealias S = ReactionSprite

    static func sp(_ k: SpriteKind, _ a: SpriteAnchor = .root, x: Double = 0, y: Double = 0, z: Double = 0.6,
                   size: Double = 0.5, rot: Double = 0, alpha: Double = 1, flip: Bool = false, back: Bool = false) -> S {
        var s = S(kind: k, anchor: a, x: x, y: y, z: z, size: size, rotation: rot, alpha: alpha)
        s.flipX = flip; s.front = !back
        return s
    }
    /// 0 -> 1 -> 0 window [a, b] with soft edges of `e` seconds.
    static func win(_ t: Double, _ a: Double, _ b: Double, _ e: Double = 0.12) -> Double {
        Ease.smooth(t, a, a + e) * (1 - Ease.smooth(t, b - e, b))
    }
    /// 0..1 progress of t across [a, b].
    static func prog(_ t: Double, _ a: Double, _ b: Double) -> Double { Ease.clamp01((t - a) / (b - a)) }
    static func lerp(_ a: Double, _ b: Double, _ u: Double) -> Double { a + (b - a) * u }
    /// A short hop (0...1) starting at `a` lasting `d`.
    static func hop(_ t: Double, _ a: Double, _ d: Double = 0.4) -> Double {
        let u = prog(t, a, a + d); return u > 0 && u < 1 ? sin(u * .pi) : 0
    }
    /// Overshooting pop-in 0 -> 1 (settles at 1) from a over d seconds.
    static func pop(_ t: Double, _ a: Double, _ d: Double = 0.25) -> Double {
        let u = prog(t, a, a + d); return u <= 0 ? 0 : (u >= 1 ? 1 : sin(u * .pi * 0.5) + 0.25 * sin(u * .pi))
    }
    /// Weapon swing curve: +1 raised, ~-0.8 at the hit and after, back to 0 by `b`.
    static func strike(_ t: Double, _ a: Double, _ hit: Double, _ b: Double) -> Double {
        let up = Ease.smooth(t, a, hit - 0.2), down = Ease.smooth(t, hit - 0.2, hit), rec = Ease.smooth(t, hit + 0.15, b)
        return up * (1 - down) - 0.8 * down * (1 - rec)
    }
    /// Squashed flat by a hit at `hit`, stays flat until `hold`, pops back (with a stretch overshoot) by `pop`.
    static func flatten(_ p: inout P, _ t: Double, hit: Double, hold: Double, pop: Double) {
        let k = Ease.smooth(t, hit, hit + 0.07) * (1 - Ease.smooth(t, hold, pop))
        p.squash -= 0.42 * k; p.rootWidth *= 1 + 0.55 * k; p.rootY -= 0.12 * k
        p.squash += 0.22 * win(t, pop - 0.05, pop + 0.4, 0.15)
    }
    static func stars(_ t: Double, _ a: Double, _ b: Double, y: Double = 2.7, size: Double = 0.6) -> [S] {
        let w = win(t, a, b, 0.2)
        guard w > 0.01 else { return [] }
        return [sp(.dizzyStars, .root, x: 0.04 * sin(t * 9), y: y, z: 0.7, size: size, rot: 0.2 * sin(t * 6), alpha: w)]
    }
    static func impact(_ t: Double, _ at: Double, x: Double, y: Double, size: Double = 0.7) -> [S] {
        let u = prog(t, at, at + 0.35)
        guard u > 0, u < 1 else { return [] }
        return [sp(.impact, .root, x: x, y: y, z: 0.9, size: size * (0.7 + 0.5 * u), rot: 0.3 * u, alpha: 1 - Ease.smooth(u, 0.4, 1))]
    }
    static func txt(_ t: Double, _ at: Double, x: Double, y: Double, size: Double = 0.7, rot: Double = 0.2) -> [S] {
        let u = prog(t, at, at + 0.7)
        guard u > 0, u < 1 else { return [] }
        return [sp(.popText, .root, x: x, y: y, z: 1.0, size: size * (0.6 + 0.4 * Ease.smooth(u, 0, 0.2)), rot: rot, alpha: 1 - Ease.smooth(u, 0.6, 1))]
    }
    /// Steam puffs and an anger mark over the head for her when annoyed.
    static func angry(_ t: Double, _ a: Double, _ b: Double, side: Double = 1) -> [S] {
        let w = win(t, a, b, 0.2)
        guard w > 0.01 else { return [] }
        let m = sp(.angerMark, .head, x: 0.38 * side, y: 0.5, z: 0.7, size: 0.38 * (1 + 0.12 * sin(t * 14)), alpha: w)
        let s1 = sp(.steam, .head, x: -0.5 * side, y: 0.25 + 0.1 * sin(t * 5), z: 0.5, size: 0.4, alpha: 0.9 * w)
        return [m, s1]
    }
    static func hearts(_ t: Double, _ a: Double, _ b: Double, x: Double = 0.3, n: Int = 3) -> [S] {
        var out: [S] = []
        for i in 0..<n {
            let u = prog(t, a + Double(i) * 0.3, a + Double(i) * 0.3 + 1.3)
            guard u > 0, u < 1, t < b + 1.3 else { continue }
            let f = Ease.smooth(u, 0, 0.2) * (1 - Ease.smooth(u, 0.6, 1))
            out.append(sp(.heart, .head, x: x + 0.25 * Hash.signed(i + 30) + 0.08 * sin(u * 6), y: 0.4 + 0.9 * u, z: 0.6, size: 0.22 + 0.1 * Hash.unit(i), alpha: f))
        }
        return out
    }
    static func sweat(_ t: Double, _ a: Double, _ b: Double, side: Double = 1) -> [S] {
        let w = win(t, a, b, 0.15)
        guard w > 0.01 else { return [] }
        return [sp(.sweatDrop, .head, x: 0.55 * side, y: 0.3 - 0.1 * prog(t, a, b), z: 0.6, size: 0.28, alpha: w)]
    }
    /// Flippers: both raise `r`, partner-side (L, +x) and away (R).
    static func flippers(_ p: inout P, l: Double, r: Double, swingL: Double = 0, swingR: Double = 0) {
        p.flipperRaiseL = l; p.flipperRaiseR = r; p.flipperSwingL = swingL; p.flipperSwingR = swingR
    }
    /// Cross-armed attitude pose weight `k` (her): flippers in, chin up, eyes narrowed.
    static func attitude(_ p: inout P, _ k: Double) {
        p.flipperRaiseL += 0.1 * k; p.flipperRaiseR += 0.1 * k
        p.flipperSwingL += 0.9 * k; p.flipperSwingR += 0.9 * k
        p.headPitch -= 0.1 * k; p.eyeOpen *= 1 - 0.3 * k
    }
}

extension GK {
    /// A few twinkles around the head between a and b.
    static func sparkles(_ t: Double, _ a: Double, _ b: Double, _ y: Double) -> [S] {
        var out: [S] = []
        for i in 0..<3 {
            let w = win(t + 0.35 * Double(i), a, b, 0.3)
            guard w > 0.01 else { continue }
            out.append(sp(.sparkle, .root, x: 0.9 * Hash.signed(i + 200), y: y + 0.4 * Hash.signed(i + 210) - 0.8, z: 0.8, size: 0.25 + 0.15 * Hash.unit(i + 220), rot: t * 2, alpha: w))
        }
        return out
    }
}
