import AppKit
import Metal
import MetalKit
import simd

// N0 spike: native Metal penguin.
//   penguin-spike shot <view> <size> <out.png> [--mask] [--nobend] [--yaw r]   offscreen render to PNG (transparent)
//   penguin-spike bench <size> <frames>                                       GPU time per frame (idle animating)
//   penguin-spike window [size]                                               transparent desktop window, idle animation,
//                                                                              head follows the mouse; drag to move, q to quit

let args = CommandLine.arguments
let spikeDir = URL(fileURLWithPath: args[0]).deletingLastPathComponent()
let core = spikeDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/Pengu/Render")
let assets = spikeDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/penguin")
guard let device = MTLCreateSystemDefaultDevice() else { fatalError("no Metal device") }

func makeRest(_ r: PenguinRenderer) -> PenguinRest {
    var rest = PenguinRest()
    func t(_ n: String) -> PenguinNodeTransform {
        var x = PenguinNodeTransform()
        if let p = r.restPose(n) { x.position = p.position; x.scale = p.scale }
        return x
    }
    rest.root = t("root"); rest.body = t("body"); rest.head = t("head")
    rest.flipperL = t("flipper_L"); rest.flipperR = t("flipper_R")
    rest.footL = t("foot_L"); rest.footR = t("foot_R"); rest.beakLower = t("beak_lower")
    rest.flipperL.rotation = SIMD3(0, 0, PenguinRenderer.flipperRest)
    rest.flipperR.rotation = SIMD3(0, 0, -PenguinRenderer.flipperRest)
    return rest
}

func apply(_ tr: PenguinRigTransforms, to r: PenguinRenderer) {
    func np(_ x: PenguinNodeTransform) -> NodePose { NodePose(position: x.position, rotation: x.rotation, scale: x.scale) }
    r.pose["root"] = np(tr.root); r.pose["body"] = np(tr.body); r.pose["head"] = np(tr.head)
    r.pose["flipper_L"] = np(tr.flipperL); r.pose["flipper_R"] = np(tr.flipperR)
    r.pose["foot_L"] = np(tr.footL); r.pose["foot_R"] = np(tr.footR); r.pose["beak_lower"] = np(tr.beakLower)
}

final class Offscreen {
    let device: MTLDevice
    let size: Int
    let msaa: MTLTexture, depth: MTLTexture, resolve: MTLTexture
    init(device: MTLDevice, size: Int) {
        self.device = device
        self.size = size
        let c = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        c.textureType = .type2DMultisample; c.sampleCount = 4; c.usage = .renderTarget; c.storageMode = .private
        msaa = device.makeTexture(descriptor: c)!
        let dd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: size, height: size, mipmapped: false)
        dd.textureType = .type2DMultisample; dd.sampleCount = 4; dd.usage = .renderTarget; dd.storageMode = .private
        depth = device.makeTexture(descriptor: dd)!
        let r = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        r.usage = [.renderTarget, .shaderRead]; r.storageMode = .shared
        resolve = device.makeTexture(descriptor: r)!
    }
    func pass() -> MTLRenderPassDescriptor {
        let p = MTLRenderPassDescriptor()
        p.colorAttachments[0].texture = msaa
        p.colorAttachments[0].resolveTexture = resolve
        p.colorAttachments[0].loadAction = .clear
        p.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        p.colorAttachments[0].storeAction = .multisampleResolve
        p.depthAttachment.texture = depth
        p.depthAttachment.loadAction = .clear
        p.depthAttachment.clearDepth = 1
        p.depthAttachment.storeAction = .dontCare
        return p
    }
    func savePNG(_ url: URL) {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        resolve.getBytes(&bytes, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let ctx = CGContext(data: &bytes, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: cs, bitmapInfo: info.rawValue)!
        let img = ctx.makeImage()!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}

final class OffscreenRect {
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
    func savePNG(_ url: URL) {
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        resolve.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
    }
}

let mode = args.count > 1 ? args[1] : "window"
let library = try device.makeLibrary(source: String(contentsOf: spikeDir.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Shaders/PenguinShaders.metal"), encoding: .utf8), options: nil)
let renderer = try PenguinRenderer(device: device, library: library, assets: assets)
let queue = device.makeCommandQueue()!
let animator = PenguinAnimator(rest: makeRest(renderer))

switch mode {
case "shot":
    let view = PenguinView(rawValue: args[2]) ?? .front
    let size = Int(args[3]) ?? 1000
    let out = URL(fileURLWithPath: args[4])
    renderer.mask = args.contains("--mask")
    renderer.bend = !args.contains("--nobend")
    if let i = args.firstIndex(of: "--t"), let t = Double(args[i + 1]) {
        if let si = args.firstIndex(of: "--state"), let s = PenguinAnimationState(rawValue: args[si + 1]) { animator.setState(s) }
        var s = 0.0
        while s < t - 1e-9 { animator.update(dt: 1.0 / 60); s += 1.0 / 60 }
        animator.update(dt: 0)
        apply(animator.transforms, to: renderer)
    }
    if let i = args.firstIndex(of: "--yaw"), let y = Float(args[i + 1]) {
        var h = renderer.pose["head"] ?? NodePose(position: renderer.restPose("head")!.position, rotation: .zero, scale: SIMD3(1, 1, 1))
        h.rotation.y = y
        renderer.pose["head"] = h
    }
    if let i = args.firstIndex(of: "--eye"), let v = Float(args[i + 1]) { renderer.eyeOpen = v }
    if let i = args.firstIndex(of: "--flip"), let a = Float(args[i + 1]) {   // flipper shoulder angles: --flip out [swing]
        let sw: Float = args.firstIndex(of: "--swing").flatMap { Float(args[$0 + 1]) } ?? 0
        func fp(_ n: String, _ z: Float, _ x: Float) { let p = renderer.restPose(n)!; renderer.pose[n] = NodePose(position: p.position, rotation: SIMD3(x, 0, z), scale: p.scale) }
        fp("flipper_L", a, sw); fp("flipper_R", -a, sw)
    }
    let off = Offscreen(device: device, size: size)
    let cam = view.camera(aspect: 1)
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    off.savePNG(out)
    print("shot \(view.rawValue) \(size)px triangles=\(renderer.lastTriangles) drawCalls=\(renderer.lastDrawCalls) gpu=\(String(format: "%.2f", (cb.gpuEndTime - cb.gpuStartTime) * 1000)) ms")

case "petshot":
    // pet window framing: petshot <scale> <out.png>  (renders PetGeometry.panelSize * scale)
    let sc = Double(args[2]) ?? 2
    let w = Int(PetGeometry.panelSize.width * sc), h = Int(PetGeometry.panelSize.height * sc)
    let off = OffscreenRect(device: device, width: w, height: h)
    renderer.shellScale = PenguinRenderer.recommendedShellScale(pixelHeight: h)
    let cam = PetGeometry.camera()
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    off.savePNG(URL(fileURLWithPath: args[3]))
    print("feet", PetGeometry.feetPoint, "head", PetGeometry.headPoint, "top", PetGeometry.headTop, "body", PetGeometry.bodyRect)

case "specrender":
    // specrender <outdir>: the Windows port's reference set (see windows/spec/README.md, "Metal reference renders").
    // states {rest, idle, walk, happy} x views {pet, front, threeQuarter, side, back}, 600x720, 4x MSAA, transparent.
    let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
    try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
    let w = 600, h = 720
    let aspect = Float(w) / Float(h)
    let off = OffscreenRect(device: device, width: w, height: h)
    let rest = makeRest(renderer)
    func r6(_ v: Float) -> Double { (Double(v) * 1e6).rounded() / 1e6 }
    func v3(_ v: SIMD3<Float>) -> [Double] { [r6(v.x), r6(v.y), r6(v.z)] }
    // Same mapping as PenguinAnimator.makeTransforms (applyPose), without blink or cross-fade.
    func specPose(_ p: PenguinPose) {
        func f(_ v: Double) -> Float { Float(v) }
        func np(_ x: PenguinNodeTransform) -> NodePose { NodePose(position: x.position, rotation: x.rotation, scale: x.scale) }
        var root = rest.root; root.position.y = f(p.rootY); root.rotation = SIMD3(f(p.rootRotX), 0, f(p.rootRotZ))
        var body = rest.body; body.scale = SIMD3(f(p.bodyScaleXZ), f(p.bodyScaleY), f(p.bodyScaleXZ))
        var head = rest.head; head.rotation = SIMD3(f(p.headRotX), f(p.headRotY), f(p.headRotZ))
        var fl = rest.flipperL; fl.rotation = SIMD3(f(p.flipperSwingL), 0, f(p.flipperOut))
        var fr = rest.flipperR; fr.rotation = SIMD3(f(p.flipperSwingR), 0, f(-p.flipperOut))
        var ftL = rest.footL
        ftL.position = SIMD3(rest.footL.position.x, rest.footL.position.y + f(p.footLiftL), rest.footL.position.z + f(p.footStrideL))
        ftL.rotation.x = f(p.footPitchL)
        var ftR = rest.footR
        ftR.position = SIMD3(rest.footR.position.x, rest.footR.position.y + f(p.footLiftR), rest.footR.position.z + f(p.footStrideR))
        ftR.rotation.x = f(p.footPitchR)
        var beak = rest.beakLower; beak.rotation.x = f(p.beakOpen)
        renderer.pose["root"] = np(root); renderer.pose["body"] = np(body); renderer.pose["head"] = np(head)
        renderer.pose["flipper_L"] = np(fl); renderer.pose["flipper_R"] = np(fr)
        renderer.pose["foot_L"] = np(ftL); renderer.pose["foot_R"] = np(ftR); renderer.pose["beak_lower"] = np(beak)
    }
    var entries: [[String: Any]] = []
    for state in ["rest", "idle", "walk", "happy"] {
        for view in ["pet", "front", "threeQuarter", "side", "back"] {
            let t: Double = state == "happy" ? 0.22 : state == "walk" ? 0.1 : 0
            renderer.pose.removeAll()
            renderer.eyeOpen = 1; renderer.happyEyes = 0
            renderer.mask = false; renderer.bend = true; renderer.shadow = true
            renderer.sprites = []; renderer.outfit = []; renderer.rootYawOffset = 0
            if state != "rest" {
                let p = PenguinPoses.pose(for: PenguinAnimationState(rawValue: state)!, at: t)
                specPose(p)
                let happy = Float(min(max(p.happyEyes, 0), 1))
                renderer.happyEyes = happy
                renderer.eyeOpen = max(0, 1 - happy)
            }
            let shell = PenguinRenderer.recommendedShellScale(pixelHeight: view == "pet" ? h * 180 / 240 : h)
            renderer.shellScale = shell
            let cam: (viewProj: float4x4, eye: SIMD3<Float>)
            var fov: Float = aspect < 0.8 ? 44 : 30, target = SIMD3<Float>(0, 1.22, 0)
            switch view {
            case "pet": cam = PetGeometry.camera(aspect: aspect); fov = PetGeometry.fovY; target = PetGeometry.cameraTarget
            case "front": cam = PenguinView.front.camera(aspect: aspect)
            case "threeQuarter": cam = PenguinView.threeQuarter.camera(aspect: aspect)
            case "side": cam = PenguinView.side.camera(aspect: aspect)
            default: cam = PenguinView.back.camera(aspect: aspect)
            }
            let cb = queue.makeCommandBuffer()!
            let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
            renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
            enc.endEncoding(); cb.commit(); cb.waitUntilCompleted()
            let name = "\(state)_\(view)_t" + String(format: "%.2f", t)
            off.savePNG(outDir.appendingPathComponent(name + ".png"))
            entries.append(["file": name + ".png", "state": state, "view": view, "t": t, "width": w, "height": h,
                            "shellScale": r6(shell),
                            "camera": ["fov": Double(fov), "eye": v3(cam.eye), "target": v3(target), "near": 0.1, "far": 100] as [String: Any],
                            "msaa": 4, "background": "transparent"])
            print(name)
        }
    }
    let json = try JSONSerialization.data(withJSONObject: ["images": entries], options: [.prettyPrinted, .sortedKeys])
    try json.write(to: outDir.appendingPathComponent("manifest.json"))

case "bench":
    let size = Int(args[2]) ?? 240
    let frames = Int(args[3]) ?? 300
    let off = Offscreen(device: device, size: size)
    let cam = PenguinView.threeQuarter.camera(aspect: 1)
    var times: [Double] = []
    // SPRITES=n: draw n demo sprites (half behind, half in front) to measure the sprite pass
    let nSprites = Int(ProcessInfo.processInfo.environment["SPRITES"] ?? "0") ?? 0
    let skinds = SpriteKind.allCases
    renderer.sprites = (0..<nSprites).map { i in
        ReactionSprite(kind: skinds[i % skinds.count], anchor: i % 2 == 0 ? .head : .root, x: Double(i % 9) * 0.25 - 1, y: Double(i % 7) * 0.3, z: 0.5, size: 0.5, rotation: Double(i) * 0.3, front: i % 2 == 0)
    }
    for _ in 0..<frames {
        animator.update(dt: 1.0 / 30)
        apply(animator.transforms, to: renderer)
        let cb = queue.makeCommandBuffer()!
        let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
        renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        times.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
    }
    let s = times.dropFirst(10).sorted()
    print(String(format: "bench %dpx frames=%d gpu median=%.3f ms p95=%.3f ms max=%.3f ms", size, frames, s[s.count / 2], s[Int(Double(s.count) * 0.95)], s.last!))

default:
    // Transparent always-on-top window, like the desktop pet panel.
    let pts = CGFloat(args.count > 2 ? Double(args[2]) ?? 240 : 240)
    final class PetView: MTKView, MTKViewDelegate {
        var r: PenguinRenderer!; var q: MTLCommandQueue!; var anim: PenguinAnimator!
        var last = CACurrentMediaTime()
        override var mouseDownCanMoveWindow: Bool { true }
        override func keyDown(with e: NSEvent) {
            switch e.charactersIgnoringModifiers {
            case "q": NSApp.terminate(nil)
            case "1": anim.setState(.idle)
            case "2": anim.setState(.walk)
            case "3": anim.setState(.happy)
            default: break
            }
        }
        override var acceptsFirstResponder: Bool { true }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            let now = CACurrentMediaTime()
            let dt = min(0.1, now - last); last = now
            anim.update(dt: dt)
            apply(anim.transforms, to: r)
            // head follows the cursor (Coucou's eye tracking, done with the head bend)
            if let w = window {
                let m = NSEvent.mouseLocation
                let c = NSPoint(x: w.frame.midX, y: w.frame.midY + w.frame.height * 0.2)
                var h = r.pose["head"]!
                h.rotation.y += Float(0.45 * tanh((m.x - c.x) / 400))
                h.rotation.x += Float(-0.25 * tanh((m.y - c.y) / 300))
                r.pose["head"] = h
            }
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
            let cam = PenguinView.front.camera(aspect: Float(view.drawableSize.width / view.drawableSize.height), distance: 7.2)
            let cb = q.makeCommandBuffer()!
            let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
            r.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
            enc.endEncoding()
            cb.present(drawable)
            cb.commit()
        }
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let win = NSWindow(contentRect: NSRect(x: 200, y: 200, width: pts, height: pts), styleMask: [.borderless], backing: .buffered, defer: false)
    win.isOpaque = false
    win.backgroundColor = .clear
    win.hasShadow = false
    win.level = .floating
    win.isMovableByWindowBackground = true
    let v = PetView(frame: win.contentLayoutRect, device: device)
    v.r = renderer; v.q = queue; v.anim = animator
    v.colorPixelFormat = .bgra8Unorm
    v.depthStencilPixelFormat = .depth32Float
    v.sampleCount = 4
    v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    v.layer?.isOpaque = false
    v.preferredFramesPerSecond = 30
    v.delegate = v
    win.contentView = v
    win.makeKeyAndOrderFront(nil)
    win.makeFirstResponder(v)
    app.activate(ignoringOtherApps: true)
    app.run()
}
