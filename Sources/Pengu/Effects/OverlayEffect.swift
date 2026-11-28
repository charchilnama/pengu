import CoreGraphics
import Foundation
import simd

// Vector effects overlay: a transparent, click-through CoreGraphics layer above the Metal penguin.
// Effects are written in PROTOTYPE PIXELS (a 400x480 canvas, y down, = 2x the 200x240 pt window); the host scales to the
// view. `PenguinAnchors` gives the penguin's current landmarks in the same space so props stick to the 3D model.

/// Landmarks of the penguin in prototype pixels (y down), measured from the renderer's current pose each frame.
/// "Left"/"Right" are SCREEN sides (the penguin's own left is screen right).
struct PenguinAnchors: Equatable {
    var eyeLeft = CGPoint(x: 161, y: 267), eyeRight = CGPoint(x: 240, y: 266)
    var crown = CGPoint(x: 199, y: 160)
    var shoulderLeft = CGPoint(x: 137, y: 336), shoulderRight = CGPoint(x: 263, y: 336)
    var handLeft = CGPoint(x: 134, y: 420), handRight = CGPoint(x: 266, y: 420)
    var chest = CGPoint(x: 200, y: 330)
    var feet = CGPoint(x: 200, y: 433)
    /// Screen-plane angle of the eye line (rad, + = clockwise on screen) and px per prototype px (1 = 81 px eye spacing).
    var tilt = 0.0, scale = 0.96

    /// Midpoint between the eyes.
    var head: CGPoint { CGPoint(x: (eyeLeft.x + eyeRight.x) / 2, y: (eyeLeft.y + eyeRight.y) / 2) }

    /// Maps a point in the prototype's penguin-local frame (x right, y negative = up, origin = feet centre, as `ptOf` used)
    /// to overlay px, following the penguin's tilt and squash.
    func local(_ lx: Double, _ ly: Double) -> CGPoint {
        let c = cos(tilt), s = sin(tilt)
        let upx = s, upy = -c
        let sv = scale * 0.9
        return CGPoint(x: feet.x + CGFloat(c * lx * scale + upx * (-ly) * sv), y: feet.y + CGFloat(s * lx * scale + upy * (-ly) * sv))
    }

    /// Measures the renderer's current pose.
    @MainActor
    static func measure(_ r: PenguinRenderer) -> PenguinAnchors {
        func px(_ v: SIMD3<Float>?) -> CGPoint? {
            guard let v else { return nil }
            let p = PetGeometry.project(v)
            return CGPoint(x: p.x * 2, y: (PetGeometry.panelSize.height - p.y) * 2)
        }
        var a = PenguinAnchors()
        if let p = px(r.eyeWorldPoint(side: 1)) { a.eyeLeft = p }
        if let p = px(r.eyeWorldPoint(side: 0)) { a.eyeRight = p }
        if let p = px(r.worldPoint(node: "head", local: SIMD3(0, 1.45, 0.1))) { a.crown = p }
        if let p = px(r.worldPoint(node: "flipper_R", local: .zero)) { a.shoulderLeft = p }
        if let p = px(r.worldPoint(node: "flipper_L", local: .zero)) { a.shoulderRight = p }
        if let p = px(r.worldPoint(node: "flipper_R", local: SIMD3(0, -0.9, 0))) { a.handLeft = p }
        if let p = px(r.worldPoint(node: "flipper_L", local: SIMD3(0, -0.9, 0))) { a.handRight = p }
        if let p = px(r.worldPoint(node: "body", local: SIMD3(0, 1.0, 0.5))) { a.chest = p }
        if let p = px(r.worldPoint(node: "root", local: SIMD3(0, 0, 0.25))) { a.feet = p }
        let dx = Double(a.eyeRight.x - a.eyeLeft.x), dy = Double(a.eyeRight.y - a.eyeLeft.y)
        a.tilt = atan2(dy, dx)
        a.scale = hypot(dx, dy) / 81
        return a
    }
}

enum OverlayLayer { case behind, front }

/// An effect drawn by the overlay. `update` runs once per rendered frame (the effect sub-steps its physics at 60 Hz).
@MainActor
protocol OverlayEffect: AnyObject {
    var isFinished: Bool { get }
    /// Advance by dt seconds. `anchors` = the penguin's landmarks from the previous frame.
    func update(dt: Double, anchors: PenguinAnchors)
    /// Draw one layer into `ctx`, which is y-down with the 400x480 prototype canvas mapped to the window; `size` is that
    /// canvas. `.behind` is drawn in a view UNDER the Metal penguin (cape cloth, far clouds), `.front` above it.
    func draw(_ ctx: CGContext, size: CGSize, anchors: PenguinAnchors, layer: OverlayLayer)
}

/// Owns the current effect, hands the brain its body pose and the overlay its drawing. No effect = zero cost
/// (the view is hidden and nothing redraws).
@MainActor
final class EffectsHost {
    /// Called when the overlay must show/hide or redraw.
    var onChange: (() -> Void)?
    private(set) var effect: (any OverlayEffect)?
    private(set) var anchors = PenguinAnchors()
    /// The brain's callback to react to scene start/stop (fallSpeedLimit).
    var onSceneEnded: (() -> Void)?

    init() { outfit.onChange = { [weak self] in self?.onChange?() } }   // OUTFIT: show / hide / redraw requests

    var isActive: Bool { effect != nil }
    /// OUTFIT: the worn accessories are 3D meshes in the Metal pass; this object keeps their fades, springs and glow and
    /// feeds the renderer (`finishFrame`). The 2D overlay shows only while a scene plays (outfit.isVisible is always false).
    let outfit = OutfitOverlayEffect()
    var isVisible: Bool { effect != nil || outfit.isVisible }
    var scene: FallScene? { effect as? FallScene }

    func play(_ e: any OverlayEffect) { effect = e; onChange?() }
    func stop() {
        guard effect != nil else { return }
        effect = nil
        onSceneEnded?()
        onChange?()
    }

    /// Step the effect; returns the body pose to drive the penguin with (nil = no scene, brain behaves normally).
    func advance(dt: Double) -> ReactionPose? {
        // OUTFIT: tell it which scene plays (slot suppression) and step its springs / fades (no-op when nothing is worn)
        if outfit.isWorn {
            outfit.sceneID = scene.map { type(of: $0).id }
            outfit.update(dt: dt, anchors: anchors)
        }
        guard let e = effect else { return nil }
        e.update(dt: dt, anchors: anchors)
        if e.isFinished { stop(); return nil }
        return (e as? FallScene)?.pose
    }

    /// After the brain posed the renderer: measure the landmarks and request a redraw.
    func finishFrame(renderer: PenguinRenderer) {
        // OUTFIT: hand the renderer the worn 3D items (also clears them when everything was taken off)
        if outfit.isWorn || !renderer.outfit.isEmpty { outfit.sync(to: renderer) }
        guard effect != nil || outfit.isWorn else { return }
        anchors = PenguinAnchors.measure(renderer)
        if effect != nil { onChange?() }
    }

    func draw(_ ctx: CGContext, viewSize: CGSize, layer: OverlayLayer) {
        guard effect != nil else { return }
        ctx.saveGState()
        let k = viewSize.width / CGFloat(FX.W)
        ctx.scaleBy(x: k, y: k)
        let size = CGSize(width: FX.W, height: FX.H)
        effect?.draw(ctx, size: size, anchors: anchors, layer: layer)
        ctx.restoreGState()
    }
}
