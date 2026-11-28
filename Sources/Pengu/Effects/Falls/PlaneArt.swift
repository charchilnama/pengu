import CoreGraphics
import Foundation

/// The rescue plane with its pilot (side view, faces left), ported from the prototype's `plane()` and `hookGear()`.
struct PlaneState {
    var x = 0.0, y = 0.0, tilt = 0.0, scale = 0.9, t = 0.0
    var wave = 0.0, kiss = 0.0, look = 0.0, blink = 0.0, bowK = 0.0, propA = 0.0
    var wink = false
    var scarf: [VNode] = []
}

enum PlaneArt {
    private static let out = FXColor(0x5a4a52)

    static func draw(_ ctx: CGContext, _ P: PlaneState) {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(P.x), y: CGFloat(P.y)); ctx.rotate(by: CGFloat(P.tilt)); ctx.scaleBy(x: CGFloat(P.scale), y: CGFloat(P.scale))
        ctx.setLineJoin(.round)
        let lk = P.look, bl = P.blink, t = P.t
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        let ink = FXColor(0x1a1a1a)
        // tail
        let tailStops: Art.Stops = [(0, FXColor(0xff8a9a)), (1, FXColor(0xe0485f))]
        Art.shape(ctx, tailStops, pt(0, -38), pt(0, 10), stroke: out, lw: 2.2) {
            ctx.move(to: pt(44, -8)); ctx.addQuadCurve(to: pt(84, -38), control: pt(70, -12)); ctx.addLine(to: pt(95, -31))
            ctx.addQuadCurve(to: pt(66, 9), control: pt(84, -8)); ctx.closePath()
        }
        Art.shape(ctx, tailStops, pt(0, -38), pt(0, 10), stroke: out, lw: 2.2) {
            ctx.move(to: pt(62, 2)); ctx.addLine(to: pt(96, 6)); ctx.addLine(to: pt(92, 13)); ctx.addLine(to: pt(56, 10)); ctx.closePath()
        }
        // pilot: dark body, white face, eyes that blink / look / wink, lashes, blush, beak
        Art.shape(ctx, [(0, FXColor(0x43434d)), (1, FXColor(0x25252c))], pt(0, -48), pt(0, -4), stroke: out, lw: 2.2) { Art.ellipse(ctx, 6, -26 + lk * 1.2, 22, 21) }
        Art.flat(ctx, FXColor(0xf8f8f8)) { Art.ellipse(ctx, 2 + lk * 1.5, -21 + lk * 0.8, 15, 13) }
        for (i, p) in [(-5.0, -23.0), (9.0, -23.0)].enumerated() {
            let ex = p.0 + lk * 1.6, ey = p.1 + lk * 1.4
            if bl > 0.5 || (P.wink && i == 1) {
                ctx.beginPath(); ctx.addArc(center: pt(ex, ey + 0.5), radius: 2.8, startAngle: 0.15, endAngle: .pi - 0.15, clockwise: false)
                Art.stroke(ctx, ink, 1.9)
            } else {
                Art.flat(ctx, ink) { Art.ellipse(ctx, ex, ey, 2.7, 3.3) }
                Art.flat(ctx, .white) { Art.circle(ctx, ex - 0.8, ey - 1, 0.9) }
            }
        }
        ctx.setLineCap(.round)
        for l in [(-8.0, -27.0, -11.0, -30.0), (12, -27, 15, -30), (-7, -28, -9, -32.5), (11, -28, 13, -32.5)] {
            ctx.beginPath(); ctx.move(to: pt(l.0 + lk * 1.6, l.1 + lk * 1.4)); ctx.addLine(to: pt(l.2 + lk * 1.6, l.3 + lk * 1.4)); Art.stroke(ctx, ink, 1.6)
        }
        for p in [(-11.0, -16.0), (15.0, -16.0)] { Art.flat(ctx, FXColor(0xff8296, a: 0.5)) { Art.ellipse(ctx, p.0 + lk * 1.5, p.1 + lk, 4, 2.6) } }
        Art.shape(ctx, [(0, FXColor(0xffbe4d)), (1, FXColor(0xf08a00))], pt(0, -18), pt(0, -10), stroke: FXColor(0x8a4b00), lw: 1.8) {
            ctx.move(to: pt(-3 + lk * 1.5, -19 + lk)); ctx.addLine(to: pt(-17 + lk * 2, -14 + lk)); ctx.addLine(to: pt(-3 + lk * 1.5, -11 + lk)); ctx.closePath()
        }
        // bow: loops flutter in the airflow
        let bf = P.bowK
        let bowStops: Art.Stops = [(0, FXColor(0xff9ec4)), (1, FXColor(0xe8478a))]
        for d in [1.0, -1.0] {
            let sw = d > 0 ? bf * 5 : -bf * 2.5
            Art.shape(ctx, bowStops, pt(0, -60), pt(0, -36), stroke: FXColor(0x8a2a55), lw: 1.8) {
                ctx.move(to: pt(14, -46)); ctx.addQuadCurve(to: pt(14 + d * 18 + (d > 0 ? bf * 3 : 0), -42 + sw * 0.5), control: pt(14 + d * 14, -62 + sw))
                ctx.addQuadCurve(to: pt(14, -46), control: pt(14 + d * 12, -36))
            }
        }
        Art.shape(ctx, bowStops, pt(0, -60), pt(0, -36), stroke: FXColor(0x8a2a55), lw: 1.8) { Art.circle(ctx, 14, -46, 4.6) }
        // goggles on the forehead
        ctx.beginPath(); ctx.addArc(center: pt(6, -27), radius: 22, startAngle: .pi * 1.12, endAngle: .pi * 1.88, clockwise: false); Art.stroke(ctx, FXColor(0x6a4a2a), 4)
        for p in [(-4.0, -40.0), (12.0, -41.0)] {
            Art.shape(ctx, [(0, FXColor(0xbfe8ff)), (1, FXColor(0x5aa6d8))], pt(p.0, p.1 - 7), pt(p.0, p.1 + 7), stroke: FXColor(0x6a4a2a), lw: 2.4) { Art.circle(ctx, p.0, p.1, 7) }
            Art.flat(ctx, FXColor.white.alpha(0.85)) { Art.circle(ctx, p.0 - 2 + sin(t * 3) * 0.6, p.1 - 2.5, 2) }
        }
        // windscreen glass (sky reflection + sweeping highlight)
        ctx.saveGState()
        let ws = { ctx.move(to: pt(-31, -4)); ctx.addQuadCurve(to: pt(-21, -38), control: pt(-31, -24)); ctx.addLine(to: pt(-16, -36)); ctx.addQuadCurve(to: pt(-23, -4), control: pt(-23, -22)); ctx.closePath() }
        Art.shape(ctx, [(0, FXColor(0xc8ebff, a: 0.75)), (0.6, FXColor(0xa0d2fa, a: 0.4)), (1, FXColor.white.alpha(0.5))], pt(-31, -38), pt(-20, -4), stroke: FXColor(0x5a4a52, a: 0.8), lw: 1.6, build: ws)
        ctx.beginPath(); ws(); ctx.clip()
        let sw = (t * 0.8 + P.tilt * 3).truncatingRemainder(dividingBy: 1), swp = sw < 0 ? sw + 1 : sw
        ctx.translateBy(x: -32, y: CGFloat(-38 + swp * 34)); ctx.rotate(by: -0.35)
        ctx.setFillColor(FXColor.white.alpha(0.8).cg); ctx.fill(CGRect(x: 0, y: -1.5, width: 14, height: 3))
        ctx.restoreGState()
        // fuselage: gradient, sky reflection, moving highlight, bounce light
        ctx.beginPath(); Art.ellipse(ctx, 0, 0, 69, 27); Art.shadow(ctx, alpha: 0.25, blur: 8, dy: 5); ctx.setFillColor(FXColor(0xdddddd).cg); ctx.fillPath(); Art.noShadow(ctx)
        Art.shape(ctx, [(0, .white), (0.45, FXColor(0xfff0d6)), (1, FXColor(0xd8b98e))], pt(0, -27), pt(0, 27), stroke: out, lw: 2.2) { Art.ellipse(ctx, 0, 0, 69, 27) }
        ctx.saveGState(); ctx.beginPath(); Art.ellipse(ctx, 0, 0, 67, 25); ctx.clip()
        ctx.beginPath(); ctx.addRect(CGRect(x: -80, y: 3, width: 170, height: 11)); Art.fillLinear(ctx, [(0, FXColor(0x52d0c4)), (1, FXColor(0x2a9c90))], pt(0, 3), pt(0, 14))
        ctx.beginPath(); ctx.addRect(CGRect(x: -70, y: -27, width: 140, height: 24)); Art.fillLinear(ctx, [(0, FXColor(0x96cdff, a: 0.55)), (1, FXColor(0x96cdff, a: 0))], pt(0, -25), pt(0, -4))
        let hx = -22 + sin(t * 1.1) * 16 - P.tilt * 160
        ctx.saveGState(); ctx.setBlendMode(.plusLighter); ctx.translateBy(x: CGFloat(hx), y: -8); ctx.rotate(by: 0.45)
        ctx.beginPath(); ctx.addRect(CGRect(x: -14, y: -28, width: 28, height: 56)); Art.fillLinear(ctx, [(0, FXColor.white.alpha(0)), (0.5, FXColor.white.alpha(0.5)), (1, FXColor.white.alpha(0))], pt(-14, 0), pt(14, 0))
        ctx.restoreGState()
        Art.flat(ctx, FXColor.white.alpha(0.6)) { Art.ellipse(ctx, -8, -18, 46, 4.5, rot: -0.05) }
        Art.flat(ctx, FXColor(0xffbe78, a: 0.28)) { Art.ellipse(ctx, 0, 26, 64, 8) }
        ctx.restoreGState()
        // wheels + wing
        for wx in [-30.0, 22.0] {
            ctx.beginPath(); ctx.move(to: pt(wx, 24)); ctx.addLine(to: pt(wx, 32)); Art.stroke(ctx, out, 2.2)
            Art.shape(ctx, [(0, FXColor(0x555555)), (1, FXColor(0x222222))], pt(0, 26), pt(0, 40), stroke: out, lw: 2.2) { Art.circle(ctx, wx, 34, 7) }
            Art.flat(ctx, FXColor(0xcccccc)) { Art.circle(ctx, wx, 34, 2.6) }
        }
        Art.shape(ctx, [(0, FXColor(0xff8a9a)), (1, FXColor(0xd93a54))], pt(0, 12), pt(0, 28), stroke: out, lw: 2.2) {
            ctx.move(to: pt(-26, 17)); ctx.addQuadCurve(to: pt(44, 18), control: pt(10, 13)); ctx.addQuadCurve(to: pt(6, 27), control: pt(40, 27)); ctx.addQuadCurve(to: pt(-26, 17), control: pt(-18, 27))
        }
        Art.flat(ctx, FXColor.white.alpha(0.45)) { Art.ellipse(ctx, 8, 16, 26, 1.8) }
        // flipper: waves, or goes to the beak for the kiss
        ctx.saveGState(); ctx.translateBy(x: 28, y: -12)
        let w = P.wave, kiss = P.kiss
        ctx.rotate(by: CGFloat(-0.2 + sin(t * 11) * w * 0.6 - w * 0.55 - kiss * 1.7))
        Art.shape(ctx, [(0, FXColor(0x43434d)), (1, FXColor(0x25252c))], pt(-6, 0), pt(6, 0), stroke: out, lw: 2.2) { Art.ellipse(ctx, 0, -13, 6.5, 15) }
        ctx.restoreGState()
        // scarf (simulated, trails back)
        if P.scarf.count > 1 {
            ctx.setLineCap(.round)
            ctx.beginPath(); for (i, p) in P.scarf.enumerated() { i == 0 ? ctx.move(to: pt(p.x, p.y)) : ctx.addLine(to: pt(p.x, p.y)) }; Art.stroke(ctx, FXColor(0xff6fa5), 7)
            ctx.beginPath(); for (i, p) in P.scarf.enumerated() { i == 0 ? ctx.move(to: pt(p.x, p.y - 1.5)) : ctx.addLine(to: pt(p.x, p.y - 1.5)) }; Art.stroke(ctx, FXColor(0xffa6c8), 2.4)
        }
        // nose + propeller (shaded disc, blades with motion ghosts)
        Art.shape(ctx, [(0, FXColor(0xffb2bc)), (0.5, FXColor(0xff7d90)), (1, FXColor(0xc42f4a))], pt(-9, -9), pt(9, 9), stroke: out, lw: 2.2) { Art.ellipse(ctx, -68, 0, 9, 9) }
        Art.flat(ctx, FXColor.white.alpha(0.7)) { Art.ellipse(ctx, -71, -3.5, 2.6, 2) }
        ctx.saveGState(); ctx.translateBy(x: -76, y: 0)
        ctx.beginPath(); Art.ellipse(ctx, 0, 0, 9, 32); Art.fillRadial(ctx, [(0, FXColor(0x3c3c50, a: 0)), (0.65, FXColor(0x3c3c50, a: 0.2)), (1, FXColor(0x3c3c50, a: 0))], .zero, 0, 32)
        ctx.beginPath(); Art.ellipse(ctx, 0, 0, 7, 30); Art.fillLinear(ctx, [(0, FXColor.white.alpha(0.28)), (0.5, FXColor.white.alpha(0)), (1, FXColor(0x28283f, a: 0.18))], pt(0, -30), pt(0, 30))
        for g in [(0.0, 0.55), (-0.5, 0.22), (-1.0, 0.12)] {
            ctx.saveGState(); ctx.rotate(by: CGFloat(P.propA + g.0))
            ctx.setFillColor(FXColor(0x323246, a: g.1).cg)
            ctx.beginPath(); Art.ellipse(ctx, 0, -15, 3.2, 15); Art.ellipse(ctx, 0, 15, 3.2, 15); ctx.fillPath()
            ctx.restoreGState()
        }
        Art.flat(ctx, FXColor(0xffd4da)) { Art.circle(ctx, 0, 0, 2.4) }
        ctx.restoreGState()
        ctx.restoreGState()
    }

    static func hook(_ ctx: CGContext, at p: CGPoint, angle: Double, alpha: Double = 1) {
        ctx.saveGState(); ctx.setAlpha(CGFloat(alpha)); ctx.translateBy(x: p.x, y: p.y); ctx.rotate(by: CGFloat(angle)); ctx.translateBy(x: 0, y: -13)
        Art.shape(ctx, [(0, FXColor(0xf2f5fa)), (0.5, FXColor(0xc8d0dc)), (1, FXColor(0x7e8998))], CGPoint(x: -6, y: 0), CGPoint(x: 6, y: 0), stroke: FXColor(0x4a5260), lw: 1.8) {
            ctx.addPath(CGPath(roundedRect: CGRect(x: -5, y: -3, width: 10, height: 13), cornerWidth: 3, cornerHeight: 3, transform: nil))
        }
        ctx.setLineCap(.round)
        ctx.beginPath(); ctx.addArc(center: CGPoint(x: 0, y: 15), radius: 7, startAngle: -0.5, endAngle: .pi * 1.25, clockwise: false); Art.stroke(ctx, FXColor(0x8c97a6), 3.6)
        ctx.beginPath(); ctx.addArc(center: CGPoint(x: 0, y: 15), radius: 7, startAngle: .pi * 0.9, endAngle: .pi * 1.2, clockwise: false); Art.stroke(ctx, FXColor.white.alpha(0.7), 1.2)
        ctx.restoreGState()
    }
}
