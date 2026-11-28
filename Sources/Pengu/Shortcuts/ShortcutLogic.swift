import Foundation

// Pure shortcut logic (Foundation only, no AppKit/Carbon): key combos, encode/decode, validation, conflicts,
// persistence under `pengu.pref.shortcut.*`, and the gating that decides whether an action may run.
// Unit tested by Tests/test-shortcuts.sh.

/// Modifier bits in Carbon's `RegisterEventHotKey` format (cmdKey, shiftKey, optionKey, controlKey).
enum ShortcutMods {
    static let command: UInt32 = 0x100
    static let shift: UInt32 = 0x200
    static let option: UInt32 = 0x800
    static let control: UInt32 = 0x1000
    static let all: UInt32 = command | shift | option | control
}

/// One key combination: a Mac virtual key code plus Carbon modifier bits. Key codes are physical keys (layout independent).
struct ShortcutCombo: Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers & ShortcutMods.all
    }

    // MARK: Encode / decode ("keyCode:modifiers", both decimal)

    var encoded: String { "\(keyCode):\(modifiers)" }

    /// Nil for anything that is not exactly two decimal numbers, a known key, and only known modifier bits.
    static func decode(_ s: String) -> ShortcutCombo? {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let k = UInt32(parts[0]), let m = UInt32(parts[1]) else { return nil }
        guard m & ~ShortcutMods.all == 0, ShortcutKeys.name(for: k) != nil else { return nil }
        return ShortcutCombo(keyCode: k, modifiers: m)
    }

    // MARK: Display

    /// "⌃⌥⇧⌘P" (macOS order: control, option, shift, command).
    var display: String {
        var s = ""
        if modifiers & ShortcutMods.control != 0 { s += "⌃" }
        if modifiers & ShortcutMods.option != 0 { s += "⌥" }
        if modifiers & ShortcutMods.shift != 0 { s += "⇧" }
        if modifiers & ShortcutMods.command != 0 { s += "⌘" }
        return s + (ShortcutKeys.name(for: keyCode) ?? "?")
    }

    /// The key equivalent string for an NSMenuItem (lowercase letters; shift goes in the modifier mask). Nil when none.
    var menuKeyEquivalent: String? { ShortcutKeys.menuEquivalent(for: keyCode) }

    // MARK: Validation

    var hasCommandOrControl: Bool { modifiers & (ShortcutMods.command | ShortcutMods.control) != 0 }

    /// First problem with this combo, or nil when it can be used.
    var problem: ShortcutProblem? {
        guard ShortcutKeys.name(for: keyCode) != nil, ShortcutKeys.isAllowed(keyCode) else { return .unsupportedKey }
        // Function keys may be used bare; everything else needs Command or Control (Option/Shift alone just type characters).
        if !ShortcutKeys.isFunctionKey(keyCode) && !hasCommandOrControl { return .needsModifier }
        if ShortcutReserved.isReserved(self) { return .reserved }
        return nil
    }
}

enum ShortcutProblem: Equatable, Sendable {
    case unsupportedKey, needsModifier, reserved
    case conflict(ShortcutAction)

    var message: String {
        switch self {
        case .unsupportedKey: return "That key can't be used."
        case .needsModifier: return "Hold Command or Control with the key."
        case .reserved: return "macOS already uses that combination."
        case .conflict(let a): return "Already used for \"\(a.title)\"."
        }
    }
}

/// Key code table for a US layout (display names only; the registered key is the physical key code).
enum ShortcutKeys {
    private static let table: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "Return",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab",
        49: "Space", 50: "`", 51: "Delete", 53: "Esc",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10",
        103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
        123: "←", 124: "→", 125: "↓", 126: "↑", 117: "Fwd Delete",
    ]
    private static let functionKeys: Set<UInt32> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
    /// Esc and Delete are the recorder's cancel / clear keys, so they cannot be shortcuts.
    private static let disallowed: Set<UInt32> = [53, 51, 117]

    static func name(for keyCode: UInt32) -> String? { table[keyCode] }
    static func isFunctionKey(_ k: UInt32) -> Bool { functionKeys.contains(k) }
    static func isAllowed(_ k: UInt32) -> Bool { table[k] != nil && !disallowed.contains(k) }

    /// NSMenuItem key equivalent for a key: the character itself, a Unicode function-key scalar, or nil.
    static func menuEquivalent(for k: UInt32) -> String? {
        guard isAllowed(k), let n = table[k] else { return nil }
        let fn: [UInt32: UInt32] = [
            122: 0xF704, 120: 0xF705, 99: 0xF706, 118: 0xF707, 96: 0xF708, 97: 0xF709, 98: 0xF70A, 100: 0xF70B,
            101: 0xF70C, 109: 0xF70D, 103: 0xF70E, 111: 0xF70F, 105: 0xF710, 107: 0xF711, 113: 0xF712, 106: 0xF713,
            64: 0xF714, 79: 0xF715, 80: 0xF716, 90: 0xF717, 123: 0xF702, 124: 0xF703, 125: 0xF701, 126: 0xF700,
        ]
        if let u = fn[k], let sc = Unicode.Scalar(u) { return String(Character(sc)) }
        switch k {
        case 36: return "\r"
        case 48: return "\t"
        case 49: return " "
        default: return n.count == 1 ? n.lowercased() : nil
        }
    }
}

/// Combos macOS (or every app) already owns. Matched on the exact modifier set.
enum ShortcutReserved {
    private static let C = ShortcutMods.command, S = ShortcutMods.shift, O = ShortcutMods.option, T = ShortcutMods.control
    private static let list: Set<ShortcutCombo> = {
        func c(_ k: UInt32, _ m: UInt32) -> ShortcutCombo { ShortcutCombo(keyCode: k, modifiers: m) }
        var s: Set<ShortcutCombo> = [
            c(12, C), c(13, C), c(4, C), c(46, C), c(0, C), c(8, C), c(9, C), c(7, C), c(6, C),   // Q W H M A C V X Z
            c(48, C), c(48, C | S),               // app switcher
            c(49, C), c(49, T), c(49, C | O), c(49, C | T),   // Spotlight, input source, Finder search, emoji
            c(53, C | O),                         // Force Quit
            c(20, C | S), c(21, C | S), c(23, C | S),   // screenshots
            c(50, C),                             // next window
            c(4, C | O), c(46, C | O),            // hide others, minimise all
            c(12, C | T), c(12, C | S),           // lock screen, log out
            c(2, C | O),                          // Dock show/hide
            c(3, C | T),                          // full screen
            c(43, C),                             // Settings (our own menu item)
        ]
        for k: UInt32 in [123, 124, 125, 126] { s.insert(c(k, T)) }   // Mission Control / Spaces
        return s
    }()
    static func isReserved(_ combo: ShortcutCombo) -> Bool { list.contains(combo) }
}

// MARK: - Actions

enum ShortcutAction: String, CaseIterable, Identifiable, Sendable {
    case toggleVisible, openChat, openPanel, approve, deny, openTerminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggleVisible: return "Show / hide Pengu"
        case .openChat: return "Chat with Pengu"
        case .openPanel: return "Open the Pengu panel"
        case .approve: return "Approve the waiting permission"
        case .deny: return "Deny the waiting permission"
        case .openTerminal: return "Open terminal for the waiting session"
        }
    }

    /// Defaults for the harmless actions; approve/deny/terminal stay off until the user records a key.
    var defaultCombo: ShortcutCombo? {
        let ct = ShortcutMods.control | ShortcutMods.option
        switch self {
        case .toggleVisible: return ShortcutCombo(keyCode: 35, modifiers: ShortcutMods.control | ShortcutMods.shift)   // ⌃⇧P (plain ⌃P is "previous command" in terminals)
        case .openChat: return ShortcutCombo(keyCode: 8, modifiers: ShortcutMods.control | ShortcutMods.shift)   // ⌃⇧C
        case .openPanel: return ShortcutCombo(keyCode: 43, modifiers: ct)       // ⌃⌥,
        case .approve, .deny, .openTerminal: return nil
        }
    }

    /// Stable Carbon hot key id (1...).
    var hotKeyID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }
    static func from(hotKeyID: UInt32) -> ShortcutAction? { allCases.first { $0.hotKeyID == hotKeyID } }

    var prefKey: String { "pengu.pref.shortcut.\(rawValue)" }
}

// MARK: - Bindings (what is assigned to what)

/// The assignment of combos to actions. No two actions share a combo; every stored combo passes validation.
struct ShortcutBindings: Equatable, Sendable {
    private(set) var combos: [ShortcutAction: ShortcutCombo] = [:]

    static var defaults: ShortcutBindings {
        var b = ShortcutBindings()
        for a in ShortcutAction.allCases { if let c = a.defaultCombo { b.combos[a] = c } }
        return b
    }

    subscript(_ a: ShortcutAction) -> ShortcutCombo? { combos[a] }

    /// The action that already holds `combo` (other than `action`).
    func conflict(for combo: ShortcutCombo, excluding action: ShortcutAction) -> ShortcutAction? {
        combos.first { $0.key != action && $0.value == combo }?.key
    }

    /// First reason `combo` cannot be given to `action` (validity first, then a duplicate).
    func problem(for combo: ShortcutCombo, action: ShortcutAction) -> ShortcutProblem? {
        if let p = combo.problem { return p }
        if let other = conflict(for: combo, excluding: action) { return .conflict(other) }
        return nil
    }

    /// Assigns; returns the problem (and changes nothing) when the combo is not usable.
    @discardableResult
    mutating func assign(_ combo: ShortcutCombo, to action: ShortcutAction) -> ShortcutProblem? {
        if let p = problem(for: combo, action: action) { return p }
        combos[action] = combo
        return nil
    }

    mutating func clear(_ action: ShortcutAction) { combos[action] = nil }
    mutating func reset() { self = .defaults }

    // MARK: Persistence: pengu.pref.shortcut.<action> = "keyCode:mods"; "none" = the user cleared it; absent = default.

    static let noneMarker = "none"

    func save(to d: UserDefaults = .standard) {
        for a in ShortcutAction.allCases {
            if let c = combos[a] { d.set(c.encoded, forKey: a.prefKey) } else { d.set(Self.noneMarker, forKey: a.prefKey) }
        }
    }

    /// Reads stored values; a damaged, invalid or duplicate entry falls back to unset (never to a clashing default).
    static func load(from d: UserDefaults = .standard) -> ShortcutBindings {
        var b = ShortcutBindings()
        for a in ShortcutAction.allCases {
            let stored = d.string(forKey: a.prefKey)
            let combo: ShortcutCombo?
            switch stored {
            case nil: combo = a.defaultCombo
            case Self.noneMarker?: combo = nil
            case let s?: combo = ShortcutCombo.decode(s)
            }
            if let combo { _ = b.assign(combo, to: a) }
        }
        return b
    }

    static func removeStored(from d: UserDefaults = .standard) {
        for a in ShortcutAction.allCases { d.removeObject(forKey: a.prefKey) }
    }
}

// MARK: - Gating

/// What the app looks like right now, as far as shortcuts care.
struct ShortcutContext: Equatable, Sendable {
    /// Id of the permission request the card shows first (nil = no permission waiting).
    var firstPermissionId: UUID?
    /// Session ids of waiting permissions / questions, oldest first.
    var permissionSessionIds: [String] = []
    var questionSessionIds: [String] = []
    var chatEnabled = true
}

enum ShortcutDecision: Equatable, Sendable {
    case run
    case ignore(String)
}

enum ShortcutGate {
    /// The session a "waiting" card belongs to: the first waiting permission's, else the first question's.
    static func waitingSessionId(_ c: ShortcutContext) -> String? { c.permissionSessionIds.first ?? c.questionSessionIds.first }

    /// Approve and deny act only while a permission is actually waiting; chat only when it is enabled;
    /// terminal only when something is waiting. Everything else always runs.
    static func decide(_ action: ShortcutAction, _ c: ShortcutContext) -> ShortcutDecision {
        switch action {
        case .toggleVisible, .openPanel: return .run
        case .openChat: return c.chatEnabled ? .run : .ignore("chat is off")
        case .approve, .deny: return c.firstPermissionId != nil ? .run : .ignore("no permission is waiting")
        case .openTerminal: return waitingSessionId(c) != nil ? .run : .ignore("nothing is waiting")
        }
    }
}
