import CoreGraphics
import Foundation

/// Penguin body motion state shared by the scenes (squash spring, tilt spring, hop), as in the prototype's `mkBody`.
struct FallBody {
    var st = Spring(380, 13)
    var rot = Spring(40, 5)
    var hopY = 0.0, hopV = 0.0, hopOn = false

    /// Returns true on the frame the hop bounces off the ground (caller emits dust).
    mutating func hopStep(_ dt: Double) -> Bool {
        guard hopOn else { return false }
        hopV += 1750 * dt; hopY += hopV * dt
        if hopY >= 0 {
            hopY = 0
            if hopV > 70 { hopV = -hopV * 0.22; return true }
            hopV = 0; hopOn = false
        }
        return false
    }
}

/// How the penguin is moved by a scene this frame (prototype px, y down, rotation + = clockwise on screen).
struct BodyDrive {
    var dx = 0.0, dy = 0.0, rot = 0.0
    /// Rotation pivot, px above the feet (the prototype pivots about the belly or the hanging point).
    var pivotUp = 136.0
    var squash = 0.0, scale = 1.0
    /// Horizontal flattening in the body's own frame (1 = none).
    var width = 1.0
}

/// Base class of the four fall scenes (Cool drop, Rescue plane, Propeller hat, Hero cape). A scene is a timeline `t`
/// (durations as in the v3 prototype) plus 60 Hz physics. The penguin's body and eyes go through the brain
/// (`pose`); everything else is drawn by the overlay. Subclasses override `fixedStep` and `drawLayer`.
@MainActor
class FallScene: OverlayEffect {
    // identity / tuning (override in subclasses)
    class var id: String { "" }
    class var title: String { "" }
    class var duration: Double { 4 }
    /// Time at which the penguin touches down in the prototype.
    class var landTime: Double { 3 }
    /// Downward speed clamp of the real window while this scene plays (pt/s).
    class var fallSpeedLimit: CGFloat { 90 }
    /// Minimum drop height (pt) for the scene to be picked.
    class var minHeight: CGFloat { 55 }

    /// Feel constants of how a scene is fitted to a real fall (all in one place).
    enum Tuning {
        /// A short live fall plays the timeline up to this many times faster (intro compressed) so the scene still starts
        /// at its beginning and reaches its landing together with the window. 1 = old behaviour (jump to the landing).
        static let maxTimeScale = 2.0
    }

    /// Downward speed clamp (pt/s) for a live fall from `height` (design pt). Normally `fallSpeedLimit`; for a short fall
    /// it is lowered just enough that the fall lasts `landTime / maxTimeScale` (a slow float instead of a plunge).
    class func fallLimit(forHeight h: CGFloat) -> CGFloat {
        let base = fallSpeedLimit
        guard landTime > 0, h > 0 else { return base }
        let minFall = CGFloat(landTime / Tuning.maxTimeScale)
        return min(base, max(8, h / minFall))
    }

    // timeline
    private(set) var t = 0.0
    /// Always advances (the timeline `t` freezes while a live fall is still in the air); used for cosmetic oscillators.
    private(set) var clock = 0.0
    /// True when the real window is falling: the scene waits in the air for `landed()`.
    var live = false
    private(set) var landed = false
    /// Drop height of a live fall (design pt) and the timeline speed-up that makes a short fall still play its intro.
    private(set) var dropHeight: CGFloat = 0
    var timeScale = 1.0
    private var accum = 0.0
    static let dt = 1.0 / 60

    // shared state
    var body = FallBody()
    var particles = FXParticles()
    var texts: [ComicText] = []
    var shake = 0.0, shk = 11.0
    var anchors = PenguinAnchors()
    var drive = BodyDrive()
    /// Pose channels for the brain (squash/tilt/root offset, eyes, flippers...).
    var pose = ReactionPose()
    /// Virtual world velocity in px/s (prototype's `wv`): the world streams past while the window falls.
    var worldVel = (x: 0.0, y: 0.0)
    private var worldAcc = (x: 0.0, y: 0.0)
    /// Downwash: air pushed away from a point (hat, plane).
    var wash: (x: Double, y: Double, vx: Double, vy: Double, amp: Double)?
    /// Ground contact shadow strength is the Metal renderer's; scenes only report the lift for tests.
    var hover = 0.0

    var isFinished: Bool { t >= type(of: self).duration && !(live && !landed) }

    required init() { setup() }
    func setup() {}

    // MARK: control

    /// A live fall from `height` (design pt) starts. Short falls play the timeline faster (up to `Tuning.maxTimeScale`)
    /// so the intro is compressed instead of skipped; falls taller than the scene just wait in the air as before.
    func configureLive(height h: CGFloat) {
        dropHeight = h
        let type = type(of: self)
        let fall = h / max(1, type.fallLimit(forHeight: h))
        timeScale = type.landTime > 0 ? min(max(type.landTime / Double(fall), 1), Tuning.maxTimeScale) : 1
    }
    /// Per-frame override of the window's fall speed limit (a "carry"); nil = the static `fallLimit(forHeight:)`.
    func liveFallLimit() -> CGFloat? { nil }
    /// What the brain hands to the controller each frame while this live scene is in the air.
    func windowFallLimit() -> CGFloat { liveFallLimit() ?? type(of: self).fallLimit(forHeight: dropHeight) }

    /// The real window touched the floor: jump the timeline to the landing.
    func windowLanded() {
        guard !landed else { return }
        landed = true
        timeScale = 1
        if live { t = max(t, type(of: self).landTime) }
    }
    /// For previews and tests: pretend the window has landed (timeline runs by itself).
    func previewMode() { live = false }

    // MARK: OverlayEffect

    func update(dt: Double, anchors a: PenguinAnchors) {
        anchors = a
        accum += min(dt, 0.1) * (live && !landed ? timeScale : 1)
        var n = 0
        while accum >= Self.dt && n < 12 {
            accum -= Self.dt; n += 1
            let lim = type(of: self).landTime - 0.02
            if live && !landed && t + Self.dt >= lim { /* wait in the air */ } else { t += Self.dt }
            clock += Self.dt
            fixedStep(Self.dt)
            worldAcc.x += worldVel.x * Self.dt; worldAcc.y += worldVel.y * Self.dt
            particles.step(Self.dt)
            texts.removeAll { $0.t0 + $0.dur < t - 0.01 }
            shake *= exp(-Self.dt * shk)
        }
        buildPose()
    }

    func fixedStep(_ dt: Double) {}
    /// Draw this scene's props. `.behind` is under the penguin, `.front` above it.
    func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {}

    func draw(_ ctx: CGContext, size: CGSize, anchors a: PenguinAnchors, layer: OverlayLayer) {
        anchors = a
        ctx.saveGState()
        if layer == .behind { drawWorldBack(ctx) }
        drawLayer(ctx, layer: layer)
        if layer == .front {
            drawNear(ctx, z: 1)
            particles.draw(ctx)
            for tx in texts { Art.comicText(ctx, tx.text, x: tx.x, y: tx.y, rot: tx.rot, size: tx.size, progress: (t - tx.t0) / tx.dur) }
        }
        ctx.restoreGState()
    }

    // MARK: helpers for subclasses

    func say(_ t0: Double, _ text: String, _ x: Double, _ y: Double, rot: Double = -0.08, size: Double = 20, dur: Double = 0.85) {
        texts.append(ComicText(t0: t0, text: text, x: x, y: y, rot: rot, size: size, dur: dur))
    }
    func touchdown(strength: Double) {
        body.st.x = -0.04; body.st.v = -strength; body.hopV = -190; body.hopOn = true
        shake = max(shake, 4); shk = 12
        particles.dust(x: FX.cx - 52, y: FX.base + 3, dir: -1, n: 5); particles.dust(x: FX.cx + 52, y: FX.base + 3, dir: 1, n: 5)
    }
    func bounceDust() {
        particles.dust(x: FX.cx - 52, y: FX.base + 3, dir: -1, n: 3, scale: 0.8)
        particles.dust(x: FX.cx + 52, y: FX.base + 3, dir: 1, n: 3, scale: 0.8)
        body.st.v -= 1.1
    }
    func spark(_ x: Double, _ y: Double, _ s: Double, vx: Double = 0, vy: Double = 0, life: Double, color: FXColor = FXColor(0xfff3b0)) {
        particles.emit(FXParticle(kind: .spark, x: x, y: y, vx: vx, vy: vy, s: s, life: life, color: color))
    }

    // MARK: body pose

    /// Eye and flipper channels set by subclasses before `buildPose` (eyes: wide/happy, flippers, feet).
    var extras = ReactionPose()

    func buildPose() {
        var p = extras
        let d = drive
        let h = d.pivotUp / 2                           // pt above the feet
        let th = -d.rot                                 // root roll: + = counter-clockwise
        let rx = -h * sin(th), ry = h * cos(th)
        let s = d.scale
        let ox = d.dx / 2 + h * 0 - s * rx, oy = -d.dy / 2 + h - s * ry
        let sx = shake * sin(clock * 93) / 2, sy = shake * cos(clock * 71) / 2
        p.rootRoll = th
        p.rootX = (ox + sx) / FallScene.ptPerUnit
        p.rootY = (oy + sy) / FallScene.ptPerUnit
        p.rootScale = s
        p.rootWidth = d.width
        p.squash = d.squash
        pose = p
    }
    /// Points per model unit at the penguin (measured from the camera).
    static let ptPerUnit = 47.0

    // MARK: world (parallax clouds, speed streaks, leaves/feathers)

    private struct Cloud { var x, y, s: Double }
    private struct NearItem { var k: Int; var x, y, s, r, vr: Double; var z: Int; var sw: Double }
    private struct Streak { var x, y, l, a: Double }
    private static let layers: (far: [Cloud], near: [NearItem], streaks: [Streak]) = {
        var r = FXRandom(seed: 11)
        let far = (0..<7).map { _ in Cloud(x: r.next() * FX.W, y: r.next() * (FX.H + 200), s: 0.55 + r.next() * 0.5) }
        let near = (0..<18).map { i in NearItem(k: [0, 1, 2, 2, 1][i % 5], x: r.next() * FX.W, y: r.next() * FX.H, s: 0.7 + r.next() * 0.6, r: r.next() * 6, vr: (r.next() - 0.5) * 3, z: i % 3 == 0 ? 1 : 0, sw: r.next() * 6) }
        let st = (0..<16).map { _ in Streak(x: r.next() * FX.W, y: r.next() * FX.H, l: 0.5 + r.next() * 0.9, a: 0.4 + r.next() * 0.6) }
        return (far, near, st)
    }()

    private func washOff(_ x: Double, _ y: Double, _ k: Double) -> (Double, Double) {
        guard let w = wash, w.amp > 0 else { return (0, 0) }
        let dx = x - w.x, dy = y - w.y, d0 = hypot(dx, dy), d = d0 == 0 ? 1 : d0
        let g = exp(-d * d / (2 * 75 * 75)) * w.amp * k
        return ((dx / d * 30 + w.vx * 0.25) * g, (dy / d * 30 + w.vy * 0.25) * g)
    }
    private func wrap(_ v: Double, _ m: Double) -> Double { ((v.truncatingRemainder(dividingBy: m)) + m).truncatingRemainder(dividingBy: m) }

    /// Parallax clouds/leaves/streaks on or off (measurement tools switch them off: they leave the window on purpose).
    nonisolated(unsafe) static var worldEnabled = true

    private func drawWorldBack(_ ctx: CGContext) {
        guard Self.worldEnabled else { return }
        let sp = hypot(worldVel.x, worldVel.y)
        if sp < 3 { return }
        let ux = worldVel.x / sp, uy = worldVel.y / sp
        let al = 0.35 + 0.65 * FX.clamp(sp / 260)
        for c in Self.layers.far {
            let x = wrap(c.x + worldAcc.x * 0.5, FX.W + 260) - 130, y = wrap(c.y + worldAcc.y * 0.5, FX.H + 240) - 120
            let wo = washOff(x, y, 0.6)
            for p in [(0.0, 0.0, 34.0), (30, -8, 26), (-30, -4, 24), (58, 6, 20), (-58, 8, 18), (8, 10, 28)] {
                let r = p.2 * c.s, X = x + wo.0 + p.0 * c.s, Y = y + wo.1 + p.1 * c.s
                Art.circle(ctx, X, Y, r)
                Art.fillRadial(ctx, [(0, FXColor.white.alpha(0.7 * al * 0.55)), (0.6, FXColor(0xfafaff, a: 0.4 * al * 0.55)), (1, FXColor.white.alpha(0))], CGPoint(x: X, y: Y - r * 0.2), 0, r)
            }
        }
        let a2 = FX.clamp(sp / 260)
        ctx.setLineCap(.round)
        for s in Self.layers.streaks {
            let x = wrap(s.x + worldAcc.x, FX.W), y = wrap(s.y + worldAcc.y, FX.H)
            let len = FX.clamp(sp * 0.07, 6, 95) * s.l
            ctx.beginPath(); ctx.move(to: CGPoint(x: x, y: y)); ctx.addLine(to: CGPoint(x: x - ux * len, y: y - uy * len))
            ctx.setLineWidth(2.2)
            ctx.saveGState(); ctx.replacePathWithStrokedPath(); ctx.clip()
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [FXColor.white.alpha(0.7 * a2 * s.a).cg, FXColor.white.alpha(0).cg] as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: x, y: y), end: CGPoint(x: x - ux * len, y: y - uy * len), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }
        drawNear(ctx, z: 0)
    }

    private func drawNear(_ ctx: CGContext, z: Int) {
        guard Self.worldEnabled else { return }
        let sp = hypot(worldVel.x, worldVel.y)
        if sp < 3 { return }
        let a = FX.clamp(sp / 220)
        for n in Self.layers.near where n.z == z {
            let f = 1.25
            let x = wrap(n.x + worldAcc.x * f + sin(clock * 1.7 + n.sw) * 8, FX.W + 120) - 60
            let y = wrap(n.y + worldAcc.y * f, FX.H + 120) - 60
            let wo = washOff(x, y, 1.1)
            var al = a * (z == 1 ? 0.85 : 0.75)
            if z == 1 {
                let dx = max(0, abs(x - FX.cx) - 105), dy = max(0, abs(y - 262) - 85)
                al *= FX.clamp(hypot(dx, dy) / 30)
            }
            if al < 0.02 { continue }
            ctx.saveGState(); ctx.setAlpha(CGFloat(al)); ctx.translateBy(x: CGFloat(x + wo.0), y: CGFloat(y + wo.1))
            let ang = atan2(worldVel.y, worldVel.x) + .pi
            switch n.k {
            case 2: // puff
                ctx.rotate(by: CGFloat(ang)); let L = 1 + FX.clamp(sp / 900) * 1.1; ctx.scaleBy(x: CGFloat(L), y: 1)
                for p in [(0.0, 0.0, 13.0), (11, -3, 10), (-11, -2, 9)] {
                    let r = p.2 * n.s
                    Art.circle(ctx, p.0 * n.s, p.1 * n.s, r)
                    Art.fillRadial(ctx, [(0, FXColor.white.alpha(0.95)), (1, FXColor.white.alpha(0))], CGPoint(x: p.0 * n.s, y: p.1 * n.s), 0, r)
                }
            case 0: // leaf
                ctx.rotate(by: CGFloat(n.r + clock * n.vr * 2)); ctx.scaleBy(x: CGFloat(n.s), y: CGFloat(n.s * (0.55 + 0.45 * cos(clock * 3 + n.sw))))
                ctx.beginPath(); ctx.move(to: CGPoint(x: -10, y: 0)); ctx.addQuadCurve(to: CGPoint(x: 10, y: 0), control: CGPoint(x: 0, y: -8))
                ctx.addQuadCurve(to: CGPoint(x: -10, y: 0), control: CGPoint(x: 0, y: 8))
                Art.fillLinear(ctx, [(0, FXColor(0x7bc96a)), (1, FXColor(0x3f9a4e))], CGPoint(x: -9, y: 0), CGPoint(x: 9, y: 0))
                ctx.beginPath(); ctx.move(to: CGPoint(x: -10, y: 0)); ctx.addLine(to: CGPoint(x: 10, y: 0)); Art.stroke(ctx, FXColor(0x2d7a3c), 1)
            default: // feather
                ctx.rotate(by: CGFloat(n.r + sin(clock * 2 + n.sw) * 0.7)); ctx.scaleBy(x: CGFloat(n.s), y: CGFloat(n.s))
                ctx.beginPath(); ctx.move(to: CGPoint(x: -12, y: 2)); ctx.addQuadCurve(to: CGPoint(x: 12, y: -1), control: CGPoint(x: -2, y: -9))
                ctx.addQuadCurve(to: CGPoint(x: -12, y: 2), control: CGPoint(x: 2, y: 3))
                ctx.setFillColor(FXColor.white.cg); ctx.setStrokeColor(FXColor(0x7882a0, a: 0.7).cg); ctx.setLineWidth(1); ctx.drawPath(using: .fillStroke)
                ctx.beginPath(); ctx.move(to: CGPoint(x: -13, y: 3)); ctx.addLine(to: CGPoint(x: 10, y: -1)); ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }
}
