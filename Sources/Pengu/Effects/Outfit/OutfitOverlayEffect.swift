import CoreGraphics
import Foundation

/// The worn outfit's logic, run beside whatever scene effect `EffectsHost` plays: slot fades for the scene rules (a slot a
/// scene replaces shrinks and dithers out over 0.2 s and comes back after), the secondary-motion springs (pom-pom, streamers,
/// scarf tails, bow tie) and the headphone glow. The items themselves are REAL 3D meshes drawn by the Metal renderer
/// (Render/OutfitMeshes + OutfitRenderer), skinned to the head / body nodes, so they follow every yaw, nod, squash and the
/// beat bob; this class only hands the renderer what to draw (`sync(to:)`). It no longer draws anything into the 2D overlay
/// (the old flat art broke when Pengu turned to 3/4 or side view while walking); `OutfitArt` (OutfitItems.swift) now only
/// paints the wardrobe tile thumbnails.
/// Cost: nothing when no item is worn (the host skips `update` and clears the renderer's list).
@MainActor
final class OutfitOverlayEffect: OverlayEffect {
    /// Beat pulse source (0...1 on the beat, decaying; nil = no live beat). Wired by `PetStack` to `BeatSignal.shared`,
    /// kept as a closure so the effects code (and its test harnesses) do not depend on the music code.
    static var beatPulseProvider: (() -> Double?)?

    /// Called when the worn set changes (the host refreshes the overlay; the 3D items need no overlay redraw).
    var onChange: (() -> Void)?
    private(set) var state = OutfitState()
    /// Id of the playing fall scene (nil = none); set by the host each frame. Drives per-scene slot suppression.
    var sceneID: String?

    var isFinished: Bool { false }
    /// The 2D overlay never needs to show for an outfit any more (the items are 3D).
    var isVisible: Bool { false }
    /// True while any item is worn: the host steps `update` and syncs the renderer.
    var isWorn: Bool { state.hasItems }

    // fade per slot (1 = shown)
    private var alpha: [OutfitSlot: Double] = [:]
    /// Live secondary motion handed to the renderer (radians) + the beat glow.
    private(set) var motion = OutfitSwayState()
    private var time = 0.0
    private var pomX = Spring(160, 5), pomY = Spring(160, 5), tie = Spring(220, 6), streamer = Spring(110, 3.2)
    private var prev: (hc: CGPoint, bc: CGPoint, vh: CGVector, vb: CGVector)?

    /// Radians of sway per spring unit (a hard shove of the penguin moves a spring ~0.03-0.07), and the clamps keeping the
    /// tails off the belly and the pom-pom from flipping over.
    static let swayGain = 4.0
    static let tailRange: ClosedRange<Double> = -0.32...0.12

    // MARK: state

    func apply(_ s: OutfitState) {
        guard s != state else { return }
        let had = state.hasItems
        state = s
        for slot in OutfitSlot.allCases where s.worn[slot] == nil { alpha[slot] = nil }
        if !had || !s.hasItems { prev = nil }
        onChange?()
    }

    /// Slots hidden right now (scene rules; empty when the user turned hiding off).
    var suppressed: Set<OutfitSlot> { OutfitLogic.suppressedSlots(sceneID: sceneID, hideInScenes: state.hideInScenes) }
    func slotAlpha(_ slot: OutfitSlot) -> Double { alpha[slot] ?? 1 }

    // MARK: update

    func update(dt: Double, anchors a: PenguinAnchors) {
        guard state.hasItems, dt > 0 else { return }
        time += dt
        // slot fades (scene suppression)
        let hide = suppressed
        for slot in state.worn.keys {
            let cur = alpha[slot] ?? 1, target = hide.contains(slot) ? 0.0 : 1.0
            alpha[slot] = OutfitLogic.fade(cur, toward: target, dt: dt)
        }
        // accelerations of the crown / chest anchors (canvas px / s^2)
        let hc = a.crown, bc = a.chest
        var ah = CGVector.zero, ab = CGVector.zero
        if let p = prev {
            let vh = CGVector(dx: (hc.x - p.hc.x) / dt, dy: (hc.y - p.hc.y) / dt)
            let vb = CGVector(dx: (bc.x - p.bc.x) / dt, dy: (bc.y - p.bc.y) / dt)
            ah = CGVector(dx: (vh.dx - p.vh.dx) / dt, dy: (vh.dy - p.vh.dy) / dt)
            ab = CGVector(dx: (vb.dx - p.vb.dx) / dt, dy: (vb.dy - p.vb.dy) / dt)
            prev = (hc, bc, vh, vb)
        } else {
            prev = (hc, bc, .zero, .zero)
        }
        func cl(_ v: CGFloat) -> Double { max(-9000, min(9000, Double(v))) }
        let (ahx, ahy, abx, aby) = (cl(ah.dx), cl(ah.dy), cl(ab.dx), cl(ab.dy))
        let steps = max(1, min(8, Int((dt * 120).rounded())))
        let h = dt / Double(steps)
        for _ in 0..<steps {
            pomX.step(h, force: -ahx * 0.0016); pomY.step(h, force: -ahy * 0.0016)
            streamer.step(h, force: -ahx * 0.0014)
            tie.step(h, force: -abx * 0.0012 - aby * 0.0003)
        }
        // springs -> angles (+ a slow idle breathing sway so a still penguin is not frozen)
        let g = Self.swayGain, t = time
        func f(_ d: Double) -> Float { Float(d) }
        func lim(_ v: Double, _ r: Double) -> Double { min(r, max(-r, v)) }
        motion.pom = SIMD2(f(lim(-pomX.x * g, 0.45) + 0.025 * sin(t * 1.7)), f(lim(-pomY.x * g * 0.6, 0.3) + 0.015 * sin(t * 1.3 + 1)))
        motion.streamer = SIMD2(f(lim(-streamer.x * g * 1.2, 0.6) + 0.05 * sin(t * 2.3)), f(0.04 * sin(t * 1.9 + 0.5)))
        motion.tail = f(min(Self.tailRange.upperBound, max(Self.tailRange.lowerBound, tie.x * g * 1.0 + 0.03 * sin(t * 1.9))))
        motion.tail2 = f(min(Self.tailRange.upperBound, max(Self.tailRange.lowerBound, tie.x * g * 1.2 + 0.04 * sin(t * 1.9 + 1.1))))
        motion.tie = f(lim(tie.x * g * 0.3, 0.25))
        motion.glow = f(Self.beatPulseProvider?() ?? 0.4)
        motion.time = f(t)
    }

    /// Hands the renderer what to draw this frame: the worn items with their fades, and the live motion.
    /// Clears the renderer's list when nothing is worn.
    func sync(to r: PenguinRenderer) {
        let wear = wearList()
        if r.outfit != wear { r.outfit = wear }
        r.outfitMotion = motion
    }

    /// Worn items in slot order with their fades (hidden slots are left out).
    func wearList() -> [OutfitWear] {
        var wear: [OutfitWear] = []
        for slot in OutfitSlot.allCases {
            guard let id = state.worn[slot] else { continue }
            let a = Float(slotAlpha(slot))
            if a > 0.004 { wear.append(OutfitWear(id: id, fade: a)) }
        }
        return wear
    }

    // MARK: OverlayEffect

    /// Nothing to draw: the items are 3D meshes in the Metal pass.
    func draw(_ ctx: CGContext, size: CGSize, anchors: PenguinAnchors, layer: OverlayLayer) {}
}
