import Foundation

/// "Pop!" celebrate: a quick, cute party-popper pop (2.3 s). Effects stay around Pengu, inside the pet window.
///  0-0.3 s   anticipation squash while one party popper slides in at the right, tilted toward the head
///  0.3 s     POP: warm flash + impact at the mouth, "POP!" burst text, popper recoil, hop, happy ^ ^ eyes, flippers up
///  0.3-2.2 s 38 flat-cute shapes fan up and over the head with drag + gravity + sway + spin and fall softly; sparkles twinkle
/// Ported from tools/brainlab/out/proto/celebrate-pop.html (px/s -> model units at 125 px per unit).
enum CelebrateReaction: PetReaction {
    static let name = "celebrate"
    static let title = "Celebrate"
    static let duration = 2.3

    private static let pop = 0.3
    private static let unit = 125.0
    private static let palette: [SIMD3<Double>] = [
        SIMD3(1.0, 0.353, 0.478), SIMD3(1.0, 0.690, 0.180), SIMD3(1.0, 0.851, 0.239), SIMD3(0.298, 0.765, 0.541),
        SIMD3(0.302, 0.639, 1.0), SIMD3(0.651, 0.471, 0.910), SIMD3(1.0, 0.561, 0.780)
    ]
    // popper centre (= its mouth, the sprite's mouth sits near the artwork centre), root anchor
    private static let px = 0.97, py = 1.0, psize = 1.4, prot = 0.95
    private static var mouthX: Double { px - 0.04 }
    private static var mouthY: Double { py + 0.12 }

    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let s = t - pop
        // anticipation squash, then hop with stretch (rise) and squash (landing)
        let anti = t < pop ? sin(Ease.clamp01(t / pop) * .pi) : 0
        let hopA = Ease.clamp01(s / 0.5)
        let air = (s > 0 && s < 0.5) ? sin(.pi * hopA) : 0
        p.rootY = 0.12 * air
        let land = Ease.bump(s, 0.5, 0.56, 0.6, 0.78)
        let kick = Ease.bump(s, 0, 0.03, 0.05, 0.25)
        p.squash = -0.08 * anti + 0.1 * air - 0.12 * land - 0.04 * kick
        p.bodyLean = 0.04 * anti - 0.05 * kick
        p.headPitch = 0.04 * anti - 0.05 * kick
        p.feetLiftL = 0.03 * air; p.feetLiftR = p.feetLiftL
        // happy ^ ^ eyes from the pop to ~1.4 s
        let happy = Ease.bump(t, pop, pop + 0.06, 1.3, 1.45)
        p.happyEyes = happy
        p.eyeOpen = 1 - happy
        p.beakOpen = 0.25 * Ease.bump(t, pop - 0.02, pop + 0.04, pop + 0.25, pop + 0.45)
        // flippers up briefly
        let up = Ease.bump(t, pop, pop + 0.14, 1.0, 1.35)
        p.flipperRaiseL = 0.85 * up + 0.12 * Ease.wave(t, hz: 3) * up
        p.flipperRaiseR = 0.85 * up - 0.12 * Ease.wave(t, hz: 3) * up
        p.sprites = sprites(at: t)
        return p
    }

    private static func sprites(at t: Double) -> [ReactionSprite] {
        var out: [ReactionSprite] = []
        let s = t - pop

        // ---------- popper: slides in from lower right 0-0.22 with a small shake, recoil kick at the pop, fades from 1.3
        let appear = Ease.smooth(t, 0, 0.22)
        let gone = 1 - Ease.smooth(t, 1.3, 1.6)
        if appear > 0, gone > 0 {
            let shake = t < pop ? sin(2 * .pi * t / 0.09) * 0.035 * Ease.smooth(t, 0.12, 0.25) : 0
            let rec = s > 0 ? max(0, 1 - s * 5) : 0
            var sp = ReactionSprite(kind: .partyPopper, anchor: .root,
                                    x: px + 0.45 * (1 - appear) + 0.1 * rec + shake,
                                    y: py - 0.3 * (1 - appear) - 0.08 * rec, z: 1.05)
            sp.size = psize * (0.9 + 0.1 * appear) * (1 - 0.05 * rec)
            sp.rotation = prot + 0.2 * (1 - appear) - 0.12 * rec + shake * 0.8
            sp.alpha = appear * gone
            out.append(sp)
        }

        // ---------- pop flash + impact + POP! text
        if s > 0, s < 0.15 {
            let k = s / 0.15
            var g = ReactionSprite(kind: .glow, anchor: .root, x: mouthX, y: mouthY, z: 1.1)
            g.size = 1.4 + 0.5 * k; g.alpha = 0.9 * (1 - k * k); g.tint = SIMD3(1.0, 0.95, 0.8)
            out.append(g)
        }
        if s > 0, s < 0.3 {
            let k = s / 0.3
            var im = ReactionSprite(kind: .impact, anchor: .root, x: mouthX, y: mouthY, z: 1.15)
            im.size = 0.55 + 0.4 * Ease.smooth(k, 0, 0.6); im.alpha = 1 - Ease.smooth(k, 0.4, 1); im.rotation = 0.3 * k
            out.append(im)
        }
        if s > 0, s < 0.45 {
            let k = s / 0.45
            var tx = ReactionSprite(kind: .popText, anchor: .root, x: mouthX - 0.05, y: mouthY + 1.55, z: 1.2)
            tx.size = 0.75 * (1 + 0.25 * sin(k * .pi) - 0.2 * k) * Ease.smooth(k, 0, 0.12)
            tx.rotation = 0.2; tx.alpha = 1 - k * k * k
            out.append(tx)
        }

        // ---------- 38 flat-cute shapes, closed-form drag + gravity
        let kinds: [SpriteKind] = [.star, .star, .heart, .confettiCircle, .confettiTriangle, .confettiRect, .streamer, .confettiCircle]
        if s > 0 {
            for i in 0..<38 {
                let a = s
                let life = 1.2 + 0.7 * Hash.unit(i + 500)
                guard a < life else { continue }
                let kind = kinds[Int(Hash.unit(i + 510) * 8) % 8]
                let ang = .pi / 2 + (-0.25 + 1.0 * Hash.unit(i + 520))
                let v0 = (260 + 360 * Hash.unit(i + 530)) / unit * 1.5
                let k = 1.7 + 1.3 * Hash.unit(i + 540)
                let g = (260 + 160 * Hash.unit(i + 550)) / unit
                let vt = g / k
                let sw = (10 + 16 * Hash.unit(i + 560)) / unit, ph = 6 * Hash.unit(i + 570)
                let vx = cos(ang) * v0, vy = sin(ang) * v0
                var x = mouthX + vx * (1 - exp(-k * a)) / k + sw / 5 * (cos(ph) - cos(5 * a + ph))
                var y = mouthY - vt * a + (vy + vt) / k * (1 - exp(-k * a))
                // keep inside the window: soft limits
                x = softClamp(x, lo: -1.55, hi: 1.55); y = min(y, 4.0)
                var c = ReactionSprite(kind: kind, anchor: .root, x: x, y: y, z: 0.9 + 0.2 * Hash.unit(i + 580))
                let isStreamer = kind == .streamer
                let base = isStreamer ? 0.45 : 0.16 + 0.14 * Hash.unit(i + 590)
                c.size = base * Ease.smooth(a, 0, 0.08)
                c.rotation = (-0.3 + 6 * Hash.unit(i + 600)) + 8 * Hash.signed(i + 610) * a * (isStreamer ? 0.15 : 0.5)
                let isShape = kind == .star || kind == .heart
                let col = palette[Int(Hash.unit(i + 620) * 7) % 7]
                c.tint = isShape ? (kind == .heart ? SIMD3(1, 0.85 + 0.15 * Hash.unit(i + 630), 0.95) : mix(col, 0.5)) : col
                let fd = hypot((x - rootHeadX(a)) / 0.62, (y - 1.7) / 0.55)
                c.alpha = Ease.smooth(fd, 0.95, 1.35) * Ease.smooth(y, 0.15, 0.6) * Ease.clamp01((life - a) / 0.45) * Ease.clamp01(a / 0.05 + 0.3)
                if kind == .confettiRect || kind == .confettiTriangle { c.size *= 0.55 + 0.45 * abs(cos(9 * a + ph)) }
                out.append(c)
            }
        }

        // ---------- 7 sparkles twinkling around the head
        for i in 0..<7 {
            let born = 0.3 + 0.55 * Hash.unit(i + 700)
            let life = 0.5 + 0.4 * Hash.unit(i + 710)
            let a = t - born
            guard a > 0, a < life, t < 1.4 else { continue }
            let ang = 2 * .pi * (Double(i) + 0.4 * Hash.signed(i + 720)) / 7 + 0.5
            let rad = 0.95 + 0.35 * Hash.unit(i + 730)
            var sp = ReactionSprite(kind: .sparkle, anchor: .head, x: cos(ang) * rad * 1.1, y: 0.05 + sin(ang) * rad * 0.8, z: 0.7)
            let tw = sin(.pi * a / life)
            sp.size = (0.22 + 0.14 * Hash.unit(i + 740)) * (0.6 + 0.4 * sin(a * 14)) * tw
            sp.rotation = 0.8 * a; sp.alpha = tw
            out.append(sp)
        }
        return out
    }

    private static func rootHeadX(_ a: Double) -> Double { 0 }
    private static func mix(_ c: SIMD3<Double>, _ w: Double) -> SIMD3<Double> { c + (SIMD3(1, 1, 1) - c) * w }
    private static func softClamp(_ x: Double, lo: Double, hi: Double) -> Double {
        if x > hi { return hi - (1 - exp(-(x - hi))) * 0.15 }
        if x < lo { return lo + (1 - exp(-(lo - x))) * 0.15 }
        return x
    }
}
