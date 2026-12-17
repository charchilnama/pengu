import CoreGraphics
import Foundation

// Outfit art: the 10 items drawn with CoreGraphics, ported 1:1 from the approved prototype
// (tools/brainlab/out/proto/outfits.html). All coordinates are the prototype's PENGUIN-IMAGE pixels (385x444 crop: eyes at
// x 127 / 257, y 151, head top y 0, centre x 193). The caller puts the context in the right frame first:
//  - head / face items: head frame (origin between the eyes, eye spacing 81 canvas px) x 0.623 x translate(-192, -151)
//  - neck / back items: body frame (feet anchor, body roll and squash) x 0.623 x translate(-193, -feetImageY)
// y is down. Passes: `.behind` (under the 3D penguin), `.shadow` (contact shadows; the caller clips them to the penguin's
// silhouette so no halo shows beside the head), `.front`.

/// Per-frame secondary motion handed to the art (all dimensionless springs; see OutfitOverlayEffect for the drivers).
struct OutfitMotion {
    var hatA = 0.0, hatY = 0.0, pomX = 0.0, pomY = 0.0, glY = 0.0, tie = 0.0, packA = 0.0, packY = 0.0, phY = 0.0
    var tassel = [Double](repeating: 0, count: 5)
    /// Headphone cup glow 0...1 (beat pulse).
    var pulse = 0.4
    /// Head roll (rad), used by the bow tie.
    var tilt = 0.0
    /// Scarf tails (verlet ropes) already mapped to image px.
    var tail: [CGPoint] = [], tail2: [CGPoint] = []
}

enum OutfitArt {
    enum Pass { case behind, shadow, front }

    /// Canvas px per image px (the prototype's 400x480 canvas: eyes 81 px apart = 130.4 image px).
    static let S = 0.623
    /// Image px of the point between the eyes.
    static let eyeMid = CGPoint(x: 192, y: 151)

    static func draw(_ id: String, _ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        switch id {
        case "beanie": beanie(g, m, pass)
        case "partyhat": partyhat(g, m, pass)
        case "tophat": tophat(g, m, pass)
        case "headphones": headphones(g, m, pass)
        case "sunglasses": sunglasses(g, m, pass)
        case "roundglasses": roundglasses(g, m, pass)
        case "scarf": scarf(g, m, pass)
        case "bowtie": bowtie(g, m, pass)
        case "backpack": backpack(g, m, pass)
        case "hairbow": hairbow(g, m, pass)
        default: break
        }
    }

    // MARK: silhouette (for contact-shadow clipping), image px

    /// Head outline: upper half-ellipse (rx 152.5, ry 140) over a flatter lower half (ry 108), measured from the image alpha.
    nonisolated(unsafe) static let headSilhouette: CGPath = {
        let p = CGMutablePath()
        p.addArc(center: .zero, radius: 1, startAngle: .pi, endAngle: 2 * .pi, clockwise: false,
                 transform: CGAffineTransform(translationX: 192.5, y: 140).scaledBy(x: 152.5, y: 140))
        p.addArc(center: .zero, radius: 1, startAngle: 0, endAngle: .pi, clockwise: false,
                 transform: CGAffineTransform(translationX: 192.5, y: 140).scaledBy(x: 152.5, y: 108))
        p.closeSubpath()
        return p
    }()
    /// Head + torso (same winding so the union clips cleanly): the torso is an ellipse cut at the flipper tips by the caller.
    nonisolated(unsafe) static let torsoSilhouette: CGPath = {
        let p = CGMutablePath()
        p.addPath(headSilhouette)
        p.addArc(center: .zero, radius: 1, startAngle: 0, endAngle: 2 * .pi, clockwise: false,
                 transform: CGAffineTransform(translationX: 192, y: 322).scaledBy(x: 192, y: 112))
        return p
    }()

    // MARK: helpers (Canvas2D-like)

    /// Path builder mirroring the Canvas2D calls of the prototype. `ccw` = Canvas `anticlockwise`.
    final class P {
        let p = CGMutablePath()
        @discardableResult func m(_ x: Double, _ y: Double) -> P { p.move(to: CGPoint(x: x, y: y)); return self }
        @discardableResult func l(_ x: Double, _ y: Double) -> P { p.addLine(to: CGPoint(x: x, y: y)); return self }
        @discardableResult func c(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ x: Double, _ y: Double) -> P {
            p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d)); return self
        }
        @discardableResult func q(_ cx: Double, _ cy: Double, _ x: Double, _ y: Double) -> P {
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy)); return self
        }
        @discardableResult func close() -> P { p.closeSubpath(); return self }
        /// Elliptical arc (full ellipse by default).
        @discardableResult func ell(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ a0: Double = 0, _ a1: Double = 2 * .pi, ccw: Bool = false, rot: Double = 0) -> P {
            let t = CGAffineTransform(translationX: cx, y: cy).rotated(by: rot).scaledBy(x: rx, y: ry)
            p.addArc(center: .zero, radius: 1, startAngle: a0, endAngle: a1, clockwise: ccw, transform: t)
            return self
        }
        @discardableResult func circle(_ cx: Double, _ cy: Double, _ r: Double) -> P { ell(cx, cy, r, r) }
        /// Rounded rect with per-corner radii [tl, tr, br, bl] (a single value = all corners).
        @discardableResult func rr(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: [Double]) -> P {
            let rad = r.count == 1 ? [r[0], r[0], r[0], r[0]] : r
            let (tl, tr, br, bl) = (rad[0], rad[1], rad[2], rad[3])
            p.move(to: CGPoint(x: x + tl, y: y))
            p.addLine(to: CGPoint(x: x + w - tr, y: y))
            p.addArc(tangent1End: CGPoint(x: x + w, y: y), tangent2End: CGPoint(x: x + w, y: y + tr), radius: tr)
            p.addLine(to: CGPoint(x: x + w, y: y + h - br))
            p.addArc(tangent1End: CGPoint(x: x + w, y: y + h), tangent2End: CGPoint(x: x + w - br, y: y + h), radius: br)
            p.addLine(to: CGPoint(x: x + bl, y: y + h))
            p.addArc(tangent1End: CGPoint(x: x, y: y + h), tangent2End: CGPoint(x: x, y: y + h - bl), radius: bl)
            p.addLine(to: CGPoint(x: x, y: y + tl))
            p.addArc(tangent1End: CGPoint(x: x, y: y), tangent2End: CGPoint(x: x + tl, y: y), radius: tl)
            p.closeSubpath(); return self
        }
        @discardableResult func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> P { p.addRect(CGRect(x: x, y: y, width: w, height: h)); return self }
    }

    private static func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> FXColor { FXColor(r: r / 255, g: g / 255, b: b / 255, a: a) }
    private static func hex(_ h: UInt32, _ a: Double = 1) -> FXColor { FXColor(h, a: a) }

    private static func fill(_ g: CGContext, _ p: P, _ c: FXColor) { g.addPath(p.p); g.setFillColor(c.cg); g.fillPath() }
    private static func stroke(_ g: CGContext, _ p: P, _ c: FXColor, _ w: Double, cap: CGLineCap = .butt, dash: [CGFloat]? = nil) {
        g.saveGState(); g.addPath(p.p); g.setStrokeColor(c.cg); g.setLineWidth(CGFloat(w)); g.setLineCap(cap)
        if let dash { g.setLineDash(phase: 0, lengths: dash) }
        g.strokePath(); g.restoreGState()
    }
    private static func lin(_ g: CGContext, _ p: P, _ stops: Art.Stops, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        g.addPath(p.p); Art.fillLinear(g, stops, CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1))
    }
    private static func rad(_ g: CGContext, _ p: P, _ stops: Art.Stops, _ x: Double, _ y: Double, _ r0: Double, _ r1: Double) {
        guard let gr = gradient(stops) else { return }
        g.saveGState(); g.addPath(p.p); g.clip()
        g.drawRadialGradient(gr, startCenter: CGPoint(x: x, y: y), startRadius: CGFloat(r0), endCenter: CGPoint(x: x, y: y), endRadius: CGFloat(r1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
    }
    private static func gradient(_ stops: Art.Stops) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map { $0.1.cg } as CFArray, locations: stops.map { CGFloat($0.0) })
    }
    /// Stroke filled with a linear gradient (Canvas strokeStyle = gradient).
    private static func strokeLin(_ g: CGContext, _ p: P, _ w: Double, _ stops: Art.Stops, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, cap: CGLineCap = .round) {
        g.saveGState(); g.addPath(p.p); g.setLineWidth(CGFloat(w)); g.setLineCap(cap); g.replacePathWithStrokedPath()
        Art.fillLinear(g, stops, CGPoint(x: x0, y: y0), CGPoint(x: x1, y: y1)); g.restoreGState()
    }
    /// Canvas shadowBlur / shadowOffsetY for the next fill (call inside saveGState). CG shadow units are base space.
    private static func shadow(_ g: CGContext, _ c: FXColor, blur: Double, dy: Double) {
        let sc = Double(hypot(g.ctm.a, g.ctm.b))
        g.setShadow(offset: CGSize(width: 0, height: -dy * sc), blur: CGFloat(blur * sc), color: c.cg)
    }
    private static func fillShadowed(_ g: CGContext, _ p: P, _ c: FXColor, _ sh: FXColor, blur: Double, dy: Double) {
        g.saveGState(); shadow(g, sh, blur: blur, dy: dy); fill(g, p, c); g.restoreGState()
    }
    private static func withClip(_ g: CGContext, _ p: P, _ body: () -> Void) {
        g.saveGState(); g.addPath(p.p); g.clip(); body(); g.restoreGState()
    }
    /// Inner edge shading (a blurred stroke clipped to the shape), approximated by three stacked strokes.
    private static func inner(_ g: CGContext, _ p: P, _ w: Double, _ a: Double, _ r: Double = 0, _ gg: Double = 0, _ b: Double = 20) {
        g.saveGState(); g.addPath(p.p); g.clip()
        for (wm, am) in [(1.0, 0.22), (0.62, 0.26), (0.3, 0.3)] {
            g.addPath(p.p); g.setStrokeColor(rgba(r, gg, b, a * am).cg); g.setLineWidth(CGFloat(w * wm)); g.strokePath()
        }
        g.restoreGState()
    }
    /// Soft contact shadow ellipse (stacked growing ellipses = a cheap blur).
    private static func shadowEll(_ g: CGContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ a: Double, rot: Double = 0) {
        let n = 6, per = 1 - pow(1 - a, 1 / Double(n))
        g.saveGState(); g.translateBy(x: CGFloat(x), y: CGFloat(y)); g.rotate(by: CGFloat(rot))
        g.setFillColor(rgba(10, 10, 30, per).cg)
        for i in 0..<n {
            let grow = (Double(i) - Double(n - 1) / 2) * 2.2
            g.fillEllipse(in: CGRect(x: -(rx + grow), y: -(ry + grow * ry / rx + 1), width: 2 * (rx + grow), height: 2 * (ry + grow * ry / rx + 1)))
        }
        g.restoreGState()
    }
    /// Blurred stroke along a path (band shadows), stacked strokes of growing width.
    private static func softStroke(_ g: CGContext, _ p: P, _ w: Double, _ c: FXColor, dy: Double = 0) {
        let n = 5, per = 1 - pow(1 - c.a, 1 / Double(n))
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); g.setLineCap(.round)
        for i in 0..<n {
            g.addPath(p.p); g.setStrokeColor(FXColor(r: c.r, g: c.g, b: c.b, a: per).cg)
            g.setLineWidth(CGFloat(w + (Double(i) - Double(n - 1) / 2) * 3)); g.strokePath()
        }
        g.restoreGState()
    }

    /// Static art is rendered once into a small bitmap (1.25 px per image px, sharp up to 160 % pet size on a 2x screen) and
    /// drawn as an image each frame; only the moving parts (pom-poms, tails, glow) are drawn live. Same look, ~5x cheaper.
    nonisolated(unsafe) private static var cache: [String: CGImage] = [:]
    private static let cacheScale = 1.25
    static func cached(_ g: CGContext, _ key: String, _ b: CGRect, _ body: (CGContext) -> Void) {
        let img: CGImage
        if let c = cache[key] {
            img = c
        } else {
            let w = Int(ceil(b.width * cacheScale)), h = Int(ceil(b.height * cacheScale))
            guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { body(g); return }
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: CGFloat(Double(w) / b.width), y: -CGFloat(Double(h) / b.height)); c.translateBy(x: -b.minX, y: -b.minY)
            body(c)
            guard let im = c.makeImage() else { body(g); return }
            cache[key] = im; img = im
        }
        g.saveGState(); g.interpolationQuality = .medium
        g.translateBy(x: b.minX, y: b.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(img, in: CGRect(x: 0, y: 0, width: b.width, height: b.height))
        g.restoreGState()
    }

    /// The prototype's seeded generator.
    private struct LCG {
        var s: UInt32
        init(_ seed: UInt32) { s = seed == 0 ? 1 : seed }
        mutating func next() -> Double { s = s &* 1664525 &+ 1013904223; return Double(s) / 4294967296 }
    }
    private static func bez(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ d: (Double, Double), _ u: Double) -> (Double, Double) {
        let v = 1 - u
        return (v * v * v * a.0 + 3 * v * v * u * b.0 + 3 * v * u * u * c.0 + u * u * u * d.0,
                v * v * v * a.1 + 3 * v * v * u * b.1 + 3 * v * u * u * c.1 + u * u * u * d.1)
    }
    private static func sample(_ n: Int, _ f: (Double) -> (Double, Double)) -> [(Double, Double)] { (0...n).map { f(Double($0) / Double(n)) } }

    /// Fur / knit fuzz along an edge.
    private static func fuzz(_ g: CGContext, _ pts: [(Double, Double)], _ col: FXColor, _ seed: UInt32, len: Double = 4, alpha: Double = 0.5) {
        var r = LCG(seed)
        g.saveGState(); g.setLineCap(.round)
        for i in pts.indices {
            let a = pts[i], b = pts[min(i + 1, pts.count - 1)], c = pts[max(i - 1, 0)]
            var tx = b.0 - c.0, ty = b.1 - c.1
            let l = hypot(tx, ty); let ll = l == 0 ? 1 : l
            tx /= ll; ty /= ll
            for _ in 0..<2 {
                let o = (r.next() - 0.3) * len, ang = (r.next() - 0.5) * 0.8
                let nx = ty, ny = -tx, ca = cos(ang), sa = sin(ang)
                let dx = nx * ca - ny * sa, dy = nx * sa + ny * ca
                let white = r.next() > 0.5
                let col2 = col.mixed(white ? .white : .black, r.next() * 0.25)
                g.setStrokeColor(col2.alpha(alpha).cg); g.setLineWidth(CGFloat(0.9 + r.next() * 0.5))
                g.beginPath(); g.move(to: CGPoint(x: a.0 - dx * len * 0.3, y: a.1 - dy * len * 0.3)); g.addLine(to: CGPoint(x: a.0 + dx * o, y: a.1 + dy * o)); g.strokePath()
            }
        }
        g.restoreGState()
    }
    /// Radial burst of short hairs (pom-poms).
    private static func hairs(_ g: CGContext, _ cx: Double, _ cy: Double, _ n: Int, _ rad: Double, seed: UInt32, light: FXColor, dark: FXColor?, short: Double, long: Double, lw: Double) {
        var r = LCG(seed)
        g.saveGState(); g.setLineCap(.butt); g.setLineWidth(CGFloat(lw))
        for _ in 0..<n {
            let a = r.next() * 6.28, d = r.next() * rad
            let x = cx + cos(a) * d, y = cy + sin(a) * d
            let l = short + r.next() * long, aa = a + (r.next() - 0.5) * 1.2
            let c = (r.next() > 0.5 || dark == nil) ? light : dark!
            g.setStrokeColor(c.cg)
            g.beginPath(); g.move(to: CGPoint(x: x, y: y)); g.addLine(to: CGPoint(x: x + cos(aa) * l, y: y + sin(aa) * l)); g.strokePath()
        }
        g.restoreGState()
    }

    // MARK: HEAD ITEMS

    private static func beanie(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let hi = hex(0xef6a62), base = hex(0xc8343a), lo = hex(0x7d1c27), cuffC = hex(0xa42a33)
        let dy = m.hatY * 1.5, rot = m.hatA * 0.6
        if pass == .shadow { g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "beanie.sh", CGRect(x: 40, y: 70, width: 312, height: 100)) { shadowEll($0, 193, 112, 130, 22, 0.4) }; g.restoreGState(); return }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        g.translateBy(x: 193, y: 60); g.rotate(by: CGFloat(rot)); g.translateBy(x: -193, y: -60)
        cached(g, "beanie", CGRect(x: 20, y: -60, width: 352, height: 232)) { g in
            let dome = P().m(54, 62).c(46, 8, 100, -34, 193, -36).c(286, -34, 340, 8, 332, 62).q(193, 96, 54, 62)
            rad(g, dome, [(0, hi), (0.55, base), (1, lo)], 150, 10, 6, 210)
            inner(g, dome, 18, 0.35)
            withClip(g, dome) {
                for k in -13...13 {
                    let kk = Double(k), x = 193 + kk * 10.5, topx = 193 + kk * 2.4
                    stroke(g, P().m(topx, -36).q(193 + kk * 11.6, 10, x * 1.02 - 3.6, 84), rgba(60, 5, 15, 0.3), 3.2)
                    stroke(g, P().m(topx + 3, -36).q(193 + kk * 11.6 + 3, 10, x * 1.02 - 0.6, 84), rgba(255, 190, 170, 0.2), 2)
                }
                lin(g, P().rect(0, -40, 400, 120), [(0, rgba(255, 255, 255, 0.18)), (0.5, rgba(255, 255, 255, 0))], 0, -40, 0, 70)
            }
            fuzz(g, sample(60) { bez((54, 62), (46, 8), (100, -34), (193, -36), $0) } + sample(60) { bez((193, -36), (286, -34), (340, 8), (332, 62), $0) }, base, 11, len: 4.5)
            // cuff
            let cuff = P().m(46, 56).q(193, 102, 340, 56).l(348, 96).q(193, 148, 38, 96).close()
            fillShadowed(g, cuff, cuffC, rgba(10, 0, 10, 0.45), blur: 14, dy: 6)
            lin(g, cuff, [(0, hi), (0.4, cuffC), (1, lo)], 0, 56, 0, 125)
            withClip(g, cuff) {
                for k in 0..<64 {
                    let u = Double(k) / 63, x = 46 + u * 302, yt = 56 + sin(u * .pi) * 23, yb = 96 + sin(u * .pi) * 26
                    stroke(g, P().m(x, yt - 4).l(x, yb + 4), k % 2 == 1 ? rgba(60, 5, 15, 0.35) : rgba(255, 200, 180, 0.22), 2.2)
                }
                lin(g, P().rect(30, 40, 330, 100), [(0, rgba(255, 255, 255, 0.22)), (0.35, rgba(255, 255, 255, 0)), (1, rgba(0, 0, 0, 0.25))], 0, 50, 0, 100)
            }
            inner(g, cuff, 12, 0.3)
            withClip(g, cuff) {
                let s = P().m(40, 70).q(193, 128, 350, 70)
                stroke(g, s, hex(0xf6e7cf), 7); stroke(g, s, rgba(0, 0, 0, 0.12), 1.5)
            }
            fuzz(g, sample(70) { (46 + $0 * 302, 96 + sin($0 * .pi) * 26 + 4) }, cuffC, 12, len: 4)
        }
        // pom-pom
        g.saveGState(); g.translateBy(x: CGFloat(m.pomX * 14), y: CGFloat(m.pomY * 10))   // the pom-pom swings as one piece
        cached(g, "beanie.pom", CGRect(x: 144, y: -100, width: 100, height: 100)) { g in
            let px = 193.0, py = -48.0
            let pom = P().circle(px, py, 30)
            fillShadowed(g, pom, hex(0xf4ead8), rgba(0, 0, 0, 0.3), blur: 10, dy: 4)
            rad(g, pom, [(0, hex(0xffffff)), (0.6, hex(0xeadcc4)), (1, hex(0xb7a68c))], px - 10, py - 12, 2, 36)
            hairs(g, px, py, 150, 28, seed: 5, light: rgba(255, 250, 240, 0.55), dark: rgba(170, 150, 125, 0.55), short: 4, long: 7, lw: 1.3)
        }
        g.restoreGState()
        g.restoreGState()
    }

    private static func partyhat(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.hatY * 1.5, rot = m.hatA * 0.7
        if pass == .shadow { g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "partyhat.sh", CGRect(x: 80, y: 15, width: 200, height: 52)) { shadowEll($0, 176, 40, 76, 15, 0.4) }; g.restoreGState(); return }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        g.translateBy(x: 176, y: 18); g.rotate(by: CGFloat(0.2 + rot)); g.translateBy(x: -176, y: -18)
        let cy = 14.0, rx = 72.0, ry = 16.0, ax = 176.0, ay = -170.0
        func E(_ th: Double) -> (Double, Double) { (176 + cos(th) * rx, cy + sin(th) * ry) }
        cached(g, "partyhat", CGRect(x: 80, y: -200, width: 200, height: 264)) { g in
            let cone = P().m(ax, ay).l(E(.pi).0, E(.pi).1).ell(176, cy, rx, ry, .pi, 0, ccw: true).close()
            fillShadowed(g, cone, hex(0x8a4fc8), rgba(20, 0, 40, 0.4), blur: 12, dy: 5)
            withClip(g, cone) {
                let cols = [hex(0xff6fa8), hex(0xfff3c7), hex(0x8a4fc8), hex(0xfff3c7)]
                for i in 0..<14 {
                    let a = .pi - Double(i) * .pi / 14, b = .pi - Double(i + 1) * .pi / 14, pa = E(a), pb = E(b)
                    fill(g, P().m(ax, ay).l(pa.0, pa.1 + 8).l(pb.0, pb.1 + 8).close(), cols[i % 4])
                }
                var rr = LCG(3)
                let cc = [hex(0xffd54f), hex(0x4dd0e1), hex(0xff6fa8)]
                for i in 0..<26 {
                    let u = rr.next(), v = rr.next()
                    let x = ax + (E(.pi + u * .pi).0 - ax) * (0.15 + v * 0.8), y = ay + (cy - ay) * (0.15 + v * 0.8)
                    fill(g, P().circle(x, y, 2.6), cc[i % 3])
                }
                lin(g, P().rect(90, -190, 200, 230), [(0, rgba(255, 255, 255, 0.35)), (0.45, rgba(255, 255, 255, 0)), (1, rgba(30, 0, 60, 0.4))], 104, 0, 250, 0)
            }
            inner(g, cone, 10, 0.25, 40, 0, 60)
            stroke(g, P().ell(176, cy, rx, ry, 0, .pi), hex(0xffd54f), 6)
            stroke(g, P().ell(176, cy - 1.5, rx, ry, 0.15, .pi - 0.15), rgba(255, 255, 255, 0.5), 1.5)
        }
        // tassel + pom-pom
        let tx = ax + m.pomX * 18
        let tc = [hex(0xffd54f), hex(0x4dd0e1), hex(0xff6fa8), hex(0xffd54f), hex(0x4dd0e1)]
        for i in 0..<5 {
            let s = m.tassel[i], o = Double(i - 2) * 7
            stroke(g, P().m(ax + o * 0.5, ay + 2).q(ax + o + s * 18, ay + 22, ax + o * 1.6 + s * 34, ay + 44 - Double(abs(i - 2)) * 3), tc[i], 4.2, cap: .round)
        }
        g.saveGState(); g.translateBy(x: CGFloat(tx - ax), y: 0)
        cached(g, "partyhat.pom", CGRect(x: 140, y: -230, width: 72, height: 72)) { g in
            let tx = 176.0, ty = -176.0
            let pom = P().circle(tx, ty, 21)
            fillShadowed(g, pom, hex(0xffcf3f), rgba(0, 0, 0, 0.3), blur: 8, dy: 3)
            rad(g, pom, [(0, hex(0xfff6b8)), (0.6, hex(0xffcf3f)), (1, hex(0xd99a0c))], tx - 6, ty - 8, 1, 24)
            hairs(g, tx, ty, 70, 19, seed: 8, light: rgba(255, 240, 170, 0.6), dark: nil, short: 5, long: 0, lw: 1.2)
        }
        g.restoreGState()
        g.restoreGState()
    }

    private static func tophat(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.hatY * 1.5, rot = m.hatA * 0.5
        if pass == .shadow { g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "tophat.sh", CGRect(x: 50, y: 0, width: 290, height: 60)) { shadowEll($0, 193, 30, 126, 20, 0.42) }; g.restoreGState(); return }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        g.translateBy(x: 193, y: 18); g.rotate(by: CGFloat(-0.06 + rot)); g.translateBy(x: -193, y: -18)
        cached(g, "tophat", CGRect(x: 40, y: -145, width: 312, height: 216)) { g in
            let cy = 16.0
            let brim = P().ell(193, cy, 130, 26)
            fillShadowed(g, brim, hex(0x17171e), rgba(0, 0, 0, 0.45), blur: 14, dy: 7)
            rad(g, brim, [(0, hex(0x4a4a58)), (0.5, hex(0x1d1d25)), (1, hex(0x0b0b10))], 150, cy - 8, 4, 150)
            stroke(g, P().ell(193, cy, 130, 26, 3.6, 5.3), rgba(255, 255, 255, 0.25), 2)
            let cr = P().m(112, cy + 4).l(118, -118).ell(193, -118, 75, 15, .pi, 0, ccw: false).l(274, cy + 4).ell(193, cy + 4, 81, 17, 0, .pi, ccw: false).close()
            lin(g, cr, [(0, hex(0x3a3a46)), (0.25, hex(0x22222b)), (0.7, hex(0x101015)), (1, hex(0x07070a))], 112, 0, 274, 0)
            withClip(g, cr) {
                lin(g, P().rect(120, -130, 50, 150), [(0, rgba(255, 255, 255, 0)), (0.5, rgba(255, 255, 255, 0.3)), (1, rgba(255, 255, 255, 0))], 125, 0, 160, 0)
                let band = P().m(100, -34).ell(193, -34, 81, 16, .pi, 0, ccw: true).l(290, cy + 10).ell(193, cy + 4, 81, 17, 0, .pi, ccw: false).close()
                lin(g, band, [(0, hex(0xd0414a)), (1, hex(0x8f2430))], 0, -36, 0, cy + 20)
                lin(g, P().rect(100, -60, 200, 90), [(0, rgba(255, 255, 255, 0.25)), (0.3, rgba(255, 255, 255, 0)), (1, rgba(0, 0, 0, 0.4))], 112, 0, 274, 0)
            }
            fill(g, P().rect(215, -22, 26, 24), hex(0xd9b24a)); fill(g, P().rect(220, -17, 16, 14), hex(0x17171e))
            let top = P().ell(193, -118, 75, 15)
            lin(g, top, [(0, hex(0x34343f)), (1, hex(0x121217))], 0, -133, 0, -103)
            stroke(g, top, rgba(255, 255, 255, 0.2), 2)
        }
        g.restoreGState()
    }

    private static func headphones(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.phY * 1.2
        func band() -> P { P().m(26, 150).c(10, 40, 70, -40, 193, -42).c(316, -40, 376, 40, 360, 150) }
        if pass == .shadow {
            g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "headphones.sh", CGRect(x: 0, y: -70, width: 392, height: 252)) { softStroke($0, band(), 18, rgba(0, 0, 10, 0.5), dy: 9) }; g.restoreGState(); return
        }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        cached(g, "headphones", CGRect(x: -10, y: -70, width: 400, height: 320)) { g in
            g.saveGState(); shadow(g, rgba(0, 0, 0, 0.45), blur: 10, dy: 5); stroke(g, band(), hex(0x3a3a46), 22, cap: .round); g.restoreGState()
            strokeLin(g, band(), 20, [(0, hex(0x8d8da0)), (0.5, hex(0x4a4a58)), (1, hex(0x2a2a34))], 0, -42, 0, 100)
            g.saveGState(); g.translateBy(x: -2, y: -5); stroke(g, band(), rgba(255, 255, 255, 0.28), 3, cap: .round); g.restoreGState()
            stroke(g, band(), rgba(0, 0, 0, 0.35), 1.4, cap: .round, dash: [5, 4])
            for (x, s) in [(26.0, 1.0), (360.0, -1.0)] {
                g.saveGState(); g.translateBy(x: CGFloat(x - s * 2), y: 150)
                fill(g, P().rr(-9, -30, 18, 30, [6]), hex(0x2a2a34))
                let cup = P().ell(-s * 3, 14, 30, 56)
                fillShadowed(g, cup, hex(0xe0663a), rgba(0, 0, 0, 0.45), blur: 12, dy: 6)
                rad(g, cup, [(0, hex(0xff9a6a)), (0.5, hex(0xe0663a)), (1, hex(0x8a2f14))], -s * 14, -14, 4, 70)
                stroke(g, cup, hex(0x2a2a34), 5)
                g.restoreGState()
            }
        }
        for (x, s) in [(26.0, 1.0), (360.0, -1.0)] {
            g.saveGState(); g.translateBy(x: CGFloat(x - s * 2), y: 150)
            let glow = P().ell(-s * 3, 14, 13, 26)
            fill(g, glow, rgba(255, 235, 200, 0.25 + 0.6 * m.pulse)); stroke(g, glow, rgba(255, 255, 255, 0.5), 1.5)
            fill(g, P().ell(-s * 14, -18, 6, 14, rot: 0.3), rgba(255, 255, 255, 0.4))
            g.restoreGState()
        }
        g.restoreGState()
    }

    // MARK: FACE ITEMS

    private static func sunglasses(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.glY * 1.2
        if pass == .shadow { g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "sunglasses.sh", CGRect(x: 60, y: 140, width: 260, height: 72)) { c in for x in [127.0, 257.0] { shadowEll(c, x, 172, 52, 22, 0.45) } }; g.restoreGState(); return }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        cached(g, "sunglasses", CGRect(x: 28, y: 105, width: 320, height: 112)) { g in
            stroke(g, P().m(170, 136).q(193, 126, 216, 136), hex(0x0d0d12), 9, cap: .round)
            stroke(g, P().m(76, 138).l(46, 132).m(308, 138).l(338, 132), hex(0x0d0d12), 8, cap: .round)
            for (li, x) in [127.0, 257.0].enumerated() {
                let p = P().rr(x - 52, 121, 104, 66, [20, 20, 32, 32])
                fillShadowed(g, p, hex(0x0d0d12), rgba(0, 0, 0, 0.5), blur: 12, dy: 6)
                withClip(g, p) {
                    lin(g, P().rect(x - 52, 121, 104, 66), [(0, hex(0x51647f)), (0.4, hex(0x1c2030)), (1, hex(0x07080d))], 0, 121, 0, 187)
                    lin(g, P().rect(x - 52, 121, 104, 36), [(0, rgba(170, 215, 255, 0.55)), (1, rgba(170, 215, 255, 0))], 0, 121, 0, 150)
                    let l = Double(li)
                    fill(g, P().ell(x - 18 + l * 6, 137, 14, 4), rgba(255, 255, 255, 0.55))
                    fill(g, P().ell(x + 8 + l * 6, 144, 9, 3), rgba(255, 255, 255, 0.55))
                }
                stroke(g, p, hex(0x101016), 7)
                stroke(g, P().rr(x - 48, 125, 96, 8, [6]), rgba(255, 255, 255, 0.4), 1.6)
            }
        }
        g.restoreGState()
    }

    private static func roundglasses(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.glY * 1.2
        if pass == .shadow { g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy)); cached(g, "roundglasses.sh", CGRect(x: 60, y: 100, width: 272, height: 120)) { c in for x in [127.0, 257.0] { shadowEll(c, x + 2, 157, 52, 50, 0.18) } }; g.restoreGState(); return }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        cached(g, "roundglasses", CGRect(x: 36, y: 96, width: 308, height: 112)) { g in
            let gold: Art.Stops = [(0, hex(0xffe8a0)), (0.4, hex(0xd9a93d)), (1, hex(0x8a6218))]
            strokeLin(g, P().m(171, 132).q(193, 118, 215, 132), 5, gold, 0, 100, 0, 200)
            strokeLin(g, P().m(79, 135).l(47, 130).m(305, 135).l(337, 130), 4, gold, 0, 100, 0, 200)
            for (li, x) in [127.0, 257.0].enumerated() {
                let c = P().circle(x, 152, 50)
                fill(g, c, rgba(190, 225, 255, 0.13))
                withClip(g, c) {
                    lin(g, P().rect(x - 50, 102, 100, 50), [(0, rgba(255, 255, 255, 0.35)), (1, rgba(255, 255, 255, 0))], 0, 102, 0, 150)
                    g.saveGState(); g.translateBy(x: CGFloat(x), y: 152); g.rotate(by: 0.7)
                    fill(g, P().rect(-30, -60, 9, 120), rgba(255, 255, 255, 0.35)); fill(g, P().rect(-14, -60, 3.5, 120), rgba(255, 255, 255, 0.35))
                    g.restoreGState()
                }
                strokeLin(g, c, 5.5, gold, 0, 100, 0, 200)
                stroke(g, P().ell(x, 152, 47.5, 47.5, 3.5, 4.7), rgba(255, 255, 255, 0.55), 1.4)
                fill(g, P().circle(x + (li == 1 ? -48 : 48), 138, 3.5), hex(0xe9c25f))
            }
        }
        g.restoreGState()
    }

    // MARK: NECK ITEMS

    private static let scarfC = [hex(0x2f9a96), hex(0xf3e6cf)]
    private static func scarfCenter(_ u: Double) -> (Double, Double) { bez((62, 222), (110, 290), (276, 290), (324, 222), u) }
    private static func scarfNormal(_ u: Double) -> (Double, Double) {
        let a = scarfCenter(max(0, u - 0.01)), b = scarfCenter(min(1, u + 0.01))
        let tx = b.0 - a.0, ty = b.1 - a.1, l = hypot(tx, ty)
        return (ty / l, -tx / l)
    }
    private static func scarfHalf(_ u: Double) -> Double { 26 + 8 * sin(u * .pi) }

    private static func scarf(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let C = scarfC
        if pass == .behind {
            let p = P()
            for (i, pt) in [(62.0, 226.0), (330.0, 226.0)].enumerated() {
                let r = i == 1
                p.m(pt.0 + (r ? 4 : -4), pt.1 - 18).ell(pt.0 + (r ? -8 : 8), pt.1 - 6, 26, 26, 0, 2 * .pi)
            }
            fill(g, p, hex(0x1e6866)); return
        }
        if pass == .shadow {
            let p = P(); let pts = sample(40) { scarfCenter($0) }
            for (i, q) in pts.enumerated() { if i == 0 { p.m(q.0, q.1 + 13) } else { p.l(q.0, q.1 + 13) } }
            cached(g, "scarf.sh", CGRect(x: 24, y: 200, width: 340, height: 152)) { softStroke($0, p, 40, rgba(20, 30, 50, 0.35)) }; return
        }
        guard pass == .front else { return }
        cached(g, "scarf.band", CGRect(x: 24, y: 160, width: 340, height: 176)) { g in
            let N = 60
            var top = [(Double, Double)](), bot = [(Double, Double)]()
            for i in 0...N {
                let u = Double(i) / Double(N), p = scarfCenter(u), n = scarfNormal(u), t = scarfHalf(u)
                top.append((p.0 - n.0 * t, p.1 - n.1 * t)); bot.append((p.0 + n.0 * t, p.1 + n.1 * t))
            }
            let band = P()
            for (i, q) in top.enumerated() { if i == 0 { band.m(q.0, q.1) } else { band.l(q.0, q.1) } }
            for q in bot.reversed() { band.l(q.0, q.1) }
            band.close()
            withClip(g, band) {
                for i in 0..<N {
                    let k = (i / 5) % 2
                    let q = P().m(top[i].0, top[i].1).l(top[i + 1].0, top[i + 1].1).l(bot[i + 1].0, bot[i + 1].1).l(bot[i].0, bot[i].1).close()
                    fill(g, q, C[k]); stroke(g, q, C[k], 1)
                }
                for r in -4...4 {
                    let line = P()
                    for i in 0...N {
                        let u = Double(i) / Double(N), p = scarfCenter(u), n = scarfNormal(u), t = scarfHalf(u) * Double(r) / 4.4
                        if i == 0 { line.m(p.0 + n.0 * t, p.1 + n.1 * t) } else { line.l(p.0 + n.0 * t, p.1 + n.1 * t) }
                    }
                    stroke(g, line, rgba(20, 50, 50, 0.22), 2)
                }
                lin(g, P().rect(40, 200, 340, 120), [(0, rgba(255, 255, 255, 0.3)), (0.45, rgba(255, 255, 255, 0)), (1, rgba(0, 30, 40, 0.35))], 0, 215, 0, 310)
                for f in [0.22, 0.55] {
                    let p = scarfCenter(f), n = scarfNormal(f)
                    stroke(g, P().m(p.0 - n.0 * 30, p.1 - n.1 * 30).q(p.0 + 8, p.1, p.0 + n.0 * 30, p.1 + n.1 * 30), rgba(0, 40, 50, 0.28), 5)
                }
            }
            inner(g, band, 14, 0.3, 0, 40, 50)
            fuzz(g, top, C[0], 21, len: 4); fuzz(g, bot, C[0], 22, len: 4)
        }
        // tails (verlet ropes, already in image px)
        for (pts, wd, k0) in [(m.tail, 40.0, 1), (m.tail2, 34.0, 0)] where pts.count >= 3 {
            var L = [CGPoint](), R = [CGPoint]()
            for i in pts.indices {
                let a = pts[max(i - 1, 0)], b = pts[min(i + 1, pts.count - 1)]
                var tx = Double(b.x - a.x), ty = Double(b.y - a.y)
                let l = hypot(tx, ty); let ll = l == 0 ? 1 : l
                tx /= ll; ty /= ll
                let nx = ty, ny = -tx, w = wd / 2 * (i == 0 ? 0.8 : 1)
                L.append(CGPoint(x: Double(pts[i].x) + nx * w, y: Double(pts[i].y) + ny * w)); R.append(CGPoint(x: Double(pts[i].x) - nx * w, y: Double(pts[i].y) - ny * w))
            }
            let tp = P()
            for (i, q) in L.enumerated() { if i == 0 { tp.m(Double(q.x), Double(q.y)) } else { tp.l(Double(q.x), Double(q.y)) } }
            for q in R.reversed() { tp.l(Double(q.x), Double(q.y)) }
            tp.close()
            // soft drop shadow: a few offset, slightly grown copies (a CG blur shadow per tail is too slow every frame)
            g.saveGState(); g.translateBy(x: 0, y: 5)
            g.addPath(tp.p); g.setStrokeColor(rgba(10, 30, 40, 0.1).cg); g.setFillColor(rgba(10, 30, 40, 0.13).cg); g.setLineJoin(.round)
            for w in [10.0, 6.0, 2.0] { g.setLineWidth(CGFloat(w)); g.drawPath(using: .fillStroke) }
            g.restoreGState()
            fill(g, tp, C[0])
            withClip(g, tp) {
                for i in 0..<(pts.count - 1) {
                    let col = C[(i + k0) % 2]
                    let q = P().m(Double(L[i].x), Double(L[i].y)).l(Double(L[i + 1].x), Double(L[i + 1].y)).l(Double(R[i + 1].x), Double(R[i + 1].y)).l(Double(R[i].x), Double(R[i].y)).close()
                    fill(g, q, col); stroke(g, q, col, 1)
                }
                lin(g, P().rect(Double(L[0].x) - 60, Double(L[0].y), 200, 200), [(0, rgba(255, 255, 255, 0.18)), (1, rgba(0, 30, 40, 0.3))], 0, 0, wd, 0)
            }
            inner(g, tp, 10, 0.25, 0, 40, 50)
            let e = pts.count - 1
            for i in 0..<9 {
                let u = Double(i) / 8
                let x = Double(L[e].x) + Double(R[e].x - L[e].x) * u, y = Double(L[e].y) + Double(R[e].y - L[e].y) * u
                stroke(g, P().m(x, y).l(x + Double(pts[e].x - pts[e - 1].x) * 0.5, y + Double(pts[e].y - pts[e - 1].y) * 0.5 + 8), C[(e + k0) % 2], 2.6, cap: .round)
            }
        }
        cached(g, "scarf.knot", CGRect(x: 216, y: 226, width: 80, height: 76)) { g in
            let kx = 256.0, ky = 262.0
            let knot = P().rr(kx - 24, ky - 22, 48, 42, [16])
            fillShadowed(g, knot, hex(0x2f8f8b), rgba(0, 30, 40, 0.45), blur: 8, dy: 4)
            lin(g, knot, [(0, hex(0x46b7b2)), (1, hex(0x1f6f6c))], kx - 20, ky - 20, kx + 20, ky + 20)
            for i in -2...2 { let d = Double(i) * 7; stroke(g, P().m(kx - 20, ky + d).q(kx, ky + d + 4, kx + 20, ky + d), rgba(0, 40, 50, 0.3), 2) }
        }
    }

    private static func bowtie(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let r = m.tie * 0.5 + m.tilt * 0.3, sq = 1 + abs(m.tie) * 0.1
        g.saveGState(); g.translateBy(x: 193, y: 262); g.rotate(by: CGFloat(r)); g.scaleBy(x: CGFloat(sq), y: CGFloat(1 / sq))
        defer { g.restoreGState() }
        if pass == .shadow { cached(g, "bowtie.sh", CGRect(x: -80, y: -12, width: 160, height: 56)) { shadowEll($0, 0, 16, 70, 18, 0.3) }; return }
        guard pass == .front else { return }
        cached(g, "bowtie", CGRect(x: -100, y: -50, width: 200, height: 100)) { g in
            func wing(_ s: Double) -> P {
                P().m(s * 10, -8).c(s * 40, -34, s * 78, -38, s * 84, -24).c(s * 92, -6, s * 92, 16, s * 84, 30).c(s * 74, 40, s * 40, 26, s * 10, 8).close()
            }
            for s in [-1.0, 1.0] {
                let p = wing(s)
                fillShadowed(g, p, hex(0x24307c), rgba(10, 10, 40, 0.35), blur: 8, dy: 4)
                lin(g, p, [(0, s < 0 ? hex(0x5b6fd6) : hex(0x3a4aa8)), (0.5, hex(0x27338a)), (1, hex(0x141b55))], s * 10, -30, s * 80, 30)
                withClip(g, p) {
                    for i in 0..<4 { let d = Double(i); stroke(g, P().m(s * 14, -6 + d * 3).q(s * 50, -24 + d * 14, s * 86, -20 + d * 13), rgba(255, 255, 255, 0.25), 3) }
                    for i in 0..<3 { let d = Double(i); stroke(g, P().m(s * 20, 4 - d * 3).q(s * 55, 14 + d * 7, s * 84, 22 + d * 3), rgba(0, 0, 30, 0.35), 3) }
                    for (x, y) in [(40.0, -12.0), (62, 2), (48, 12), (74, -14), (30, 2)] { fill(g, P().circle(s * x, y, 2.8), rgba(255, 255, 255, 0.85)) }
                }
                inner(g, p, 8, 0.3, 0, 0, 40)
            }
            let k = P().rr(-15, -17, 30, 34, [10])
            fillShadowed(g, k, hex(0x1a2368), rgba(0, 0, 30, 0.4), blur: 6, dy: 3)
            lin(g, k, [(0, hex(0x6477e0)), (1, hex(0x1a2368))], -14, -16, 14, 16)
            stroke(g, P().m(-8, -9).l(-8, 9), rgba(255, 255, 255, 0.35), 1.6)
        }
    }

    /// Pink ribbon bow perched on the top-right of the head (the penguin's left), tilted a little; follows the head like the hats.
    private static func hairbow(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let dy = m.hatY * 1.2, rot = m.hatA * 0.5 + m.tie * 0.15
        guard pass == .front else { return }   // low and small: no contact shadow
        g.saveGState(); g.translateBy(x: 0, y: CGFloat(dy))
        g.translateBy(x: 268, y: 26); g.rotate(by: CGFloat(0.38 + rot))
        cached(g, "hairbow", CGRect(x: -110, y: -70, width: 220, height: 170)) { g in
            func wing(_ s: Double) -> P {
                P().m(s * 8, -4).c(s * 30, -50, s * 84, -62, s * 98, -36).c(s * 108, -10, s * 108, 16, s * 98, 40)
                    .c(s * 84, 62, s * 30, 38, s * 8, 6).close()
            }
            func tail(_ s: Double) -> P {
                P().m(s * 4, 8).c(s * 14, 28, s * 22, 48, s * 30, 70).l(s * 48, 60).c(s * 44, 44, s * 28, 24, s * 14, 6).close()
            }
            for s in [-1.0, 1.0] {   // ribbon tails first, under the wings
                let t = tail(s)
                fillShadowed(g, t, hex(0xf06aa0), rgba(80, 0, 40, 0.3), blur: 6, dy: 3)
                lin(g, t, [(0, hex(0xff9cc4)), (1, hex(0xd9548c))], s * 6, 10, s * 44, 66)
            }
            for s in [-1.0, 1.0] {
                let p = wing(s)
                fillShadowed(g, p, hex(0xf27eae), rgba(80, 0, 40, 0.35), blur: 8, dy: 4)
                lin(g, p, [(0, hex(0xffb3d1)), (0.5, hex(0xf27eae)), (1, hex(0xd24d86))], s * 10, -50, s * 90, 50)
                withClip(g, p) {
                    for i in 0..<3 { let d = Double(i); stroke(g, P().m(s * 14, -6 + d * 4).q(s * 50, -30 + d * 16, s * 94, -26 + d * 16), rgba(255, 255, 255, 0.3), 3) }
                    for i in 0..<2 { let d = Double(i); stroke(g, P().m(s * 18, 6 - d * 3).q(s * 55, 20 + d * 8, s * 92, 32 + d * 3), rgba(120, 0, 60, 0.25), 3) }
                    for (x, y) in [(46.0, -14.0), (70, 4), (56, 18), (80, -22), (36, 6)] { fill(g, P().circle(s * x, y, 2.6), rgba(255, 255, 255, 0.8)) }
                }
                inner(g, p, 8, 0.3, 0, 0, 40)
            }
            let k = P().rr(-17, -19, 34, 38, [12])
            fillShadowed(g, k, hex(0xd9568f), rgba(80, 0, 40, 0.4), blur: 5, dy: 3)
            lin(g, k, [(0, hex(0xf27aab)), (1, hex(0xb53a73))], -15, -17, 15, 17)
            stroke(g, P().m(-9, -10).l(-9, 10), rgba(255, 255, 255, 0.4), 1.6)
        }
        g.restoreGState()
    }

    // MARK: BACK ITEM

    private static func backpack(_ g: CGContext, _ m: OutfitMotion, _ pass: Pass) {
        let rot = m.packA * 0.7, dy = m.packY * 1.2
        if pass == .behind {
            g.saveGState(); g.translateBy(x: 193, y: 238); g.rotate(by: CGFloat(rot)); g.translateBy(x: -193, y: -238 + CGFloat(dy))
            cached(g, "backpack.body", CGRect(x: 0, y: 188, width: 392, height: 252)) { g in
                let body = P().rr(36, 206, 320, 206, [80, 80, 44, 44])
                fillShadowed(g, body, hex(0xd9a23a), rgba(0, 0, 0, 0.3), blur: 14, dy: 8)
                lin(g, body, [(0, hex(0xf0c05e)), (0.5, hex(0xd9a23a)), (1, hex(0xa56f1c))], 36, 0, 356, 0)
                withClip(g, body) { for i in 0..<60 { stroke(g, P().m(40, 206 + Double(i) * 4).l(360, 206 + Double(i) * 4), rgba(90, 50, 0, 0.18), 2) } }
                inner(g, body, 16, 0.3, 60, 30, 0)
                for x in [14.0, 338.0] {
                    let q = P().rr(x, 330, 40, 76, [16])
                    fillShadowed(g, q, hex(0xb9801f), rgba(0, 0, 0, 0.3), blur: 8, dy: 4)
                    lin(g, q, [(0, hex(0xd29a38)), (1, hex(0x8f5e12))], 0, 330, 0, 406)
                    stroke(g, q, rgba(255, 230, 160, 0.5), 1.4, dash: [4, 3])
                }
                fill(g, P().rr(166, 198, 60, 26, [12]), hex(0x8f5e12)); fill(g, P().rr(174, 205, 44, 12, [6]), hex(0xd9a23a))
            }
            g.restoreGState(); return
        }
        guard pass == .front else { return }
        g.saveGState(); g.translateBy(x: 193, y: 238); g.rotate(by: CGFloat(rot * 0.5)); g.translateBy(x: -193, y: -238)
        cached(g, "backpack.straps", CGRect(x: 60, y: 224, width: 272, height: 104)) { g in
            for s in [-1.0, 1.0] {
                let x0 = 193 + s * 84
                let p = P().m(x0 - s * 10, 232).c(x0 - s * 14, 260, x0 - s * 16, 285, x0 - s * 30, 308).l(x0 - s * 8, 316).c(x0 + s * 6, 290, x0 + s * 10, 262, x0 + s * 12, 236).close()
                fillShadowed(g, p, hex(0x7a4a16), rgba(40, 20, 0, 0.4), blur: 7, dy: 4)
                lin(g, p, [(0, hex(0xa56a24)), (1, hex(0x6a3e10))], x0 - 30, 0, x0 + 12, 0)
                withClip(g, p) { stroke(g, P().m(x0 - s * 10 + s * 3, 236).c(x0 - s * 12, 262, x0 - s * 14, 286, x0 - s * 26, 306), rgba(255, 225, 160, 0.6), 1.5, dash: [5, 4]) }
            }
            fillShadowed(g, P().rr(96, 286, 200, 11, [5]), hex(0x7a4a16), rgba(40, 20, 0, 0.35), blur: 5, dy: 3)
            let bk = P().rr(181, 282, 24, 19, [5])
            fill(g, bk, hex(0xd8d8de)); stroke(g, bk, hex(0x777777), 1.3)
        }
        g.restoreGState()
    }

    // MARK: thumbnails (panel tiles)

    /// A small stand-in penguin (head, belly, eyes, beak) in image px, for the wardrobe tiles.
    static func drawMiniPenguin(_ g: CGContext) {
        let dark = hex(0x2d2d34), white = hex(0xf8f8f8)
        fill(g, P().ell(192, 322, 150, 112), dark)
        fill(g, P().ell(192, 332, 112, 100), white)
        fill(g, P().ell(52, 320, 44, 82, rot: 0.3), dark); fill(g, P().ell(332, 320, 44, 82, rot: -0.3), dark)
        fill(g, P().ell(128, 438, 40, 18), hex(0xffa726)); fill(g, P().ell(256, 438, 40, 18), hex(0xffa726))
        let head = P(); head.p.addPath(headSilhouette)
        fill(g, head, dark)
        fill(g, P().ell(192, 190, 138, 88), white)
        for x in [127.0, 257.0] {
            fill(g, P().circle(x, 151, 19), hex(0x1a1a1a)); fill(g, P().circle(x - 6, 144, 6), .white)
        }
        fill(g, P().ell(192, 207, 25, 17), hex(0xffa726))
        fill(g, P().ell(86, 188, 24, 14), rgba(255, 150, 150, 0.35)); fill(g, P().ell(298, 188, 24, 14), rgba(255, 150, 150, 0.35))
    }

    /// Crop (image px) shown in a wardrobe tile for each slot.
    static func thumbRect(_ slot: OutfitSlot) -> CGRect {
        // all four share the tile aspect (74 x 72 pt = 1.028)
        switch slot {
        case .head: return CGRect(x: -45, y: -215, width: 474, height: 461)
        case .face: return CGRect(x: -10, y: -30, width: 404, height: 393)
        case .neck: return CGRect(x: -8, y: 90, width: 400, height: 389)
        case .back: return CGRect(x: -16, y: 70, width: 424, height: 413)
        }
    }

    /// Draws item `id` at rest on the stand-in penguin into `g` (y down, any size), cropped to the slot's tile region.
    static func drawThumbnail(_ g: CGContext, id: String, size: CGSize) {
        guard let it = OutfitLogic.item(id) else { return }
        let r = thumbRect(it.slot)
        g.saveGState()
        g.clip(to: CGRect(origin: .zero, size: size))
        g.scaleBy(x: size.width / r.width, y: size.height / r.height); g.translateBy(x: -r.minX, y: -r.minY)
        var m = OutfitMotion()
        if id == "scarf" {   // tails hang straight down
            m.tail = (0..<7).map { CGPoint(x: 256, y: 262 + Double($0) * 17) }
            m.tail2 = (0..<6).map { CGPoint(x: 244, y: 268 + Double($0) * 14) }
        }
        if it.layers.contains(.behind) { draw(id, g, m, .behind) }
        drawMiniPenguin(g)
        draw(id, g, m, .front)
        g.restoreGState()
    }
}
