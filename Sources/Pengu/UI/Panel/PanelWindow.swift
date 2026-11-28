import AppKit
import SwiftUI

/// The Pengu panel: one window with Home, Reactions, Agents, Pet, General and About.
@MainActor
final class PanelWindowController: NSObject, NSWindowDelegate {
    static let shared = PanelWindowController()
    private var window: NSWindow?
    private let nav = PanelNavigation()

    func show(page: PanelPage? = nil) {
        if let page { nav.page = page }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Pengu"
            w.titlebarAppearsTransparent = false
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 860, height: 520)
            w.contentView = NSHostingView(rootView: PanelRoot(nav: nav))
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("PenguPanel")
            window = w
        }
        // Accessory apps need an explicit activation for a normal window to come to the front.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        PenguinStage.shared.release()   // frees the preview penguin's model and GPU memory
    }
}
