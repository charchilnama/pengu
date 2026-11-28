import Foundation

/// Startle (round 2): an "!" pops above the head with impact lines, a cold-sweat drop flies off, stretched jump with
/// flippers out and wide eyes, a frozen beat with a tiny tremor, then a landing squash with a dust puff and a slow blink.
enum SurprisedReaction: PetReaction {
    static let name = "surprised"
    static let title = "Surprised"
    static let duration = 2.2

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let hit = Ease.smooth(t, 0.0, 0.07)
        let hold = 1 - Ease.smooth(t, 1.0, 1.7)
        let s = hit * hold
        let air = Ease.bump(t, 0.0, 0.1, 0.22, 0.45)
        let land = Ease.bump(t, 0.4, 0.47, 0.5, 0.72)
        let tremor = 0.015 * s * Ease.wave(t, hz: 16) * Ease.smooth(t, 0.2, 0.3)

        p.rootY = 0.1 * air
        p.squash = 0.14 * air - 0.12 * land + 0.03 * s
        p.bodyLean = -0.08 * s
        p.rootRoll = tremor
        p.headPitch = -0.22 * s
        p.headRoll = 0.04 * s * Ease.wave(t, hz: 14) * Ease.smooth(t, 0.25, 0.35)
        p.gazeY = 0.1 * s

        let blink = Ease.bump(t, 1.6, 1.74, 1.8, 1.95)
        p.eyeOpen = 1 + 0.15 * s - 0.95 * blink
        p.beakOpen = 0.3 * Ease.smooth(t, 0.0, 0.08) * (1 - Ease.smooth(t, 1.2, 1.6))

        let over = 1 + 0.18 * Ease.bump(t, 0.06, 0.12, 0.16, 0.3)
        p.flipperRaiseL = 1.1 * s * over
        p.flipperRaiseR = 1.1 * s * over
        p.flipperSwingL = -0.15 * s
        p.flipperSwingR = -0.15 * s
        p.feetLiftL = 0.05 * air; p.feetLiftR = 0.05 * air
        p.feetRotL = 0.25 * air; p.feetRotR = 0.25 * air

        p.sprites = sprites(at: t)
        return p
    }

    private static func sprites(at t: Double) -> [ReactionSprite] {
        var out: [ReactionSprite] = []
        let tr = Ease.smooth(t, 0.3, 0.4)
        // white flash
        let fl = t - 0.0
        if fl >= 0, fl < 0.22 {
            let u = fl / 0.22
            out.append(ReactionSprite(kind: .glow, anchor: .head, y: 0.6, z: 0.2, size: 2.6 + 0.6 * u, alpha: 0.9 * Ease.smooth(u, 0, 0.15) * (1 - Ease.smooth(u, 0.15, 1)), front: false))
        }
        // "!" pops above the head with overshoot, trembles, fades
        let ex = Ease.bump(t, 0.02, 0.1, 1.4, 1.8)
        if ex > 0.01 {
            let pop = 1 + 0.4 * Ease.bump(t, 0.03, 0.1, 0.12, 0.3)
            out.append(ReactionSprite(kind: .exclamation, anchor: .head, x: 0.05 + 0.02 * Ease.wave(t, hz: 16) * tr,
                                      y: 1.3 + 0.05 * Ease.smooth(t, 0, 0.15), z: 0.3, size: 1.0 * pop * (0.6 + 0.4 * Ease.smooth(t, 0, 0.08)),
                                      rotation: 0.06 * Ease.wave(t, hz: 16) * tr, alpha: ex))
        }
        // impact lines: three layered bursts
        let ia = t - 0.04
        if ia > 0, ia < 0.6 {
            let u = ia / 0.6
            let grow = 1 - (1 - u) * (1 - u)
            out.append(ReactionSprite(kind: .impact, anchor: .head, x: 0.05, y: 1.35, z: 0.2, size: 1.1 + 0.8 * grow, alpha: 1 - Ease.smooth(u, 0.3, 1)))
            out.append(ReactionSprite(kind: .impact, anchor: .head, x: 0.05, y: 1.35, z: 0.19, size: 1.4 + 0.9 * grow, rotation: 0.5, alpha: 0.7 * (1 - Ease.smooth(u, 0.2, 0.9))))
            out.append(ReactionSprite(kind: .impact, anchor: .head, x: 0.05, y: 1.35, z: 0.18, size: 0.8 + 1.4 * grow, rotation: 0.25, alpha: 0.6 * (1 - Ease.smooth(u, 0.1, 0.7))))
        }
        // sweat drops
        let sw = t - 0.12
        if sw > 0, sw < 0.9 {
            let u = sw / 0.9
            out.append(ReactionSprite(kind: .sweatDrop, anchor: .head, x: 0.7 + 0.5 * u, y: 0.5 + 0.7 * u - 1.6 * u * u,
                                      z: 0.5, size: 0.4 * (1 - 0.3 * u), alpha: Ease.smooth(u, 0, 0.1) * (1 - Ease.smooth(u, 0.7, 1))))
        }
        let sw2 = t - 0.3
        if sw2 > 0, sw2 < 0.8 {
            let u = sw2 / 0.8
            out.append(ReactionSprite(kind: .sweatDrop, anchor: .head, x: -0.7 - 0.4 * u, y: 0.4 + 0.6 * u - 1.4 * u * u,
                                      z: 0.5, size: 0.32, alpha: Ease.smooth(u, 0, 0.1) * (1 - Ease.smooth(u, 0.7, 1))))
        }
        // landing dust: bigger, two layers per side
        let a = t - 0.44
        if a > 0, a < 0.75 {
            let u = a / 0.75
            let g = 1 - (1 - u) * (1 - u)
            for side in [-1.0, 1.0] {
                out.append(ReactionSprite(kind: .puff, anchor: .root, x: side * (0.4 + 0.65 * g), y: 0.12 + 0.2 * g, z: 0.65,
                                          size: 0.3 + 0.4 * g, alpha: 0.95 * (1 - Ease.smooth(u, 0.25, 1))))
                out.append(ReactionSprite(kind: .puff, anchor: .root, x: side * (0.2 + 0.4 * g), y: 0.1 + 0.1 * g, z: 0.7,
                                          size: 0.22 + 0.3 * g, alpha: 0.8 * (1 - Ease.smooth(u, 0.2, 0.9))))
            }
        }
        return out
    }
}
