import Foundation

// Installs / updates / removes Pengu's Codex CLI hooks in ~/.codex/hooks.json.
// Same flow as HookInstaller: preview(_:) -> user reads it -> apply(_:) writes with a dated backup and
// refuses if hooks.json changed since the preview. Foundation only; every location is injected.
//
// Codex asks the user to REVIEW new/changed non-managed hooks (/hooks in the CLI) before they run; Pengu cannot
// record that trust (the hash is Codex's). `report().unreviewedCount` says how many Pengu entries have no
// trust record yet, so the UI can tell the user to open /hooks in Codex.

struct CodexInstaller: Sendable {

    typealias Action = HookInstaller.Action
    typealias Status = HookInstaller.Status
    typealias DiffLine = HookInstaller.DiffLine
    typealias ApplyResult = HookInstaller.ApplyResult

    struct Report: Sendable, Equatable {
        var status: Status
        var settingsExists: Bool
        /// `[features] hooks = false` in config.toml: Codex will ignore every hook.
        var hooksDisabledInConfig: Bool
        /// Pengu entries with no `trusted_hash` record in config.toml (presence only; a changed hash is not detected).
        var unreviewedCount: Int
        /// Other places Codex reads hooks from that ALSO carry a pengu-hook command (it would fire twice):
        /// "config.toml (inline [hooks])", "/etc/codex/hooks.json". Read only; never modified. Project
        /// `.codex/hooks.json` files are not scanned.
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

    let hooksURL: URL
    /// ~/.codex/config.toml, read only (hooks-disabled flag, trust records). May not exist.
    let configURL: URL
    let stableHelperURL: URL
    let bundledHelperURL: URL
    /// Claude settings.json + Antigravity hooks.json: the helper copy is removed on uninstall only if none still use it.
    let otherAgentFiles: [URL]
    /// Other user/system-level hooks files Codex also loads (checked read only for duplicate Pengu entries).
    let extraHookFiles: [URL]

    init(hooksURL: URL, configURL: URL, stableHelperURL: URL, bundledHelperURL: URL, otherAgentFiles: [URL] = [],
         extraHookFiles: [URL] = []) {
        self.otherAgentFiles = otherAgentFiles
        self.extraHookFiles = extraHookFiles
        self.hooksURL = hooksURL
        self.configURL = configURL
        self.stableHelperURL = stableHelperURL
        self.bundledHelperURL = bundledHelperURL
    }

    /// The real locations ($CODEX_HOME honoured). Only the UI creates this, and only acts on a click.
    static func standard() -> CodexInstaller {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".codex")
        let base = HookInstaller.standard()
        return CodexInstaller(hooksURL: codexHome.appendingPathComponent("hooks.json"),
                              configURL: codexHome.appendingPathComponent("config.toml"),
                              stableHelperURL: base.stableHelperURL, bundledHelperURL: base.bundledHelperURL,
                              otherAgentFiles: HelperCleanup.standardOtherFiles(
                                environment: ProcessInfo.processInfo.environment, home: home, excluding: "codex"),
                              extraHookFiles: [URL(fileURLWithPath: "/etc/codex/hooks.json")])
    }

    private var name: String { hooksURL.lastPathComponent }
    private var helperPath: String { stableHelperURL.path }

    func report() throws -> Report {
        let snap = try ClaudeSettingsFile.read(at: hooksURL)
        let config = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let entries = CodexHooksFile.penguEntries(in: snap.object)
        let trusted = CodexConfigToml.trustedKeys(in: config)
        let unreviewed = entries.filter { !trusted.contains("\(hooksURL.path):\($0.stateSuffix)") }.count
        return Report(status: CodexHooksFile.status(of: snap.object, helperPath: helperPath),
                      settingsExists: snap.bytes != nil,
                      hooksDisabledInConfig: CodexConfigToml.hooksDisabled(in: config),
                      unreviewedCount: unreviewed,
                      duplicateSources: duplicateSources(config: config))
    }

    private func duplicateSources(config: String) -> [String] {
        var out: [String] = []
        if CodexConfigToml.hasInlinePenguHook(in: config) { out.append("\(configURL.lastPathComponent) (inline [hooks])") }
        for url in extraHookFiles where url.standardizedFileURL != hooksURL.standardizedFileURL {
            if HelperCleanup.read(url)?.contains(HookInstaller.marker) == true { out.append(url.path) }
        }
        return out
    }

    /// Computes what would be written. Writes nothing.
    func preview(_ action: Action) throws -> Preview {
        let snap = try ClaudeSettingsFile.read(at: hooksURL)
        let next = action == .install ? try CodexHooksFile.merged(snap.object, helperPath: helperPath, name: name)
                                      : try CodexHooksFile.removed(snap.object, name: name)
        let data = try HookInstaller.serialize(next)
        let before = snap.bytes == nil ? "" : String(decoding: try HookInstaller.serialize(snap.object), as: UTF8.self)
        let after = String(decoding: data, as: UTF8.self)
        let unchanged = (snap.bytes != nil || action == .uninstall) && before == after
        return Preview(action: action, mergedText: after, beforeText: before,
                       diff: HookInstaller.diff(before: before, after: after),
                       hasChanges: !unchanged && !(snap.bytes == nil && action == .uninstall),
                       willCreateFile: snap.bytes == nil && action == .install,
                       data: data, original: snap.bytes)
    }

    /// Writes a previewed change. Helper copy, then dated backup, then the file; refuses if hooks.json changed.
    @discardableResult
    func apply(_ preview: Preview) throws -> ApplyResult {
        guard preview.hasChanges else {
            if preview.action == .uninstall { cleanupHelper() }
            return ApplyResult(backup: nil, createdFile: false)
        }
        if preview.action == .install {
            try HookInstaller(settingsURL: hooksURL, stableHelperURL: stableHelperURL,
                              bundledHelperURL: bundledHelperURL).installHelperCopy(force: true)
        }
        let backup = try ClaudeSettingsFile.write(preview.data, to: hooksURL, expecting: preview.original)
        if preview.action == .uninstall { cleanupHelper() }
        return ApplyResult(backup: backup, createdFile: preview.original == nil)
    }

    /// After a successful uninstall: removes the shared helper copy when no agent file still references it.
    @discardableResult
    func cleanupHelper() -> HelperCleanup.Outcome {
        HelperCleanup.run(helper: stableHelperURL, agentFiles: [hooksURL] + otherAgentFiles)
    }
}
