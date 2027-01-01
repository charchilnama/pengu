import AppKit
import Metal
import simd

// brainlab [scenario ...]   renders frame strips for scripted PetMotion sequences to out/<name>.png (react:<name> = a reaction clip)
let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let proj = root.deletingLastPathComponent().deletingLastPathComponent()
let assets = proj.appendingPathComponent("Resources/penguin")
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("no Metal") }
let library = try device.makeLibrary(source: String(contentsOf: proj.appendingPathComponent("Resources/Shaders/PenguinShaders.metal"), encoding: .utf8), options: nil)
let renderer = try PenguinRenderer(device: device, library: library, assets: assets)
// couple previews: HER=1 -> pink fur + hair bow, HIM=1 -> bow tie
if ProcessInfo.processInfo.environment["HER"] != nil { renderer.furPink = 1; renderer.outfit = [OutfitWear(id: "hairbow")] }
if ProcessInfo.processInfo.environment["HIM"] != nil { renderer.outfit = [OutfitWear(id: "bowtie")] }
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

let scale = 2.0
let W = Int(PetGeometry.panelSize.width * scale), H = Int(PetGeometry.panelSize.height * scale)
let off = Offscreen(device: device, width: W, height: H)
renderer.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: H)
let cam = PetGeometry.camera()

func renderFrame() -> CGImage {
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    return off.image()
}

struct Scenario {
    var name: String
    var duration: Double
    var frames: [Double]                          // sample times
    var motion: (Double) -> PetMotion
    var events: [(Double, PetEvent)] = []
    var lift: (Double) -> Double = { _ in 0 }     // simulated window lift in points
}

func still() -> PetMotion { PetMotion() }
func cursorFar(_ m: PetMotion = still()) -> PetMotion { var x = m; x.cursorOffset = CGVector(dx: 300, dy: 60); return x }

func evenly(_ a: Double, _ b: Double, _ n: Int) -> [Double] { (0..<n).map { a + (b - a) * Double($0) / Double(max(1, n - 1)) } }

let baseScenarios: [Scenario] = [
    Scenario(name: "walk-right", duration: 3, frames: evenly(0.3, 2.9, 9), motion: { t in
        var m = still(); m.walking = t > 0.2; m.direction = 1; m.speed = 60; return m }),
    Scenario(name: "walk-left", duration: 3, frames: evenly(0.3, 2.9, 9), motion: { t in
        var m = still(); m.walking = t > 0.2; m.direction = -1; m.speed = 60; return m }),
    // couple personalities (brain.personality is set from the -him / -her suffix in the run loop)
    Scenario(name: "walk-him", duration: 3, frames: evenly(0.3, 2.9, 9), motion: { t in
        var m = still(); m.walking = t > 0.2; m.direction = 1; m.speed = 60; return m }),
    Scenario(name: "walk-her", duration: 3, frames: evenly(0.3, 2.9, 9), motion: { t in
        var m = still(); m.walking = t > 0.2; m.direction = 1; m.speed = 60; return m }),
    Scenario(name: "idle-him", duration: 1.5, frames: [0.8, 1.4], motion: { _ in still() }),
    Scenario(name: "idle-her", duration: 1.5, frames: [0.8, 1.4], motion: { _ in still() }),
    Scenario(name: "walk-stop", duration: 3, frames: [0.5, 1.0, 1.4, 1.6, 1.7, 1.8, 1.9, 2.1, 2.6], motion: { t in
        var m = still(); m.walking = t < 1.5; m.direction = 1; m.speed = 60; return m }),
    Scenario(name: "hop", duration: 2, frames: evenly(0.2, 1.5, 10), motion: { t in
        var m = still(); if t > 0.3 && t < 1.3 { m.hop = (t - 0.3); m.airborne = true }; return m },
             events: [(0.3, .hopStart)], lift: { t in (t > 0.3 && t < 1.3) ? 40 * sin((t - 0.3) * .pi) : 0 }),
    Scenario(name: "poke1", duration: 2, frames: [0.05, 0.12, 0.2, 0.3, 0.4, 0.55, 0.7, 0.9, 1.3], motion: { _ in cursorFar() },
             events: [(0.1, .poke)]),
    Scenario(name: "poke3", duration: 5, frames: [0.9, 1.1, 1.3, 1.6, 1.9, 2.3, 2.8, 3.2, 3.8], motion: { _ in still() },
             events: [(0.3, .poke), (0.7, .poke), (1.0, .poke)]),
    Scenario(name: "drag", duration: 3, frames: evenly(0.3, 2.4, 9), motion: { t in
        var m = still(); m.dragging = t > 0.2; m.airborne = t > 0.2; return m },
             events: [(0.2, .pickedUp)], lift: { t in t > 0.2 ? 30 : 0 }),
    Scenario(name: "land-hard", duration: 3, frames: [0.3, 0.55, 0.62, 0.7, 0.8, 0.95, 1.2, 1.5, 2.0], motion: { t in
        var m = still(); m.airborne = t < 0.6; return m },
             events: [(0.6, .landed(speed: 800))], lift: { t in t < 0.6 ? 60 * (1 - t / 0.6) : 0 }),
    Scenario(name: "sleep", duration: 5, frames: [0.2, 0.6, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0], motion: { t in
        var m = still(); m.sleeping = t > 0.3; return m }, events: [(0.3, .fellAsleep)]),
    Scenario(name: "wake", duration: 4, frames: [0.3, 0.45, 0.7, 1.0, 1.4, 1.8, 2.2, 2.5, 3.0], motion: { t in
        var m = still(); m.sleeping = t < 0.4; return m }, events: [(0.4, .wokeUp)]),
    Scenario(name: "cursor", duration: 3, frames: evenly(0.4, 2.8, 6), motion: { t in
        var m = still(); m.cursorOffset = CGVector(dx: t < 1.5 ? -260 : 260, dy: t < 1.5 ? 80 : -60); return m }),
    Scenario(name: "agent-needsyou", duration: 6, frames: [0.05, 0.15, 0.3, 0.5, 0.9, 1.6, 2.6, 3.4, 4.6], motion: { _ in cursorFar() },
             events: [(0.0, .agent(.needsYou))]),
    Scenario(name: "agent-finished", duration: 4, frames: evenly(0.1, 2.9, 9), motion: { _ in cursorFar() },
             events: [(0.0, .agent(.finished))]),
    Scenario(name: "agent-error", duration: 4, frames: evenly(0.1, 2.5, 9), motion: { _ in cursorFar() },
             events: [(0.0, .agent(.error))]),
    Scenario(name: "sit", duration: 4, frames: [0.0, 0.1, 0.2, 0.35, 0.55, 1.0, 2.0, 2.8, 3.5], motion: { t in
        var m = cursorFar(); m.sitting = t > 0.05; return m }),
    Scenario(name: "sit-down", duration: 2.2, frames: evenly(0.2, 1.7, 10), motion: { t in
        var m = cursorFar(); m.sitting = t > 0.3; return m }),
    Scenario(name: "sit-up", duration: 4, frames: evenly(1.9, 3.2, 10), motion: { t in
        var m = cursorFar(); m.sitting = t > 0.1 && t < 2.0; return m }),
    Scenario(name: "carry-right", duration: 3, frames: evenly(0.5, 2.5, 10), motion: { t in
        var m = still(); m.dragging = true; m.airborne = true
        m.dragVelocity = CGVector(dx: t < 1.0 ? 0 : (t < 1.6 ? 600 : 0), dy: 0); return m }, events: [(0.0, .pickedUp)]),
    Scenario(name: "look-around", duration: 8, frames: evenly(0.5, 7.5, 10), motion: { _ in var m = still(); m.lookingAround = true; return m }),
    Scenario(name: "micro0", duration: 1.6, frames: evenly(0.3, 1.3, 10), motion: { _ in cursorFar() }),
    Scenario(name: "micro1", duration: 1.9, frames: evenly(0.3, 1.5, 10), motion: { _ in cursorFar() }),
    Scenario(name: "micro2", duration: 3.0, frames: evenly(0.3, 2.5, 10), motion: { _ in cursorFar() }),
    Scenario(name: "micro2b", duration: 3.0, frames: evenly(0.3, 2.5, 10), motion: { _ in still() }),
    Scenario(name: "idle-micro", duration: 30, frames: [], motion: { _ in still() }),
]

// Every reaction clip in Brain/Reactions gets a scenario `react:<name>` (10 frames across the clip).
func reactionScenario(_ r: any PetReaction.Type) -> Scenario {
    let name = "react:" + r.name
    let total: Double = 0.3 + r.duration + 0.3
    let fps = Double(ProcessInfo.processInfo.environment["FPS"] ?? "") ?? 0
    let frames: [Double] = fps > 0 ? (0..<Int((r.duration + 0.5) * fps)).map { 0.3 + Double($0) / fps } : evenly(0.34, 0.3 + r.duration - 0.04, 10)
    let events: [(Double, PetEvent)] = [(0.3, PetEvent.react(r.name))]
    return Scenario(name: name, duration: total, frames: frames, motion: { _ in cursorFar() }, events: events)
}
let reactionScenarios: [Scenario] = (ReactionCatalog.all + CoupleClips.all).map { reactionScenario($0) }
let scenarios: [Scenario] = baseScenarios + reactionScenarios

func strip(_ imgs: [CGImage], lifts: [Double], label: String) -> CGImage {
    let n = imgs.count
    let sw = W, sh = H + 20
    let ctx = CGContext(data: nil, width: sw * n, height: sh, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.setFillColor(CGColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: sw * n, height: sh))
    for (i, im) in imgs.enumerated() {
        ctx.setFillColor(CGColor(red: 0.8, green: 0.8, blue: 0.83, alpha: 1))
        ctx.fill(CGRect(x: i * sw, y: 0, width: 1, height: sh))
        ctx.draw(im, in: CGRect(x: Double(i * sw), y: lifts[i] * scale, width: Double(sw), height: Double(H)))
    }
    return ctx.makeImage()!
}

func save(_ img: CGImage, _ url: URL) {
    let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, nil); CGImageDestinationFinalize(d)
}

let outDir = root.appendingPathComponent("out")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
let want = Array(CommandLine.arguments.dropFirst())
// A requested react:<clip> that does not exist is an error, not a silent no-op (couple_gif.py relies on the exit code).
for w in want where w.hasPrefix("react:") && !scenarios.contains(where: { $0.name == w }) {
    FileHandle.standardError.write(Data("brainlab: no such reaction clip '\(w.dropFirst(6))'\n".utf8)); exit(2)
}


// ---- sprite pass tests:  sprite-atlas (contact sheet)  /  sprite-demo (penguin + demo sprites, transparent / light / dark) ----
func composite(_ im: CGImage, bg: (CGFloat, CGFloat, CGFloat)?) -> CGImage {
    let ctx = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    if let bg { ctx.setFillColor(CGColor(red: bg.0, green: bg.1, blue: bg.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: im.width, height: im.height)) }
    ctx.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
    return ctx.makeImage()!
}
func demoSprites() -> [ReactionSprite] {
    var s: [ReactionSprite] = []
    s.append(ReactionSprite(kind: .glow, anchor: .head, x: 0, y: 0.1, z: -0.5, size: 2.4, alpha: 0.5, tint: SIMD3(1, 0.8, 0.9), front: false))
    for i in 0..<5 { s.append(ReactionSprite(kind: .heart, anchor: .head, x: -0.9 + Double(i) * 0.5, y: 0.7 + Double(i % 3) * 0.35, z: 0.5, size: 0.3 + Double(i % 2) * 0.12, rotation: Double(i - 2) * 0.2, alpha: 1 - Double(i) * 0.1)) }
    s.append(ReactionSprite(kind: .question, anchor: .head, x: 0.95, y: 0.75, z: 0.5, size: 0.7, rotation: -0.2))
    s.append(ReactionSprite(kind: .sparkle, anchor: .head, x: -1.1, y: 0.2, z: 0.5, size: 0.35))
    let tints: [SIMD3<Double>] = [SIMD3(1, 0.3, 0.4), SIMD3(0.3, 0.7, 1), SIMD3(1, 0.85, 0.2), SIMD3(0.4, 0.9, 0.4), SIMD3(0.8, 0.5, 1)]
    let kinds: [SpriteKind] = [.confettiRect, .confettiCircle, .confettiTriangle]
    for i in 0..<18 { s.append(ReactionSprite(kind: kinds[i % 3], anchor: .root, x: Hash.signed(i) * 1.6, y: 1.0 + Hash.unit(i + 50) * 2.0, z: 0.8, size: 0.14, rotation: Hash.signed(i + 9) * 3, tint: tints[i % 5])) }
    s.append(ReactionSprite(kind: .streamer, anchor: .root, x: -1.4, y: 2.3, z: 0.6, size: 0.7, rotation: 0.3, tint: SIMD3(1, 0.4, 0.6)))
    s.append(ReactionSprite(kind: .balloon, anchor: .root, x: 1.4, y: 2.4, z: -0.6, size: 0.8, tint: SIMD3(0.4, 0.75, 1), front: false))
    s.append(ReactionSprite(kind: .thoughtDot, anchor: .head, x: -0.55, y: 0.95, z: 0.3, size: 0.14))
    s.append(ReactionSprite(kind: .thoughtDot, anchor: .head, x: -0.75, y: 1.15, z: 0.3, size: 0.2))
    s.append(ReactionSprite(kind: .thoughtBubble, anchor: .head, x: -1.05, y: 1.65, z: 0.3, size: 0.95))
    s.append(ReactionSprite(kind: .lightbulb, anchor: .head, x: -1.05, y: 1.7, z: 0.35, size: 0.5))
    s.append(ReactionSprite(kind: .keyboard, anchor: .root, x: 0, y: 0.18, z: 1.05, size: 0.55))
    s.append(ReactionSprite(kind: .keyPress, anchor: .root, x: 0.3, y: 0.35, z: 1.1, size: 0.3))
    s.append(ReactionSprite(kind: .note, anchor: .root, x: 1.5, y: 1.1, z: 0.5, size: 0.4, rotation: 0.2))
    return s
}
if want.contains("sprite-atlas") {
    let im = SpriteAtlas.makeImage()
    let ctx = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for r in 0..<SpriteAtlas.rows { for c in 0..<SpriteAtlas.cols {
        ctx.setFillColor((r + c) % 2 == 0 ? CGColor(red: 0.62, green: 0.65, blue: 0.7, alpha: 1) : CGColor(red: 0.55, green: 0.58, blue: 0.64, alpha: 1))
        ctx.fill(CGRect(x: c * 128, y: im.height - (r + 1) * 128, width: 128, height: 128)) } }
    ctx.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
    let g = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = g
    for k in SpriteKind.allCases {
        let x = k.rawValue % 8 * 128, y = im.height - (k.rawValue / 8 + 1) * 128
        NSString(string: SpriteAtlas.name(k)).draw(at: CGPoint(x: x + 3, y: y + 1), withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    save(ctx.makeImage()!, outDir.appendingPathComponent("sprite-atlas.png")); print("sprite-atlas written")
}
if want.contains("sprite-demo") {
    MainActor.assumeIsolated {
        _ = PenguinBrain(renderer: renderer)
        renderer.sprites = demoSprites()
        let im = renderFrame()
        save(composite(im, bg: nil), outDir.appendingPathComponent("sprite-demo-clear.png"))
        let light = composite(im, bg: (0.93, 0.94, 0.96)), dark = composite(im, bg: (0.1, 0.11, 0.14))
        save(light, outDir.appendingPathComponent("sprite-demo-light.png")); save(dark, outDir.appendingPathComponent("sprite-demo-dark.png"))
        renderer.sprites = []
        let base = renderFrame()
        save(composite(base, bg: nil), outDir.appendingPathComponent("sprite-empty.png"))
        print(renderer.debugAnchors()); print("sprite-demo written, tris/draws", renderer.lastTriangles, renderer.lastDrawCalls)
    }
}

MainActor.assumeIsolated {
    for sc in scenarios where want.isEmpty || want.contains(sc.name) {
        let brain = PenguinBrain(renderer: renderer)
        if sc.name.hasSuffix("-him") { brain.personality = .him } else if sc.name.hasSuffix("-her") { brain.personality = .her }
        if sc.name.hasPrefix("micro") { brain.idleReactionsBlocked = true; brain.automaticReactions = false }
        var imgs: [CGImage] = [], lifts: [Double] = [], orders: [String] = []
        // Layering for the couple preview: the clip's own `inFront` per frame (1 / 0 / - = unset). Evaluated from the same pure clip
        // function the brain plays (clip starts at t = 0.3), so no accessor in PenguinBrain is needed.
        let clipType: (any PetReaction.Type)? = sc.name.hasPrefix("react:") ? ReactionCatalog.named(String(sc.name.dropFirst(6))) : nil
        var t = 0.0, evI = 0, fI = 0
        let dt = 1.0 / 60
        var stillMax = 0.0, log: [String] = []
        var microFired = false
        let sorted = sc.frames.sorted()
        while t < sc.duration {
            while evI < sc.events.count && sc.events[evI].0 <= t { brain.handle(sc.events[evI].1); evI += 1 }
            if sc.name.hasPrefix("micro") && !microFired && t >= 0.3 { microFired = true; brain.debugStartMicro(kind: Int(String(sc.name.dropFirst(5).prefix(1))) ?? 0, sign: 1) }
            brain.update(motion: sc.motion(t), dt: dt)
            if brain.wantsToStayStill { stillMax = t }
            if ProcessInfo.processInfo.environment["NOSPRITES"] != nil { renderer.sprites = [] }
            if fI < sorted.count && t >= sorted[fI] {
                imgs.append(renderFrame()); lifts.append(sc.lift(t)); fI += 1
                if let c = clipType, let f = c.pose(at: min(max(0, t - 0.3), c.duration)).inFront { orders.append(f ? "1" : "0") } else { orders.append("-") }
            }
            if sc.name == "idle-micro" && Int(t * 60) % 30 == 0 { log.append(String(format: "%.1f flipL=%.2f head=%.2f", t, renderer.pose["flipper_L"]!.rotation.z, renderer.pose["head"]!.rotation.y)) }
            t += dt
        }
        if let dir = ProcessInfo.processInfo.environment["FRAMES_DIR"], !imgs.isEmpty {
            // Individual frames (for assembling an animated preview); no contact sheet.
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (i, im) in imgs.enumerated() { save(im, URL(fileURLWithPath: dir).appendingPathComponent(String(format: "f%03d.png", i))) }
            try? (orders.joined(separator: "\n") + "\n").write(toFile: dir + "/order.txt", atomically: true, encoding: .utf8)
            if let c = clipType { try? String(format: "%.4f\n", c.duration).write(toFile: dir + "/duration.txt", atomically: true, encoding: .utf8) }
        } else if !imgs.isEmpty { save(strip(imgs, lifts: lifts, label: sc.name), outDir.appendingPathComponent("\(sc.name).png")) }
        print(sc.name, "frames", imgs.count, "wantsToStayStill until", String(format: "%.2f", stillMax))
    }
}
