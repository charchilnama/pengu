import AppKit
import CoreGraphics
import Metal

/// Procedural artwork for every `SpriteKind`, drawn once with CoreGraphics into one premultiplied RGBA atlas
/// (8 x 14 cells of 128 px; cell index = SpriteKind.rawValue). Colours are display (sRGB) values, drawn as-is.
/// Each artwork fills a "content rect" of the cell whose aspect (w/h) is `aspect(for:)`.
enum SpriteAtlas {
    static let cellPx = 128, cols = 8, rows = 14   // 112 cells (106 SpriteKinds today)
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
        case .steam: 0.8
        case .angerMark: 1.0
        case .flower: 0.8
        case .bouquet: 0.85
        case .shiverLines: 0.7
        case .windLines: 1.7
        case .snowflake: 1.0
        case .raindrop: 0.65
        case .firefly: 1.0
        case .shootingStar: 1.7
        case .footprints: 1.5
        case .splat: 1.1
        case .puddle: 1.9
        case .hammer: 0.7
        case .swingArc: 1.8
        case .shield: 0.85
        case .fryingPan: 1.6
        case .anvil: 1.3
        case .pie: 1.5
        case .lightningBolt: 0.6
        case .springFlower: 0.6
        case .whoopeeCushion: 1.7
        case .fakeSpider: 1.2
        case .bananaPeel: 1.4
        case .icePatch: 1.9
        case .snowPile: 1.6
        case .snowball: 1.0
        case .snowman: 0.75
        case .fish: 1.6
        case .fishBone: 1.8
        case .iceCream: 0.6
        case .mug: 1.1
        case .picnicBasket: 1.3
        case .cameraFlash: 1.0
        case .clock: 1.0
        case .comb: 1.9
        case .paperPlane: 1.5
        case .rocket: 0.5
        case .net: 0.6
        case .blanket: 1.4
        case .umbrella: 1.0
        case .throne: 0.8
        case .ruleBook: 0.85
        case .shoppingBag: 0.85
        case .ball: 1.0
        case .stopwatch: 0.9
        case .guitar: 0.45
        case .bee: 1.3
        case .butterfly: 1.4
        case .rock: 1.3
        case .scoreCard: 0.8
        case .bug: 1.2
        case .bigScarf: 2.0
        case .scarfLong: 2.6
        case .blanketDrape: 2.4
        case .tearDrop: 0.7
        case .bumpLump: 1.1
        case .hitStar: 1.0
        case .dustPuff: 1.5
        case .speedLines: 1.3
        case .gloveL, .gloveR: 0.9
        case .hairBowProp: 1.5
        case .heartSmall: 1.0
        case .shiverMarks: 1.7
        case .angerVein: 1.0
        case .creamDab: 0.9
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
        default:
            drawCouple(k, c, s)
        }
    }

    // MARK: couple-scene artwork

    private static func ell(_ c: CGContext, _ r: CGRect, _ fill: UInt32, line: UInt32? = ink, w: CGFloat = 5, alpha: CGFloat = 1) {
        fillStroke(c, CGPath(ellipseIn: r, transform: nil), fill: col(fill, alpha), line: line.map { col($0) }, width: w)
    }
    private static func rr(_ c: CGContext, _ r: CGRect, _ rad: CGFloat, _ fill: UInt32, line: UInt32? = ink, w: CGFloat = 5) {
        fillStroke(c, CGPath(roundedRect: r, cornerWidth: min(rad, r.width / 2), cornerHeight: min(rad, r.height / 2), transform: nil), fill: col(fill), line: line.map { col($0) }, width: w)
    }
    private static func poly(_ pts: [CGPoint], closed: Bool = true) -> CGPath {
        let p = CGMutablePath(); p.move(to: pts[0]); for q in pts.dropFirst() { p.addLine(to: q) }
        if closed { p.closeSubpath() }; return p
    }
    private static func line(_ c: CGContext, _ pts: [CGPoint], _ color: UInt32, _ w: CGFloat, alpha: CGFloat = 1) {
        c.setStrokeColor(col(color, alpha)); c.setLineWidth(w); c.setLineCap(.round); c.setLineJoin(.round)
        c.addPath(poly(pts, closed: false)); c.strokePath()
    }
    private static func cpath(_ c: CGContext, _ p: CGPath, _ color: UInt32, _ w: CGFloat, alpha: CGFloat = 1) {
        c.setStrokeColor(col(color, alpha)); c.setLineWidth(w); c.setLineCap(.round); c.setLineJoin(.round)
        c.addPath(p); c.strokePath()
    }
    /// A flower head (petals around a centre) at a point.
    private static func flowerHead(_ c: CGContext, _ ctr: CGPoint, _ R: CGFloat, petal: UInt32, centre: UInt32, n: Int = 5) {
        let pr = R * 0.52
        for i in 0..<n {
            let a = CGFloat(i) * 2 * .pi / CGFloat(n) + .pi / 2
            ell(c, CGRect(x: ctr.x + cos(a) * R * 0.58 - pr, y: ctr.y + sin(a) * R * 0.58 - pr, width: pr * 2, height: pr * 2), petal, line: 0x8A3A5A, w: 3.5)
        }
        ell(c, CGRect(x: ctr.x - R * 0.34, y: ctr.y - R * 0.34, width: R * 0.68, height: R * 0.68), centre, line: 0xA86A10, w: 3.5)
        gloss(c, CGRect(x: ctr.x - R * 0.2, y: ctr.y + R * 0.02, width: R * 0.2, height: R * 0.14), 0.7)
    }
    private static func leaf(_ c: CGContext, from a: CGPoint, to b: CGPoint, bulge: CGFloat, fill: UInt32 = 0x58C85A) {
        let mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2, dx = b.x - a.x, dy = b.y - a.y, l = max(1, hypot(dx, dy))
        let nx = -dy / l * bulge, ny = dx / l * bulge
        let p = CGMutablePath(); p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: mx + nx, y: my + ny)); p.addQuadCurve(to: a, control: CGPoint(x: mx - nx, y: my - ny))
        fillStroke(c, p, fill: col(fill), line: col(0x1E6A32), width: 3.5)
    }
    private static func softCircle(_ c: CGContext, _ ctr: CGPoint, _ r: CGFloat, _ color: UInt32, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(color, a), col(color, 0)] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(g, startCenter: ctr, startRadius: 0, endCenter: ctr, endRadius: r, options: [])
    }

    private static func drawCouple(_ k: SpriteKind, _ c: CGContext, _ s: CGSize) {
        let W = s.width, H = s.height
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * W, y: y * H) }
        func Rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * W, y: y * H, width: w * W, height: h * H) }
        switch k {
        case .steam:
            for (x, y, r, a) in [(0.38, 0.2, 0.2, 0.95), (0.62, 0.45, 0.22, 0.9), (0.42, 0.72, 0.19, 0.85), (0.6, 0.9, 0.1, 0.7)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let rect = CGRect(x: x * W - r * W, y: y * H - r * W * 0.9, width: r * 2 * W, height: r * 2 * W * 0.9)
                ell(c, rect, 0xFFFFFF, line: 0xB8C8E0, w: 4, alpha: a)
                gloss(c, CGRect(x: rect.minX + rect.width * 0.2, y: rect.midY + rect.height * 0.08, width: rect.width * 0.22, height: rect.height * 0.16), 0.9)
            }
        case .angerMark:
            let cx = W / 2, cy = H / 2, d = W * 0.27, r = W * 0.17
            for (sx, sy) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(CGFloat, CGFloat)] {
                let ctr = CGPoint(x: cx + sx * d, y: cy + sy * d)
                let toC = atan2(-sy, -sx), gap = CGFloat.pi * 0.62
                let p = CGMutablePath()
                p.addArc(center: ctr, radius: r, startAngle: toC + gap / 2, endAngle: toC - gap / 2 + 2 * .pi, clockwise: false)
                cpath(c, p, 0x6A0A14, W * 0.12); cpath(c, p, 0xFF3A2E, W * 0.065)
            }
        case .flower:
            let ctr = P(0.5, 0.7)
            line(c, [P(0.5, 0.52), P(0.46, 0.3), P(0.5, 0.06)], ink, 12); line(c, [P(0.5, 0.52), P(0.46, 0.3), P(0.5, 0.06)], 0x4CB84C, 6)
            leaf(c, from: P(0.48, 0.24), to: P(0.82, 0.38), bulge: 7); leaf(c, from: P(0.47, 0.16), to: P(0.15, 0.3), bulge: 6)
            flowerHead(c, ctr, W * 0.34, petal: 0xFF8AB8, centre: 0xFFD43B)
        case .bouquet:
            let paper = CGMutablePath(); paper.move(to: P(0.2, 0.62)); paper.addLine(to: P(0.8, 0.62)); paper.addLine(to: P(0.56, 0.04)); paper.addLine(to: P(0.44, 0.04)); paper.closeSubpath()
            for (x, y) in [(0.3, 0.6), (0.7, 0.6), (0.5, 0.7)] as [(CGFloat, CGFloat)] { line(c, [P(x, y), P(0.5, 0.45)], 0x2E8A3E, 5) }
            fillStroke(c, paper, fill: col(0xFFF2D0), line: col(0x8A5A30), width: 5)
            c.saveGState(); c.addPath(paper); c.clip(); c.setFillColor(col(0xFF9CC4, 0.9))
            c.fill(Rc(0.2, 0.3, 0.6, 0.12)); c.restoreGState()
            flowerHead(c, P(0.27, 0.66), W * 0.24, petal: 0xFFD43B, centre: 0xFF8A3A)
            flowerHead(c, P(0.73, 0.66), W * 0.24, petal: 0xFF6A8A, centre: 0xFFE066)
            flowerHead(c, P(0.5, 0.82), W * 0.26, petal: 0xFFFFFF, centre: 0xFFC21A)
            let bow = CGMutablePath(); bow.move(to: P(0.5, 0.36)); bow.addLine(to: P(0.32, 0.46)); bow.addLine(to: P(0.32, 0.26)); bow.closeSubpath()
            bow.move(to: P(0.5, 0.36)); bow.addLine(to: P(0.68, 0.46)); bow.addLine(to: P(0.68, 0.26)); bow.closeSubpath()
            fillStroke(c, bow, fill: col(0xE8365D), line: col(0x7A1030), width: 4)
            ell(c, Rc(0.46, 0.32, 0.08, 0.08), 0xE8365D, line: 0x7A1030, w: 3)
        case .shiverLines:
            for (x, h) in [(0.2, 0.9), (0.5, 1.0), (0.8, 0.9)] as [(CGFloat, CGFloat)] {
                let p = CGMutablePath(); let y0 = (1 - h) * H / 2 + 6
                p.move(to: CGPoint(x: x * W, y: y0))
                for i in 0..<4 {
                    let t0 = CGFloat(i) / 4, sgn: CGFloat = i % 2 == 0 ? 1 : -1
                    p.addQuadCurve(to: CGPoint(x: x * W, y: y0 + (t0 + 0.25) * (h * H - 12)), control: CGPoint(x: x * W + sgn * W * 0.2, y: y0 + (t0 + 0.125) * (h * H - 12)))
                }
                cpath(c, p, 0x2F7DB8, 9); cpath(c, p, 0xBFEBFF, 4.5)
            }
        case .windLines:
            for (i, yl) in ([(0.78, 0.8), (0.5, 1.0), (0.22, 0.7)] as [(CGFloat, CGFloat)]).enumerated() {
                let y = yl.0, len = yl.1
                let x0 = i == 1 ? 0.0 : 0.1, x1 = x0 + len * 0.9
                let p = CGMutablePath(); p.move(to: P(x0, y))
                p.addCurve(to: P(x1, y), control1: P(x0 + 0.3, y + 0.08), control2: P(x1 - 0.3, y - 0.08))
                p.addCurve(to: P(x1 - 0.02, y + 0.17), control1: P(x1 + 0.1, y + 0.04), control2: P(x1 + 0.08, y + 0.17))
                cpath(c, p, 0x6A8AB8, 8); cpath(c, p, 0xFFFFFF, 4)
            }
        case .snowflake:
            let ctr = P(0.5, 0.5), R = min(W, H) / 2 - 8
            for (cc, ww) in [(UInt32(0x4A7AB8), CGFloat(11)), (UInt32(0xEAF8FF), CGFloat(5.5))] {
                c.setStrokeColor(col(cc)); c.setLineWidth(ww); c.setLineCap(.round)
                for i in 0..<6 {
                    let a = CGFloat(i) * .pi / 3 + .pi / 2, d = CGPoint(x: cos(a), y: sin(a)), n = CGPoint(x: -sin(a), y: cos(a))
                    c.move(to: ctr); c.addLine(to: CGPoint(x: ctr.x + d.x * R, y: ctr.y + d.y * R))
                    for t in [0.5, 0.78] as [CGFloat] {
                        let b = CGPoint(x: ctr.x + d.x * R * t, y: ctr.y + d.y * R * t), l = R * 0.28 * (1.2 - t)
                        c.move(to: b); c.addLine(to: CGPoint(x: b.x + (d.x * 0.7 + n.x * 0.7) * l * 1.6, y: b.y + (d.y * 0.7 + n.y * 0.7) * l * 1.6))
                        c.move(to: b); c.addLine(to: CGPoint(x: b.x + (d.x * 0.7 - n.x * 0.7) * l * 1.6, y: b.y + (d.y * 0.7 - n.y * 0.7) * l * 1.6))
                    }
                }
                c.strokePath()
            }
        case .raindrop:
            let r = Rc(0.05, 0.04, 0.9, 0.92), p = drop(r)
            fillStroke(c, p, fill: col(0x58B8F0), line: col(0x1D5C98), width: 6)
            gradFill(c, p, top: 0xA6E2FF, bottom: 0x2F8AD8, rect: r)
            gloss(c, CGRect(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.2, width: r.width * 0.2, height: r.height * 0.26), 0.85)
        case .firefly:
            softCircle(c, P(0.5, 0.5), W * 0.5, 0xC8FF50, 0.55)
            softCircle(c, P(0.5, 0.5), W * 0.28, 0xF4FF90, 0.95)
            c.setFillColor(col(0xFFFFFF)); c.fillEllipse(in: Rc(0.4, 0.4, 0.2, 0.2))
        case .shootingStar:
            let ctr = P(0.78, 0.5), R = H * 0.46
            let tail = CGMutablePath(); tail.move(to: CGPoint(x: ctr.x, y: ctr.y + R * 0.7)); tail.addLine(to: P(0.02, 0.5)); tail.addLine(to: CGPoint(x: ctr.x, y: ctr.y - R * 0.7)); tail.closeSubpath()
            c.saveGState(); c.addPath(tail); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFE066, 0), col(0xFFE066, 0.95)] as CFArray, locations: [0, 1])!, start: P(0.02, 0.5), end: ctr, options: [])
            c.restoreGState()
            for (y, x0) in [(0.72, 0.25), (0.28, 0.25)] as [(CGFloat, CGFloat)] { line(c, [P(x0, y), P(0.58, y)], 0xFFFFFF, 4, alpha: 0.8) }
            let sp = starPath(ctr, R, R * 0.48, points: 5)
            fillStroke(c, sp, fill: col(0xFFD43B), line: col(0xB06A10), width: 7)
            gradFill(c, sp, top: 0xFFF19A, bottom: 0xFFB81F, rect: CGRect(x: ctr.x - R, y: ctr.y - R, width: 2 * R, height: 2 * R))
        case .footprints:
            func print(_ o: CGPoint, _ rot: CGFloat) {
                c.saveGState(); c.translateBy(x: o.x, y: o.y); c.rotate(by: rot)
                let u = H * 0.34
                c.setFillColor(col(0x5A4A6A, 0.85))
                c.fillEllipse(in: CGRect(x: -u * 0.5, y: -u * 0.9, width: u, height: u * 1.1))
                for i in 0..<3 {
                    let a = CGFloat(1 - i) * 0.55 + .pi / 2, t = CGPoint(x: cos(a) * u * 1.0, y: sin(a) * u * 1.0 + u * 0.1)
                    c.fillEllipse(in: CGRect(x: t.x - u * 0.27, y: t.y - u * 0.3, width: u * 0.54, height: u * 0.6))
                }
                c.restoreGState()
            }
            print(P(0.27, 0.3), 0.12); print(P(0.72, 0.18), -0.1)
        case .splat:
            let p = CGMutablePath(); let n = 28
            for i in 0..<n {
                let a = CGFloat(i) / CGFloat(n) * 2 * .pi
                let rad: CGFloat = [0.9, 0.62, 0.78, 0.55, 1.0, 0.66, 0.74][i % 7] * (i % 4 == 0 ? 1 : 0.85)
                let pt = CGPoint(x: W / 2 + cos(a) * (W / 2 - 8) * rad, y: H * 0.55 + sin(a) * (H * 0.42) * rad)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
            let sm = CGMutablePath(); sm.addPath(p)
            for (x, y, r) in [(0.3, 0.12, 0.07), (0.62, 0.1, 0.05), (0.8, 0.18, 0.04)] as [(CGFloat, CGFloat, CGFloat)] { sm.addEllipse(in: CGRect(x: x * W - r * W, y: y * H - r * W, width: r * 2 * W, height: r * 2 * W)) }
            c.addPath(sm); c.setStrokeColor(col(0xA8782A)); c.setLineWidth(8); c.setLineJoin(.round); c.strokePath()
            c.addPath(sm); c.setFillColor(col(0xFFF0C0)); c.fillPath()
            gloss(c, Rc(0.3, 0.55, 0.2, 0.12), 0.8)
        case .puddle:
            let r = Rc(0.03, 0.12, 0.94, 0.76)
            ell(c, r, 0x58B8F0, line: 0x1D5C98, w: 6)
            gradFill(c, CGPath(ellipseIn: r, transform: nil), top: 0xA6E2FF, bottom: 0x3C9CE0, rect: r)
            c.setStrokeColor(col(0xFFFFFF, 0.8)); c.setLineWidth(3.5); c.setLineCap(.round)
            c.addArc(center: P(0.5, 0.5), radius: W * 0.1, startAngle: 0.3, endAngle: 2.2, clockwise: false); c.strokePath()
            c.addArc(center: P(0.5, 0.5), radius: W * 0.2, startAngle: 3.5, endAngle: 5.6, clockwise: false); c.strokePath()
            gloss(c, Rc(0.14, 0.52, 0.12, 0.12), 0.8)
        case .hammer:
            let handle = CGMutablePath(); handle.addRoundedRect(in: Rc(0.4, 0.02, 0.2, 0.62), cornerWidth: 6, cornerHeight: 6)
            fillStroke(c, handle, fill: col(0xC88A4A), line: col(0x5A3418), width: 6)
            gradFill(c, handle, top: 0xE0A868, bottom: 0xA8703A, rect: Rc(0.4, 0.02, 0.2, 0.62))
            rr(c, Rc(0.38, 0.02, 0.24, 0.1), 5, 0x8A4A24, w: 4)
            let head = Rc(0.02, 0.5, 0.96, 0.46)
            let hp = CGPath(roundedRect: head, cornerWidth: 14, cornerHeight: 14, transform: nil)
            fillStroke(c, hp, fill: col(0xB8BEC8), line: col(0x3A3F4C), width: 6)
            gradFill(c, hp, top: 0xE4E8EE, bottom: 0x8A92A2, rect: head)
            for x in [0.0, 0.8] as [CGFloat] { rr(c, Rc(0.02 + x * 0.96 * 0.0 + (x > 0 ? 0.78 : 0.0), 0.5, 0.2, 0.46), 12, 0xE8365D, line: 0x7A1030, w: 5) }
            gloss(c, Rc(0.28, 0.78, 0.22, 0.08), 0.8)
        case .swingArc:
            let p = CGMutablePath()
            p.move(to: P(0.02, 0.1)); p.addQuadCurve(to: P(0.98, 0.6), control: P(0.35, 1.08))
            p.addQuadCurve(to: P(0.02, 0.1), control: P(0.56, 0.4)); p.closeSubpath()
            c.saveGState(); c.addPath(p); c.clip()
            c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFFFFF, 0), col(0xFFFFFF, 0.97)] as CFArray, locations: [0, 1])!, start: P(0.02, 0.15), end: P(0.95, 0.6), options: [])
            c.restoreGState()
        case .shield:
            let p = CGMutablePath(); p.move(to: P(0.08, 0.92)); p.addLine(to: P(0.92, 0.92)); p.addCurve(to: P(0.5, 0.04), control1: P(0.92, 0.45), control2: P(0.7, 0.14)); p.addCurve(to: P(0.08, 0.92), control1: P(0.3, 0.14), control2: P(0.08, 0.45))
            fillStroke(c, p, fill: col(0x3C8AE0), line: col(0x16306A), width: 7)
            gradFill(c, p, top: 0x6AB4FF, bottom: 0x2A64C0, rect: Rc(0, 0, 1, 1))
            c.saveGState(); c.addPath(p); c.clip(); c.setStrokeColor(col(0xD8DEE8)); c.setLineWidth(12); c.addPath(p); c.strokePath(); c.restoreGState()
            c.addPath(p); c.setStrokeColor(col(ink)); c.setLineWidth(3.5); c.strokePath()
            let st = starPath(P(0.5, 0.52), W * 0.24, W * 0.11, points: 5)
            fillStroke(c, st, fill: col(0xFFD43B), line: col(0xB06A10), width: 4)
        case .fryingPan:
            let handle = CGMutablePath(); handle.addRoundedRect(in: Rc(0.6, 0.4, 0.4, 0.2), cornerWidth: 8, cornerHeight: 8)
            fillStroke(c, handle, fill: col(0x8A5A34), line: col(ink), width: 5)
            rr(c, Rc(0.58, 0.44, 0.1, 0.12), 3, 0x5A5F6C, w: 3)
            let r = CGRect(x: 4, y: 3, width: W * 0.62, height: H - 6)
            ell(c, r, 0x3A3F4C, line: 0x1A1A22, w: 6)
            gradFill(c, CGPath(ellipseIn: r, transform: nil), top: 0x7A8090, bottom: 0x2A2E38, rect: r)
            let inner = r.insetBy(dx: 12, dy: 10)
            ell(c, inner, 0x2A2E38, line: 0x15161C, w: 3)
            gloss(c, CGRect(x: inner.minX + 8, y: inner.midY + 6, width: 18, height: 10), 0.55)
        case .anvil:
            let body = CGMutablePath()
            body.move(to: P(0.02, 0.78)); body.addLine(to: P(0.98, 0.78)); body.addCurve(to: P(0.78, 0.62), control1: P(0.9, 0.7), control2: P(0.9, 0.62))
            body.addLine(to: P(0.66, 0.56)); body.addLine(to: P(0.7, 0.32)); body.addLine(to: P(0.86, 0.12)); body.addLine(to: P(0.14, 0.12)); body.addLine(to: P(0.3, 0.32)); body.addLine(to: P(0.34, 0.56)); body.addLine(to: P(0.22, 0.62))
            body.addCurve(to: P(0.02, 0.78), control1: P(0.1, 0.62), control2: P(0.08, 0.7)); body.closeSubpath()
            fillStroke(c, body, fill: col(0x5A606E), line: col(0x1A1A22), width: 7)
            gradFill(c, body, top: 0x8A92A2, bottom: 0x3A3F4C, rect: Rc(0, 0.1, 1, 0.7))
            line(c, [P(0.1, 0.72), P(0.86, 0.72)], 0xC8CEDA, 4, alpha: 0.8)
            gloss(c, Rc(0.58, 0.6, 0.2, 0.06), 0.5)
        case .pie:
            let side = CGMutablePath(); side.move(to: P(0.04, 0.5)); side.addLine(to: P(0.96, 0.5)); side.addLine(to: P(0.9, 0.06)); side.addQuadCurve(to: P(0.1, 0.06), control: P(0.5, -0.06)); side.closeSubpath()
            fillStroke(c, side, fill: col(0xC8802C), line: col(0x7A4A18), width: 5)
            gradFill(c, side, top: 0xE8A24A, bottom: 0xB8702A, rect: Rc(0, 0, 1, 0.5))
            let top = Rc(0.02, 0.2, 0.96, 0.76)
            ell(c, top, 0xF0B45A, line: 0x7A4A18, w: 5)
            for i in 0..<14 { let a = CGFloat(i) / 14 * 2 * .pi; c.setFillColor(col(0xB8702A)); c.fillEllipse(in: CGRect(x: top.midX + cos(a) * top.width * 0.46 - 2.5, y: top.midY + sin(a) * top.height * 0.46 - 2.5, width: 5, height: 5)) }
            let fill = top.insetBy(dx: top.width * 0.1, dy: top.height * 0.12)
            ell(c, fill, 0xFFFBF0, line: 0xA8903A, w: 4)
            gradFill(c, CGPath(ellipseIn: fill, transform: nil), top: 0xFFFFFF, bottom: 0xF2E0B0, rect: fill)
            ell(c, CGRect(x: fill.midX - 9, y: fill.midY - 5, width: 18, height: 18), 0xE8365D, line: 0x7A1030, w: 3.5)
            gloss(c, CGRect(x: fill.minX + fill.width * 0.14, y: fill.midY + fill.height * 0.06, width: fill.width * 0.16, height: fill.height * 0.14), 0.9)
        case .lightningBolt:
            let b = poly([P(0.62, 0.97), P(0.1, 0.5), P(0.42, 0.5), P(0.3, 0.03), P(0.92, 0.6), P(0.58, 0.6)])
            fillStroke(c, b, fill: col(0xFFD43B), line: col(0x8A5A00), width: 7)
            gradFill(c, b, top: 0xFFF19A, bottom: 0xFFB81F, rect: Rc(0, 0, 1, 1))
            line(c, [P(0.56, 0.88), P(0.28, 0.54)], 0xFFFFFF, 3.5, alpha: 0.85)
        case .springFlower:
            let base = Rc(0.18, 0.02, 0.64, 0.12)
            rr(c, base, 5, 0x6A7AB8, w: 4)
            let sp = CGMutablePath(); sp.move(to: P(0.5, 0.14))
            for i in 0..<5 { let y = 0.14 + CGFloat(i) * 0.075; sp.addLine(to: P(i % 2 == 0 ? 0.76 : 0.24, y + 0.04)); sp.addLine(to: P(i % 2 == 0 ? 0.24 : 0.76, y + 0.075)) }
            sp.addLine(to: P(0.5, 0.56))
            cpath(c, sp, ink, 10); cpath(c, sp, 0xC8CEDA, 5)
            flowerHead(c, P(0.5, 0.76), W * 0.5, petal: 0xFF6A8A, centre: 0xFFD43B)
        case .whoopeeCushion:
            let p = CGMutablePath(); let n = 36
            for i in 0..<n { let a = CGFloat(i) / CGFloat(n) * 2 * .pi, rad = 1 + 0.05 * sin(CGFloat(i) * .pi); let pt = CGPoint(x: W * 0.46 + cos(a) * W * 0.44 * rad, y: H * 0.5 + sin(a) * H * 0.4 * rad); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
            p.closeSubpath()
            let nz = CGMutablePath(); nz.addRoundedRect(in: Rc(0.84, 0.36, 0.15, 0.28), cornerWidth: 5, cornerHeight: 5)
            fillStroke(c, nz, fill: col(0xD04A80), line: col(0x7A1F46), width: 5)
            fillStroke(c, p, fill: col(0xFF8AB0), line: col(0x7A1F46), width: 6)
            gradFill(c, p, top: 0xFFB8D0, bottom: 0xE8508A, rect: Rc(0, 0.1, 1, 0.8))
            c.setStrokeColor(col(0xB03A70, 0.8)); c.setLineWidth(3); c.setLineCap(.round)
            c.strokeEllipse(in: Rc(0.14, 0.26, 0.64, 0.48))
            gloss(c, Rc(0.14, 0.58, 0.14, 0.12), 0.7)
        case .fakeSpider:
            c.setLineCap(.round); c.setLineJoin(.round)
            for sx in [-1, 1] as [CGFloat] {
                for i in 0..<4 {
                    let yy = 0.82 - CGFloat(i) * 0.19, out = 0.28 + (i == 0 || i == 3 ? 0.1 : 0.2)
                    let pts = [P(0.5 + sx * 0.12, 0.5 + (yy - 0.5) * 0.2), P(0.5 + sx * out * 1.1, yy + 0.1), P(0.5 + sx * (out + 0.1), yy - 0.18)]
                    line(c, pts, ink, 8); line(c, pts, 0x2A2A38, 3.5)
                }
            }
            ell(c, Rc(0.28, 0.2, 0.44, 0.5), 0x2A2A38, line: ink, w: 5)
            ell(c, Rc(0.3, 0.46, 0.4, 0.44), 0x33334A, line: ink, w: 5)
            for x in [0.38, 0.62] as [CGFloat] { ell(c, Rc(x - 0.07, 0.6, 0.14, 0.18), 0xFFFFFF, line: ink, w: 3); c.setFillColor(col(ink)); c.fillEllipse(in: Rc(x - 0.025, 0.63, 0.05, 0.09)) }
            gloss(c, Rc(0.4, 0.28, 0.12, 0.08), 0.35)
        case .bananaPeel:
            // an eaten banana: open skin, two peeled flaps hanging from the stalk, floor shadow below
            c.setFillColor(col(0x000000, 0.12)); c.fillEllipse(in: Rc(0.08, 0.0, 0.84, 0.16))
            func flap(_ x0: CGFloat, _ x1: CGFloat, _ tx: CGFloat, _ ty: CGFloat) {
                let p = CGMutablePath(); p.move(to: P(x0, 0.62)); p.addQuadCurve(to: P(tx, ty), control: P(x0 + (tx - x0) * 0.2, 0.2)); p.addQuadCurve(to: P(x1, 0.62), control: P(x1 + (tx - x1) * 0.9, 0.5)); p.closeSubpath()
                fillStroke(c, p, fill: col(0xFFD43B), line: col(0x7A5A00), width: 5)
                gradFill(c, p, top: 0xFFEE90, bottom: 0xF2B820, rect: Rc(0, 0, 1, 1))
                let q = CGMutablePath(); q.move(to: P((x0 + x1) / 2, 0.58)); q.addQuadCurve(to: P(tx, ty + 0.06), control: P((x0 + x1) / 2 + (tx - (x0 + x1) / 2) * 0.2, 0.3)); cpath(c, q, 0xE8A820, 2.5)
            }
            flap(0.3, 0.5, 0.06, 0.1); flap(0.5, 0.7, 0.94, 0.1)
            let mid = CGMutablePath(); mid.move(to: P(0.38, 0.5)); mid.addQuadCurve(to: P(0.5, 0.1), control: P(0.36, 0.2)); mid.addQuadCurve(to: P(0.62, 0.5), control: P(0.64, 0.2)); mid.closeSubpath()
            fillStroke(c, mid, fill: col(0xFFE055), line: col(0x7A5A00), width: 5)
            let stalk = CGMutablePath(); stalk.move(to: P(0.4, 0.62)); stalk.addLine(to: P(0.6, 0.62)); stalk.addLine(to: P(0.58, 0.9)); stalk.addQuadCurve(to: P(0.46, 0.96), control: P(0.54, 0.98)); stalk.addLine(to: P(0.42, 0.86)); stalk.closeSubpath()
            fillStroke(c, stalk, fill: col(0xB8A030), line: col(0x5A4A10), width: 5)
            rr(c, Rc(0.38, 0.52, 0.24, 0.14), 6, 0xFFE055, line: 0x7A5A00, w: 5)
            gloss(c, Rc(0.43, 0.56, 0.06, 0.04), 0.8)
        case .icePatch:
            let r = Rc(0.03, 0.12, 0.94, 0.76)
            let p = CGMutablePath(); let n = 20
            for i in 0..<n { let a = CGFloat(i) / CGFloat(n) * 2 * .pi, rad: CGFloat = 0.9 + 0.1 * sin(CGFloat(i) * 2.3)
                let pt = CGPoint(x: r.midX + cos(a) * r.width / 2 * rad, y: r.midY + sin(a) * r.height / 2 * rad); i == 0 ? p.move(to: pt) : p.addLine(to: pt) }
            p.closeSubpath()
            c.addPath(p); c.setStrokeColor(col(0x4A8AC0)); c.setLineWidth(7); c.setLineJoin(.round); c.strokePath()
            c.addPath(p); c.setFillColor(col(0xBFEBFF)); c.fillPath()
            gradFill(c, p, top: 0xEAFBFF, bottom: 0x8ACCF0, rect: r)
            line(c, [P(0.2, 0.55), P(0.36, 0.7)], 0xFFFFFF, 5); line(c, [P(0.4, 0.5), P(0.5, 0.58)], 0xFFFFFF, 5)
            line(c, [P(0.62, 0.32), P(0.8, 0.5)], 0xFFFFFF, 5, alpha: 0.9)
            line(c, [P(0.35, 0.34), P(0.5, 0.4), P(0.46, 0.26)], 0x6AA8D8, 2.5)
        case .snowPile:
            let p = CGMutablePath(); p.move(to: P(0.02, 0.1))
            p.addCurve(to: P(0.3, 0.6), control1: P(0.02, 0.4), control2: P(0.14, 0.58)); p.addCurve(to: P(0.52, 0.9), control1: P(0.4, 0.62), control2: P(0.4, 0.9))
            p.addCurve(to: P(0.74, 0.55), control1: P(0.64, 0.9), control2: P(0.62, 0.58)); p.addCurve(to: P(0.98, 0.1), control1: P(0.88, 0.54), control2: P(0.98, 0.36)); p.closeSubpath()
            fillStroke(c, p, fill: col(0xFFFFFF), line: col(0x5A8AB8), width: 6)
            gradFill(c, p, top: 0xFFFFFF, bottom: 0xBCD8F0, rect: Rc(0, 0.1, 1, 0.8))
            gloss(c, Rc(0.42, 0.6, 0.12, 0.1), 0.8); gloss(c, Rc(0.18, 0.38, 0.08, 0.08), 0.7)
            for (x, y) in [(0.3, 0.2), (0.62, 0.3), (0.8, 0.18)] as [(CGFloat, CGFloat)] { c.setFillColor(col(0x9ABCE0, 0.8)); c.fillEllipse(in: Rc(x, y, 0.04, 0.05)) }
        case .snowball:
            let r = full(W, H).insetBy(dx: 4, dy: 4)
            ell(c, r, 0xFFFFFF, line: 0x5A8AB8, w: 6)
            gradFill(c, CGPath(ellipseIn: r, transform: nil), top: 0xFFFFFF, bottom: 0xB4D2EE, rect: r)
            gloss(c, CGRect(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.58, width: r.width * 0.22, height: r.height * 0.2), 0.9)
            c.setFillColor(col(0x9ABCE0, 0.7)); for (x, y) in [(0.55, 0.3), (0.66, 0.42), (0.4, 0.22)] as [(CGFloat, CGFloat)] { c.fillEllipse(in: CGRect(x: r.minX + r.width * x, y: r.minY + r.height * y, width: 6, height: 6)) }
        case .snowman:
            ell(c, Rc(0.1, 0.02, 0.8, 0.5), 0xFFFFFF, line: 0x5A8AB8, w: 5); gradFill(c, CGPath(ellipseIn: Rc(0.1, 0.02, 0.8, 0.5), transform: nil), top: 0xFFFFFF, bottom: 0xBCD8F0, rect: Rc(0.1, 0.02, 0.8, 0.5))
            line(c, [P(0.2, 0.34), P(0.0, 0.5)], ink, 7); line(c, [P(0.2, 0.34), P(0.0, 0.5)], 0x7A5A34, 3.5)
            line(c, [P(0.8, 0.34), P(1.0, 0.5)], ink, 7); line(c, [P(0.8, 0.34), P(1.0, 0.5)], 0x7A5A34, 3.5)
            ell(c, Rc(0.2, 0.42, 0.6, 0.38), 0xFFFFFF, line: 0x5A8AB8, w: 5); gradFill(c, CGPath(ellipseIn: Rc(0.2, 0.42, 0.6, 0.38), transform: nil), top: 0xFFFFFF, bottom: 0xC8E0F4, rect: Rc(0.2, 0.42, 0.6, 0.38))
            rr(c, Rc(0.22, 0.54, 0.56, 0.1), 4, 0xE8365D, line: 0x7A1030, w: 3.5)
            rr(c, Rc(0.62, 0.44, 0.12, 0.2), 4, 0xE8365D, line: 0x7A1030, w: 3.5)
            for y in [0.2, 0.34] as [CGFloat] { c.setFillColor(col(ink)); c.fillEllipse(in: Rc(0.46, 0.0 + y * 0.9 + 0.02, 0.08, 0.05)) }
            rr(c, Rc(0.28, 0.76, 0.44, 0.06), 2, 0x3A2A45, w: 3); rr(c, Rc(0.34, 0.8, 0.32, 0.18), 3, 0x3A2A45, line: 0x1A1A22, w: 3)
            // face on the head
            c.setFillColor(col(ink)); c.fillEllipse(in: Rc(0.34, 0.62, 0.07, 0.06)); c.fillEllipse(in: Rc(0.59, 0.62, 0.07, 0.06))
            let nose = poly([P(0.46, 0.57), P(0.54, 0.57), P(0.5, 0.45)]); fillStroke(c, nose, fill: col(0xFF8A1F), line: col(0x8A3A00), width: 3)
        case .fish:
            let body = CGMutablePath(); body.move(to: P(0.96, 0.5)); body.addCurve(to: P(0.2, 0.5), control1: P(0.8, 0.98), control2: P(0.38, 0.9))
            body.addLine(to: P(0.02, 0.84)); body.addQuadCurve(to: P(0.02, 0.16), control: P(0.1, 0.5)); body.addLine(to: P(0.2, 0.5))
            body.addCurve(to: P(0.96, 0.5), control1: P(0.38, 0.1), control2: P(0.8, 0.02)); body.closeSubpath()
            fillStroke(c, body, fill: col(0xFF9A3C), line: col(0x7A3A10), width: 6)
            gradFill(c, body, top: 0xFFC470, bottom: 0xF0701C, rect: Rc(0, 0, 1, 1))
            let fin = poly([P(0.4, 0.78), P(0.52, 0.98), P(0.62, 0.74)]); fillStroke(c, fin, fill: col(0xFFD07A), line: col(0x7A3A10), width: 4)
            c.setStrokeColor(col(0xFFFFFF, 0.8)); c.setLineWidth(4); c.setLineCap(.round); c.move(to: P(0.46, 0.7)); c.addQuadCurve(to: P(0.46, 0.3), control: P(0.4, 0.5)); c.strokePath()
            ell(c, Rc(0.68, 0.5, 0.15, 0.24), 0xFFFFFF, line: ink, w: 3.5); c.setFillColor(col(ink)); c.fillEllipse(in: Rc(0.73, 0.54, 0.07, 0.14))
            c.setStrokeColor(col(0x7A3A10)); c.setLineWidth(3); c.move(to: P(0.88, 0.36)); c.addQuadCurve(to: P(0.96, 0.44), control: P(0.9, 0.42)); c.strokePath()
        case .fishBone:
            let col_ = 0xF4F2EA as UInt32
            line(c, [P(0.2, 0.5), P(0.86, 0.5)], ink, 13); line(c, [P(0.2, 0.5), P(0.86, 0.5)], col_, 7)
            for x in [0.36, 0.48, 0.6, 0.72] as [CGFloat] {
                for sy in [1, -1] as [CGFloat] { let pts = [P(x, 0.5), P(x - 0.06, 0.5 + sy * 0.34)]; line(c, pts, ink, 11); line(c, pts, col_, 5.5) }
            }
            let tail = poly([P(0.22, 0.5), P(0.02, 0.88), P(0.08, 0.5), P(0.02, 0.12)]); fillStroke(c, tail, fill: col(col_), line: col(ink), width: 5)
            let head = CGMutablePath(); head.move(to: P(0.86, 0.5)); head.addQuadCurve(to: P(0.98, 0.5), control: P(0.9, 0.9)); head.addQuadCurve(to: P(0.86, 0.5), control: P(0.9, 0.1))
            fillStroke(c, head, fill: col(col_), line: col(ink), width: 5)
            ell(c, Rc(0.88, 0.46, 0.06, 0.1), ink, line: nil)
        case .iceCream:
            let cone = poly([P(0.2, 0.52), P(0.8, 0.52), P(0.5, 0.02)])
            fillStroke(c, cone, fill: col(0xE8A24A), line: col(0x7A4A18), width: 5)
            gradFill(c, cone, top: 0xF4C070, bottom: 0xC8802C, rect: Rc(0, 0, 1, 0.55))
            c.saveGState(); c.addPath(cone); c.clip(); c.setStrokeColor(col(0x9A5A20, 0.7)); c.setLineWidth(3)
            for i in -3...3 { c.move(to: P(0.5 + CGFloat(i) * 0.12, 0.54)); c.addLine(to: P(0.5 + CGFloat(i) * 0.12 + 0.36, 0.0)); c.move(to: P(0.5 + CGFloat(i) * 0.12, 0.54)); c.addLine(to: P(0.5 + CGFloat(i) * 0.12 - 0.36, 0.0)) }
            c.strokePath(); c.restoreGState()
            ell(c, Rc(0.1, 0.4, 0.8, 0.28), 0xFFB8D0, line: 0x8A3A5A, w: 5)
            ell(c, Rc(0.16, 0.56, 0.68, 0.3), 0xFFF2D8, line: 0x8A6A3A, w: 5)
            gloss(c, Rc(0.26, 0.72, 0.14, 0.07), 0.9)
            ell(c, Rc(0.4, 0.84, 0.2, 0.15), 0xE8365D, line: 0x7A1030, w: 4); line(c, [P(0.5, 0.96), P(0.56, 1.0)], 0x4A8A2A, 3)
        case .mug:
            let body = CGRect(x: W * 0.05, y: 4, width: W * 0.66, height: H - 8)
            let hnd = CGMutablePath(); hnd.addEllipse(in: Rc(0.56, 0.28, 0.4, 0.44))
            c.addPath(hnd); c.setStrokeColor(col(ink)); c.setLineWidth(17); c.strokePath(); c.setStrokeColor(col(0xE8365D)); c.setLineWidth(8); c.addPath(hnd); c.strokePath()
            let bp = CGPath(roundedRect: body, cornerWidth: 12, cornerHeight: 12, transform: nil)
            fillStroke(c, bp, fill: col(0xE8365D), line: col(ink), width: 6)
            gradFill(c, bp, top: 0xFF7090, bottom: 0xC8204A, rect: body)
            ell(c, CGRect(x: body.minX + 6, y: body.maxY - 14, width: body.width - 12, height: 14), 0x7A4A2A, line: 0x3A2010, w: 3)
            c.setFillColor(col(0xFFFFFF, 0.9)); c.fill(CGRect(x: body.minX + 6, y: body.midY - 9, width: body.width - 12, height: 14))
            gloss(c, CGRect(x: body.minX + 8, y: body.minY + body.height * 0.45, width: 8, height: body.height * 0.3), 0.6)
        case .picnicBasket:
            let hd = CGMutablePath(); hd.addArc(center: P(0.5, 0.52), radius: W * 0.3, startAngle: 0.1, endAngle: .pi - 0.1, clockwise: false)
            cpath(c, hd, ink, 13); cpath(c, hd, 0xA8723A, 7)
            let b = Rc(0.04, 0.02, 0.92, 0.55)
            let bp = CGPath(roundedRect: b, cornerWidth: 10, cornerHeight: 10, transform: nil)
            fillStroke(c, bp, fill: col(0xC88A4A), line: col(0x5A3418), width: 6)
            c.saveGState(); c.addPath(bp); c.clip(); c.setStrokeColor(col(0x8A5A2A, 0.8)); c.setLineWidth(3)
            for i in 0..<8 { let y = b.minY + CGFloat(i) * b.height / 8; c.move(to: CGPoint(x: b.minX, y: y)); c.addLine(to: CGPoint(x: b.maxX, y: y)) }
            for i in 0..<10 { let x = b.minX + CGFloat(i) * b.width / 10; c.move(to: CGPoint(x: x, y: b.minY)); c.addLine(to: CGPoint(x: x + 8, y: b.maxY)) }
            c.strokePath(); c.restoreGState()
            let lid = poly([P(0.0, 0.62), P(1.0, 0.62), P(0.94, 0.5), P(0.06, 0.5)])
            fillStroke(c, lid, fill: col(0xFF5A6A), line: col(0x7A1030), width: 5)
            c.saveGState(); c.addPath(lid); c.clip(); c.setFillColor(col(0xFFFFFF))
            for i in 0..<7 { c.fill(CGRect(x: CGFloat(i) * W / 7 + 2, y: 0, width: W / 14, height: H)) }; c.restoreGState()
            c.addPath(lid); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(3.5); c.strokePath()
        case .cameraFlash:
            c.setLineCap(.round)
            for (cc, ww) in [(UInt32(0xFFD04A), CGFloat(8)), (UInt32(0xFFFFFF), CGFloat(4))] {
                c.setStrokeColor(col(cc)); c.setLineWidth(ww)
                for i in 0..<12 { let a = CGFloat(i) * .pi / 6, r0 = W * 0.28, r1 = W * (i % 2 == 0 ? 0.48 : 0.4)
                    c.move(to: CGPoint(x: W / 2 + cos(a) * r0, y: H / 2 + sin(a) * r0)); c.addLine(to: CGPoint(x: W / 2 + cos(a) * r1, y: H / 2 + sin(a) * r1)) }
                c.strokePath()
            }
            softCircle(c, P(0.5, 0.5), W * 0.4, 0xFFFFFF, 1)
            let sp = sparklePath(P(0.5, 0.5), W * 0.32, 0.12); c.addPath(sp); c.setFillColor(col(0xFFFFFF)); c.fillPath()
        case .clock:
            let rl = Rc(0.0, 0.0, 1, 1)
            for sx in [-1, 1] as [CGFloat] {
                c.saveGState(); c.translateBy(x: W / 2 + sx * W * 0.3, y: H * 0.86); c.rotate(by: -sx * 0.5)
                let bell = CGPath(ellipseIn: CGRect(x: -W * 0.14, y: -H * 0.08, width: W * 0.28, height: H * 0.18), transform: nil)
                fillStroke(c, bell, fill: col(0xFFC21A), line: col(0x7A4A00), width: 4); c.restoreGState()
            }
            _ = rl
            for sx in [-1, 1] as [CGFloat] { line(c, [P(0.5 + sx * 0.28, 0.1), P(0.5 + sx * 0.4, 0.0)], ink, 6) }
            let r = CGRect(x: W * 0.07, y: H * 0.07, width: W * 0.86, height: H * 0.8)
            ell(c, r, 0xE8365D, line: ink, w: 6); gradFill(c, CGPath(ellipseIn: r, transform: nil), top: 0xFF7090, bottom: 0xC8204A, rect: r)
            let f = r.insetBy(dx: W * 0.1, dy: H * 0.1)
            ell(c, f, 0xFFFDF4, line: 0x7A1030, w: 3.5)
            for i in 0..<12 { let a = CGFloat(i) * .pi / 6; c.setFillColor(col(ink)); let cx = f.midX + cos(a) * f.width * 0.4, cy = f.midY + sin(a) * f.height * 0.4; c.fillEllipse(in: CGRect(x: cx - 2, y: cy - 2, width: 4, height: 4)) }
            line(c, [CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.midX, y: f.midY + f.height * 0.32)], ink, 5)
            line(c, [CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.midX + f.width * 0.22, y: f.midY - f.height * 0.1)], ink, 5)
            c.setFillColor(col(0xE8365D)); c.fillEllipse(in: CGRect(x: f.midX - 4, y: f.midY - 4, width: 8, height: 8))
            gloss(c, CGRect(x: r.minX + r.width * 0.14, y: r.midY + r.height * 0.22, width: r.width * 0.14, height: r.height * 0.1), 0.7)
        case .comb:
            let spine = CGMutablePath(); spine.addRoundedRect(in: Rc(0.0, 0.5, 1.0, 0.44), cornerWidth: 10, cornerHeight: 10)
            for i in 0..<14 { let x = 0.03 + CGFloat(i) * 0.067; spine.addRoundedRect(in: Rc(x, 0.04, 0.04, 0.55), cornerWidth: 3, cornerHeight: 3) }
            c.addPath(spine); c.setStrokeColor(col(ink)); c.setLineWidth(8); c.setLineJoin(.round); c.strokePath()
            c.addPath(spine); c.setFillColor(col(0xB06BFF)); c.fillPath()
            gradFill(c, spine, top: 0xD8A8FF, bottom: 0x8A46D8, rect: Rc(0, 0, 1, 1))
            gloss(c, Rc(0.08, 0.74, 0.3, 0.07), 0.7)
        case .paperPlane:
            let wing = poly([P(0.02, 0.62), P(0.98, 0.92), P(0.5, 0.1)]) // left sail
            fillStroke(c, wing, fill: col(0xFFFFFF), line: col(0x5A6A8A), width: 5)
            let low = poly([P(0.02, 0.62), P(0.98, 0.92), P(0.52, 0.34)])
            fillStroke(c, low, fill: col(0xD8E4F4), line: col(0x5A6A8A), width: 4)
            let keel = poly([P(0.52, 0.34), P(0.98, 0.92), P(0.4, 0.16)])
            fillStroke(c, keel, fill: col(0xB4C6E4), line: col(0x5A6A8A), width: 4)
            line(c, [P(0.02, 0.62), P(0.52, 0.34)], 0x5A6A8A, 3)
        case .rocket:
            let flame = CGMutablePath(); flame.move(to: P(0.3, 0.2)); flame.addQuadCurve(to: P(0.5, 0.0), control: P(0.34, 0.08)); flame.addQuadCurve(to: P(0.7, 0.2), control: P(0.66, 0.08)); flame.closeSubpath()
            fillStroke(c, flame, fill: col(0xFF9A1F), line: col(0xB04A00), width: 4)
            let inner = CGMutablePath(); inner.move(to: P(0.4, 0.2)); inner.addQuadCurve(to: P(0.5, 0.06), control: P(0.42, 0.12)); inner.addQuadCurve(to: P(0.6, 0.2), control: P(0.58, 0.12)); inner.closeSubpath()
            c.addPath(inner); c.setFillColor(col(0xFFE066)); c.fillPath()
            for sx in [-1, 1] as [CGFloat] { let fin = poly([P(0.5 + sx * 0.18, 0.55), P(0.5 + sx * 0.46, 0.2), P(0.5 + sx * 0.18, 0.22)]); fillStroke(c, fin, fill: col(0xE8365D), line: col(0x7A1030), width: 5) }
            let body = CGMutablePath(); body.move(to: P(0.5, 0.99)); body.addCurve(to: P(0.78, 0.5), control1: P(0.72, 0.9), control2: P(0.78, 0.7)); body.addLine(to: P(0.76, 0.2)); body.addLine(to: P(0.24, 0.2)); body.addLine(to: P(0.22, 0.5)); body.addCurve(to: P(0.5, 0.99), control1: P(0.22, 0.7), control2: P(0.28, 0.9)); body.closeSubpath()
            fillStroke(c, body, fill: col(0xF4F6FA), line: col(ink), width: 6)
            gradFill(c, body, top: 0xFFFFFF, bottom: 0xC4CCDA, rect: Rc(0, 0.2, 1, 0.8))
            c.saveGState(); c.addPath(body); c.clip(); c.setFillColor(col(0xE8365D)); c.fill(Rc(0, 0.76, 1, 0.3)); c.restoreGState()
            c.addPath(body); c.setStrokeColor(col(ink)); c.setLineWidth(3); c.strokePath()
            ell(c, Rc(0.36, 0.44, 0.28, 0.2), 0x7AD0FF, line: ink, w: 4); gloss(c, Rc(0.4, 0.55, 0.08, 0.06), 0.9)
        case .net:
            let ring = Rc(0.08, 0.5, 0.84, 0.46)
            let bag = CGMutablePath(); bag.move(to: CGPoint(x: ring.minX, y: ring.midY)); bag.addQuadCurve(to: CGPoint(x: ring.maxX, y: ring.midY), control: CGPoint(x: ring.midX, y: ring.midY - ring.height * 0.2))
            bag.addLine(to: CGPoint(x: ring.maxX - 6, y: ring.midY - 4)); bag.closeSubpath()
            line(c, [P(0.5, 0.52), P(0.5, 0.0)], ink, 12); line(c, [P(0.5, 0.52), P(0.5, 0.0)], 0xC88A4A, 6)
            let mesh = CGMutablePath(); mesh.addEllipse(in: ring)
            c.addPath(mesh); c.setFillColor(col(0xFFFFFF, 0.35)); c.fillPath()
            c.saveGState(); c.addPath(mesh); c.clip(); c.setStrokeColor(col(0x7A8AA8)); c.setLineWidth(2.2)
            for i in 0..<7 { let x = ring.minX + CGFloat(i) * ring.width / 6; c.move(to: CGPoint(x: x, y: ring.minY)); c.addLine(to: CGPoint(x: x, y: ring.maxY)) }
            for i in 0..<5 { let y = ring.minY + CGFloat(i) * ring.height / 4; c.move(to: CGPoint(x: ring.minX, y: y)); c.addLine(to: CGPoint(x: ring.maxX, y: y)) }
            c.strokePath(); c.restoreGState()
            c.addPath(mesh); c.setStrokeColor(col(ink)); c.setLineWidth(8); c.strokePath(); c.addPath(mesh); c.setStrokeColor(col(0xC8CEDA)); c.setLineWidth(3.5); c.strokePath()
        case .blanket:
            let p = CGMutablePath(); p.move(to: P(0.06, 0.12)); p.addQuadCurve(to: P(0.5, 0.18), control: P(0.26, 0.04)); p.addQuadCurve(to: P(0.94, 0.12), control: P(0.74, 0.3))
            p.addQuadCurve(to: P(0.92, 0.9), control: P(0.99, 0.5)); p.addQuadCurve(to: P(0.5, 0.84), control: P(0.72, 0.98)); p.addQuadCurve(to: P(0.08, 0.9), control: P(0.28, 0.72)); p.addQuadCurve(to: P(0.06, 0.12), control: P(0.0, 0.5)); p.closeSubpath()
            fillStroke(c, p, fill: col(0xFF9CC4), line: col(0x7A1F46), width: 6)
            c.saveGState(); c.addPath(p); c.clip()
            c.setFillColor(col(0xFFFFFF, 0.55)); for i in 0..<5 { c.fill(CGRect(x: W * (0.14 + CGFloat(i) * 0.19), y: 0, width: W * 0.07, height: H)) }
            c.setFillColor(col(0xE8508A, 0.5)); for i in 0..<3 { c.fill(CGRect(x: 0, y: H * (0.25 + CGFloat(i) * 0.25), width: W, height: H * 0.07)) }
            c.restoreGState(); c.addPath(p); c.setStrokeColor(col(0x7A1F46)); c.setLineWidth(3.5); c.strokePath()
        case .umbrella:
            let handle = CGMutablePath(); handle.move(to: P(0.5, 0.55)); handle.addLine(to: P(0.5, 0.18)); handle.addArc(center: P(0.4, 0.18), radius: W * 0.1, startAngle: 0, endAngle: -.pi, clockwise: true)
            cpath(c, handle, ink, 10); cpath(c, handle, 0xC88A4A, 5)
            let top = CGMutablePath(); top.move(to: P(0.02, 0.5))
            top.addCurve(to: P(0.5, 0.98), control1: P(0.02, 0.8), control2: P(0.25, 0.98)); top.addCurve(to: P(0.98, 0.5), control1: P(0.75, 0.98), control2: P(0.98, 0.8))
            for i in 0..<3 { let x1 = 0.98 - CGFloat(i + 1) * 0.32; top.addQuadCurve(to: P(x1, 0.5), control: P(x1 + 0.16, 0.4)) }
            top.closeSubpath()
            fillStroke(c, top, fill: col(0xFF6A8A), line: col(0x7A1030), width: 6)
            c.saveGState(); c.addPath(top); c.clip(); c.setFillColor(col(0xFFFFFF, 0.9))
            for x in [0.3, 0.7] as [CGFloat] { let w = poly([P(0.5, 1.0), P(x - 0.1 + 0.0, 0.4), P(x + 0.1, 0.4)]); c.addPath(w); c.fillPath() }; c.restoreGState()
            c.addPath(top); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(3.5); c.strokePath()
            gloss(c, Rc(0.22, 0.7, 0.14, 0.1), 0.75)
            c.setFillColor(col(0xFFD43B)); c.fillEllipse(in: Rc(0.47, 0.95, 0.06, 0.05))
        case .throne:
            let back = CGMutablePath(); back.move(to: P(0.14, 0.4)); back.addLine(to: P(0.14, 0.82)); back.addLine(to: P(0.26, 0.95)); back.addLine(to: P(0.38, 0.82)); back.addLine(to: P(0.5, 0.98)); back.addLine(to: P(0.62, 0.82)); back.addLine(to: P(0.74, 0.95)); back.addLine(to: P(0.86, 0.82)); back.addLine(to: P(0.86, 0.4)); back.closeSubpath()
            fillStroke(c, back, fill: col(0xFFC21A), line: col(0x7A4A00), width: 6)
            gradFill(c, back, top: 0xFFE878, bottom: 0xE8A010, rect: Rc(0, 0.4, 1, 0.6))
            rr(c, Rc(0.24, 0.42, 0.52, 0.42), 14, 0xE8365D, line: 0x7A1030, w: 5)
            for (x, y) in [(0.26, 0.9), (0.5, 0.94), (0.74, 0.9)] as [(CGFloat, CGFloat)] { ell(c, Rc(x - 0.04, y - 0.03, 0.08, 0.06), 0x58B8F0, line: 0x1D5C98, w: 3) }
            rr(c, Rc(0.04, 0.28, 0.2, 0.28), 8, 0xFFC21A, line: 0x7A4A00, w: 5); rr(c, Rc(0.76, 0.28, 0.2, 0.28), 8, 0xFFC21A, line: 0x7A4A00, w: 5)
            rr(c, Rc(0.1, 0.22, 0.8, 0.22), 8, 0xE8365D, line: 0x7A1030, w: 5)
            rr(c, Rc(0.12, 0.02, 0.2, 0.24), 6, 0xE8A010, line: 0x7A4A00, w: 5); rr(c, Rc(0.68, 0.02, 0.2, 0.24), 6, 0xE8A010, line: 0x7A4A00, w: 5)
            gloss(c, Rc(0.28, 0.32, 0.18, 0.05), 0.6)
        case .ruleBook:
            let b = Rc(0.08, 0.04, 0.84, 0.92)
            rr(c, b, 9, 0x2F6AC0, line: ink, w: 6)
            rr(c, Rc(0.08, 0.04, 0.12, 0.92), 6, 0x1E4A98, line: ink, w: 4)
            rr(c, Rc(0.28, 0.5, 0.56, 0.36), 6, 0xFFF2D0, line: 0x7A5A30, w: 3.5)
            let t = text(c, "RULES", in: Rc(0.3, 0.55, 0.52, 0.26), fill: 0xE8365D, outline: nil, serifRounded: true); _ = t
            for y in [0.42, 0.32, 0.22] as [CGFloat] { line(c, [P(0.3, y), P(y == 0.22 ? 0.6 : 0.8, y)], 0xBFD8FF, 4) }
            let rib = poly([P(0.7, 0.04), P(0.82, 0.04), P(0.82, -0.0), P(0.76, 0.1), P(0.7, 0.0)], closed: true); _ = rib
            gloss(c, Rc(0.24, 0.9, 0.3, 0.04), 0.4)
        case .shoppingBag:
            let h = CGMutablePath(); h.addArc(center: P(0.5, 0.74), radius: W * 0.22, startAngle: 0.0, endAngle: .pi, clockwise: false)
            cpath(c, h, ink, 10); cpath(c, h, 0xFFF2D0, 4.5)
            let b = poly([P(0.1, 0.78), P(0.9, 0.78), P(0.96, 0.04), P(0.04, 0.04)])
            fillStroke(c, b, fill: col(0xFF7AA8), line: col(0x7A1F46), width: 6)
            gradFill(c, b, top: 0xFFA8C8, bottom: 0xE85A8A, rect: Rc(0, 0, 1, 0.8))
            let hp = heartPath(Rc(0.3, 0.22, 0.4, 0.4))
            fillStroke(c, hp, fill: col(0xFFFFFF), line: col(0x7A1F46), width: 3.5)
            c.setFillColor(col(0xFFFFFF)); for x in [0.28, 0.72] as [CGFloat] { c.fillEllipse(in: Rc(x - 0.025, 0.68, 0.05, 0.05)) }
        case .ball:
            let r = full(W, H).insetBy(dx: 4, dy: 4)
            let cl = CGPath(ellipseIn: r, transform: nil)
            ell(c, r, 0xFFFFFF, line: ink, w: 6)
            c.saveGState(); c.addPath(cl); c.clip()
            let cols: [UInt32] = [0xFF4A5A, 0xFFD43B, 0x3CB0EA, 0x6BD85A, 0xFF8A1F, 0xB06BFF]
            for i in 0..<6 { let a0 = CGFloat(i) * .pi / 3, p = CGMutablePath(); p.move(to: CGPoint(x: r.midX, y: r.midY)); p.addArc(center: CGPoint(x: r.midX, y: r.midY), radius: r.width, startAngle: a0, endAngle: a0 + .pi / 3, clockwise: false); p.closeSubpath(); c.addPath(p); c.setFillColor(col(i % 2 == 0 ? cols[i] : 0xFFFFFF)); c.fillPath() }
            c.setFillColor(col(0xFFFFFF)); c.fillEllipse(in: CGRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16))
            c.restoreGState()
            c.addPath(cl); c.setStrokeColor(col(ink)); c.setLineWidth(4); c.strokePath()
            gloss(c, CGRect(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.6, width: r.width * 0.2, height: r.height * 0.16), 0.85)
        case .stopwatch:
            rr(c, Rc(0.4, 0.88, 0.2, 0.1), 3, 0xC8CEDA, w: 4); rr(c, Rc(0.44, 0.78, 0.12, 0.12), 3, 0xA8AEBC, w: 4)
            line(c, [P(0.8, 0.82), P(0.9, 0.9)], ink, 9); line(c, [P(0.8, 0.82), P(0.9, 0.9)], 0xC8CEDA, 4)
            let r = CGRect(x: W * 0.05, y: 3, width: W * 0.9, height: H * 0.82)
            ell(c, r, 0xC8CEDA, line: ink, w: 6); gradFill(c, CGPath(ellipseIn: r, transform: nil), top: 0xF0F2F6, bottom: 0x9AA2B4, rect: r)
            let f = r.insetBy(dx: W * 0.08, dy: W * 0.08)
            ell(c, f, 0xFFFDF4, line: 0x4A5060, w: 3.5)
            let m = CGMutablePath(); m.move(to: CGPoint(x: f.midX, y: f.midY)); m.addArc(center: CGPoint(x: f.midX, y: f.midY), radius: f.width * 0.42, startAngle: .pi / 2, endAngle: -.pi / 6, clockwise: true); m.closeSubpath()
            c.addPath(m); c.setFillColor(col(0xFF7090, 0.7)); c.fillPath()
            for i in 0..<12 { let a = CGFloat(i) * .pi / 6; c.setFillColor(col(ink)); c.fillEllipse(in: CGRect(x: f.midX + cos(a) * f.width * 0.42 - 2, y: f.midY + sin(a) * f.height * 0.42 - 2, width: 4, height: 4)) }
            line(c, [CGPoint(x: f.midX, y: f.midY), CGPoint(x: f.midX, y: f.midY + f.height * 0.38)], 0xE8365D, 4.5)
            c.setFillColor(col(ink)); c.fillEllipse(in: CGRect(x: f.midX - 4.5, y: f.midY - 4.5, width: 9, height: 9))
        case .guitar:
            let neck = CGMutablePath(); neck.addRoundedRect(in: Rc(0.4, 0.46, 0.2, 0.46), cornerWidth: 3, cornerHeight: 3)
            fillStroke(c, neck, fill: col(0x6A3A18), line: col(ink), width: 5)
            rr(c, Rc(0.34, 0.86, 0.32, 0.13), 5, 0x8A5A2A, w: 4)
            for (i, x) in [0.44, 0.5, 0.56].enumerated() { _ = i; line(c, [P(x, 0.5), P(x, 0.9)], 0xE8E8F0, 1.5) }
            let body = CGMutablePath(); body.addEllipse(in: Rc(0.14, 0.02, 0.72, 0.34)); body.addEllipse(in: Rc(0.22, 0.28, 0.56, 0.3))
            c.addPath(body); c.setStrokeColor(col(ink)); c.setLineWidth(7); c.setLineJoin(.round); c.strokePath()
            c.addPath(body); c.setFillColor(col(0xFF9A3C)); c.fillPath()
            gradFill(c, body, top: 0xFFC470, bottom: 0xE8701C, rect: Rc(0, 0, 1, 0.6))
            ell(c, Rc(0.36, 0.2, 0.28, 0.17), 0x2A1A10, line: 0x1A1008, w: 3)
            rr(c, Rc(0.32, 0.1, 0.36, 0.05), 2, 0x6A3A18, w: 3)
            line(c, [P(0.5, 0.15), P(0.5, 0.5)], 0xE8E8F0, 1.8)
            gloss(c, Rc(0.2, 0.3, 0.1, 0.07), 0.6)
        case .bee:
            for sx in [-1, 1] as [CGFloat] { let w = Rc(sx < 0 ? 0.2 : 0.46, 0.55, 0.34, 0.42); ell(c, w, 0xDDF2FF, line: 0x5A8AB8, w: 4, alpha: 0.9) }
            let sting = poly([P(0.08, 0.38), P(0.0, 0.3), P(0.1, 0.5)]); fillStroke(c, sting, fill: col(0x3A2A45), line: col(ink), width: 3)
            let body = Rc(0.08, 0.14, 0.82, 0.58)
            let bp = CGPath(ellipseIn: body, transform: nil)
            fillStroke(c, bp, fill: col(0xFFD43B), line: col(ink), width: 6)
            gradFill(c, bp, top: 0xFFE878, bottom: 0xF2B820, rect: body)
            c.saveGState(); c.addPath(bp); c.clip(); c.setFillColor(col(0x3A2A45)); c.fill(Rc(0.28, 0.0, 0.12, 1)); c.fill(Rc(0.5, 0.0, 0.12, 1)); c.restoreGState()
            c.addPath(bp); c.setStrokeColor(col(ink)); c.setLineWidth(3.5); c.strokePath()
            for x in [0.7, 0.82] as [CGFloat] { ell(c, Rc(x - 0.07, 0.38, 0.14, 0.2), 0xFFFFFF, line: ink, w: 3); c.setFillColor(col(ink)); c.fillEllipse(in: Rc(x - 0.025 + 0.015, 0.43, 0.05, 0.09)) }
            line(c, [P(0.8, 0.7), P(0.84, 0.86)], ink, 3.5); line(c, [P(0.7, 0.72), P(0.68, 0.88)], ink, 3.5)
        case .butterfly:
            for (sy, big) in [(1, true), (-1, false)] as [(CGFloat, Bool)] {
                for sx in [-1, 1] as [CGFloat] {
                    let w = CGMutablePath(); let rw: CGFloat = big ? 0.46 : 0.34, rh: CGFloat = big ? 0.42 : 0.34
                    let cy: CGFloat = 0.5 + sy * (big ? 0.2 : -0.0) - (big ? 0 : 0.2) * 0 , cx = 0.5 + sx * 0.24
                    let rect = CGRect(x: (cx - rw / 2 + (big ? sx * 0.04 : 0)) * W, y: (big ? 0.5 : 0.08) * H, width: rw * W, height: (big ? rh + 0.08 : rh + 0.1) * H)
                    _ = cy; w.addEllipse(in: rect)
                    fillStroke(c, w, fill: col(big ? 0xFF8A3C : 0xFFB84A), line: col(0x7A3A10), width: 5)
                    gradFill(c, w, top: big ? 0xFFB070 : 0xFFD890, bottom: big ? 0xFF6A2A : 0xF09A2A, rect: rect)
                    c.setFillColor(col(0xFFFFFF, 0.9)); c.fillEllipse(in: CGRect(x: rect.midX - rect.width * 0.14, y: rect.midY - rect.height * 0.12, width: rect.width * 0.28, height: rect.height * 0.24))
                }
            }
            rr(c, Rc(0.45, 0.2, 0.1, 0.6), 5, 0x3A2A45, line: ink, w: 3)
            line(c, [P(0.48, 0.8), P(0.38, 0.97)], ink, 3.5); line(c, [P(0.52, 0.8), P(0.62, 0.97)], ink, 3.5)
        case .rock:
            let p = CGMutablePath(); p.move(to: P(0.02, 0.1)); p.addLine(to: P(0.0, 0.4)); p.addCurve(to: P(0.32, 0.88), control1: P(0.0, 0.6), control2: P(0.1, 0.84)); p.addCurve(to: P(0.74, 0.92), control1: P(0.46, 0.96), control2: P(0.6, 0.98)); p.addCurve(to: P(1.0, 0.45), control1: P(0.92, 0.88), control2: P(1.0, 0.7)); p.addLine(to: P(0.96, 0.1)); p.closeSubpath()
            fillStroke(c, p, fill: col(0x9AA0AC), line: col(0x2A2E38), width: 7)
            gradFill(c, p, top: 0xC8CEDA, bottom: 0x6A7080, rect: Rc(0, 0, 1, 1))
            line(c, [P(0.3, 0.7), P(0.4, 0.5), P(0.34, 0.36)], 0x4A5060, 3.5); line(c, [P(0.7, 0.6), P(0.62, 0.42)], 0x4A5060, 3.5)
            gloss(c, Rc(0.12, 0.62, 0.2, 0.12), 0.45)
        case .scoreCard:
            let b = Rc(0.06, 0.04, 0.88, 0.92)
            rr(c, b, 10, 0xFFFFFF, line: 0x7A1030, w: 7)
            rr(c, Rc(0.14, 0.1, 0.72, 0.8), 7, 0xFFF8E0, line: 0xE8365D, w: 3.5)
            let t = text(c, "10", in: Rc(0.2, 0.2, 0.6, 0.6), fill: 0xE8365D, outline: 0x7A1030, stroke: 7); _ = t
            for (x, y) in [(0.2, 0.16), (0.8, 0.84)] as [(CGFloat, CGFloat)] { let st = starPath(P(x, y), W * 0.06, W * 0.027, points: 5); fillStroke(c, st, fill: col(0xFFD43B), line: col(0xB06A10), width: 2.5) }
        case .bug:
            for sx in [-1, 1] as [CGFloat] { for y in [0.3, 0.5, 0.7] as [CGFloat] { line(c, [P(0.5 + sx * 0.28, y), P(0.5 + sx * 0.46, y + (y > 0.5 ? 0.1 : y < 0.5 ? -0.1 : 0.0))], ink, 5) } }
            for sx in [-1, 1] as [CGFloat] { line(c, [P(0.5 + sx * 0.08, 0.84), P(0.5 + sx * 0.18, 0.98)], ink, 4) }
            let body = Rc(0.14, 0.04, 0.72, 0.78)
            let bp = CGPath(ellipseIn: body, transform: nil)
            fillStroke(c, bp, fill: col(0xE8365D), line: col(ink), width: 6)
            gradFill(c, bp, top: 0xFF7090, bottom: 0xC8204A, rect: body)
            line(c, [P(0.5, 0.06), P(0.5, 0.78)], 0x3A2A45, 3.5)
            c.setFillColor(col(0x3A2A45)); for (x, y, r) in [(0.3, 0.55, 0.06), (0.7, 0.55, 0.06), (0.3, 0.3, 0.05), (0.7, 0.3, 0.05)] as [(CGFloat, CGFloat, CGFloat)] { c.fillEllipse(in: CGRect(x: x * W - r * W, y: y * H - r * W, width: r * 2 * W, height: r * 2 * W)) }
            let hd = Rc(0.3, 0.7, 0.4, 0.28)
            ell(c, hd, 0x3A2A45, line: ink, w: 5)
            for x in [0.42, 0.58] as [CGFloat] { c.setFillColor(col(0xFFFFFF)); c.fillEllipse(in: Rc(x - 0.04, 0.8, 0.08, 0.1)) }
            gloss(c, Rc(0.2, 0.55, 0.12, 0.1), 0.6)
        case .bigScarf:
            let band = CGMutablePath(); band.move(to: P(0.04, 0.62)); band.addCurve(to: P(0.5, 0.5), control1: P(0.2, 0.9), control2: P(0.34, 0.3)); band.addCurve(to: P(0.96, 0.58), control1: P(0.68, 0.7), control2: P(0.8, 0.92))
            band.addLine(to: P(0.96, 0.08)); band.addCurve(to: P(0.5, 0.0), control1: P(0.8, 0.3), control2: P(0.68, 0.0)); band.addCurve(to: P(0.04, 0.12), control1: P(0.34, 0.0), control2: P(0.2, 0.3)); band.closeSubpath()
            c.saveGState()
            c.addPath(band); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(8); c.setLineJoin(.round); c.strokePath()
            c.addPath(band); c.setFillColor(col(0xE8365D)); c.fillPath()
            c.addPath(band); c.clip()
            c.setFillColor(col(0xFFFFFF)); for i in 0..<9 { c.fill(CGRect(x: W * (0.04 + CGFloat(i) * 0.11), y: 0, width: W * 0.05, height: H)) }
            c.restoreGState()
            c.addPath(band); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(3.5); c.strokePath()
        default:
            drawProp(k, c, s)
        }
    }

    // MARK: WP5 props (flat-cute: thin dark outline of the same hue family, one soft highlight)

    /// Fill several shapes as ONE silhouette: outline pass first, then fill pass (no inner outline lines).
    private static func merged(_ c: CGContext, _ paths: [CGPath], fill: UInt32, line: UInt32, w: CGFloat) {
        c.setStrokeColor(col(line)); c.setLineWidth(w); c.setLineJoin(.round)
        for p in paths { c.addPath(p); c.strokePath() }
        c.setFillColor(col(fill)); for p in paths { c.addPath(p); c.fillPath() }
    }
    private static func clipTo(_ c: CGContext, _ paths: [CGPath], _ body: () -> Void) {
        c.saveGState(); let m = CGMutablePath(); for p in paths { m.addPath(p) }; c.addPath(m); c.clip(); body(); c.restoreGState()
    }
    private static func ellP(_ r: CGRect) -> CGPath { CGPath(ellipseIn: r, transform: nil) }

    private static func drawProp(_ k: SpriteKind, _ c: CGContext, _ s: CGSize) {
        let W = s.width, H = s.height
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * W, y: y * H) }
        func Rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * W, y: y * H, width: w * W, height: h * H) }
        switch k {
        case .scarfLong:
            let tw = H * 0.3
            let lx = W * 0.075, rx = W * 0.9, lb = H * 0.4, rb = H * 0.1
            let band = CGMutablePath()
            band.move(to: CGPoint(x: lx, y: lb)); band.addLine(to: CGPoint(x: lx, y: H * 0.66))
            band.addCurve(to: P(0.3, 0.6), control1: P(0.075, 0.9), control2: P(0.2, 0.86))
            band.addCurve(to: P(0.56, 0.56), control1: P(0.4, 0.46), control2: P(0.46, 0.72))
            band.addCurve(to: P(0.8, 0.8), control1: P(0.66, 0.46), control2: P(0.7, 0.86))
            let tail = CGMutablePath()
            tail.move(to: P(0.8, 0.8)); tail.addCurve(to: CGPoint(x: rx, y: H * 0.42), control1: P(0.93, 0.74), control2: P(0.84, 0.56))
            tail.addLine(to: CGPoint(x: rx, y: rb))
            for (x, yb) in [(lx, lb), (rx, rb)] {
                for i in 0..<5 {
                    let fx = x - tw / 2 + tw * (CGFloat(i) + 0.5) / 5
                    let strand = [CGPoint(x: fx, y: yb + 2), CGPoint(x: fx + (i % 2 == 0 ? -1 : 1), y: yb - H * 0.15)]
                    line(c, strand, 0x7A1030, 4.0); line(c, strand, i % 2 == 0 ? 0xE8365D : 0xFFF2D8, 2.0)
                }
            }
            func strip(_ path: CGPath, _ w: CGFloat) {
                c.saveGState(); c.setLineCap(.butt); c.setLineJoin(.round)
                c.addPath(path); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(w + 6); c.strokePath()
                c.addPath(path); c.setStrokeColor(col(0xE8365D)); c.setLineWidth(w); c.strokePath()
                c.addPath(path); c.setLineWidth(w); c.replacePathWithStrokedPath(); c.clip()
                c.drawLinearGradient(gradient(0xFF7A98, 0xC82650), start: P(0.5, 1), end: P(0.5, 0), options: [])
                c.addPath(path); c.setLineWidth(w); c.setStrokeColor(col(0x8A1636, 0.3)); c.setLineDash(phase: 0, lengths: [1.3, 2.5]); c.strokePath()
                c.setLineDash(phase: 0, lengths: [])
                // uneven fold shade: dark strip hugging the lower edge
                c.translateBy(x: 0, y: -w * 0.36); c.addPath(path); c.setStrokeColor(col(0x7A1030, 0.26)); c.setLineWidth(w * 0.5); c.strokePath()
                c.restoreGState()
            }
            strip(band, tw); strip(tail, tw)
            c.saveGState(); c.setFillColor(col(0xFFF2D8))
            for (x, yb) in [(lx, lb), (rx, rb)] {
                c.fill(CGRect(x: x - tw / 2, y: yb + H * 0.1, width: tw, height: H * 0.065))
                c.fill(CGRect(x: x - tw / 2, y: yb + H * 0.2, width: tw, height: H * 0.03))
            }
            c.restoreGState()
            // soft knot / overlap at the right neck point
            let kn = CGPath(roundedRect: CGRect(x: W * 0.745, y: H * 0.5, width: W * 0.1, height: H * 0.5), cornerWidth: W * 0.04, cornerHeight: W * 0.04, transform: nil)
            c.saveGState(); c.translateBy(x: W * 0.795, y: H * 0.75); c.rotate(by: -0.35); c.translateBy(x: -W * 0.795, y: -H * 0.75)
            c.addPath(kn); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(6.4); c.setLineJoin(.round); c.strokePath()
            c.addPath(kn); c.setFillColor(col(0xE8365D)); c.fillPath()
            gradFill(c, kn, top: 0xFF7A98, bottom: 0xC82650, rect: kn.boundingBox)
            clipTo(c, [kn]) { c.setStrokeColor(col(0x8A1636, 0.35)); c.setLineWidth(1.4); for i in 1..<5 { let y = H * (0.5 + 0.1 * CGFloat(i)); c.move(to: CGPoint(x: 0, y: y)); c.addLine(to: CGPoint(x: W, y: y)) }; c.strokePath() }
            c.addPath(kn); c.setStrokeColor(col(0x7A1030)); c.setLineWidth(3.2); c.strokePath()
            c.restoreGState()

        case .blanketDrape:
            let edge: UInt32 = 0xB8457A
            func top(_ dy: CGFloat, _ p: CGMutablePath, move: Bool) {
                if move { p.move(to: P(0.02, 0.9 - dy)) } else { p.addLine(to: P(0.98, 0.9 - dy)) }
                if move {
                    p.addCurve(to: P(0.5, 0.82 - dy), control1: P(0.2, 0.99 - dy), control2: P(0.36, 0.82 - dy))
                    p.addCurve(to: P(0.98, 0.9 - dy), control1: P(0.64, 0.82 - dy), control2: P(0.8, 0.99 - dy))
                } else {
                    p.addCurve(to: P(0.5, 0.82 - dy), control1: P(0.8, 0.99 - dy), control2: P(0.64, 0.82 - dy))
                    p.addCurve(to: P(0.02, 0.9 - dy), control1: P(0.36, 0.82 - dy), control2: P(0.2, 0.99 - dy))
                }
            }
            // scalloped, uneven hem (right to left)
            let scallops: [(CGFloat, CGFloat, CGFloat)] = [(0.8, 0.2, 0.08), (0.62, 0.15, 0.04), (0.42, 0.2, 0.09), (0.2, 0.14, 0.03), (0.02, 0.18, 0.08)]
            func addScallops(_ q: CGMutablePath) {
                var px: CGFloat = 0.98
                for (x, y, cy) in scallops { q.addQuadCurve(to: P(x, y), control: P((px + x) / 2, cy)); px = x }
            }
            let hem = CGMutablePath(); hem.move(to: P(0.98, 0.17)); addScallops(hem)
            let p = CGMutablePath()
            top(0, p, move: true)
            p.addLine(to: P(0.98, 0.17))
            addScallops(p)
            p.closeSubpath()
            c.addPath(p); c.setFillColor(col(0xFF9CC4)); c.fillPath()
            clipTo(c, [p]) {
                gradFill(c, p, top: 0xFFB8D4, bottom: 0xF284B0, rect: Rc(0, 0, 1, 1))
                // plaid that bends with the folds
                func warp(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
                    let f = sin(u * 2 * .pi * 3 + 0.6)
                    return P(u + 0.012 * f * sin(v * .pi), v + 0.03 * f * (1 - v * 0.4))
                }
                c.setLineCap(.butt)
                for i in 0..<14 {
                    let u = 0.02 + CGFloat(i) * 0.075
                    let pts = (0...16).map { warp(u, CGFloat($0) / 16) }
                    line(c, pts, 0xFFFFFF, W * 0.03, alpha: 0.5)
                }
                for i in 0..<4 {
                    let v = 0.14 + CGFloat(i) * 0.2
                    let pts = (0...40).map { warp(CGFloat($0) / 40, v) }
                    line(c, pts, 0xE8508A, H * 0.07, alpha: 0.4)
                }
                // three soft vertical drape folds: shade + light edge
                for (xc, w) in [(0.2, 0.05), (0.5, 0.06), (0.8, 0.05)] as [(CGFloat, CGFloat)] {
                    let f = CGMutablePath(); f.move(to: P(xc, 0.85)); f.addQuadCurve(to: P(xc - 0.01, 0.1), control: P(xc + 0.012, 0.5))
                    cpath(c, f, 0xB8457A, W * w, alpha: 0.26)
                    let g = CGMutablePath(); g.move(to: P(xc + w * 0.9, 0.85)); g.addQuadCurve(to: P(xc + w * 0.9 - 0.01, 0.1), control: P(xc + w * 0.9 + 0.012, 0.5))
                    cpath(c, g, 0xFFFFFF, W * 0.01, alpha: 0.45)
                }
                c.setFillColor(col(0xB8457A, 0.14)); c.fill(CGRect(x: 0, y: 0, width: W, height: H * 0.2))
                // stitched edge above the hem scallops
                c.saveGState(); c.translateBy(x: 0, y: H * 0.075)
                c.addPath(hem); c.setStrokeColor(col(0xFFF2D8, 0.9)); c.setLineWidth(1.6); c.setLineDash(phase: 0, lengths: [3.2, 2.6]); c.strokePath()
                c.restoreGState()
                // cream folded-over hem band along the top
                let band = CGMutablePath(); top(0, band, move: true); top(0.17, band, move: false); band.closeSubpath()
                c.addPath(band); c.setFillColor(col(0xFFF2D8)); c.fillPath()
                gradFill(c, band, top: 0xFFFBEC, bottom: 0xF3DCC2, rect: Rc(0, 0.6, 1, 0.4))
                // soft contact shade under the band and fold shadows crossing it
                let under = CGMutablePath(); top(0.17, under, move: true)
                cpath(c, under, 0xA83A6C, 2.2, alpha: 0.55)
                for xc in [0.2, 0.5, 0.8] as [CGFloat] { cpath(c, { let q = CGMutablePath(); q.move(to: P(xc, 0.98)); q.addLine(to: P(xc, 0.68)); return q }(), 0xC8A488, W * 0.04, alpha: 0.18) }
                let sh = CGMutablePath(); sh.move(to: P(0.08, 0.84)); sh.addCurve(to: P(0.46, 0.8), control1: P(0.2, 0.92), control2: P(0.34, 0.78))
                cpath(c, sh, 0xFFFFFF, 2.0, alpha: 0.7)
            }
            c.addPath(p); c.setStrokeColor(col(edge)); c.setLineWidth(2.6); c.setLineJoin(.round); c.strokePath()

        case .tearDrop:
            let r = Rc(0.14, 0.04, 0.72, 0.92)
            let d = drop(r)
            fillStroke(c, d, fill: col(0x62B8F4), line: col(0x1E5FA0), width: 5)
            gradFill(c, d, top: 0xA6E0FF, bottom: 0x3C8EE0, rect: r)
            c.addPath(d); c.setStrokeColor(col(0x1E5FA0)); c.setLineWidth(3.2); c.strokePath()
            let hl = CGMutablePath(); hl.addEllipse(in: Rc(0.28, 0.3, 0.14, 0.26))
            c.saveGState(); c.translateBy(x: 0, y: 0); c.setFillColor(col(0xFFFFFF, 0.85)); c.addPath(hl); c.fillPath(); c.restoreGState()
            gloss(c, Rc(0.3, 0.2, 0.08, 0.07), 0.8)

        case .bumpLump:
            let e = ellP(Rc(0.03, 0.2, 0.78, 0.62))
            let cutY = H * 0.28, chord = 0.3 * W, midX = 0.42 * W
            c.saveGState(); c.clip(to: CGRect(x: 0, y: cutY, width: W, height: H))
            c.addPath(e); c.setStrokeColor(col(0xA8482A)); c.setLineWidth(8); c.strokePath()
            c.addPath(e); c.setFillColor(col(0xFFB4A0)); c.fillPath()
            clipTo(c, [e]) {
                c.drawRadialGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [col(0xFFD6C4), col(0xF2907C)] as CFArray, locations: [0, 1])!,
                                     startCenter: P(0.3, 0.68), startRadius: 0, endCenter: P(0.4, 0.5), endRadius: W * 0.46, options: [.drawsAfterEndLocation])
            }
            c.addPath(e); c.setStrokeColor(col(0xA8482A)); c.setLineWidth(3.6); c.strokePath()
            c.restoreGState()
            let lip = ellP(CGRect(x: midX - chord, y: cutY - H * 0.07, width: chord * 2, height: H * 0.14))
            c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: W, height: cutY))
            c.addPath(lip); c.setStrokeColor(col(0xA8482A)); c.setLineWidth(8); c.strokePath()
            c.addPath(lip); c.setFillColor(col(0xF2907C)); c.fillPath()
            c.addPath(lip); c.setStrokeColor(col(0xA8482A)); c.setLineWidth(3.6); c.strokePath()
            c.restoreGState()
            let hl = CGMutablePath(); hl.addArc(center: P(0.4, 0.5), radius: W * 0.23, startAngle: 2.1, endAngle: 2.85, clockwise: false)
            cpath(c, hl, 0xFFFFFF, 3.4, alpha: 0.9)
            line(c, [P(0.86, 0.74), P(0.95, 0.86)], 0xA8482A, 5.4); line(c, [P(0.86, 0.74), P(0.95, 0.86)], 0xFFC84A, 3)
            line(c, [P(0.9, 0.52), P(0.99, 0.57)], 0xA8482A, 5.4); line(c, [P(0.9, 0.52), P(0.99, 0.57)], 0xFFC84A, 3)

        case .hitStar:
            let ctr = P(0.5, 0.5)
            func burst(_ R: CGFloat, _ k: CGFloat) -> CGPath {
                let p = CGMutablePath(); let n = 8
                for i in 0..<(n * 2) {
                    let a = .pi / 2 + CGFloat(i) * .pi / CGFloat(n)
                    let rad = i % 2 == 0 ? R * (i % 4 == 0 ? 1.0 : 0.86) : R * k
                    let pt = CGPoint(x: ctr.x + cos(a) * rad, y: ctr.y + sin(a) * rad)
                    i == 0 ? p.move(to: pt) : p.addLine(to: pt)
                }
                p.closeSubpath(); return p
            }
            let outer = burst(W * 0.48, 0.5), inner = burst(W * 0.4, 0.46)
            c.addPath(outer); c.setFillColor(col(0xFF9A1F)); c.setStrokeColor(col(0xFF9A1F)); c.setLineWidth(3); c.setLineJoin(.round); c.drawPath(using: .fillStroke)
            c.addPath(inner); c.setFillColor(col(0xFFFFFF)); c.setStrokeColor(col(0xFFFFFF)); c.setLineWidth(2); c.drawPath(using: .fillStroke)
            clipTo(c, [inner]) { softCircle(c, ctr, W * 0.34, 0xFFE27A, 0.7) }

        case .dustPuff:
            let lobes = [ellP(CGRect(x: 0.27 * W - 0.3 * H, y: 0.36 * H - 0.3 * H, width: 0.6 * H, height: 0.6 * H)),
                         ellP(CGRect(x: 0.5 * W - 0.38 * H, y: 0.56 * H - 0.38 * H, width: 0.76 * H, height: 0.76 * H)),
                         ellP(CGRect(x: 0.74 * W - 0.28 * H, y: 0.34 * H - 0.28 * H, width: 0.56 * H, height: 0.56 * H)),
                         CGPath(roundedRect: Rc(0.2, 0.07, 0.62, 0.36), cornerWidth: 0.18 * H, cornerHeight: 0.18 * H, transform: nil)]
            merged(c, lobes, fill: 0xF6F1EA, line: 0xA89C96, w: 6)
            clipTo(c, lobes) {
                c.setFillColor(col(0xD6CAC2, 0.75)); c.fill(CGRect(x: 0, y: 0, width: W, height: H * 0.22))
                softCircle(c, P(0.4, 0.66), W * 0.28, 0xFFFFFF, 0.9)
                c.setStrokeColor(col(0xB8AAA2, 0.6)); c.setLineWidth(2.2); c.setLineCap(.round)
                let a = CGMutablePath(); a.addArc(center: P(0.27, 0.36), radius: 0.22 * H, startAngle: 3.6, endAngle: 4.5, clockwise: false)
                let b = CGMutablePath(); b.addArc(center: P(0.74, 0.34), radius: 0.2 * H, startAngle: 4.9, endAngle: 5.8, clockwise: false)
                c.addPath(a); c.strokePath(); c.addPath(b); c.strokePath()
            }
        case .speedLines:
            for (x0, x1, y, th) in [(0.06, 0.96, 0.82, 0.09), (0.22, 1.0, 0.5, 0.105), (0.0, 0.8, 0.18, 0.085)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let p = CGMutablePath()
                p.move(to: P(x0, y - 0.01))
                p.addQuadCurve(to: P(x1 - 0.02, y + th), control: P((x0 + x1) / 2, y - 0.02 + th * 0.2))
                p.addQuadCurve(to: P(x1 - 0.02, y - th), control: P(x1 + 0.03, y))
                p.addQuadCurve(to: P(x0, y - 0.01), control: P((x0 + x1) / 2, y - 0.02 - th * 0.6))
                p.closeSubpath()
                fillStroke(c, p, fill: col(0xFFFFFF), line: col(0x6F82B0), width: 3.2)
                c.addPath(p); c.setFillColor(col(0xFFFFFF)); c.fillPath()
                clipTo(c, [p]) { c.setFillColor(col(0xBFD0F0, 0.7)); c.fill(CGRect(x: 0, y: (y - th - 0.02) * H, width: W, height: th * 0.9 * H)) }
            }

        case .gloveL, .gloveR:
            c.saveGState()
            if k == .gloveR { c.translateBy(x: W, y: 0); c.scaleBy(x: -1, y: 1) }
            let dark: UInt32 = 0x6A0A14
            let thumb = ellP(CGRect(x: 0.62 * W, y: 0.32 * H, width: 0.32 * W, height: 0.36 * H))
            let fist = CGPath(roundedRect: Rc(0.12, 0.3, 0.64, 0.68), cornerWidth: 0.3 * W, cornerHeight: 0.3 * H, transform: nil)
            let cuff = CGPath(roundedRect: Rc(0.2, 0.03, 0.56, 0.3), cornerWidth: 5, cornerHeight: 5, transform: nil)
            fillStroke(c, cuff, fill: col(0xFFF2D8), line: col(0x8A6A4A), width: 5)
            clipTo(c, [cuff]) {
                c.setFillColor(col(0xE8365D)); c.fill(Rc(0, 0.12, 1, 0.07))
                c.setFillColor(col(0xD8C4A4, 0.7)); c.fill(Rc(0, 0, 1, 0.07))
            }
            c.addPath(cuff); c.setStrokeColor(col(0x8A6A4A)); c.setLineWidth(3.2); c.strokePath()
            merged(c, [thumb, fist], fill: 0xE8283A, line: dark, w: 6)
            clipTo(c, [thumb, fist]) {
                gradFill(c, fist, top: 0xFF6A6A, bottom: 0xC01A2C, rect: Rc(0, 0.3, 1, 0.66))
                c.setFillColor(col(0xA01424, 0.5)); c.fill(Rc(0, 0.3, 1, 0.1))
            }
            let seam = CGMutablePath(); seam.move(to: P(0.7, 0.66)); seam.addCurve(to: P(0.74, 0.34), control1: P(0.6, 0.6), control2: P(0.62, 0.42))
            cpath(c, seam, 0x8A0E1E, 3)
            let wrap = CGMutablePath(); wrap.move(to: P(0.2, 0.34)); wrap.addQuadCurve(to: P(0.76, 0.34), control: P(0.48, 0.28))
            cpath(c, wrap, 0x8A0E1E, 3)
            gloss(c, Rc(0.2, 0.74, 0.22, 0.12), 0.75)
            c.restoreGState()

        case .hairBowProp:
            let ol: UInt32 = 0xC0568A, cream: UInt32 = 0xFFF2F6, dot: UInt32 = 0xF07AA6, knot: UInt32 = 0xE0457F
            func tail(_ sx: CGFloat) {
                let t = CGMutablePath(); t.move(to: P(0.5 + sx * 0.03, 0.46)); t.addLine(to: P(0.5 + sx * 0.26, 0.04)); t.addLine(to: P(0.5 + sx * 0.17, 0.12)); t.addLine(to: P(0.5 + sx * 0.12, 0.0)); t.addLine(to: P(0.5 + sx * 0.04, 0.46)); t.closeSubpath()
                let t2 = CGMutablePath(); t2.move(to: P(0.5 + sx * 0.02, 0.5)); t2.addLine(to: P(0.5 + sx * 0.24, 0.02)); t2.addLine(to: P(0.5 + sx * 0.36, 0.14)); t2.addLine(to: P(0.5 + sx * 0.12, 0.5)); t2.closeSubpath()
                fillStroke(c, t2, fill: col(0xFFE0EA), line: col(ol), width: 4.4)
            }
            tail(-1); tail(1)
            func wing(_ sx: CGFloat) {
                let w = CGMutablePath()
                w.move(to: P(0.5 + sx * 0.03, 0.5))
                w.addCurve(to: P(0.5 + sx * 0.46, 0.76), control1: P(0.5 + sx * 0.16, 0.9), control2: P(0.5 + sx * 0.44, 1.0))
                w.addCurve(to: P(0.5 + sx * 0.03, 0.5), control1: P(0.5 + sx * 0.5, 0.3), control2: P(0.5 + sx * 0.2, 0.1))
                w.closeSubpath()
                fillStroke(c, w, fill: col(cream), line: col(ol), width: 4.4)
                clipTo(c, [w]) {
                    gradFill(c, w, top: 0xFFFFFF, bottom: 0xFFD6E4, rect: Rc(0, 0.2, 1, 0.8))
                    c.setFillColor(col(dot))
                    for (dx, dy, r) in [(0.18, 0.64, 0.032), (0.32, 0.8, 0.028), (0.3, 0.5, 0.034), (0.4, 0.66, 0.026)] as [(CGFloat, CGFloat, CGFloat)] {
                        c.fillEllipse(in: CGRect(x: (0.5 + sx * dx) * W - r * W, y: dy * H - r * W, width: r * 2 * W, height: r * 2 * W))
                    }
                    let f = CGMutablePath(); f.move(to: P(0.5 + sx * 0.06, 0.52)); f.addQuadCurve(to: P(0.5 + sx * 0.38, 0.74), control: P(0.5 + sx * 0.22, 0.52))
                    cpath(c, f, 0xE8A8C0, 2.2, alpha: 0.8)
                }
                c.addPath(w); c.setStrokeColor(col(ol)); c.setLineWidth(3); c.strokePath()
            }
            wing(-1); wing(1)
            let kn = Rc(0.4, 0.38, 0.2, 0.26)
            ell(c, kn, knot, line: 0x9A2A5C, w: 3.6)
            gloss(c, Rc(0.44, 0.54, 0.06, 0.06), 0.8)

        case .heartSmall:
            let r = Rc(0.06, 0.08, 0.88, 0.84)
            let h = heartPath(r)
            c.addPath(h); c.setStrokeColor(col(0xC2204A)); c.setLineWidth(3.6); c.setLineJoin(.round); c.strokePath()
            gradFill(c, h, top: 0xFF86A4, bottom: 0xE8365D, rect: r)
            clipTo(c, [h]) { c.setFillColor(col(0xC2204A, 0.45)); c.fill(CGRect(x: W * 0.5, y: 0, width: W * 0.5, height: H)) }
            let hl = CGMutablePath(); hl.addArc(center: P(0.32, 0.62), radius: W * 0.17, startAngle: 2.3, endAngle: 3.3, clockwise: false)
            cpath(c, hl, 0xFFFFFF, 3.4, alpha: 0.8)

        case .shiverMarks:
            func wavy(_ x: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ ph: CGFloat) {
                let pts = (0...24).map { i -> CGPoint in
                    let t = CGFloat(i) / 24
                    return P(x + 0.022 * sin(t * 4 * .pi + ph), y0 + (y1 - y0) * t)
                }
                line(c, pts, 0x78AEDA, 5.6); line(c, pts, 0xDDF2FF, 3.0)
            }
            wavy(0.06, 0.2, 0.82, 0); wavy(0.15, 0.3, 0.72, 2.2)
            wavy(0.94, 0.2, 0.82, 1.2); wavy(0.85, 0.3, 0.72, 3.4)

        case .angerVein:
            let cx = W / 2, cy = H / 2, d = W * 0.39, R = W * 0.27, t = W * 0.06
            for (sx, sy) in [(1, 1), (-1, 1), (-1, -1), (1, -1)] as [(CGFloat, CGFloat)] {
                let ctr = CGPoint(x: cx + sx * d, y: cy + sy * d)
                let toC = atan2(-sy, -sx), half = CGFloat.pi * 0.235
                let p = CGMutablePath()
                p.addArc(center: ctr, radius: R + t, startAngle: toC - half, endAngle: toC + half, clockwise: false)
                p.addArc(center: ctr, radius: R - t, startAngle: toC + half, endAngle: toC - half, clockwise: true)
                p.closeSubpath()
                c.addPath(p); c.setStrokeColor(col(0x7A0A14)); c.setLineWidth(W * 0.06); c.setLineJoin(.round); c.strokePath()
                c.addPath(p); c.setFillColor(col(0xE8281E)); c.fillPath()
                let hi = CGMutablePath(); hi.addArc(center: ctr, radius: R + t * 0.35, startAngle: toC - half * 0.8, endAngle: toC + half * 0.2, clockwise: false)
                cpath(c, hi, 0xFF7A5A, W * 0.022)
                c.addPath(p); c.setStrokeColor(col(0x7A0A14)); c.setLineWidth(W * 0.02); c.strokePath()
            }

        case .creamDab:
            let layers = [ellP(Rc(0.08, 0.04, 0.84, 0.36)), ellP(Rc(0.18, 0.22, 0.64, 0.32)), ellP(Rc(0.3, 0.42, 0.4, 0.26))]
            let tip = CGMutablePath(); tip.move(to: P(0.34, 0.58)); tip.addCurve(to: P(0.56, 0.96), control1: P(0.34, 0.8), control2: P(0.46, 0.84))
            tip.addCurve(to: P(0.66, 0.58), control1: P(0.62, 0.84), control2: P(0.7, 0.72)); tip.closeSubpath()
            for p in layers.reversed().map({ $0 }) + [tip] { _ = p }
            merged(c, layers + [tip], fill: 0xFFFFFF, line: 0xA89CB8, w: 5)
            clipTo(c, layers + [tip]) {
                c.setStrokeColor(col(0xCFC4DC, 0.8)); c.setLineWidth(2.0); c.setLineCap(.round)
                for p in layers.dropFirst() { let r = p.boundingBox; let a = CGMutablePath(); a.addArc(center: CGPoint(x: r.midX, y: r.midY + r.height * 0.05), radius: r.width * 0.5, startAngle: 3.7, endAngle: 5.7, clockwise: false); c.addPath(a); c.strokePath() }
                let sw = CGMutablePath(); sw.move(to: P(0.38, 0.64)); sw.addQuadCurve(to: P(0.58, 0.78), control: P(0.46, 0.8)); sw.addQuadCurve(to: P(0.56, 0.92), control: P(0.62, 0.84))
                c.addPath(sw); c.strokePath()
                c.setFillColor(col(0xE6DDF0, 0.6)); c.fill(Rc(0, 0, 1, 0.1))
            }
            gloss(c, Rc(0.22, 0.28, 0.16, 0.07), 0.9)
        default:
            break
        }
    }

    private static func full(_ W: CGFloat, _ H: CGFloat) -> CGRect { CGRect(x: 4, y: 4, width: W - 8, height: H - 8) }
}
