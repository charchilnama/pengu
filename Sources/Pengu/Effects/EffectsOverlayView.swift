import AppKit

/// Transparent, click-through vector layer. Hidden (and never redrawn) while no effect plays.
@MainActor
final class EffectsOverlayView: NSView {
    let host: EffectsHost
    let layerKind: OverlayLayer

    init(host: EffectsHost, layer kind: OverlayLayer, frame: NSRect) {
        self.host = host
        self.layerKind = kind
        super.init(frame: frame)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = nil
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        isHidden = true
        autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func refresh() {
        let want = host.isVisible   // a scene plays or an outfit item is worn
        if isHidden == want { isHidden = !want }
        if want { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        // Soft window edge: anything reaching the border fades out instead of being cut in a hard straight line
        // (clouds, leaves, dust and the plane would otherwise look boxy).
        if let mask = edgeMask(for: bounds.size) { ctx.clip(to: bounds, mask: mask) }
        host.draw(ctx, viewSize: bounds.size, layer: layerKind)
    }

    private var maskCache: (size: CGSize, image: CGImage)?

    /// Alpha mask: 1 inside, smoothly 0 at the window border (fade width ~12 pt).
    private func edgeMask(for size: CGSize) -> CGImage? {
        if let c = maskCache, c.size == size { return c.image }
        let scale = 2.0, w = max(1, Int(size.width * scale)), h = max(1, Int(size.height * scale))
        let fade = 12.0 * scale
        guard let mctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let raw = mctx.data
        else { return nil }
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h)
        for y in 0..<h {
            let dy = min(Double(y), Double(h - 1 - y))
            for x in 0..<w {
                let d = min(dy, min(Double(x), Double(w - 1 - x))) / fade
                let t = min(1, max(0, d))
                px[y * w + x] = UInt8(255 * t * t * (3 - 2 * t))
            }
        }
        guard let out = mctx.makeImage() else { return nil }
        maskCache = (size, out)
        return out
    }
}

