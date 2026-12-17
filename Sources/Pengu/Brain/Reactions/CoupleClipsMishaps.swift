import Foundation

// Clips for scenes H1-H13, S2, S4-S16.
// Clip contract: see Pet/CoupleEpisode.swift. Each clip is a PetReaction written for the partner on the SCREEN RIGHT and
// must be listed here TOGETHER with its `Mirrored<...>` twin. Scenes are described once as an `MXScene` (his half, her
// half) and wrapped by the generic `Him<S>` / `Her<S>` / `Both<S>` clips; `MX.pair` lists a scene's clips with twins.
// Coordinates: x +toward partner, root anchor y: feet 0, belly ~0.9, head ~1.9.

/// One couple scene: `him` and `her` are the two halves (both written for a partner standing on the screen right).
/// Symmetric scenes only need `him` (played as "<base>" for both via `Both<S>`).
protocol MXScene {
    static var base: String { get }
    static var title: String { get }
    static var duration: Double { get }
    static func him(_ t: Double) -> ReactionPose
    static func her(_ t: Double) -> ReactionPose
}
extension MXScene { static func her(_ t: Double) -> ReactionPose { him(t) } }

enum Him<S: MXScene>: PetReaction {
    static var name: String { S.base + "-him" }
    static var title: String { S.title + " (him)" }
    static var duration: Double { S.duration }
    static func pose(at t: Double) -> ReactionPose { S.him(t) }
}
enum Her<S: MXScene>: PetReaction {
    static var name: String { S.base + "-her" }
    static var title: String { S.title + " (her)" }
    static var duration: Double { S.duration }
    static func pose(at t: Double) -> ReactionPose { S.her(t) }
}
enum Both<S: MXScene>: PetReaction {
    static var name: String { S.base }
    static var title: String { S.title }
    static var duration: Double { S.duration }
    static func pose(at t: Double) -> ReactionPose { S.him(t) }
}

/// Shared helpers for the mishap / trick clips.
enum MX {
    static func pair<S: MXScene>(_: S.Type) -> [any PetReaction.Type] {
        [Him<S>.self, Mirrored<Him<S>>.self, Her<S>.self, Mirrored<Her<S>>.self]
    }
    static func solo<S: MXScene>(_: S.Type) -> [any PetReaction.Type] { [Both<S>.self, Mirrored<Both<S>>.self] }

    static func sm(_ t: Double, _ a: Double, _ b: Double) -> Double { Ease.smooth(t, a, b) }
    /// 1 inside [a, d] with 0.12 s ramps.
    static func win(_ t: Double, _ a: Double, _ d: Double) -> Double { Ease.bump(t, a, a + 0.12, d - 0.12, d) }
    /// Short pulse centred at c.
    static func pulse(_ t: Double, _ c: Double, _ w: Double = 0.25) -> Double { Ease.bump(t, c - w, c, c, c + w) }
    static func wave(_ t: Double, _ hz: Double, _ ph: Double = 0) -> Double { Ease.wave(t, hz: hz, phase: ph) }

    /// Turn toward the partner for the whole clip.
    static func face(_ p: inout ReactionPose, _ t: Double, _ d: Double, _ amount: Double = 1) {
        let on = Ease.bump(t, 0, 0.3, d - 0.3, d) * amount
        p.rootYaw += 0.4 * on; p.headYaw += 0.3 * on; p.gazeX += 0.5 * on
    }
    static func sp(_ k: SpriteKind, _ a: SpriteAnchor = .root, x: Double, y: Double, size: Double, z: Double = 0.8,
                   alpha: Double = 1, rot: Double = 0, tint: SIMD3<Double> = SIMD3(1, 1, 1), flip: Bool = false,
                   front: Bool = true) -> ReactionSprite {
        ReactionSprite(kind: k, anchor: a, x: x, y: y, z: z, size: size, rotation: rot, alpha: alpha, tint: tint, flipX: flip, front: front)
    }
    /// Dizzy stars above the head between a and b.
    static func dizzy(_ t: Double, _ a: Double, _ b: Double, y: Double = 0.55) -> [ReactionSprite] {
        let w = win(t, a, b)
        return w > 0.01 ? [sp(.dizzyStars, .head, x: 0, y: y, size: 0.6, z: 0.6, alpha: w, rot: 0.3 * wave(t, 1.5))] : []
    }
    static func bang(_ t: Double, _ a: Double, _ b: Double, x: Double = 0.35, y: Double = 0.75, _ k: SpriteKind = .exclamation) -> [ReactionSprite] {
        let w = win(t, a, b)
        return w > 0.01 ? [sp(k, .head, x: x, y: y, size: 0.5 * (0.8 + 0.2 * w), z: 0.6, alpha: w)] : []
    }
    static func anger(_ t: Double, _ a: Double, _ b: Double, x: Double = 0.45, y: Double = 0.55) -> [ReactionSprite] {
        let w = win(t, a, b)
        return w > 0.01 ? [sp(.angerMark, .head, x: x, y: y, size: 0.4 * (1 + 0.1 * wave(t, 4)), z: 0.6, alpha: w)] : []
    }
    static func steam(_ t: Double, _ a: Double, _ b: Double) -> [ReactionSprite] {
        let w = win(t, a, b)
        guard w > 0.01 else { return [] }
        return [-0.35, 0.35].map { sp(.steam, .head, x: $0, y: 0.35 + 0.1 * wave(t, 3, $0), size: 0.45, z: 0.5, alpha: w) }
    }
    static func burst(_ t: Double, _ c: Double, _ k: SpriteKind, anchor: SpriteAnchor = .root, x: Double, y: Double, size: Double = 0.25,
                      n: Int = 5, r: Double = 0.7, tint: SIMD3<Double> = SIMD3(1, 1, 1)) -> [ReactionSprite] {
        let u = (t - c) / 0.7
        guard u > 0, u < 1 else { return [] }
        return (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi + 0.4
            return sp(k, anchor, x: x + r * u * cos(a), y: y + r * u * sin(a), size: size * (1 - 0.5 * u), z: 1.0, alpha: 1 - u, rot: u * 2, tint: tint)
        }
    }
}

enum CoupleClipsMishaps {
    static let all: [any PetReaction.Type] =
        MX.pair(MxH1.self) + MX.pair(MxH2.self) + MX.pair(MxH3.self) + MX.pair(MxH4.self) + MX.pair(MxH5.self) + MX.pair(MxH6.self)
        + MX.pair(MxH7.self) + MX.pair(MxH8.self) + MX.pair(MxH9.self) + MX.pair(MxH10.self) + MX.pair(MxH11.self) + MX.pair(MxH12.self)
        + MX.pair(MxH13.self) + CoupleClipsMishapsTricks.all
}
