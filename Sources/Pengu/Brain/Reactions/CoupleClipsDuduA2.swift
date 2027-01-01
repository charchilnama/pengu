import Foundation
import simd

enum CoupleClipsDuduA2 {
    static let all: [any PetReaction.Type] = CosyKit.duo(DuduBigSqueeze.self) + CosyKit.duo(DuduSorryHug.self)
}

// MARK: - 3. big squeeze (plan D3)

/// She bounces, crouches, runs in and flying-hugs him (hit-stop, oof face), squeezes and sways, releases; he ends dizzy, she proud.
enum DuduBigSqueeze: CosyDuo {
    static let base = "dudu-big-squeeze"
    static let title = "Dudu: big squeeze"
    static let content = 2.92
    static let duration = content + 0.08
    static let hitT = 1.10
    static let hits = [(at: 1.10, stop: 0.08)]
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        let R = BeatKit.ramp
        var s: [ReactionSprite] = []
        let impact = BeatKit.hit(u, at: hitT, stop: 0, decay: 0.3)
        let squeezeOn = BeatKit.hold(u, 1.18, 2.1, ramp: 0.1)
        let sway = sin(2 * .pi * 0.85 * (u - 1.25)) * R(u, 1.3, 1.5) * (1 - R(u, 1.95, 2.1))
        if !him {
            // bounce on the spot (anticipation builds), crouch, run, spread arms, wrap
            let bounce = BeatKit.hold(u, 0.05, 0.62, ramp: 0.08)
            let amp = 0.03 + 0.06 * R(u, 0.05, 0.6)
            p.rootY = amp * abs(sin(2 * .pi * 2.5 * t)) * bounce
            p.squash = 0.05 * bounce * sin(2 * .pi * 5 * t)
            let face = R(u, 0.0, 0.4)
            p.rootYaw = 0.8 * face
            p.gazeX = 0.6 * face
            p.eyeOpen = 1 + 0.15 * R(u, 0.3, 0.6)
            let crouch = BeatKit.hold(u, 0.62, 0.78, ramp: 0.05)
            let run = R(u, 0.72, hitT)
            p.rootX = DKA.k(u, [(0, 0), (0.55, 0), (0.72, -0.3), (hitT, 0.35)])
            p.squash += -0.15 * crouch + 0.1 * R(u, 0.8, 0.9) * (1 - R(u, 1.0, hitT))
            p.bodyLean = -0.12 * crouch + 0.2 * run * (1 - R(u, 1.0, 1.25))
            let open = R(u, 0.78, 0.95) * (1 - R(u, hitT, hitT + 0.1))
            p.flipperRaiseL = 1.4 * open; p.flipperRaiseR = 1.4 * open
            p.flipperSwingL = -0.2 * open; p.flipperSwingR = -0.2 * open
            p.beakOpen = 0.1 * R(u, 0.7, 0.9) * (1 - R(u, 1.2, 1.3))
            p.rootY += 0.1 * BeatKit.pulse(u, at: 0.74, width: 0.3) * (1 - R(u, 1.0, hitT))
            let hg = R(u, hitT, hitT + 0.12)
            let rx = p.rootX
            p = p.adding(ContactKit.hugWrap(hg))
            // she keeps her landing spot through the squeeze, then hops back to her start on the release
            p.rootX = u < hitT ? rx : 0.35 * (1 - R(u, 2.1, 2.5))
            p.rootRoll += 0.09 * sway
            p.headRoll += -0.1 * hg * (1 - R(u, 2.1, 2.3)) + 0.05 * sway
            p.rootYaw = 0.8 * face
            p.happyEyes = R(u, hitT + 0.05, hitT + 0.15) * (1 - R(u, 2.3, 2.5)) + 0.0
            p.blush = 0.6 * R(u, 1.2, 1.5)
            p.rootY += 0.02 * squeezeOn * sin(2 * .pi * 1.7 * u)
            // release: two hops, proud chest-out pose
            let rel = R(u, 2.1, 2.3)
            p.flipperRaiseL += -1.0 * rel * (1 - 0)
            p.flipperRaiseR += -1.0 * rel
            p.rootY += 0.12 * (BeatKit.pulse(u, at: 2.25, width: 0.3) + BeatKit.pulse(u, at: 2.52, width: 0.3))
            let proud = R(u, 2.4, 2.65)
            p.headPitch = -0.18 * proud
            p.bodyLean += -0.1 * proud
            p.flipperRaiseL += 0.8 * proud; p.flipperRaiseR += 0.8 * proud
            p.flipperSwingL += 0.4 * proud; p.flipperSwingR += 0.4 * proud
            p.happyEyes = max(p.happyEyes, R(u, 2.2, 2.35))
            p.beakOpen += 0.08 * BeatKit.hold(u, 2.2, 2.6, ramp: 0.1)
            // run effects behind her
            let fx = BeatKit.hold(u, 0.78, hitT, ramp: 0.04)
            if fx > 0.01 {
                s.append(CosyKit.spr(.speedLines, .head, x: -0.95, y: -0.4, z: 0.9, size: 0.5, alpha: 0.85 * fx))
                s.append(CosyKit.spr(.dustPuff, .root, x: -0.15 - 0.1 * ((u * 6).truncatingRemainder(dividingBy: 1)), y: 0.12, z: 0.9, size: 0.3, alpha: 0.7 * fx))
            }
        } else {
            // unaware (looks away, sways), spots her late, flattened, squeezed, wobbles after, dizzy
            let spot = R(u, 0.78, 0.9)
            p.gazeX = -0.3 * (1 - spot) + 0.9 * spot
            p.rootYaw = 0.2 + 0.5 * spot
            p.rootRoll = 0.03 * sin(2 * .pi * 0.8 * t) * (1 - spot)
            p.eyeOpen = 1 + 0.2 * spot * (1 - R(u, hitT, hitT + 0.02))
            p.beakOpen = 0.08 * spot * (1 - R(u, hitT, hitT + 0.02))
            p.flipperRaiseL = 0.9 * spot * (1 - R(u, hitT, hitT + 0.05)); p.flipperRaiseR = 0.9 * spot * (1 - R(u, hitT, hitT + 0.05))
            p.bodyLean = -0.08 * spot * (1 - R(u, hitT, hitT + 0.05))
            // hit: flat squash, pushed back, then arms wrapped by her
            let r = u - BeatKit.reactionDelay
            p.squash = -0.22 * impact
            p.rootX = -0.1 * impact + 0.12 * R(u, 1.3, 1.6) * (1 - R(u, 2.1, 2.4))
            p.squash += -0.08 * squeezeOn * (0.5 + 0.5 * sin(2 * .pi * 0.85 * u))
            let ooh = R(r, hitT, hitT + 0.05) * (1 - R(u, 2.0, 2.2))
            p.squeeze = 0.75 * ooh
            p.tongue = 0.45 * ooh
            p.beakOpen += 0.14 * ooh
            p.browLift = -0.3 * ooh
            let lift = R(u, 1.25, 1.45) * (1 - R(u, 2.1, 2.3))
            p.rootY = 0.05 * lift
            p.rootRoll += 0.09 * sway + (-0.06) * lift
            p.headRoll = -0.2 * lift + 0.05 * sway
            p.flipperRaiseL += 1.2 * lift * (0.7 + 0.3 * sin(2 * .pi * 4 * u))
            p.flipperRaiseR += 1.2 * lift * (0.7 - 0.3 * sin(2 * .pi * 4 * u))
            p.feetLiftL = 0.08 * lift * (0.6 + 0.4 * sin(2 * .pi * 2 * u)); p.feetLiftR = 0.08 * lift * (0.6 - 0.4 * sin(2 * .pi * 2 * u))
            // release: wobble back, dizzy gaze circle
            p.rootRoll += 0.1 * BeatKit.wobble(u, at: 2.1, hz: 2.5, damp: 3)
            p.headRoll += 0.12 * BeatKit.wobble(u, at: 2.15, hz: 2, damp: 2.5)
            let dz = R(u, 2.2, 2.35) * (1 - R(u, 2.85, 2.92))
            p.gazeX += 0.7 * dz * cos(2 * .pi * 1.6 * (u - 2.2))
            p.gazeY = 0.5 * dz * sin(2 * .pi * 1.6 * (u - 2.2))
            p.lidDroop = 0.3 * dz
            p.eyeOpen *= 1 - 0.1 * dz
            p.beakOpen += 0.06 * dz
            p.rootYaw += -0.2 * dz
            // impact puff at the contact (his window)
            if u >= hitT, u < hitT + 0.5 {
                let a = (u - hitT) / 0.5
                s.append(CosyKit.spr(.dustPuff, .root, x: 0.95, y: 0.2, z: 1.0, size: 0.3 + 0.2 * a, alpha: 0.9 * (1 - R(a, 0.4, 1))))
            }
            p.inFront = u > 1.6 && u < 2.25
        }
        p.sprites = s
        return p.weighted(R(t, 0, 0.08) * (1 - R(t, duration - 0.25, duration)))
    }
}

// MARK: - 4. smack, sulk, sorry hug (plan D4)

/// She smacks him (anger vein, wind-up, hit-stop, hit star), he gets a bump and puppy eyes, she regrets, pats the bump, hugs.
/// Ending: hug with the bump still on his head.
enum DuduSorryHug: CosyDuo {
    static let base = "dudu-sorry-hug"
    static let title = "Dudu: sorry hug"
    static let content = 3.42
    static let duration = content + 0.08
    static let hitT = 0.85
    static let hits = [(at: 0.85, stop: 0.08)]
    static func pose(him: Bool, t: Double) -> ReactionPose {
        let u = BeatKit.hitStop(t, hits: hits)
        var p = ReactionPose()
        let R = BeatKit.ramp
        var s: [ReactionSprite] = []
        let impact = BeatKit.hit(u, at: hitT, stop: 0, decay: 0.3)
        let pat = BeatKit.hold(u, 2.05, 2.7, ramp: 0.15)
        let hug = R(u, 2.7, 3.05)
        let rock = sin(2 * .pi * 0.9 * (u - 2.9)) * R(u, 2.9, 3.1)
        if !him {
            // annoyed: brows, flat eyes, foot tap, anger vein
            let an = R(u, 0.08, 0.3) * (1 - R(u, hitT + 0.1, hitT + 0.3))
            p.browL = an; p.browR = an
            p.lineEyes = 0.4 * R(u, 0.08, 0.3) * (1 - R(u, hitT, hitT + 0.1))
            p.feetRotL = 0.35 * abs(sin(2 * .pi * 3 * t)) * BeatKit.hold(u, 0.12, 0.45, ramp: 0.05)
            p.rootYaw = 0.7 * R(u, 0.2, 0.55)
            p.gazeX = 0.5 * R(u, 0.15, 0.45)
            // wind up the near flipper, smack
            let wind = R(u, 0.42, 0.72) * (1 - R(u, hitT - 0.03, hitT + 0.02))
            let sl = R(u, hitT - 0.1, hitT) * (1 - R(u, 1.15, 1.45))
            p.bodyLean = -0.15 * wind
            p.flipperRaiseL = 1.5 * wind
            p.flipperRaiseR = 1.6 * wind
            p.flipperSwingR = 0.6 * wind
            p.flipperSwingL = 0.8 * wind
            p.rootX = 0.0
            p = p.adding(ContactKit.slap(sl))
            p.flipperRaiseR += 1.0 * sl; p.flipperSwingR += -0.8 * sl
            p.rootX = 0.4 * sl * (1 - R(u, 1.4, 1.8)) + 0.1 * R(u, 2.0, 2.6) * (1 - hug)
            p.squash = -0.08 * wind + 0.08 * impact
            // regret: browns turn sad, vein gone, tear, head down, guilty twiddle
            let rg = R(u, hitT + 0.1, 1.5)
            let gl = rg * (1 - R(u, 2.0, 2.2))
            p.browL = p.browL + (-0.5) * rg * (1 - R(u, 2.75, 3.0)); p.browR = p.browL
            p.tear = 0.35 * R(u, 1.3, 1.7) * (1 - R(u, 2.75, 3.1))
            p.headPitch = 0.3 * gl
            p.flipperRaiseL += 0.6 * gl; p.flipperRaiseR += 0.6 * gl
            p.flipperSwingL += -0.6 * gl + 0.15 * gl * sin(2 * .pi * 2 * u)
            p.flipperSwingR += -0.6 * gl - 0.15 * gl * sin(2 * .pi * 2 * u)
            p.eyeOpen = 1 - 0.1 * gl
            p.rootRoll += 0.05 * gl * sin(2 * .pi * 1.0 * u)
            // steps in, pats his head, hugs
            p = p.adding(ContactKit.patHead(phase: 2 * .pi * 2.4 * u, pat * (1 - hug)))
            p = p.adding(ContactKit.hugWrap(hug))
            p.rootX += 0.04
            p.rootRoll += 0.05 * rock
            p.happyEyes = R(u, 2.9, 3.1)
            p.headPitch += 0.1 * pat
            if an > 0.02 {
                s.append(CosyKit.spr(.angerVein, .head, x: 0.28, y: 0.8, z: 0.9, size: 0.3 * (0.8 + 0.2 * R(u, 0.1, 0.3)), alpha: an))
            }
            let mid = R(u, 0.95, 1.2) * (1 - R(u, 3.2, 3.4))
            p.rootX += 0.03 * mid * sin(2 * .pi * 1.5 * u)
            p.squash += 0.015 * mid * sin(2 * .pi * 3.0 * u + 1)
            p.inFront = (u > 2.05 && u < 2.7) ? true : nil
        } else {
            // oblivious, smacked (flat squash, head snap away, star), bump, rub with a squeezed face
            p.rootYaw = 0.25 * R(u, 0.2, 0.6) + 0.3 * R(u, 1.9, 2.2)
            p.gazeX = 0.1
            p.rootX = -0.1 * impact + 0.07 * hug
            p.headRoll = 0.45 * impact
            p.headYaw = -0.3 * impact
            p.headPitch = 0.3 * impact
            p.squash = -0.28 * impact
            p.rootRoll = 0.12 * impact
            p.eyeOpen = 1
            let r = u - BeatKit.reactionDelay
            let ouch = R(r, hitT, hitT + 0.05) * (1 - R(u, 1.4, 1.6))
            p.squeeze = 0.85 * ouch
            p.beakOpen = 0.1 * ouch
            let rub = R(u, 1.05, 1.3) * (1 - R(u, 1.95, 2.15))
            p.flipperRaiseL = 1.6 * rub
            p.flipperSwingL = -0.35 * rub + 0.25 * rub * sin(2 * .pi * 2.5 * u)
            p.headPitch += 0.12 * rub
            p.headRoll += 0.12 * rub
            p.squash += -0.03 * rub
            // puppy eyes
            let pup = R(u, 1.45, 1.75) * (1 - R(u, 2.7, 3.0))
            p.eyeOpen = 1 + 0.15 * pup
            p.browL = -1.0 * pup; p.browR = -1.0 * pup
            p.tear = 0.8 * pup
            p.gazeX += 0.5 * pup; p.gazeY = 0.45 * pup
            p.headPitch += -0.12 * pup
            // pat then hug
            p.rootYaw += 0.15 * hug
            let hw = ContactKit.hugWrap(hug)
            p.flipperRaiseL += hw.flipperRaiseL; p.flipperRaiseR += hw.flipperRaiseR
            p.flipperSwingL += hw.flipperSwingL; p.flipperSwingR += hw.flipperSwingR
            p.headRoll += -0.15 * hug + 0.04 * rock
            p.rootRoll += -0.1 * hug + 0.05 * rock
            p.happyEyes = R(u, 2.9, 3.1)
            // props: hit star at the impact, then the bump stays to the end
            if u >= hitT, u < hitT + 0.5 {
                let a = (u - hitT) / 0.5
                s.append(CosyKit.spr(.hitStar, .head, x: 0.2, y: 0.95, z: 1.0, size: 0.58 - 0.1 * a, alpha: 1 - R(a, 0.6, 1), rot: 0.2))
            }
            let bump = R(u, 1.0, 1.2) * (1 - R(t, duration - 0.2, duration))
            if bump > 0.01 { s.append(CosyKit.spr(.bumpLump, .head, x: 0.3, y: 0.68, z: 0.9, size: 0.34 * bump, alpha: bump)) }
            let mid = R(u, 0.95, 1.2) * (1 - R(u, 3.2, 3.4))
            p.rootRoll += 0.03 * mid * sin(2 * .pi * 1.6 * u)
            p.squash += 0.015 * mid * sin(2 * .pi * 3.2 * u)
            p.inFront = (u > 0.5 && u < 2.05) || u >= 2.7 ? true : nil
        }
        let br = R(t, 0.05, 0.3) * (1 - R(t, duration - 0.35, duration - 0.1))
        p.squash += 0.012 * br * sin(2 * .pi * 2.2 * t)
        p.rootRoll += 0.02 * br * sin(2 * .pi * 1.1 * t + (him ? 0 : 1.5))
        p.sprites = s
        return p.weighted(R(t, 0, 0.08) * (1 - R(t, duration - 0.3, duration)))
    }
}
