import Foundation
import simd

// P2 reaction clips. A reaction is a PURE function of time that returns extra pose channels added on top of whatever
// the brain is already doing (idle, blink, cursor gaze). Reactions live in their own files (Reactions/*.swift), one
// per clip, so they can be written and tuned independently, previewed offscreen (tools/brainlab `react:<name>`) and
// played live from the menu bar (Pengu > Play Reaction).
//
// Sign conventions (same as PenguinBrain): root yaw > 0 turns the face toward screen right; head yaw > 0 looks right;
// head pitch > 0 looks DOWN; flipper raise > 0 lifts the flipper up/out; squash > 0 stretches tall (volume kept).

// MARK: - Sprites (props and particles)

/// Things drawn around the penguin by a reaction: hearts, sparkles, a question mark, a keyboard, confetti...
/// They are billboards (always facing the camera) drawn by the renderer from a procedurally generated atlas.
enum SpriteKind: Int, CaseIterable {
    // feelings
    case heart, heartBroken, sparkle, star, glow
    // punctuation / text
    case question, exclamation, ellipsis, hmm, brrr, zzz, note
    // thoughts and ideas
    case lightbulb, thoughtBubble, thoughtDot
    // body effects
    case sweatDrop, coldDrop, puff, dizzyStars, impact
    // party
    case confettiRect, confettiCircle, confettiTriangle, streamer, partyPopper, balloon
    case partyHat, firework, giftBox, trophy, bunting
    case cake, banner, spotlight, discoBall
    // work
    case keyboard, laptopBack, keyPress
    // pop text
    case popText
    // ---- couple scenes (round 2). Appended at the end so existing raw values stay put. Artwork: Render/SpriteAtlas.swift.
    // effects and feelings
    case steam, angerMark, flower, bouquet, shiverLines, windLines, snowflake, raindrop, firefly, shootingStar, footprints, splat, puddle
    // weapons and gags
    case hammer, swingArc, shield, fryingPan, anvil, pie, lightningBolt, springFlower, whoopeeCushion, fakeSpider
    // floor and snow
    case bananaPeel, icePatch, snowPile, snowball, snowman
    // food and drink
    case fish, fishBone, iceCream, mug, picnicBasket
    // props
    case cameraFlash, clock, comb, paperPlane, rocket, net, blanket, umbrella, throne, ruleBook, shoppingBag, ball
    case stopwatch, guitar, bee, butterfly, rock, scoreCard, bug, bigScarf
    // ---- couple scenes v3 (docs/COUPLE_DUDU_PLAN.md WP5). Appended; artwork in Render/SpriteAtlas.swift (+ Resources/sprites/<kind>.svg)
    case scarfLong, blanketDrape, tearDrop, bumpLump, hitStar, dustPuff, speedLines, gloveL, gloveR, hairBowProp, heartSmall, shiverMarks, angerVein, creamDab
}

/// Where a sprite's position is measured from (model units; the penguin is about 2.6 tall, facing +z toward the camera).
enum SpriteAnchor { case root, head, world }

struct ReactionSprite: Equatable {
    var kind: SpriteKind
    var anchor: SpriteAnchor = .head
    /// Offset from the anchor in model units. +x = screen right, +y = up, +z = toward the camera (in front of the penguin).
    var x = 0.0, y = 0.0, z = 0.0
    /// Height in model units (width follows the artwork's aspect ratio).
    var size = 0.4
    /// Rotation in the screen plane (radians, + = counter-clockwise), 1 = fully opaque, tint multiplies the artwork colour.
    var rotation = 0.0
    var alpha = 1.0
    var tint = SIMD3<Double>(1, 1, 1)
    /// Horizontal flip (e.g. a streamer curling the other way).
    var flipX = false
    /// Drawn in front of the penguin (default) or behind it.
    var front = true
}

/// Extra channels a reaction adds this frame. Everything defaults to "no change".
struct ReactionPose: Equatable {
    // head (radians, added to the brain's head rotation)
    var headYaw = 0.0, headPitch = 0.0, headRoll = 0.0
    // eyes: gaze offset added to the cursor gaze (-1...1), eye openness multiplier (1 = unchanged, 0 = closed,
    // up to ~1.15 = wide), "^ ^" happy eyes 0...1 (max'ed with the brain's)
    var gazeX = 0.0, gazeY = 0.0
    var eyeOpen = 1.0
    var happyEyes = 0.0
    // beak: lower beak opening (radians)
    var beakOpen = 0.0
    // flippers: raise (z, radians, + = out/up), swing (x, radians, verified in the lab: NEGATIVE = forward) per side. "L" is the penguin's left (+x).
    var flipperRaiseL = 0.0, flipperRaiseR = 0.0
    var flipperSwingL = 0.0, flipperSwingR = 0.0
    // body: squash/stretch (+ = taller and thinner), lean (pitch, + = forward), root offset in model units, roll/yaw
    var squash = 0.0
    var bodyLean = 0.0
    var rootX = 0.0, rootY = 0.0
    var rootRoll = 0.0, rootYaw = 0.0
    /// Uniform scale of the whole penguin (1 = unchanged; fall scenes only).
    var rootScale = 1.0
    /// Extra horizontal scale of the whole penguin in its own frame (1 = unchanged; wall-splat flattening).
    var rootWidth = 1.0
    // feet: rotation about x (+ tips toes down/back, - tips toes forward), lift (model units, + = up)
    var feetRotL = 0.0, feetRotR = 0.0
    var feetLiftL = 0.0, feetLiftR = 0.0

    // face (couple scenes v3, docs/COUPLE_DUDU_PLAN.md WP1). All 0 = unchanged. Rendered by PenguinRenderer.
    /// Brow per eye: -1 sad (inner end up), 0 none, +1 angry (inner end down). `browLift` raises / lowers both.
    var browL = 0.0, browR = 0.0, browLift = 0.0
    /// `> <` squeezed eyes, `— —` flat closed eyes, tongue out of the lower beak, tears welling, extra cheek blush, lowered lids (all 0...1).
    var squeeze = 0.0, lineEyes = 0.0, tongue = 0.0, tear = 0.0, blush = 0.0, lidDroop = 0.0
    /// Couple scenes: which window is ordered in front this frame (nil = no change). Used by the preview tool now, by PetController later.
    var inFront: Bool? = nil

    /// Props and particles for this frame (pure function of time, like everything else).
    var sprites: [ReactionSprite] = []

    static let neutral = ReactionPose()

    /// Blend toward neutral by weight 0...1 (used for fade in / out).
    func weighted(_ w: Double) -> ReactionPose {
        var p = self
        p.headYaw *= w; p.headPitch *= w; p.headRoll *= w
        p.gazeX *= w; p.gazeY *= w
        p.eyeOpen = 1 + (eyeOpen - 1) * w
        p.happyEyes *= w
        p.beakOpen *= w
        p.flipperRaiseL *= w; p.flipperRaiseR *= w; p.flipperSwingL *= w; p.flipperSwingR *= w
        p.squash *= w; p.bodyLean *= w; p.rootX *= w; p.rootY *= w; p.rootRoll *= w; p.rootYaw *= w
        p.rootScale = 1 + (rootScale - 1) * w
        p.rootWidth = 1 + (rootWidth - 1) * w
        p.feetRotL *= w; p.feetRotR *= w; p.feetLiftL *= w; p.feetLiftR *= w
        p.browL *= w; p.browR *= w; p.browLift *= w
        p.squeeze *= w; p.lineEyes *= w; p.tongue *= w; p.tear *= w; p.blush *= w; p.lidDroop *= w
        for i in p.sprites.indices { p.sprites[i].alpha *= w }
        return p
    }

    /// Adds another pose fragment on top (helpers in ContactKit / BeatKit return fragments): additive channels sum,
    /// eyeOpen / rootScale / rootWidth multiply, sprites concatenate, the last non-nil `inFront` wins.
    func adding(_ o: ReactionPose) -> ReactionPose {
        var p = self
        p.headYaw += o.headYaw; p.headPitch += o.headPitch; p.headRoll += o.headRoll
        p.gazeX += o.gazeX; p.gazeY += o.gazeY
        p.eyeOpen *= o.eyeOpen
        p.happyEyes = max(p.happyEyes, o.happyEyes)
        p.beakOpen += o.beakOpen
        p.flipperRaiseL += o.flipperRaiseL; p.flipperRaiseR += o.flipperRaiseR
        p.flipperSwingL += o.flipperSwingL; p.flipperSwingR += o.flipperSwingR
        p.squash += o.squash; p.bodyLean += o.bodyLean
        p.rootX += o.rootX; p.rootY += o.rootY; p.rootRoll += o.rootRoll; p.rootYaw += o.rootYaw
        p.rootScale *= o.rootScale; p.rootWidth *= o.rootWidth
        p.feetRotL += o.feetRotL; p.feetRotR += o.feetRotR; p.feetLiftL += o.feetLiftL; p.feetLiftR += o.feetLiftR
        p.browL += o.browL; p.browR += o.browR; p.browLift += o.browLift
        p.squeeze = max(p.squeeze, o.squeeze); p.lineEyes = max(p.lineEyes, o.lineEyes)
        p.tongue = max(p.tongue, o.tongue); p.tear = max(p.tear, o.tear)
        p.blush = max(p.blush, o.blush); p.lidDroop = max(p.lidDroop, o.lidDroop)
        if o.inFront != nil { p.inFront = o.inFront }
        p.sprites += o.sprites
        return p
    }
}

/// One reaction clip. Implement as an `enum` with static members (no instances).
protocol PetReaction {
    /// Menu / lab name, lowercase with dashes, e.g. "love", "head-scratch".
    static var name: String { get }
    /// Menu title, e.g. "Love".
    static var title: String { get }
    /// Seconds. The clip is played once; `pose(at:)` is called with t in 0...duration.
    static var duration: Double { get }
    /// True when the pet must stand still while it plays (the controller stops walks and hops).
    static var staysStill: Bool { get }
    /// Pure function of time. Should be ~neutral at t = 0 and t = duration (the player also fades in/out over 0.12 s).
    static func pose(at t: Double) -> ReactionPose
}

extension PetReaction {
    static var staysStill: Bool { true }
}

/// Smooth helpers for writing clips.
enum Ease {
    static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
    /// 0 -> 1 smooth (smoothstep) between a and b.
    static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double {
        let t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t)
    }
    /// Rises over [a, b], holds, falls over [c, d].
    static func bump(_ x: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        smooth(x, a, b) * (1 - smooth(x, c, d))
    }
    /// Sine wave at `hz`, phase in radians.
    static func wave(_ t: Double, hz: Double, phase: Double = 0) -> Double { sin(2 * .pi * hz * t + phase) }
}

/// Deterministic pseudo-random numbers for particles (same value for the same seed, so clips stay pure functions of time).
enum Hash {
    /// 0...1 from an integer seed.
    static func unit(_ seed: Int) -> Double {
        var x = UInt64(truncatingIfNeeded: seed) &* 0x9E3779B97F4A7C15
        x ^= x >> 30; x = x &* 0xBF58476D1CE4E5B9
        x ^= x >> 27; x = x &* 0x94D049BB133111EB
        x ^= x >> 31
        return Double(x >> 11) / Double(1 << 53)
    }
    /// -1...1 from an integer seed.
    static func signed(_ seed: Int) -> Double { unit(seed) * 2 - 1 }
}

/// Plays one reaction at a time and hands the current pose to the brain.
struct ReactionPlayer {
    private(set) var type: (any PetReaction.Type)?
    private(set) var t = 0.0
    private static let fade = 0.12

    var isPlaying: Bool { type != nil }
    var staysStill: Bool { type?.staysStill ?? false }

    mutating func play(_ reaction: any PetReaction.Type) { type = reaction; t = 0 }
    mutating func stop() { type = nil; t = 0 }

    /// Advances time and returns the pose to apply (neutral when nothing plays).
    mutating func update(dt: Double) -> ReactionPose {
        guard let type else { return .neutral }
        t += dt
        if t >= type.duration { stop(); return .neutral }
        let w = min(1, t / Self.fade, (type.duration - t) / Self.fade)
        return type.pose(at: t).weighted(Ease.clamp01(w))
    }
}
