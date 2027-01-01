import AppKit

// props-sheet: every WP5 prop at 1x (atlas pixels) and 2x on a light and a dark background -> out/props-sheet.png
let kinds: [SpriteKind] = [.scarfLong, .blanketDrape, .tearDrop, .bumpLump, .hitStar, .dustPuff, .speedLines,
                           .gloveL, .gloveR, .hairBowProp, .heartSmall, .shiverMarks, .angerVein, .creamDab]
let atlas = SpriteAtlas.makeImage()
let tileW = 840, tileH = 270, cols = 2, rows = (kinds.count + 1) / 2
let W = tileW * cols, H = tileH * rows
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.interpolationQuality = .high
ctx.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.82, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = gc
for (i, k) in kinds.enumerated() {
    let tx = (i % cols) * tileW, ty = H - (i / cols + 1) * tileH
    let r = SpriteAtlas.pixelRect(for: k)
    let crop = atlas.cropping(to: CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height))!
    for (j, dark) in [false, true].enumerated() {
        let bx = tx + j * (tileW / 2)
        ctx.setFillColor(dark ? CGColor(red: 0.1, green: 0.11, blue: 0.14, alpha: 1) : CGColor(red: 0.94, green: 0.95, blue: 0.97, alpha: 1))
        ctx.fill(CGRect(x: bx + 2, y: ty + 2, width: tileW / 2 - 4, height: tileH - 4))
        let w1 = Int(r.width), h1 = Int(r.height)
        ctx.draw(crop, in: CGRect(x: bx + 14, y: ty + 40, width: w1, height: h1))
        ctx.draw(crop, in: CGRect(x: bx + 14 + 20 + w1, y: ty + 40, width: w1 * 2, height: h1 * 2))
        let hx: CGFloat = CGFloat(bx + 14), hy: CGFloat = CGFloat(ty + 40 + h1 + 12)
        let half = CGRect(x: hx, y: hy, width: CGFloat(w1) / 2, height: CGFloat(h1) / 2)
        ctx.draw(crop, in: half)
        let label: String = SpriteAtlas.name(k) + (dark ? "  dark" : "  light") + "  0.5x / 1x / 2x"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: dark ? NSColor.white : NSColor.black]
        NSString(string: label).draw(at: CGPoint(x: bx + 10, y: ty + 8), withAttributes: attrs)
    }
}
NSGraphicsContext.restoreGraphicsState()
let out = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../out/props-sheet.png").standardized
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote", out.path)
