// Portions adapted from Coucou (MIT, © Louis Raillé) — see THIRD_PARTY_NOTICES.md.
import Foundation

/// Maps hook messages from the transport into the SessionStore.
@MainActor
final class AgentEventRouter: HookMessageHandler {
    static let shared = AgentEventRouter(store: .shared)

    let store: SessionStore
    /// Pending request id -> "tool|canonical input" (stale-card dismissal).
    private var inputKeys: [UUID: String] = [:]
    /// tool_use_ids already shown as a step (Pre + Post produce one step).
    private var seenToolUses: [String: Set<String>] = [:]
    /// When the current turn of each session started (UserPromptSubmit), for "long task -> bigger celebration".
    private var turnStart: [String: Date] = [:]

    /// Antigravity (agy) turns are detected statelessly, so the adapter keeps a little state per conversation.
    private var antigravity = AntigravityAdapter()

    init(store: SessionStore) { self.store = store }

    // MARK: - HookMessageHandler

    func handle(_ message: HookMessage) {
        var p = message.payload as [String: Any]
        // Other agents' payloads are mapped into Claude's vocabulary first (no-op for Claude).
        p = CodexPayloadAdapter.normalise(p)
        if AntigravityAdapter.isAntigravity(p) {
            guard let mapped = antigravity.normalize(p, isPermission: message.kind == .permission) else {
                // An event Pengu ignores: a waiting helper must still be released so agy falls back to its own prompt.
                if message.kind == .permission, let id = message.requestId { store.responder?.release(id) }
                return
            }
            p = mapped
        }
        switch message.kind {
        case .event:      processEvent(p, at: message.receivedAt)
        case .permission: processPermission(p, requestId: message.requestId, at: message.receivedAt)
        case .question:   processQuestion(p, requestId: message.requestId, at: message.receivedAt)
        case .statusLine: break   // plan usage: not used in P1
        }
    }

    func requestAbandoned(_ requestId: UUID) {
        inputKeys[requestId] = nil
        store.removePending(requestId)
    }

    // MARK: - Events

    private func processEvent(_ p: [String: Any], at now: Date) {
        guard let name = p["hook_event_name"] as? String else { return }
        let sid = sessionId(p)
        let env = p["pengu_env"] as? [String: Any] ?? [:]
        let cwd = (p["cwd"] as? String) ?? (env["cwd"] as? String)
        let agent = (env["agent"] as? String).flatMap(AgentKind.init(rawValue:)) ?? .claude
        let host = Self.host(env)
        RecapRecorder.shared.noteHook(name: name, payload: p, at: now)   // Recap: counts/durations only (Recap/RecapLogic.swift)

        func upsert(_ body: @escaping (inout AgentSession) -> Void = { _ in }) {
            store.upsert(sessionId: sid, cwd: cwd, agent: agent, host: host, now: now, body)
        }

        switch name {
        case "SessionStart":
            upsert()

        case "UserPromptSubmit":
            dismissPending(sessionId: sid)
            turnStart[sid] = now
            ReactionTrigger.turnStarted.post()   // automatic reactions (Brain/ReactionPolicy)
            let prompt = (p["prompt"] as? String).map { DiffEngine.toOneLine($0, maxChars: 300) }
            upsert { s in
                s.phase = .working
                s.lastPrompt = prompt
                s.finalMessage = nil
            }

        case "PreToolUse":
            guard let tool = p["tool_name"] as? String, tool != "AskUserQuestion" else { upsert(); return }
            let input = p["tool_input"] as? [String: Any] ?? [:]
            let step = makeStep(tool: tool, input: input, at: now)
            let useId = p["tool_use_id"] as? String
            if let useId { seenToolUses[sid, default: []].insert(useId) }
            if turnStart[sid] == nil { turnStart[sid] = now }
            ReactionTrigger.toolStarted(Self.toolKind(step.kind)).post()   // automatic reactions
            upsert { s in
                if s.phase != .waitingPermission && s.phase != .waitingAnswer { s.phase = .working }
                s.steps.append(step)
            }

        case "PostToolUse", "PostToolUseFailure":
            let tool = p["tool_name"] as? String ?? ""
            let input = p["tool_input"] as? [String: Any] ?? [:]
            dismissStale(sessionId: sid, key: Self.inputKey(tool: tool, input: input))
            if name == "PostToolUseFailure", p["is_interrupt"] as? Bool == true {
                upsert { s in s.phase = .idle }
                return
            }
            let useId = p["tool_use_id"] as? String
            let alreadyShown = useId.map { seenToolUses[sid]?.contains($0) ?? false } ?? false
            var extra: AgentStep?
            if name == "PostToolUseFailure" {
                ReactionTrigger.toolFailed.post()   // automatic reactions (interrupts returned above)
                let err = (p["error"] as? String).map { DiffEngine.toOneLine($0, maxChars: 160) } ?? ""
                extra = AgentStep(id: UUID(), date: now, kind: .other,
                                  title: "Failed: " + Self.oneLine("\(tool) \(err)", limit: 80), detail: err.isEmpty ? nil : err, diff: nil)
            } else if !alreadyShown, tool != "AskUserQuestion", !tool.isEmpty {
                extra = makeStep(tool: tool, input: input, at: now)
            }
            upsert { s in
                if s.phase != .waitingPermission && s.phase != .waitingAnswer { s.phase = .working }
                if let extra { s.steps.append(extra) }
            }

        case "Notification":
            let type = p["notification_type"] as? String ?? ""
            upsert { s in
                guard s.phase != .finished, s.phase != .error else { return }
                if type == "idle_prompt" { s.phase = .idle }
                else if type == "permission_prompt" { /* the PermissionRequest hook drives this */ }
                else if s.phase == .idle || s.phase == .working { s.phase = .thinking }
            }

        case "Stop":
            dismissPending(sessionId: sid)
            let msg = (p["last_assistant_message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            upsert { s in
                s.phase = .finished
                if let msg { s.finalMessage = msg }
            }
            store.post(.finished, sessionId: sid)
            // Automatic reactions: how long the turn took decides celebrate (long) vs a small love / wink (short).
            ReactionTrigger.taskFinished(duration: turnStart[sid].map { now.timeIntervalSince($0) }).post()
            turnStart[sid] = nil

        case "StopFailure":
            dismissPending(sessionId: sid)
            let err = (p["error"] as? String) ?? (p["error_details"] as? String) ?? "Request failed"
            let step = AgentStep(id: UUID(), date: now, kind: .other,
                                 title: "Error: " + Self.oneLine(err, limit: 80), detail: err, diff: nil)
            upsert { s in s.phase = .error; s.steps.append(step) }
            store.post(.error)
            turnStart[sid] = nil
            ReactionTrigger.taskFailed.post()   // automatic reactions

        case "Interrupt":
            dismissPending(sessionId: sid)
            turnStart[sid] = nil
            upsert { s in s.phase = .idle }

        case "SessionEnd":
            dismissPending(sessionId: sid)
            seenToolUses[sid] = nil
            turnStart[sid] = nil
            store.removeSession(sid)

        case "SubagentStart":
            let type = p["agent_type"] as? String ?? "agent"
            let step = AgentStep(id: UUID(), date: now, kind: .task, title: "Subagent: \(type)", detail: nil, diff: nil)
            upsert { s in s.steps.append(step) }

        case "SubagentStop":
            upsert()

        default:
            break
        }
    }

    // MARK: - Permission / question

    private func processPermission(_ p: [String: Any], requestId: UUID?, at now: Date) {
        guard let rid = requestId else { return }
        // AskUserQuestion is a question, never an Allow/Deny card. It reaches here when the user chose
        // "Reply in terminal" and Claude Code then raised its own PermissionRequest: leave it to the terminal.
        if (p["tool_name"] as? String) == "AskUserQuestion" {
            store.responder?.release(rid)
            return
        }
        let sid = sessionId(p)
        let env = p["pengu_env"] as? [String: Any] ?? [:]
        store.upsert(sessionId: sid, cwd: (p["cwd"] as? String) ?? (env["cwd"] as? String),
                     agent: (env["agent"] as? String).flatMap(AgentKind.init(rawValue:)) ?? .claude,
                     host: Self.host(env), now: now)
        let tool = p["tool_name"] as? String ?? "Tool"
        let input = p["tool_input"] as? [String: Any] ?? [:]
        let suggestions = p["permission_suggestions"] as? [Any] ?? []
        inputKeys[rid] = key(sid, Self.inputKey(tool: tool, input: input))
        store.addPermission(PermissionRequest(
            id: rid, sessionId: sid, tool: tool,
            summary: Self.summary(tool: tool, input: input),
            detail: Self.prettyJSON(input), diff: Self.buildDiff(tool: tool, input: input),
            canAlways: !suggestions.isEmpty, receivedAt: now))
    }

    private func processQuestion(_ p: [String: Any], requestId: UUID?, at now: Date) {
        guard let rid = requestId else { return }
        let sid = sessionId(p)
        guard let parsed = AskQuestion.parse(toolInput: p["tool_input"] as? [String: Any] ?? [:]) else {
            store.responder?.release(rid)   // malformed: Claude Code asks in the terminal
            return
        }
        let env = p["pengu_env"] as? [String: Any] ?? [:]
        store.upsert(sessionId: sid, cwd: (p["cwd"] as? String) ?? (env["cwd"] as? String),
                     agent: (env["agent"] as? String).flatMap(AgentKind.init(rawValue:)) ?? .claude,
                     host: Self.host(env), now: now)
        store.addQuestion(parsed.request(id: rid, sessionId: sid, receivedAt: now))
    }

    // MARK: - Stale dismissal

    private func key(_ sid: String, _ k: String) -> String { sid + "\u{1}" + k }

    /// PostToolUse for the same tool+input means the terminal (or another approver) handled it.
    private func dismissStale(sessionId sid: String, key k: String) {
        let full = key(sid, k)
        for p in store.pendingPermissions where p.sessionId == sid && inputKeys[p.id] == full {
            drop(p.id)
        }
    }

    /// Stop / UserPromptSubmit / SessionEnd: nothing for this session can still be waiting.
    private func dismissPending(sessionId sid: String) {
        for p in store.pendingPermissions where p.sessionId == sid { drop(p.id) }
        for q in store.pendingQuestions where q.sessionId == sid { drop(q.id) }
    }

    private func drop(_ id: UUID) {
        inputKeys[id] = nil
        store.responder?.release(id)
        store.removePending(id)
    }

    // MARK: - Step building

    private func sessionId(_ p: [String: Any]) -> String {
        (p["session_id"] as? String) ?? (p["conversation_id"] as? String) ?? "unknown"
    }

    static func host(_ env: [String: Any]) -> SessionHost {
        func s(_ k: String) -> String? { (env[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        return SessionHost(bundleId: s("bundle_id"), termProgram: s("term_program"),
                           termSessionId: s("term_session_id"), itermSessionId: s("iterm_session_id"), tty: s("tty"))
    }

    /// Which tool kinds make the pet type (edits and shell runs); everything else only counts as activity.
    static func toolKind(_ k: AgentStep.Kind) -> ToolKind {
        switch k {
        case .edit, .write: .edit
        case .run: .run
        default: .other
        }
    }

    func makeStep(tool: String, input: [String: Any], at now: Date) -> AgentStep {
        let file = input["file_path"] as? String ?? input["path"] as? String ?? input["notebook_path"] as? String
        let base = file.map { URL(fileURLWithPath: $0).lastPathComponent }
        func step(_ kind: AgentStep.Kind, _ title: String, detail: String? = nil, diff: FileDiff? = nil) -> AgentStep {
            AgentStep(id: UUID(), date: now, kind: kind, title: title, detail: detail, diff: diff)
        }
        switch tool {
        case "Read":
            return step(.read, "Read \(base ?? "file")", detail: file)
        case "LS":
            return step(.read, "List \(base ?? "directory")", detail: file)
        case "Edit", "MultiEdit":
            let d = Self.buildDiff(tool: tool, input: input)
            return step(.edit, "Edit \(base ?? "file")" + Self.counts(d), detail: file, diff: d)
        case "NotebookEdit":
            return step(.edit, "Edit \(base ?? "notebook")", detail: file)
        case "Write":
            let d = Self.buildDiff(tool: tool, input: input)
            return step(.write, "Write \(base ?? "file")" + Self.counts(d), detail: file, diff: d)
        case "Bash":
            let cmd = input["command"] as? String ?? ""
            return step(.run, "Run " + Self.oneLine(cmd, limit: 60), detail: cmd.isEmpty ? nil : cmd)
        case "Grep":
            let pat = input["pattern"] as? String ?? ""
            return step(.search, "Search " + Self.oneLine(pat, limit: 50), detail: input["path"] as? String)
        case "Glob":
            let pat = input["pattern"] as? String ?? ""
            return step(.search, "Find " + Self.oneLine(pat, limit: 50), detail: input["path"] as? String)
        case "WebFetch":
            let url = input["url"] as? String ?? ""
            return step(.web, "Fetch " + (URL(string: url)?.host ?? Self.oneLine(url, limit: 50)), detail: url)
        case "WebSearch":
            return step(.web, "Search web: " + Self.oneLine(input["query"] as? String ?? "", limit: 50))
        case "Task", "Agent":
            let d = input["description"] as? String ?? input["subagent_type"] as? String ?? ""
            return step(.task, "Agent" + (d.isEmpty ? "" : ": " + Self.oneLine(d, limit: 50)), detail: input["prompt"] as? String)
        case "TodoWrite":
            return step(.task, "Update tasks")
        default:
            if tool.hasPrefix("mcp__") {
                let parts = tool.dropFirst(5).components(separatedBy: "__")
                let title = parts.count >= 2 ? "\(parts[0]) · \(parts.dropFirst().joined(separator: "__"))" : String(tool.dropFirst(5))
                return step(.other, title)
            }
            return step(.other, tool)
        }
    }

    private static func counts(_ d: FileDiff?) -> String {
        guard let d else { return "" }
        return d.isNewFile ? " +\(d.added)" : " +\(d.added) -\(d.removed)"
    }

    static func buildDiff(tool: String, input: [String: Any]) -> FileDiff? {
        switch tool {
        case "Edit":
            guard let old = input["old_string"] as? String, let new = input["new_string"] as? String,
                  let path = input["file_path"] as? String, !old.isEmpty || !new.isEmpty else { return nil }
            let d = DiffEngine.fromEdit(old: old, new: new, path: path)
            return (d.added > 0 || d.removed > 0) ? d : nil
        case "MultiEdit":
            guard let path = input["file_path"] as? String,
                  let edits = input["edits"] as? [[String: Any]], !edits.isEmpty else { return nil }
            var added = 0, removed = 0, hunks: [DiffHunk] = [], large = false
            for e in edits {
                guard let old = e["old_string"] as? String, let new = e["new_string"] as? String else { continue }
                let d = DiffEngine.fromEdit(old: old, new: new, path: path)
                added += d.added; removed += d.removed; hunks += d.hunks; large = large || d.tooLarge
            }
            guard added > 0 || removed > 0 else { return nil }
            return FileDiff(path: path, added: added, removed: removed, hunks: hunks, tooLarge: large, isNewFile: false)
        case "Write":
            guard let path = input["file_path"] as? String, let c = input["content"] as? String, !c.isEmpty else { return nil }
            let d = DiffEngine.fromNew(content: c, path: path)
            return (d.added > 0 || d.removed > 0) ? d : nil
        default:
            return nil
        }
    }

    static func summary(tool: String, input: [String: Any]) -> String {
        for k in ["command", "file_path", "path", "notebook_path", "url", "query", "pattern", "description"] {
            if let s = input[k] as? String, !s.isEmpty { return oneLine(s, limit: 200) }
        }
        return tool
    }

    static func prettyJSON(_ input: [String: Any]) -> String? {
        guard !input.isEmpty, JSONSerialization.isValidJSONObject(input),
              let d = try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else { return nil }
        return s.count > 4000 ? String(s.prefix(4000)) + "…" : s
    }

    static func inputKey(tool: String, input: [String: Any]) -> String {
        var s = ""
        if JSONSerialization.isValidJSONObject(input),
           let d = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]) {
            s = String(decoding: d, as: UTF8.self)
        }
        return tool + "|" + s
    }

    static func oneLine(_ text: String, limit: Int) -> String {
        let c = text.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return c.count > limit ? String(c.prefix(limit)) + "…" : c
    }
}
