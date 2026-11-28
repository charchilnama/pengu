import AppKit
import Metal
import simd

// filmlab [clip ...]   transparent 600x720 @30 fps frame sequences of the real Pengu for the film.
//   a clip = reaction (or idle / walk) + worn outfit ids + duration (+ optional facing). Output:
//   video/assets/pengu/<name>/%04d.png, tools/filmlab/out/<name>.json (manifest entry) and out/<name>-sheet.png (contact sheet).
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let proj = root.deletingLastPathComponent().deletingLastPathComponent()
let outRoot = proj.appendingPathComponent("video/assets/pengu")
let labOut = root.appendingPathComponent("out")
let device: MTLDevice = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(source: String(contentsOf: proj.appendingPathComponent("Resources/Shaders/PenguinShaders.metal"), encoding: .utf8), options: nil)
let renderer = try PenguinRenderer(device: device, library: library, assets: proj.appendingPathComponent("Resources/penguin"))
if let e = renderer.outfitError { print("OUTFIT PIPELINE ERROR:", e) }
let queue = device.makeCommandQueue()!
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
    func bytes() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: w * h * 4)
        resolve.getBytes(&b, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return b
    }
}

/// FILM_SCALE (default 1) renders larger frames of the SAME framing (2 = 1200x1440), e.g. for a full-HD still or clip.
let filmScale = Double(ProcessInfo.processInfo.environment["FILM_SCALE"] ?? "") ?? 1.0
let W = Int((600 * filmScale).rounded()), H = Int((720 * filmScale).rounded())      // pet window 200x240 pt at 3x
let off = Offscreen(width: W, height: H)
renderer.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: H)
nonisolated(unsafe) var cam = PetGeometry.camera()
/// Same camera as the pet window, pulled back by `zoom` (1 = exactly the app framing) so effects that the app clips at the window edge fit.
func setZoom(_ z: Float) {
    let eye = SIMD3<Float>(PetGeometry.cameraTarget.x, PetGeometry.cameraTarget.y + PetGeometry.cameraElevation * z, PetGeometry.cameraTarget.z + PetGeometry.cameraDistance * z)
    cam = (perspective(fovyDeg: PetGeometry.fovY, aspect: PetGeometry.aspect, near: 0.1, far: 100) * lookAt(eye: eye, target: PetGeometry.cameraTarget), eye)
}

func renderFrame() -> [UInt8] {
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    return off.bytes()
}
func image(_ b: [UInt8]) -> CGImage {
    var b = b
    let ctx = CGContext(data: &b, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: cs, bitmapInfo: binfo)!
    return ctx.makeImage()!
}
func savePNG(_ img: CGImage, _ url: URL) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}

struct Clip {
    var name: String
    var reaction: String? = nil          // ReactionCatalog name; nil = idle (or walk)
    var outfits: [String] = []
    var duration: Double
    var walk: Int? = nil                 // +1 / -1: walk cycle facing that direction (in place)
    var facing: Double = 0               // extra root yaw in radians (+ = toward screen right) for non-walk clips
    var loop = false
    var fadeFrames = 0                   // loop cross-fade length in frames (loops only)
    var notes = ""
}

let clips: [Clip] = [
    Clip(name: "idle", duration: 2.0, loop: true, fadeFrames: 20, notes: "no outfit, brain idle (breathing, blinks), looking at the camera; loop made with a 20-frame cross-fade"),
    Clip(name: "walk", duration: 1.0, walk: 1, loop: true, notes: "in-place waddle facing screen right (body turned 0.75 rad), exactly 2 step cycles per second, seamless 1.0 s loop"),
    Clip(name: "walk_left", duration: 1.0, walk: -1, loop: true, notes: "same as walk, facing screen left (natively rendered, not mirrored)"),
    Clip(name: "thinking", reaction: "thinking", outfits: ["beanie"], duration: 3.0, notes: "first 3.0 s of the 4.6 s clip"),
    Clip(name: "waiting", reaction: "waiting", outfits: ["beanie"], duration: 3.0, notes: "first 3.0 s of the 4.6 s clip"),
    Clip(name: "tired", reaction: "tired", outfits: ["beanie"], duration: 3.0, notes: "yawn; first 3.0 s of the 4.9 s clip"),
    Clip(name: "shiver", reaction: "shiver", outfits: ["beanie"], duration: 2.0, notes: "first 2.0 s of the 3.0 s clip"),
    Clip(name: "typing", reaction: "typing", outfits: ["headphones"], duration: 4.0, notes: "3.8 s clip + 0.2 s tail; keyboard/laptop sprite"),
    Clip(name: "surprised", reaction: "surprised", outfits: ["headphones"], duration: 1.5, notes: "first 1.5 s of the 2.2 s clip"),
    Clip(name: "celebrate", reaction: "celebrate", outfits: ["partyhat"], duration: 3.0, notes: "2.3 s clip (popper, POP!, confetti) + 0.7 s tail"),
    Clip(name: "love", reaction: "love", outfits: ["scarf"], duration: 3.0, notes: "first 3.0 s of the 3.4 s clip, scarf worn"),
    Clip(name: "wink", reaction: "wink", outfits: ["tophat"], duration: 2.0, notes: "first 2.0 s of the 2.2 s clip"),
    Clip(name: "vibe", reaction: "dance", outfits: ["partyhat", "sunglasses", "scarf"], duration: 3.0, notes: "the user's saved outfit (party hat + sunglasses + scarf) dancing, 3.0 s"),
    Clip(name: "m_beanie", reaction: "shiver", outfits: ["beanie"], duration: 1.2, notes: "montage"),
    Clip(name: "m_partyhat", reaction: "celebrate", outfits: ["partyhat"], duration: 1.2, notes: "montage"),
    Clip(name: "m_tophat", reaction: "wink", outfits: ["tophat"], duration: 1.2, notes: "montage"),
    Clip(name: "m_headphones", reaction: "dance", outfits: ["headphones"], duration: 1.2, notes: "montage"),
    Clip(name: "m_sunglasses", reaction: "head-scratch", outfits: ["sunglasses"], duration: 1.2, notes: "montage; head-scratch (first 1.2 s of the 3.4 s clip) with sunglasses on"),
    Clip(name: "m_roundglasses", reaction: "thinking", outfits: ["roundglasses"], duration: 1.2, notes: "montage"),
    Clip(name: "m_scarf", reaction: "love", outfits: ["scarf"], duration: 1.2, notes: "montage"),
    Clip(name: "m_bowtie", reaction: "stretch", outfits: ["bowtie"], duration: 1.2, notes: "montage"),
    Clip(name: "m_backpack", outfits: ["backpack"], duration: 1.2, walk: 1, notes: "montage; walk facing right (in place)"),
]

func blend(_ a: [UInt8], _ b: [UInt8], _ w: Double) -> [UInt8] {   // premultiplied, a*(1-w) + b*w
    var o = a
    let k = Int(w * 256)
    for i in 0..<a.count { o[i] = UInt8((Int(a[i]) * (256 - k) + Int(b[i]) * k) >> 8) }
    return o
}
func edgeAlpha(_ b: [UInt8]) -> Int {      // number of non-transparent border pixels
    var n = 0
    for x in 0..<W { if b[x * 4 + 3] != 0 { n += 1 }; if b[((H - 1) * W + x) * 4 + 3] != 0 { n += 1 } }
    for y in 1..<(H - 1) { if b[(y * W) * 4 + 3] != 0 { n += 1 }; if b[(y * W + W - 1) * 4 + 3] != 0 { n += 1 } }
    return n
}
func meanDiff(_ a: [UInt8], _ b: [UInt8]) -> Double {
    var s = 0; for i in 0..<a.count { s += abs(Int(a[i]) - Int(b[i])) }
    return Double(s) / Double(a.count)
}

@MainActor func capture(_ c: Clip) -> [[UInt8]] {
    let brain = PenguinBrain(renderer: renderer)
    brain.automaticReactions = false
    brain.idleReactionsBlocked = true
    let host = EffectsHost()
    brain.effects = host
    var st = OutfitState(); for id in c.outfits { _ = st.equip(id) }
    host.outfit.apply(st)
    renderer.sprites = []
    let scale = c.walk != nil ? 1.25 : 1.0            // walk: 1.6 cycles/s x 1.25 = 2 cycles per output second
    let dt = scale / 60
    var m = PetMotion()
    m.cursorOffset = CGVector(dx: 0, dy: 0)
    if let d = c.walk { m.walking = true; m.direction = CGFloat(d); m.speed = 60 }
    func step() {
        brain.update(motion: m, dt: dt)
        if c.facing != 0, var r = renderer.pose["root"] { r.rotation.y += Float(c.facing); renderer.pose["root"] = r }
    }
    // warm-up (walk: 2.0 output s = 4 whole step cycles so the capture starts at cycle phase 0)
    for _ in 0..<(c.walk != nil ? 120 : 60) { step() }
    if let r = c.reaction { brain.handle(.react(r)) }
    let n = Int((c.duration * 30).rounded())
    let extra = c.loop ? c.fadeFrames : 0
    var raw: [[UInt8]] = []
    for _ in 0..<(n + extra) { step(); step(); raw.append(renderFrame()) }
    var frames = Array(raw[0..<n])
    if extra > 0 {
        for i in 0..<extra { frames[i] = blend(raw[n + i], raw[i], Double(i) / Double(extra)) }
    }
    return frames
}

@MainActor func run(_ c: Clip) {
    let dir = outRoot.appendingPathComponent(c.name)
    try? FileManager.default.removeItem(at: dir)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var zoom: Float = 1
    var frames = capture(c)
    while zoom < 1.4, frames.contains(where: { edgeAlpha($0) > 0 }) {
        zoom += 0.02; setZoom(zoom); frames = capture(c)
    }
    let n = frames.count
    var cut = 0, cutFrames: [Int] = [], minX = W, maxX = 0, minY = H, maxY = 0
    for (i, f) in frames.enumerated() {
        savePNG(image(f), dir.appendingPathComponent(String(format: "%04d.png", i + 1)))
        let e = edgeAlpha(f)
        if e > 0 { cut += 1; cutFrames.append(i + 1) }
        for y in 0..<H { for x in 0..<W where f[(y * W + x) * 4 + 3] > 8 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) } }
    }
    var seam = ""
    if c.loop {
        let wrap = meanDiff(frames[n - 1], frames[0])
        var adj = 0.0; for i in 1..<n { adj = max(adj, meanDiff(frames[i - 1], frames[i])) }
        seam = String(format: " seamDiff %.3f (max adjacent %.3f)", wrap, adj)
    }
    // contact sheet: 8 evenly spaced frames on a mid-grey checker, 4x2, 300x360 cells
    let cw = 300, ch = 360
    let sheet = CGContext(data: nil, width: cw * 4, height: ch * 2, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: binfo)!
    for k in 0..<8 {
        let fi = Int((Double(k) / 7.0 * Double(n - 1)).rounded())
        let x0 = (k % 4) * cw, y0 = (1 - k / 4) * ch
        for gy in 0..<(ch / 20) { for gx in 0..<(cw / 20) {
            let v: CGFloat = (gx + gy) % 2 == 0 ? 0.5 : 0.58
            sheet.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); sheet.fill(CGRect(x: CGFloat(x0 + gx * 20), y: CGFloat(y0 + gy * 20), width: 20, height: 20))
        } }
        sheet.draw(image(frames[fi]), in: CGRect(x: CGFloat(x0), y: CGFloat(y0), width: CGFloat(cw), height: CGFloat(ch)))
        let red = CGColor(srgbRed: 1, green: 0.2, blue: 0.2, alpha: 0.6)
        sheet.setStrokeColor(red); sheet.setLineWidth(1); sheet.stroke(CGRect(x: CGFloat(x0) + 0.5, y: CGFloat(y0) + 0.5, width: CGFloat(cw - 1), height: CGFloat(ch - 1)))
        let g = NSGraphicsContext(cgContext: sheet, flipped: false)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
        ("f\(fi + 1)" as NSString).draw(at: CGPoint(x: CGFloat(x0 + 6), y: CGFloat(y0 + 4)), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white])
        NSGraphicsContext.restoreGraphicsState()
    }
    savePNG(sheet.makeImage()!, labOut.appendingPathComponent("\(c.name)-sheet.png"))
    // manifest entry
    var e: [String: Any] = ["name": c.name, "frames": n, "fps": 30, "width": W, "height": H, "loop": c.loop, "outfits": c.outfits,
                            "reaction": c.reaction ?? (c.walk != nil ? "walk" : "idle"), "notes": c.notes,
                            "cutoffFrames": cut, "cameraZoomOut": Double(zoom), "bbox": [minX, minY, maxX, maxY]]
    if let d = c.walk { e["facing"] = d > 0 ? "right" : "left" }
    let data = try! JSONSerialization.data(withJSONObject: e, options: [.prettyPrinted, .sortedKeys])
    try! data.write(to: labOut.appendingPathComponent("\(c.name).json"))
    print("\(c.name): \(n) frames, zoomOut \(String(format: "%.2f", zoom)), cutoff frames \(cut)\(cutFrames.isEmpty ? "" : " " + cutFrames.prefix(12).description), bbox x \(minX)...\(maxX) y \(minY)...\(maxY)\(seam)")
}

let want = Array(CommandLine.arguments.dropFirst())
try? FileManager.default.createDirectory(at: labOut, withIntermediateDirectories: true)
if want == ["list"] { for c in clips { print(c.name) }; exit(0) }
MainActor.assumeIsolated {
    for c in clips where want.isEmpty || want.contains(c.name) { setZoom(1); run(c) }
}
