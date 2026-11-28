import Foundation

/// Joyful waddle-dance for music: hip sway, alternating foot lifts, counter-swinging flippers, head bob on the beat
/// (2 beats/s), a spin-like yaw swing mid-way, ending with a small bow-like settle.
enum DanceReaction: PetReaction {
    static let name = "dance"
    static let title = "Dance"
    static let duration = 4.0

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let env = Ease.bump(t, 0.1, 0.55, 3.15, 3.55)
        let sway = Ease.wave(t, hz: 1.0)            // one full left-right sway per second
        let beat = Ease.wave(t, hz: 2.0)            // 2 beats per second
        let tau = 2 * Double.pi * t

        p.rootRoll = 0.11 * sway * env
        p.rootX = 0.035 * sway * env
        p.rootY = 0.03 * abs(sin(tau)) * env
        p.squash = 0.05 * Ease.wave(t, hz: 2.0, phase: .pi / 2) * env

        // alternating foot lifts (each foot lifts while its side of the sway is up)
        p.feetLiftL = 0.045 * max(0, sin(tau)) * env
        p.feetLiftR = 0.045 * max(0, -sin(tau)) * env
        p.feetRotL = -0.25 * max(0, sin(tau)) * env
        p.feetRotR = -0.25 * max(0, -sin(tau)) * env

        // flippers swing out of phase with the hips
        let fl = Ease.wave(t, hz: 1.0, phase: .pi)
        p.flipperRaiseL = (0.5 + 0.3 * fl) * env
        p.flipperRaiseR = (0.5 - 0.3 * fl) * env
        p.flipperSwingL = 0.35 * Ease.wave(t, hz: 1.0, phase: .pi / 2) * env
        p.flipperSwingR = -0.35 * Ease.wave(t, hz: 1.0, phase: .pi / 2) * env

        // head bobs on the beat, tilts against the sway
        p.headRoll = -0.14 * sway * env
        p.headPitch = 0.10 * beat * env
        p.happyEyes = Ease.bump(t, 0.1, 0.4, 3.3, 3.7)

        // spin-like yaw swing mid-way
        let w = Ease.clamp01((t - 1.3) / 1.4)
        p.rootYaw = 0.6 * sin(2 * .pi * w) * Ease.bump(w, 0, 0.15, 0.85, 1)

        // bow-like settle
        let bow = Ease.bump(t, 3.2, 3.5, 3.55, 3.9)
        p.bodyLean += 0.22 * bow
        p.headPitch += 0.2 * bow
        p.flipperRaiseL += 0.15 * bow; p.flipperRaiseR += 0.15 * bow
        p.sprites = sprites(at: t)
        return p
    }

    private static func hue(_ h: Double) -> SIMD3<Double> {
        let x = h - floor(h)
        return SIMD3(0.55 + 0.45 * sin(2 * .pi * x), 0.55 + 0.45 * sin(2 * .pi * (x + 1.0 / 3)), 0.55 + 0.45 * sin(2 * .pi * (x + 2.0 / 3)))
    }

    private static func sprites(at t: Double) -> [ReactionSprite] {
        var out: [ReactionSprite] = []
        // disco glow behind
        let g = Ease.bump(t, 0.2, 0.7, 3.1, 3.6)
        if g > 0.01 {
            out.append(ReactionSprite(kind: .glow, anchor: .root, y: 1.4, z: -0.3, size: 2.8 + 0.2 * Ease.wave(t, hz: 2.0),
                                      alpha: (0.5 + 0.15 * abs(sin(.pi * 2 * t))) * g, tint: hue(t * 0.35), front: false))
        }
        // bigger notes
        let life = 1.4
        for i in 0..<7 {
            let born = 0.3 + Double(i) * 0.34 + 0.08 * Hash.unit(i + 40)
            let a = (t - born) / life
            guard a > 0, a < 1 else { continue }
            let side: Double = i % 2 == 0 ? 1 : -1
            let x = side * (0.8 + 0.2 * Hash.unit(i + 50)) + 0.12 * sin(2 * .pi * (a * 1.2 + Hash.unit(i)))
            var sp = ReactionSprite(kind: .note, x: x, y: 0.2 + 1.1 * a + 0.1 * Hash.unit(i + 60), z: 0.3)
            sp.size = 0.55 + 0.1 * Hash.unit(i + 70) + 0.05 * Ease.wave(t, hz: 2.0)
            sp.rotation = 0.25 * sin(2 * .pi * (a + Hash.unit(i + 80))) * -side
            sp.alpha = Ease.smooth(a, 0, 0.12) * (1 - Ease.smooth(a, 0.7, 1))
            out.append(sp)
        }
        // bursts of hearts/sparkles on every second beat
        for b in 0..<6 {
            let born = 0.6 + Double(b) * 0.5
            let a = (t - born) / 0.7
            guard a > 0, a < 1 else { continue }
            for k in 0..<4 {
                let seed = b * 10 + k
                let ang = (Double(k) / 4) * 2 * .pi + 1.2 * Hash.signed(seed + 200) + (b % 2 == 0 ? 0 : 0.7)
                let r = 0.45 + 0.7 * (1 - (1 - a) * (1 - a))
                var sp = ReactionSprite(kind: (b + k) % 2 == 0 ? .heart : .sparkle, anchor: .head,
                                        x: cos(ang) * r * 1.2, y: 0.4 + sin(ang) * r * 0.9, z: 0.45)
                sp.size = (0.2 + 0.1 * Hash.unit(seed + 300)) * (1 - 0.4 * a)
                sp.rotation = a * 1.5 * Hash.signed(seed + 400)
                sp.alpha = Ease.smooth(a, 0, 0.1) * (1 - Ease.smooth(a, 0.55, 1))
                out.append(sp)
            }
        }
        return out
    }
}
