import Foundation

// Maps agy (Google Antigravity CLI) hook payloads onto the vocabulary AgentEventRouter already
// understands (Claude Code's: hook_event_name, session_id, tool_name, tool_input, ...), and encodes
// the replies agy expects. Pure Foundation, no I/O. The wiring (call `normalize` from
// AgentEventRouter.handle when pengu_env.agent == "antigravity") is a proposed shared edit.
//
// agy payload (camelCase, stdin): conversationId, workspacePaths, transcriptPath, modelName,
// lastUserInput, hookEventName, cwd, + toolCall{id,name,args}, stepIdx, error (tool events),
// invocationNum (PreInvocation), terminationReason / error (Stop).

struct AntigravityAdapter: Sendable {

    static let agent = "antigravity"

    /// agy tool names (lowercase step type) that need approval on the Pengu card when the installer
    /// is run with approvals on. MUST match `agyGatedTools` in Sources/PenguHook/main.swift.
    static let gatedTools: Set<String> = [
        "run_command", "write_to_file", "replace_file_content", "multi_replace_file_content",
        "edit_file", "write_file",
    ]

    static func isAntigravity(_ payload: [String: Any]) -> Bool {
        (payload["pengu_env"] as? [String: Any])?["agent"] as? String == agent
    }

    /// Conversations with an open turn. agy has no "prompt submitted" hook: PreInvocation fires before
    /// EVERY model call, so only the first one after a Stop counts as a new prompt.
    private var openTurns: Set<String> = []

    init() {}

    /// Router-vocabulary payload, or nil when the event carries nothing for the card (repeat
    /// PreInvocation, PostInvocation, unknown events). `isPermission` = the helper is waiting for a decision.
    mutating func normalize(_ raw: [String: Any], isPermission: Bool = false) -> [String: Any]? {
        var out = raw
        let event = (raw["hookEventName"] as? String) ?? ""
        let sid = (raw["conversationId"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "unknown"
        out["session_id"] = sid
        if (raw["cwd"] as? String)?.isEmpty != false {
            let ws = (raw["workspacePaths"] as? [String])?.first
            let env = (raw["pengu_env"] as? [String: Any])?["cwd"] as? String
            if let c = ws ?? env, !c.isEmpty { out["cwd"] = c }
        }
        if let call = raw["toolCall"] as? [String: Any], let name = call["name"] as? String {
            let mapped = Self.mapTool(name: name, args: call["args"] as? [String: Any] ?? [:])
            out["tool_name"] = mapped.name
            out["tool_input"] = mapped.input
            if let id = call["id"] as? String { out["tool_use_id"] = id }
        }

        if isPermission {
            openTurn(sid)
            out["hook_event_name"] = "PreToolUse"
            return out
        }

        switch event {
        case "SessionStart":
            openTurns.remove(sid)
            out["hook_event_name"] = "SessionStart"
        case "PreInvocation":
            guard !openTurns.contains(sid) else { return nil }
            openTurn(sid)
            out["hook_event_name"] = "UserPromptSubmit"
            if let p = raw["lastUserInput"] as? String, !p.isEmpty { out["prompt"] = p }
        case "PreToolUse":
            openTurn(sid)
            guard out["tool_name"] != nil else { return nil }
            out["hook_event_name"] = "PreToolUse"
        case "PostToolUse":
            openTurn(sid)
            guard out["tool_name"] != nil else { return nil }
            if let err = raw["error"] as? String, !err.isEmpty {
                out["hook_event_name"] = "PostToolUseFailure"
                out["error"] = err
            } else {
                out["hook_event_name"] = "PostToolUse"
            }
        case "Stop":
            openTurns.remove(sid)
            switch raw["terminationReason"] as? String ?? "" {
            case "ERROR":
                out["hook_event_name"] = "StopFailure"
                if (raw["error"] as? String)?.isEmpty != false { out["error"] = "Request failed" }
            case "USER_CANCELED":
                out["hook_event_name"] = "Interrupt"
            default:
                out["hook_event_name"] = "Stop"
            }
        default:
            return nil   // PostInvocation and anything new
        }
        return out
    }

    private mutating func openTurn(_ sid: String) {
        if openTurns.count > 500 { openTurns.removeAll() }
        openTurns.insert(sid)
    }

    // MARK: - Tool vocabulary

    /// agy tool -> (Claude-style tool name, Claude-style input). The original args are kept in the
    /// input too, so the card's detail view shows everything agy sent. Argument names other than
    /// CommandLine / TargetFile / CodeContent / TargetContent / ReplacementContent / ReplacementChunks /
    /// Url / Query come from agy's own prompt examples or are guesses; lookups are tolerant.
    static func mapTool(name: String, args: [String: Any]) -> (name: String, input: [String: Any]) {
        var input = args
        func str(_ keys: [String]) -> String? {
            for k in keys {
                for (key, value) in args where key.lowercased() == k.lowercased() {
                    if let s = value as? String, !s.isEmpty { return s }
                }
            }
            return nil
        }
        let path = str(["TargetFile", "AbsolutePath", "FilePath", "File", "Path", "SearchPath", "DirectoryPath", "Directory"])
        switch name {
        case "run_command", "shell_exec":
            if let c = str(["CommandLine", "Command"]) { input["command"] = c }
            return ("Bash", input)
        case "write_to_file", "write_file":
            if let p = path { input["file_path"] = p }
            if let c = str(["CodeContent", "Content"]) { input["content"] = c }
            return ("Write", input)
        case "replace_file_content", "edit_file":
            if let p = path { input["file_path"] = p }
            if let o = str(["TargetContent", "OldString"]) { input["old_string"] = o }
            if let n = str(["ReplacementContent", "NewString"]) { input["new_string"] = n }
            return ("Edit", input)
        case "multi_replace_file_content":
            if let p = path { input["file_path"] = p }
            var edits: [[String: Any]] = []
            for chunk in (args["ReplacementChunks"] as? [[String: Any]]) ?? [] {
                if let o = chunk["TargetContent"] as? String, let n = chunk["ReplacementContent"] as? String {
                    edits.append(["old_string": o, "new_string": n])
                }
            }
            if !edits.isEmpty { input["edits"] = edits }
            return ("MultiEdit", input)
        case "view_file", "read_file", "view_file_outline":
            if let p = path { input["file_path"] = p }
            return ("Read", input)
        case "list_dir":
            if let p = path { input["path"] = p }
            return ("LS", input)
        case "grep_search":
            if let q = str(["Query", "Pattern", "SearchPattern"]) { input["pattern"] = q }
            if let p = path { input["path"] = p }
            return ("Grep", input)
        case "find_by_name":
            if let q = str(["Pattern", "Query", "Name"]) { input["pattern"] = q }
            if let p = path { input["path"] = p }
            return ("Glob", input)
        case "read_url_content":
            if let u = str(["Url", "URL"]) { input["url"] = u }
            return ("WebFetch", input)
        case "search_web":
            if let q = str(["Query", "query"]) { input["query"] = q }
            return ("WebSearch", input)
        case "invoke_subagent":
            return ("Task", input)
        default:
            return (name, input)
        }
    }
}

// MARK: - Reply encoding

/// What agy reads from the hook's stdout. Mirrors the helper (Sources/PenguHook/main.swift), which
/// cannot import app code; Tests/test-antigravity.sh checks both sides produce the same bytes.
enum AntigravityReply {

    /// PreToolUse reply for a Pengu decision. nil (no decision / released / app away) = "ask": agy keeps
    /// its own permission prompt. Per agy's docs "ask" respects the user's Always Allow cache; the
    /// Coucou relay notes that an empty object on PreToolUse is read as a denial, so never send `{}` there.
    static func preToolUse(_ decision: PermissionDecision?) -> [String: Any] {
        switch decision {
        case .allow?, .always?: return ["decision": "allow"]
        case .deny?: return ["decision": "deny", "reason": "Denied from Pengu"]
        case nil: return ["decision": "ask"]
        }
    }

    /// Every other event: nothing to say (PostToolUse "expects an empty JSON object"; Stop/others: not "continue").
    static var neutral: [String: Any] { [:] }

    static func reply(event: String, decision: PermissionDecision? = nil) -> [String: Any] {
        event == "PreToolUse" ? preToolUse(decision) : neutral
    }

    static func encode(_ object: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }
}
