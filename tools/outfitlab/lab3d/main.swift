import AppKit
import Metal
import simd

// lab3d: offscreen renders of the real penguin + the 3D outfit items (no screen, no app).
//   lab3d items           -> ../out/3d/item-<id>.png   (turntable + nod + squash per item) and items-front.png
//   lab3d combos          -> ../out/3d/combos.png
//   lab3d one a,b,c       -> ../out/3d/one-a_b_c.png
//   lab3d time            -> prints CPU encode time for a full outfit

enum G {
    static let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
    static let proj = root.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let outDir = root.deletingLastPathComponent().appendingPathComponent("out/3d")
    nonisolated(unsafe) static let device = MTLCreateSystemDefaultDevice()!
    nonisolated(unsafe) static let renderer: PenguinRenderer = {
        let library = try! G.device.makeLibrary(source: String(contentsOf: G.proj.appendingPathComponent("Resources/Shaders/PenguinShaders.metal"), encoding: .utf8), options: nil)
        return try! PenguinRenderer(device: G.device, library: library, assets: G.proj.appendingPathComponent("Resources/penguin"))
    }()
    nonisolated(unsafe) static let queue = G.device.makeCommandQueue()!
}
try? FileManager.default.createDirectory(at: G.outDir, withIntermediateDirectories: true)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let binfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

final class Offscreen {
    let w: Int, h: Int
    let msaa: MTLTexture, depth: MTLTexture, resolve: MTLTexture
    init(width: Int, height: Int) {
        w = width; h = height
        func t(_ f: MTLPixelFormat, _ ms: Bool) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: width, height: height, mipmapped: false)
            if ms { d.textureType = .type2DMultisample; d.sampleCount = 4; d.storageMode = .private; d.usage = .renderTarget }
            else { d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared }
            return G.device.makeTexture(descriptor: d)!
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
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: binfo)!
        return ctx.makeImage()!
    }
}

func save(_ img: CGImage, _ name: String) {
    let d = CGImageDestinationCreateWithURL(G.outDir.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}

struct View {
    var title: String
    var yaw: Float = 0
    var headPitch: Float = 0, headYaw: Float = 0, headRoll: Float = 0
    var squashY: Float = 1, squashXZ: Float = 1, rootY: Float = 0
    var motion = OutfitSwayState()
}
let standardViews: [View] = [
    View(title: "front"),
    View(title: "3/4", yaw: 0.65),
    View(title: "side", yaw: 1.5708),
    View(title: "back", yaw: 3.1416),
    View(title: "walk turn", yaw: 0.9, headYaw: -0.45),
    View(title: "nod", headPitch: 0.35),
    View(title: "squash", headPitch: 0.12, squashY: 0.84, squashXZ: 1.09),
    View(title: "tilt+3/4", yaw: -0.65, headRoll: 0.2),
]

/// Renders one pose of the penguin wearing `ids`, composited on a soft gradient.
func render(_ ids: [String], _ v: View, width: Int, height: Int, fades: [String: Float] = [:]) -> CGImage {
    let r = G.renderer
    r.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: Int(Double(height) * 0.75))
    func rest(_ n: String) -> NodePose { r.restPose(n)! }
    var root = rest("root"); root.position.y += v.rootY; root.rotation = SIMD3(0, v.yaw, 0)
    var body = rest("body"); body.scale = SIMD3(v.squashXZ, v.squashY, v.squashXZ)
    var head = rest("head"); head.rotation = SIMD3(v.headPitch, v.headYaw, v.headRoll)
    r.pose["root"] = root; r.pose["body"] = body; r.pose["head"] = head
    r.outfit = ids.map { OutfitWear(id: $0, fade: fades[$0] ?? 1) }
    r.outfitMotion = v.motion
    let off = Offscreen(width: width, height: height)
    let cam = PetGeometry.camera(aspect: Float(width) / Float(height))
    let cb = G.queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    r.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: binfo)!
    let g = CGGradient(colorsSpace: cs, colors: [CGColor(srgbRed: 0.875, green: 0.914, blue: 0.973, alpha: 1), CGColor(srgbRed: 0.77, green: 0.827, blue: 0.918, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(height)), end: .zero, options: [])
    ctx.draw(off.image(), in: CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

/// Raw (transparent background) render at the pet window's aspect, for measuring.
func renderRaw(_ ids: [String], _ v: View, width: Int, height: Int) -> [UInt8] {
    let r = G.renderer
    r.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: Int(Double(height) * 0.75))
    func rest(_ n: String) -> NodePose { r.restPose(n)! }
    var root = rest("root"); root.position.y += v.rootY; root.rotation = SIMD3(0, v.yaw, 0)
    var body = rest("body"); body.scale = SIMD3(v.squashXZ, v.squashY, v.squashXZ)
    var head = rest("head"); head.rotation = SIMD3(v.headPitch, v.headYaw, v.headRoll)
    r.pose["root"] = root; r.pose["body"] = body; r.pose["head"] = head
    r.outfit = ids.map { OutfitWear(id: $0, fade: 1) }
    r.outfitMotion = v.motion
    let off = Offscreen(width: width, height: height)
    let cam = PetGeometry.camera(aspect: Float(width) / Float(height))
    let cb = G.queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    r.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    off.resolve.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    return bytes
}

func sheet(_ imgs: [(CGImage, String)], cols: Int, cell: CGSize, name: String) {
    let rows = (imgs.count + cols - 1) / cols
    let ctx = CGContext(data: nil, width: Int(cell.width) * cols, height: Int(cell.height) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: binfo)!
    ctx.setFillColor(CGColor(srgbRed: 0.89, green: 0.91, blue: 0.95, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
    for (i, (im, label)) in imgs.enumerated() {
        let x = CGFloat(i % cols) * cell.width, y = CGFloat(rows - 1 - i / cols) * cell.height
        ctx.draw(im, in: CGRect(x: x + 2, y: y + 2, width: cell.width - 4, height: cell.height - 4))
        let nsctx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = nsctx
        (label as NSString).draw(at: CGPoint(x: x + 8, y: y + 6), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor(white: 0.15, alpha: 0.85)])
        NSGraphicsContext.restoreGraphicsState()
    }
    save(ctx.makeImage()!, name)
}

let args = CommandLine.arguments
let cmd = args.count > 1 ? args[1] : "items"
if let e = G.renderer.outfitError { print("OUTFIT PIPELINE ERROR:", e) }
let W = 300, H = 360
switch cmd {
case "items":
    let ids = args.count > 2 ? args[2].split(separator: ",").map(String.init) : OutfitMeshes.ids
    for id in ids {
        let imgs = standardViews.map { (render([id], $0, width: W, height: H), id + " " + $0.title) }
        sheet(imgs, cols: 4, cell: CGSize(width: W, height: H), name: "item-\(id).png")
        let m = OutfitMeshes.build(id)!
        print("\(id): \(m.parts.count) parts, \(m.vertexCount) verts, \(m.triangleCount) tris")
    }
case "overview":
    var imgs: [(CGImage, String)] = []
    for id in OutfitMeshes.ids { for v in [standardViews[0], standardViews[1], standardViews[2], standardViews[3]] { imgs.append((render([id], v, width: 240, height: 288), id + " " + v.title)) } }
    sheet(imgs, cols: 4, cell: CGSize(width: 240, height: 288), name: "overview.png")
case "combos":
    let combos: [[String]] = [["beanie", "sunglasses", "scarf", "backpack"], ["tophat", "roundglasses", "bowtie"], ["headphones", "scarf", "backpack"], ["partyhat", "sunglasses", "bowtie", "backpack"]]
    var imgs: [(CGImage, String)] = []
    for c in combos { for v in [standardViews[0], standardViews[1], standardViews[2], standardViews[3]] { imgs.append((render(c, v, width: 240, height: 288), c.joined(separator: "+") + " " + v.title)) } }
    sheet(imgs, cols: 4, cell: CGSize(width: 240, height: 288), name: "combos.png")
case "one":
    let ids = args.count > 2 ? args[2].split(separator: ",").map(String.init) : ["beanie"]
    let imgs = standardViews.map { (render(ids, $0, width: W, height: H), ids.joined(separator: "+") + " " + $0.title) }
    sheet(imgs, cols: 4, cell: CGSize(width: W, height: H), name: "one-\(ids.joined(separator: "_")).png")
case "measure":
    // lab3d measure <id>: pixels that differ between "penguin wearing <id>" and the bare penguin, as window-point
    // extents (200x240 window, origin bottom-left) per row band, for several head poses. Prints; writes nothing.
    let id = args.count > 2 ? args[2] : "beanie"
    let S = 4, mw = 200 * S, mh = 240 * S
    let thr = Int(ProcessInfo.processInfo.environment["THR"] ?? "") ?? 24
    let poses: [View] = [View(title: "front"), View(title: "3/4", yaw: 0.65), View(title: "tilt+", headRoll: 0.2), View(title: "tilt-", headRoll: -0.2),
                         View(title: "nod", headPitch: 0.35), View(title: "squash", headPitch: 0.12, squashY: 0.84, squashXZ: 1.09)]
    for v in poses {
        let bare = renderRaw([], v, width: mw, height: mh), worn = renderRaw([id], v, width: mw, height: mh)
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1   // y counted from the BOTTOM (row 0 = bottom)
        var bands: [Int: (Int, Int)] = [:]                          // 4-pt band (window pts from bottom) -> (minX, maxX)
        for row in 0..<mh { for x in 0..<mw {
            let i = (row * mw + x) * 4
            var d = 0
            for c in 0..<4 { d = max(d, abs(Int(bare[i + c]) - Int(worn[i + c]))) }
            if d > thr {
                let y = mh - 1 - row      // texture row 0 is the top
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                let b = y / (4 * S); let o = bands[b] ?? (Int.max, -1); bands[b] = (min(o.0, x), max(o.1, x))
            }
        } }
        func f(_ n: Int) -> String { String(format: "%.1f", Double(n) / Double(S)) }
        print("\(id) [\(v.title)] x \(f(minX))..\(f(maxX)) y \(f(minY))..\(f(maxY)) (window pts)")
        for b in bands.keys.sorted() { let r = bands[b]!; print("    y \(b * 4)..\(b * 4 + 4): x \(f(r.0))..\(f(r.1))") }
    }
case "hitgaps":
    // lab3d hitgaps <id>: item pixels (differing from the bare penguin) NOT covered by PetGeometry.isOverBody, per pose.
    let id = args.count > 2 ? args[2] : "beanie"
    let S = 4, mw = 200 * S, mh = 240 * S
    let thr = Int(ProcessInfo.processInfo.environment["THR"] ?? "") ?? 90
    let poses: [View] = [View(title: "front"), View(title: "3/4", yaw: 0.65), View(title: "tilt+", headRoll: 0.2), View(title: "tilt-", headRoll: -0.2),
                         View(title: "nod", headPitch: 0.35), View(title: "squash", headPitch: 0.12, squashY: 0.84, squashXZ: 1.09)]
    PetGeometry.setHeadgear(id)
    for v in poses {
        let bare = renderRaw([], v, width: mw, height: mh), worn = renderRaw([id], v, width: mw, height: mh)
        var total = 0, miss = 0
        var bands: [Int: (Int, Int, Int)] = [:]
        for row in 0..<mh { for x in 0..<mw {
            let i = (row * mw + x) * 4
            var d = 0
            for c in 0..<4 { d = max(d, abs(Int(bare[i + c]) - Int(worn[i + c]))) }
            if d <= thr { continue }
            total += 1
            let y = mh - 1 - row
            if !PetGeometry.isOverBody(CGPoint(x: (Double(x) + 0.5) / Double(S), y: (Double(y) + 0.5) / Double(S))) {
                miss += 1
                let b = y / (4 * S); let o = bands[b] ?? (Int.max, -1, 0); bands[b] = (min(o.0, x), max(o.1, x), o.2 + 1)
            }
        } }
        print("\(id) [\(v.title)] item px \(total), not hit \(miss) (\(total > 0 ? miss * 100 / total : 0)%)")
        for b in bands.keys.sorted() { let r = bands[b]!; print("    y \(b * 4)..\(b * 4 + 4): x \(String(format: "%.1f", Double(r.0) / Double(S)))..\(String(format: "%.1f", Double(r.1) / Double(S))) (\(r.2) px)") }
    }
case "union":
    // lab3d union <id>: per 2-pt band (window pts, origin bottom-left) the x runs covered by the item's pixels over
    // front, 3/4, tilt+-, nod (the poses the hit areas must cover). Runs closer than 6 pt are merged.
    let id = args.count > 2 ? args[2] : "beanie"
    let S = 4, mw = 200 * S, mh = 240 * S
    let thr = Int(ProcessInfo.processInfo.environment["THR"] ?? "") ?? 90
    let poses: [View] = [View(title: "front"), View(title: "3/4", yaw: 0.65), View(title: "tilt+", headRoll: 0.12), View(title: "tilt-", headRoll: -0.12), View(title: "nod", headPitch: 0.2)]
    let nb = 120
    var mask = [[Bool]](repeating: [Bool](repeating: false, count: mw), count: nb)
    for v in poses {
        let bare = renderRaw([], v, width: mw, height: mh), worn = renderRaw([id], v, width: mw, height: mh)
        for row in 0..<mh { for x in 0..<mw {
            let i = (row * mw + x) * 4
            var d = 0
            for c in 0..<4 { d = max(d, abs(Int(bare[i + c]) - Int(worn[i + c]))) }
            if d <= thr { continue }
            mask[(mh - 1 - row) / (2 * S)][x] = true
        } }
    }
    for b in 0..<nb {
        var runs: [(Int, Int)] = []
        var x = 0
        while x < mw {
            if mask[b][x] {
                var e = x, gap = 0, k = x
                while k < mw && gap < 6 * S { if mask[b][k] { e = k; gap = 0 } else { gap += 1 }; k += 1 }
                runs.append((x, e)); x = e + 1
            } else { x += 1 }
        }
        if runs.isEmpty { continue }
        print("\(b * 2) \(b * 2 + 2) " + runs.map { String(format: "%.2f,%.2f", Double($0.0) / Double(S), Double($0.1 + 1) / Double(S)) }.joined(separator: " "))
    }
case "time":
    func bench(_ name: String, _ ids: [String]) {
        _ = render(ids, standardViews[0], width: 400, height: 480)
        let t0 = CFAbsoluteTimeGetCurrent()
        var tris = 0, calls = 0
        for _ in 0..<80 { _ = render(ids, standardViews[1], width: 400, height: 480); tris = G.renderer.lastTriangles; calls = G.renderer.lastDrawCalls }
        let ms = (CFAbsoluteTimeGetCurrent() - t0) / 80 * 1000
        let own = ids.reduce(0) { $0 + (OutfitMeshes.build($1)?.triangleCount ?? 0) }
        print("\(name): \(String(format: "%.2f", ms)) ms/frame (incl GPU wait + readback); total tris \(tris), outfit tris \(own), draws \(calls)")
    }
    bench("none      ", [])
    bench("4 items   ", ["beanie", "sunglasses", "scarf", "backpack"])
    bench("headphones", ["headphones", "scarf", "backpack", "bowtie"])
    bench("none again", [])
default: print("unknown command")
}
