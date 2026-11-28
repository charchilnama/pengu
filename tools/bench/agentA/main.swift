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
let spikeDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/Pengu-Archive/coucou-experiment/spike")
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
    func fl(_ k: String) -> Float? { args.firstIndex(of: k).flatMap { Float(args[$0 + 1]) } }
    renderer.eyeOpen = fl("--eye") ?? 1
    renderer.happyEyes = fl("--happy") ?? 0
    renderer.gaze = SIMD2(fl("--gx") ?? 0, fl("--gy") ?? 0)
    renderer.shadow = args.contains("--shadow")
    renderer.shellScale = fl("--shell") ?? 1
    if let l = fl("--lift") { var p = renderer.pose["root"] ?? NodePose(position: .zero, rotation: .zero, scale: SIMD3(1,1,1)); p.position.y = l; renderer.pose["root"] = p }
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
    let off = Offscreen(device: device, size: size)
    let cam = view.camera(aspect: 1)
    let reps = Int(fl("--reps") ?? 1)
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: off.pass())!
    renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    off.savePNG(out)
    _ = reps
    print("shot \(view.rawValue) \(size)px triangles=\(renderer.lastTriangles) drawCalls=\(renderer.lastDrawCalls) gpu=\(String(format: "%.2f", (cb.gpuEndTime - cb.gpuStartTime) * 1000)) ms")

case "bench":
    let size = Int(args[2]) ?? 240
    let frames = Int(args[3]) ?? 300
    let off = Offscreen(device: device, size: size)
    func fl(_ k: String) -> Float? { args.firstIndex(of: k).flatMap { Float(args[$0 + 1]) } }
    renderer.shadow = args.contains("--shadow"); renderer.shellScale = fl("--shell") ?? 1
    let cam = PenguinView.threeQuarter.camera(aspect: 1)
    var times: [Double] = []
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
