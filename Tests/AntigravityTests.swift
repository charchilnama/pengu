import Foundation

// Temp-dir tests for AntigravityHooksFile + AntigravityInstaller + AntigravityAdapter.
// Never touches ~/.gemini. Fixtures are HAND-WRITTEN from agy's bundled hooks documentation
// (no live agy session was run): see docs/AGENT_ANTIGRAVITY.md.
@main
enum AntigravityTests {
    nonisolated(unsafe) static var failures = 0
    static var fm: FileManager { .default }

    static func check(_ ok: Bool, _ msg: String, line: Int = #line) {
        if !ok { failures += 1; print("FAIL (line \(line)): \(msg)") }
    }
    static func json(_ url: URL) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]) ?? [:]
    }
    static func backups(_ dir: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("hooks.json.bak-") }
    }
    static func spec(_ root: [String: Any], _ name: String = "pengu") -> [String: Any] { root[name] as? [String: Any] ?? [:] }
    static func parse(_ s: String) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]) ?? [:]
    }

    static func main() throws {
        try installerTests()
        try duplicateAndCleanupTests()
        adapterTests()
        replyTests()
        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        if failures > 0 { exit(1) }
    }

    static func duplicateAndCleanupTests() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("pengu-agy-dup-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let hooks = root.appendingPathComponent("g/config/hooks.json")
        let legacy = root.appendingPathComponent("g/antigravity-cli/hooks.json")
        let other = root.appendingPathComponent("codex-hooks.json")
        let bundled = root.appendingPathComponent("bundle"); try Data("h".utf8).write(to: bundled)
        let stable = root.appendingPathComponent("Support/pengu-hook")
        let inst = AntigravityInstaller(hooksURL: hooks, stableHelperURL: stable, bundledHelperURL: bundled,
                                        otherAgentFiles: [other], extraHookFiles: [legacy])
        check(try inst.report().duplicateSources.isEmpty, "no duplicates when legacy file absent")
        try fm.createDirectory(at: legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacyText = "{\"pengu\":{\"Stop\":[{\"type\":\"command\",\"command\":\"'/h/pengu-hook' --agent antigravity Stop\"}]}}"
        try Data(legacyText.utf8).write(to: legacy)
        check(try inst.report().duplicateSources == [legacy.path], "legacy duplicate reported")
        check(try Data(contentsOf: legacy) == Data(legacyText.utf8), "legacy file untouched")
        try Data("{\"other\":{}}".utf8).write(to: legacy)
        check(try inst.report().duplicateSources.isEmpty, "legacy without pengu-hook is fine")

        try Data("{}".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.install))
        check(fm.fileExists(atPath: stable.path), "helper installed")
        try Data("pengu-hook".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(fm.fileExists(atPath: stable.path), "agy uninstall keeps helper while codex file references it")
        _ = try inst.apply(try inst.preview(.install))
        try Data("{}".utf8).write(to: other)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(!fm.fileExists(atPath: stable.path), "agy uninstall removes helper when unused")
    }

    // MARK: - installer + hooks file

    static func installerTests() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("pengu-agy-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let cfg = root.appendingPathComponent("gemini/config")      // does not exist yet
        let hooks = cfg.appendingPathComponent("hooks.json")
        let bundled = root.appendingPathComponent("bundle-pengu-hook")
        try Data("#!/bin/sh\necho v1\n".utf8).write(to: bundled)
        let stable = root.appendingPathComponent("Support/Pengu/bin/pengu-hook")
        var inst = AntigravityInstaller(hooksURL: hooks, stableHelperURL: stable, bundledHelperURL: bundled)

        // 1. Install into an empty dir (no file, no folder).
        var rep = try inst.report()
        check(rep.status == .notConnected && !rep.hooksFileExists && !rep.coucouPresent && !rep.disabled, "fresh report")
        var pv = try inst.preview(.install)
        check(pv.willCreateFile && pv.hasChanges, "fresh creates file")
        check(!fm.fileExists(atPath: hooks.path) && !fm.fileExists(atPath: stable.path), "preview wrote nothing")
        var res = try inst.apply(pv)
        check(res.backup == nil && res.createdFile, "no backup for a new file")
        var r = json(hooks)
        let p = spec(r)
        check(Set(p.keys) == ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"], "events: \(p.keys.sorted())")
        let ss = p["SessionStart"] as? [[String: Any]]
        check(ss?.count == 1 && ss?[0]["command"] as? String == "\"\(stable.path)\" --agent antigravity SessionStart"
              && ss?[0]["timeout"] as? Int == 10 && ss?[0]["type"] as? String == "command", "flat SessionStart handler")
        let pre = p["PreToolUse"] as? [[String: Any]]
        let preH = (pre?[0]["hooks"] as? [[String: Any]])?[0]
        check(pre?.count == 1 && pre?[0]["matcher"] as? String == "*"
              && preH?["command"] as? String == "\"\(stable.path)\" --agent antigravity PreToolUse"
              && preH?["timeout"] as? Int == 10, "grouped PreToolUse handler, watch-only")
        check(fm.isExecutableFile(atPath: stable.path), "stable helper executable")
        check(try inst.report().status == .connected, "connected after install")
        rep = try inst.report()
        check(!rep.approvalsEnabled, "approvals off by default")

        // 2. Merge into an existing file: Coucou's real layout + the user's own hook + unknown keys.
        try fm.removeItem(at: hooks)
        let original = """
        {"coucou":{"PostInvocation":[{"command":"/bin/sh \\"/Users/a/Library/Application Support/NotchBuddy/nb-hook\\" --agent antigravity PostInvocation","timeout":10,"type":"command"}],
        "PreToolUse":[{"hooks":[{"command":"/bin/sh \\"/Users/a/Library/Application Support/NotchBuddy/nb-hook\\" --agent antigravity PreToolUse","timeout":10,"type":"command"}],"matcher":"*"}],
        "Stop":[{"command":"/bin/sh \\"/Users/a/Library/Application Support/NotchBuddy/nb-hook\\" --agent antigravity Stop","timeout":10,"type":"command"}]},
        "lint":{"enabled":false,"PostToolUse":[{"matcher":"run_command","hooks":[{"command":"./lint.sh"}]}],"note":"keep"},
        "futureKey":{"x":[1,2]}}
        """
        try Data(original.utf8).write(to: hooks)
        rep = try inst.report()
        check(rep.coucouPresent && rep.status == .notConnected && rep.hooksFileExists, "coucou detected, not connected")
        pv = try inst.preview(.install)
        check(!pv.willCreateFile && pv.diff.contains { $0.kind == .added && $0.text.contains("pengu-hook") }, "diff shows additions")
        res = try inst.apply(pv)
        check(res.backup != nil && backups(cfg).count == 1, "backup created")
        check(String(decoding: try Data(contentsOf: res.backup!), as: UTF8.self) == original, "backup is the original bytes")
        r = json(hooks)
        let want = parse(original)
        check(NSDictionary(dictionary: spec(r, "coucou")).isEqual(to: spec(want, "coucou")), "coucou untouched")
        check(NSDictionary(dictionary: spec(r, "lint")).isEqual(to: spec(want, "lint")), "user hook untouched (incl. enabled:false, note)")
        check(NSDictionary(dictionary: spec(r, "futureKey")).isEqual(to: spec(want, "futureKey")), "unknown key untouched")
        check(spec(r, "pengu")["PreToolUse"] != nil, "pengu added")
        rep = try inst.report()
        check(rep.status == .connected && rep.coucouPresent, "connected + coucou still seen")

        // 3. Idempotent.
        let before = try Data(contentsOf: hooks)
        pv = try inst.preview(.install)
        check(!pv.hasChanges, "re-install reports no changes")
        _ = try inst.apply(pv)
        check(try Data(contentsOf: hooks) == before, "bytes identical")
        check(backups(cfg).count == 1, "no extra backup when unchanged")
        check((spec(json(hooks))["Stop"] as? [Any])?.count == 1, "no duplicate handlers")

        // 3b. Path change and approvals toggle -> needsUpdate -> clean replacement.
        let stable2 = root.appendingPathComponent("Other/pengu-hook")
        inst = AntigravityInstaller(hooksURL: hooks, stableHelperURL: stable2, bundledHelperURL: bundled)
        check(try inst.report().status == .needsUpdate, "path change -> needsUpdate")
        _ = try inst.apply(try inst.preview(.install))
        check(try inst.report().status == .connected, "connected after update")
        let txt = String(decoding: try Data(contentsOf: hooks), as: UTF8.self)
        check(!txt.contains(stable.path) && txt.contains(stable2.path), "old path replaced")
        inst = AntigravityInstaller(hooksURL: hooks, stableHelperURL: stable2, bundledHelperURL: bundled, approvals: true)
        rep = try inst.report()
        check(rep.status == .needsUpdate && !rep.approvalsEnabled, "approvals toggle -> needsUpdate")
        _ = try inst.apply(try inst.preview(.install))
        let gated = ((spec(json(hooks))["PreToolUse"] as? [[String: Any]])?[0]["hooks"] as? [[String: Any]])?[0]
        check(gated?["command"] as? String == "\"\(stable2.path)\" --agent antigravity --approve PreToolUse"
              && gated?["timeout"] as? Int == 125, "approval handler: --approve, timeout 125")
        rep = try inst.report()
        check(rep.status == .connected && rep.approvalsEnabled, "approvals connected")
        let postH = ((spec(json(hooks))["PostToolUse"] as? [[String: Any]])?[0]["hooks"] as? [[String: Any]])?[0]
        check(!(postH?["command"] as? String ?? "").contains("--approve"), "only PreToolUse gets --approve")
        check(NSDictionary(dictionary: spec(json(hooks), "coucou")).isEqual(to: spec(want, "coucou")), "coucou untouched after updates")

        // 4. Uninstall removes only Pengu.
        pv = try inst.preview(.uninstall)
        _ = try inst.apply(pv)
        r = json(hooks)
        check(!String(decoding: try Data(contentsOf: hooks), as: UTF8.self).contains("pengu-hook"), "pengu gone")
        check(r["pengu"] == nil, "pengu spec removed")
        check(NSDictionary(dictionary: r).isEqual(to: want), "file equals the original content")
        check(try inst.report().status == .notConnected, "not connected")
        check(!(try inst.preview(.uninstall)).hasChanges, "second uninstall no-op")
        // Pengu handler mixed into another hook's group / list is removed alone.
        try Data("""
        {"mine":{"Stop":[{"command":"/a"},{"command":"\\"/p/pengu-hook\\" --agent antigravity Stop"}],
        "PreToolUse":[{"matcher":"*","hooks":[{"command":"/b"},{"command":"\\"/p/pengu-hook\\" x"}]}]}}
        """.utf8).write(to: hooks)
        _ = try inst.apply(try inst.preview(.uninstall))
        r = json(hooks)
        check((spec(r, "mine")["Stop"] as? [[String: Any]])?.count == 1
              && ((spec(r, "mine")["PreToolUse"] as? [[String: Any]])?[0]["hooks"] as? [[String: Any]])?.count == 1, "mixed lists keep the other handlers")
        // only-pengu file -> {} left, user key "enabled" alone is dropped with the spec.
        try Data("{\"pengu\":{\"enabled\":true,\"Stop\":[{\"command\":\"/p/pengu-hook\"}]}}".utf8).write(to: hooks)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(json(hooks).isEmpty, "empty after removing the only entry")
        // A user's own "pengu" spec with extra content is kept, only our handlers go.
        try Data("{\"pengu\":{\"Stop\":[{\"command\":\"/mine.sh\"}]}}".utf8).write(to: hooks)
        _ = try inst.apply(try inst.preview(.install))
        check((spec(json(hooks))["Stop"] as? [Any])?.count == 2, "install keeps user's handler in a spec named pengu")
        _ = try inst.apply(try inst.preview(.uninstall))
        check((spec(json(hooks))["Stop"] as? [[String: Any]])?.first?["command"] as? String == "/mine.sh"
              && spec(json(hooks)).count == 1, "uninstall leaves it")

        // 5. enabled:false on pengu's own entry is reported.
        try Data("{\"pengu\":{\"enabled\":false,\"Stop\":[{\"command\":\"/p/pengu-hook\"}]}}".utf8).write(to: hooks)
        check(try inst.report().disabled, "disabled reported")

        // 6. Stale-file refusal.
        try Data("{\"a\":{}}".utf8).write(to: hooks)
        pv = try inst.preview(.install)
        let sneaky = Data("{\"a\":{\"Stop\":[]}}".utf8)
        try sneaky.write(to: hooks)
        let nb = backups(cfg).count
        do { _ = try inst.apply(pv); check(false, "should refuse stale file") }
        catch let e as ClaudeSettingsFile.Failure { check(e == .changed("hooks.json"), "changed error: \(e)") }
        check(try Data(contentsOf: hooks) == sneaky, "file untouched on refusal")
        check(backups(cfg).count == nb, "no backup on refusal")
        try fm.removeItem(at: hooks)
        pv = try inst.preview(.install)
        try sneaky.write(to: hooks)
        do { _ = try inst.apply(pv); check(false, "should refuse (file appeared)") } catch {}
        check(try Data(contentsOf: hooks) == sneaky, "appeared file untouched")

        // 7. Damaged / wrong-shaped files are never replaced.
        for bad in ["not json", "[1,2]", "{\"pengu\":{\"Stop\":\"x\"}}", "{\"other\":{\"PreToolUse\":{\"a\":1}}}"] {
            try Data(bad.utf8).write(to: hooks)
            do { _ = try inst.preview(.install); check(false, "should refuse \(bad)") } catch {}
            check(try Data(contentsOf: hooks) == Data(bad.utf8), "damaged file untouched: \(bad)")
        }
        try Data("{\"pengu\":5}".utf8).write(to: hooks)
        do { _ = try inst.preview(.install); check(false, "pengu key not an object") } catch {}
        // empty file = empty object
        try Data("  \n".utf8).write(to: hooks)
        check((try inst.preview(.install)).hasChanges, "empty file installs")

        // 8. Missing helper: hooks.json untouched.
        try Data("{\"a\":1}".utf8).write(to: hooks)
        let missing = AntigravityInstaller(hooksURL: hooks, stableHelperURL: stable, bundledHelperURL: root.appendingPathComponent("nope"))
        let flatBefore = try Data(contentsOf: hooks)
        do { _ = try missing.apply(try missing.preview(.install)); check(false, "missing helper") } catch {}
        check(try Data(contentsOf: hooks) == flatBefore, "hooks.json untouched when helper missing")
    }

    // MARK: - adapter (hand-written payloads shaped like agy's documented hook input)

    static func adapterTests() {
        var a = AntigravityAdapter()
        let common: [String: Any] = [
            "conversationId": "conv-1", "workspacePaths": ["/work/app"], "transcriptPath": "/t.jsonl",
            "modelName": "auto", "lastUserInput": "Fix the failing test", "cwd": "/work/app",
            "pengu_env": ["agent": "antigravity", "cwd": "/work/app"],
        ]
        func p(_ extra: [String: Any]) -> [String: Any] { common.merging(extra) { $1 } }
        func s(_ d: [String: Any]?, _ k: String) -> String? { d?[k] as? String }

        check(AntigravityAdapter.isAntigravity(common), "isAntigravity")
        check(!AntigravityAdapter.isAntigravity(["pengu_env": ["agent": "claude"]]), "claude is not agy")

        // SessionStart
        var o = a.normalize(p(["hookEventName": "SessionStart"]))
        check(s(o, "hook_event_name") == "SessionStart" && s(o, "session_id") == "conv-1" && s(o, "cwd") == "/work/app", "SessionStart")
        // PreInvocation: first = prompt, repeats dropped
        o = a.normalize(p(["hookEventName": "PreInvocation", "invocationNum": 1]))
        check(s(o, "hook_event_name") == "UserPromptSubmit" && s(o, "prompt") == "Fix the failing test", "first PreInvocation = prompt")
        check(a.normalize(p(["hookEventName": "PreInvocation", "invocationNum": 2])) == nil, "repeat PreInvocation dropped")
        // PreToolUse run_command
        o = a.normalize(p(["hookEventName": "PreToolUse", "stepIdx": 3,
                           "toolCall": ["id": "t1", "name": "run_command", "args": ["CommandLine": "npm test", "Cwd": "/work/app"]]]))
        check(s(o, "hook_event_name") == "PreToolUse" && s(o, "tool_name") == "Bash" && s(o, "tool_use_id") == "t1", "PreToolUse mapped")
        check(((o?["tool_input"]) as? [String: Any])?["command"] as? String == "npm test", "command extracted")
        check(((o?["tool_input"]) as? [String: Any])?["Cwd"] as? String == "/work/app", "original args kept")
        // PostToolUse ok / failure
        o = a.normalize(p(["hookEventName": "PostToolUse", "toolCall": ["id": "t1", "name": "run_command", "args": ["CommandLine": "npm test"]]]))
        check(s(o, "hook_event_name") == "PostToolUse" && s(o, "tool_name") == "Bash", "PostToolUse")
        o = a.normalize(p(["hookEventName": "PostToolUse", "error": "exit status 1",
                           "toolCall": ["id": "t1", "name": "run_command", "args": ["CommandLine": "npm test"]]]))
        check(s(o, "hook_event_name") == "PostToolUseFailure" && s(o, "error") == "exit status 1", "PostToolUse with error = failure")
        // Stop variants
        o = a.normalize(p(["hookEventName": "Stop", "terminationReason": "NO_TOOL_CALL"]))
        check(s(o, "hook_event_name") == "Stop", "Stop NO_TOOL_CALL")
        o = a.normalize(p(["hookEventName": "Stop", "terminationReason": "ERROR", "error": "quota"]))
        check(s(o, "hook_event_name") == "StopFailure" && s(o, "error") == "quota", "Stop ERROR = StopFailure")
        o = a.normalize(p(["hookEventName": "Stop", "terminationReason": "ERROR"]))
        check(s(o, "error") == "Request failed", "StopFailure default message")
        o = a.normalize(p(["hookEventName": "Stop", "terminationReason": "USER_CANCELED"]))
        check(s(o, "hook_event_name") == "Interrupt", "Stop USER_CANCELED = Interrupt")
        // After a Stop the next PreInvocation is a new prompt again
        o = a.normalize(p(["hookEventName": "PreInvocation", "lastUserInput": "second"]))
        check(s(o, "hook_event_name") == "UserPromptSubmit" && s(o, "prompt") == "second", "new turn after Stop")
        // Pengu restarted mid-turn: tool events open the turn, so the next PreInvocation is not a new prompt
        var b = AntigravityAdapter()
        _ = b.normalize(p(["hookEventName": "PreToolUse", "toolCall": ["name": "view_file", "args": [:]]]))
        check(b.normalize(p(["hookEventName": "PreInvocation"])) == nil, "mid-turn PreInvocation dropped")
        // Other conversation is independent
        o = b.normalize(p(["hookEventName": "PreInvocation", "conversationId": "conv-2"]))
        check(s(o, "hook_event_name") == "UserPromptSubmit" && s(o, "session_id") == "conv-2", "conversations independent")
        // Dropped events
        check(a.normalize(p(["hookEventName": "PostInvocation"])) == nil, "PostInvocation dropped")
        check(a.normalize(p(["hookEventName": "Whatever"])) == nil, "unknown dropped")
        check(a.normalize(p(["hookEventName": "PreToolUse"])) == nil, "tool event without toolCall dropped")
        // cwd fallbacks
        o = a.normalize(["hookEventName": "SessionStart", "conversationId": "c", "workspacePaths": ["/ws"], "pengu_env": ["agent": "antigravity", "cwd": "/env"]])
        check(s(o, "cwd") == "/ws", "cwd from workspacePaths")
        o = a.normalize(["hookEventName": "SessionStart", "pengu_env": ["agent": "antigravity", "cwd": "/env"]])
        check(s(o, "cwd") == "/env" && s(o, "session_id") == "unknown", "cwd from pengu_env, unknown session")
        // Permission request (helper waiting)
        o = a.normalize(p(["hookEventName": "PreToolUse", "toolCall": ["id": "t9", "name": "write_to_file",
                           "args": ["TargetFile": "/work/app/a.txt", "CodeContent": "hello"]]]), isPermission: true)
        let inp = o?["tool_input"] as? [String: Any]
        check(s(o, "tool_name") == "Write" && inp?["file_path"] as? String == "/work/app/a.txt" && inp?["content"] as? String == "hello"
              && s(o, "hook_event_name") == "PreToolUse", "permission payload (Write)")
        // Tool mapping table
        func m(_ n: String, _ args: [String: Any]) -> (String, [String: Any]) { let r = AntigravityAdapter.mapTool(name: n, args: args); return (r.name, r.input) }
        check(m("replace_file_content", ["TargetFile": "/a", "TargetContent": "x", "ReplacementContent": "y"]).0 == "Edit"
              && m("replace_file_content", ["TargetFile": "/a", "TargetContent": "x", "ReplacementContent": "y"]).1["old_string"] as? String == "x", "Edit mapping")
        let mm = m("multi_replace_file_content", ["TargetFile": "/a", "ReplacementChunks": [["TargetContent": "1", "ReplacementContent": "2"]]])
        check(mm.0 == "MultiEdit" && (mm.1["edits"] as? [[String: Any]])?.count == 1, "MultiEdit mapping")
        check(m("view_file", ["AbsolutePath": "/a"]).0 == "Read" && m("view_file", ["AbsolutePath": "/a"]).1["file_path"] as? String == "/a", "Read mapping")
        check(m("grep_search", ["Query": "foo", "SearchPath": "/a"]).0 == "Grep", "Grep mapping")
        check(m("read_url_content", ["Url": "https://x"]).1["url"] as? String == "https://x", "WebFetch mapping")
        check(m("browser_click_element", [:]).0 == "browser_click_element", "unknown tool name kept")
        check(AntigravityAdapter.gatedTools.contains("run_command") && !AntigravityAdapter.gatedTools.contains("view_file"), "gated set")
    }

    // MARK: - reply encoding

    static func replyTests() {
        func enc(_ d: PermissionDecision?) -> String { AntigravityReply.encode(AntigravityReply.preToolUse(d)) }
        check(enc(.allow) == "{\"decision\":\"allow\"}", "allow")
        check(enc(.always) == "{\"decision\":\"allow\"}", "always = allow")
        check(enc(.deny) == "{\"decision\":\"deny\",\"reason\":\"Denied from Pengu\"}", "deny")
        check(enc(nil) == "{\"decision\":\"ask\"}", "no decision = ask")
        for ev in ["SessionStart", "PreInvocation", "PostToolUse", "Stop", "PostInvocation"] {
            check(AntigravityReply.encode(AntigravityReply.reply(event: ev)) == "{}", "\(ev) neutral {}")
        }
        check(AntigravityReply.encode(AntigravityReply.reply(event: "PreToolUse")) == "{\"decision\":\"ask\"}", "PreToolUse never {}")
    }
}
