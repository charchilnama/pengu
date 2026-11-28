import Foundation

// The one place the hook timeouts live (seconds). Ordering that must hold, per request kind:
//   server gives up  <  helper gives up  <  the agent's own hook timeout
// so the server releases the request first (connection closed = "no decision"), the helper then exits
// printing nothing (Claude/Codex show their own prompt) or {"decision":"ask"} (Antigravity PreToolUse),
// and the agent never kills a helper that is still waiting.
//
// pengu-hook (Sources/PenguHook) is a separate target that cannot import this file (a shared file needs
// a project.yml change), so it keeps copies of the helper values; Tests/test-hook-transport.sh checks
// that the copies equal these numbers.
enum HookTimeouts {
    static let serverPermission: TimeInterval = 114
    static let helperPermission: TimeInterval = 115
    static let agentPermission = 120          // Claude + Codex PermissionRequest `timeout`

    static let serverQuestion: TimeInterval = 120
    static let helperQuestion: TimeInterval = 125
    static let agentQuestion = 130            // Claude `--ask` PreToolUse `timeout`

    static let agyApprovalAgent = 125         // Antigravity PreToolUse with --approve (waits like a permission)
    static let eventAgent = 10                // ordinary events

    /// Test-only overrides: PENGU_PERMISSION_TIMEOUT / PENGU_QUESTION_TIMEOUT (seconds, > 0) shorten the server's wait.
    static func override(_ key: String, default value: TimeInterval) -> TimeInterval {
        if let s = ProcessInfo.processInfo.environment[key], let v = Double(s), v > 0 { return v }
        return value
    }
}
