// Portions adapted from Coucou (MIT, © Louis Raillé)
import Foundation

// Installs / updates / removes Pengu's Claude Code hooks in ~/.claude/settings.json.
// Foundation only, no file access outside the injected URLs, so tests run on temp dirs.
//
// Flow (the UI enforces it): preview(_:) -> user reads it -> apply(_:) writes, with a dated
// backup, and refuses if settings.json changed since the preview.

struct HookInstaller: Sendable {

    enum Action: Sendable { case install, uninstall }

    enum Status: String, Sendable { case notConnected, connected, needsUpdate }

    struct Report: Sendable, Equatable {
        var status: Status
        /// Coucou's hooks (commands with "NotchBuddy" / "coucou") are present. Never modified.
        var coucouPresent: Bool
        var settingsExists: Bool
    }

    struct Preview: Sendable {
        let action: Action
        /// Full merged settings.json that would be written.
        let mergedText: String
        /// settings.json as it is now (normalised), or "" when absent.
        let beforeText: String
        /// +/- lines with a little context.
        let diff: [DiffLine]
        let hasChanges: Bool
        let willCreateFile: Bool
        fileprivate let data: Data
        fileprivate let original: Data?
    }

    struct DiffLine: Sendable, Equatable, Identifiable {
        enum Kind: Sendable { case same, added, removed, gap }
        let id: Int
        let kind: Kind
        let text: String
    }

    struct ApplyResult: Sendable {
        let backup: URL?
        let createdFile: Bool
    }

    enum Failure: LocalizedError, Equatable {
        case helperMissing(String)
        case helperCopyFailed(String)

        var errorDescription: String? {
            switch self {
            case .helperMissing(let p): return "The Pengu hook helper was not found at \(p). Nothing was written."
            case .helperCopyFailed(let p): return "Could not copy the hook helper to \(p). Nothing was written."
            }
        }
    }

    let settingsURL: URL
    /// ~/Library/Application Support/Pengu/bin/pengu-hook : the path written into settings.json.
    let stableHelperURL: URL
    /// Pengu.app/Contents/MacOS/pengu-hook : the source of the stable copy.
    let bundledHelperURL: URL

    /// The other agents' hook files that may still reference the shared helper (see HelperCleanup).
    let otherAgentFiles: [URL]

    static let marker = "pengu-hook"

    init(settingsURL: URL, stableHelperURL: URL, bundledHelperURL: URL, otherAgentFiles: [URL] = []) {
        self.settingsURL = settingsURL
        self.stableHelperURL = stableHelperURL
        self.bundledHelperURL = bundledHelperURL
        self.otherAgentFiles = otherAgentFiles
    }

    /// Claude Code's config folder: `$CLAUDE_CONFIG_DIR` when set and non-empty, else ~/.claude.
    /// A GUI app does not inherit the shell's environment, so the variable only applies when Pengu itself
    /// was launched with it (e.g. `CLAUDE_CONFIG_DIR=... open -a Pengu`); otherwise ~/.claude is used.
    /// The setup window shows the resulting settings.json path, so a mismatch is visible.
    static func claudeConfigDir(environment: [String: String] = ProcessInfo.processInfo.environment,
                                home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let v = environment["CLAUDE_CONFIG_DIR"], !v.trimmingCharacters(in: .whitespaces).isEmpty {
            let expanded = (v as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return home.appendingPathComponent(".claude", isDirectory: true)
    }

    /// The real locations. Only the UI creates this, and only acts on a click.
    /// `otherAgentFiles` (Codex hooks.json, Antigravity hooks.json) decide whether the helper copy may be removed on uninstall.
    static func standard(environment: [String: String] = ProcessInfo.processInfo.environment,
                         home: URL = FileManager.default.homeDirectoryForCurrentUser) -> HookInstaller {
        let bundled = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("pengu-hook")
            ?? Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/pengu-hook")
        return HookInstaller(
            settingsURL: claudeConfigDir(environment: environment, home: home).appendingPathComponent("settings.json"),
            stableHelperURL: home.appendingPathComponent("Library/Application Support/Pengu/bin/pengu-hook"),
            bundledHelperURL: bundled,
            otherAgentFiles: HelperCleanup.standardOtherFiles(environment: environment, home: home, excluding: "claude"))
    }

    // MARK: - Expected hooks

    /// (event, matcher, command, timeout) rows Pengu installs.
    struct Row: Equatable, Sendable {
        let event: String
        let matcher: String?
        let command: String
        let timeout: Int
    }

    static let events: [(String, Int)] = [
        ("SessionStart", 10), ("SessionEnd", 10), ("UserPromptSubmit", 10),
        ("PreToolUse", 10), ("PostToolUse", 10), ("PostToolUseFailure", 10),
        ("PermissionRequest", HookTimeouts.agentPermission),
        ("Notification", 10), ("Stop", 10), ("StopFailure", 10),
        ("SubagentStart", 10), ("SubagentStop", 10),
    ]

    var quotedCommand: String {
        "\"" + stableHelperURL.path.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    func expectedRows() -> [Row] {
        let cmd = quotedCommand
        var rows = Self.events.map { Row(event: $0.0, matcher: nil, command: cmd, timeout: $0.1) }
        rows.append(Row(event: "PreToolUse", matcher: "AskUserQuestion", command: "\(cmd) --ask", timeout: HookTimeouts.agentQuestion))
        return rows
    }

    // MARK: - Pure transforms on a parsed settings object

    private static func isPengu(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String)?.contains(marker) == true
    }

    static func isCoucou(_ hook: [String: Any]) -> Bool {
        guard let c = hook["command"] as? String else { return false }
        return c.contains("NotchBuddy") || c.contains("coucou")
    }

    /// Removes only hook entries whose command contains "pengu-hook". A group left empty goes too.
    /// Everything else (other hooks, other groups, other keys) is untouched.
    static func stripPengu(from hooks: [String: Any], name: String) throws -> (hooks: [String: Any], removed: Int) {
        var out = hooks
        var removed = 0
        for event in hooks.keys {
            let groups = try ClaudeSettingsFile.hookGroups(in: hooks, event: event, name: name)
            var kept: [[String: Any]] = []
            for var group in groups {
                guard let list = group["hooks"] as? [[String: Any]] else { kept.append(group); continue }
                let rest = list.filter { !isPengu($0) }
                removed += list.count - rest.count
                if rest.count == list.count { kept.append(group); continue }
                if rest.isEmpty { continue }
                group["hooks"] = rest
                kept.append(group)
            }
            if kept.isEmpty { out.removeValue(forKey: event) } else { out[event] = kept }
        }
        return (out, removed)
    }

    func merged(_ settings: [String: Any]) throws -> [String: Any] {
        var settings = settings
        let name = settingsURL.lastPathComponent
        let existing = try ClaudeSettingsFile.hooks(in: settings, name: name)
        var hooks = try Self.stripPengu(from: existing, name: name).hooks
        let cmd = quotedCommand
        for (event, timeout) in Self.events {
            var groups = try ClaudeSettingsFile.hookGroups(in: hooks, event: event, name: name)
            groups.append(["hooks": [["type": "command", "command": cmd, "timeout": timeout] as [String: Any]]])
            hooks[event] = groups
        }
        var pre = try ClaudeSettingsFile.hookGroups(in: hooks, event: "PreToolUse", name: name)
        pre.append([
            "matcher": "AskUserQuestion",
            "hooks": [["type": "command", "command": "\(cmd) --ask", "timeout": 130] as [String: Any]],
        ])
        hooks["PreToolUse"] = pre
        settings["hooks"] = hooks
        return settings
    }

    func removed(_ settings: [String: Any]) throws -> [String: Any] {
        var settings = settings
        guard settings["hooks"] != nil else { return settings }
        let existing = try ClaudeSettingsFile.hooks(in: settings, name: settingsURL.lastPathComponent)
        let result = try Self.stripPengu(from: existing, name: settingsURL.lastPathComponent)
        guard result.removed > 0 else { return settings }
        if result.hooks.isEmpty { settings.removeValue(forKey: "hooks") } else { settings["hooks"] = result.hooks }
        return settings
    }

    /// Flattened (event, matcher, command, timeout) of every Pengu entry in the settings.
    static func penguRows(in settings: [String: Any]) -> [Row] {
        guard let hooks = settings["hooks"] as? [String: Any] else { return [] }
        var rows: [Row] = []
        for (event, value) in hooks {
            for group in (value as? [[String: Any]]) ?? [] {
                for hook in (group["hooks"] as? [[String: Any]]) ?? [] where isPengu(hook) {
                    let t = (hook["timeout"] as? NSNumber)?.intValue ?? -1
                    rows.append(Row(event: event, matcher: group["matcher"] as? String,
                                    command: hook["command"] as? String ?? "", timeout: t))
                }
            }
        }
        return rows
    }

    static func coucouPresent(in settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        for (_, value) in hooks {
            for group in (value as? [[String: Any]]) ?? [] {
                if ((group["hooks"] as? [[String: Any]]) ?? []).contains(where: isCoucou) { return true }
            }
        }
        return false
    }

    func status(of settings: [String: Any]) -> Status {
        let found = Self.penguRows(in: settings)
        if found.isEmpty { return .notConnected }
        let expected = expectedRows()
        func key(_ r: Row) -> String { "\(r.event)|\(r.matcher ?? "")|\(r.command)|\(r.timeout)" }
        let a = found.map(key).sorted(), b = expected.map(key).sorted()
        return a == b ? .connected : .needsUpdate
    }

    // MARK: - Public API

    /// Read-only status. A settings file that cannot be read or parsed throws.
    func report() throws -> Report {
        let snap = try ClaudeSettingsFile.read(at: settingsURL)
        return Report(status: status(of: snap.object),
                      coucouPresent: Self.coucouPresent(in: snap.object),
                      settingsExists: snap.bytes != nil)
    }

    /// Computes what would be written. Writes nothing.
    func preview(_ action: Action) throws -> Preview {
        let snap = try ClaudeSettingsFile.read(at: settingsURL)
        let next = action == .install ? try merged(snap.object) : try removed(snap.object)
        let data = try Self.serialize(next)
        let before = snap.bytes == nil ? "" : String(decoding: try Self.serialize(snap.object), as: UTF8.self)
        let after = String(decoding: data, as: UTF8.self)
        let unchanged = (snap.bytes != nil || action == .uninstall) && before == after
        let willCreate = snap.bytes == nil && action == .install
        // Uninstall with no file: nothing to do.
        return Preview(action: action, mergedText: after, beforeText: before,
                       diff: Self.diff(before: before, after: after),
                       hasChanges: !unchanged && !(snap.bytes == nil && action == .uninstall),
                       willCreateFile: willCreate, data: data, original: snap.bytes)
    }

    /// Writes a previewed change. Backup first; refuses if settings.json changed since `preview`.
    @discardableResult
    func apply(_ preview: Preview) throws -> ApplyResult {
        guard preview.hasChanges else {
            if preview.action == .uninstall { cleanupHelper() }
            return ApplyResult(backup: nil, createdFile: false)
        }
        if preview.action == .install { try installHelperCopy(force: true) }
        let backup = try ClaudeSettingsFile.write(preview.data, to: settingsURL, expecting: preview.original)
        if preview.action == .uninstall { cleanupHelper() }
        return ApplyResult(backup: backup, createdFile: preview.original == nil)
    }

    /// After a successful uninstall: removes the helper copy when no agent file still references it.
    @discardableResult
    func cleanupHelper() -> HelperCleanup.Outcome {
        HelperCleanup.run(helper: stableHelperURL, agentFiles: [settingsURL] + otherAgentFiles)
    }

    // MARK: - Helper copy

    /// Copies the bundled helper to the stable location (0755), atomically.
    func installHelperCopy(force: Bool) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: bundledHelperURL.path) else {
            throw Failure.helperMissing(bundledHelperURL.path)
        }
        if !force, helperCopyIsCurrent() { return }
        let dir = stableHelperURL.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".pengu-hook.tmp-\(ProcessInfo.processInfo.processIdentifier)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try? fm.removeItem(at: tmp)
            try fm.copyItem(at: bundledHelperURL, to: tmp)
            try fm.setAttributes([.posixPermissions: NSNumber(value: 0o755)], ofItemAtPath: tmp.path)
            guard rename(tmp.path, stableHelperURL.path) == 0 else { throw Failure.helperCopyFailed(stableHelperURL.path) }
        } catch {
            try? fm.removeItem(at: tmp)
            throw Failure.helperCopyFailed(stableHelperURL.path)
        }
    }

    func helperCopyIsCurrent() -> Bool {
        guard let a = try? Data(contentsOf: bundledHelperURL),
              let b = try? Data(contentsOf: stableHelperURL) else { return false }
        return a == b
    }

    /// On app launch: if a stable copy exists and differs from the bundled helper, refresh it.
    /// Touches only Pengu's own Application Support folder, never settings.json.
    @discardableResult
    func refreshHelperCopyIfInstalled() -> Bool {
        guard FileManager.default.fileExists(atPath: stableHelperURL.path),
              FileManager.default.fileExists(atPath: bundledHelperURL.path),
              !helperCopyIsCurrent() else { return false }
        return (try? installHelperCopy(force: true)) != nil
    }

    // MARK: - Serialisation and diff

    static func serialize(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object,
                                   options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    /// Line diff (LCS) with 2 lines of context; unchanged stretches collapse to a gap line.
    static func diff(before: String, after: String, context: Int = 2) -> [DiffLine] {
        let a = before.isEmpty ? [] : before.components(separatedBy: "\n")
        let b = after.components(separatedBy: "\n")
        let n = a.count, m = b.count
        var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
                }
            }
        }
        var raw: [(DiffLine.Kind, String)] = []
        var i = 0, j = 0
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] { raw.append((.same, a[i])); i += 1; j += 1 }
            else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] { raw.append((.added, b[j])); j += 1 }
            else { raw.append((.removed, a[i])); i += 1 }
        }
        var keep = Array(repeating: false, count: raw.count)
        for (k, r) in raw.enumerated() where r.0 != .same {
            for x in max(0, k - context)...min(raw.count - 1, k + context) { keep[x] = true }
        }
        var out: [DiffLine] = []
        var gap = false
        for (k, r) in raw.enumerated() {
            if keep[k] {
                out.append(DiffLine(id: out.count, kind: r.0, text: r.1)); gap = false
            } else if !gap {
                out.append(DiffLine(id: out.count, kind: .gap, text: "…")); gap = true
            }
        }
        return out
    }
}


// MARK: - Helper copy cleanup

/// Decides and performs removal of `~/Library/Application Support/Pengu/bin/pengu-hook` after an uninstall.
/// The helper is shared by the Claude, Codex and Antigravity hook files, so it goes only when NONE of them
/// still has a "pengu-hook" command. A file that exists but cannot be read counts as "still referenced".
enum HelperCleanup {
    enum Outcome: Equatable, Sendable { case removed, keptInUse, nothingToRemove, failed }

    /// Pure: `contents` holds each agent file's text, nil when the file does not exist.
    /// Unreadable-but-present files must be passed as a string containing the marker (see `read`).
    static func shouldRemove(contents: [String?]) -> Bool {
        !contents.contains { $0?.contains(HookInstaller.marker) == true }
    }

    /// Absent file -> nil. Present but unreadable -> the marker itself (fail safe: keep the helper).
    static func read(_ url: URL) -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return HookInstaller.marker }
        return String(decoding: data, as: UTF8.self)
    }

    static func run(helper: URL, agentFiles: [URL]) -> Outcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: helper.path) || (try? fm.destinationOfSymbolicLink(atPath: helper.path)) != nil else {
            return .nothingToRemove
        }
        guard shouldRemove(contents: agentFiles.map(read)) else { return .keptInUse }
        do { try fm.removeItem(at: helper); return .removed } catch { return .failed }
    }

    /// Codex hooks.json ($CODEX_HOME honoured) and Antigravity hooks.json, minus `excluding` ("claude"|"codex"|"antigravity").
    static func standardOtherFiles(environment: [String: String], home: URL, excluding: String) -> [URL] {
        var files: [String: URL] = [:]
        files["claude"] = HookInstaller.claudeConfigDir(environment: environment, home: home).appendingPathComponent("settings.json")
        let codexHome = environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        files["codex"] = codexHome.appendingPathComponent("hooks.json")
        files["antigravity"] = home.appendingPathComponent(".gemini/config/hooks.json")
        return files.filter { $0.key != excluding }.sorted { $0.key < $1.key }.map(\.value)
    }
}
