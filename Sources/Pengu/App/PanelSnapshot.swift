import AppKit
import SwiftUI

/// Developer tool: `Pengu --render-panel <folder>` draws every page of the panel into PNG files and exits, without
/// starting the pet, the hook server or any window on screen (used to check the panel's look offscreen).
@MainActor
enum PanelSnapshot {
    static func renderAllIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--render-panel"), args.indices.contains(i + 1) else { return false }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        for page in PanelPage.allCases {
            let nav = PanelNavigation()
            nav.page = page
            let size = NSSize(width: 1040, height: 600)
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), styleMask: [.titled, .resizable],
                                  backing: .buffered, defer: false)
            let host = NSHostingView(rootView: PanelRoot(nav: nav).background(Color.white).environment(\.colorScheme, .light))
            window.appearance = NSAppearance(named: .aqua)
            window.contentView = host
            window.setFrame(NSRect(origin: NSPoint(x: -9000, y: -9000), size: size), display: true)
            for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            host.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try? data.write(to: dir.appendingPathComponent("panel-\(page.rawValue).png"))
                }
            }
        }
        return true
    }
}
