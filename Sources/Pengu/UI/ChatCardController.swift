import AppKit
import SwiftUI

/// Borderless panel that can take the keyboard (typing, dictation button) without activating the app.
final class ChatCardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Shows the chat card above the pet and keeps it there while the pet moves. The pet stands still while it is open
/// (see PetController's `cardOpen`).
@MainActor
final class ChatCardController {
    static let shared = ChatCardController()
    static let cardSize = CGSize(width: 360, height: 360)
    static let shadowPad: CGFloat = 16
    private static let margin: CGFloat = 8

    private var panel: ChatCardPanel?
    private weak var petPanel: NSPanel?
    private var shown = false
    private var followTimer: Timer?
    private init() {}

    var isShown: Bool { shown }

    func attach(to petPanel: NSPanel) { self.petPanel = petPanel }

    func toggle() { shown ? hide() : show() }

    func show() {
        guard ChatPrefs.chatEnabled() else { return }
        AgentCardController.shared.hide()
        let p = panel ?? makePanel()
        panel = p
        guard !shown else { p.makeKey(); return }
        shown = true
        p.alphaValue = 0
        layout()
        p.orderFrontRegardless()
        p.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.18; p.animator().alphaValue = 1 }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
        RunLoop.main.add(t, forMode: .common)
        followTimer = t
    }

    func hide() {
        guard shown else { return }
        shown = false
        ChatModel.shared.dictation.stop()
        followTimer?.invalidate(); followTimer = nil
        guard let p = panel else { return }
        if p.isKeyWindow { p.resignKey() }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak p] in
            Task { @MainActor in
                guard let self, let p, !self.shown else { return }
                p.orderOut(nil)
            }
        })
    }

    private func makePanel() -> ChatCardPanel {
        let side = Self.shadowPad * 2
        let p = ChatCardPanel(contentRect: NSRect(x: 0, y: 0, width: Self.cardSize.width + side, height: Self.cardSize.height + side),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        let root = ChatCardView(model: ChatModel.shared, dictation: ChatModel.shared.dictation) { [weak self] in self?.hide() }
        let host = FirstMouseHostingView(rootView: root)
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []
        p.contentView = host
        return p
    }

    /// Card centred above the pet's head, kept on the pet's screen.
    private func layout() {
        guard let p = panel, let pet = petPanel else { return }
        let f = pet.frame
        let head = PetGeometry.windowHeadTop
        let tipX = f.minX + head.x
        let tipY = f.minY + head.y + 2
        let c = NSPoint(x: f.midX, y: f.midY)
        let vf = (NSScreen.screens.first { $0.frame.contains(c) } ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = Self.cardSize.width, h = Self.cardSize.height, pad = Self.shadowPad
        let left = min(max(tipX - w / 2, vf.minX + Self.margin), vf.maxX - Self.margin - w)
        var bottom = min(tipY, vf.maxY - Self.margin - h)
        bottom = max(bottom, vf.minY + Self.margin)
        let origin = NSPoint(x: (left - pad).rounded(), y: (bottom - pad).rounded())
        if p.frame.origin != origin { p.setFrameOrigin(origin) }
    }
}
