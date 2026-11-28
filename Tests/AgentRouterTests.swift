// Portions adapted from Coucou (MIT, © Louis Raillé): AskQuestion / TerminalTarget / ClaudeHost tests.
import Foundation

@MainActor
final class MockResponder: HookResponder {
    var permissions: [(UUID, PermissionDecision)] = []
    var questions: [(UUID, [String: String])] = []
    var released: [UUID] = []
    func respondPermission(_ requestId: UUID, decision: PermissionDecision) { permissions.append((requestId, decision)) }
    func respondQuestion(_ requestId: UUID, answers: [String: String]) { questions.append((requestId, answers)) }
    func release(_ requestId: UUID) { released.append(requestId) }
    func isWaiting(_ requestId: UUID) -> Bool { true }
}

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

func json(_ s: String) -> [String: any Sendable] {
    let o = try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any]
    return o.mapValues { $0 as! any Sendable }
}

let env = #""pengu_env":{"term_program":"iTerm.app","iterm_session_id":"w0t1p0:ABC-123","bundle_id":"com.googlecode.iterm2","cwd":"/Users/x/proj/app","tty":"/dev/ttys004","agent":"claude"}"#

@MainActor func ev(_ r: AgentEventRouter, _ body: String, at: Date = Date()) {
    r.handle(HookMessage(kind: .event, payload: json("{\(body),\(env)}"), requestId: nil, receivedAt: at))
}
@MainActor func perm(_ r: AgentEventRouter, _ body: String) -> UUID {
    let id = UUID()
    r.handle(HookMessage(kind: .permission, payload: json("{\(body),\(env)}"), requestId: id, receivedAt: Date()))
    return id
}

@main
struct Tests {
    @MainActor static func main() {
        MainActor.assumeIsolated { run() }
        if failures > 0 { print("\(failures) FAILED"); exit(1) }
        print("PASS")
    }

    @MainActor static func run() {
        let S = #""session_id":"s1","cwd":"/Users/x/proj/app""#

        print("sessions / steps / phases")
        var store = SessionStore(); var router = AgentEventRouter(store: store)
        var resp = MockResponder(); store.responder = resp
        ev(router, #"\#(S),"hook_event_name":"SessionStart","source":"startup""#)
        check(store.sessions.count == 1 && store.sessions[0].project == "app", "SessionStart creates session with project")
        check(store.sessions[0].host.bundleId == "com.googlecode.iterm2" && store.sessions[0].host.itermSessionId == "w0t1p0:ABC-123", "host from pengu_env")
        check(store.overallPhase == .idle, "idle overall")
        ev(router, #"\#(S),"hook_event_name":"UserPromptSubmit","prompt":"Fix the **login** bug""#)
        check(store.sessions[0].phase == .working && store.sessions[0].lastPrompt == "Fix the login bug", "UserPromptSubmit -> working + prompt")
        let edit = #""tool_name":"Edit","tool_use_id":"t1","tool_input":{"file_path":"/Users/x/proj/app/App.swift","old_string":"a\nb\nc","new_string":"a\nB\nc\nd"}"#
        ev(router, #"\#(S),"hook_event_name":"PreToolUse",\#(edit)"#)
        let st = store.sessions[0].steps
        check(st.count == 1 && st[0].kind == .edit && st[0].title == "Edit App.swift +2 -1", "Edit step title: \(st.first?.title ?? "-")")
        check(st[0].diff?.added == 2 && st[0].diff?.removed == 1, "Edit step carries structured diff")
        ev(router, #"\#(S),"hook_event_name":"PostToolUse",\#(edit),"tool_response":{}"#)
        check(store.sessions[0].steps.count == 1, "PostToolUse for same tool_use_id does not duplicate")
        ev(router, #"\#(S),"hook_event_name":"PostToolUse","tool_name":"Read","tool_use_id":"t9","tool_input":{"file_path":"/p/README.md"}"#)
        check(store.sessions[0].steps.last?.title == "Read README.md" && store.sessions[0].steps.last?.kind == .read, "Post-only tool still shows a step")
        func title(_ tool: String, _ input: String) -> (AgentStep.Kind, String) {
            let s = router.makeStep(tool: tool, input: json(input), at: Date()); return (s.kind, s.title)
        }
        check(title("Bash", #"{"command":"npm test"}"#) == (.run, "Run npm test"), "Bash title")
        let long = String(repeating: "x", count: 100)
        check(title("Bash", #"{"command":"\#(long)"}"#).1.count == 4 + 60 + 1, "Bash title truncated")
        check(title("Write", #"{"file_path":"/a/new.txt","content":"l1\nl2\nl3\n"}"#) == (.write, "Write new.txt +3"), "Write title")
        check(title("Grep", #"{"pattern":"TODO"}"#) == (.search, "Search TODO"), "Grep title")
        check(title("Glob", #"{"pattern":"**/*.swift"}"#) == (.search, "Find **/*.swift"), "Glob title")
        check(title("WebFetch", #"{"url":"https://example.com/a"}"#) == (.web, "Fetch example.com"), "WebFetch title")
        check(title("WebSearch", #"{"query":"swift actors"}"#) == (.web, "Search web: swift actors"), "WebSearch title")
        check(title("Task", #"{"description":"Explore repo"}"#) == (.task, "Agent: Explore repo"), "Task title")
        check(title("TodoWrite", #"{"todos":[]}"#) == (.task, "Update tasks"), "TodoWrite title")
        check(title("mcp__github__list_prs", "{}") == (.other, "github · list_prs"), "MCP title")
        check(title("MultiEdit", #"{"file_path":"/a/b.swift","edits":[{"old_string":"x","new_string":"y"},{"old_string":"p","new_string":"q\nr"}]}"#) == (.edit, "Edit b.swift +3 -2"), "MultiEdit title/diff sums")

        ev(router, #"\#(S),"hook_event_name":"Notification","notification_type":"elicitation_dialog","message":"?""#)
        check(store.sessions[0].phase == .thinking, "Notification -> thinking")
        ev(router, #"\#(S),"hook_event_name":"Notification","notification_type":"idle_prompt""#)
        check(store.sessions[0].phase == .idle, "idle_prompt -> idle")
        ev(router, #"\#(S),"hook_event_name":"PostToolUseFailure","tool_name":"Bash","tool_use_id":"t5","tool_input":{"command":"false"},"error":"Command exited with 1""#)
        check(store.sessions[0].steps.last?.title.hasPrefix("Failed:") == true && store.sessions[0].phase == .working, "PostToolUseFailure -> error step, still working")
        var seen: [String] = []
        let obs = NotificationCenter.default.addObserver(forName: .penguAgentAttention, object: nil, queue: nil) { n in
            seen.append(n.userInfo?["phase"] as? String ?? "")
        }
        ev(router, #"\#(S),"hook_event_name":"Stop","last_assistant_message":"All done.""#)
        check(store.sessions[0].phase == .finished && store.sessions[0].finalMessage == "All done.", "Stop -> finished + finalMessage")
        check(store.overallPhase == .finished, "overall finished")
        check(seen == ["finished"], "attention posted on finish: \(seen)")
        ev(router, #"\#(S),"hook_event_name":"Notification","notification_type":"idle_prompt""#)
        check(store.sessions[0].phase == .finished, "idle_prompt does not clear finished")
        ev(router, #"\#(S),"hook_event_name":"StopFailure","error":"rate_limit""#)
        check(store.sessions[0].phase == .error && store.overallPhase == .error && seen.last == "error", "StopFailure -> error + attention")
        ev(router, #"\#(S),"hook_event_name":"UserPromptSubmit","prompt":"again""#)
        check(store.sessions[0].phase == .working && store.sessions[0].finalMessage == nil, "new prompt resets finished")
        ev(router, #"\#(S),"hook_event_name":"SubagentStart","agent_type":"Explore""#)
        check(store.sessions[0].steps.last?.title == "Subagent: Explore", "SubagentStart step")
        ev(router, #"\#(S),"hook_event_name":"SessionEnd","reason":"clear""#)
        check(store.sessions.isEmpty, "SessionEnd removes session")

        print("permissions")
        let pbody = #""session_id":"s2","cwd":"/w/p","hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm -rf build","description":"clean"},"permission_suggestions":[{"type":"addRules"}]"#
        let pid = perm(router, pbody)
        check(store.pendingPermissions.count == 1 && store.pendingPermissions[0].id == pid, "permission queued")
        let pr = store.pendingPermissions[0]
        check(pr.tool == "Bash" && pr.summary == "rm -rf build" && pr.canAlways && pr.diff == nil && pr.detail?.contains("clean") == true, "permission fields")
        check(store.session("s2")?.phase == .waitingPermission && store.overallPhase == .waitingPermission, "session waitingPermission")
        check(seen.last == "waitingPermission", "attention on permission")
        store.decide(pid, .allow)
        check(resp.permissions.first?.0 == pid && resp.permissions.first?.1 == .allow, "decide -> responder")
        check(store.pendingPermissions.isEmpty && store.session("s2")?.phase == .working, "decided -> pending gone, session working")
        let ped = #""session_id":"s2","cwd":"/w/p","tool_name":"Edit","tool_input":{"file_path":"/w/p/a.swift","old_string":"1","new_string":"2"}"#
        let eid = perm(router, ped)
        check(store.pendingPermissions[0].diff?.added == 1 && !store.pendingPermissions[0].canAlways, "Edit permission has diff, no always")
        store.decide(eid, .deny)
        check(resp.permissions.last?.1 == .deny, "deny")
        // FIFO
        let a = perm(router, pbody), b = perm(router, pbody.replacingOccurrences(of: "rm -rf build", with: "ls"))
        check(store.pendingPermissions.map(\.id) == [a, b], "FIFO order")
        // stale: PostToolUse with matching key dismisses only that card
        ev(router, #""session_id":"s2","cwd":"/w/p","hook_event_name":"PostToolUse","tool_name":"Bash","tool_use_id":"z","tool_input":{"description":"clean","command":"rm -rf build"}"#)
        check(store.pendingPermissions.map(\.id) == [b] && resp.released.contains(a), "stale dismissal by inputKey + release")
        // Stop dismisses the rest
        ev(router, #""session_id":"s2","hook_event_name":"Stop""#)
        check(store.pendingPermissions.isEmpty && resp.released.contains(b), "Stop dismisses pending")
        // abandon
        let c = perm(router, pbody)
        router.requestAbandoned(c)
        check(store.pendingPermissions.isEmpty && store.session("s2")?.phase != .waitingPermission, "requestAbandoned removes pending")
        // replyInTerminal
        let d = perm(router, pbody)
        store.replyInTerminal(d)
        check(resp.released.contains(d) && store.pendingPermissions.isEmpty, "replyInTerminal releases")

        print("questions")
        let qin = #"{"questions":[{"question":"Which DB?","header":"Database","multiSelect":false,"options":[{"label":"Postgres","description":"SQL"},{"label":"SQLite","description":""}]},{"question":"Features?","header":"F","multiSelect":true,"options":[{"label":"A","description":""},{"label":"B","description":""}]}]}"#
        let qid = UUID()
        router.handle(HookMessage(kind: .question, payload: json(#"{"session_id":"s3","cwd":"/w/q","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":\#(qin),\#(env)}"#), requestId: qid, receivedAt: Date()))
        check(store.pendingQuestions.count == 1 && store.pendingQuestions[0].questions.count == 2, "question queued")
        check(store.pendingQuestions[0].questions[0].header == "Database" && store.pendingQuestions[0].questions[0].options[1].description == nil, "question model mapping")
        check(store.overallPhase == .waitingAnswer && seen.last == "waitingAnswer", "waitingAnswer + attention")
        store.answer(qid, answers: ["Which DB?": "Postgres", "Features?": "A, B"])
        check(resp.questions.first?.1["Features?"] == "A, B" && store.pendingQuestions.isEmpty, "answer -> responder")
        let bad = UUID()
        router.handle(HookMessage(kind: .question, payload: json(#"{"session_id":"s3","tool_input":{"questions":[]}}"#), requestId: bad, receivedAt: Date()))
        check(store.pendingQuestions.isEmpty && resp.released.contains(bad), "malformed question released to terminal")
        let q2 = UUID()
        router.handle(HookMessage(kind: .question, payload: json(#"{"session_id":"s3","tool_input":\#(qin)}"#), requestId: q2, receivedAt: Date()))
        ev(router, #""session_id":"s3","hook_event_name":"UserPromptSubmit","prompt":"x""#)
        check(store.pendingQuestions.isEmpty && resp.released.contains(q2), "UserPromptSubmit dismisses stale question")

        print("store ordering / linger / cap")
        store = SessionStore(); router = AgentEventRouter(store: store); resp = MockResponder(); store.responder = resp
        let t0 = Date()
        ev(router, #""session_id":"a","hook_event_name":"UserPromptSubmit","prompt":"p""#, at: t0)
        ev(router, #""session_id":"b","hook_event_name":"UserPromptSubmit","prompt":"p""#, at: t0.addingTimeInterval(1))
        check(store.sessions.map(\.id) == ["b", "a"], "ordered by updatedAt desc")
        ev(router, #""session_id":"a","hook_event_name":"Stop""#, at: t0.addingTimeInterval(2))
        check(store.sessions.map(\.id) == ["a", "b"], "reorders on update")
        store.prune(now: t0.addingTimeInterval(2 + 599))
        check(store.session("a") != nil, "finished lingers < 10 min")
        store.prune(now: t0.addingTimeInterval(2 + 601))
        check(store.session("a") == nil && store.session("b") != nil, "finished dropped after 10 min")
        for i in 0..<30 { ev(router, #""session_id":"c\#(i)","hook_event_name":"UserPromptSubmit","prompt":"p""#, at: t0.addingTimeInterval(10 + Double(i))) }
        check(store.sessions.count == 20, "cap 20")
        store.dismissFinished(sessionId: "c29"); check(store.session("c29") != nil, "dismissFinished ignores running")
        ev(router, #""session_id":"c29","hook_event_name":"Stop""#); store.dismissFinished(sessionId: "c29")
        check(store.session("c29") == nil, "dismissFinished removes finished")
        // steps cap
        store = SessionStore(); router = AgentEventRouter(store: store)
        for i in 0..<230 { ev(router, #""session_id":"z","hook_event_name":"PreToolUse","tool_name":"Read","tool_use_id":"u\#(i)","tool_input":{"file_path":"/f\#(i)"}"#) }
        check(store.sessions[0].steps.count == 200 && store.sessions[0].steps.last?.title == "Read f229", "steps capped at 200, newest last")
        // statusLine ignored
        router.handle(HookMessage(kind: .statusLine, payload: json("{}"), requestId: nil, receivedAt: Date()))
        NotificationCenter.default.removeObserver(obs)

        askQuestionTests()
        terminalTests()
    }

    // MARK: Adapted from Coucou AskQuestionTests
    @MainActor static func askQuestionTests() {
        print("AskQuestion")
        let opt1: [String: Any] = ["label": "Postgres", "description": "Full-text search"]
        let opt2: [String: Any] = ["label": "Meilisearch", "description": ""]
        let opt3: [String: Any] = ["label": "Algolia", "description": "Managed search"]
        let single: [String: Any] = ["questions": [["question": "Which search engine?", "header": "Search", "options": [opt1, opt2, opt3], "multiSelect": false]]]
        let p = AskQuestion.parse(toolInput: single)
        check(p?.questions[0].question == "Which search engine?" && p?.questions[0].options.count == 3 && p?.questions[0].header == "Search", "single parses")
        let lh = AskQuestion.parse(toolInput: ["questions": [["question": "Q?", "header": "This is a very long header", "options": [opt1, opt2], "multiSelect": false]]])
        check(lh?.questions[0].header.count == 12, "header truncated to 12")
        let multi: [String: Any] = ["questions": [["question": "Pick features", "header": "Features", "options": [opt1, opt2, opt3], "multiSelect": true]]]
        check(AskQuestion.parse(toolInput: multi)?.questions[0].multiSelect == true, "multiSelect true")
        let q: [String: Any] = ["question": "Q?", "header": "", "options": [opt1, opt2], "multiSelect": false]
        check(AskQuestion.parse(toolInput: ["questions": [q, q, q, q]]) != nil, "4 questions ok")
        check(AskQuestion.parse(toolInput: ["questions": [q, q, q, q, q]]) == nil, "5 questions nil")
        check(AskQuestion.parse(toolInput: ["questions": [["question": "Q?", "options": [opt1]]]]) == nil, "1 option nil")
        check(AskQuestion.parse(toolInput: ["questions": [["header": "", "options": [opt1, opt2]]]]) == nil, "missing question nil")
        check(AskQuestion.parse(toolInput: ["questions": []]) == nil && AskQuestion.parse(toolInput: [:]) == nil, "empty/missing nil")
        check(AskQuestion.parse(toolInput: ["questions": [["question": "Q?", "options": [["label": "", "description": ""], opt2]]]]) == nil, "empty label nil")
        let items = AskQuestion.parse(toolInput: multi)!.questions + AskQuestion.parse(toolInput: single)!.questions
        let a1 = AskQuestion.buildAnswers(questions: items, selections: [["Postgres"], ["Meilisearch"]])
        check((a1["Pick features"] as? [String]) == ["Postgres"] && (a1["Which search engine?"] as? String) == "Meilisearch", "buildAnswers types")
        let a2 = AskQuestion.buildAnswers(questions: items, selections: [["Postgres", "Algolia"], []])
        check((a2["Pick features"] as? [String]) == ["Postgres", "Algolia"] && a2["Which search engine?"] == nil, "multi + unanswered omitted")
        check(AskQuestion.buildAnswers(questions: items, selections: [[], []]).isEmpty, "all empty")
        let t = AskQuestion.transportAnswers(questions: items, selections: [["Postgres", "Algolia"], ["Meilisearch"]])
        check(t["Pick features"] == "Postgres, Algolia" && t["Which search engine?"] == "Meilisearch", "transport answers joined")
    }

    // MARK: Adapted from Coucou TerminalTargetTests + ClaudeHostTests
    @MainActor static func terminalTests() {
        print("TerminalTarget")
        check(TerminalTarget.pick(sessionBundleId: "com.cmuxterm.app", running: ["com.apple.Terminal", "com.cmuxterm.app"]) == "com.cmuxterm.app", "session app preferred")
        check(TerminalTarget.pick(sessionBundleId: "com.microsoft.VSCode", running: ["com.microsoft.VSCode", "com.googlecode.iterm2"]) == "com.microsoft.VSCode", "VS Code goes back to VS Code")
        check(TerminalTarget.pick(sessionBundleId: "com.cmuxterm.app", running: ["com.googlecode.iterm2", "com.mitchellh.ghostty"]) == "com.googlecode.iterm2", "fallback order")
        check(TerminalTarget.pick(sessionBundleId: nil, running: ["com.cmuxterm.app"]) == "com.cmuxterm.app", "cmux in fallback")
        check(TerminalTarget.pick(sessionBundleId: "  ", running: ["dev.warp.Warp-Stable"]) == "dev.warp.Warp-Stable", "blank ignored")
        check(TerminalTarget.pick(sessionBundleId: "com.cmuxterm.app", running: []) == nil, "nothing running nil")
        let c = TerminalTarget.candidates(sessionBundleId: "com.mitchellh.ghostty")
        check(c.first == "com.mitchellh.ghostty" && c.filter { $0 == "com.mitchellh.ghostty" }.count == 1, "no duplicates")
        print("host resolution")
        check(TerminalTarget.resolveBundleId(bundleId: nil, termProgram: "WarpTerminal") == "dev.warp.Warp-Stable", "Warp by TERM_PROGRAM")
        check(TerminalTarget.resolveBundleId(bundleId: nil, termProgram: "Apple_Terminal") == "com.apple.Terminal", "Terminal.app")
        check(TerminalTarget.resolveBundleId(bundleId: nil, termProgram: "iTerm.app") == "com.googlecode.iterm2", "iTerm")
        check(TerminalTarget.resolveBundleId(bundleId: "com.mitchellh.ghostty", termProgram: "tmux") == "com.mitchellh.ghostty", "bundle id wins over tmux")
        check(TerminalTarget.resolveBundleId(bundleId: "com.cmuxterm.app", termProgram: "ghostty") == "com.cmuxterm.app", "cmux wins over ghostty")
        check(TerminalTarget.resolveBundleId(bundleId: "com.todesktop.230313mzl4w4u92", termProgram: "vscode") == "com.todesktop.230313mzl4w4u92", "Cursor via bundle id")
        check(TerminalTarget.hostName(bundleId: "com.todesktop.230313mzl4w4u92") == "Cursor" && TerminalTarget.hostName(bundleId: "com.stablyai.orca") == "Orca", "names")
        check(TerminalTarget.resolveBundleId(bundleId: "com.example.app", termProgram: "") == "com.example.app", "unknown hosts still accepted")
        check(TerminalTarget.resolveBundleId(bundleId: "", termProgram: "") == nil, "nothing -> nil")
    }
}
