import Foundation

// Feeds hand-written Codex payloads (normalised by CodexPayloadAdapter, as the router hook point would) through
// the real AgentEventRouter + SessionStore. Fixtures are hand-written from the docs, not recorded.

@MainActor
final class Resp: HookResponder {
    var released: [UUID] = []
    func respondPermission(_ requestId: UUID, decision: PermissionDecision) {}
    func respondQuestion(_ requestId: UUID, answers: [String: String]) {}
    func release(_ requestId: UUID) { released.append(requestId) }
    func isWaiting(_ requestId: UUID) -> Bool { true }
}

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}
func payload(_ s: String) -> [String: any Sendable] {
    let o = try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any]
    return CodexPayloadAdapter.normalise(o).mapValues { $0 as! any Sendable }
}
let env = #""pengu_env":{"agent":"codex","cwd":"/Users/x/proj/app","tty":"/dev/ttys004","term_program":"iTerm.app"}"#
let S = #""session_id":"cx1","cwd":"/Users/x/proj/app""#

@MainActor func ev(_ r: AgentEventRouter, _ body: String) {
    r.handle(HookMessage(kind: .event, payload: payload("{\(S),\(body),\(env)}"), requestId: nil, receivedAt: Date()))
}

@main
struct Tests {
    @MainActor static func main() {
        MainActor.assumeIsolated { run() }
        if failures > 0 { print("\(failures) FAILED"); exit(1) }
        print("PASS")
    }

    @MainActor static func run() {
        let store = SessionStore(); let router = AgentEventRouter(store: store)
        let resp = Resp(); store.responder = resp
        ev(router, #""hook_event_name":"SessionStart","source":"startup""#)
        check(store.sessions.count == 1 && store.sessions[0].agent == .codex && store.sessions[0].project == "app", "SessionStart -> codex session")
        ev(router, #""hook_event_name":"UserPromptSubmit","turn_id":"t1","prompt":"add tests""#)
        check(store.sessions[0].phase == .working && store.sessions[0].lastPrompt == "add tests", "prompt -> working")
        ev(router, #""hook_event_name":"PreToolUse","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"swift test"}"#)
        check(store.sessions[0].steps.last?.title == "Run swift test", "Bash step")
        ev(router, #""hook_event_name":"PostToolUse","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"swift test"},"tool_response":{}"#)
        check(store.sessions[0].steps.count == 1, "Post does not duplicate Pre")
        let patch = #"*** Begin Patch\n*** Update File: /Users/x/proj/app/App.swift\n@@\n-a\n+b\n*** End Patch"#
        ev(router, #""hook_event_name":"PreToolUse","tool_use_id":"c2","tool_name":"apply_patch","tool_input":{"command":"\#(patch)"}"#)
        check(store.sessions[0].steps.last?.kind == .edit && store.sessions[0].steps.last?.title == "Edit App.swift", "apply_patch -> edit step: \(store.sessions[0].steps.last?.title ?? "-")")

        // Permission
        let rid = UUID()
        store.responder = resp
        router.handle(HookMessage(kind: .permission, payload: payload(#"{\#(S),"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf build","description":"clean"},\#(env)}"#), requestId: rid, receivedAt: Date()))
        check(store.pendingPermissions.count == 1 && store.pendingPermissions[0].tool == "Bash" && store.pendingPermissions[0].summary == "rm -rf build", "permission card")
        check(store.pendingPermissions[0].canAlways == false, "no Always button for Codex")
        // PostToolUse of the same tool+input dismisses it (answered in the terminal).
        ev(router, #""hook_event_name":"PostToolUse","tool_use_id":"c3","tool_name":"Bash","tool_input":{"command":"rm -rf build","description":"clean"},"tool_response":{}"#)
        check(store.pendingPermissions.isEmpty && resp.released.contains(rid), "terminal-approved permission dismissed")

        // apply_patch permission (new file) carries a diff.
        let rid2 = UUID()
        let add = #"*** Begin Patch\n*** Add File: /Users/x/proj/app/N.swift\n+let a = 1\n*** End Patch"#
        router.handle(HookMessage(kind: .permission, payload: payload(#"{\#(S),"hook_event_name":"PermissionRequest","tool_name":"apply_patch","tool_input":{"command":"\#(add)"},\#(env)}"#), requestId: rid2, receivedAt: Date()))
        check(store.pendingPermissions.first?.tool == "Write" && store.pendingPermissions.first?.diff?.added == 1, "apply_patch add permission shows a diff")
        ev(router, #""hook_event_name":"Interrupt","turn_id":"t1""#)
        check(store.pendingPermissions.isEmpty && store.sessions[0].phase == .idle, "Interrupt -> idle, pending dropped")

        ev(router, #""hook_event_name":"UserPromptSubmit","prompt":"again""#)
        ev(router, #""hook_event_name":"Stop","turn_id":"t2","stop_hook_active":false,"last_assistant_message":"All done.""#)
        check(store.sessions[0].phase == .finished && store.sessions[0].finalMessage == "All done.", "Stop -> finished + message")
        ev(router, #""hook_event_name":"SessionEnd","reason":"other""#)
        check(store.sessions.isEmpty, "SessionEnd removes session")
    }
}
