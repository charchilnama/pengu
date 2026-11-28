import AppKit
import Carbon.HIToolbox

/// Global hotkeys through Carbon `RegisterEventHotKey` (no permission prompt). Owns the bindings, re-registers live
/// whenever they change, runs the actions, and records new keys for the panel. Pure rules live in ShortcutLogic.swift.
@MainActor
final class ShortcutManager: ObservableObject {
    static let shared = ShortcutManager()

    @Published private(set) var bindings: ShortcutBindings
    /// The action whose key is being recorded in the panel (nil = none). Hotkeys are suspended meanwhile.
    @Published private(set) var recording: ShortcutAction?
    /// Per-action note shown under the row: a recorder rejection or "in use by another app".
    @Published private(set) var notes: [ShortcutAction: String] = [:]

    private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    private var handlerInstalled = false
    private var keyMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var started = false
    private let defaults = UserDefaults.standard

    private init() { bindings = ShortcutBindings.load(from: UserDefaults.standard) }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        installHandler()
        reregister()
    }

    // MARK: Editing (live: every change re-registers at once)

    /// Gives `action` a new combo. Returns the problem and changes nothing when it is not usable.
    @discardableResult
    func set(_ combo: ShortcutCombo, for action: ShortcutAction) -> ShortcutProblem? {
        var b = bindings
        if let p = b.assign(combo, to: action) { notes[action] = p.message; return p }
        commit(b)
        notes[action] = nil
        return nil
    }

    func clear(_ action: ShortcutAction) {
        var b = bindings
        b.clear(action)
        notes[action] = nil
        commit(b)
    }

    func resetAll() {
        endRecording()
        ShortcutBindings.removeStored(from: defaults)
        notes = [:]
        commit(.defaults)
    }

    private func commit(_ b: ShortcutBindings) {
        bindings = b
        b.save(to: defaults)
        reregister()
        objectWillChange.send()
    }

    // MARK: Recording (panel key recorder)

    /// Starts listening for the next key press. Esc cancels, Delete clears, a valid combo is saved.
    func beginRecording(_ action: ShortcutAction) {
        endRecording()
        recording = action
        notes[action] = nil
        reregister()   // unregisters everything while recording, so pressing an existing combo records it instead of firing it
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let code = UInt32(event.keyCode)
            let mods = Self.carbonMods(event.modifierFlags)
            let consumed = MainActor.assumeIsolated { self.handleRecorded(code: code, mods: mods) }
            return consumed ? nil : event
        }
        // Clicking away / switching windows cancels.
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endRecording() }
        }
    }

    func endRecording() {
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        if let o = resignObserver { NotificationCenter.default.removeObserver(o); resignObserver = nil }
        guard recording != nil else { return }
        recording = nil
        reregister()
    }

    /// Returns true when the key press was consumed.
    private func handleRecorded(code: UInt32, mods: UInt32) -> Bool {
        guard let action = recording else { return false }
        if code == UInt32(kVK_Escape), mods == 0 { endRecording(); return true }
        if (code == UInt32(kVK_Delete) || code == UInt32(kVK_ForwardDelete)), mods == 0 { clear(action); endRecording(); return true }
        if set(ShortcutCombo(keyCode: code, modifiers: mods), for: action) == nil { endRecording() }
        return true   // on a rejection stay in recording mode with the note shown
    }

    nonisolated static func carbonMods(_ f: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if f.contains(.command) { m |= ShortcutMods.command }
        if f.contains(.shift) { m |= ShortcutMods.shift }
        if f.contains(.option) { m |= ShortcutMods.option }
        if f.contains(.control) { m |= ShortcutMods.control }
        return m
    }

    // MARK: Carbon registration

    private func installHandler() {
        guard !handlerInstalled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handler: EventHandlerUPP = { _, event, _ in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr, hk.signature == ShortcutManager.signature else { return OSStatus(eventNotHandledErr) }
            let id = hk.id
            Task { @MainActor in ShortcutManager.shared.fire(hotKeyID: id) }
            return noErr
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), handler, 1, &spec, nil, nil)
        if status == noErr { handlerInstalled = true } else { PenguLog.write("shortcuts: InstallEventHandler failed \(status)") }
    }

    nonisolated static let signature: OSType = 0x5047_5343   // 'PGSC'

    /// Drops every registration and registers the current bindings again (none while recording).
    private func reregister() {
        for (_, r) in refs { UnregisterEventHotKey(r) }
        refs = [:]
        guard started, handlerInstalled, recording == nil else { return }
        for action in ShortcutAction.allCases {
            guard let combo = bindings[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: action.hotKeyID)
            let st = RegisterEventHotKey(combo.keyCode, combo.modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if st == noErr, let ref {
                refs[action] = ref
                if notes[action] == "Another app already uses this combination." { notes[action] = nil }
            } else {
                PenguLog.write("shortcuts: register \(action.rawValue) \(combo.display) failed \(st)")
                notes[action] = st == OSStatus(eventHotKeyExistsErr) ? "Another app already uses this combination."
                                                                      : "Could not register this shortcut (\(st))."
            }
        }
    }

    // MARK: Running actions

    private func context() -> ShortcutContext {
        let s = SessionStore.shared
        return ShortcutContext(firstPermissionId: s.pendingPermissions.first?.id,
                               permissionSessionIds: s.pendingPermissions.map(\.sessionId),
                               questionSessionIds: s.pendingQuestions.map(\.sessionId),
                               chatEnabled: ChatPrefs.chatEnabled())
    }

    fileprivate func fire(hotKeyID: UInt32) {
        guard let action = ShortcutAction.from(hotKeyID: hotKeyID) else { return }
        run(action)
    }

    /// Runs an action if the gate allows it. Approve / deny go through `SessionStore.decide`, exactly like the card buttons.
    func run(_ action: ShortcutAction) {
        let ctx = context()
        guard ShortcutGate.decide(action, ctx) == .run else { return }
        let store = SessionStore.shared
        switch action {
        case .toggleVisible:
            let pet = PetController.shared
            pet.setVisible(!pet.isVisible)
        case .openChat:
            let pet = PetController.shared
            if !pet.isVisible { pet.setVisible(true) }   // the chat card follows the pet window
            if ChatCardController.shared.isShown { ChatCardController.shared.hide() } else {
                NSApp.activate(ignoringOtherApps: true)   // so typing goes to the chat box, not the app in front
                ChatCardController.shared.show()
            }
        case .openPanel:
            NSApp.activate(ignoringOtherApps: true)
            PanelWindowController.shared.show()
        case .approve, .deny:
            guard let id = ctx.firstPermissionId else { return }
            PenguLog.write("shortcut \(action.rawValue) -> permission \(id.uuidString.prefix(8))")
            store.decide(id, action == .approve ? .allow : .deny)
        case .openTerminal:
            if let sid = ShortcutGate.waitingSessionId(ctx) { store.jumpToTerminal(sessionId: sid) }
        }
    }

    // MARK: Menu bar

    /// Shows the action's key in a menu item (display only; the real hotkey is the Carbon one). Keeps `fallback` when unset.
    func decorate(_ item: NSMenuItem, _ action: ShortcutAction, fallback: String = "") {
        if let c = bindings[action], let key = c.menuKeyEquivalent {
            item.keyEquivalent = key
            var m: NSEvent.ModifierFlags = []
            if c.modifiers & ShortcutMods.command != 0 { m.insert(.command) }
            if c.modifiers & ShortcutMods.shift != 0 { m.insert(.shift) }
            if c.modifiers & ShortcutMods.option != 0 { m.insert(.option) }
            if c.modifiers & ShortcutMods.control != 0 { m.insert(.control) }
            item.keyEquivalentModifierMask = m
        } else {
            item.keyEquivalent = fallback
            item.keyEquivalentModifierMask = fallback.isEmpty ? [] : .command
        }
    }
}
