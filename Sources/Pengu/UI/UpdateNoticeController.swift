import AppKit
import Combine
import SwiftUI

/// Small bubble above the pet: "a new version is out". Shown once per version; it never installs anything itself
/// ("See update" opens About > Updates, where "Install and relaunch" stays the user's click).
@MainActor
final class UpdateNoticeController {
    static let shared = UpdateNoticeController()

    private static let announcedKey = "pengu.update.announced"
    private static let size = NSSize(width: 250, height: 104)
    private static let pad: CGFloat = 16
    private static let margin: CGFloat = 8

    private var panel: NSPanel?
    private var follow: Timer?
    private var retry: Timer?
    private var waiting: UpdateManifest?
    private var watch: AnyCancellable?

    func start() {
        watch = UpdateChecker.shared.$status.sink { [weak self] status in
            guard case .available(let m) = status else { return }
            MainActor.assumeIsolated { self?.announce(m) }
        }
    }

    private func announce(_ m: UpdateManifest) {
        guard UserDefaults.standard.string(forKey: Self.announcedKey) != m.version else { return }
        waiting = m
        guard retry == nil else { return }
        // A moment for the pet to be on screen; then keep trying while it is hidden or another card is open.
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tryShow() } }
        RunLoop.main.add(t, forMode: .common)
        retry = t
    }

    private func tryShow() {
        let pet = PetController.shared
        guard let m = waiting, pet.isVisible, pet.cardPanel != nil,
              !AgentCardController.shared.isShown, !ChatCardController.shared.isShown else { return }
        retry?.invalidate(); retry = nil; waiting = nil
        UserDefaults.standard.set(m.version, forKey: Self.announcedKey)
        show(version: m.version)
        pet.playReaction(named: "surprised")
    }

    private func show(version: String) {
        close()
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size.width + Self.pad * 2, height: Self.size.height + Self.pad * 2),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.contentView = FirstMouseHostingView(rootView: UpdateNoticeView(
            version: version, size: Self.size, pad: Self.pad,
            open: { [weak self] in self?.close(); PanelWindowController.shared.show(page: .about) },
            later: { [weak self] in self?.close() }))
        panel = p
        layout()
        p.orderFrontRegardless()
        let f = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.layout() } }
        RunLoop.main.add(f, forMode: .common)
        follow = f
    }

    private func close() {
        follow?.invalidate(); follow = nil
        panel?.orderOut(nil); panel = nil
    }

    /// Centred above the pet's head, kept on the pet's screen.
    private func layout() {
        guard let p = panel, let pet = PetController.shared.cardPanel else { return }
        let f = pet.frame
        let head = PetGeometry.windowHeadTop
        let vf = (NSScreen.screens.first { $0.frame.contains(NSPoint(x: f.midX, y: f.midY)) } ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = Self.size.width, h = Self.size.height
        let left = min(max(f.minX + head.x - w / 2, vf.minX + Self.margin), vf.maxX - Self.margin - w)
        let bottom = max(min(f.minY + head.y + 2, vf.maxY - Self.margin - h), vf.minY + Self.margin)
        let origin = NSPoint(x: (left - Self.pad).rounded(), y: (bottom - Self.pad).rounded())
        if p.frame.origin != origin { p.setFrameOrigin(origin) }
    }
}

private struct UpdateNoticeView: View {
    let version: String
    let size: NSSize
    let pad: CGFloat
    let open: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New Pengu is here!").font(.system(size: 13.5, weight: .semibold))
            Text("Version \(version) is ready to install.").font(.system(size: 12)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                CardButton(title: "See update", style: .primary, action: open)
                CardButton(title: "Later", action: later)
            }
        }
        .padding(14)
        .frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: CardTheme.corner, style: .continuous).fill(.regularMaterial)
            .shadow(color: .black.opacity(0.22), radius: 10, y: 4))
        .padding(pad)
    }
}
