// PenguinPoses.swift
// Faithful pure-code port of pengu/src/animation/poses.ts and PenguinAnimator.ts
// (plus the node contract of src/penguin/rig.ts). No rendering.
//
// Conventions
//  - Pose values are Double (JS numbers); node transforms are SIMD3<Float>.
//  - Rotations are Euler angles in radians, applied in three.js default order 'XYZ'.
//  - The TS writes some node properties absolutely and some partially. Anything the
//    TS does NOT overwrite (e.g. root.position.x/z, feet rotation y/z, beak rotation
//    y/z, scales of untouched nodes) is taken from the caller-supplied `PenguinRest`.
//    The TS animator reads footL/footR rest *position* once at init (clone); same here.

import Foundation
import simd

// MARK: - Pose

public struct PenguinPose: Equatable {
    public var rootY: Double = 0
    public var rootRotX: Double = 0
    public var rootRotZ: Double = 0
    /// Body squash/stretch around the ground.
    public var bodyScaleY: Double = 1
    public var bodyScaleXZ: Double = 1
    public var headRotX: Double = 0
    public var headRotY: Double = 0
    public var headRotZ: Double = 0
    /// Outward raise of both flippers (radians, mirrored per side).
    public var flipperOut: Double = penguinFlipperRest
    /// Forward/back flipper swing (rotation about x), per side.
    public var flipperSwingL: Double = 0
    public var flipperSwingR: Double = 0
    public var footLiftL: Double = 0
    public var footLiftR: Double = 0
    public var footStrideL: Double = 0
    public var footStrideR: Double = 0
    public var footPitchL: Double = 0
    public var footPitchR: Double = 0
    /// 0 = normal eyes, 1 = "^ ^" happy eyes.
    public var happyEyes: Double = 0
    public var beakOpen: Double = 0

    public init() {}

    /// Per-component lerp, as lerpPose in the TS (a + (b - a) * k).
    public static func lerp(_ a: PenguinPose, _ b: PenguinPose, _ k: Double) -> PenguinPose {
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        var o = PenguinPose()
        o.rootY = l(a.rootY, b.rootY)
        o.rootRotX = l(a.rootRotX, b.rootRotX)
        o.rootRotZ = l(a.rootRotZ, b.rootRotZ)
        o.bodyScaleY = l(a.bodyScaleY, b.bodyScaleY)
        o.bodyScaleXZ = l(a.bodyScaleXZ, b.bodyScaleXZ)
        o.headRotX = l(a.headRotX, b.headRotX)
        o.headRotY = l(a.headRotY, b.headRotY)
        o.headRotZ = l(a.headRotZ, b.headRotZ)
        o.flipperOut = l(a.flipperOut, b.flipperOut)
        o.flipperSwingL = l(a.flipperSwingL, b.flipperSwingL)
        o.flipperSwingR = l(a.flipperSwingR, b.flipperSwingR)
        o.footLiftL = l(a.footLiftL, b.footLiftL)
        o.footLiftR = l(a.footLiftR, b.footLiftR)
        o.footStrideL = l(a.footStrideL, b.footStrideL)
        o.footStrideR = l(a.footStrideR, b.footStrideR)
        o.footPitchL = l(a.footPitchL, b.footPitchL)
        o.footPitchR = l(a.footPitchR, b.footPitchR)
        o.happyEyes = l(a.happyEyes, b.happyEyes)
        o.beakOpen = l(a.beakOpen, b.beakOpen)
        return o
    }
}

public enum PenguinAnimationState: String, CaseIterable {
    case idle, walk, happy
}

private let TAU = Double.pi * 2
/// Splayed out from the body like the reference plush.
public let penguinFlipperRest: Double = 0.6

// MARK: - Poses (pure functions of time)

public enum PenguinPoses {
    /// Slow breathing, a lazy head drift and relaxed flippers.
    public static func idle(_ t: Double) -> PenguinPose {
        var p = PenguinPose()
        let breath = sin((t * TAU) / 3.2)
        p.bodyScaleY = 1 + 0.022 * breath
        p.bodyScaleXZ = 1 - 0.01 * breath
        p.headRotZ = 0.05 * sin(t * 0.7)
        p.headRotX = 0.03 * sin(t * 0.9 + 1)
        p.headRotY = 0.08 * sin(t * 0.45)
        p.flipperOut = penguinFlipperRest + 0.04 * breath
        return p
    }

    /// In-place waddle: alternating steps, rocking body, counter-swinging flippers.
    public static func walk(_ t: Double) -> PenguinPose {
        var p = PenguinPose()
        let w = t * TAU * 1.6 // step cycles per second
        let s = sin(w)
        let c = cos(w)

        p.footStrideL = 0.16 * s
        p.footStrideR = -0.16 * s
        p.footLiftL = 0.13 * max(0, c)
        p.footLiftR = 0.13 * max(0, -c)
        p.footPitchL = -1.6 * p.footLiftL
        p.footPitchR = -1.6 * p.footLiftR

        p.rootRotZ = -0.13 * c
        p.rootY = 0.04 * abs(c)
        p.rootRotX = 0.05
        p.headRotZ = 0.07 * c
        p.headRotX = -0.04

        p.flipperOut = penguinFlipperRest + 0.08
        p.flipperSwingL = -0.45 * s
        p.flipperSwingR = 0.45 * s
        return p
    }

    /// Hops with squash on landing, flapping raised flippers and a happy face.
    public static func happy(_ t: Double) -> PenguinPose {
        var p = PenguinPose()
        let hopRate = 1.6
        let phase = (t * hopRate).truncatingRemainder(dividingBy: 1) // JS % semantics
        let air = 0.72

        if phase < air {
            let a = phase / air
            p.rootY = 0.42 * sin(a * Double.pi)
            let stretch = sin(a * Double.pi) * 0.06
            p.bodyScaleY = 1 + stretch
            p.bodyScaleXZ = 1 - stretch * 0.5
            let pitch = 0.35 * sin(a * Double.pi)
            p.footPitchL = pitch
            p.footPitchR = pitch
        } else {
            let g = (phase - air) / (1 - air)
            let squash = sin(g * Double.pi) * 0.1
            p.bodyScaleY = 1 - squash
            p.bodyScaleXZ = 1 + squash * 0.6
        }

        let flap = sin(t * TAU * 3.2)
        p.flipperOut = 1.35 + 0.3 * flap
        p.headRotZ = 0.1 * sin(t * TAU * hopRate * 0.5)
        p.headRotX = -0.08
        p.happyEyes = 1
        p.beakOpen = 0.32
        return p
    }

    public static func pose(for state: PenguinAnimationState, at t: Double) -> PenguinPose {
        switch state {
        case .idle: return idle(t)
        case .walk: return walk(t)
        case .happy: return happy(t)
        }
    }
}

// MARK: - Node transforms

/// Plain transform. `rotation` is Euler XYZ radians (three.js default order).
public struct PenguinNodeTransform: Equatable {
    public var position: SIMD3<Float>
    public var rotation: SIMD3<Float>
    public var scale: SIMD3<Float>
    public init(position: SIMD3<Float> = .zero,
                rotation: SIMD3<Float> = .zero,
                scale: SIMD3<Float> = SIMD3<Float>(repeating: 1)) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
    }
}

/// Rest transforms supplied by the caller (from the loaded model / rig).
/// Used for the components the TS leaves untouched, and footL/footR `position`
/// which the TS offsets (rest.y + lift, rest.z + stride).
public struct PenguinRest {
    public var root = PenguinNodeTransform()
    public var body = PenguinNodeTransform()
    public var head = PenguinNodeTransform()
    public var flipperL = PenguinNodeTransform()
    public var flipperR = PenguinNodeTransform()
    public var footL = PenguinNodeTransform()
    public var footR = PenguinNodeTransform()
    public var beakLower = PenguinNodeTransform()
    public init() {}
}

/// Eye state, identical for every eye node in the group.
public struct PenguinEyeState: Equatable {
    public var scale: SIMD3<Float>
    public var visible: Bool
}

/// Everything the TS applyPose writes to the rig.
public struct PenguinRigTransforms: Equatable {
    public var root: PenguinNodeTransform
    public var body: PenguinNodeTransform
    public var head: PenguinNodeTransform
    public var flipperL: PenguinNodeTransform
    public var flipperR: PenguinNodeTransform
    public var footL: PenguinNodeTransform
    public var footR: PenguinNodeTransform
    public var beakLower: PenguinNodeTransform
    /// Applies to every `eyesOpen` node: scale (1, openY, 1), visible = openY > 0.02.
    public var eyesOpen: PenguinEyeState
    /// Applies to every `eyesHappy` node: uniform scale = happyEyes, visible = happyEyes > 0.02.
    public var eyesHappy: PenguinEyeState
}

// MARK: - Animator

private let CROSSFADE_SECONDS = 0.35
private let BLINK_SECONDS = 0.14

private func smoothstep(_ x: Double) -> Double { x * x * (3 - 2 * x) }

/// Seeded LCG: seed = 20261012; next = (seed*1664525 + 1013904223) mod 2^32; value = seed / 2^32.
public func makePenguinSeededRNG(seed: UInt32 = 20261012) -> () -> Double {
    var s = UInt64(seed)
    return {
        s = (s &* 1664525 &+ 1013904223) % 4294967296
        return Double(s) / 4294967296.0
    }
}

public final class PenguinAnimator {
    public private(set) var state: PenguinAnimationState = .idle
    private var previous: PenguinAnimationState = .idle
    private var fade: Double = 1
    private var time: Double = 0
    private var nextBlink: Double = 1.5
    private var blinkT: Double = -1
    /// Playback speed of the walk cycle (1 = normal): the walking speed setting makes the stride follow the ground.
    public var walkRate: Double = 1
    /// Walk step phase: an integer value is a foot landing (3.2 steps per second at rate 1, see `PenguinPoses.walk`).
    /// Read by the music groove layer to put the steps on the beat (it only changes `walkRate`; the cycle stays continuous).
    public var walkStepPhase: Double { time * 3.2 - 0.5 }

    private let rest: PenguinRest
    private let random: () -> Double

    /// Current blended pose (after the latest `update`; idle(0) before the first).
    public private(set) var pose: PenguinPose = PenguinPose()
    /// Current eye openness 0..1 from the blink timer (before happy-eye damping).
    public private(set) var eyeOpen: Double = 1
    /// Current per-node transforms (after the latest `update`).
    public private(set) var transforms: PenguinRigTransforms

    public init(rest: PenguinRest = PenguinRest(),
                random: @escaping () -> Double = makePenguinSeededRNG()) {
        self.rest = rest
        self.random = random
        let p = PenguinPoses.idle(0)
        self.pose = p
        self.transforms = PenguinAnimator.makeTransforms(p, eyeOpen: 1, rest: rest)
    }

    public var current: PenguinAnimationState { state }

    public func setState(_ next: PenguinAnimationState) {
        if next == state { return }
        previous = state
        state = next
        fade = 0
    }

    public func update(dt rawDt: Double) {
        let dt = max(0, rawDt)
        time += state == .walk ? dt * walkRate : dt
        fade = min(1, fade + dt / CROSSFADE_SECONDS)

        let to = PenguinPoses.pose(for: state, at: time)
        let blended = fade < 1
            ? PenguinPose.lerp(PenguinPoses.pose(for: previous, at: time), to, smoothstep(fade))
            : to

        eyeOpen = updateBlink(dt)
        pose = blended
        transforms = PenguinAnimator.makeTransforms(blended, eyeOpen: eyeOpen, rest: rest)
    }

    /// Returns eye openness 0..1.
    private func updateBlink(_ dt: Double) -> Double {
        if blinkT < 0 {
            nextBlink -= dt
            if nextBlink <= 0 {
                blinkT = 0
                // Occasionally double-blink, otherwise wait 2-5 s.
                nextBlink = random() < 0.2 ? 0.25 : 2 + random() * 3
            }
            return 1
        }
        blinkT += dt / BLINK_SECONDS
        if blinkT >= 1 {
            blinkT = -1
            return 1
        }
        return abs(1 - 2 * blinkT) // 1 -> 0 -> 1
    }

    /// Port of applyPose.
    private static func makeTransforms(_ p: PenguinPose, eyeOpen: Double, rest r: PenguinRest) -> PenguinRigTransforms {
        func f(_ v: Double) -> Float { Float(v) }

        var root = r.root
        root.position.y = f(p.rootY)
        root.rotation = SIMD3<Float>(f(p.rootRotX), 0, f(p.rootRotZ))

        var body = r.body
        body.scale = SIMD3<Float>(f(p.bodyScaleXZ), f(p.bodyScaleY), f(p.bodyScaleXZ))

        var head = r.head
        head.rotation = SIMD3<Float>(f(p.headRotX), f(p.headRotY), f(p.headRotZ))

        var flipperL = r.flipperL
        flipperL.rotation = SIMD3<Float>(f(p.flipperSwingL), 0, f(p.flipperOut))
        var flipperR = r.flipperR
        flipperR.rotation = SIMD3<Float>(f(p.flipperSwingR), 0, f(-p.flipperOut))

        var footL = r.footL
        footL.position = SIMD3<Float>(r.footL.position.x,
                                      r.footL.position.y + f(p.footLiftL),
                                      r.footL.position.z + f(p.footStrideL))
        footL.rotation.x = f(p.footPitchL)
        var footR = r.footR
        footR.position = SIMD3<Float>(r.footR.position.x,
                                      r.footR.position.y + f(p.footLiftR),
                                      r.footR.position.z + f(p.footStrideR))
        footR.rotation.x = f(p.footPitchR)

        let openY = max(0.05, eyeOpen) * (1 - p.happyEyes)
        let eyesOpen = PenguinEyeState(scale: SIMD3<Float>(1, f(openY), 1), visible: openY > 0.02)
        let eyesHappy = PenguinEyeState(scale: SIMD3<Float>(repeating: f(p.happyEyes)),
                                        visible: p.happyEyes > 0.02)

        var beak = r.beakLower
        beak.rotation.x = f(p.beakOpen)

        return PenguinRigTransforms(root: root, body: body, head: head,
                                    flipperL: flipperL, flipperR: flipperR,
                                    footL: footL, footR: footR, beakLower: beak,
                                    eyesOpen: eyesOpen, eyesHappy: eyesHappy)
    }
}
