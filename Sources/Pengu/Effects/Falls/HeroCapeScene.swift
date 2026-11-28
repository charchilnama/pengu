import CoreGraphics
import Foundation

/// 4) Hero cape: crouch + launch, banking flight with a 3D verlet cape (normal-shaded), landing with a gust,
/// hero pose, "ta-da!" and a shine on the clasp.
final class HeroCapeScene: FallScene {
    override class var id: String { "cape" }
    override class var title: String { "Hero cape" }
    override class var duration: Double { 4.6 }
    override class var landTime: Double { 3.25 }
    /// Glides (holds almost still in the air) while flying; the window sinks at a gentle 60 pt/s.
    override class var fallSpeedLimit: CGFloat { 60 }

    private static let NC = 11, NR = 15
    private let LD = 3.25, TL = 0.42
    private let cloth = Cloth(cols: HeroCapeScene.NC, rows: HeroCapeScene.NR, w0: 110, w1: 200, height: 175)
    private var inited = false
    private var yF = 0.0, vyF = 0.0, fl = 0.0, vy = 900.0
    private var launched = false, didLand = false, ta = false
    private var clasp: Double?
    private var gust: Double?
    private var pins: [CGPoint] = Array(repeating: .zero, count: HeroCapeScene.NC)

    override func fixedStep(_ dt: Double) {
        let NC = Self.NC
        fl = FX.ease(FX.seg(t, TL, TL + 0.55)) * (1 - FX.ease(FX.seg(t, 2.75, LD)))
        vy = t < TL ? 900 : t < TL + 0.45 ? 900 * (1 - FX.ease(FX.seg(t, TL, TL + 0.45))) : t < LD - 0.3 ? 0 : t < LD ? 170 * FX.seg(t, LD - 0.3, LD - 0.15) : 0
        worldVel = (-900 * fl * (1 + 0.1 * sin(clock * 7)), -vy)
        if t >= TL && !launched { launched = true; body.st.v += 3.4; shake = 1.2; shk = 10; say(TL, "whoosh!", 72, 70, rot: -0.12) }
        if t >= LD && !didLand {
            didLand = true; body.st.x = -0.07; body.st.v = -3.6; shake = 5; shk = 11
            particles.dust(x: FX.cx - 60, y: FX.base + 3, dir: -1, n: 6, scale: 1.2); particles.dust(x: FX.cx + 60, y: FX.base + 3, dir: 1, n: 6, scale: 1.2)
            say(LD, "thud!", 62, 436, rot: -0.08, size: 22); gust = LD
        }
        if t >= LD + 0.6 && !ta { ta = true; say(LD + 0.6, "ta-da!", 300, 92, rot: 0.1, size: 20, dur: 0.9); clasp = LD + 0.65 }
        // flight path and body attitude (banks into the climb / dive, lags behind with a spring)
        let yNew = -34 * fl - 20 * fl * sin((t - 0.9) * 2.6) + sin(clock * 3) * 3 * fl
        let vyRaw = (yNew - yF) / dt
        vyF += (vyRaw - vyF) * 0.25; yF = yNew
        let xF = 14 * fl * sin((t - 0.9) * 2.2)
        let antic = FX.seg(t, 0.1, 0.2) * (1 - FX.seg(t, TL - 0.02, TL + 0.06)), hold = t >= LD && t < LD + 0.6 ? 1.0 : 0.0
        let rT = 1.25 * fl + 0.0016 * vyF * fl - 0.14 * antic + (hold > 0 ? 0.05 : 0)
        body.rot.k = t < TL + 0.7 ? 42 : 48
        body.rot.step(dt, target: rT, force: t < TL ? sin(clock * 10) * 3 * FX.seg(t, 0.04, 0.12) * (1 - antic) : 0)
        body.st.step(dt, target: t < 0.1 ? 0.05 : antic > 0.3 ? -0.12 : hold > 0 ? -0.17 : fl > 0.5 ? 0.03 : 0)
        _ = body.hopStep(dt)
        drive = BodyDrive(dx: xF + 36 * fl, dy: yF + body.hopY, rot: body.rot.x, pivotUp: 144, squash: body.st.x, scale: 1 - 0.3 * fl)

        var e = ReactionPose()
        if t < 0.12 { e.eyeOpen = 1.15; e.gazeY = 0.4 } else if t < LD { e.eyeOpen = 1.0; e.gazeX = 0.9 } else { e.happyEyes = 1 }
        // flippers: arms stretched forward in flight, fists up on the hero pose
        let heroPose = t >= LD ? FX.seg(t, LD + 0.1, LD + 0.4) * (1 - FX.seg(t, LD + 1.2, LD + 1.5)) : 0
        e.flipperRaiseL = 0.9 * fl + 0.9 * heroPose; e.flipperRaiseR = e.flipperRaiseL
        e.bodyLean = 0
        extras = e

        // cape: pinned along the shoulders (measured anchors), wind from flight, billow on landing
        let a = anchors, upx = sin(a.tilt), upy = -cos(a.tilt)
        for i in 0..<NC {
            let k = Double(i) / Double(NC - 1)
            pins[i] = CGPoint(x: Double(a.shoulderLeft.x) + Double(a.shoulderRight.x - a.shoulderLeft.x) * k + upx * 14,
                              y: Double(a.shoulderLeft.y) + Double(a.shoulderRight.y - a.shoulderLeft.y) * k + upy * 14)
        }
        if !inited { inited = true; cloth.initialise(pins: pins) }
        let gu = gust.map { FX.clamp(1 - (t - $0) / 0.3) } ?? 0
        let wind = (-1400 * fl - 90 * sin(clock * 20) * fl, -60 * fl + sin(clock * 3.1) * 500 * fl - 1700 * gu)
        cloth.k = 0.72 + 0.28 * fl
        let tb = 1.0 * fl + 0.25 * (t >= LD && t < LD + 0.8 ? 1 : 0) + 0.12
        for _ in 0..<2 { cloth.step(dt / 2, pins: pins, wind: wind, gravity: fl > 0.2 ? 260 : 1000, turbulence: tb, time: clock, limits: (12, 10, 388, 436)) }
    }

    override func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {
        if layer == .behind {
            cloth.draw(ctx, color: FXColor(0xe8365d), sheen: 1)
            return
        }
        let NC = Self.NC
        if t < 0.12 { Props.worriedBrows(ctx, anchors, brow: 1, sweat: (t * 3).truncatingRemainder(dividingBy: 1)) }
        else if t < LD { Props.worriedBrows(ctx, anchors, brow: -0.9, sweat: nil) }
        for i in [0, NC - 1] {
            let p = pins[i]
            ctx.saveGState(); ctx.translateBy(x: p.x, y: p.y)
            ctx.beginPath(); Art.circle(ctx, 0, 0, 6.5)
            Art.fillRadial(ctx, [(0, FXColor(0xfff1a8)), (0.55, FXColor(0xffd93d)), (1, FXColor(0xc48a00))], CGPoint(x: -2, y: -2), 0, 8)
            ctx.beginPath(); Art.circle(ctx, 0, 0, 6.5); Art.stroke(ctx, FXColor(0x8a6a00), 1.5)
            ctx.restoreGState()
        }
        if let c = clasp, t >= c, t < c + 0.55 {
            let k = (t - c) / 0.55, p = pins[NC - 1]
            Art.sparkle(ctx, Double(p.x) + 4, Double(p.y) - 2, 17 * sin(k * .pi))
            ctx.saveGState(); ctx.setAlpha(CGFloat(sin(k * .pi) * 0.7)); ctx.setLineWidth(2); ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.beginPath(); ctx.move(to: CGPoint(x: p.x - 26, y: p.y - 2)); ctx.addLine(to: CGPoint(x: p.x + 34, y: p.y - 2))
            ctx.move(to: CGPoint(x: p.x + 4, y: p.y - 28)); ctx.addLine(to: CGPoint(x: p.x + 4, y: p.y + 24)); ctx.strokePath()
            ctx.restoreGState()
        }
    }
}
