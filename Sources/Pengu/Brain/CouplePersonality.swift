import Foundation

/// How a couple pet moves and behaves (him vs her). `neutral` = today's single penguin: nothing changes without a couple.
/// The brain reads it every frame (PenguinBrain.personality); PetController sets it from the pet's couple role.
struct CouplePersonality: Equatable, Sendable {
    /// Multiplier on the walk speed the controller plans (1 = unchanged). Use `scaledWalkSpeed(_:)`.
    var walkSpeed = 1.0
    /// Multiplier on the waddle sway while walking (1 = unchanged).
    var waddle = 1.0
    /// Extra little bounce per step, 0 = none.
    var stepBounce = 0.0
    /// Multiplier on the blink rate.
    var blinkRate = 1.0
    /// Idle-clip preference weights by clip name (missing = 1). Used by the random idle reactions.
    var idleWeights: [String: Double] = [:]
    /// Pitch multiplier for chirps / pops (1 = unchanged).
    var voicePitch = 1.0
    /// Constant resting head tilt in radians (0 = none). Fades out while walking, sleeping or carried.
    var headTilt = 0.0

    static let neutral = CouplePersonality()

    /// Him: goofy, a bit slower, big waddle, no hop, head tilted, scratches his head and stretches, lower voice.
    static let him = CouplePersonality(
        walkSpeed: 0.92, waddle: 1.25, stepBounce: 0, blinkRate: 0.85,
        idleWeights: ["head-scratch": 2.4, "stretch": 1.8, "tired": 1.8, "wink": 0.8, "love": 0.7],
        voicePitch: 0.86, headTilt: 0.07)

    /// Her: quick, confident, small hops in her step, blinks and winks a lot, higher voice.
    static let her = CouplePersonality(
        walkSpeed: 1.1, waddle: 0.85, stepBounce: 0.35, blinkRate: 1.3,
        idleWeights: ["wink": 2.6, "love": 2.0, "stretch": 1.6, "head-scratch": 0.5, "tired": 0.4],
        voicePitch: 1.18, headTilt: 0)

    // MARK: pure helpers (the brain and the tests use these)

    /// Planned walk speed scaled by the personality (PetController: `speed = personality.scaledWalkSpeed(planned)`).
    func scaledWalkSpeed(_ planned: Double) -> Double { planned * Self.sane(walkSpeed, 0.5, 2) }

    /// cos of the walk cycle at `stepPhase` (PenguinAnimator.walkStepPhase): matches PenguinPoses.walk's `c`.
    static func walkCos(stepPhase: Double) -> Double { cos(Double.pi * (stepPhase + 0.5)) }

    /// Extra root roll (rad) on top of the base waddle `-0.13 * c`: waddle 1 -> 0, 1.25 -> bigger sway, 0.85 -> smaller.
    func extraWaddleRoll(c: Double) -> Double { (Self.sane(waddle, 0, 3) - 1) * -0.13 * c }

    /// Extra root lift per step (same unit as PenguinPoses.walk's rootY = 0.04 * |c|).
    func extraStepLift(c: Double) -> Double { Self.sane(stepBounce, 0, 2) * 0.06 * abs(c) }

    /// Blink clock multiplier (1 = unchanged).
    var blinkClock: Double { Self.sane(blinkRate, 0.3, 3) }

    /// Weighted idle-reaction pick for `roll` in 0..<1. Empty weights: the uniform pick the scheduler makes.
    func pickIdle(roll: Double, from names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let r = min(max(roll, 0), 0.999_999)
        guard !idleWeights.isEmpty else { return names[min(names.count - 1, Int(r * Double(names.count)))] }
        let w = names.map { max(0, idleWeights[$0] ?? 1) }
        let total = w.reduce(0, +)
        guard total > 0 else { return names[min(names.count - 1, Int(r * Double(names.count)))] }
        var x = r * total
        for (i, v) in w.enumerated() { if x < v { return names[i] }; x -= v }
        return names[names.count - 1]
    }

    private static func sane(_ v: Double, _ lo: Double, _ hi: Double) -> Double { v.isFinite ? min(max(v, lo), hi) : 1 }
}
