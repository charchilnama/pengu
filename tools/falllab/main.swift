import AppKit
import Metal
import simd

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

// SIZE=60|100|160 renders the window at that pet size (percent; default 100): window = 200x240 pt * size at 2 px/pt.
let sizeK = (Double(ProcessInfo.processInfo.environment["SIZE"] ?? "") ?? 100) / 100
let scale = 2.0 * sizeK
let W = Int(PetGeometry.panelSize.width * scale), H = Int(PetGeometry.panelSize.height * scale)
let off = Offscreen(device: device, width: W, height: H)
// like PetView: fur detail follows the penguin's own pixel height (penguin = referenceHeight / panelSize.height of the window)
renderer.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: Int(Double(H) * Double(PetGeometry.referenceHeight / PetGeometry.panelSize.height)))
let cam = PetGeometry.camera()

func renderFrame() -> CGImage {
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

// falllab <scene-id|all> [frames=8]   -> out/<id>.png contact sheet + out/<id>-frames/fNNN.png (every 3rd frame at 30 fps with FRAMES=all)
// env: FRAMES=all  writes every frame; BG=r,g,b background (default pale blue).
@MainActor func layerImage(_ host: EffectsHost, _ layer: OverlayLayer) -> CGImage {
    let w = W, h = H
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
    host.draw(ctx, viewSize: CGSize(width: w, height: h), layer: layer)
    return ctx.makeImage()!
}
func alphaBytes(_ im: CGImage) -> [UInt8] {
    var b = [UInt8](repeating: 0, count: im.width * im.height * 4)
    let c = CGContext(data: &b, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: im.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height)); return b
}
func composite(_ layers: [CGImage], bg: (CGFloat, CGFloat, CGFloat)) -> CGImage {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.setFillColor(CGColor(red: bg.0, green: bg.1, blue: bg.2, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
    for l in layers { ctx.draw(l, in: CGRect(x: 0, y: 0, width: W, height: H)) }
    return ctx.makeImage()!
}

// falllab live  -> drives the brain like the controller: drops from several heights, checks fallSpeedLimit / scene start / landing.
MainActor.assumeIsolated {
    guard CommandLine.arguments.dropFirst().first == "live" else { return }
    var m = PetMotion(); m.cursorOffset = CGVector(dx: 300, dy: 60)
    for h in [30.0, 54.0, 56.0, 80.0, 300.0, 500.0] {
        let brain = PenguinBrain(renderer: renderer); let host = EffectsHost(); brain.effects = host
        for _ in 0..<5 { brain.update(motion: m, dt: 1.0 / 60) }
        brain.handle(.pickedUp); brain.handle(.dropped(height: CGFloat(h), speed: 10))
        let started = host.scene.map { type(of: $0).id } ?? "none"
        var line = String(format: "height %.0f: scene=%@ limit=%@", h, started, brain.fallSpeedLimit.map { String(format: "%.0f", Double($0)) } ?? "nil")
        var mm = m; mm.airborne = true
        for _ in 0..<60 { brain.update(motion: mm, dt: 1.0 / 60) }
        brain.handle(.landed(speed: 90)); mm.airborne = false
        line += " | after landed: limit=" + (brain.fallSpeedLimit.map { String(format: "%.0f", Double($0)) } ?? "nil") + " active=\(host.isActive)"
        var n = 0; while host.isActive && n < 60 * 10 { brain.update(motion: mm, dt: 1.0 / 60); n += 1 }
        line += String(format: " finished after %.2f s, wantsToStayStill=%@", Double(n) / 60, brain.wantsToStayStill ? "yes" : "no")
        // abort on pick-up
        brain.handle(.dropped(height: 200, speed: 10)); brain.handle(.pickedUp)
        line += " | pickedUp aborts: active=\(host.isActive) limit=" + (brain.fallSpeedLimit == nil ? "nil" : "set")
        print(line)
    }
    exit(0)
}

// falllab gate -> brain gating by the customisation settings (fall scenes / throw effects / reduce motion) and the idle scheduler.
MainActor.assumeIsolated {
    guard CommandLine.arguments.dropFirst().first == "gate" else { return }
    var m = PetMotion(); m.cursorOffset = CGVector(dx: 300, dy: 60)
    @MainActor func fresh() -> (PenguinBrain, EffectsHost) {
        let b = PenguinBrain(renderer: renderer); let h = EffectsHost(); b.effects = h
        for _ in 0..<5 { b.update(motion: m, dt: 1.0 / 60) }
        return (b, h)
    }
    var ok = true
    func expect(_ c: Bool, _ s: String) { print(c ? "ok   " : "FAIL ", s); if !c { ok = false } }
    @MainActor func cases(_ label: String, _ prefs: PetPrefs, fall: Bool, drag: Bool, small: Bool) {
        PetPrefs.current = prefs
        // drop from 300 pt several times: a fall scene (or none)
        var sawScene = false, sawSmall = false
        for _ in 0..<12 {
            let (b, h) = fresh()
            b.handle(.pickedUp); b.handle(.dropped(height: 300, speed: 10))
            if let sc = h.scene, !(sc is DragThrowScene) { sawScene = true; _ = sc }
            for _ in 0..<5 { b.update(motion: m, dt: 1.0 / 60) }
            b.handle(.landed(speed: 90))
            if h.scene is SmallDropScene { sawSmall = true }
        }
        expect(sawScene == fall, "\(label): fall scenes on drop = \(sawScene) (want \(fall))")
        let (b, h) = fresh()
        b.handle(.pickedUp)
        expect((h.scene is DragThrowScene) == drag, "\(label): drag scene on pick-up = \(h.scene is DragThrowScene) (want \(drag))")
        b.handle(.thrown(velocity: CGVector(dx: 800, dy: 300)))
        expect((h.scene is DragThrowScene) == drag, "\(label): throw scene = \(h.scene is DragThrowScene) (want \(drag))")
        // small drop: 20 pt
        let (b2, h2) = fresh()
        b2.handle(.pickedUp); b2.handle(.dropped(height: 20, speed: 5)); b2.handle(.landed(speed: 60))
        expect(h2.isActive == small, "\(label): small-drop scene active = \(h2.isActive) (want \(small))")
        _ = sawSmall
    }
    cases("default", PetPrefs(), fall: true, drag: true, small: true)
    var p = PetPrefs(); p.fallScenes = false
    cases("fall scenes off", p, fall: false, drag: true, small: true)
    p = PetPrefs(); p.throwEffects = false
    cases("throw effects off", p, fall: true, drag: false, small: true)
    p = PetPrefs(); p.reduceMotion = true
    cases("reduce motion", p, fall: false, drag: false, small: false)
    // reduce motion keeps the simple landing squash (brain still animates the landing)
    PetPrefs.current = p
    var (b, h) = fresh()
    b.handle(.pickedUp); b.handle(.dropped(height: 300, speed: 10)); b.handle(.landed(speed: 300))
    for _ in 0..<10 { b.update(motion: m, dt: 1.0 / 60) }
    expect(!h.isActive, "reduce motion: no overlay after a hard landing (squash only)")
    // idle reactions: Often fires within ~45 s of calm; Off never in 10 min; busy/card-open blocks
    PetPrefs.current = PetPrefs()
    @MainActor func idleRun(_ f: IdleFrequency, seconds: Double, blocked: Bool = false, sitting: Bool = false) -> Int {
        var pr = PetPrefs(); pr.idleReactions = f; PetPrefs.current = pr
        let (bb, _) = fresh(); bb.idleReactions.setFrequency(f); bb.idleReactionsBlocked = blocked
        var mm = m; mm.sitting = sitting
        var n = 0, was = false, t = 0.0
        while t < seconds { bb.update(motion: mm, dt: 1.0 / 30); let now = bb.wantsToStayStill; if now && !was { n += 1 }; was = now; t += 1.0 / 30 }
        return n
    }
    let often = idleRun(.often, seconds: 120), off = idleRun(.off, seconds: 600), blocked = idleRun(.often, seconds: 120, blocked: true), sit = idleRun(.often, seconds: 120, sitting: true)
    expect(often >= 2, "idle Often: \(often) reactions in 120 s")
    expect(off == 0, "idle Off: \(off) reactions in 600 s")
    expect(blocked == 0, "card open: \(blocked) reactions")
    expect(sit == 0, "sitting: \(sit) reactions")
    print(ok ? "GATE PASS" : "GATE FAIL")
    exit(ok ? 0 : 1)
}

// falllab dragLive -> drives the brain like the controller for pick-up, shake, throw, bounce, splat, settle and aborts.
MainActor.assumeIsolated {
    guard CommandLine.arguments.dropFirst().first == "dragLive" else { return }
    @MainActor func scene(_ h: EffectsHost) -> DragThrowScene? { h.scene as? DragThrowScene }
    let brain = PenguinBrain(renderer: renderer); let host = EffectsHost(); brain.effects = host
    var m = PetMotion(); m.cursorOffset = CGVector(dx: 300, dy: 60)
    for _ in 0..<5 { brain.update(motion: m, dt: 1.0 / 60) }
    print("idle: active=\(host.isActive)")
    brain.handle(.pickedUp)
    print("pickedUp: scene=\(scene(host) != nil) phase=\(String(describing: scene(host)?.phase))")
    m.dragging = true; m.heightAboveFloor = 20
    for i in 0..<90 { m.dragVelocity = CGVector(dx: sin(Double(i) / 60 * 2 * .pi * 3.5) * 500, dy: 0); brain.update(motion: m, dt: 1.0 / 60) }
    print("shaking: dizzyActive=\(scene(host)?.dizzyActive ?? false)")
    m.dragVelocity = .zero
    for _ in 0..<240 { brain.update(motion: m, dt: 1.0 / 60) }
    print("after shaking: dizzyActive=\(scene(host)?.dizzyActive ?? false) eye=\(String(describing: scene(host)?.eyeKind()))")
    // throw
    m.dragging = false; m.airborne = true; m.flightVelocity = CGVector(dx: 700, dy: 500); m.spin = 5
    brain.handle(.thrown(velocity: m.flightVelocity))
    for _ in 0..<30 { brain.update(motion: m, dt: 1.0 / 60) }
    print("thrown: phase=\(String(describing: scene(host)?.phase)) still=\(brain.wantsToStayStill)")
    brain.handle(.bounced(speed: 500, normal: CGVector(dx: 0, dy: 1)))
    m.flightVelocity = CGVector(dx: 400, dy: 300)
    for _ in 0..<20 { brain.update(motion: m, dt: 1.0 / 60) }
    // pick up mid flight: aborts all effects, starts a fresh held scene
    brain.handle(.pickedUp)
    m.airborne = false; m.flightVelocity = .zero; m.spin = 0; m.dragging = true
    brain.update(motion: m, dt: 1.0 / 60)
    print("pickup mid-flight: active=\(host.isActive) phase=\(String(describing: scene(host)?.phase)) texts=\(scene(host)?.texts.count ?? -1) particles=\(scene(host)?.particles.count ?? -1)")
    // drop gently: the drag scene ends, no leftovers
    brain.handle(.dropped(height: 0, speed: 10)); m.dragging = false
    brain.update(motion: m, dt: 1.0 / 60)
    print("dropped(0): active=\(host.isActive) limit=\(String(describing: brain.fallSpeedLimit))")
    // splat then settled
    brain.handle(.pickedUp); m.dragging = true; brain.update(motion: m, dt: 1.0 / 60)
    m.dragging = false; m.airborne = true; m.flightVelocity = CGVector(dx: -600, dy: 50)
    brain.handle(.thrown(velocity: m.flightVelocity)); brain.update(motion: m, dt: 1.0 / 60)
    brain.handle(.wallSplat(side: -1)); m.stuck = true; m.flightVelocity = .zero; m.spin = 0
    for _ in 0..<30 { brain.update(motion: m, dt: 1.0 / 60) }
    print("splat: phase=\(String(describing: scene(host)?.phase)) eye=\(String(describing: scene(host)?.eyeKind()))")
    m.stuck = false; m.flightVelocity = CGVector(dx: 60, dy: -200); m.spin = 1.5
    for _ in 0..<20 { brain.update(motion: m, dt: 1.0 / 60) }
    print("peeled: phase=\(String(describing: scene(host)?.phase))")
    brain.handle(.bounced(speed: 250, normal: CGVector(dx: 0, dy: 1)))
    m.airborne = false; m.flightVelocity = .zero; m.spin = 0
    brain.handle(.settled)
    var n = 0; while host.isActive && n < 60 * 10 { brain.update(motion: m, dt: 1.0 / 60); n += 1 }
    print(String(format: "settled -> effect gone after %.2f s, active=%@ still=%@", Double(n) / 60, host.isActive ? "yes" : "no", brain.wantsToStayStill ? "yes" : "no"))
    exit(0)
}

MainActor.assumeIsolated {
    let args = Array(CommandLine.arguments.dropFirst())
    let want = args.first ?? "cool"
    let nFrames = Int(args.dropFirst().first ?? "") ?? 8
    let dragIDs = ["drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling"]
    let ids = want == "all" ? FallDirector.all.map { $0.id } : want == "drag" ? dragIDs : [want]
    let outDir = root.appendingPathComponent("out")
    let bgEnv = (ProcessInfo.processInfo.environment["BG"] ?? "0.87,0.91,0.96").split(separator: ",").compactMap { Double($0) }
    let bg: (CGFloat, CGFloat, CGFloat) = (CGFloat(bgEnv[0]), CGFloat(bgEnv[1]), CGFloat(bgEnv[2]))
    FallScene.worldEnabled = ProcessInfo.processInfo.environment["WORLD"] != nil
    let allFrames = ProcessInfo.processInfo.environment["FRAMES"] == "all"
    for id in ids {
        guard FallDirector.named(id) != nil || id == "small" || DragThrowScene.preview(id) != nil else { print("unknown scene", id); continue }
        let brain = PenguinBrain(renderer: renderer)
        let host = EffectsHost(); brain.effects = host
        var m = PetMotion(); m.cursorOffset = CGVector(dx: 300, dy: 60)
        for _ in 0..<10 { brain.update(motion: m, dt: 1.0 / 30) }
        let isDrag = id.contains(".")
        brain.handle(.react(isDrag ? id : "fall." + id))
        var dur = (FallDirector.named(id)?.duration ?? 1) + 0.2
        if isDrag {   // dry run: how long does the scripted preview take (incl. the get-up)?
            let b2 = PenguinBrain(renderer: renderer); let h2 = EffectsHost(); b2.effects = h2
            b2.handle(.react(id)); var n = 0
            while h2.isActive && n < 30 * 20 { b2.update(motion: m, dt: 1.0 / 30); n += 1 }
            dur = Double(n) / 30 + 0.1
            brain.handle(.react(id))
        }
        let total = Int(dur * 30)
        let pick = Set((0..<nFrames).map { Int((Double($0) + 0.5) / Double(nFrames) * Double(total)) })
        var frames: [CGImage] = [], names: [Int] = []
        var cutFrames: [Int] = []; var cutPenguin = 0, cutOverlay = 0, maxFace = 0.0, maxFaceT = 0.0, maxCover = 0.0
        let dir = outDir.appendingPathComponent("\(id)-frames"); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for f in 0..<total {
            brain.update(motion: m, dt: 1.0 / 30)
            guard host.isActive else { break }
            let pen = renderFrame(), back = layerImage(host, .behind), front = layerImage(host, .front)
            // measurements: overlay / penguin pixels touching the window border, overlay covering the face
            func border(_ im: CGImage) -> Bool {
                let b = alphaBytes(im); let w = im.width, h = im.height
                for y in 0..<h { for x in 0..<w where x < 3 || x >= w - 3 || y < 3 || y >= h - 3 { if b[(y * w + x) * 4 + 3] > 40 { if ProcessInfo.processInfo.environment["DEBUGCUT"] != nil { print("cut f\(f) at", x, y, "alpha", b[(y * w + x) * 4 + 3]) }; return true } } }
                return false
            }
            if border(pen) { cutPenguin += 1 }
            if border(back) || border(front) { if ProcessInfo.processInfo.environment["DEBUGCUT"] != nil { print("   back:", border(back), "front:", border(front)) }; cutOverlay += 1; cutFrames.append(f) }
            let fb = alphaBytes(front), bb = alphaBytes(back)
            let fx0 = Int(Double(200 - 92) * sizeK), fx1 = Int(Double(200 + 92) * sizeK), fy0 = Int(Double(Int((240 - 102.3) * 2) - 40 * 2 / 2 - 20) * sizeK), fy1 = Int(Double(Int((240 - 102.3) * 2) + 40) * sizeK)
            var cnt = 0, tot = 0
            for y in fy0..<fy1 { for x in fx0..<fx1 { tot += 1; if fb[(y * W + x) * 4 + 3] > 40 { cnt += 1 } } }
            let fr = Double(cnt) / Double(tot)
            if fr > maxFace { maxFace = fr; maxFaceT = Double(f) / 30 }
            var cov = 0; for i in stride(from: 3, to: fb.count, by: 4) where fb[i] > 40 || bb[i] > 40 { cov += 1 }
            maxCover = max(maxCover, Double(cov) / Double(W * H))
            let img = composite([back, pen, front], bg: bg)
            if allFrames { save(img, dir.appendingPathComponent(String(format: "f%03d.png", f))) }
            if pick.contains(f) { frames.append(img); names.append(f) }
        }
        // contact sheet: 4 per row
        let cols = 4, rows = (frames.count + cols - 1) / cols
        let sw = W / 2, sh = H / 2
        let sheet = CGContext(data: nil, width: sw * cols, height: sh * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        sheet.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.55, alpha: 1)); sheet.fill(CGRect(x: 0, y: 0, width: sw * cols, height: sh * rows))
        for (i, im) in frames.enumerated() { sheet.draw(im, in: CGRect(x: (i % cols) * sw + 1, y: (rows - 1 - i / cols) * sh + 1, width: sw - 2, height: sh - 2)) }
        save(sheet.makeImage()!, outDir.appendingPathComponent("\(id).png"))
        print(id, "frames", total, "cutoff penguin/overlay:", cutPenguin, cutOverlay, String(format: "face-box overlay max %.1f%% at t=%.2f, max window cover %.1f%%", maxFace * 100, maxFaceT, maxCover * 100), "sheet frames", names, "overlay cut frames", cutFrames)
    }
}
