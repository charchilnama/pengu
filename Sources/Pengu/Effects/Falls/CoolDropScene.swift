import CoreGraphics
import Foundation

/// 1) Cool drop: pilot chute -> canopy opens -> sunglasses -> pendulum swing -> flare and collapse on landing.
final class CoolDropScene: FallScene {
    override class var id: String { "cool" }
    override class var title: String { "Cool drop" }
    override class var duration: Double { 4.7 }
    override class var landTime: Double { 3.3 }
    override class var fallSpeedLimit: CGFloat { 90 }

    private let OP = 0.78, LD = 3.3
    private let cn = Canopy()
    private let lines = (0..<6).map { _ in Rope(6, length: 1) }
    private var ph = 0.0, om = 0.0
    private var opened = false, didLand = false, linesPlaced = false, whoosh = false, pinged = false
    private var vy = 900.0
    private var cx = FX.cx, cy = 148.0
    private var tau = [Double](repeating: 1, count: 6)
    private let Lf = 190.0
    private var sweepT: Double?
    private var dxS = 0.0

    private func tumble(_ t: Double) -> Double { (sin(t * 7.3) * 6 + sin(t * 12.7 + 1) * 3) * FX.seg(t, 0.04, 0.3) }

    override func fixedStep(_ dt: Double) {
        let air = t < LD
        vy = t < OP ? 900 - 40 * FX.seg(t, 0.55, OP) : t < LD - 0.03 ? 160 + 700 * exp(-(t - OP) * 8.5) : 160 * (1 - FX.seg(t, LD - 0.03, LD))
        if t >= LD { vy = 0 }
        worldVel = (0, -vy)
        if t >= 0.15 && !whoosh { whoosh = true; say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6) }
        if t >= OP && !opened {
            opened = true; body.st.v += 2.7; om = 0.42; shake = 3.4; shk = 10
            say(OP + 0.02, "fwump!", 66, 128, rot: -0.1); sweepT = OP + 0.55
        }
        if t >= LD && !didLand {
            didLand = true; touchdown(strength: 3.3)
            say(LD, "thud!", 62, 436, rot: -0.08, size: 22); om *= 0.3
        }
        body.st.step(dt, target: t < 0.5 ? 0.06 : t < OP ? -0.045 : 0)
        body.rot.k = t < OP ? 30 : 40
        body.rot.step(dt, target: -ph * 0.85, force: t < OP ? tumble(t) : 0)
        if body.hopStep(dt) { bounceDust() }
        // swing: real pendulum about the canopy, extra damping on the flare
        let L = 188.0
        if opened && t < LD + 0.9 {
            let c = 0.35 + 7 * FX.seg(t, LD - 0.8, LD) + (t >= LD ? 12 : 0)
            om += (-(1500 / L) * sin(ph) - c * om + 0.6 * sin(clock * 1.9)) * dt
            ph += om * dt
        } else if t >= LD + 0.9 { ph *= 0.9; om *= 0.9 }
        dxS = opened ? L * sin(ph) : 0
        let dyS = opened ? L * (cos(ph) - 1) : 0
        drive = BodyDrive(dx: dxS, dy: dyS + body.hopY, rot: body.rot.x, pivotUp: FX.base - 292, squash: body.st.x, scale: 1)

        // eyes through the brain: worried/wide while falling, happy once the canopy is open
        var e = ReactionPose()
        if t < OP + 0.25 { e.eyeOpen = 1.15; e.gazeY = t < OP ? 0.6 : 0.8; e.flipperRaiseL = 0.9; e.flipperRaiseR = 0.9 }
        else if t < 1.0 { e.eyeOpen = 1.1; e.flipperRaiseL = 0.5; e.flipperRaiseR = 0.5 }
        else { e.happyEyes = 1; e.flipperRaiseL = 0.35; e.flipperRaiseR = 0.35 }
        e.feetRotL = 0.5 * FX.seg(t, OP, OP + 0.3) * (1 - FX.seg(t, LD - 0.2, LD)); e.feetRotR = e.feetRotL
        extras = e

        if t > LD + 0.55 && !pinged {
            pinged = true
            let p = anchors.local(-56, -(0.665 * 288) - 16 + 0)
            spark(Double(anchors.eyeLeft.x) - 16, Double(anchors.eyeLeft.y) - 16, 13, life: 0.5, color: .white); _ = p
        }
        // canopy
        let infl = t < OP ? 0 : 0.12 + 0.88 * FX.backOut(FX.seg(t, OP, OP + 0.42))
        let br = 1 + 0.045 * sin((t - OP) * 13) * exp(-(t - OP) * 2.2)
        let kc = FX.ease(FX.seg(t, LD + 0.05, LD + 0.95))
        cx = FX.cx - 0.1 * dxS + (air ? 0 : 125 * FX.ease(FX.seg(t, LD + 0.05, LD + 0.9)))
        cy = (t < OP ? 150 : 108 + 40 * (1 - FX.easeOut(FX.seg(t, OP, OP + 0.3)))) + (air ? 0 : (412 - 108) * FX.ease(FX.seg(t, LD + 0.05, LD + 0.8)))
        if t >= OP - 0.02 {
            let fl = t < LD ? 10 * exp(-(t - OP) * 2.5) + 2.5 + abs(om) * 5 : 2
            let hc = 55 * infl * br * (1 - kc * 0.92), wd = 92 * infl * br * (1 - kc * 0.5), pre = t < LD + 0.05
            cn.step(dt, t: clock, center: (cx, cy), rot: -ph * 0.3 + 0.05 * sin(clock * 2.3), width: wd, height: hc, asym: FX.clamp(om * 0.7, -1, 1),
                    flutter: fl, stiffness: pre ? 420 : 30, gravity: pre ? 0 : 850, floor: pre ? nil : 418)
        }
        // six taut lines from skirt points to the shoulder straps (measured shoulder anchors)
        let idx = [0, 1, 3, 5, 7, 8]
        for i in 0..<6 {
            let sp = cn.s[idx[i]], a = CGPoint(x: sp.x, y: sp.y)
            let sh = i < 3 ? anchors.shoulderLeft : anchors.shoulderRight
            let b = CGPoint(x: sh.x + CGFloat(i % 3 - 1) * 5, y: sh.y)
            let d = hypot(Double(a.x - b.x), Double(a.y - b.y))
            if !linesPlaced { lines[i].place(a, b) }
            lines[i].seg = (t < LD ? min(Lf, d * 1.03 + 4) : Lf) / 5
            tau[i] = FX.clamp((d / Lf - 0.9) / 0.1)
            if opened { lines[i].step(dt, a: a, b: b, gravity: t < LD ? 250 : 900, damping: 0.95, floor: FX.base + 6) }
        }
        linesPlaced = opened
    }

    override func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {
        let fade = 1 - FX.seg(t, Self.duration - 0.55, Self.duration - 0.1)
        if layer == .behind {
            if opened {
                cn.draw(ctx, colors: [FXColor(0xff5a7a), FXColor(0xfff6ea)], alpha: fade)
                for (i, r) in lines.enumerated() {
                    r.draw(ctx, width: 1.2 + 0.5 * tau[i], color: FXColor(0x372d46, a: 0.55 + 0.3 * tau[i]), alpha: (t < OP + 0.4 ? FX.clamp((t - OP) / 0.1) : 1) * fade)
                }
            }
            return
        }
        // pilot chute (anticipation): pulled out of the pack, whips up
        if t > 0.5 && t < OP + 0.28 {
            let k = FX.seg(t, 0.5, 0.74), a = 1 - FX.seg(t, OP, OP + 0.28)
            let sx = Double(anchors.crown.x), sy = Double(anchors.crown.y) + 6
            let px = sx + 7 * sin(t * 22) * (1 - k * 0.5), py = sy - 72 * FX.easeOut(k)
            ctx.saveGState(); ctx.setAlpha(CGFloat(a))
            ctx.beginPath(); ctx.move(to: CGPoint(x: sx, y: sy)); ctx.addQuadCurve(to: CGPoint(x: px, y: py + 6), control: CGPoint(x: sx + 10 * sin(t * 17), y: (sy + py) / 2))
            Art.stroke(ctx, FXColor(0x3c3246, a: 0.85), 1.4)
            ctx.translateBy(x: CGFloat(px), y: CGFloat(py)); ctx.rotate(by: CGFloat(sin(t * 20) * 0.2))
            ctx.beginPath(); ctx.move(to: CGPoint(x: -15, y: 6)); ctx.addCurve(to: CGPoint(x: 15, y: 6), control1: CGPoint(x: -16, y: -14), control2: CGPoint(x: 16, y: -14))
            ctx.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: 7, y: 2)); ctx.addQuadCurve(to: CGPoint(x: -15, y: 6), control: CGPoint(x: -7, y: 2)); ctx.closePath()
            Art.shadow(ctx, alpha: 0.3, blur: 6, dy: 3)
            Art.fillLinear(ctx, [(0, FXColor(0xffb52e)), (0.5, FXColor(0xffe27a)), (1, FXColor(0xe08a00))], CGPoint(x: -14, y: 0), CGPoint(x: 14, y: 0))
            Art.noShadow(ctx)
            ctx.restoreGState()
        }
        if opened { Props.harness(ctx, anchors) }
        if t < OP + 0.25 { Props.worriedBrows(ctx, anchors, brow: t < OP ? 1 : -0.2, sweat: t < OP ? (t * 2.2).truncatingRemainder(dividingBy: 1) : nil) }
        if t > 1.0 {
            let gk = FX.seg(t, 1.0, 1.28)
            Props.sunglasses(ctx, anchors, off: (1 - FX.backOut(gk)) * 70, alpha: FX.easeOut(gk), sweep: sweepT.map { (t - $0) / 0.38 } ?? -9,
                             canopy: cn.inited ? (t < LD + 0.3 ? 1 : 1 - FX.seg(t, LD + 0.3, LD + 0.8)) : 0, cdx: -ph * 60, clouds: clock * 60)
        }
        if t > 1.55 && t < 2.1 {
            Art.sparkle(ctx, Double(anchors.eyeRight.x) + 22, Double(anchors.eyeRight.y) - 14, 15 * sin(FX.seg(t, 1.55, 2.1) * .pi))
        }
    }
}
