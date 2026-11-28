import AppKit
import Combine

/// Window content: [behind overlay] [Metal penguin] [front overlay], all 200x240 pt, all click-through (the controller
/// handles the mouse with event monitors). Both overlays share one `EffectsHost`.
@MainActor
final class PetStack: NSView {
    let petView: PetView
    let host = EffectsHost()
    private let behind: EffectsOverlayView
    private let front: EffectsOverlayView
    private var outfitSub: AnyCancellable?

    init(petView: PetView) {
        self.petView = petView
        let f = NSRect(origin: .zero, size: PetGeometry.panelSize)
        behind = EffectsOverlayView(host: host, layer: .behind, frame: f)
        front = EffectsOverlayView(host: host, layer: .front, frame: f)
        super.init(frame: f)
        petView.frame = f
        petView.autoresizingMask = [.width, .height]
        addSubview(behind); addSubview(petView); addSubview(front)
        host.onChange = { [weak self] in self?.behind.refresh(); self?.front.refresh() }
        // OUTFIT: wear the saved outfit now and follow wardrobe changes live (also the panel's preview stage)
        host.outfit.apply(OutfitStore.shared.state)
        outfitSub = NotificationCenter.default.publisher(for: .penguOutfitChanged).receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.host.outfit.apply(OutfitStore.shared.state) }
        }
        OutfitOverlayEffect.beatPulseProvider = {
            // headphone glow follows the live beat (BeatSignal); nil without a lock, then the cups glow softly
            guard MusicPrefs.beatEnabled(), BeatSignal.shared.isLive else { return nil }
            let snap = BeatSignal.shared.snapshot(), now = ProcessInfo.processInfo.systemUptime
            guard snap.confidence > 0.3, now - snap.stamp < 1.0 else { return nil }
            return OutfitLogic.beatPulse(phase: snap.phase(at: now))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // Click-through, except while a file drag is over the pet (FileDropController arms the drop overlay).
    override func hitTest(_ point: NSPoint) -> NSView? { FileDropController.shared.dropTarget }
}
