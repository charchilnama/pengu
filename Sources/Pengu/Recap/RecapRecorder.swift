import Foundation
import Combine

/// Records compact recap events (see RecapLogic.swift for the privacy contract) into a small JSON file:
/// `~/Library/Application Support/Pengu/recap.json` (0600). Capped by age (30 days) and size (30 000 events).
/// Local only: no network, no `claude`, nothing leaves this Mac.
@MainActor
final class RecapRecorder: ObservableObject {
    static let shared = RecapRecorder()

    /// Bumped on every change so open views refresh.
    @Published private(set) var revision = 0
    private(set) var events: [RecapEvent] = []

    private var ingest = RecapIngest()
    private let fileURL: URL
    private var loaded = false
    private var saveTimer: Timer?
    /// Only the real app (or an explicit file, for tests) touches disk: unit tests that compile the router stay in memory.
    private let persists: Bool

    init(fileURL: URL? = nil) {
        persists = fileURL != nil || Bundle.main.bundleIdentifier == "com.charchil.pengu"
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pengu/recap.json")
    }

    // MARK: - Recording (called from the router / store; each is one line there)

    /// A hook event from the agent router. Only the fields listed in `RecapIngest` are read.
    func noteHook(name: String, payload: [String: Any], at now: Date) {
        guard RecapPrefs.enabled() else { return }
        append(ingest.events(hook: name, payload: payload, at: now))
    }

    /// The user answered a permission card on Pengu (allow / always = approved).
    func notePermission(_ decision: PermissionDecision, sessionId: String?, at now: Date = Date()) {
        guard RecapPrefs.enabled() else { return }
        let project = sessionId.flatMap { SessionStore.shared.session($0)?.project }.flatMap(RecapIngest.sanitizeProject)
        append([RecapEvent(at: now, decision == .deny ? .permissionDenied : .permissionApproved, project: project)])
    }

    // MARK: - Reading and clearing

    func stats(_ range: RecapRange, now: Date = Date(), calendar: Calendar = .current) -> RecapStats {
        loadIfNeeded()
        return RecapBuilder.build(events: events, range: range, now: now, calendar: calendar)
    }

    var eventCount: Int { loadIfNeeded(); return events.count }

    /// "Clear recap data": empties memory and deletes the file.
    func clear() {
        events = []
        ingest = RecapIngest()
        saveTimer?.invalidate(); saveTimer = nil
        if persists { try? FileManager.default.removeItem(at: fileURL) }
        revision += 1
    }

    // MARK: - Storage

    private func append(_ new: [RecapEvent]) {
        guard !new.isEmpty else { return }
        loadIfNeeded()
        events.append(contentsOf: new)
        if events.count > RecapLimits.maxEvents + 500 { events = RecapStoreRules.pruned(events, now: Date()) }
        revision += 1
        scheduleSave()
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        if persists, let data = try? Data(contentsOf: fileURL) { events = RecapStoreRules.decode(data, now: Date()) }
    }

    private func scheduleSave() {
        guard saveTimer == nil else { return }
        let t = Timer(timeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        RunLoop.main.add(t, forMode: .common)
        saveTimer = t
    }

    func saveNow() {
        saveTimer?.invalidate(); saveTimer = nil
        events = RecapStoreRules.pruned(events, now: Date())
        guard persists, let data = RecapStoreRules.encode(events) else { return }
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try data.write(to: fileURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            PenguLog.write("recap save failed: \(error.localizedDescription)")
        }
    }
}
