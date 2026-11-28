import Foundation

// MARK: - AntigravityHooksFile
// Pure transforms on a parsed agy `hooks.json` (~/.gemini/config/hooks.json, shared by the
// agy TUI, the Antigravity app and the backend). No file access here: reading and the
// backup-then-write dance reuse ClaudeSettingsFile.
//
// Format (from agy 1.5.x's bundled docs, not a Claude settings file):
//   { "<hook name>": { "enabled"?: bool,
//       "SessionStart" | "PreInvocation" | "PostInvocation" | "Stop": [ <handler>, ... ],        // flat
//       "PreToolUse" | "PostToolUse": [ { "matcher": "<regex>", "hooks": [ <handler>, ... ] } ] // grouped
//   } }
//   <handler> = { "type": "command", "command": "...", "timeout": <seconds> }
// Every top-level key is another tool's or the user's own hook; Pengu owns only the handlers
// whose command contains "pengu-hook" (normally all under the name "pengu").

enum AntigravityHooksFile {

    static let hookName = "pengu"
    static let marker = "pengu-hook"

    enum Shape: Sendable { case flat, grouped }

    /// agy events Pengu knows how to read, with their JSON shape. PostInvocation is not installed.
    static let shapes: [String: Shape] = [
        "SessionStart": .flat, "PreInvocation": .flat, "PostInvocation": .flat, "Stop": .flat,
        "PreToolUse": .grouped, "PostToolUse": .grouped,
    ]

    /// One handler Pengu installs (or finds installed).
    struct Row: Equatable, Sendable {
        let hook: String
        let event: String
        let matcher: String?
        let command: String
        let timeout: Int
    }

    static func isPengu(_ handler: [String: Any]) -> Bool {
        (handler["command"] as? String)?.contains(marker) == true
    }

    /// Coucou (NotchBuddy) registers its own agy hooks under the name "coucou". Never modified.
    static func isCoucou(_ handler: [String: Any]) -> Bool {
        guard let c = handler["command"] as? String else { return false }
        return c.contains("NotchBuddy") || c.contains("coucou")
    }

    // MARK: read helpers

    /// Handlers of one event array, whatever its shape, with the group matcher (nil for flat).
    private static func handlers(of value: Any, shape: Shape, name: String) throws -> [(matcher: String?, handler: [String: Any])] {
        guard let list = value as? [[String: Any]] else {
            throw ClaudeSettingsFile.Failure.unexpectedHooks(name)
        }
        switch shape {
        case .flat:
            return list.map { (nil, $0) }
        case .grouped:
            var out: [(String?, [String: Any])] = []
            for group in list {
                guard let inner = group["hooks"] as? [[String: Any]] else { continue }
                out += inner.map { (group["matcher"] as? String, $0) }
            }
            return out
        }
    }

    /// All handlers matching `where`, with their hook name and event. Malformed event arrays throw.
    private static func collect(in root: [String: Any], name: String,
                                where keep: ([String: Any]) -> Bool) throws -> [Row] {
        var rows: [Row] = []
        for (hook, spec) in root {
            guard let spec = spec as? [String: Any] else { continue }
            for (event, shape) in shapes {
                guard let value = spec[event] else { continue }
                for (matcher, handler) in try handlers(of: value, shape: shape, name: name) where keep(handler) {
                    rows.append(Row(hook: hook, event: event, matcher: matcher,
                                    command: handler["command"] as? String ?? "",
                                    timeout: (handler["timeout"] as? NSNumber)?.intValue ?? -1))
                }
            }
        }
        return rows
    }

    /// Pengu's handlers, flattened. Unreadable shapes yield nothing (status only; merge still throws).
    static func penguRows(in root: [String: Any]) -> [Row] {
        (try? collect(in: root, name: "hooks.json", where: isPengu)) ?? []
    }

    static func coucouPresent(in root: [String: Any]) -> Bool {
        ((try? collect(in: root, name: "hooks.json", where: isCoucou)) ?? []).isEmpty == false
    }

    /// True when Pengu's own entry carries "enabled": false (agy then ignores it).
    static func penguDisabled(in root: [String: Any]) -> Bool {
        guard let spec = root[hookName] as? [String: Any] else { return false }
        return (spec["enabled"] as? Bool) == false
    }

    // MARK: transforms

    /// Removes only handlers whose command contains "pengu-hook". A group left empty goes, an event
    /// left empty goes, and a hook spec left with no events (and nothing but "enabled") goes.
    /// Every other hook, group, handler and key is untouched.
    static func strip(from root: [String: Any], name: String) throws -> (root: [String: Any], removed: Int) {
        var out = root
        var removed = 0
        for (hook, specAny) in root {
            guard var spec = specAny as? [String: Any] else { continue }
            var touched = false
            for (event, shape) in shapes {
                guard let value = spec[event] else { continue }
                guard let list = value as? [[String: Any]] else { throw ClaudeSettingsFile.Failure.unexpectedHooks(name) }
                var kept: [[String: Any]] = []
                switch shape {
                case .flat:
                    for h in list {
                        if isPengu(h) { removed += 1; touched = true } else { kept.append(h) }
                    }
                case .grouped:
                    for var group in list {
                        guard let inner = group["hooks"] as? [[String: Any]] else { kept.append(group); continue }
                        let rest = inner.filter { !isPengu($0) }
                        if rest.count == inner.count { kept.append(group); continue }
                        removed += inner.count - rest.count; touched = true
                        if rest.isEmpty { continue }
                        group["hooks"] = rest
                        kept.append(group)
                    }
                }
                if kept.isEmpty { spec.removeValue(forKey: event) } else { spec[event] = kept }
            }
            guard touched else { continue }
            let hasEvents = shapes.keys.contains { spec[$0] != nil }
            let onlyEnabled = Set(spec.keys).subtracting(["enabled"]).isEmpty
            if !hasEvents && onlyEnabled { out.removeValue(forKey: hook) } else { out[hook] = spec }
        }
        return (out, removed)
    }

    /// Strips every Pengu handler, then appends `rows` under the "pengu" hook (keeping anything else
    /// the user put in a spec of that name).
    static func merged(_ root: [String: Any], rows: [Row], name: String) throws -> [String: Any] {
        var out = try strip(from: root, name: name).root
        var spec: [String: Any]
        if let existing = out[hookName] {
            guard let dict = existing as? [String: Any] else { throw ClaudeSettingsFile.Failure.unexpectedHooks(name) }
            spec = dict
        } else {
            spec = [:]
        }
        for row in rows {
            guard let shape = shapes[row.event] else { continue }
            let handler: [String: Any] = ["type": "command", "command": row.command, "timeout": row.timeout]
            var list = (spec[row.event] as? [[String: Any]]) ?? []
            switch shape {
            case .flat:
                list.append(handler)
            case .grouped:
                list.append(["matcher": row.matcher ?? "*", "hooks": [handler]])
            }
            spec[row.event] = list
        }
        out[hookName] = spec
        return out
    }

    static func removed(_ root: [String: Any], name: String) throws -> [String: Any] {
        try strip(from: root, name: name).root
    }
}
