import Foundation

// READ-ONLY helpers for ~/.codex/config.toml. Pengu never writes this file: hooks are on by default, and
// trust is recorded by Codex itself (the user reviews hooks with /hooks). Line-based, no TOML parser.

enum CodexConfigToml {

    /// True when `[features]` has `hooks = false` (or the deprecated `codex_hooks = false`).
    static func hooksDisabled(in text: String) -> Bool {
        var inFeatures = false
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inFeatures = line.hasPrefix("[features]"); continue }
            guard inFeatures else { continue }
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0] == "hooks" || parts[0] == "codex_hooks" else { continue }
            let value = parts[1].split(separator: "#", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            if value == "false" { return true }
        }
        return false
    }

    /// Keys of `[hooks.state."<key>"]` tables that carry a `trusted_hash`.
    /// Presence only: the hash algorithm is Codex's, Pengu cannot verify or write it.
    static func trustedKeys(in text: String) -> Set<String> {
        var keys = Set<String>()
        var current: String?
        let open = "[hooks.state.\""
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                current = nil
                if line.hasPrefix(open), line.hasSuffix("\"]") {
                    current = String(line.dropFirst(open.count).dropLast(2))
                }
            } else if let k = current, line.hasPrefix("trusted_hash") {
                keys.insert(k)
            }
        }
        return keys
    }

    /// True when config.toml itself defines a hook (inline `[hooks]` / `[[hooks.*]]` tables or `hooks = {...}`)
    /// whose command contains the Pengu helper name. Codex would run it IN ADDITION to ~/.codex/hooks.json.
    /// Comments and `[hooks.state."..."]` trust records (which only carry a key and a hash) are ignored.
    static func hasInlinePenguHook(in text: String) -> Bool {
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || line.hasPrefix("[hooks.state") { continue }
            let code = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? line
            if code.contains(HookInstaller.marker) { return true }
        }
        return false
    }
}
