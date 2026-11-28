import Foundation

/// Cheeky wink gag: anticipation squash, a hop with a big sly head tilt, eyes squint, a cheek-side sparkle bursts, one
/// flipper shoots out like a finger-gun (a little star "bang" at its tip), a second cheeky bounce, then a tiny heart pops.
enum WinkReaction: PetReaction {
    static let name = "wink"
    static let title = "Wink"
    static let duration = 2.2

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        // hop 1 (0.4-0.95), hop 2 small cheeky bounce (1.15-1.5)
        let a1 = Ease.clamp01((t - 0.4) / 0.55)
        let a2 = Ease.clamp01((t - 1.15) / 0.35)
        let hop = (t > 0.4 && t < 0.95 ? sin(.pi * a1) : 0) + 0.5 * (t > 1.15 && t < 1.5 ? sin(.pi * a2) : 0)
        p.rootY = 0.13 * hop
        let crouch = Ease.bump(t, 0.1, 0.38, 0.4, 0.46)
        let land = Ease.bump(t, 0.93, 1.02, 1.05, 1.2) + 0.6 * Ease.bump(t, 1.48, 1.54, 1.58, 1.7)
        let stretch = Ease.bump(t, 0.4, 0.55, 0.7, 0.85) + 0.5 * Ease.bump(t, 1.15, 1.25, 1.3, 1.4)
        p.squash = -0.09 * crouch + 0.1 * stretch - 0.08 * land
        let tilt = Ease.bump(t, 0.3, 0.55, 1.6, 2.0)
        p.headRoll = -0.45 * tilt + 0.04 * tilt * Ease.wave(t, hz: 2.5)
        p.headYaw = 0.16 * tilt
        p.headPitch = -0.05 * tilt
        p.rootRoll = 0.06 * tilt
        // squinting wink while airborne, held a touch
        let close = Ease.bump(t, 0.5, 0.6, 1.0, 1.15)
        let pop = Ease.bump(t, 1.12, 1.2, 1.3, 1.5)
        p.eyeOpen = 1 - 0.88 * close + 0.12 * pop
        p.happyEyes = 0.85 * Ease.bump(t, 0.54, 0.62, 0.98, 1.1)
        // finger-gun: screen-right flipper (penguin's left) shoots straight out, recoils on the "bang"
        let aim = Ease.bump(t, 0.35, 0.65, 1.5, 1.9)
        let recoil = Ease.bump(t, 1.0, 1.06, 1.1, 1.25)
        p.flipperRaiseL = 1.12 * aim + 0.12 * recoil + 0.05 * aim * Ease.wave(t, hz: 4)
        p.flipperRaiseR = -0.15 * Ease.bump(t, 0.4, 0.6, 1.4, 1.7)
        p.beakOpen = 0.06 * Ease.bump(t, 0.4, 0.55, 1.5, 1.8)
        p.feetLiftL = 0.05 * hop; p.feetLiftR = 0.05 * hop

        var s: [ReactionSprite] = []
        // exaggerated sparkle cluster at the winking cheek
        let fl = Ease.bump(t, 0.52, 0.62, 0.95, 1.25)
        if fl > 0.01 {
            let tw = 0.8 + 0.2 * Ease.wave(t, hz: 5)
            s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: 0.62, y: 0.3, z: 0.75,
                                    size: 0.6 * (0.5 + 0.5 * fl) * tw, rotation: 0.4 * (t - 0.5), alpha: fl))
            s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: 1.0, y: 0.7, z: 0.6,
                                    size: 0.32 * fl, rotation: -0.3 + t, alpha: fl * 0.9))
            s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: 0.95, y: 0.0, z: 0.6,
                                    size: 0.26 * fl, rotation: t * 0.8, alpha: fl * 0.85))
            s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: 0.35, y: 0.7, z: 0.7,
                                    size: 0.2 * fl * tw, alpha: fl * 0.8))
        }
        // "bang" star at the finger-gun tip
        let bu = (t - 1.02) / 0.45
        if bu > 0 && bu < 1 {
            let fade = Ease.smooth(bu, 0, 0.15) * (1 - Ease.smooth(bu, 0.5, 1))
            s.append(ReactionSprite(kind: .star, anchor: .root, x: 1.2 + 0.1 * bu, y: 1.55 + 0.1 * bu, z: 0.7,
                                    size: 0.38 * (0.5 + 0.5 * Ease.smooth(bu, 0, 0.3)), rotation: bu * 2, alpha: fade))
            s.append(ReactionSprite(kind: .sparkle, anchor: .root, x: 1.35, y: 1.8 + 0.1 * bu, z: 0.7,
                                    size: 0.2 * (1 - bu), alpha: fade))
        }
        // tiny heart + star pop
        let u = (t - 1.3) / 0.8
        if u > 0 && u < 1 {
            let fade = Ease.smooth(u, 0, 0.15) * (1 - Ease.smooth(u, 0.55, 1))
            s.append(ReactionSprite(kind: .heart, anchor: .head, x: 0.55 + 0.15 * u, y: 0.5 + 0.9 * u, z: 0.5,
                                    size: 0.34 * (0.5 + 0.5 * Ease.smooth(u, 0, 0.25)), rotation: -0.25 + 0.2 * sin(u * 6), alpha: fade))
            s.append(ReactionSprite(kind: .star, anchor: .head, x: -0.75 - 0.1 * u, y: 0.5 + 0.7 * u, z: 0.5,
                                    size: 0.2 * (0.5 + 0.5 * Ease.smooth(u, 0, 0.25)), rotation: 1.2 * u, alpha: fade * 0.9))
        }
        p.sprites = s.filter { $0.alpha > 0.01 && $0.size > 0.01 }
        return p
    }
}
