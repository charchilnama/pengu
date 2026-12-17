import Foundation
import simd

// Extras E11 E14-E22 (see CoupleClipsCosy.swift for the shared kit and the clip contract).

enum CoupleClipsCosyC {
    static let all: [any PetReaction.Type] =
        CosyKit.duo(CosyQuiz.self) + CosyKit.duo(CosyKaraoke.self) + CosyKit.duo(CosyWish.self)
        + CosyKit.duo(CosySnowFort.self) + CosyKit.duo(CosyGuitar.self) + CosyKit.duo(CosyCoding.self)
        + CosyKit.duo(CosyNap.self) + CosyKit.duo(CosyPeekaboo.self) + CosyKit.duo(CosySyncDance.self)
        + CosyKit.duo(CosyWorkout.self)
}

// MARK: - E11 mini quiz

/// He asks riddles like a professor; she answers with attitude; he gets one wrong.
enum CosyQuiz: CosyDuo {
    static let base = "cosy-quiz"
    static let title = "Cosy: mini quiz"
    static let duration = 11.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let ask1 = Ease.bump(t, 0.6, 1.0, 2.4, 2.8), ask2 = Ease.bump(t, 5.4, 5.8, 6.8, 7.2)
        let ans1 = Ease.bump(t, 3.0, 3.4, 4.6, 5.0), ans2 = Ease.bump(t, 7.4, 7.8, 8.8, 9.2)
        var s: [ReactionSprite] = []
        CosyKit.toward(&p, a * 0.5, yaw: 0.3)
        if him {
            let ask = ask1 + ask2
            p.flipperRaiseR = 1.2 * ask
            p.headPitch = -0.08 * ask
            p.beakOpen = 0.07 * ask * max(0, Ease.wave(t, hz: 3))
            p.squash = 0.04 * ask
            let wait = Ease.bump(t, 2.8, 3.1, 4.8, 5.1)
            p.headRoll += 0.15 * wait
            let wrong = Ease.bump(t, 9.2, 9.5, 10.2, 10.7)
            p.eyeOpen = 1 + 0.15 * wrong
            p.squash += -0.04 * wrong
            p.happyEyes = Ease.bump(t, 5.0, 5.3, 5.5, 5.8)
            if ask > 0.01 { s.append(CosyKit.spr(.question, .head, x: 0.55, y: 0.8, z: 0.6, size: 0.45 * ask, alpha: ask, rot: 0.15)) }
            if wrong > 0.01 { s.append(CosyKit.spr(.sweatDrop, .head, x: 0.55, y: 0.5, z: 0.6, size: 0.25, alpha: wrong)) }
        } else {
            let ans = ans1 + ans2
            p.headPitch = -0.12 * ans
            p.headRoll += -0.12 * ans
            p.flipperRaiseL = 0.5 * ans
            p.flipperSwingL = 0.3 * ans * Ease.wave(t, hz: 2)
            p.beakOpen = 0.06 * ans * max(0, Ease.wave(t, hz: 3))
            p.eyeOpen = 1 - 0.18 * ans
            let think = Ease.bump(t, 1.0, 1.4, 2.6, 3.0) + Ease.bump(t, 5.8, 6.2, 7.2, 7.6)
            p.headRoll += 0.15 * think
            p.gazeY += 0.5 * think
            p.happyEyes = Ease.bump(t, 9.2, 9.6, 10.4, 10.8)
            p.squash += 0.04 * CosyKit.pulse(t, 9.6)
            if think > 0.01 { s.append(CosyKit.spr(.hmm, .head, x: 0.5, y: 0.8, z: 0.6, size: 0.4 * think, alpha: think)) }
            let ok = Ease.bump(t, 4.4, 4.7, 5.4, 5.8)
            if ok > 0.01 { s.append(CosyKit.spr(.star, .head, x: -0.5, y: 0.8, z: 0.6, size: 0.35 * ok, alpha: ok)) }
            let sc = Ease.bump(t, 9.4, 9.8, 10.4, 10.9)
            if sc > 0.01 { s.append(CosyKit.spr(.scoreCard, x: 0.6, y: 1.5, z: 1.1, size: 0.55 * sc, alpha: sc)) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - E14 karaoke

/// He belts it out badly; she covers her ears; then she picks up the chorus and they sing together.
enum CosyKaraoke: CosyDuo {
    static let base = "cosy-karaoke"
    static let title = "Cosy: karaoke"
    static let duration = 11.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let solo = Ease.bump(t, 0.6, 1.0, 5.0, 5.6)
        let chorus = Ease.bump(t, 6.0, 6.6, 9.8, 10.6)
        let wob = Ease.wave(t, hz: 1.7)
        var s: [ReactionSprite] = []
        if him {
            let sing = solo + chorus
            p.headPitch = -0.2 * sing
            p.beakOpen = (0.12 + 0.08 * wob) * sing
            p.rootRoll = 0.05 * sing * Ease.wave(t, hz: 0.9)
            p.flipperRaiseL = 1.0 * sing; p.flipperSwingL = 0.3 * sing
            p.squash = 0.04 * sing * abs(wob)
            p.happyEyes = 0.8 * sing
            CosyKit.rise(&s, .note, t: t, t0: 0.8, t1: 5.2, n: 8, life: 1.4, anchor: .head, x: 0.45, spread: 0.4, y0: 0.3, dy: 0.9, size: 0.3, seed: 1000, tint: SIMD3(1, 0.7, 0.5))
            CosyKit.rise(&s, .note, t: t, t0: 6.2, t1: 10.0, n: 8, life: 1.5, anchor: .head, x: 0.45, spread: 0.5, y0: 0.3, dy: 1.0, size: 0.3, seed: 1050)
        } else {
            let ears = Ease.bump(t, 1.2, 1.6, 4.8, 5.4)
            p.flipperRaiseL = -1.2 * ears + 1.0 * chorus * 0
            p.flipperRaiseR = -1.2 * ears
            p.flipperSwingL = 1.0 * ears; p.flipperSwingR = 1.0 * ears
            p.eyeOpen = 1 - 0.85 * ears
            p.headRoll += 0.1 * ears * Ease.wave(t, hz: 1.2)
            p.rootX += 0.01 * ears * Ease.wave(t, hz: 9)
            let join = chorus
            p.headPitch += -0.15 * join
            p.beakOpen = (0.1 + 0.06 * wob) * join
            p.rootRoll += 0.05 * join * Ease.wave(t, hz: 0.9, phase: 1)
            p.flipperRaiseL += 0.8 * join; p.flipperRaiseR += 0.3 * join
            p.happyEyes = max(0.9 * join, 0)
            p.squash += 0.03 * join * abs(wob)
            if ears > 0.01 { s.append(CosyKit.spr(.angerMark, .head, x: 0.5, y: 0.6, z: 0.6, size: 0.25, alpha: ears * 0.7)) }
            CosyKit.rise(&s, .note, t: t, t0: 6.4, t1: 10.0, n: 6, life: 1.4, anchor: .head, x: -0.4, spread: 0.3, y0: 0.3, dy: 0.9, size: 0.28, seed: 1100)
            CosyKit.rise(&s, .sparkle, t: t, t0: 7.0, t1: 10.0, n: 4, life: 0.9, x: CosyKit.mid, spread: 0.7, y0: 2.0, dy: 0.5, size: 0.18, seed: 1120)
        }
        _ = a
        p.sprites = s
        return p
    }
}

// MARK: - E15 shooting star wish

/// A shooting star crosses the sky; they watch, close their eyes and wish; he peeks at hers.
enum CosyWish: CosyDuo {
    static let base = "cosy-wish"
    static let title = "Cosy: shooting star wish"
    static let duration = 9.5
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let watch = Ease.bump(t, 0.4, 0.9, 2.8, 3.3)
        let sweep = Ease.smooth(t, 0.7, 2.4)
        let wish = Ease.bump(t, 3.4, 4.0, 7.2, 8.0)
        p.headPitch = -0.25 * watch
        p.headYaw = (-0.3 + 0.6 * sweep) * watch
        p.gazeX = (-0.5 + 1.0 * sweep) * watch
        p.eyeOpen = 1 + 0.12 * watch
        p.flipperRaiseL = 0.15 * watch + -0.8 * wish
        p.flipperRaiseR = 0.15 * watch + -0.8 * wish
        p.flipperSwingL = 0.7 * wish; p.flipperSwingR = 0.7 * wish
        p.headPitch += 0.18 * wish
        CosyKit.lean(&p, wish, roll: 0.04, shift: 0.05)
        var s: [ReactionSprite] = []
        let peek = Ease.bump(t, 5.0, 5.3, 5.8, 6.1)
        if him {
            p.eyeOpen = p.eyeOpen * (1 - wish) + 0.04 * wish + 0.7 * peek
            p.gazeX += 0.9 * peek
            p.headYaw += 0.15 * peek
            p.happyEyes = Ease.bump(t, 7.8, 8.4, 8.8, 9.3)
            let st = Ease.smooth(t, 0.2, 2.8)
            let fade = (1 - Ease.smooth(t, 2.3, 3.0)) * Ease.smooth(t, 0.1, 0.5)
            let sx = -0.9 + 3.0 * st
            s.append(CosyKit.spr(.shootingStar, x: sx, y: 4.2 - 1.3 * st, z: -0.2, size: 0.8, alpha: fade, rot: 0.4, front: false))
            CosyKit.rise(&s, .sparkle, t: t, t0: 4.2, t1: 7.0, n: 5, life: 1.2, x: CosyKit.mid, spread: 0.6, y0: 2.0, dy: 0.8, size: 0.18, seed: 1200)
        } else {
            p.eyeOpen = p.eyeOpen * (1 - wish) + 0.04 * wish
            let catchHim = Ease.bump(t, 5.8, 6.1, 6.7, 7.0)
            p.eyeOpen += 0.9 * catchHim
            p.gazeX += 0.9 * catchHim
            p.headYaw += 0.3 * catchHim
            p.happyEyes = Ease.bump(t, 7.6, 8.2, 8.8, 9.3)
            if catchHim > 0.01 { s.append(CosyKit.spr(.exclamation, .head, x: 0.5, y: 0.7, z: 0.6, size: 0.35, alpha: catchHim)) }
            CosyKit.rise(&s, .heart, t: t, t0: 7.4, t1: 8.8, n: 3, life: 1.2, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.8, size: 0.25, seed: 1250)
        }
        _ = a
        p.sprites = s
        return p
    }
}

// MARK: - E16 snow fort

/// They stack snow into a fort; he bumps it over; she points at the pile; he rebuilds it and she nods.
enum CosySnowFort: CosyDuo {
    static let base = "cosy-snowfort"
    static let title = "Cosy: snow fort"
    static let duration = 12.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let build1 = Ease.bump(t, 0.5, 1.0, 4.2, 4.8)
        let build2 = Ease.bump(t, 7.8, 8.2, 10.4, 10.9)
        let crash = Ease.bump(t, 4.8, 5.0, 5.4, 6.0)
        let scold = Ease.bump(t, 6.0, 6.4, 7.8, 8.2)
        let pat = max(0, Ease.wave(t, hz: him ? 1.6 : 1.3, phase: him ? 0 : 1))
        let work = build1 + build2
        CosyKit.toward(&p, a * 0.4, yaw: 0.3)
        p.headPitch = 0.15 * work
        p.bodyLean = 0.08 * work
        p.flipperRaiseL = 0.5 * work * (0.5 + 0.5 * pat)
        p.flipperSwingL = 0.5 * work
        p.squash = -0.03 * work * pat
        var s: [ReactionSprite] = []
        if him {
            // oops: tripping into the fort
            p.bodyLean += 0.15 * crash; p.rootX += 0.25 * crash; p.rootRoll -= 0.1 * crash
            p.eyeOpen = 1 + 0.15 * crash
            p.flipperRaiseL += 0.8 * crash; p.flipperRaiseR += 0.8 * crash
            p.headPitch += -0.1 * scold + 0.2 * scold
            p.eyeOpen -= 0.2 * scold
            p.happyEyes = Ease.bump(t, 10.9, 11.2, 11.4, 11.8)
            // fort: grows, collapses, regrows
            let g = Ease.smooth(t, 0.8, 4.4) * (1 - Ease.smooth(t, 4.9, 5.3)) + 0.12 * Ease.smooth(t, 5.3, 5.6) * (1 - Ease.smooth(t, 7.6, 7.9))
            let g2 = Ease.smooth(t, 8.0, 10.6)
            let sz = max(g, g2) * (1 - Ease.smooth(t, 11.4, 12.0))
            s.append(CosyKit.spr(.snowPile, x: CosyKit.mid, y: 0.25 + 0.2 * sz, z: 0.8, size: 1.6 * sz, alpha: min(1, sz * 3)))
            if crash > 0.01 { s.append(CosyKit.spr(.puff, x: CosyKit.mid, y: 0.8, z: 1.2, size: 0.9 * crash, alpha: 0.8 * crash)) }
            CosyKit.fall(&s, .snowflake, t: t, n: 6, a: a * 0.7, life: 2.8, x: CosyKit.mid, spread: 1.5, top: 3.4, size: 0.13, seed: 1300)
            CosyKit.rise(&s, .heart, t: t, t0: 11.0, t1: 11.5, n: 2, life: 1.0, x: CosyKit.mid, spread: 0.2, y0: 2.3, dy: 0.5, size: 0.24, seed: 1330)
        } else {
            p.eyeOpen = 1 + 0.1 * crash - 0.2 * scold
            p.flipperRaiseL += 1.1 * scold
            p.flipperSwingL += 0.6 * scold
            p.rootYaw += 0.1 * scold
            p.headPitch += -0.12 * scold
            let nod = Ease.bump(t, 10.9, 11.1, 11.3, 11.6)
            p.headPitch += 0.15 * nod
            p.happyEyes = Ease.bump(t, 11.0, 11.4, 11.6, 11.9)
            if scold > 0.01 { s.append(CosyKit.spr(.angerMark, .head, x: 0.5, y: 0.6, z: 0.6, size: 0.28, alpha: scold)) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - E17 tiny guitar

/// He strums a tiny guitar; she holds up a score card and judges with a tilted head; she ends up swaying along.
enum CosyGuitar: CosyDuo {
    static let base = "cosy-guitar"
    static let title = "Cosy: tiny guitar"
    static let duration = 10.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let play = Ease.bump(t, 0.6, 1.0, 8.8, 9.6)
        let strum = Ease.wave(t, hz: 2.4)
        var s: [ReactionSprite] = []
        CosyKit.toward(&p, a * 0.4, yaw: 0.25)
        if him {
            p.flipperRaiseR = (0.5 + 0.12 * strum) * play
            p.flipperSwingR = 0.4 * play * strum
            p.flipperRaiseL = 0.5 * play
            p.rootRoll += 0.05 * play * Ease.wave(t, hz: 1.2)
            p.headRoll += 0.1 * play * Ease.wave(t, hz: 1.2)
            p.squash = 0.02 * play * abs(strum)
            p.happyEyes = 0.7 * play
            p.feetLiftL = 0.03 * play * max(0, Ease.wave(t, hz: 1.2))
            s.append(CosyKit.spr(.guitar, x: 0.2, y: 0.95, z: 1.2, size: 0.95 * play, alpha: play, rot: 0.5))
            CosyKit.rise(&s, .note, t: t, t0: 1.0, t1: 8.8, n: 9, life: 1.6, anchor: .head, x: 0.35, spread: 0.4, y0: 0.4, dy: 1.0, size: 0.28, seed: 1400, gain: play)
        } else {
            let judge = Ease.bump(t, 1.8, 2.4, 5.6, 6.2)
            let shake = Ease.bump(t, 3.6, 3.9, 5.2, 5.6) * Ease.wave(t, hz: 2)
            p.headRoll += -0.2 * judge
            p.headYaw += 0.15 * shake
            p.eyeOpen = 1 - 0.18 * judge
            p.flipperRaiseL = 0.9 * judge
            let groove = Ease.bump(t, 6.2, 7.0, 9.2, 9.8)
            p.rootRoll += 0.07 * groove * Ease.wave(t, hz: 1.2)
            p.rootY += 0.03 * groove * abs(Ease.wave(t, hz: 1.2))
            p.flipperRaiseR += 0.4 * groove * (0.5 + 0.5 * Ease.wave(t, hz: 1.2))
            p.happyEyes = Ease.bump(t, 6.8, 7.4, 9.2, 9.8)
            let sc = Ease.bump(t, 2.0, 2.5, 5.9, 6.4) * 1 
            let score = (t < 4.2) ? 0.0 : 0.5
            if sc > 0.01 { s.append(CosyKit.spr(.scoreCard, x: 0.6, y: 1.6, z: 1.1, size: 0.6 * sc, alpha: sc, rot: 0.1, tint: SIMD3(1, 1 - 0.2 * score, 1 - 0.2 * score))) }
            let sc2 = Ease.bump(t, 6.8, 7.2, 9.0, 9.5)
            if sc2 > 0.01 { s.append(CosyKit.spr(.scoreCard, x: 0.6, y: 1.6, z: 1.1, size: 0.6 * sc2, alpha: sc2, rot: -0.1)) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - E18 coding together

/// She types on a laptop; he brings coffee; a bug crawls out; he squashes it; she approves.
enum CosyCoding: CosyDuo {
    static let base = "cosy-coding"
    static let title = "Cosy: coding together"
    static let duration = 12.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let type = Ease.bump(t, 0.4, 0.9, 10.2, 11.0)
        let key = Ease.wave(t, hz: 5)
        var s: [ReactionSprite] = []
        let bugU = Ease.smooth(t, 4.6, 7.2)
        let squash = CosyKit.pulse(t, 7.6, 0.3)
        let bugAlive = Ease.smooth(t, 4.4, 4.8) * (1 - Ease.smooth(t, 7.6, 7.8))
        if him {
            let bring = Ease.bump(t, 2.0, 2.6, 4.4, 4.9)
            CosyKit.toward(&p, bring, yaw: 0.35)
            p.flipperRaiseL = 0.5 * bring; p.flipperSwingL = 0.5 * bring
            p.bodyLean = 0.05 * bring
            let see = Ease.bump(t, 5.6, 6.0, 7.2, 7.6)
            p.eyeOpen = 1 + 0.12 * see
            p.headPitch += 0.2 * see
            p.gazeX += 0.5 * see
            let stomp = Ease.bump(t, 7.2, 7.5, 7.7, 8.1)
            p.feetLiftL = 0.12 * stomp; p.feetLiftR = 0.0
            p.squash += 0.07 * stomp - 0.05 * squash
            p.bodyLean += 0.1 * stomp
            p.flipperRaiseL += 0.8 * stomp; p.flipperRaiseR += 0.8 * stomp
            p.happyEyes = Ease.bump(t, 8.2, 8.7, 11.0, 11.7)
            CosyKit.toward(&p, Ease.smooth(t, 8.4, 9.0) * a, yaw: 0.3)
            let ms = Ease.bump(t, 1.8, 2.2, 4.4, 4.9)
            s.append(CosyKit.spr(.mug, x: 0.4 + 0.45 * Ease.smooth(t, 2.4, 4.0), y: 1.0, z: 1.2, size: 0.5 * ms, alpha: ms))
            CosyKit.rise(&s, .steam, t: t, t0: 2.0, t1: 4.4, n: 4, life: 1.0, x: 0.7, spread: 0.05, y0: 1.3, dy: 0.5, size: 0.22, seed: 1500, z: 1.2, gain: ms)
            if bugAlive > 0.01 {
                s.append(CosyKit.spr(.bug, x: 1.1 - 0.35 * bugU, y: 0.1 + 0.85 * (1 - bugU) * 0 + 0.12, z: 1.3, size: 0.28 * bugAlive, alpha: bugAlive, rot: 0.3 * Ease.wave(t, hz: 4)))
            }
            if squash > 0.01 { s.append(CosyKit.spr(.impact, x: 0.75, y: 0.2, z: 1.4, size: 0.6 * squash, alpha: squash)) }
        } else {
            p.flipperRaiseL = 0.55 * type * (0.6 + 0.4 * key)
            p.flipperRaiseR = 0.55 * type * (0.6 - 0.4 * key)
            p.headPitch = 0.18 * type
            p.eyeOpen = 1 - 0.1 * type
            p.rootY = 0.01 * type * abs(key)
            let coffee = Ease.bump(t, 4.4, 4.8, 5.4, 5.8)
            p.happyEyes = max(Ease.bump(t, 4.6, 5.0, 5.4, 5.8) * 0.8, Ease.bump(t, 8.8, 9.4, 11.0, 11.7))
            let eek = Ease.bump(t, 6.2, 6.4, 7.0, 7.3)
            p.rootY += 0.2 * eek; p.eyeOpen += 0.15 * eek; p.flipperRaiseL += 0.8 * eek; p.flipperRaiseR += 0.8 * eek
            p.squash += 0.06 * eek
            let thumbs = Ease.bump(t, 8.2, 8.7, 9.8, 10.4)
            p.flipperRaiseL += 1.0 * thumbs
            _ = coffee
            let ls = Ease.smooth(t, 0.1, 0.6) * (1 - Ease.smooth(t, 11.0, 11.6))
            s.append(CosyKit.spr(.laptopBack, x: 0.1, y: 0.85, z: 1.2, size: 1.1 * ls, alpha: ls))
            if eek > 0.01 { s.append(CosyKit.spr(.exclamation, .head, x: 0.5, y: 0.7, z: 0.6, size: 0.35, alpha: eek)) }
            if thumbs > 0.01 { s.append(CosyKit.spr(.star, .head, x: -0.5, y: 0.8, z: 0.6, size: 0.3 * thumbs, alpha: thumbs)) }
        }
        p.sprites = s
        return p
    }
}

// MARK: - E19 nap leaning on each other

/// Eyes closed, zzz floating up; he slowly slides onto her shoulder (steps use .sit, this plays on top).
enum CosyNap: CosyDuo {
    static let base = "cosy-nap"
    static let title = "Cosy: nap together"
    static let duration = 14.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 1.2)
        let breathe = Ease.wave(t, hz: 0.22, phase: him ? 0 : 1.0)
        let sink = Ease.smooth(t, 1.0, 11.0)
        p.eyeOpen = 1 - 0.97 * Ease.smooth(t, 0.4, 2.0) * (1 - Ease.smooth(t, 12.6, 13.6))
        p.squash = 0.012 * a * breathe
        p.headPitch = 0.12 * a
        var s: [ReactionSprite] = []
        if him {
            p.headRoll = -(0.1 + 0.4 * sink) * a
            p.rootRoll = -(0.03 + 0.12 * sink) * a
            p.rootX = (0.04 + 0.16 * sink) * a
            p.headYaw = 0.1 * a
            let wake = Ease.bump(t, 12.4, 12.9, 13.3, 13.9)
            p.happyEyes = 0.8 * wake
            CosyKit.rise(&s, .zzz, t: t, t0: 1.5, t1: 12.0, n: 6, life: 2.6, anchor: .head, x: 0.4, spread: 0.1, y0: 0.5, dy: 1.1, size: 0.34, seed: 1600, gain: a)
        } else {
            p.headRoll = (0.05 - 0.08 * sink) * a
            p.rootRoll = -0.03 * a
            p.rootX = 0.03 * a
            p.headYaw = 0.1 * a
            let twitch = CosyKit.pulse(t, 6.0, 0.25)
            p.squash += 0.02 * twitch
            p.happyEyes = Ease.bump(t, 12.6, 13.0, 13.4, 13.9) * 0.8
            CosyKit.rise(&s, .zzz, t: t, t0: 2.5, t1: 12.0, n: 5, life: 2.6, anchor: .head, x: -0.4, spread: 0.1, y0: 0.5, dy: 1.1, size: 0.3, seed: 1650, gain: a)
            CosyKit.rise(&s, .heart, t: t, t0: 8.0, t1: 11.0, n: 2, life: 1.6, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.7, size: 0.22, seed: 1680, gain: a)
        }
        p.sprites = s
        return p
    }
}

// MARK: - E20 peekaboo

/// He hides his face behind his flippers; she waits and taps a foot; he reveals; she jumps and giggles.
enum CosyPeekaboo: CosyDuo {
    static let base = "cosy-peekaboo"
    static let title = "Cosy: peekaboo"
    static let duration = 8.5
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.4)
        let hide1 = Ease.bump(t, 0.5, 0.8, 2.4, 2.7)
        let hide2 = Ease.bump(t, 3.6, 3.9, 4.8, 5.1)
        let hide = hide1 + hide2
        let boo1 = Ease.bump(t, 2.6, 2.7, 3.2, 3.6), boo2 = Ease.bump(t, 4.9, 5.0, 5.8, 6.4)
        let boo = boo1 + boo2
        var s: [ReactionSprite] = []
        CosyKit.toward(&p, a * 0.5, yaw: 0.3)
        if him {
            p.flipperRaiseL = -1.35 * hide + 1.3 * boo
            p.flipperRaiseR = -1.35 * hide + 1.3 * boo
            p.flipperSwingL = 1.0 * hide; p.flipperSwingR = 1.0 * hide
            p.headPitch = 0.1 * hide
            p.eyeOpen = 1 + 0.15 * boo
            p.beakOpen = 0.1 * boo
            p.squash = 0.07 * boo
            p.happyEyes = Ease.bump(t, 6.2, 6.6, 7.6, 8.2)
            p.rootY = 0.06 * boo
            if boo > 0.01 { s.append(CosyKit.spr(.sparkle, .head, x: 0.6, y: 0.6, z: 0.6, size: 0.3 * boo, alpha: boo)) }
        } else {
            let wait = Ease.bump(t, 0.6, 1.0, 2.4, 2.7)
            p.feetLiftL = 0.04 * wait * max(0, Ease.wave(t, hz: 2))
            p.headRoll += 0.18 * wait
            p.eyeOpen = 1 - 0.1 * wait
            p.rootY += 0.14 * boo + 0
            p.squash += 0.07 * boo
            p.flipperRaiseL += 0.8 * boo; p.flipperRaiseR += 0.8 * boo
            p.eyeOpen += 0.15 * boo
            let giggle = Ease.bump(t, 3.0, 3.3, 6.8, 7.8)
            p.happyEyes = max(giggle, 0)
            p.rootY += 0.025 * giggle * abs(Ease.wave(t, hz: 5))
            p.rootRoll += 0.03 * giggle * Ease.wave(t, hz: 5)
            p.beakOpen += 0.06 * giggle * max(0, Ease.wave(t, hz: 5))
            if boo > 0.01 { s.append(CosyKit.spr(.exclamation, .head, x: 0.5, y: 0.7, z: 0.6, size: 0.35, alpha: boo)) }
            CosyKit.rise(&s, .heart, t: t, t0: 4.0, t1: 7.0, n: 4, life: 1.2, anchor: .head, x: 0.5, spread: 0.2, y0: 0.4, dy: 0.8, size: 0.22, seed: 1700)
        }
        p.sprites = s
        return p
    }
}

// MARK: - E21 dance together (synced)

/// A shared rhythm with flipper swings: she leads, he copies half a beat late, and they land the final pose together.
enum CosySyncDance: CosyDuo {
    static let base = "cosy-syncdance"
    static let title = "Cosy: dance together"
    static let duration = 9.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.6)
        let hz = 1.2
        let lag = him ? (0.45 * (1 - Ease.smooth(t, 5.0, 6.5))) : 0
        let tt = t - lag
        let beat = Ease.wave(tt, hz: hz)
        let step = Ease.wave(tt, hz: hz / 2)
        p.rootRoll = -0.09 * a * step
        p.rootX = 0.08 * a * step
        p.rootY = 0.05 * a * abs(beat)
        p.squash = 0.03 * a * (abs(beat) - 0.5)
        p.flipperRaiseL = (0.7 + 0.5 * beat) * a
        p.flipperRaiseR = (0.7 - 0.5 * beat) * a
        p.flipperSwingL = 0.4 * a * step; p.flipperSwingR = -0.4 * a * step
        p.headRoll = 0.12 * a * step
        p.feetLiftL = 0.05 * a * max(0, step); p.feetLiftR = 0.05 * a * max(0, -step)
        p.happyEyes = 0.7 * a
        CosyKit.toward(&p, a * 0.3, yaw: 0.3)
        let fin = Ease.bump(t, 7.0, 7.5, 8.1, 8.7)
        p.flipperRaiseL += 0.5 * fin; p.flipperRaiseR += 0.5 * fin
        p.rootY += 0.08 * fin
        var s: [ReactionSprite] = []
        if !him {
            CosyKit.rise(&s, .note, t: t, t0: 0.6, t1: 8.0, n: 10, life: 1.8, x: CosyKit.mid, spread: 0.6, y0: 2.0, dy: 1.0, size: 0.3, seed: 1800, gain: a)
            CosyKit.rise(&s, .sparkle, t: t, t0: 7.0, t1: 8.0, n: 4, life: 0.8, x: CosyKit.mid, spread: 0.6, y0: 2.2, dy: 0.4, size: 0.2, seed: 1850)
        }
        p.sprites = s
        return p
    }
}

// MARK: - E22 workout with stopwatch

/// He does push-ups then sit-ups; she times him with a stopwatch and shakes her head at his pace.
enum CosyWorkout: CosyDuo {
    static let base = "cosy-workout"
    static let title = "Cosy: workout"
    static let duration = 12.0
    static func pose(him: Bool, t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = CosyKit.on(t, duration, 0.5)
        let push = Ease.bump(t, 0.8, 1.2, 4.8, 5.2)
        let sit = Ease.bump(t, 5.4, 5.8, 9.4, 9.8)
        let slow = 1 - 0.35 * Ease.smooth(t, 3.0, 9.0)   // gets tired
        var s: [ReactionSprite] = []
        if him {
            let ph = 0.5 + 0.5 * Ease.wave(t, hz: 0.9 * slow)
            p.bodyLean = 0.45 * push * (0.3 + 0.7 * ph)
            p.squash = -0.1 * push * ph
            p.rootY = -0.12 * push * ph
            p.flipperRaiseL = -0.3 * push; p.flipperRaiseR = -0.3 * push
            p.headPitch = 0.1 * push
            let ph2 = 0.5 + 0.5 * Ease.wave(t, hz: 0.7 * slow)
            p.bodyLean += -0.3 * sit * ph2 + 0.1 * sit
            p.squash += 0.05 * sit * ph2
            p.flipperRaiseL += -0.7 * sit; p.flipperRaiseR += -0.7 * sit
            p.flipperSwingL += 0.6 * sit; p.flipperSwingR += 0.6 * sit
            p.beakOpen = 0.08 * (push + sit)
            p.eyeOpen = 1 - 0.2 * Ease.smooth(t, 5.0, 9.0) * (push + sit)
            let done = Ease.bump(t, 9.8, 10.2, 11.2, 11.8)
            p.squash += -0.04 * done * Ease.wave(t, hz: 1.6)
            p.beakOpen += 0.1 * done
            p.happyEyes = Ease.bump(t, 10.4, 10.8, 11.4, 11.9) * 0.6
            CosyKit.fall(&s, .sweatDrop, t: t, n: 3, a: min(1, (push + sit)) * Ease.smooth(t, 2.0, 5.0), life: 1.2, x: 0.3, spread: 0.3, top: 2.8, size: 0.2, seed: 1900, drift: 0.05)
            if done > 0.01 { s.append(CosyKit.spr(.puff, .head, x: 0.55, y: -0.1, z: 0.6, size: 0.4 * done, alpha: 0.7 * done)) }
        } else {
            let watch = Ease.bump(t, 0.5, 1.0, 10.2, 10.8)
            CosyKit.toward(&p, a * 0.5, yaw: 0.35)
            p.flipperRaiseL = 0.55 * watch
            p.headPitch = 0.06 * watch
            let shake = Ease.bump(t, 3.0, 3.3, 9.0, 9.6)
            p.headYaw += 0.12 * shake * Ease.wave(t, hz: 0.9)
            p.eyeOpen = 1 - 0.15 * shake
            let roll = CosyKit.pulse(t, 6.0, 0.5)
            p.gazeY += 0.7 * roll; p.headPitch += -0.12 * roll
            p.feetLiftR = 0.04 * watch * max(0, Ease.wave(t, hz: 1.5))
            let proud = Ease.bump(t, 10.6, 11.0, 11.6, 11.95)
            p.happyEyes = proud
            let sw = Ease.smooth(t, 0.4, 0.9) * (1 - Ease.smooth(t, 10.4, 10.9))
            s.append(CosyKit.spr(.stopwatch, x: 0.4, y: 1.15, z: 1.2, size: 0.45 * sw, alpha: sw, rot: 0.1 * Ease.wave(t, hz: 1.5)))
            CosyKit.rise(&s, .heart, t: t, t0: 10.8, t1: 11.4, n: 2, life: 1.0, x: CosyKit.mid, spread: 0.2, y0: 2.2, dy: 0.6, size: 0.24, seed: 1950)
        }
        p.sprites = s
        return p
    }
}
