import AppKit
import MetalKit

/// Draws the penguin with Metal in the pet window. Each frame: brain.update(motion) -> render.
/// 30 fps awake, 10 fps asleep, paused when hidden / screen asleep or locked.
@MainActor
final class PetView: MTKView, MTKViewDelegate {
    let renderer: PenguinRenderer
    private let queue: MTLCommandQueue
    private var lastTime = CACurrentMediaTime()
    private var occlusionObserver: NSObjectProtocol?

    /// Set by the controller every poll.
    var motion = PetMotion() {
        didSet { if motion.sleeping != oldValue.sleeping { refreshPacing() } }
    }
    /// Set by the app once the brain exists.
    var brain: PetBrain?
    /// Screen asleep or locked (set by the controller).
    /// True for the desktop pet (reads the Fur quality setting); the panel stage keeps Auto.
    var usesFurSetting = false
    var suspended = false { didSet { refreshPacing() } }
    /// Panel preview only (0 for the desktop pet): extra turn of the whole penguin (rad) and the turntable speed (rad/s).
    var previewYaw: Float = 0
    var turntableSpeed: Float = 0
    private var turntableHold = 0.0
    /// Pauses the turntable for `seconds` (the user is turning the penguin by hand).
    func holdTurntable(for seconds: Double) { turntableHold = CACurrentMediaTime() + seconds }

    /// Loads the model and shaders from the app bundle (shader compiled at launch: no Metal toolchain needed to build).
    static func make() -> PetView? {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let shaderURL = Bundle.main.url(forResource: "PenguinShaders", withExtension: "metal", subdirectory: "Shaders"),
              let assets = Bundle.main.url(forResource: "penguin", withExtension: nil)
        else { PenguLog.write("pet: Metal or bundle resources unavailable"); return nil }
        do {
            let library = try device.makeLibrary(source: String(contentsOf: shaderURL, encoding: .utf8), options: nil)
            let renderer = try PenguinRenderer(device: device, library: library, assets: assets)
            return PetView(device: device, queue: queue, renderer: renderer)
        } catch {
            PenguLog.write("pet: failed to load penguin: \(error)")
            return nil
        }
    }

    private init(device: MTLDevice, queue: MTLCommandQueue, renderer: PenguinRenderer) {
        self.renderer = renderer
        self.queue = queue
        super.init(frame: CGRect(origin: .zero, size: PetGeometry.panelSize), device: device)
        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .depth32Float
        sampleCount = renderer.sampleCount
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        layer?.isOpaque = false
        delegate = self
        refreshPacing()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("not used") }

    /// Mouse handling lives in the controller (event monitors on the panel).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func refreshPacing() {
        preferredFramesPerSecond = motion.sleeping ? 10 : 30
        let visible = window?.occlusionState.contains(.visible) ?? false
        isPaused = suspended || !visible
        if !isPaused { lastTime = CACurrentMediaTime() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let o = occlusionObserver { NotificationCenter.default.removeObserver(o) }
        occlusionObserver = nil
        if let w = window {
            occlusionObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshPacing() } }
        }
        refreshPacing()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Fur detail follows the penguin's own pixel height (the window now has extra headroom for effects).
        updateFurQuality(drawableHeight: size.height)
    }

    /// Fur detail follows the penguin's own pixel height (the pet window scales with the size setting, the penguin
    /// is `referenceHeight / panelSize.height` of it) and the Fur quality setting. The panel stage stays on Auto.
    private func updateFurQuality(drawableHeight: CGFloat) {
        let px = Int(drawableHeight * PetGeometry.referenceHeight / PetGeometry.panelSize.height)
        let auto = PenguinRenderer.recommendedShellScale(pixelHeight: px)
        renderer.shellScale = usesFurSetting ? PetPrefs.current.furQuality.shellScale(auto: auto) : auto
    }

    /// Re-applies the fur quality setting (called when it changes).
    func refreshFurQuality() { updateFurQuality(drawableHeight: drawableSize.height) }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = min(0.1, now - lastTime)
        lastTime = now
        if turntableSpeed != 0 && now > turntableHold { previewYaw += turntableSpeed * Float(dt) }
        renderer.rootYawOffset = previewYaw
        brain?.update(motion: motion, dt: dt)
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cb = queue.makeCommandBuffer(),
              let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        let cam = PetGeometry.camera(aspect: Float(drawableSize.width / max(1, drawableSize.height)))
        renderer.encode(enc, viewProj: cam.viewProj, camPos: cam.eye)
        enc.endEncoding()
        cb.present(drawable)
        cb.commit()
    }
}
