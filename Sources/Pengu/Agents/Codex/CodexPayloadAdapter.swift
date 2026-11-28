import Foundation

// Codex hook payload -> the shape AgentEventRouter already understands (Claude's).
//
// Codex stdin already uses Claude's key names (session_id, cwd, hook_event_name, tool_name, tool_input,
// tool_use_id, prompt, last_assistant_message), so most events pass through untouched. What differs:
//  - the file-edit tool is "apply_patch" with tool_input.command = the patch text (Claude: Edit/Write + file_path).
//    It is normalised to Edit/Write with file_path (and content for a pure "Add File"), so the card shows
//    "Edit foo.swift" and the pet types. The original name is kept in pengu_env.codex_tool_name.
//  - Codex has no permission_suggestions: the router's canAlways stays false (no "Always" button).
//  - Codex has no Notification / StopFailure / PostToolUseFailure events: nothing to map.
// Pure functions, no I/O. Unknown payloads pass through unchanged.

enum CodexPayloadAdapter {

    static func isCodex(_ payload: [String: Any]) -> Bool {
        (payload["pengu_env"] as? [String: Any])?["agent"] as? String == "codex"
    }

    /// Router entry point: returns the payload unchanged unless it came from Codex.
    static func normalise(_ payload: [String: Any]) -> [String: Any] {
        guard isCodex(payload) else { return payload }
        var p = payload
        guard let tool = p["tool_name"] as? String, tool == "apply_patch" else { return p }
        var input = p["tool_input"] as? [String: Any] ?? [:]
        let patch = input["command"] as? String ?? input["input"] as? String ?? ""
        let files = patchFiles(patch)
        var env = p["pengu_env"] as? [String: Any] ?? [:]
        env["codex_tool_name"] = tool
        p["pengu_env"] = env
        guard let first = files.first else { p["tool_name"] = "Edit"; return p }
        input["file_path"] = first.path
        if files.count == 1, first.kind == .add, let content = addedContent(patch) { input["content"] = content }
        p["tool_input"] = input
        p["tool_name"] = (files.count == 1 && first.kind == .add) ? "Write" : "Edit"
        return p
    }

    // MARK: - apply_patch parsing

    struct PatchFile: Equatable { enum Kind { case add, update, delete }; let kind: Kind; let path: String }

    /// "*** Add File: p" / "*** Update File: p" / "*** Delete File: p" headers, in order.
    static func patchFiles(_ patch: String) -> [PatchFile] {
        var out: [PatchFile] = []
        for line in patch.components(separatedBy: "\n") {
            for (prefix, kind) in [("*** Add File: ", PatchFile.Kind.add), ("*** Update File: ", .update), ("*** Delete File: ", .delete)]
            where line.hasPrefix(prefix) {
                let path = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if !path.isEmpty { out.append(PatchFile(kind: kind, path: path)) }
            }
        }
        return out
    }

    /// The "+" lines of an Add File section, without the "+".
    static func addedContent(_ patch: String) -> String? {
        var lines: [String] = []
        var inAdd = false
        for line in patch.components(separatedBy: "\n") {
            if line.hasPrefix("*** Add File: ") { inAdd = true; continue }
            if line.hasPrefix("*** ") { inAdd = false; continue }
            if inAdd, line.hasPrefix("+") { lines.append(String(line.dropFirst())) }
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Permission reply (documents what pengu-hook --agent codex prints; tests check the real helper too)

    /// The stdout JSON for a card decision ("allow" | "always" | "deny"). nil = print nothing (Codex's own prompt).
    /// "always" is a plain allow: Codex fails closed on updatedPermissions.
    static func permissionReply(decision: String) -> [String: Any]? {
        switch decision {
        case "allow", "always":
            return ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]]
        case "deny":
            return ["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                           "decision": ["behavior": "deny", "message": "Denied from Pengu"]]]
        default:
            return nil
        }
    }
}
