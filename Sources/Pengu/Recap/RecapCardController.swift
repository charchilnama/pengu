import AppKit
import SwiftUI

/// Shows the small recap card above the pet: automatically once a day (first interaction from 18:00 local, when
/// something finished today) or from the menu item "Today's recap". Closes by itself after a while.
@MainActor
final class RecapCardController {
    static let shared = RecapCardController()
    static let cardSize = CGSize(width: 300, height: 150)
    static let shadowPad: CGFloat = 16
    private static let margin: CGFloat = 8
    private static let autoHide: TimeInterval = 20

    private var panel: NSPanel?
    private weak var petPanel: NSPanel?
    private var shown = false
    private var followTimer: Timer?
    private var hideTimer: Timer?
    private init() {}

    func attach(to petPanel: NSPanel) { self.petPanel = petPanel }

    /// Called when the user pokes or picks up Pengu. Shows the card at most once per local day.
    func petInteracted() {
        let d = UserDefaults.standard
        let cal = Calendar.current, now = Date()
        let s = RecapRecorder.shared.stats(.today, now: now, calendar: cal)
        guard !shown, !AgentCardController.shared.isShown, !ChatCardController.shared.isShown,
              RecapCardPolicy.shouldShow(now: now, calendar: cal, enabled: RecapPrefs.enabled(d), dailyCard: RecapPrefs.dailyCard(d),
                                         lastShownDay: d.string(forKey: RecapPrefs.lastCardDayKey), tasksToday: s.tasks)
        else { return }
        d.set(RecapCardPolicy.dayKey(now, calendar: cal), forKey: RecapPrefs.lastCardDayKey)
        present(s, celebrate: true)
    }

    /// Menu item "Today's recap": always shows (also when there is nothing yet), no celebration unless it was a big day.
    func showFromMenu() {
        guard RecapPrefs.enabled() else { return }
        present(RecapRecorder.shared.stats(.today), celebrate: true)
    }

    func hide() {
        guard shown else { return }
        shown = false
        followTimer?.invalidate(); followTimer = nil
        hideTimer?.invalidate(); hideTimer = nil
        guard let p = panel else { return }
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

    private func present(_ stats: RecapStats, celebrate: Bool) {
        guard petPanel != nil else { return }
        let p = panel ?? makePanel()
        panel = p
        p.contentView = FirstMouseHostingView(rootView: RecapCardView(stats: stats) { [weak self] in self?.hide() })
        if celebrate, let clip = RecapCardPolicy.reactionClip(stats) { PetController.shared.playReaction(named: clip) }
        shown = true
        p.alphaValue = 0
        layout()
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.18; p.animator().alphaValue = 1 }
        followTimer?.invalidate(); hideTimer?.invalidate()
        let f = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.layout() } }
        RunLoop.main.add(f, forMode: .common)
        followTimer = f
        let h = Timer(timeInterval: Self.autoHide, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.hide() } }
        RunLoop.main.add(h, forMode: .common)
        hideTimer = h
    }

    private func makePanel() -> NSPanel {
        let side = Self.shadowPad * 2
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.cardSize.width + side, height: Self.cardSize.height + side),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        return p
    }

    /// Centred above the pet's head, kept on the pet's screen (same placement as the chat card).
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
