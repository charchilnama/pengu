import AppKit
import Metal
import simd

// filmfalls <clip|all>: transparent 3x frames (600x720; optional wide canvas) of the real Pengu fall / drag scenes.
// Output: ../../video/assets/pengu/<clip>/%04d.png, out/<clip>-sheet.png, out/<clip>.json (manifest entry).
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let proj = root.deletingLastPathComponent().deletingLastPathComponent()
let assets = proj.appendingPathComponent("Resources/penguin")
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("no Metal") }
let library = try device.makeLibrary(source: String(contentsOf: proj.appendingPathComponent("Resources/Shaders/PenguinShaders.metal"), encoding: .utf8), options: nil)
let renderer = try PenguinRenderer(device: device, library: library, assets: assets)
let queue = device.makeCommandQueue()!

final class Offscreen {
    let w: Int, h: Int
    let msaa: MTLTexture, depth: MTLTexture, resolve: MTLTexture
    init(device: MTLDevice, width: Int, height: Int) {
        w = width; h = height
        func t(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: width, height: height, mipmapped: false)
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4; d.storageMode = .private; d.usage = .renderTarget }
            else { d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared }
            return device.makeTexture(descriptor: d)!
        }
        msaa = t(.bgra8Unorm, true); depth = t(.depth32Float, true); resolve = t(.bgra8Unorm, false)
    }
    func pass() -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = msaa; p.colorAttachments[0].resolveTexture = resolve
        p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .dontCare
        return p
    }
    func image() -> CGImage {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        resolve.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
        return ctx.makeImage()!
    }
}

// 3 px per pt: window 200x240 pt = 600x720. Prototype px (400x480) are 1.5 output px.
let W = 600, H = 720
let off = Offscreen(device: device, width: W, height: H)
renderer.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: Int(Double(H) * Double(PetGeometry.referenceHeight / PetGeometry.panelSize.height)))
let cam = PetGeometry.camera()
let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func renderPenguin() -> CGImage {
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    return off.image()
}
func save(_ img: CGImage, _ url: URL) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}
/// One overlay layer on a canvas `cw` wide (window centred, `(cw - W) / 2` extra px each side).
@MainActor func layerImage(_ host: EffectsHost, _ layer: OverlayLayer, cw: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: cw, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: info)!
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
    ctx.translateBy(x: CGFloat(cw - W) / 2, y: 0)
    host.draw(ctx, viewSize: CGSize(width: W, height: H), layer: layer)
    return ctx.makeImage()!
}
func alphaBytes(_ im: CGImage) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: im.width * im.height * 4)
    let c = CGContext(data: &b, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: srgb, bitmapInfo: info)!
    c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return b
}
func touchesBorder(_ im: CGImage) -> Bool {
    let b = alphaBytes(im); let w = im.width, h = im.height
    for y in 0..<h { for x in 0..<w where x < 3 || x >= w - 3 || y < 3 || y >= h - 3 { if b[(y * w + x) * 4 + 3] > 40 { return true } } }
    return false
}
/// Layers composited over a transparent canvas; the penguin (600 wide) is centred on a wider canvas.
func composite(_ back: CGImage, _ pen: CGImage, _ front: CGImage, cw: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: cw, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: info)!
    ctx.draw(back, in: CGRect(x: 0, y: 0, width: cw, height: H))
    ctx.draw(pen, in: CGRect(x: (cw - W) / 2, y: 0, width: W, height: H))
    ctx.draw(front, in: CGRect(x: 0, y: 0, width: cw, height: H))
    return ctx.makeImage()!
}
func contactSheet(_ imgs: [CGImage], cw: Int) -> CGImage {
    let cols = 4, rows = (imgs.count + cols - 1) / cols, sw = cw / 3, sh = H / 3
    let c = CGContext(data: nil, width: sw * cols, height: sh * rows, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: info)!
    for y in 0..<(sh * rows) / 12 + 1 { for x in 0..<(sw * cols) / 12 + 1 {
        c.setFillColor(CGColor(gray: (x + y) % 2 == 0 ? 0.55 : 0.45, alpha: 1)); c.fill(CGRect(x: x * 12, y: y * 12, width: 12, height: 12)) } }
    for (i, im) in imgs.enumerated() { c.draw(im, in: CGRect(x: (i % cols) * sw, y: (rows - 1 - i / cols) * sh, width: sw, height: sh)) }
    return c.makeImage()!
}

struct Clip { var react: String; var frames: Int?; var wide: Bool; var notes: String; var moments: [(String, Double)] }
let clips: [String: Clip] = [
    "held_swing": Clip(react: "drag.held", frames: 108, wide: false, notes: "DragThrowScene preview drag.held (scripted drag: low swing 0-1.5 s, then lifted high, wider swing), first 3.6 s of the 3.6 s script; the get-up after it is not included", moments: [("pickup", 0), ("lifted_high", 1.5)]),
    "throw_fly": Clip(react: "throw.fly", frames: 45, wide: false, notes: "DragThrowScene preview throw.fly: release at frame 0 (spin, stretch, ghosts, speed lines), first floor bounce ~0.9 s, second ~1.45 s; clip stops at 1.5 s, before the settle", moments: [("release", 0), ("bounce1", 0.9), ("bounce2", 1.45)]),
    "fall_cool": Clip(react: "fall.cool", frames: nil, wide: false, notes: "Cool drop, whole scene (duration 4.7 s + 0.2): pilot chute, canopy opens, sunglasses, sway, flare and landing squash", moments: [("release", 0), ("parachute_opens", 0.78), ("sunglasses", 1.0), ("landing", 3.3)]),
    "fall_plane": Clip(react: "fall.plane", frames: nil, wide: false, notes: "Rescue plane, whole scene (duration 5.5 s + 0.2): plane flies in from the right, rope hook catches Pengu, lowers it, thud, kiss + hearts + wave, plane leaves", moments: [("release", 0), ("hook", 1.75), ("landing", 4.7)]),
    "land_love": Clip(react: "love", frames: 75, wide: false, notes: "love reaction (no outfit), first 2.5 s of its 3.4 s: happy eyes, flippers clasp, heart held at chest, heartbeat pulses, sparkle burst; the heart floats up only after 2.2 s", moments: [("heart_appears", 0.7), ("sparkle_burst", 0.95)]),
]

MainActor.assumeIsolated {
    FallScene.worldEnabled = false   // the film composites its own sky
    let arg = CommandLine.arguments.dropFirst().first ?? "all"
    let names = arg == "all" ? ["held_swing", "throw_fly", "fall_cool", "fall_plane", "land_love"] : [arg]
    let env = ProcessInfo.processInfo.environment
    for base in names {
        guard let clip = clips[base] else { print("unknown clip", base); continue }
        for wide in (base == "fall_plane" && env["NOWIDE"] == nil ? [false, true] : [false]) {
            let name = wide ? base + "_wide" : base
            let cw = wide ? 1200 : 600
            let brain = PenguinBrain(renderer: renderer)
            let host = EffectsHost(); brain.effects = host
            var m = PetMotion(); m.cursorOffset = CGVector(dx: 300, dy: 60)
            for _ in 0..<10 { brain.update(motion: m, dt: 1.0 / 30) }
            brain.handle(.react(clip.react))
            let isReaction = !clip.react.contains(".")
            let total = clip.frames ?? Int(((FallDirector.named(String(clip.react.dropFirst(5)))?.duration ?? 1) + 0.2) * 30)
            let outDir = proj.appendingPathComponent("video/assets/pengu/\(name)")
            try? FileManager.default.removeItem(at: outDir)
            try! FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            var written = 0, cutPen = 0, cutOv = 0, cutFrames: [Int] = [], cutPenFrames: [Int] = []
            var kept: [CGImage] = []
            for f in 0..<total {
                brain.update(motion: m, dt: 1.0 / 30)
                if !isReaction && !host.isActive { break }
                let pen = renderPenguin()
                let back = layerImage(host, .behind, cw: cw), front = layerImage(host, .front, cw: cw)
                if touchesBorder(pen.cropping(to: CGRect(x: 0, y: 0, width: W, height: H))!) && !wide { cutPen += 1; cutPenFrames.append(f) }
                if touchesBorder(back) || touchesBorder(front) { cutOv += 1; cutFrames.append(f) }
                let img = composite(back, pen, front, cw: cw)
                save(img, outDir.appendingPathComponent(String(format: "%04d.png", f + 1)))
                written += 1; kept.append(img)
            }
            let picks = (0..<8).map { min(kept.count - 1, Int((Double($0) + 0.5) / 8 * Double(kept.count))) }
            save(contactSheet(picks.map { kept[$0] }, cw: cw), root.appendingPathComponent("out/\(name)-sheet.png"))
            let mom = clip.moments.map { "\($0.0)@f\(Int(($0.1 * 30).rounded()))" }.joined(separator: ", ")
            let notes = clip.notes + String(format: "; real-time duration %.2f s", Double(written) / 30) + "; key moments (frame index from 0): " + mom
                + "; cut-off frames (alpha>40 within 3 px of the border): penguin \(cutPen), overlay \(cutOv)" + (cutFrames.isEmpty ? "" : " (overlay frames \(cutFrames.first!)-\(cutFrames.last!), count \(cutFrames.count))")
                + (wide ? "; wide canvas: window centred, 300 px extra each side" : "")
            let json: [String: Any] = ["name": name, "frames": written, "fps": 30, "width": cw, "height": H, "loop": false, "notes": notes]
            let data = try! JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
            try! data.write(to: root.appendingPathComponent("out/\(name).json"))
            print(name, "frames", written, "size \(cw)x\(H)", "cut penguin", cutPen, cutPenFrames.prefix(8), "overlay", cutOv, "frames", cutFrames.prefix(40), "moments", mom)
        }
    }
}
