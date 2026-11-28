import Foundation

// Temp-dir tests for the Codex installer, hooks.json merge and payload adapter. Never touches ~/.codex.
// Fixtures are HAND-WRITTEN from the Codex hooks docs (no payload was recorded from a live Codex).
@main
enum CodexTests {
    nonisolated(unsafe) static var failures = 0
    static var fm: FileManager { .default }

    static func check(_ ok: Bool, _ msg: String, line: Int = #line) {
        if !ok { failures += 1; print("FAIL (line \(line)): \(msg)") }
    }
    static func obj(_ s: String) -> [String: Any] { (try! JSONSerialization.jsonObject(with: Data(s.utf8))) as! [String: Any] }
    static func json(_ url: URL) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]) ?? [:] }
    static func backups(_ dir: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("hooks.json.bak-") }
    }
    static func groups(_ s: [String: Any], _ event: String) -> [[String: Any]] {
        ((s["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }
    /// Canonical JSON text of a value, for semantic equality.
    static func canon(_ v: Any) -> String {
        guard JSONSerialization.isValidJSONObject(v), let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]) else { return "?" }
        return String(decoding: d, as: UTF8.self)
    }

    // The user's real hooks.json (impeccable), verbatim.
    static let impeccable = """
    {
      "hooks": {
        "PostToolUse": [
          {
            "matcher": "Edit|Write|apply_patch",
            "hooks": [
              {
                "type": "command",
                "command": "[ ! -f '/Users/example/.agents/skills/impeccable/scripts/hook.mjs' ] || node '/Users/example/.agents/skills/impeccable/scripts/hook.mjs'",
                "timeout": 5,
                "statusMessage": "Checking UI changes",
                "commandWindows": "if exist \\"/Users/example/.agents/skills/impeccable/scripts/hook.mjs\\" (node \\"/Users/example/.agents/skills/impeccable/scripts/hook.mjs\\" & exit /b)"
              }
            ]
          }
        ],
        "Stop": [
          {
            "hooks": [
              { "type": "command", "command": "node '/x/hook.mjs'", "timeout": 30, "statusMessage": "Design deep pass" }
            ]
          }
        ]
      }
    }
    """

    static func main() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("pengu-codex-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let codex = root.appendingPathComponent("codex")
        try fm.createDirectory(at: codex, withIntermediateDirectories: true)
        let hooks = codex.appendingPathComponent("hooks.json")
        let config = codex.appendingPathComponent("config.toml")
        let bundled = root.appendingPathComponent("bundle-pengu-hook")
        try Data("#!/bin/sh\necho v1\n".utf8).write(to: bundled)
        let stable = root.appendingPathComponent("Support/Pengu/bin/pengu-hook")
        let inst = CodexInstaller(hooksURL: hooks, configURL: config, stableHelperURL: stable, bundledHelperURL: bundled)
        let nEvents = CodexHooksFile.events.count

        // 1. Install into an empty dir (no hooks.json).
        var rep = try inst.report()
        check(rep.status == .notConnected && !rep.settingsExists && rep.unreviewedCount == 0, "fresh report")
        var pv = try inst.preview(.install)
        check(pv.hasChanges && pv.willCreateFile, "fresh preview creates")
        check(!fm.fileExists(atPath: hooks.path), "preview writes nothing")
        var res = try inst.apply(pv)
        check(res.backup == nil && res.createdFile, "fresh: no backup, created")
        check(fm.fileExists(atPath: stable.path) && fm.isExecutableFile(atPath: stable.path), "helper copied, executable")
        var s = json(hooks)
        for (event, timeout) in CodexHooksFile.events {
            let g = groups(s, event)
            let h = (g.first?["hooks"] as? [[String: Any]])?.first
            check(g.count == 1 && h?["type"] as? String == "command" && (h?["timeout"] as? Int) == timeout, "\(event) installed with timeout \(timeout)")
            check((h?["command"] as? String) == "\"\(stable.path)\" --agent codex", "\(event) command carries --agent codex")
        }
        check((s["hooks"] as? [String: Any])?.count == nEvents, "only the expected events")
        check(groups(s, "PermissionRequest").first?["matcher"] == nil, "permission hook has no matcher")
        rep = try inst.report()
        check(rep.status == .connected && rep.settingsExists, "connected after install")
        check(rep.unreviewedCount == nEvents, "no trust record yet: all \(nEvents) unreviewed (got \(rep.unreviewedCount))")

        // 2. Idempotent re-install.
        pv = try inst.preview(.install)
        check(!pv.hasChanges, "re-install: no changes")
        let bytesBefore = try Data(contentsOf: hooks)
        res = try inst.apply(pv)
        let bytesAfter = try Data(contentsOf: hooks)
        check(res.backup == nil && bytesAfter == bytesBefore, "re-install writes nothing")

        // 3. Uninstall from a Pengu-only file removes the file's hooks (file stays, valid JSON).
        pv = try inst.preview(.uninstall)
        check(pv.hasChanges, "uninstall has changes")
        res = try inst.apply(pv)
        check(res.backup != nil && backups(codex).count == 1, "uninstall wrote a backup")
        s = json(hooks)
        check(s["hooks"] == nil && s.isEmpty, "uninstall left no hooks key")
        check(try inst.report().status == .notConnected, "disconnected")
        try fm.removeItem(at: hooks)
        for b in backups(codex) { try fm.removeItem(at: codex.appendingPathComponent(b)) }

        // 4. Existing impeccable hook preserved; Pengu appended AFTER it (trust indices unchanged).
        try Data(impeccable.utf8).write(to: hooks)
        let original = obj(impeccable)
        pv = try inst.preview(.install)
        check(!pv.willCreateFile && pv.hasChanges, "install into existing file")
        check(pv.diff.contains { $0.kind == .added } && !pv.diff.contains { $0.kind == .removed }, "diff is additions only")
        res = try inst.apply(pv)
        check(res.backup != nil && backups(codex).count == 1, "backup written")
        if let b = res.backup { check((try Data(contentsOf: b)) == Data(impeccable.utf8), "backup is the exact original bytes") }
        s = json(hooks)
        for event in ["PostToolUse", "Stop"] {
            let origGroup = groups(original, event)[0]
            check(canon(groups(s, event)[0]) == canon(origGroup), "impeccable \(event) group preserved (index 0, semantically identical)")
            check(groups(s, event).count == 2, "\(event): Pengu group appended after the user's")
        }
        let imp = ((groups(s, "PostToolUse")[0]["hooks"] as? [[String: Any]])?[0]) ?? [:]
        check(imp["commandWindows"] as? String == (((groups(original, "PostToolUse")[0]["hooks"] as? [[String: Any]])?[0])?["commandWindows"] as? String), "commandWindows string intact")
        check(imp["statusMessage"] as? String == "Checking UI changes", "statusMessage intact")
        check(try inst.report().status == .connected, "connected alongside impeccable")
        // Trust keys: only Pengu entries are 'unreviewed'; the user's own are not counted.
        try Data("""
        [hooks.state."\(hooks.path):post_tool_use:0:0"]
        trusted_hash = "sha256:aa"

        [hooks.state."\(hooks.path):stop:1:0"]
        trusted_hash = "sha256:bb"
        """.utf8).write(to: config)
        check(try inst.report().unreviewedCount == nEvents - 1, "trust record for stop:1:0 counted (unreviewed \(try inst.report().unreviewedCount))")

        // 5. Idempotent again with other content, and unknown keys survive.
        pv = try inst.preview(.install)
        check(!pv.hasChanges, "re-install over mixed file: no changes")

        // 6. Uninstall removes only Pengu.
        pv = try inst.preview(.uninstall)
        res = try inst.apply(pv)
        s = json(hooks)
        check(canon(s) == canon(original), "uninstall restores the user's file semantically")
        check(backups(codex).count == 2, "second backup")

        // 7. Unknown top-level keys and unknown events are preserved.
        let extra = #"{"version":3,"hooks":{"PreCompact":[{"hooks":[{"type":"command","command":"echo hi"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo pre","timeout":3,"async":true}]}]}}"#
        try Data(extra.utf8).write(to: hooks)
        _ = try inst.apply(try inst.preview(.install))
        s = json(hooks)
        check(s["version"] as? Int == 3, "unknown top-level key kept")
        check(groups(s, "PreCompact").count == 1, "unknown event kept")
        check(groups(s, "PreToolUse").count == 2 && canon(groups(s, "PreToolUse")[0]) == canon(groups(obj(extra), "PreToolUse")[0]), "user PreToolUse (matcher, async) kept at index 0")
        _ = try inst.apply(try inst.preview(.uninstall))
        check(canon(json(hooks)) == canon(obj(extra)), "uninstall restores that file")

        // 8. Stale-file refusal.
        try Data(impeccable.utf8).write(to: hooks)
        pv = try inst.preview(.install)
        let edited = impeccable.replacingOccurrences(of: "\"timeout\": 30", with: "\"timeout\": 31")
        try Data(edited.utf8).write(to: hooks)
        do { _ = try inst.apply(pv); check(false, "stale apply must throw") }
        catch let e as ClaudeSettingsFile.Failure { check(e == .changed("hooks.json"), "stale -> .changed") }
        check((try Data(contentsOf: hooks)) == Data(edited.utf8), "stale: file untouched")
        // Stale also when the file was created after a 'fresh' preview.
        try fm.removeItem(at: hooks)
        pv = try inst.preview(.install)
        try Data("{}".utf8).write(to: hooks)
        do { _ = try inst.apply(pv); check(false, "created-meanwhile must throw") } catch { check(true, "") }
        check((try Data(contentsOf: hooks)) == Data("{}".utf8), "created-meanwhile: untouched")

        // 9. Damaged / odd JSON refused, never overwritten.
        for bad in ["{ not json", "[1,2]", #"{"hooks":[1]}"#, #"{"hooks":{"Stop":"x"}}"#] {
            try Data(bad.utf8).write(to: hooks)
            do { _ = try inst.preview(.install); check(false, "must refuse: \(bad)") } catch { check(true, "") }
            do { _ = try inst.report(); if bad.hasPrefix("{\"hooks") { check(true, "") } else { check(false, "report must refuse: \(bad)") } } catch { check(true, "") }
            check((try Data(contentsOf: hooks)) == Data(bad.utf8), "damaged file untouched: \(bad)")
        }

        // 10. Missing bundled helper: nothing written.
        try? fm.removeItem(at: hooks)
        let noHelper = CodexInstaller(hooksURL: hooks, configURL: config, stableHelperURL: root.appendingPathComponent("nb/pengu-hook"),
                                      bundledHelperURL: root.appendingPathComponent("nonexistent"))
        do { _ = try noHelper.apply(try noHelper.preview(.install)); check(false, "missing helper must throw") }
        catch let e as HookInstaller.Failure { check(e == .helperMissing(root.appendingPathComponent("nonexistent").path), "helperMissing") }
        check(!fm.fileExists(atPath: hooks.path), "missing helper: hooks.json not created")

        // 11. needsUpdate when the helper moved; update replaces Pengu entries only.
        try Data(impeccable.utf8).write(to: hooks)
        _ = try inst.apply(try inst.preview(.install))
        let moved = CodexInstaller(hooksURL: hooks, configURL: config, stableHelperURL: root.appendingPathComponent("elsewhere/pengu-hook"),
                                   bundledHelperURL: bundled)
        check(try moved.report().status == .needsUpdate, "needsUpdate when helper path changed")
        _ = try moved.apply(try moved.preview(.install))
        s = json(hooks)
        check(try moved.report().status == .connected && groups(s, "Stop").count == 2 && groups(s, "PostToolUse").count == 2, "update leaves one Pengu group per event")
        check(canon(groups(s, "Stop")[0]) == canon(groups(obj(impeccable), "Stop")[0]), "user group still first after update")

        // 12. config.toml helpers.
        check(CodexConfigToml.hooksDisabled(in: "[features]\nhooks = false\n"), "hooks=false detected")
        check(CodexConfigToml.hooksDisabled(in: "[features]\ncodex_hooks = false # off\n"), "codex_hooks=false detected")
        check(!CodexConfigToml.hooksDisabled(in: "[features]\nhooks = true\n"), "hooks=true ok")
        check(!CodexConfigToml.hooksDisabled(in: "[other]\nhooks = false\n"), "other table ignored")
        check(!CodexConfigToml.hooksDisabled(in: ""), "empty ok")
        check(CodexConfigToml.trustedKeys(in: "[hooks.state.\"/a/hooks.json:stop:0:0\"]\ntrusted_hash = \"sha256:1\"\n[x]\ntrusted_hash=\"no\"\n") == ["/a/hooks.json:stop:0:0"], "trustedKeys")
        check(CodexHooksFile.snakeCase("PermissionRequest") == "permission_request" && CodexHooksFile.snakeCase("Stop") == "stop", "snakeCase")

        try duplicateAndCleanupTests(root: root, bundled: bundled)
        adapterTests()
        if failures > 0 { print("\(failures) FAILED"); exit(1) }
        print("PASS")
    }

    static func duplicateAndCleanupTests(root: URL, bundled: URL) throws {
        let d = root.appendingPathComponent("dup")
        try fm.createDirectory(at: d, withIntermediateDirectories: true)
        let hooks = d.appendingPathComponent("hooks.json"), config = d.appendingPathComponent("config.toml")
        let sys = d.appendingPathComponent("etc-hooks.json")
        let stable = d.appendingPathComponent("Support/pengu-hook")
        let other = d.appendingPathComponent("claude-settings.json")
        var inst = CodexInstaller(hooksURL: hooks, configURL: config, stableHelperURL: stable, bundledHelperURL: bundled,
                                  otherAgentFiles: [other], extraHookFiles: [sys, hooks])
        check(try inst.report().duplicateSources.isEmpty, "no duplicates on a clean setup")
        // inline [hooks] in config.toml
        check(CodexConfigToml.hasInlinePenguHook(in: "[[hooks.Stop]]\n[[hooks.Stop.hooks]]\ntype = \"command\"\ncommand = \"'/h/pengu-hook' --agent codex\"\n"), "inline hook detected")
        check(CodexConfigToml.hasInlinePenguHook(in: "hooks = { Stop = [{ command = \"pengu-hook\" }] }"), "inline table detected")
        check(!CodexConfigToml.hasInlinePenguHook(in: "# command = \"pengu-hook\"\n[hooks.state.\"/a/hooks.json:stop:0:0\"]\ntrusted_hash = \"x\"\n"), "comment and trust record ignored")
        check(!CodexConfigToml.hasInlinePenguHook(in: "[hooks.state.\"/h/pengu-hook\"]\n"), "state tables ignored")
        check(!CodexConfigToml.hasInlinePenguHook(in: ""), "empty config")
        try Data("[[hooks.Stop.hooks]]\ncommand = \"'/h/pengu-hook' --agent codex\" # dup\n".utf8).write(to: config)
        try Data("{\"hooks\":{\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"/h/pengu-hook --agent codex\"}]}]}}".utf8).write(to: sys)
        let before = try Data(contentsOf: config)
        var rep = try inst.report()
        check(rep.duplicateSources == ["config.toml (inline [hooks])", sys.path], "duplicates reported: \(rep.duplicateSources)")
        check(try Data(contentsOf: config) == before && !fm.fileExists(atPath: hooks.path), "detection is read only")
        // the user-level hooks.json itself is not a duplicate of itself
        try Data("{\"hooks\":{}}".utf8).write(to: sys)
        try fm.removeItem(at: config)
        check(try inst.report().duplicateSources.isEmpty, "cleared when removed")

        // Uninstall removes the shared helper copy only when no agent file still has a pengu-hook command.
        try Data("{}".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.install))
        check(fm.fileExists(atPath: stable.path), "helper installed")
        try Data("{\"hooks\":{\"Stop\":[{\"hooks\":[{\"command\":\"'/h/pengu-hook'\"}]}]}}".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(fm.fileExists(atPath: stable.path), "codex uninstall keeps helper while claude file references it")
        _ = try inst.apply(try inst.preview(.install))
        try Data("{}".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(!fm.fileExists(atPath: stable.path), "codex uninstall removes helper when unused")
        rep = try inst.report()
        check(rep.status == .notConnected, "disconnected after uninstall")
    }

    // MARK: - Adapter (fixtures hand-written from docs)

    static func norm(_ s: String) -> [String: Any] { CodexPayloadAdapter.normalise(obj(s)) }
    static let env = #""pengu_env":{"agent":"codex","cwd":"/p","tty":"/dev/ttys001"}"#

    static func adapterTests() {
        let base = #""session_id":"019a-x","transcript_path":"/t.jsonl","cwd":"/p","model":"gpt-5","permission_mode":"default""#
        // Non-codex payloads untouched (even apply_patch named).
        let claude = obj(#"{"hook_event_name":"PreToolUse","tool_name":"apply_patch","tool_input":{"command":"*** Update File: a"},"pengu_env":{"agent":"claude"}}"#)
        check(canon(CodexPayloadAdapter.normalise(claude)) == canon(claude), "non-codex payload unchanged")

        // Events that pass through unchanged.
        for body in [
            #""hook_event_name":"SessionStart","source":"startup""#,
            #""hook_event_name":"UserPromptSubmit","turn_id":"t1","prompt":"fix it""#,
            #""hook_event_name":"PreToolUse","turn_id":"t1","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"ls"}"#,
            #""hook_event_name":"PostToolUse","turn_id":"t1","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"ls"},"tool_response":{"output":"x"}"#,
            #""hook_event_name":"PermissionRequest","turn_id":"t1","tool_name":"Bash","tool_input":{"command":"rm x","description":"remove"}"#,
            #""hook_event_name":"PreToolUse","tool_use_id":"c2","tool_name":"mcp__fs__read","tool_input":{"path":"/a"}"#,
            #""hook_event_name":"Stop","turn_id":"t1","stop_hook_active":false,"last_assistant_message":"Done.""#,
            #""hook_event_name":"Interrupt","turn_id":"t1""#,
            #""hook_event_name":"SessionEnd","reason":"other""#,
        ] {
            let src = obj("{\(base),\(body),\(env)}")
            check(canon(CodexPayloadAdapter.normalise(src)) == canon(src), "passthrough: \(src["hook_event_name"] ?? "?") \(src["tool_name"] ?? "")")
        }

        // apply_patch: update -> Edit + file_path.
        let upd = "*** Begin Patch\\n*** Update File: src/a.swift\\n@@\\n-old\\n+new\\n*** End Patch"
        var p = norm(#"{\#(base),"hook_event_name":"PreToolUse","tool_use_id":"c3","tool_name":"apply_patch","tool_input":{"command":"\#(upd)"},\#(env)}"#)
        var input = p["tool_input"] as? [String: Any] ?? [:]
        check(p["tool_name"] as? String == "Edit" && input["file_path"] as? String == "src/a.swift", "apply_patch update -> Edit file_path")
        check(input["command"] as? String == upd.replacingOccurrences(of: "\\n", with: "\n"), "patch text kept as command")
        check((p["pengu_env"] as? [String: Any])?["codex_tool_name"] as? String == "apply_patch", "original tool name kept")
        // add -> Write with content.
        let add = "*** Begin Patch\\n*** Add File: n.txt\\n+one\\n+two\\n*** End Patch"
        p = norm(#"{\#(base),"hook_event_name":"PermissionRequest","tool_name":"apply_patch","tool_input":{"command":"\#(add)"},\#(env)}"#)
        input = p["tool_input"] as? [String: Any] ?? [:]
        check(p["tool_name"] as? String == "Write" && input["file_path"] as? String == "n.txt" && input["content"] as? String == "one\ntwo\n", "apply_patch add -> Write with content")
        // multi-file -> Edit of the first.
        let multi = "*** Begin Patch\\n*** Add File: n.txt\\n+x\\n*** Delete File: old.txt\\n*** End Patch"
        p = norm(#"{\#(base),"hook_event_name":"PostToolUse","tool_name":"apply_patch","tool_input":{"command":"\#(multi)"},"tool_response":{},\#(env)}"#)
        check(p["tool_name"] as? String == "Edit" && ((p["tool_input"] as? [String: Any])?["file_path"] as? String) == "n.txt", "multi-file patch -> Edit first file")
        // garbage patch -> Edit, no crash.
        p = norm(#"{\#(base),"hook_event_name":"PreToolUse","tool_name":"apply_patch","tool_input":{},\#(env)}"#)
        check(p["tool_name"] as? String == "Edit", "empty apply_patch input -> Edit")
        // Pre, Post and Permission of the same patch normalise to the same tool+input (stale dismissal key).
        func key(_ ev: String) -> String {
            let q = norm(#"{\#(base),"hook_event_name":"\#(ev)","tool_name":"apply_patch","tool_input":{"command":"\#(upd)"},\#(env)}"#)
            return canon(q["tool_input"] as Any) + (q["tool_name"] as? String ?? "")
        }
        check(key("PreToolUse") == key("PostToolUse") && key("PostToolUse") == key("PermissionRequest"), "Pre/Post/Permission normalise identically")
        check(CodexPayloadAdapter.patchFiles("*** Update File: a\n*** Update File: b").map(\.path) == ["a", "b"], "patchFiles order")

        // Permission reply encoding.
        check(canon(CodexPayloadAdapter.permissionReply(decision: "allow") as Any) == #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#, "reply allow")
        check(canon(CodexPayloadAdapter.permissionReply(decision: "always") as Any) == canon(CodexPayloadAdapter.permissionReply(decision: "allow") as Any), "reply always == allow (no updatedPermissions)")
        check(canon(CodexPayloadAdapter.permissionReply(decision: "deny") as Any) == #"{"hookSpecificOutput":{"decision":{"behavior":"deny","message":"Denied from Pengu"},"hookEventName":"PermissionRequest"}}"#, "reply deny")
        check(CodexPayloadAdapter.permissionReply(decision: "release") == nil, "reply release -> nil (no output)")
    }
}
