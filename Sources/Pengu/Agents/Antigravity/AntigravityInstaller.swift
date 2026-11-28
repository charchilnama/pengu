import Foundation

// Installs / updates / removes Pengu's agy (Google Antigravity CLI) hooks in
// ~/.gemini/config/hooks.json. Same flow as HookInstaller:
//   preview(_:) -> user reads it -> apply(_:) writes, with a dated backup, and refuses if
//   hooks.json changed since the preview.
// Foundation only, no file access outside the injected URLs, so tests run on temp dirs.
// Reuses ClaudeSettingsFile (read / backup / atomic write) and HookInstaller's diff, serialiser
// and stable-helper copy: the helper binary is the same `pengu-hook`.

struct AntigravityInstaller: Sendable {

    typealias Action = HookInstaller.Action
    typealias Status = HookInstaller.Status
    typealias DiffLine = HookInstaller.DiffLine
    typealias Row = AntigravityHooksFile.Row

    struct Report: Sendable, Equatable {
        var status: Status
        /// Coucou's agy hooks (commands with "NotchBuddy" / "coucou") are present. Never modified.
        var coucouPresent: Bool
        var hooksFileExists: Bool
        /// Pengu's entry exists but has "enabled": false, so agy ignores it.
        var disabled: Bool
        /// The installed PreToolUse hook gates permission-needing tools on the Pengu card.
        var approvalsEnabled: Bool
        /// Other hooks files agy reads (the legacy ~/.gemini/antigravity-cli/hooks.json) that ALSO carry a pengu-hook
        /// command, so it would fire twice. Read only. Workspace `<ws>/.agents/hooks.json` files are not scanned.
        var duplicateSources: [String] = []
    }

    struct Preview: Sendable {
        let action: Action
        let mergedText: String
        let beforeText: String
        let diff: [DiffLine]
        let hasChanges: Bool
        let willCreateFile: Bool
        fileprivate let data: Data
        fileprivate let original: Data?
    }

    struct ApplyResult: Sendable {
        let backup: URL?
        let createdFile: Bool
    }

    /// ~/.gemini/config/hooks.json (or a temp file in tests).
    let hooksURL: URL
    /// ~/Library/Application Support/Pengu/bin/pengu-hook : the path written into hooks.json.
    let stableHelperURL: URL
    /// Pengu.app/Contents/MacOS/pengu-hook : the source of the stable copy.
    let bundledHelperURL: URL
    /// Opt-in: PreToolUse waits for Allow / Deny on the Pengu card for the gated tools
    /// (AntigravityAdapter.gatedTools). Off = watch only; agy keeps its own prompt.
    let approvals: Bool
    /// Claude settings.json + Codex hooks.json: the helper copy is removed on uninstall only if none still use it.
    let otherAgentFiles: [URL]
    /// Other user-level agy hooks files (read only, duplicate detection).
    let extraHookFiles: [URL]

    static let agentArgument = "antigravity"

    init(hooksURL: URL, stableHelperURL: URL, bundledHelperURL: URL, approvals: Bool = false,
         otherAgentFiles: [URL] = [], extraHookFiles: [URL] = []) {
        self.otherAgentFiles = otherAgentFiles
        self.extraHookFiles = extraHookFiles
        self.hooksURL = hooksURL
        self.stableHelperURL = stableHelperURL
        self.bundledHelperURL = bundledHelperURL
        self.approvals = approvals
    }

    /// The real locations. Only the UI creates this, and only acts on a click.
    static func standard(approvals: Bool = false) -> AntigravityInstaller {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let std = HookInstaller.standard()
        return AntigravityInstaller(
            hooksURL: home.appendingPathComponent(".gemini/config/hooks.json"),
            stableHelperURL: std.stableHelperURL, bundledHelperURL: std.bundledHelperURL,
            approvals: approvals,
            otherAgentFiles: HelperCleanup.standardOtherFiles(
                environment: ProcessInfo.processInfo.environment, home: home, excluding: "antigravity"),
            extraHookFiles: [home.appendingPathComponent(".gemini/antigravity-cli/hooks.json")])
    }

    // MARK: - Expected hooks

    var quotedHelper: String {
        "\"" + stableHelperURL.path.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// `"<helper>" --agent antigravity [--approve] <Event>`: the event name is also on the command
    /// line so the helper still works if a payload lacks `hookEventName`.
    func command(for event: String) -> String {
        let gate = (approvals && event == "PreToolUse") ? " --approve" : ""
        return "\(quotedHelper) --agent \(Self.agentArgument)\(gate) \(event)"
    }

    func expectedRows() -> [Row] {
        let hook = AntigravityHooksFile.hookName
        func row(_ event: String, matcher: String? = nil, timeout: Int = 10) -> Row {
            Row(hook: hook, event: event, matcher: matcher, command: command(for: event), timeout: timeout)
        }
        return [
            row("SessionStart"),
            row("PreInvocation"),
            row("PreToolUse", matcher: "*", timeout: approvals ? HookTimeouts.agyApprovalAgent : HookTimeouts.eventAgent),
            row("PostToolUse", matcher: "*"),
            row("Stop"),
        ]
    }

    func status(of root: [String: Any]) -> Status {
        let found = AntigravityHooksFile.penguRows(in: root)
        if found.isEmpty { return .notConnected }
        func key(_ r: Row) -> String { "\(r.hook)|\(r.event)|\(r.matcher ?? "")|\(r.command)|\(r.timeout)" }
        return found.map(key).sorted() == expectedRows().map(key).sorted() ? .connected : .needsUpdate
    }

    // MARK: - Public API

    /// Read-only status. A hooks.json that cannot be read or parsed throws.
    func report() throws -> Report {
        let snap = try ClaudeSettingsFile.read(at: hooksURL)
        let found = AntigravityHooksFile.penguRows(in: snap.object)
        return Report(status: status(of: snap.object),
                      coucouPresent: AntigravityHooksFile.coucouPresent(in: snap.object),
                      hooksFileExists: snap.bytes != nil,
                      disabled: AntigravityHooksFile.penguDisabled(in: snap.object),
                      approvalsEnabled: found.contains { $0.event == "PreToolUse" && $0.command.contains(" --approve ") },
                      duplicateSources: extraHookFiles
                        .filter { $0.standardizedFileURL != hooksURL.standardizedFileURL
                                  && HelperCleanup.read($0)?.contains(HookInstaller.marker) == true }
                        .map(\.path))
    }

    /// Computes what would be written. Writes nothing.
    func preview(_ action: Action) throws -> Preview {
        let name = hooksURL.lastPathComponent
        let snap = try ClaudeSettingsFile.read(at: hooksURL)
        let next = action == .install
            ? try AntigravityHooksFile.merged(snap.object, rows: expectedRows(), name: name)
            : try AntigravityHooksFile.removed(snap.object, name: name)
        let data = try HookInstaller.serialize(next)
        let before = snap.bytes == nil ? "" : String(decoding: try HookInstaller.serialize(snap.object), as: UTF8.self)
        let after = String(decoding: data, as: UTF8.self)
        let unchanged = (snap.bytes != nil || action == .uninstall) && before == after
        return Preview(action: action, mergedText: after, beforeText: before,
                       diff: HookInstaller.diff(before: before, after: after),
                       hasChanges: !unchanged && !(snap.bytes == nil && action == .uninstall),
                       willCreateFile: snap.bytes == nil && action == .install, data: data, original: snap.bytes)
    }

    /// Writes a previewed change. Backup first; refuses if hooks.json changed since `preview`.
    @discardableResult
    func apply(_ preview: Preview) throws -> ApplyResult {
        guard preview.hasChanges else {
            if preview.action == .uninstall { cleanupHelper() }
            return ApplyResult(backup: nil, createdFile: false)
        }
        if preview.action == .install { try helperInstaller.installHelperCopy(force: true) }
        let backup = try ClaudeSettingsFile.write(preview.data, to: hooksURL, expecting: preview.original)
        if preview.action == .uninstall { cleanupHelper() }
        return ApplyResult(backup: backup, createdFile: preview.original == nil)
    }

    /// After a successful uninstall: removes the shared helper copy when no agent file still references it.
    @discardableResult
    func cleanupHelper() -> HelperCleanup.Outcome {
        HelperCleanup.run(helper: stableHelperURL, agentFiles: [hooksURL] + otherAgentFiles)
    }

    /// The shared helper copy logic lives in HookInstaller (settingsURL unused there).
    private var helperInstaller: HookInstaller {
        HookInstaller(settingsURL: hooksURL, stableHelperURL: stableHelperURL, bundledHelperURL: bundledHelperURL)
    }
}
