import Foundation
import ServiceManagement

/// User settings shown in the Pengu panel. Backed by UserDefaults (the pet reads the same keys).
@MainActor
final class PenguSettings: ObservableObject {
    static let shared = PenguSettings()

    enum Key {
        static let sleepAfterMinutes = "pengu.sleepAfterMinutes"
        static let openPanelAtLaunch = "pengu.openPanelAtLaunch"
        static let reactionFeedback = "pengu.reactionFeedback"
    }

    private let defaults = UserDefaults.standard

    /// Minutes of quiet before Pengu falls asleep; 0 = never. Default 5.
    @Published var sleepAfterMinutes: Int {
        didSet { defaults.set(sleepAfterMinutes, forKey: Key.sleepAfterMinutes) }
    }
    @Published var openPanelAtLaunch: Bool {
        didSet { defaults.set(openPanelAtLaunch, forKey: Key.openPanelAtLaunch) }
    }

    /// Size, behaviour, effects, window and fur settings (see `PetPrefs`). Every change is saved and applied live.
    @Published var prefs: PetPrefs {
        didSet {
            let p = prefs.clamped
            if p != prefs { prefs = p; return }
            p.save(to: defaults)
            PetPrefs.current = p
            PetController.shared.prefsChanged()
        }
    }

    func reset(_ section: PetPrefs.Section) { var p = prefs; p.reset(section); prefs = p }

    static let sleepChoices: [(label: String, minutes: Int)] = [
        ("After 2 minutes", 2), ("After 5 minutes", 5), ("After 10 minutes", 10), ("After 30 minutes", 30), ("Never", 0),
    ]

    private init() {
        sleepAfterMinutes = defaults.object(forKey: Key.sleepAfterMinutes) as? Int ?? 5
        openPanelAtLaunch = defaults.bool(forKey: Key.openPanelAtLaunch)
        prefs = PetPrefs.load(from: defaults)
        PetPrefs.current = prefs
    }

    /// Same value the pet uses (read at each wake-up).
    nonisolated static func currentSleepMinutes() -> Int {
        UserDefaults.standard.object(forKey: Key.sleepAfterMinutes) as? Int ?? 5
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                PenguLog.write("launch at login failed: \(error.localizedDescription)")
            }
            objectWillChange.send()
        }
    }
}

/// Keep / change / drop notes on each reaction clip (the design review of P2), saved on this Mac.
@MainActor
final class ReactionFeedbackStore: ObservableObject {
    static let shared = ReactionFeedbackStore()

    enum Verdict: String, Codable, CaseIterable { case none, keep, change, drop }
    struct Entry: Codable, Equatable { var verdict: Verdict = .none; var note = "" }

    /// Bump when the reaction clips are redone: the previous round's ratings move to `previous` (shown as a small
    /// reminder on each card) and the current ratings start empty.
    static let roundNumber = 4
    private static let entriesKey = PenguSettings.Key.reactionFeedback
    private static let previousKey = "pengu.reactionFeedbackPrevious"
    private static let roundKey = "pengu.reactionRound"

    @Published private(set) var entries: [String: Entry]
    @Published private(set) var previous: [String: Entry]

    private init() {
        let d = UserDefaults.standard
        func load(_ key: String) -> [String: Entry] {
            guard let data = d.data(forKey: key), let e = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
            return e
        }
        var current = load(Self.entriesKey)
        var prev = load(Self.previousKey)
        if d.integer(forKey: Self.roundKey) < Self.roundNumber {
            if !current.isEmpty { prev = current }
            current = [:]
            d.set(Self.roundNumber, forKey: Self.roundKey)
            d.set(try? JSONEncoder().encode(current), forKey: Self.entriesKey)
            d.set(try? JSONEncoder().encode(prev), forKey: Self.previousKey)
        }
        entries = current
        previous = prev
    }

    func entry(_ name: String) -> Entry { entries[name] ?? Entry() }

    /// What was said about this clip in the previous round, e.g. "Change: add hearts", or nil.
    func previousText(_ name: String) -> String? {
        guard let e = previous[name], e.verdict != .none || !e.note.isEmpty else { return nil }
        let v = e.verdict == .none ? "" : e.verdict.rawValue.capitalized
        return [v, e.note].filter { !$0.isEmpty }.joined(separator: ": ")
    }

    func set(_ name: String, verdict: Verdict? = nil, note: String? = nil) {
        var e = entry(name)
        if let verdict { e.verdict = verdict }
        if let note { e.note = note }
        entries[name] = e
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.entriesKey)
        }
    }

    /// Plain text summary to paste into the chat.
    func summary() -> String {
        var lines = ["Pengu reaction feedback (round \(Self.roundNumber)):"]
        for r in ReactionCatalog.all {
            let e = entry(r.name)
            guard e.verdict != .none || !e.note.isEmpty else { continue }
            lines.append("- \(r.title) (\(r.name)): \(e.verdict.rawValue)" + (e.note.isEmpty ? "" : " — \(e.note)"))
        }
        if lines.count == 1 { lines.append("(nothing rated yet)") }
        return lines.joined(separator: "\n")
    }
}
