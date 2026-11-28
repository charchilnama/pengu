import CoreGraphics
import Foundation

/// Props that sit on the 3D penguin (drawn in the overlay, anchored to the eyes / crown / shoulders) plus eye overlays.
enum Props {
    /// Runs `body` in the penguin's head frame: origin = midpoint between the eyes, rotated with the head, scaled so the
    /// eye spacing is 81 px (the prototype's). y down.
    static func inHeadFrame(_ ctx: CGContext, _ a: PenguinAnchors, _ body: () -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: a.head.x, y: a.head.y); ctx.rotate(by: CGFloat(a.tilt)); ctx.scaleBy(x: CGFloat(a.scale), y: CGFloat(a.scale))
        body()
        ctx.restoreGState()
    }

    static func lensPath(_ ctx: CGContext, _ x: Double) {
        ctx.addPath(CGPath(roundedRect: CGRect(x: x - 24, y: -15, width: 48, height: 31), cornerWidth: 12, cornerHeight: 12, transform: nil))
    }

    /// Worried brows (br = 1 raised and tilted, -1 relaxed) and an optional sweat drop (p = 0...1 falling).
    static func worriedBrows(_ ctx: CGContext, _ a: PenguinAnchors, brow br: Double, sweat: Double?, alpha: Double = 1) {
        inHeadFrame(ctx, a) {
            // Only the raised (worried) phase is drawn; relaxed flat dark brows read as angry, so they fade out.
            let vis = FX.clamp((br + 0.1) / 0.6)
            if vis <= 0.01 && sweat == nil { return }
            ctx.setAlpha(CGFloat(alpha * vis)); ctx.setLineCap(.round); ctx.setStrokeColor(FXColor(0x2a2230).cg); ctx.setLineWidth(3.6)
            for (i, x) in [-40.5, 40.5].enumerated() {
                let di = i == 0 ? 1.0 : -1.0
                if vis <= 0.01 { continue }
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x - di * 15, y: -17 + br * 2)); ctx.addLine(to: CGPoint(x: x + di * 11, y: -19 - 9 * br)); ctx.strokePath()
            }
            if let p = sweat {
                let sx = 66.0, sy = -30 + p * 34
                ctx.setAlpha(CGFloat(alpha * (1 - p * p)))
                ctx.beginPath(); ctx.move(to: CGPoint(x: sx, y: sy - 9))
                ctx.addCurve(to: CGPoint(x: sx, y: sy + 9), control1: CGPoint(x: sx + 7, y: sy + 1), control2: CGPoint(x: sx + 6, y: sy + 9))
                ctx.addCurve(to: CGPoint(x: sx, y: sy - 9), control1: CGPoint(x: sx - 6, y: sy + 9), control2: CGPoint(x: sx - 7, y: sy + 1))
                ctx.setFillColor(FXColor(0xa9ddff).cg); ctx.setStrokeColor(FXColor(0x4a7fb0).cg); ctx.setLineWidth(1.6); ctx.drawPath(using: .fillStroke)
            }
        }
    }

    /// Sunglasses with a moving reflection glint. `off` slides them in from above (px), `sweep` 0...1 is the glint pass,
    /// `canopy` shows the parachute reflected in the lenses (shifted by `cdx`), `cl` scrolls the cloud reflection.
    static func sunglasses(_ ctx: CGContext, _ a: PenguinAnchors, off: Double, alpha: Double, sweep: Double, canopy: Double, cdx: Double, clouds cl: Double) {
        inHeadFrame(ctx, a) {
            ctx.translateBy(x: 0, y: CGFloat(-off)); ctx.setAlpha(CGFloat(alpha))
            let xs = [-40.5, 40.5]
            ctx.setStrokeColor(FXColor(0x15151c).cg); ctx.setLineWidth(3.5); ctx.setLineCap(.round)
            ctx.beginPath(); ctx.move(to: CGPoint(x: xs[0] + 20, y: -3)); ctx.addQuadCurve(to: CGPoint(x: xs[1] - 20, y: -3), control: CGPoint(x: 0, y: -9))
            ctx.move(to: CGPoint(x: xs[0] - 23, y: -4)); ctx.addLine(to: CGPoint(x: xs[0] - 36, y: -8))
            ctx.move(to: CGPoint(x: xs[1] + 23, y: -4)); ctx.addLine(to: CGPoint(x: xs[1] + 36, y: -8)); ctx.strokePath()
            Art.shadow(ctx, alpha: 0.35, blur: 6, dy: 3)
            for x in xs { ctx.beginPath(); lensPath(ctx, x); ctx.setFillColor(FXColor(0x10131c).cg); ctx.fillPath() }
            Art.noShadow(ctx)
            for (li, x) in xs.enumerated() {
                ctx.beginPath(); lensPath(ctx, x)
                Art.fillLinear(ctx, [(0, FXColor(0x3a4a66)), (0.45, FXColor(0x151824)), (1, FXColor(0x07080d))], CGPoint(x: 0, y: -15), CGPoint(x: 0, y: 16))
                ctx.saveGState(); ctx.beginPath(); lensPath(ctx, x); ctx.clip()
                ctx.translateBy(x: CGFloat(x), y: 0); ctx.rotate(by: CGFloat(-a.tilt))   // reflections stay world-level
                ctx.beginPath(); ctx.addRect(CGRect(x: -34, y: -26, width: 68, height: 40))
                Art.fillLinear(ctx, [(0, FXColor(0x8ccdff, a: 0.9)), (0.5, FXColor(0xe1eeff, a: 0.5)), (1, FXColor.white.alpha(0))], CGPoint(x: 0, y: -24), CGPoint(x: 0, y: 12))
                ctx.setFillColor(FXColor.white.alpha(0.7).cg)
                for q in 0..<2 {
                    let cxp = (cl * 0.05 + Double(q) * 33 + Double(li) * 11).truncatingRemainder(dividingBy: 70)
                    let xx = (cxp < 0 ? cxp + 70 : cxp) - 35
                    Art.ellipse(ctx, xx, -9 + Double(q) * 6, 10, 3.4); ctx.fillPath()
                }
                if canopy > 0 {
                    ctx.saveGState(); ctx.setAlpha(CGFloat(0.8 * canopy))
                    ctx.beginPath(); ctx.addArc(center: CGPoint(x: cdx, y: -12), radius: 26, startAngle: .pi, endAngle: 0, clockwise: false)
                    ctx.closePath(); ctx.clip()
                    let cc = [FXColor(0xff5a7a), FXColor(0xfff6ea)]
                    for q in 0..<5 { ctx.setFillColor(cc[q % 2].cg); ctx.fill(CGRect(x: cdx - 26 + Double(q) * 10.4, y: -30, width: 10.6, height: 24)) }
                    ctx.setFillColor(FXColor(0x000028, a: 0.25).cg); ctx.fill(CGRect(x: -40, y: -14, width: 80, height: 5))
                    ctx.restoreGState()
                }
                if sweep >= 0 && sweep <= 1 {
                    ctx.saveGState(); ctx.setBlendMode(.plusLighter)
                    ctx.translateBy(x: CGFloat(-34 + 68 * sweep), y: 0); ctx.rotate(by: 0.5)
                    ctx.beginPath(); ctx.addRect(CGRect(x: -7, y: -30, width: 14, height: 60))
                    Art.fillLinear(ctx, [(0, FXColor.white.alpha(0)), (0.5, FXColor.white.alpha(0.85)), (1, FXColor.white.alpha(0))], CGPoint(x: -7, y: 0), CGPoint(x: 7, y: 0))
                    ctx.restoreGState()
                }
                ctx.restoreGState()
                ctx.beginPath(); lensPath(ctx, x); Art.stroke(ctx, FXColor(0x15151c), 3.5)
                ctx.beginPath(); ctx.move(to: CGPoint(x: x - 17, y: -10)); ctx.addLine(to: CGPoint(x: x - 4, y: -10)); ctx.addLine(to: CGPoint(x: x - 14, y: 8)); ctx.addLine(to: CGPoint(x: x - 21, y: 8)); ctx.closePath()
                Art.fillLinear(ctx, [(0, FXColor.white.alpha(0.5)), (1, FXColor.white.alpha(0))], CGPoint(x: x - 20, y: -12), CGPoint(x: x + 10, y: 10))
            }
        }
    }

    /// The two red shoulder straps crossing the chest, with a buckle (harness of the parachute).
    static func harness(_ ctx: CGContext, _ a: PenguinAnchors) {
        let l = a.local(18, -44), r = a.local(-18, -44)
        ctx.saveGState(); ctx.setLineCap(.round)
        for (sh, end) in [(a.shoulderLeft, l), (a.shoulderRight, r)] {
            ctx.beginPath(); ctx.move(to: sh); ctx.addLine(to: end); Art.stroke(ctx, FXColor(0xd8453b), 6.5)
            ctx.beginPath(); ctx.move(to: CGPoint(x: sh.x, y: sh.y - 2)); ctx.addLine(to: CGPoint(x: end.x, y: end.y - 2)); Art.stroke(ctx, FXColor(0xff8a7a), 2)
        }
        let b = a.local(0, -68)
        ctx.setFillColor(FXColor(0xc8c8d0).cg); ctx.setStrokeColor(FXColor(0x555555).cg); ctx.setLineWidth(1.2)
        ctx.addEllipse(in: CGRect(x: b.x - 5.5, y: b.y - 5.5, width: 11, height: 11)); ctx.drawPath(using: .fillStroke)
        ctx.restoreGState()
    }
}
