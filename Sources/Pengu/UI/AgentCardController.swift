import AppKit
import Combine
import SwiftUI

/// Transparent borderless panel that can take the keyboard (Return / typing) when clicked,
/// without activating the app.
/// Shows the agent card above the pet: follows the pet, auto-opens for permissions / questions,
/// shows a finished session briefly, otherwise closes 60 s after the last activity.
/// The user can drag it away (it then stays where they put it until it closes).
@MainActor
final class AgentCardController {
    static let shared = AgentCardController()

    enum Reason { case manual, permission, question, finished, error }

    /// Shadow room around the bubble inside the panel.
    private static let sidePad: CGFloat = 20
    private static let topPad: CGFloat = 22
    private static let screenMargin: CGFloat = 8
    private static let idleClose: TimeInterval = 60
    private static let finishedClose: TimeInterval = 6

    private let store = SessionStore.shared
    private let model = AgentCardModel()
    private var panel: AgentCardPanel?
    private weak var petPanel: NSPanel?
    private var petFrame: NSRect = .zero
    private var shown = false
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var outsideMonitor: Any?
    private var closeTask: Task<Void, Never>?
    private var started = false
    /// True once the user dragged the card: it stops following the pet until it is closed.
    private var detached = false
    /// True while the card is open only because a permission / question arrived (it closes itself once answered).
    private var autoOpened = false
    private var answeredCloseTask: Task<Void, Never>?

    private init() {
        model.onCollapse = { [weak self] in self?.hide() }
    }

    var isShown: Bool { shown }

    // MARK: Public API

    func attach(to petPanel: NSPanel) {
        self.petPanel = petPanel
        petFrame = petPanel.frame
        startObserving()
    }

    /// True for the pet whose panel the card follows (the primary's until a session on another screen needs attention).
    func follows(_ panel: NSPanel) -> Bool {
        // The followed pet's window can be gone (its screen was removed): fall back to the primary pet only, or every
        // pet would move the card and it would jump between screens.
        if petPanel == nil { petPanel = PetController.shared.cardPanel }
        return petPanel === panel
    }

    private func retarget(toSession id: String) {
        guard !shown, let s = store.session(id) else { return }
        retarget(toDisplay: SessionScreens.displayID(for: s))
    }

    /// Moves the card to the pet on the screen the event's session is on (a card already open is left where it is).
    private func retarget(toDisplay id: CGDirectDisplayID?) {
        guard !shown, let id, let pet = PetController.shared.pet(onDisplay: id), let p = pet.cardPanel else { return }
        attach(to: p)
    }

    func toggle() {
        if shown { hide() } else { show(reason: .manual) }
    }

    func show(reason: Reason) {
        startObserving()
        answeredCloseTask?.cancel()
        autoOpened = (reason == .permission || reason == .question) && (!shown || autoOpened)
        switch reason {
        case .manual:
            model.finishedSessionId = nil
            model.nav = .overview
            model.pendingFocus = false      // by hand: the Agents window; waiting requests are one tap away
            model.focusSessionId = nil
        case .permission, .question:
            model.finishedSessionId = nil
            model.pendingFocus = true
            model.focusSessionId = nil
        case .finished, .error:
            break
        }
        let p = panel ?? makePanel()
        panel = p
        if !shown {
            shown = true
            p.alphaValue = 0
            layout()
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                p.animator().alphaValue = 1
            }
            installOutsideMonitor()
        }
        scheduleClose(reason == .finished ? Self.finishedClose : Self.idleClose)
    }

    func hide() {
        guard shown else { return }
        shown = false
        autoOpened = false
        answeredCloseTask?.cancel()
        closeTask?.cancel()
        closeTask = nil
        if let m = outsideMonitor { NSEvent.removeMonitor(m); outsideMonitor = nil }
        model.finishedSessionId = nil
        detached = false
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

    /// Call on every pet poll so the card follows the pet. `petFrame` is the pet panel frame in screen coordinates.
    func update(petFrame: NSRect) {
        self.petFrame = petFrame
        guard shown else { return }
        layout()
    }

    // MARK: Observing

    private func startObserving() {
        guard !started else { return }
        started = true

        store.$pendingPermissions
            .sink { [weak self] list in
                guard let self else { return }
                if let last = list.last {
                    self.retarget(toSession: last.sessionId)
                    self.show(reason: .permission)
                }
            }
            .store(in: &cancellables)
        store.$pendingQuestions
            .sink { [weak self] list in
                guard let self else { return }
                if let last = list.last {
                    self.retarget(toSession: last.sessionId)
                    self.show(reason: .question)
                }
            }
            .store(in: &cancellables)
        // Any change in the store counts as activity while the card is open.
        // Answered the last waiting request: a card that opened by itself closes by itself (it should not turn into
        // the overview and stay on screen). Opened by hand, pinned, or showing a finished session: left alone.
        store.$pendingPermissions.combineLatest(store.$pendingQuestions)
            .map { $0.isEmpty && $1.isEmpty }
            .removeDuplicates()
            .sink { [weak self] allClear in
                guard let self, allClear, self.shown, self.autoOpened else { return }
                self.answeredCloseTask?.cancel()
                self.answeredCloseTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    guard !Task.isCancelled, let self else { return }
                    if self.shown, self.autoOpened, !self.model.pinned, !self.hasPending { self.hide() }
                }
            }
            .store(in: &cancellables)
        store.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.shown, self.model.finishedSessionId == nil else { return }
                    self.scheduleClose(Self.idleClose)
                }
            }
            .store(in: &cancellables)
        model.$bubbleSize
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in self?.layout() }
            }
            .store(in: &cancellables)

        let o = NotificationCenter.default.addObserver(forName: .penguAgentAttention, object: nil, queue: .main) { [weak self] note in
            let phase = (note.userInfo?["phase"] as? String).flatMap(SessionPhase.init(rawValue:))
            let screen = (note.userInfo?["screen"] as? UInt32).map { CGDirectDisplayID($0) }
            Task { @MainActor in
                if phase == .finished || phase == .waitingPermission || phase == .waitingAnswer { self?.retarget(toDisplay: screen) }
                self?.handleAttention(phase)
            }
        }
        observers.append(o)
    }

    private func handleAttention(_ phase: SessionPhase?) {
        switch phase {
        case .finished:
            guard store.pendingPermissions.isEmpty, store.pendingQuestions.isEmpty else { return }
            let newest = store.sessions.filter { $0.phase == .finished }.max { $0.updatedAt < $1.updatedAt }
            guard let s = newest else { return }
            model.finishedSessionId = s.id
            show(reason: .finished)
        case .error:
            guard store.pendingPermissions.isEmpty, store.pendingQuestions.isEmpty else { return }
            model.finishedSessionId = nil
            model.nav = .overview
            show(reason: .error)
        case .waitingPermission:
            show(reason: .permission)
        case .waitingAnswer:
            show(reason: .question)
        default:
            break
        }
    }

    private var hasPending: Bool { !store.pendingPermissions.isEmpty || !store.pendingQuestions.isEmpty }

    private func scheduleClose(_ after: TimeInterval) {
        closeTask?.cancel()
        closeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // Stays open until answered; the pin keeps it open too.
            if self.hasPending || self.model.pinned {
                self.scheduleClose(Self.idleClose)
                return
            }
            self.hide()
        }
    }

    private func installOutsideMonitor() {
        guard outsideMonitor == nil else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let loc = NSEvent.mouseLocation
            Task { @MainActor in
                guard let self, self.shown, !self.model.pinned, !self.hasPending else { return }
                // A click on the pet itself is handled by `toggle()`.
                if self.petFrame.contains(loc) { return }
                self.hide()
            }
        }
    }

    // MARK: Panel

    private func makePanel() -> AgentCardPanel {
        let p = AgentCardPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.isMovable = true
        p.isMovableByWindowBackground = false   // AgentCardPanel drags the card itself and posts .penguCardUserDrag
        let dragged = NotificationCenter.default.addObserver(forName: .penguCardUserDrag, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.detached = true }   // the user dragged the card: leave it where they put it
        }
        observers.append(dragged)
        let root = AgentCardRoot(store: store, model: model)
            .padding(.horizontal, Self.sidePad)
            .padding(.top, Self.topPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            // Nearly invisible (about 3/255) fill over the whole panel: fully transparent pixels let mouse events
            // fall through to the window behind (a drag that starts a few points outside the visible card would
            // select terminal text). With this, the whole panel rectangle belongs to the card.
            .background(Color.black.opacity(0.012))
        let host = FirstMouseHostingView(rootView: root)
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []          // SwiftUI must not resize/move the window: layout() owns the frame
        p.contentView = host
        return p
    }

    private func layout() {
        guard let p = panel else { return }
        let bubble = model.bubbleSize
        let vfCap = screenFrame(for: detached ? p.frame : petFrame)
        let cap = max(200, vfCap.height - Self.screenMargin * 2 - Self.topPad)
        if abs(model.heightCap - cap) > 0.5 { model.heightCap = cap }
        guard bubble.width > 0, bubble.height > 0 else { return }
        let size = NSSize(width: bubble.width + Self.sidePad * 2, height: bubble.height + Self.topPad)

        if detached {
            // Keep the user's position (the top edge stays put if the card grows), but never off screen.
            let vf = screenFrame(for: p.frame)
            let m = Self.screenMargin
            var o = p.frame.origin
            let top = p.frame.maxY
            o.y = top - size.height
            o.x = min(max(o.x, vf.minX + m - Self.sidePad), vf.maxX - m - size.width + Self.sidePad)
            o.y = min(max(o.y, vf.minY + m), vf.maxY - m - size.height)
            if p.frame.origin != o || p.frame.size != size { p.setFrame(NSRect(origin: o, size: size), display: true) }
            return
        }

        // Tail tip: just above the pet's head.
        let head = PetGeometry.windowHeadTop
        let tipX = petFrame.minX + head.x
        let tipY = petFrame.minY + head.y + 2
        let vf = screenFrame(for: petFrame)
        let m = Self.screenMargin

        var cardLeft = tipX - bubble.width / 2
        cardLeft = min(max(cardLeft, vf.minX + m), vf.maxX - m - bubble.width)
        var originY = tipY
        // Keep the card on screen even when the pet is near the top.
        originY = min(originY, vf.maxY - m - bubble.height)
        originY = max(originY, vf.minY + m)

        let origin = NSPoint(x: (cardLeft - Self.sidePad).rounded(), y: originY.rounded())
        if p.frame.origin != origin || p.frame.size != size {
            p.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        let tail = tipX - cardLeft
        if abs(model.tailX - tail) > 0.5 { model.tailX = tail }
    }

    private func screenFrame(for frame: NSRect) -> NSRect {
        let c = NSPoint(x: frame.midX, y: frame.midY)
        let s = NSScreen.screens.first { $0.frame.contains(c) } ?? NSScreen.main ?? NSScreen.screens.first
        return s?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
