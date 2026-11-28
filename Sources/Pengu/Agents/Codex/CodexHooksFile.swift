import Foundation

// Pure transforms on a parsed Codex hooks.json (~/.codex/hooks.json). No file access.
// Shape (docs + the user's real file): {"hooks": {"<Event>": [ {"matcher"?: "...", "hooks": [ {type, command, timeout, ...} ]} ]}}
// Pengu entries are recognised by the helper name in `command` ("pengu-hook", same marker as the Claude installer).
//
// Trust: Codex keys its per-hook trust by "<file>:<event_snake>:<groupIndex>:<handlerIndex>", so Pengu only ever
// APPENDS groups after the user's own and never reorders them; the user's existing trust entries stay valid.

enum CodexHooksFile {

    struct Row: Equatable, Sendable {
        let event: String
        let matcher: String?
        let command: String
        let timeout: Int
    }

    /// (event, timeout seconds). Codex timeouts are SECONDS (default 600; SessionEnd/Interrupt default 1, max 3).
    /// Compaction, model-request and subagent events are deliberately not installed: they would add a helper
    /// spawn per event for nothing the card shows.
    static let events: [(String, Int)] = [
        ("SessionStart", 10), ("UserPromptSubmit", 10),
        ("PreToolUse", 10), ("PostToolUse", 10),
        ("PermissionRequest", HookTimeouts.agentPermission),
        ("Stop", 10), ("Interrupt", 2), ("SessionEnd", 2),
    ]

    static let marker = HookInstaller.marker

    /// `"<helper>" --agent codex`
    static func command(helperPath: String) -> String {
        "\"" + helperPath.replacingOccurrences(of: "\"", with: "\\\"") + "\" --agent codex"
    }

    static func expectedRows(helperPath: String) -> [Row] {
        let cmd = command(helperPath: helperPath)
        return events.map { Row(event: $0.0, matcher: nil, command: cmd, timeout: $0.1) }
    }

    /// "PostToolUse" -> "post_tool_use" (the event part of a hooks.state key).
    static func snakeCase(_ event: String) -> String {
        var out = ""
        for (i, ch) in event.enumerated() {
            if ch.isUppercase { if i > 0 { out.append("_") }; out.append(contentsOf: ch.lowercased()) } else { out.append(ch) }
        }
        return out
    }

    private static func isPengu(_ hook: [String: Any]) -> Bool {
        (hook["command"] as? String)?.contains(marker) == true
    }

    /// Installs Pengu's entries. Already exactly as expected -> returned unchanged (indices stay put).
    /// Otherwise old Pengu entries are removed and fresh groups appended at the end of each event.
    static func merged(_ file: [String: Any], helperPath: String, name: String) throws -> [String: Any] {
        if status(of: file, helperPath: helperPath) == .connected { return file }
        var file = file
        let existing = try ClaudeSettingsFile.hooks(in: file, name: name)
        var hooks = try HookInstaller.stripPengu(from: existing, name: name).hooks
        let cmd = command(helperPath: helperPath)
        for (event, timeout) in events {
            var groups = try ClaudeSettingsFile.hookGroups(in: hooks, event: event, name: name)
            groups.append(["hooks": [["type": "command", "command": cmd, "timeout": timeout] as [String: Any]]])
            hooks[event] = groups
        }
        file["hooks"] = hooks
        return file
    }

    /// Removes only Pengu's entries. Nothing to remove -> returned unchanged.
    static func removed(_ file: [String: Any], name: String) throws -> [String: Any] {
        var file = file
        guard file["hooks"] != nil else { return file }
        let existing = try ClaudeSettingsFile.hooks(in: file, name: name)
        let result = try HookInstaller.stripPengu(from: existing, name: name)
        guard result.removed > 0 else { return file }
        if result.hooks.isEmpty { file.removeValue(forKey: "hooks") } else { file["hooks"] = result.hooks }
        return file
    }

    /// Every Pengu entry with its trust-state key suffix "<event_snake>:<group>:<handler>".
    static func penguEntries(in file: [String: Any]) -> [(row: Row, stateSuffix: String)] {
        guard let hooks = file["hooks"] as? [String: Any] else { return [] }
        var out: [(Row, String)] = []
        for event in hooks.keys.sorted() {
            for (gi, group) in ((hooks[event] as? [[String: Any]]) ?? []).enumerated() {
                for (hi, hook) in ((group["hooks"] as? [[String: Any]]) ?? []).enumerated() where isPengu(hook) {
                    let t = (hook["timeout"] as? NSNumber)?.intValue ?? -1
                    out.append((Row(event: event, matcher: group["matcher"] as? String,
                                    command: hook["command"] as? String ?? "", timeout: t),
                                "\(snakeCase(event)):\(gi):\(hi)"))
                }
            }
        }
        return out
    }

    static func status(of file: [String: Any], helperPath: String) -> HookInstaller.Status {
        let found = penguEntries(in: file).map(\.row)
        if found.isEmpty { return .notConnected }
        func key(_ r: Row) -> String { "\(r.event)|\(r.matcher ?? "")|\(r.command)|\(r.timeout)" }
        return found.map(key).sorted() == expectedRows(helperPath: helperPath).map(key).sorted() ? .connected : .needsUpdate
    }
}
