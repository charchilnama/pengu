import AppKit
import CoreGraphics
import Metal

/// Procedural artwork for every `SpriteKind`, drawn once with CoreGraphics into one premultiplied RGBA atlas
/// (8 x 6 cells of 128 px; cell index = SpriteKind.rawValue). Colours are display (sRGB) values, drawn as-is.
/// Each artwork fills a "content rect" of the cell whose aspect (w/h) is `aspect(for:)`.
enum SpriteAtlas {
    static let cellPx = 128, cols = 8, rows = 6
    static var widthPx: Int { cols * cellPx }
    static var heightPx: Int { rows * cellPx }
    static let pad = 4

    // MARK: SVG artwork (Resources/sprites/<kindName>.svg); procedural CoreGraphics drawing below is the per-kind fallback.

    nonisolated(unsafe) private static var folderOverride: URL?
    nonisolated(unsafe) private static var cache: [SpriteKind: (image: NSImage, aspect: Double)]?
    private static let lock = NSLock()

    /// Point the atlas at the sprite folder (the renderer passes `<penguin assets>/../sprites`).
    static func configure(folder: URL) {
        lock.lock(); defer { lock.unlock() }
        folderOverride = folder; cache = nil
    }

    private static func spriteFolder() -> URL {
        if let f = folderOverride { return f }
        // dev tools (brainlab / bench) that never construct a renderer: the repo's Resources/sprites, found from this file.
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/sprites")
    }

    private static func svgs() -> [SpriteKind: (image: NSImage, aspect: Double)] {
        lock.lock(); defer { lock.unlock() }
        if let c = cache { return c }
        var out: [SpriteKind: (image: NSImage, aspect: Double)] = [:]
        let dir = spriteFolder()
        for k in SpriteKind.allCases {
            let url = dir.appendingPathComponent(name(k) + ".svg")
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8),
                  let vb = viewBox(text), vb.h > 0, let img = NSImage(data: data), img.isValid else {
                print("SpriteAtlas: \(name(k)).svg missing or unreadable at \(url.path); using procedural fallback"); continue
            }
            out[k] = (img, vb.w / vb.h)
        }
        cache = out; return out
    }

    private static func viewBox(_ s: String) -> (w: Double, h: Double)? {
        guard let r = s.range(of: #"viewBox\s*=\s*\"[^\"]*\""#, options: .regularExpression) else { return nil }
        let nums = s[r].split(whereSeparator: { !"0123456789.-".contains($0) }).compactMap { Double($0) }
        return nums.count == 4 ? (nums[2], nums[3]) : nil
    }

    /// width / height of a sprite's artwork (SVG viewBox when available, else the procedural fallback's).
    static func aspect(for k: SpriteKind) -> Double {
        svgs()[k]?.aspect ?? fallbackAspect(k)
    }

    private static func fallbackAspect(_ k: SpriteKind) -> Double {
        switch k {
        case .question: 0.78
        case .exclamation: 0.5
        case .ellipsis: 1.6
        case .hmm: 1.5
        case .brrr: 1.5
        case .note: 0.8
        case .lightbulb: 0.8
        case .thoughtBubble: 1.3
        case .sweatDrop: 0.7
        case .coldDrop: 0.8
        case .puff: 1.4
        case .dizzyStars: 1.7
        case .confettiRect: 0.5
        case .streamer: 0.5
        case .balloon: 0.8
        case .keyboard: 1.6
        case .laptopBack: 1.3
        case .partyPopper: 0.95
        case .banner: 2.4
        case .spotlight: 0.67
        case .discoBall: 0.8
        case .popText: 1.5
        default: 1.0
        }
    }

    private static func render(_ k: SpriteKind, _ ctx: CGContext, _ size: CGSize) {
        if let svg = svgs()[k] {
            let g = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
            g.imageInterpolation = .high
            svg.image.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            draw(k, ctx, size)
        }
    }

    /// Content rect of a kind in atlas pixels (top-left origin).
    static func pixelRect(for k: SpriteKind) -> CGRect {
        let a = aspect(for: k), m = Double(cellPx - 2 * pad)
        let w = min(m, m * a), h = min(m, m / a)
        let cx = Double(k.rawValue % cols * cellPx) + Double(cellPx) / 2
        let cy = Double(k.rawValue / cols * cellPx) + Double(cellPx) / 2
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }

    /// UV rectangle (u0, v0, u1, v1) of the artwork; v grows downward (texture row 0 = top).
    static func cell(for k: SpriteKind) -> (u0: Float, v0: Float, u1: Float, v1: Float) {
        let r = pixelRect(for: k), W = Double(widthPx), H = Double(heightPx)
        return (Float(r.minX / W), Float(r.minY / H), Float(r.maxX / W), Float(r.maxY / H))
    }

    static func name(_ k: SpriteKind) -> String { String(describing: k) }

    // MARK: texture

    static func makeTexture(device: MTLDevice) -> MTLTexture {
        let W = widthPx, H = heightPx
        var bytes = [UInt8](repeating: 0, count: W * H * 4)
        let ctx = bytes.withUnsafeMutableBytes { p -> CGContext in
            CGContext(data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        }
        ctx.setAllowsAntialiasing(true); ctx.setShouldAntialias(true); ctx.interpolationQuality = .high
        for k in SpriteKind.allCases {
            let r = pixelRect(for: k)
            ctx.saveGState()
            ctx.translateBy(x: r.minX, y: Double(H) - r.maxY)   // content rect origin, y up
            render(k, ctx, CGSize(width: r.width, height: r.height))
            ctx.restoreGState()
        }
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: true)
        td.usage = [.shaderRead]
        let tex = device.makeTexture(descriptor: td)!
        ctx.data!.withMemoryRebound(to: UInt8.self, capacity: W * H * 4) {
            tex.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: $0, bytesPerRow: W * 4)
        }
        if let q = device.makeCommandQueue(), let cb = q.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() {
            b.generateMipmaps(for: tex); b.endEncoding(); cb.commit(); cb.waitUntilCompleted()
        }
        return tex
    }

    /// The whole atlas as an image (for the contact sheet).
    static func makeImage() -> CGImage {
        let W = widthPx, H = heightPx
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for k in SpriteKind.allCases {
            let r = pixelRect(for: k)
            ctx.saveGState(); ctx.translateBy(x: r.minX, y: Double(H) - r.maxY)
            render(k, ctx, CGSize(width: r.width, height: r.height)); ctx.restoreGState()
        }
        return ctx.makeImage()!
    }

    // MARK: drawing helpers

    private static func col(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    private static let ink: UInt32 = 0x3A2A45   // soft dark outline

    private static func fillStroke(_ c: CGContext, _ path: CGPath, fill: CGColor, line: CGColor? = col(ink), width: CGFloat = 5) {
        if let line {
            c.addPath(path); c.setStrokeColor(line); c.setLineWidth(width); c.setLineJoin(.round); c.setLineCap(.round); c.strokePath()
        }
        c.addPath(path); c.setFillColor(fill); c.fillPath()
    }

    private static func gradient(_ a: UInt32, _ b: UInt32) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(a), col(b)] as CFArray, locations: [0, 1])!
    }

    /// Fill `path` with a vertical gradient (top colour -> bottom colour) inside the given rect.
    private static func gradFill(_ c: CGContext, _ path: CGPath, top: UInt32, bottom: UInt32, rect: CGRect) {
        c.saveGState(); c.addPath(path); c.clip()
        c.drawLinearGradient(gradient(top, bottom), start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
        c.restoreGState()
    }

    private static func gloss(_ c: CGContext, _ r: CGRect, _ alpha: CGFloat = 0.75) {
        c.saveGState(); c.setFillColor(col(0xFFFFFF, alpha)); c.fillEllipse(in: r); c.restoreGState()
    }

    private static func heartPath(_ rect: CGRect) -> CGPath {
        let p = CGMutablePath(); let n = 64
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 * .pi
            let x = 16 * pow(sin(t), 3)
            let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
            let pt = CGPoint(x: rect.midX + CGFloat(x / 34) * rect.width, y: rect.midY + CGFloat((y + 2.5) / 31) * rect.height)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath(); return p
    }

    private static func starPath(_ c: CGPoint, _ R: CGFloat, _ r: CGFloat, points: Int, rot: CGFloat = .pi / 2) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<(points * 2) {
            let a = rot + CGFloat(i) * .pi / CGFloat(points)
            let rad = i % 2 == 0 ? R : r
            let pt = CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath(); return p
    }

    private static func sparklePath(_ c: CGPoint, _ R: CGFloat, _ waist: CGFloat) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<4 {
            let a = CGFloat(i) * .pi / 2 + .pi / 2
            let tip = CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R)
            let a2 = a + .pi / 2
            let nxt = CGPoint(x: c.x + cos(a2) * R, y: c.y + sin(a2) * R)
            if i == 0 { p.move(to: tip) }
            let ctl = CGPoint(x: c.x + cos(a + .pi / 4) * R * waist, y: c.y + sin(a + .pi / 4) * R * waist)
            p.addQuadCurve(to: nxt, control: ctl)
        }
        p.closeSubpath(); return p
    }

    private static func text(_ c: CGContext, _ s: String, in rect: CGRect, fill: UInt32, outline: UInt32? = ink, stroke: CGFloat = 9, serifRounded: Bool = true, italic: Bool = false) {
        var font = NSFont.systemFont(ofSize: 100, weight: .black)
        if serifRounded, let d = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: 100) { font = f }
        let fillStr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: col(fill))!])
        let outStr = outline.map { NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: col($0))!, .strokeColor: NSColor(cgColor: col($0))!, .strokeWidth: stroke * 0.8]) }
        let str = fillStr
        let sz = str.size()
        let sc = min(rect.width / sz.width, rect.height / sz.height) * (outline == nil ? 1 : 0.9) * (s.count == 1 ? 1.4 : 1)
        c.saveGState()
        c.translateBy(x: rect.midX, y: rect.midY); c.scaleBy(x: sc, y: sc)
        let gc = NSGraphicsContext(cgContext: c, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
        outStr?.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
        str.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        c.restoreGState()
    }

    private static func bubble(_ w: CGFloat, _ h: CGFloat, tail: Bool) -> CGPath {
        let r = CGRect(x: 6, y: tail ? 16 : 6, width: w - 12, height: h - (tail ? 22 : 12))
        let p = CGMutablePath(); p.addRoundedRect(in: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2)
        if tail {
            p.move(to: CGPoint(x: r.minX + r.width * 0.22, y: r.minY + 3)); p.addLine(to: CGPoint(x: r.minX + r.width * 0.12, y: 5))
            p.addLine(to: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + 3)); p.closeSubpath()
        }
        return p
    }

    private static func drop(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.midX, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.3), control1: CGPoint(x: r.midX + r.width * 0.1, y: r.maxY - r.height * 0.3), control2: CGPoint(x: r.maxX, y: r.minY + r.height * 0.55))
        p.addCurve(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.3), control1: CGPoint(x: r.maxX, y: r.minY - r.height * 0.1), control2: CGPoint(x: r.minX, y: r.minY - r.height * 0.1))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY), control1: CGPoint(x: r.minX, y: r.minY + r.height * 0.55), control2: CGPoint(x: r.midX - r.width * 0.1, y: r.maxY - r.height * 0.3))
        p.closeSubpath(); return p
    }

    private static func cloud(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let bumps: [(CGFloat, CGFloat, CGFloat)] = [(0.2, 0.42, 0.22), (0.38, 0.65, 0.24), (0.62, 0.66, 0.26), (0.8, 0.45, 0.21), (0.66, 0.3, 0.24), (0.36, 0.3, 0.24)]
        for (x, y, rad) in bumps { p.addEllipse(in: CGRect(x: r.minX + x * r.width - rad * r.height, y: r.minY + y * r.height - rad * r.height, width: rad * 2 * r.height, height: rad * 2 * r.height)) }
        p.addRoundedRect(in: CGRect(x: r.minX + r.width * 0.25, y: r.minY + r.height * 0.3, width: r.width * 0.5, height: r.height * 0.35), cornerWidth: 4, cornerHeight: 4)
        return p
    }

    // MARK: artwork

    private static func draw(_ k: SpriteKind, _ c: CGContext, _ s: CGSize) {
        let W = s.width, H = s.height
        let full = CGRect(x: 4, y: 4, width: W - 8, height: H - 8)
        switch k {
        case .heart:
            let r = full.insetBy(dx: 2, dy: 2), p = heartPath(r)
            fillStroke(c, p, fill: col(0xFF3B5C), line: col(0x8A1030), width: 6)
            gradFill(c, p, top: 0xFF7A94, bottom: 0xE0143F, rect: r)
            gloss(c, CGRect(x: r.minX + r.width * 0.16, y: r.minY + r.height * 0.58, width: r.width * 0.22, height: r.height * 0.2))
        case .heartBroken:
            let r = full.insetBy(dx: 2, dy: 2), p = heartPath(r)
            fillStroke(c, p, fill: col(0xC93A68), line: col(0x5A1030), width: 6)
            gradFill(c, p, top: 0xE8648A, bottom: 0xA82050, rect: r)
            let z = CGMutablePath(); let x0 = r.midX
            z.move(to: CGPoint(x: x0 + 4, y: r.maxY + 4))
            for (dx, fy) in [(-12.0, 0.8), (10.0, 0.62), (-10.0, 0.45), (8.0, 0.28), (-4.0, 0.12)] { z.addLine(to: CGPoint(x: x0 + dx, y: r.minY + r.height * fy)) }
            z.addLine(to: CGPoint(x: x0 + 2, y: r.minY - 4))
            c.saveGState(); c.addPath(p); c.clip()
            c.setBlendMode(.clear); c.setLineWidth(8); c.setLineJoin(.miter); c.addPath(z); c.strokePath()
            c.setBlendMode(.normal); c.setStrokeColor(col(0x5A1030)); c.setLineWidth(2.5); c.addPath(z.copy(strokingWithWidth: 8, lineCap: .butt, lineJoin: .miter, miterLimit: 4)); c.strokePath()
            c.restoreGState()
        case .sparkle:
            let ctr = CGPoint(x: W / 2, y: H / 2), p = sparklePath(ctr, W / 2 - 6, 0.16)
            fillStroke(c, p, fill: col(0xFFC93C), line: col(0xB86A00, 0.9), width: 4)
            c.addPath(sparklePath(ctr, W / 2 - 22, 0.12)); c.setFillColor(col(0xFFFFFF)); c.fillPath()
        case .star:
            let ctr = CGPoint(x: W / 2, y: H / 2 - 3), p = starPath(ctr, W / 2 - 8, (W / 2 - 8) * 0.48, points: 5)
            fillStroke(c, p, fill: col(0xFFD43B), line: col(0xB06A10), width: 8)
            gradFill(c, p, top: 0xFFF19A, bottom: 0xFFB81F, rect: full)
            gloss(c, CGRect(x: W * 0.4, y: H * 0.55, width: W * 0.1, height: H * 0.1), 0.7)
        case .glow:
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFFFFF, 1), col(0xFFFFFF, 0.55), col(0xFFFFFF, 0.14), col(0xFFFFFF, 0)] as CFArray, locations: [0, 0.22, 0.6, 1])!
            c.drawRadialGradient(g, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 0, endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: W / 2 - 4, options: [])
        case .question:
            text(c, "?", in: full.insetBy(dx: 2, dy: 2), fill: 0xFFE066, stroke: 12)
        case .exclamation:
            text(c, "!", in: full.insetBy(dx: 2, dy: 2), fill: 0xFF5A4A, stroke: 12)
        case .ellipsis:
            let p = bubble(W, H, tail: false)
            fillStroke(c, p, fill: col(0xFFFFFF), line: col(ink), width: 5)
            for i in 0..<3 {
                let x = W * (0.28 + 0.22 * CGFloat(i)); let rr: CGFloat = 8
                c.setFillColor(col(0x4A3A5A)); c.fillEllipse(in: CGRect(x: x - rr, y: H / 2 - rr, width: rr * 2, height: rr * 2))
            }
        case .hmm:
            let p = bubble(W, H, tail: true)
            fillStroke(c, p, fill: col(0xFFFFFF), line: col(ink), width: 5)
            text(c, "hmm", in: CGRect(x: 18, y: 28, width: W - 36, height: H - 46), fill: 0x5A4A6A, outline: nil, serifRounded: true)
        case .brrr:
            text(c, "brrr", in: CGRect(x: 18, y: 14, width: W - 36, height: H - 28), fill: 0xBFEBFF, stroke: 12)
            c.setStrokeColor(col(0x6FB8E8)); c.setLineWidth(4); c.setLineCap(.round)
            for (x, y0) in [(CGFloat(8), CGFloat(H * 0.28)), (W - 10, H * 0.7)] {
                let z = CGMutablePath(); z.move(to: CGPoint(x: x, y: y0))
                z.addLine(to: CGPoint(x: x - 4, y: y0 + 7)); z.addLine(to: CGPoint(x: x + 4, y: y0 + 14)); z.addLine(to: CGPoint(x: x - 4, y: y0 + 21))
                c.addPath(z); c.strokePath()
            }
        case .zzz:
            text(c, "Z", in: full.insetBy(dx: 4, dy: 4), fill: 0xD6EEFF, stroke: 12)
        case .note:
            let p = CGMutablePath()
            let hx = W * 0.36, hy = H * 0.2
            p.addEllipse(in: CGRect(x: hx - 20, y: hy - 14, width: 40, height: 28))
            let stem = CGMutablePath(); stem.addRect(CGRect(x: hx + 11, y: hy, width: 9, height: H - 40))
            let flag = CGMutablePath(); flag.move(to: CGPoint(x: hx + 20, y: H - 14))
            flag.addCurve(to: CGPoint(x: W - 8, y: H * 0.38), control1: CGPoint(x: hx + 24, y: H * 0.65), control2: CGPoint(x: W - 6, y: H * 0.7))
            flag.addCurve(to: CGPoint(x: hx + 20, y: H * 0.62), control1: CGPoint(x: W - 20, y: H * 0.6), control2: CGPoint(x: hx + 24, y: H * 0.58))
            flag.closeSubpath()
            p.addPath(stem); p.addPath(flag)
            let ink = col(0x3A2A45)
            c.saveGState(); c.translateBy(x: 0, y: 0)
            c.addPath(p); c.setStrokeColor(col(0xFFFFFF)); c.setLineWidth(11); c.setLineJoin(.round); c.strokePath()
            c.addPath(p); c.setStrokeColor(ink); c.setLineWidth(8); c.strokePath()
            c.addPath(p); c.setFillColor(ink); c.fillPath()
            c.restoreGState()
        case .lightbulb:
            c.setStrokeColor(col(0xFFC21A)); c.setLineWidth(6); c.setLineCap(.round)
            let ctr = CGPoint(x: W / 2, y: H * 0.64)
            for i in 0..<7 {
                let a = CGFloat.pi * (0.0 + 1.0 * CGFloat(i) / 6) + 0.0
                let a2 = a + 0.0
                _ = a2
                c.move(to: CGPoint(x: ctr.x + cos(a) * (W * 0.34), y: ctr.y + sin(a) * (W * 0.34)))
                c.addLine(to: CGPoint(x: ctr.x + cos(a) * (W * 0.47), y: ctr.y + sin(a) * (W * 0.47)))
            }
            c.strokePath()
            let bulb = CGMutablePath()
            bulb.addEllipse(in: CGRect(x: ctr.x - W * 0.27, y: ctr.y - W * 0.27 - 2, width: W * 0.54, height: W * 0.54))
            bulb.addRoundedRect(in: CGRect(x: ctr.x - W * 0.14, y: H * 0.18, width: W * 0.28, height: H * 0.28), cornerWidth: 6, cornerHeight: 6)
            fillStroke(c, bulb, fill: col(0xFFE45C), line: col(0x9A6A00), width: 6)
            gradFill(c, bulb, top: 0xFFF6B0, bottom: 0xFFD21F, rect: CGRect(x: 0, y: H * 0.2, width: W, height: H * 0.7))
            gloss(c, CGRect(x: ctr.x - W * 0.17, y: ctr.y + 2, width: W * 0.12, height: W * 0.16), 0.8)
            let base = CGRect(x: ctr.x - W * 0.15, y: 4, width: W * 0.3, height: H * 0.2)
            c.addPath(CGPath(roundedRect: base, cornerWidth: 5, cornerHeight: 5, transform: nil)); c.setFillColor(col(0x8E96A8)); c.fillPath()
            c.addPath(CGPath(roundedRect: base, cornerWidth: 5, cornerHeight: 5, transform: nil)); c.setStrokeColor(col(ink)); c.setLineWidth(4); c.strokePath()
        case .thoughtBubble:
            let r = CGRect(x: 4, y: H * 0.14, width: W - 8, height: H * 0.84)
            let p = cloud(r)
            fillStroke(c, p, fill: col(0xFFFFFF), line: col(ink), width: 7)
            c.addPath(p); c.setFillColor(col(0xFFFFFF)); c.fillPath()
        case .thoughtDot:
            let r = full.insetBy(dx: 14, dy: 14)
            let p = CGPath(ellipseIn: r, transform: nil)
            fillStroke(c, p, fill: col(0xFFFFFF), line: col(ink), width: 6)
            gloss(c, CGRect(x: r.minX + 10, y: r.midY + 8, width: 14, height: 10), 0.6)
        case .sweatDrop:
            let r = CGRect(x: 8, y: 6, width: W - 16, height: H - 12), p = drop(r)
            fillStroke(c, p, fill: col(0x58B8F0), line: col(0x1D5C98), width: 6)
            gradFill(c, p, top: 0xA6E2FF, bottom: 0x3C9CE0, rect: r)
            gloss(c, CGRect(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.18, width: r.width * 0.2, height: r.height * 0.28), 0.8)
        case .coldDrop:
            let ctr = CGPoint(x: W / 2, y: H / 2)
            c.setLineCap(.round)
            for (col_, w_) in [(col(0x2F7DB8), CGFloat(13)), (col(0xE6FAFF), CGFloat(7))] {
                c.setStrokeColor(col_); c.setLineWidth(w_)
                for i in 0..<3 {
                    let a = CGFloat(i) * .pi / 3 + .pi / 2, R = W / 2 - 12
                    c.move(to: CGPoint(x: ctr.x + cos(a) * R, y: ctr.y + sin(a) * R)); c.addLine(to: CGPoint(x: ctr.x - cos(a) * R, y: ctr.y - sin(a) * R))
                }
                c.strokePath()
            }
        case .puff:
            let r = full.insetBy(dx: 2, dy: 6)
            let p = CGMutablePath()
            for (x, y, rad) in [(0.28, 0.5, 0.3), (0.5, 0.62, 0.36), (0.72, 0.48, 0.3), (0.5, 0.36, 0.3)] as [(CGFloat, CGFloat, CGFloat)] {
                p.addEllipse(in: CGRect(x: r.minX + x * r.width - rad * r.height, y: r.minY + y * r.height - rad * r.height, width: rad * 2 * r.height, height: rad * 2 * r.height))
            }
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFFFFF, 0.95), col(0xE6EEF8, 0.9)] as CFArray, locations: [0, 1])!
            c.saveGState(); c.setShadow(offset: .zero, blur: 6, color: col(0x8AA0C0, 0.5))
            c.addPath(p); c.setFillColor(col(0xFFFFFF, 0.95)); c.fillPath(); c.restoreGState()
            c.saveGState(); c.addPath(p); c.clip()
            c.drawLinearGradient(g, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: []); c.restoreGState()
        case .dizzyStars:
            for i in 0..<3 {
                let a = CGFloat(i) * 2 * .pi / 3 + .pi / 2
                let ctr = CGPoint(x: W / 2 + cos(a) * W * 0.32, y: H / 2 + sin(a) * H * 0.1 + (i == 0 ? 0 : 0))
                let p = starPath(ctr, 17, 8, points: 5)
                fillStroke(c, p, fill: col(0xFFD43B), line: col(0xB06A10), width: 5)
            }
            c.setStrokeColor(col(0xFFFFFF, 0.8)); c.setLineWidth(3); c.setLineCap(.round)
            c.strokeEllipse(in: CGRect(x: W * 0.18, y: H * 0.42, width: W * 0.64, height: H * 0.16))
        case .impact:
            c.setLineCap(.round)
            for (cc, ww) in [(col(0x7A3A10), CGFloat(13)), (col(0xFFD04A), CGFloat(7))] {
                c.setStrokeColor(cc); c.setLineWidth(ww)
                for i in 0..<8 {
                    let a = CGFloat(i) * .pi / 4 + .pi / 8, r0: CGFloat = i % 2 == 0 ? 26 : 32, r1: CGFloat = i % 2 == 0 ? W / 2 - 8 : W / 2 - 20
                    c.move(to: CGPoint(x: W / 2 + cos(a) * r0, y: H / 2 + sin(a) * r0)); c.addLine(to: CGPoint(x: W / 2 + cos(a) * r1, y: H / 2 + sin(a) * r1))
                }
                c.strokePath()
            }
        case .confettiRect:
            let p = CGPath(roundedRect: CGRect(x: 4, y: 4, width: W - 8, height: H - 8), cornerWidth: 4, cornerHeight: 4, transform: nil)
            c.addPath(p); c.setFillColor(col(0xFFFFFF)); c.fillPath()
            c.addPath(p); c.setStrokeColor(col(0x000000, 0.14)); c.setLineWidth(3); c.strokePath()
            c.setFillColor(col(0x000000, 0.1)); c.fill(CGRect(x: 4, y: 4, width: W - 8, height: (H - 8) * 0.4))
        case .confettiCircle:
            let r = full.insetBy(dx: 16, dy: 16)
            c.setFillColor(col(0xFFFFFF)); c.fillEllipse(in: r)
            c.setFillColor(col(0x000000, 0.12)); c.fillEllipse(in: CGRect(x: r.minX + 6, y: r.minY, width: r.width - 12, height: r.height * 0.4))
        case .confettiTriangle:
            let p = CGMutablePath(); p.move(to: CGPoint(x: W / 2, y: H - 14)); p.addLine(to: CGPoint(x: W - 14, y: 22)); p.addLine(to: CGPoint(x: 14, y: 22)); p.closeSubpath()
            c.addPath(p); c.setFillColor(col(0xFFFFFF)); c.setStrokeColor(col(0xFFFFFF)); c.setLineWidth(8); c.setLineJoin(.round); c.strokePath()
            c.addPath(p); c.fillPath()
        case .streamer:
            let p = CGMutablePath(); p.move(to: CGPoint(x: W * 0.5, y: H - 6))
            for i in 0..<5 {
                let y0 = H - 6 - CGFloat(i) * (H - 12) / 5, y1 = H - 6 - CGFloat(i + 1) * (H - 12) / 5
                p.addCurve(to: CGPoint(x: W * 0.5, y: y1), control1: CGPoint(x: i % 2 == 0 ? W * 0.95 : W * 0.05, y: y0 - 4), control2: CGPoint(x: i % 2 == 0 ? W * 0.95 : W * 0.05, y: y1 + 4))
            }
            c.addPath(p); c.setStrokeColor(col(0xFFFFFF)); c.setLineWidth(9); c.setLineCap(.round); c.strokePath()
        case .partyPopper:
            let cone = CGMutablePath(); cone.move(to: CGPoint(x: 8, y: 10)); cone.addLine(to: CGPoint(x: W * 0.74, y: H * 0.34)); cone.addLine(to: CGPoint(x: W * 0.46, y: H * 0.66)); cone.closeSubpath()
            fillStroke(c, cone, fill: col(0xFFB020), line: col(0x7A3A10), width: 6)
            gradFill(c, cone, top: 0xFFD060, bottom: 0xFF8A1A, rect: full)
            c.saveGState(); c.addPath(cone); c.clip()
            c.setStrokeColor(col(0xFF3B7A)); c.setLineWidth(8)
            for t in [0.38, 0.62] as [CGFloat] { c.move(to: CGPoint(x: 8 + t * 80, y: 6)); c.addLine(to: CGPoint(x: 8 + t * 80 - 30, y: H * 0.8)); }
            c.strokePath(); c.restoreGState()
            c.setLineCap(.round)
            let cols: [UInt32] = [0xFF3B7A, 0x3BC8FF, 0xFFE03B, 0x6BE04B, 0xB06BFF]
            let tipC = CGPoint(x: W * 0.6, y: H * 0.5)
            for i in 0..<9 {
                let a = 0.05 + CGFloat(i) * 0.15, r0: CGFloat = 20, r1: CGFloat = 32 + CGFloat((i * 7) % 4) * 8
                let q = CGPoint(x: tipC.x + cos(a) * r0 + 6, y: tipC.y + sin(a) * r0 + 10)
                c.setStrokeColor(col(cols[i % cols.count])); c.setLineWidth(5)
                c.move(to: q); c.addLine(to: CGPoint(x: tipC.x + cos(a) * r1 + 6, y: tipC.y + sin(a) * r1 + 10)); c.strokePath()
            }
        case .balloon:
            let r = CGRect(x: 8, y: H * 0.3, width: W - 16, height: H * 0.68)
            c.setStrokeColor(col(0x8A7F95)); c.setLineWidth(3); c.setLineCap(.round)
            let st = CGMutablePath(); st.move(to: CGPoint(x: W / 2, y: H * 0.3)); st.addCurve(to: CGPoint(x: W * 0.5, y: 4), control1: CGPoint(x: W * 0.35, y: H * 0.2), control2: CGPoint(x: W * 0.65, y: H * 0.1))
            c.addPath(st); c.strokePath()
            let tie = CGMutablePath(); tie.move(to: CGPoint(x: W / 2, y: H * 0.32)); tie.addLine(to: CGPoint(x: W / 2 - 7, y: H * 0.25)); tie.addLine(to: CGPoint(x: W / 2 + 7, y: H * 0.25)); tie.closeSubpath()
            let bp = CGMutablePath(); bp.addEllipse(in: r)
            c.addPath(tie); c.setFillColor(col(0xE8E8EE)); c.fillPath()
            c.addPath(bp); c.setFillColor(col(0xF0F0F6)); c.fillPath()
            gradFill(c, bp, top: 0xFFFFFF, bottom: 0xD0D0DA, rect: r)
            c.addPath(bp); c.setStrokeColor(col(0x000000, 0.14)); c.setLineWidth(3); c.strokePath()
            gloss(c, CGRect(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.55, width: r.width * 0.18, height: r.height * 0.26), 0.95)
        case .keyboard:
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 14, y: 6)); body.addLine(to: CGPoint(x: W - 14, y: 6)); body.addLine(to: CGPoint(x: W - 4, y: H - 8)); body.addLine(to: CGPoint(x: 4, y: H - 8)); body.closeSubpath()
            fillStroke(c, body, fill: col(0xC9CDD6), line: col(0x3A3F4C), width: 5)
            gradFill(c, body, top: 0xE8EBF0, bottom: 0xB4B9C6, rect: full)
            let rowsN = 4
            for r_ in 0..<rowsN {
                let t0 = CGFloat(r_) / CGFloat(rowsN), t1 = (CGFloat(r_) + 0.78) / CGFloat(rowsN)
                let y0 = 12 + t0 * (H - 28), y1 = 12 + t1 * (H - 28)
                func xl(_ y: CGFloat) -> CGFloat { 16 - 10 * (y - 6) / (H - 14) }
                let n = 9
                for i in 0..<n {
                    let f0 = (CGFloat(i) + 0.08) / CGFloat(n), f1 = (CGFloat(i) + 0.92) / CGFloat(n)
                    func px(_ f: CGFloat, _ y: CGFloat) -> CGFloat { let l = xl(y), rr = W - l; return l + f * (rr - l) }
                    let kp = CGMutablePath()
                    kp.move(to: CGPoint(x: px(f0, y0), y: y0)); kp.addLine(to: CGPoint(x: px(f1, y0), y: y0)); kp.addLine(to: CGPoint(x: px(f1, y1), y: y1)); kp.addLine(to: CGPoint(x: px(f0, y1), y: y1)); kp.closeSubpath()
                    c.addPath(kp); c.setFillColor(col(r_ == rowsN - 1 && i > 1 && i < 7 ? 0xFFFFFF : 0xF6F7FA)); c.fillPath()
                    c.addPath(kp); c.setStrokeColor(col(0x6A707E)); c.setLineWidth(1.8); c.strokePath()
                }
            }
        case .laptopBack:
            let lid = CGMutablePath(); lid.addRoundedRect(in: CGRect(x: 8, y: 20, width: W - 16, height: H - 28), cornerWidth: 9, cornerHeight: 9)
            let base = CGMutablePath(); base.addRoundedRect(in: CGRect(x: 2, y: 6, width: W - 4, height: 12), cornerWidth: 5, cornerHeight: 5)
            fillStroke(c, base, fill: col(0xA8ADB8), line: col(0x3A3F4C), width: 5)
            fillStroke(c, lid, fill: col(0xCDD1D9), line: col(0x3A3F4C), width: 6)
            gradFill(c, lid, top: 0xEEF0F4, bottom: 0xB8BDC8, rect: full)
            let lc = CGPoint(x: W / 2, y: H * 0.55)
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFFFFF, 1), col(0xA8E4FF, 0.55), col(0xA8E4FF, 0)] as CFArray, locations: [0, 0.35, 1])!
            c.drawRadialGradient(g, startCenter: lc, startRadius: 0, endCenter: lc, endRadius: 26, options: [])
            c.setFillColor(col(0xFFFFFF)); c.fillEllipse(in: CGRect(x: lc.x - 8, y: lc.y - 8, width: 16, height: 16))
        case .partyHat:
            let p = CGMutablePath(); p.move(to: CGPoint(x: W / 2, y: H - 10)); p.addLine(to: CGPoint(x: 8, y: 10)); p.addLine(to: CGPoint(x: W - 8, y: 10)); p.closeSubpath()
            fillStroke(c, p, fill: col(0xFFC24A), line: col(ink), width: 6)
            c.setFillColor(col(0xFF3B7A)); c.fillEllipse(in: CGRect(x: W / 2 - 12, y: H - 26, width: 24, height: 24))
        case .firework:
            c.setLineCap(.round)
            for (cc, ww) in [(col(ink), CGFloat(11)), (col(0xFFD43B), CGFloat(6))] {
                c.setStrokeColor(cc); c.setLineWidth(ww)
                for i in 0..<12 { let a = CGFloat(i) * .pi / 6
                    c.move(to: CGPoint(x: W / 2 + cos(a) * 22, y: H / 2 + sin(a) * 22)); c.addLine(to: CGPoint(x: W / 2 + cos(a) * 52, y: H / 2 + sin(a) * 52)) }
                c.strokePath()
            }
        case .giftBox:
            fillStroke(c, CGPath(roundedRect: CGRect(x: 10, y: 8, width: W - 20, height: H * 0.6), cornerWidth: 8, cornerHeight: 8, transform: nil), fill: col(0x3CB0EA))
            fillStroke(c, CGPath(rect: CGRect(x: W / 2 - 12, y: 8, width: 24, height: H * 0.6), transform: nil), fill: col(0xFFD43B), width: 4)
        case .trophy:
            let p = CGMutablePath(); p.move(to: CGPoint(x: 26, y: H - 14)); p.addLine(to: CGPoint(x: W - 26, y: H - 14)); p.addCurve(to: CGPoint(x: W / 2, y: H * 0.35), control1: CGPoint(x: W - 26, y: H * 0.5), control2: CGPoint(x: W * 0.7, y: H * 0.35)); p.addCurve(to: CGPoint(x: 26, y: H - 14), control1: CGPoint(x: W * 0.3, y: H * 0.35), control2: CGPoint(x: 26, y: H * 0.5))
            fillStroke(c, p, fill: col(0xFFC21A))
            fillStroke(c, CGPath(roundedRect: CGRect(x: 30, y: 8, width: W - 60, height: 20), cornerWidth: 5, cornerHeight: 5, transform: nil), fill: col(0x9A6A3A))
        case .bunting:
            for i in 0..<6 {
                let x = 14 + CGFloat(i) * (W - 28) / 6
                let p = CGMutablePath(); p.move(to: CGPoint(x: x, y: H - 14)); p.addLine(to: CGPoint(x: x + (W - 28) / 6 - 4, y: H - 14)); p.addLine(to: CGPoint(x: x + (W - 28) / 12, y: H * 0.35)); p.closeSubpath()
                fillStroke(c, p, fill: col([0xFF3B7A, 0xFFD43B, 0x3BC8FF, 0x6BE04B, 0xB06BFF, 0xFF9A1F][i]), width: 4)
            }
        case .cake:
            fillStroke(c, CGPath(roundedRect: CGRect(x: 10, y: 10, width: W - 20, height: H * 0.42), cornerWidth: 8, cornerHeight: 8, transform: nil), fill: col(0xF6C47A))
            fillStroke(c, CGPath(roundedRect: CGRect(x: 8, y: H * 0.4, width: W - 16, height: H * 0.22), cornerWidth: 8, cornerHeight: 8, transform: nil), fill: col(0xFF9CC4))
            for (i, cc) in [0x3BC8FF, 0xFFD43B, 0xB06BFF].enumerated() {
                let x = W * (0.28 + 0.22 * CGFloat(i))
                fillStroke(c, CGPath(rect: CGRect(x: x - 5, y: H * 0.62, width: 10, height: H * 0.22), transform: nil), fill: col(UInt32(cc)), width: 3)
                c.setFillColor(col(0xFFB020)); c.fillEllipse(in: CGRect(x: x - 5, y: H * 0.86, width: 10, height: 14))
            }
        case .banner:
            let r = CGRect(x: 14, y: H * 0.14, width: W - 28, height: H * 0.72)
            fillStroke(c, CGPath(rect: r, transform: nil), fill: col(0xFFE9A8))
            c.setFillColor(col(0xFF3B7A))
            for i in 0..<4 { c.fill(CGRect(x: r.minX + 14 + CGFloat(i) * (r.width - 28) / 4, y: r.midY - 10, width: (r.width - 28) / 6, height: 20)) }
        case .spotlight:
            let p = CGMutablePath(); p.move(to: CGPoint(x: W / 2 - 4, y: H - 4)); p.addLine(to: CGPoint(x: W / 2 + 4, y: H - 4)); p.addLine(to: CGPoint(x: W - 4, y: 6)); p.addLine(to: CGPoint(x: 4, y: 6)); p.closeSubpath()
            c.addPath(p); c.setFillColor(col(0xFFFFFF, 0.35)); c.fillPath()
        case .discoBall:
            c.setStrokeColor(col(ink)); c.setLineWidth(4); c.move(to: CGPoint(x: W / 2, y: H - 2)); c.addLine(to: CGPoint(x: W / 2, y: H * 0.74)); c.strokePath()
            let bp = CGMutablePath(); bp.addEllipse(in: CGRect(x: 8, y: 6, width: W - 16, height: W - 16))
            fillStroke(c, bp, fill: col(0xC9CFDA))
            gradFill(c, bp, top: 0xFFFFFF, bottom: 0x8A90A2, rect: full)
            gloss(c, CGRect(x: W * 0.25, y: H * 0.45, width: W * 0.18, height: H * 0.2), 0.85)
        case .keyPress:
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFFFFF, 1), col(0x9FE4FF, 0.75), col(0x9FE4FF, 0)] as CFArray, locations: [0, 0.3, 1])!
            c.drawRadialGradient(g, startCenter: CGPoint(x: W / 2, y: H / 2), startRadius: 0, endCenter: CGPoint(x: W / 2, y: H / 2), endRadius: W / 2 - 4, options: [])
            let kr = CGRect(x: W * 0.3, y: H * 0.3, width: W * 0.4, height: H * 0.4)
            let kp = CGPath(roundedRect: kr, cornerWidth: 7, cornerHeight: 7, transform: nil)
            fillStroke(c, kp, fill: col(0xFFFFFF), line: col(0x4A90C0), width: 4)
        case .popText:
            let burst = CGMutablePath()
            for i in 0..<32 {
                let a = CGFloat(i) * .pi / 16, k: CGFloat = i % 2 == 0 ? 1 : 0.74
                let pt = CGPoint(x: W / 2 + cos(a) * (W / 2 - 6) * k, y: H / 2 + sin(a) * (H / 2 - 6) * k)
                if i == 0 { burst.move(to: pt) } else { burst.addLine(to: pt) }
            }
            burst.closeSubpath()
            fillStroke(c, burst, fill: col(0xFFE14D), line: col(ink), width: 5)
            fillStroke(c, CGPath(roundedRect: CGRect(x: W * 0.22, y: H * 0.38, width: W * 0.56, height: H * 0.24), cornerWidth: 8, cornerHeight: 8, transform: nil), fill: col(0xE8365D), width: 3)
        }
    }
}
