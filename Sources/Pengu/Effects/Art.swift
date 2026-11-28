import CoreGraphics
import CoreText
import Foundation

/// Shaded vector art helpers for the effects overlay (CoreGraphics only). The context is y-down (flipped).
enum Art {
    static let ink = FXColor(0x3a2e48)
    typealias Stops = [(Double, FXColor)]

    private static func gradient(_ stops: Stops) -> CGGradient? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        return CGGradient(colorsSpace: cs, colors: stops.map { $0.1.cg } as CFArray, locations: stops.map { CGFloat($0.0) })
    }

    /// Fills the CURRENT PATH with a linear gradient (the path is consumed).
    static func fillLinear(_ ctx: CGContext, _ stops: Stops, _ a: CGPoint, _ b: CGPoint) {
        guard let g = gradient(stops) else { return }
        ctx.saveGState(); ctx.clip()
        ctx.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    /// Fills the CURRENT PATH with a radial gradient centred at c.
    static func fillRadial(_ ctx: CGContext, _ stops: Stops, _ c: CGPoint, _ r0: Double, _ r1: Double) {
        guard let g = gradient(stops) else { return }
        ctx.saveGState(); ctx.clip()
        ctx.drawRadialGradient(g, startCenter: c, startRadius: CGFloat(r0), endCenter: c, endRadius: CGFloat(r1), options: [.drawsAfterEndLocation])
        ctx.restoreGState()
    }

    static func ellipse(_ ctx: CGContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, rot: Double = 0) {
        ctx.saveGState(); ctx.translateBy(x: CGFloat(x), y: CGFloat(y)); ctx.rotate(by: CGFloat(rot))
        ctx.addEllipse(in: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)); ctx.restoreGState()
    }
    static func circle(_ ctx: CGContext, _ x: Double, _ y: Double, _ r: Double) { ctx.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }

    /// Soft drop shadow under whatever is drawn next (call `noShadow` after). Offsets are in context units (y down).
    static func shadow(_ ctx: CGContext, alpha: Double = 0.28, blur: Double = 7, dy: Double = 4) {
        // CoreGraphics shadow offsets live in base space (y up, not affected by our y-down flip), blur in base units.
        let sc = Double(abs(ctx.ctm.a))
        ctx.setShadow(offset: CGSize(width: 0, height: -dy * sc), blur: CGFloat(blur * sc),
                      color: CGColor(srgbRed: 0.12, green: 0.12, blue: 0.24, alpha: CGFloat(alpha)))
    }
    static func noShadow(_ ctx: CGContext) { ctx.setShadow(offset: .zero, blur: 0, color: nil) }

    /// Gradient-filled shape with an optional outline: `build` adds the path (called twice when stroked).
    static func shape(_ ctx: CGContext, _ stops: Stops, _ a: CGPoint, _ b: CGPoint, stroke: FXColor? = nil, lw: Double = 2, build: () -> Void) {
        ctx.beginPath(); build(); fillLinear(ctx, stops, a, b)
        if let stroke { ctx.beginPath(); build(); self.stroke(ctx, stroke, lw) }
    }
    static func flat(_ ctx: CGContext, _ c: FXColor, stroke: FXColor? = nil, lw: Double = 2, build: () -> Void) {
        ctx.beginPath(); build(); ctx.setFillColor(c.cg)
        if let stroke { ctx.setStrokeColor(stroke.cg); ctx.setLineWidth(CGFloat(lw)); ctx.drawPath(using: .fillStroke) } else { ctx.fillPath() }
    }

    static func fill(_ ctx: CGContext, _ c: FXColor) { ctx.setFillColor(c.cg); ctx.fillPath() }
    static func stroke(_ ctx: CGContext, _ c: FXColor, _ w: Double) { ctx.setStrokeColor(c.cg); ctx.setLineWidth(CGFloat(w)); ctx.strokePath() }

    /// Four-point-ish sparkle with a soft glow (like the prototype's `sparkle`).
    static func sparkle(_ ctx: CGContext, _ x: Double, _ y: Double, _ s: Double, alpha: Double = 1, color: FXColor = FXColor(0xfff6c2)) {
        if s <= 0 { return }
        ctx.saveGState(); ctx.setAlpha(CGFloat(alpha)); ctx.translateBy(x: CGFloat(x), y: CGFloat(y))
        circle(ctx, 0, 0, s * 1.6)
        fillRadial(ctx, [(0, FXColor.white.alpha(0.9)), (1, FXColor.white.alpha(0))], .zero, 0, s * 1.6)
        ctx.beginPath()
        for i in 0..<8 {
            let r = i % 2 == 1 ? s * 0.2 : s
            let pt = CGPoint(x: cos(Double(i) * .pi / 4) * r, y: sin(Double(i) * .pi / 4) * r)
            i == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
        }
        ctx.closePath(); fill(ctx, color)
        ctx.restoreGState()
    }

    static func heart(_ ctx: CGContext, _ x: Double, _ y: Double, _ s: Double, color c: FXColor, alpha: Double = 1) {
        ctx.saveGState(); ctx.setAlpha(CGFloat(alpha)); ctx.translateBy(x: CGFloat(x), y: CGFloat(y))
        ctx.beginPath(); ctx.move(to: CGPoint(x: 0, y: s * 0.9))
        ctx.addCurve(to: CGPoint(x: 0, y: -s * 0.35), control1: CGPoint(x: -s * 1.4, y: s * 0.1), control2: CGPoint(x: -s * 0.8, y: -s))
        ctx.addCurve(to: CGPoint(x: 0, y: s * 0.9), control1: CGPoint(x: s * 0.8, y: -s), control2: CGPoint(x: s * 1.4, y: s * 0.1))
        ctx.closePath()
        ctx.saveGState()
        fillLinear(ctx, [(0, c.mixed(.white, 0.35)), (1, c)], CGPoint(x: 0, y: -s), CGPoint(x: 0, y: s))
        ctx.restoreGState()
        ctx.beginPath(); ctx.move(to: CGPoint(x: 0, y: s * 0.9))
        ctx.addCurve(to: CGPoint(x: 0, y: -s * 0.35), control1: CGPoint(x: -s * 1.4, y: s * 0.1), control2: CGPoint(x: -s * 0.8, y: -s))
        ctx.addCurve(to: CGPoint(x: 0, y: s * 0.9), control1: CGPoint(x: s * 0.8, y: -s), control2: CGPoint(x: s * 1.4, y: s * 0.1))
        ctx.closePath(); ctx.setLineJoin(.round); stroke(ctx, c.mixed(.black, 0.45), 1.6)
        ctx.restoreGState()
    }

    /// Comic text bubble in the POP! rounded style: yellow starburst, ink outline, red rounded text. Pops in with overshoot.
    static func comicText(_ ctx: CGContext, _ text: String, x: Double, y: Double, rot: Double, size: Double, progress k: Double) {
        if k < 0 || k > 1 { return }
        let s = FX.backOut(FX.clamp(k / 0.2)) * (1 + 0.03 * sin(k * 38)), a = FX.clamp((1 - k) / 0.25)
        let font = CTFontCreateWithName("Arial Rounded MT Bold" as CFString, CGFloat(size), nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: FXColor(0xe8365d).cg]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        let w = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        let hw = w / 2 + 19, hh = size * 0.78 + 8
        ctx.saveGState(); ctx.translateBy(x: CGFloat(x), y: CGFloat(y)); ctx.rotate(by: CGFloat(rot)); ctx.scaleBy(x: CGFloat(s), y: CGFloat(s)); ctx.setAlpha(CGFloat(a))
        ctx.beginPath()
        for i in 0..<18 {
            let an = Double(i) * .pi / 9, r = i % 2 == 1 ? 0.78 : 1.0
            let pt = CGPoint(x: cos(an) * hw * r, y: sin(an) * hh * r)
            i == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
        }
        ctx.closePath(); ctx.setLineJoin(.round)
        ctx.setFillColor(FXColor(0xffe14d).cg); ctx.setStrokeColor(ink.cg); ctx.setLineWidth(3.2)
        ctx.drawPath(using: .fillStroke)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)   // the context is y-down
        ctx.textPosition = CGPoint(x: -w / 2, y: size * 0.34 + 2)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}

/// A comic text queued on a timeline (like `say` in the prototype).
struct ComicText { var t0: Double, text: String, x: Double, y: Double, rot: Double = -0.08, size: Double = 20, dur: Double = 0.85 }

/// Particles shared by the scenes: dust puffs, smoke, sparkles, hearts, kisses (a heart flying from a to b).
struct FXParticle {
    enum Kind { case dust, smoke, spark, heart, kiss }
    var kind: Kind
    var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, r = 0.0, s = 8.0
    var age = 0.0, life = 1.0
    var color = FXColor(0xfff6c2)
    var x0 = 0.0, y0 = 0.0, x1 = 0.0, y1 = 0.0
}

struct FXParticles {
    private(set) var items: [FXParticle] = []
    var rng = FXRandom(seed: 7)
    var count: Int { items.count }
    mutating func emit(_ p: FXParticle) { items.append(p) }
    mutating func removeAll() { items.removeAll() }
    /// Removes particles whose soft edge would leave the canvas (the pet window): world-frame particles fly out of the
    /// window when it moves past them.
    mutating func cull(width: Double, height: Double, margin: Double = 3) {
        items.removeAll { p in
            let m = (p.kind == .spark ? p.s * 1.6 : p.kind == .heart ? p.s * 1.4 : p.r) + margin
            return p.x - m < 0 || p.x + m > width || p.y - m < 0 || p.y + m > height
        }
    }
    /// Moves every particle by (dx, dy) px (the window flew past them: particles live in the world, not in the window).
    mutating func shift(dx: Double, dy: Double) {
        for i in items.indices { items[i].x += dx; items[i].y += dy; items[i].x0 += dx; items[i].x1 += dx; items[i].y0 += dy; items[i].y1 += dy }
    }

    mutating func dust(x: Double, y: Double, dir: Double, n: Int = 5, scale sz: Double = 1) {
        for _ in 0..<n {
            let a = rng.next(), b = rng.next()
            emit(FXParticle(kind: .dust, x: x + dir * (4 + a * 14), y: y - 2 - b * 4, vx: dir * (35 + a * 95), vy: -(8 + b * 24), r: (8 + b * 8) * sz, age: 0, life: 0.7 + b * 0.25))
        }
    }

    mutating func step(_ dt: Double) {
        for i in items.indices {
            items[i].age += dt
            switch items[i].kind {
            case .dust:
                items[i].vx *= exp(-3.2 * dt); items[i].vy = items[i].vy * exp(-2.2 * dt) - 16 * dt
                items[i].x += items[i].vx * dt; items[i].y += items[i].vy * dt; items[i].r += 15 * dt
            case .smoke:
                items[i].vx *= exp(-1.5 * dt); items[i].x += items[i].vx * dt; items[i].y += items[i].vy * dt; items[i].r += 18 * dt
            case .spark, .heart:
                items[i].x += items[i].vx * dt; items[i].y += items[i].vy * dt
            case .kiss:
                let k = FX.clamp(items[i].age / items[i].life), e = FX.ease(k)
                items[i].x = items[i].x0 + (items[i].x1 - items[i].x0) * e
                items[i].y = items[i].y0 + (items[i].y1 - items[i].y0) * e - 34 * sin(k * .pi)
            }
        }
        items.removeAll { $0.age >= $0.life }
    }

    func draw(_ ctx: CGContext) {
        for p in items {
            let k = p.age / p.life
            switch p.kind {
            case .dust:
                Art.circle(ctx, p.x, p.y, p.r)
                Art.fillRadial(ctx, [(0, FXColor(0xfffcf5, a: 0.75 * (1 - k))), (1, FXColor(0xfffcf5, a: 0))], CGPoint(x: p.x, y: p.y), 0, p.r)
            case .smoke:
                Art.circle(ctx, p.x, p.y, p.r)
                Art.fillRadial(ctx, [(0, FXColor.white.alpha(0.5 * (1 - k))), (1, FXColor.white.alpha(0))], CGPoint(x: p.x, y: p.y), 0, p.r)
            case .spark:
                Art.sparkle(ctx, p.x, p.y, p.s * sin(FX.clamp(k) * .pi) + 0.5, alpha: 1 - k * 0.4, color: p.color)
            case .heart:
                Art.heart(ctx, p.x, p.y, p.s * (1 - 0.3 * k), color: p.color, alpha: 1 - k * k)
            case .kiss:
                Art.heart(ctx, p.x, p.y, 7 + 3 * sin(k * .pi), color: FXColor(0xff6fa5))
            }
        }
    }
}
