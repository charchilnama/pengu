import Foundation
import simd

// Golden vectors for the reaction clips and the helpers they use.

let poseChannels = ["t", "headYaw", "headPitch", "headRoll", "gazeX", "gazeY", "eyeOpen", "happyEyes", "beakOpen",
                    "flipperRaiseL", "flipperRaiseR", "flipperSwingL", "flipperSwingR", "squash", "bodyLean",
                    "rootX", "rootY", "rootRoll", "rootYaw", "rootScale", "rootWidth",
                    "feetRotL", "feetRotR", "feetLiftL", "feetLiftR"]
let spriteChannels = ["kind", "anchor", "x", "y", "z", "size", "rotation", "alpha", "tintR", "tintG", "tintB", "flipX", "front"]
let anchorNames = ["root", "head", "world"]

func poseRow(_ t: Double, _ p: ReactionPose) -> J { .nums(poseValues(t, p)) }

func poseValues(_ t: Double, _ p: ReactionPose) -> [Double] {
    [t, p.headYaw, p.headPitch, p.headRoll, p.gazeX, p.gazeY, p.eyeOpen, p.happyEyes, p.beakOpen,
           p.flipperRaiseL, p.flipperRaiseR, p.flipperSwingL, p.flipperSwingR, p.squash, p.bodyLean,
           p.rootX, p.rootY, p.rootRoll, p.rootYaw, p.rootScale, p.rootWidth,
           p.feetRotL, p.feetRotR, p.feetLiftL, p.feetLiftR]
}

func spriteRow(_ s: ReactionSprite) -> J {
    let anchor: Int
    switch s.anchor { case .root: anchor = 0; case .head: anchor = 1; case .world: anchor = 2 }
    return .arr([.int(s.kind.rawValue), .int(anchor), .num(s.x), .num(s.y), .num(s.z), .num(s.size), .num(s.rotation),
                 .num(s.alpha), .num(s.tint.x), .num(s.tint.y), .num(s.tint.z), .int(s.flipX ? 1 : 0), .int(s.front ? 1 : 0)])
}

/// Sample times t = i / 60 up to the duration, plus the exact duration as the last sample.
func clipTimes(_ duration: Double) -> [Double] {
    var ts: [Double] = []
    var i = 0
    while Double(i) / 60 < duration { ts.append(Double(i) / 60); i += 1 }
    ts.append(duration)
    return ts
}

func exportClips() -> J {
    var clips: [J] = []
    for c in ReactionCatalog.all {
        let times = clipTimes(c.duration)
        var rows: [J] = [], sprites: [J] = []
        for t in times {
            let p = c.pose(at: t)
            rows.append(poseRow(t, p))
            sprites.append(.arr(p.sprites.map(spriteRow)))
        }
        clips.append(.obj([("name", .str(c.name)), ("title", .str(c.title)), ("duration", .num(c.duration)),
                           ("staysStill", .bool(c.staysStill)), ("sampleCount", .int(times.count)),
                           ("rows", .arr(rows)), ("sprites", .arr(sprites))]))
    }
    return .obj([
        ("schemaVersion", .int(1)),
        ("generatedFrom", .str(generatedFromText)),
        ("description", .str("Every clip of ReactionCatalog.all (menu order) sampled at t = i/60 s (i = 0 ...) plus a final sample at exactly t = duration. pose(at:) is a pure function of t: replay each t and compare every channel.")),
        ("tolerance", .obj([("abs", .num(1e-8)), ("note", .str("double math; 9-significant-digit rounding in this file is below 1e-8 for values under 10"))])),
        ("channels", .strs(poseChannels)),
        ("spriteChannels", .strs(spriteChannels)),
        ("spriteLayout", .str("sprites[i] is the list of sprite rows for rows[i]: [kind index into spriteKinds, anchor index into anchors, x, y, z, size, rotation, alpha, tintR, tintG, tintB, flipX 0/1, front 0/1], in draw order (order matters)")),
        ("anchors", .strs(anchorNames)),
        ("spriteKinds", .strs(SpriteKind.allCases.map { String(describing: $0) })),
        ("clips", .arr(clips)),
    ])
}

/// ReactionPlayer envelope: the pose the player returns for a fixed dt sequence (fade in/out 0.12 s, sprite alpha weighted).
func exportPlayer() -> J {
    var out: [J] = []
    for c in ReactionCatalog.all {
        for dt in [1.0 / 60, 1.0 / 30] {
            var player = ReactionPlayer()
            player.play(c)
            var rows: [J] = [], alphaSums: [Double] = [], spriteCounts: [Int] = []
            var t = 0.0
            var frame = 0
            while player.isPlaying {
                let p = player.update(dt: dt)
                t += dt
                frame += 1
                rows.append(poseRow(Double(frame) * dt, p))
                alphaSums.append(p.sprites.reduce(0) { $0 + $1.alpha })
                spriteCounts.append(p.sprites.count)
                if frame > 100_000 { fail("ReactionPlayer did not finish for \(c.name)") }
            }
            // Keep the first and last 24 frames (the fade windows) and every 10th frame between.
            var keep: [Int] = []
            for i in 0..<rows.count where i < 24 || i >= rows.count - 24 || i % 10 == 0 { keep.append(i) }
            out.append(.obj([("clip", .str(c.name)), ("dt", .num(dt)), ("frames", .int(rows.count)),
                             ("frameIndex", .ints(keep.map { $0 + 1 })),
                             ("rows", .arr(keep.map { rows[$0] })),
                             ("spriteAlphaSum", .nums(keep.map { alphaSums[$0] })),
                             ("spriteCount", .ints(keep.map { spriteCounts[$0] }))]))
        }
    }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("description", .str("ReactionPlayer.play(clip) then update(dt) repeated until it stops. Row i of a case is the returned pose after frame frameIndex[i] (1-based); its t column is frameIndex*dt. The final frame returns the neutral pose and the player stops (frames = number of update calls including that one).")),
        ("tolerance", .obj([("abs", .num(1e-8))])),
        ("channels", .strs(poseChannels)),
        ("cases", .arr(out)),
    ])
}

func exportHelpers() -> J {
    // Hash: SplitMix64-style, the most likely port bug (UInt64 wrap arithmetic).
    let seeds: [Int] = Array(-8...40) + [100, 255, 256, 1000, 4096, 65_535, 65_536, 123_456, 1 << 20, 1 << 31, 1 << 32, 1 << 40,
                                         1 << 53, 1 << 62, Int.max, Int.min, Int.min + 1, -(1 << 40), -123_456_789]
    let hash: [J] = seeds.map { .obj([("seed", .int($0)), ("unit", .num(Hash.unit($0))), ("signed", .num(Hash.signed($0)))]) }
    // Exact 53-bit mantissa value as an integer so a C# port can compare bit-exactly (unit * 2^53).
    let hashExact: [J] = seeds.map { .obj([("seed", .int($0)), ("mantissa53", .int(Int(Hash.unit($0) * 9_007_199_254_740_992)))]) }

    let xs = stride(from: -0.5, through: 1.5, by: 0.125).map { $0 }
    var ease: [J] = []
    for x in xs {
        ease.append(.obj([("x", .num(x)), ("clamp01", .num(Ease.clamp01(x))),
                          ("smooth_0.2_0.8", .num(Ease.smooth(x, 0.2, 0.8))),
                          ("smooth_0_1", .num(Ease.smooth(x, 0, 1))),
                          ("bump_0.1_0.3_0.6_0.9", .num(Ease.bump(x, 0.1, 0.3, 0.6, 0.9)))]))
    }
    var wave: [J] = []
    for hz in [0.5, 1.0, 2.5, 7.0] { for t in [0.0, 0.1, 0.25, 0.7, 1.3, 3.9] { for ph in [0.0, 1.0] {
        wave.append(.obj([("t", .num(t)), ("hz", .num(hz)), ("phase", .num(ph)), ("value", .num(Ease.wave(t, hz: hz, phase: ph)))]))
    } } }

    let ts = stride(from: -0.1, through: 1.3, by: 0.05).map { $0 }
    var bm: [J] = []
    for x in ts {
        bm.append(.obj([("x", .num(x)),
                        ("smoothstep", .num(BrainMath.smoothstep(x))),
                        ("hopSquash", .num(BrainMath.hopSquash(x))),
                        ("alertSquash", .num(BrainMath.alertSquash(x))),
                        ("envelope_1.2_0.2_0.3", .num(BrainMath.envelope(x, duration: 1.2, attack: 0.2, release: 0.3))),
                        ("shake_1.2_3", .num(BrainMath.shake(x, duration: 1.2, cycles: 3))),
                        ("landingSquash_0.2", .num(BrainMath.landingSquash(amp: 0.2, t: x)))]))
    }
    var amp: [J] = []
    for s in [0.0, 100, 400, 800, 1400, 2400] { amp.append(.obj([("speed", .num(s)), ("landingAmp", .num(BrainMath.landingAmp(speed: s)))])) }
    var appr: [J] = []
    for (c, tg, rate, dt) in [(0.0, 1.0, 6.0, 1.0 / 60), (0.3, -0.2, 18.0, 1.0 / 30), (1.0, 1.0, 8.0, 0.1), (0.5, 0.5, 4.0, 0.0), (0, 1, -3, 0.1)] {
        appr.append(.obj([("current", .num(c)), ("target", .num(tg)), ("rate", .num(rate)), ("dt", .num(dt)),
                          ("value", .num(BrainMath.approach(c, tg, rate: rate, dt: dt)))]))
    }
    var gaze: [J] = []
    for (dx, dy) in [(0.0, 0.0), (100.0, -50.0), (250.0, 250.0), (-800.0, 30.0), (1e5, -1e5)] {
        let g = BrainMath.gaze(from: CGVector(dx: dx, dy: dy))
        gaze.append(.obj([("dx", .num(dx)), ("dy", .num(dy)), ("x", .num(g.x)), ("y", .num(g.y))]))
    }
    var lerpCases: [J] = []
    for (a, b, k) in [(0.0, 1.0, 0.25), (-2.0, 6.0, 0.5), (3.0, 3.0, 0.9), (1.0, 0.0, 1.5)] {
        lerpCases.append(.obj([("a", .num(a)), ("b", .num(b)), ("k", .num(k)), ("value", .num(BrainMath.lerp(a, b, k)))]))
    }

    // Seeded RNGs (LCG): first 100 values each. makeBrainRNG(7) is the brain's idle schedule; the penguin one drives blinks.
    let bg = makeBrainRNG(seed: 7); let pg = makePenguinSeededRNG()
    let brainRNG = (0..<100).map { _ in bg() }
    let penguinRNG = (0..<100).map { _ in pg() }

    // BlinkScheduler with the brain RNG: eye openness at 60 Hz for 20 s.
    var sched = BlinkScheduler(random: makeBrainRNG(seed: 7))
    var blink: [Double] = []
    for _ in 0..<1200 { blink.append(sched.update(dt: 1.0 / 60)) }

    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("abs", .num(1e-9)), ("exactIntegers", .str("hashMantissa53 and the RNG sequences must match to the last bit (integer arithmetic then one division); compare RNG values with abs 1e-15"))])),
        ("hash", .arr(hash)),
        ("hashMantissa53", .arr(hashExact)),
        ("ease", .arr(ease)),
        ("easeWave", .arr(wave)),
        ("brainMath", .arr(bm)),
        ("brainMathLandingAmp", .arr(amp)),
        ("brainMathApproach", .arr(appr)),
        ("brainMathGaze", .arr(gaze)),
        ("brainMathLerp", .arr(lerpCases)),
        ("makeBrainRNG_seed7_first100", .nums(brainRNG)),
        ("makePenguinSeededRNG_default_first100", .nums(penguinRNG)),
        ("blinkScheduler", .obj([("description", .str("BlinkScheduler(random: makeBrainRNG(seed: 7)); eyeOpen returned by update(dt: 1/60), 1200 frames")),
                                 ("eyeOpen", .nums(blink))])),
    ])
}

/// Base poses and the PenguinAnimator (seeded blink, crossfade) with a default PenguinRest.
func exportBasePoses() -> J {
    func poseNums(_ p: PenguinPose) -> [Double] {
        [p.rootY, p.rootRotX, p.rootRotZ, p.bodyScaleY, p.bodyScaleXZ, p.headRotX, p.headRotY, p.headRotZ, p.flipperOut,
         p.flipperSwingL, p.flipperSwingR, p.footLiftL, p.footLiftR, p.footStrideL, p.footStrideR, p.footPitchL, p.footPitchR,
         p.happyEyes, p.beakOpen]
    }
    let channels = ["rootY", "rootRotX", "rootRotZ", "bodyScaleY", "bodyScaleXZ", "headRotX", "headRotY", "headRotZ", "flipperOut",
                    "flipperSwingL", "flipperSwingR", "footLiftL", "footLiftR", "footStrideL", "footStrideR", "footPitchL", "footPitchR",
                    "happyEyes", "beakOpen"]
    var states: [J] = []
    for st in PenguinAnimationState.allCases {
        var rows: [J] = []
        for i in 0...240 { let t = Double(i) / 60; rows.append(.nums([t] + poseNums(PenguinPoses.pose(for: st, at: t)))) }
        states.append(.obj([("state", .str(st.rawValue)), ("rows", .arr(rows))]))
    }
    // Animator: scripted state changes, dt = 1/60 for 30 s with the default seeded RNG. Logged every 6th frame
    // (10 Hz) plus every frame of the first 60 (crossfade) so blinks and the crossfade are both visible.
    let anim = PenguinAnimator()
    var rows: [J] = [], frameIdx: [Int] = []
    for f in 1...1800 {
        let t = Double(f) / 60
        if f == 1 { anim.setState(.walk) }
        if f == 300 { anim.walkRate = 1.4 }
        if f == 600 { anim.setState(.happy) }
        if f == 900 { anim.setState(.idle); anim.walkRate = 1 }
        if f == 1200 { anim.setState(.walk) }
        if f == 1500 { anim.setState(.idle) }
        anim.update(dt: 1.0 / 60)
        if f <= 60 || f % 6 == 0 {
            frameIdx.append(f)
            rows.append(.nums([t, anim.eyeOpen] + poseNums(anim.pose)))
        }
    }
    // Node transforms (Float) of the final default-rest animator for the same three base poses at t = 0.5.
    func tr(_ n: PenguinNodeTransform) -> J {
        .nums([Double(n.position.x), Double(n.position.y), Double(n.position.z),
               Double(n.rotation.x), Double(n.rotation.y), Double(n.rotation.z),
               Double(n.scale.x), Double(n.scale.y), Double(n.scale.z)])
    }
    var rigs: [J] = []
    for st in PenguinAnimationState.allCases {
        let a = PenguinAnimator()
        a.setState(st)
        for _ in 0..<120 { a.update(dt: 1.0 / 60) }   // 2 s: crossfade finished
        let r = a.transforms
        rigs.append(.obj([("state", .str(st.rawValue)), ("afterSeconds", .num(2)), ("eyeOpen", .num(a.eyeOpen)),
                          ("root", tr(r.root)), ("body", tr(r.body)), ("head", tr(r.head)),
                          ("flipperL", tr(r.flipperL)), ("flipperR", tr(r.flipperR)),
                          ("footL", tr(r.footL)), ("footR", tr(r.footR)), ("beakLower", tr(r.beakLower)),
                          ("eyesOpenScaleY", .num(Double(r.eyesOpen.scale.y))), ("eyesOpenVisible", .bool(r.eyesOpen.visible)),
                          ("eyesHappyScale", .num(Double(r.eyesHappy.scale.x))), ("eyesHappyVisible", .bool(r.eyesHappy.visible))]))
    }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("abs", .num(1e-8)), ("rigTransformsAbs", .num(1e-5)), ("note", .str("rigTransforms are Float (SIMD3<Float>)"))])),
        ("poseChannels", .strs(channels)),
        ("basePoses", .arr(states)),
        ("animatorScript", .str("PenguinAnimator() with PenguinRest() defaults and makePenguinSeededRNG(); dt = 1/60 per frame; frame 1 setState(walk); frame 300 walkRate = 1.4; frame 600 setState(happy); frame 900 setState(idle) and walkRate = 1; frame 1200 setState(walk); frame 1500 setState(idle). State changes happen BEFORE update(dt:) of that frame.")),
        ("animatorColumns", .strs(["t", "eyeOpen"] + channels)),
        ("animatorFrameIndex", .ints(frameIdx)),
        ("animatorRows", .arr(rows)),
        ("rigTransformsLayout", .str("each node = [px, py, pz, rotX, rotY, rotZ, sx, sy, sz] (rotation: Euler XYZ radians)")),
        ("rigTransforms", .arr(rigs)),
    ])
}

/// Couple-mode clips (visits, scenes, screen turn, throwing). Sampled at 10 Hz to keep the file small.
func exportCoupleClips() -> J {
    let face = ["browL", "browR", "browLift", "squeeze", "lineEyes", "tongue", "tear", "blush", "lidDroop", "inFront"]
    let plain = CoupleClips.all.filter { !$0.name.hasSuffix("-l") }
    let mirrored = Array(CoupleClips.all.filter { $0.name.hasSuffix("-l") }.prefix(12))
    var clips: [J] = []
    for c in plain + mirrored {
        var times: [Double] = []
        var i = 0
        while Double(i) / 10 < c.duration { times.append(Double(i) / 10); i += 1 }
        times.append(c.duration)
        var rows: [J] = [], sprites: [J] = []
        for t in times {
            let p = c.pose(at: t)
            let front: Double = p.inFront.map { $0 ? 1 : 0 } ?? -1
            rows.append(.nums(poseValues(t, p) + [p.browL, p.browR, p.browLift, p.squeeze, p.lineEyes, p.tongue, p.tear, p.blush, p.lidDroop, front]))
            sprites.append(.arr(p.sprites.map(spriteRow)))
        }
        clips.append(.obj([("name", .str(c.name)), ("duration", .num(c.duration)), ("staysStill", .bool(c.staysStill)),
                           ("rows", .arr(rows)), ("sprites", .arr(sprites))]))
    }
    return .obj([
        ("schemaVersion", .int(1)),
        ("generatedFrom", .str(generatedFromText)),
        ("description", .str("Every CoupleClips.all clip whose name does not end in -l, then the first 12 mirrored (-l) ones to check the mirror rule. Sampled at t = i/10 s plus t = duration. rows = reaction_clips channels + faceChannels (inFront: -1 unset, 0 behind, 1 in front). Sprite rows as in reaction_clips.json.")),
        ("tolerance", .obj([("abs", .num(1e-8))])),
        ("channels", .strs(poseChannels + face)),
        ("spriteKinds", .strs(SpriteKind.allCases.map { String(describing: $0) })),
        ("clips", .arr(clips)),
    ])
}
