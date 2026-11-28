import Foundation

// Temp-dir tests for ClaudeSettingsFile + HookInstaller. Never touches ~/.claude.
@main
enum InstallerTests {
    nonisolated(unsafe) static var failures = 0
    static var fm: FileManager { .default }

    static func check(_ ok: Bool, _ msg: String, line: Int = #line) {
        if !ok { failures += 1; print("FAIL (line \(line)): \(msg)") }
    }

    static func json(_ url: URL) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]) ?? [:]
    }
    static func backups(_ dir: URL) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("settings.json.bak-") }
    }
    static func count(_ s: [String: Any], _ event: String) -> Int {
        ((s["hooks"] as? [String: Any])?[event] as? [[String: Any]])?.count ?? 0
    }

    static func main() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("pengu-installer-\(ProcessInfo.processInfo.processIdentifier)")
        try? fm.removeItem(at: root)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let claude = root.appendingPathComponent("claude")
        try fm.createDirectory(at: claude, withIntermediateDirectories: true)
        let settings = claude.appendingPathComponent("settings.json")
        let bundled = root.appendingPathComponent("bundle-pengu-hook")
        try Data("#!/bin/sh\necho v1\n".utf8).write(to: bundled)
        let stable = root.appendingPathComponent("Support/Pengu/bin/pengu-hook")
        var inst = HookInstaller(settingsURL: settings, stableHelperURL: stable, bundledHelperURL: bundled)

        // 1. Fresh install, no file.
        var rep = try inst.report()
        check(rep.status == .notConnected && !rep.settingsExists && !rep.coucouPresent, "fresh report")
        var pv = try inst.preview(.install)
        check(pv.willCreateFile && pv.hasChanges, "fresh creates file")
        check(!fm.fileExists(atPath: settings.path), "preview wrote nothing")
        check(!fm.fileExists(atPath: stable.path), "preview copied nothing")
        var res = try inst.apply(pv)
        check(res.backup == nil && res.createdFile, "no backup for new file")
        var s = json(settings)
        check(Set((s["hooks"] as! [String: Any]).keys) == Set(HookInstaller.events.map { $0.0 }), "all events")
        check(count(s, "PreToolUse") == 2, "PreToolUse has plain + AskUserQuestion")
        let perm = ((s["hooks"] as! [String: Any])["PermissionRequest"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]]
        check(perm[0]["timeout"] as? Int == 120 && perm[0]["command"] as? String == "\"\(stable.path)\"", "permission hook")
        let ask = ((s["hooks"] as! [String: Any])["PreToolUse"] as! [[String: Any]]).first { $0["matcher"] as? String == "AskUserQuestion" }
        let askHook = (ask?["hooks"] as? [[String: Any]])?[0]
        check(askHook?["timeout"] as? Int == 130 && askHook?["command"] as? String == "\"\(stable.path)\" --ask", "ask hook")
        check(fm.isExecutableFile(atPath: stable.path), "stable helper executable")
        let mode = ((try? fm.attributesOfItem(atPath: stable.path))?[.posixPermissions] as? NSNumber)?.intValue
        check(mode == 0o755, "helper 0755 (\(String(describing: mode)))")
        check(try inst.report().status == .connected, "connected after install")

        // 2. Merge with unrelated content.
        try fm.removeItem(at: settings)
        let original = """
        {"model":"opus","env":{"K":"v"},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/say done"}]}],
        "PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/x/guard.sh"}]}],
        "Custom":[{"hooks":[{"type":"command","command":"/y"}]}]}}
        """
        try Data(original.utf8).write(to: settings)
        pv = try inst.preview(.install)
        check(!pv.willCreateFile && !pv.diff.isEmpty, "diff present")
        check(pv.diff.contains { $0.kind == .added && $0.text.contains("pengu-hook") }, "diff shows additions")
        res = try inst.apply(pv)
        check(res.backup != nil && backups(claude).count == 1, "backup created")
        check(String(decoding: try Data(contentsOf: res.backup!), as: UTF8.self) == original, "backup is the original")
        s = json(settings)
        check(s["model"] as? String == "opus" && (s["env"] as? [String: String])?["K"] == "v", "other keys kept")
        check(count(s, "Stop") == 2, "unrelated Stop hook kept + ours")
        check(count(s, "Custom") == 1, "custom event kept")
        check(count(s, "PreToolUse") == 3, "Bash guard + ours + ask")

        // 3. Idempotent.
        let before = try Data(contentsOf: settings)
        pv = try inst.preview(.install)
        check(!pv.hasChanges, "re-install reports no changes")
        _ = try inst.apply(pv)
        check(try Data(contentsOf: settings) == before, "bytes identical")
        check(count(json(settings), "Stop") == 2 && count(json(settings), "PreToolUse") == 3, "no duplicates")
        check(backups(claude).count == 1, "no extra backup when unchanged")

        // 4. Update when path changes.
        let stable2 = root.appendingPathComponent("Other/pengu-hook")
        inst = HookInstaller(settingsURL: settings, stableHelperURL: stable2, bundledHelperURL: bundled)
        check(try inst.report().status == .needsUpdate, "path change -> needsUpdate")
        pv = try inst.preview(.install)
        _ = try inst.apply(pv)
        s = json(settings)
        check(try inst.report().status == .connected, "connected after update")
        check(count(s, "Stop") == 2 && count(s, "PreToolUse") == 3, "update no duplicates")
        let all = String(decoding: try Data(contentsOf: settings), as: UTF8.self)
        check(!all.contains(stable.path) && all.contains(stable2.path), "old path replaced")
        // timeout change -> needsUpdate
        var t = json(settings)
        var h = t["hooks"] as! [String: Any]
        var pr = h["PermissionRequest"] as! [[String: Any]]
        var inner = pr[0]["hooks"] as! [[String: Any]]; inner[0]["timeout"] = 30; pr[0]["hooks"] = inner
        h["PermissionRequest"] = pr; t["hooks"] = h
        check(inst.status(of: t) == .needsUpdate, "timeout change -> needsUpdate")

        // 5. Uninstall removes only Pengu.
        pv = try inst.preview(.uninstall)
        _ = try inst.apply(pv)
        s = json(settings)
        check(!String(decoding: try Data(contentsOf: settings), as: UTF8.self).contains("pengu-hook"), "pengu gone")
        check(count(s, "Stop") == 1 && count(s, "PreToolUse") == 1 && count(s, "Custom") == 1, "others kept")
        check(s["model"] as? String == "opus", "keys kept after uninstall")
        check(try inst.report().status == .notConnected, "not connected")
        check(!(try inst.preview(.uninstall)).hasChanges, "second uninstall no-op")
        // mixed group: pengu + other command in the same group
        try Data("""
        {"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/a"},{"type":"command","command":"\\"/p/pengu-hook\\""}]}]}}
        """.utf8).write(to: settings)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(count(json(settings), "Stop") == 1, "mixed group keeps other command")
        // only-pengu settings -> hooks key removed
        try Data("{\"hooks\":{\"Stop\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"/p/pengu-hook\"}]}]}}".utf8).write(to: settings)
        _ = try inst.apply(try inst.preview(.uninstall))
        check(json(settings)["hooks"] == nil, "empty hooks removed")

        // 6. Refuses when file changed after preview.
        try Data("{\"a\":1}".utf8).write(to: settings)
        pv = try inst.preview(.install)
        let sneaky = Data("{\"a\":2}".utf8)
        try sneaky.write(to: settings)
        let nb = backups(claude).count
        do { _ = try inst.apply(pv); check(false, "should refuse") }
        catch let e as ClaudeSettingsFile.Failure { check(e == .changed("settings.json"), "changed error") }
        check(try Data(contentsOf: settings) == sneaky, "file untouched on refusal")
        check(backups(claude).count == nb, "no backup on refusal")
        // created-after-preview
        try fm.removeItem(at: settings)
        pv = try inst.preview(.install)
        try sneaky.write(to: settings)
        do { _ = try inst.apply(pv); check(false, "should refuse (appeared)") } catch {}
        check(try Data(contentsOf: settings) == sneaky, "appeared file untouched")

        // 7. Invalid / wrong-shaped files are never replaced.
        try Data("not json".utf8).write(to: settings)
        do { _ = try inst.preview(.install); check(false, "invalid json") } catch {}
        try Data("{\"hooks\":[1]}".utf8).write(to: settings)
        do { _ = try inst.preview(.install); check(false, "odd hooks") } catch {}

        // 8. Symlinked settings file.
        let real = root.appendingPathComponent("dotfiles/settings.json")
        try fm.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"model\":\"x\"}".utf8).write(to: real)
        try fm.setAttributes([.posixPermissions: NSNumber(value: 0o640)], ofItemAtPath: real.path)
        try fm.removeItem(at: settings)
        try fm.createSymbolicLink(at: settings, withDestinationURL: real)
        _ = try inst.apply(try inst.preview(.install))
        check((try? fm.destinationOfSymbolicLink(atPath: settings.path)) == real.path, "symlink survives")
        check(json(real)["hooks"] != nil && json(real)["model"] as? String == "x", "wrote through symlink")
        let m2 = ((try? fm.attributesOfItem(atPath: real.path))?[.posixPermissions] as? NSNumber)?.intValue
        check(m2 == 0o640, "permissions kept (\(String(describing: m2)))")

        // 9. Coucou detection, never modified.
        let coucouJSON = """
        {"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"\\"/Users/a/.claude/coucou/nb-hook\\"","timeout":10}]}],
        "Stop":[{"hooks":[{"type":"command","command":"/Applications/NotchBuddy.app/x"}]}]}}
        """
        try fm.removeItem(at: settings)
        try Data(coucouJSON.utf8).write(to: settings)
        rep = try inst.report()
        check(rep.coucouPresent && rep.status == .notConnected, "coucou detected")
        _ = try inst.apply(try inst.preview(.install))
        let flat = String(decoding: try Data(contentsOf: settings), as: UTF8.self)
        check(flat.contains("coucou/nb-hook") && flat.contains("NotchBuddy.app"), "coucou entries kept on install")
        check(try inst.report().coucouPresent, "still detected")
        _ = try inst.apply(try inst.preview(.uninstall))
        let flat2 = String(decoding: try Data(contentsOf: settings), as: UTF8.self)
        check(flat2.contains("coucou/nb-hook") && flat2.contains("NotchBuddy.app") && !flat2.contains("pengu-hook"), "coucou kept on uninstall")

        // 10. Helper refresh + missing helper.
        let inst3 = HookInstaller(settingsURL: settings, stableHelperURL: stable, bundledHelperURL: bundled)
        try inst3.installHelperCopy(force: true)
        check(!inst3.refreshHelperCopyIfInstalled(), "no refresh when current")
        try Data("#!/bin/sh\necho v2\n".utf8).write(to: bundled)
        check(inst3.refreshHelperCopyIfInstalled() && inst3.helperCopyIsCurrent(), "refresh when changed")
        let bad = HookInstaller(settingsURL: settings, stableHelperURL: stable, bundledHelperURL: root.appendingPathComponent("nope"))
        let flatBefore = try Data(contentsOf: settings)
        do { _ = try bad.apply(try bad.preview(.install)); check(false, "missing helper") } catch {}
        check(try Data(contentsOf: settings) == flatBefore, "settings untouched when helper missing")

        try configDirAndCleanupTests(root: root)

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        if failures > 0 { exit(1) }
    }

    // MARK: - CLAUDE_CONFIG_DIR, helper cleanup, timeout constants

    static func configDirAndCleanupTests(root: URL) throws {
        let home = root.appendingPathComponent("home")
        // CLAUDE_CONFIG_DIR honoured; empty / blank / unset -> ~/.claude.
        let custom = root.appendingPathComponent("custom-claude")
        check(HookInstaller.claudeConfigDir(environment: ["CLAUDE_CONFIG_DIR": custom.path], home: home).path == custom.path, "CLAUDE_CONFIG_DIR used")
        check(HookInstaller.claudeConfigDir(environment: ["CLAUDE_CONFIG_DIR": ""], home: home).path == home.appendingPathComponent(".claude").path, "empty -> ~/.claude")
        check(HookInstaller.claudeConfigDir(environment: ["CLAUDE_CONFIG_DIR": "  "], home: home).path == home.appendingPathComponent(".claude").path, "blank -> ~/.claude")
        check(HookInstaller.claudeConfigDir(environment: [:], home: home).path == home.appendingPathComponent(".claude").path, "unset -> ~/.claude")
        check(HookInstaller.claudeConfigDir(environment: ["CLAUDE_CONFIG_DIR": "~/x-claude"], home: home).path == NSHomeDirectory() + "/x-claude", "tilde expanded")
        let std = HookInstaller.standard(environment: ["CLAUDE_CONFIG_DIR": custom.path], home: home)
        check(std.settingsURL.path == custom.appendingPathComponent("settings.json").path, "standard() settings.json under CLAUDE_CONFIG_DIR")
        check(std.stableHelperURL.path == home.appendingPathComponent("Library/Application Support/Pengu/bin/pengu-hook").path, "helper copy stays under Application Support")
        check(HookInstaller.standard(environment: [:], home: home).settingsURL.path == home.appendingPathComponent(".claude/settings.json").path, "standard() default")
        let others = std.otherAgentFiles.map(\.path)
        check(others.contains(home.appendingPathComponent(".codex/hooks.json").path)
              && others.contains(home.appendingPathComponent(".gemini/config/hooks.json").path) && others.count == 2, "standard() knows the other agents' files")
        // End to end with a temp config dir.
        try fm.createDirectory(at: custom, withIntermediateDirectories: true)
        let bundled = root.appendingPathComponent("bundle2")
        try Data("x".utf8).write(to: bundled)
        let helper = root.appendingPathComponent("Support2/pengu-hook")
        let cinst = HookInstaller(settingsURL: std.settingsURL, stableHelperURL: helper, bundledHelperURL: bundled)
        _ = try cinst.apply(try cinst.preview(.install))
        check(json(custom.appendingPathComponent("settings.json"))["hooks"] != nil, "installed into CLAUDE_CONFIG_DIR")

        // HelperCleanup: pure decision.
        check(HelperCleanup.shouldRemove(contents: [nil, nil, nil]), "no files -> remove")
        check(HelperCleanup.shouldRemove(contents: ["{}", "{\"hooks\":{}}", nil]), "clean files -> remove")
        check(!HelperCleanup.shouldRemove(contents: ["{}", "\"/x/pengu-hook\" --agent codex", nil]), "one file still references -> keep")
        check(!HelperCleanup.shouldRemove(contents: [nil, nil, "\"/x/pengu-hook\""]), "any position keeps")

        // run(): removal, keep, unreadable, missing helper.
        let a = root.appendingPathComponent("a.json"), b = root.appendingPathComponent("b.json"), c = root.appendingPathComponent("absent.json")
        try Data("{\"hooks\":{}}".utf8).write(to: a)
        try Data("{\"Stop\":[{\"command\":\"'/h/pengu-hook' --agent antigravity Stop\"}]}".utf8).write(to: b)
        let h = root.appendingPathComponent("bin/pengu-hook")
        func putHelper() throws { try fm.createDirectory(at: h.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("h".utf8).write(to: h) }
        try putHelper()
        check(HelperCleanup.run(helper: h, agentFiles: [a, b, c]) == .keptInUse && fm.fileExists(atPath: h.path), "kept while b references it")
        let dirAsFile = root.appendingPathComponent("unreadable")   // a directory: exists but cannot be read as data
        try fm.createDirectory(at: dirAsFile, withIntermediateDirectories: true)
        check(HelperCleanup.run(helper: h, agentFiles: [a, dirAsFile]) == .keptInUse && fm.fileExists(atPath: h.path), "unreadable file -> keep")
        check(HelperCleanup.run(helper: h, agentFiles: [a, c]) == .removed && !fm.fileExists(atPath: h.path), "removed when nothing references it")
        check(HelperCleanup.run(helper: h, agentFiles: [a]) == .nothingToRemove, "missing helper -> nothing to remove")

        // apply(uninstall) calls the cleanup; Claude's own file is checked too.
        let s2 = root.appendingPathComponent("claude2/settings.json")
        try fm.createDirectory(at: s2.deletingLastPathComponent(), withIntermediateDirectories: true)
        let h2 = root.appendingPathComponent("Support3/pengu-hook")
        var inst = HookInstaller(settingsURL: s2, stableHelperURL: h2, bundledHelperURL: bundled, otherAgentFiles: [b])
        _ = try inst.apply(try inst.preview(.install))
        check(fm.fileExists(atPath: h2.path), "helper copied on install")
        _ = try inst.apply(try inst.preview(.uninstall))
        check(fm.fileExists(atPath: h2.path), "uninstall keeps helper while another agent file references it")
        inst = HookInstaller(settingsURL: s2, stableHelperURL: h2, bundledHelperURL: bundled, otherAgentFiles: [a])
        _ = try inst.apply(try inst.preview(.install))
        _ = try inst.apply(try inst.preview(.uninstall))
        check(!fm.fileExists(atPath: h2.path), "uninstall removes helper when nothing references it")
        check(!(String(decoding: try Data(contentsOf: s2), as: UTF8.self)).contains("pengu-hook"), "settings clean after uninstall")

        // Timeout constants: server < helper < agent, and the installer writes the shared agent values.
        check(HookTimeouts.serverPermission < HookTimeouts.helperPermission && HookTimeouts.helperPermission < Double(HookTimeouts.agentPermission), "permission: server < helper < agent")
        check(HookTimeouts.serverQuestion < HookTimeouts.helperQuestion && HookTimeouts.helperQuestion < Double(HookTimeouts.agentQuestion), "question: server < helper < agent")
        check(HookTimeouts.helperPermission < Double(HookTimeouts.agyApprovalAgent), "agy approval: helper < agent")
        let rows = cinst.expectedRows()
        check(rows.first { $0.event == "PermissionRequest" }?.timeout == HookTimeouts.agentPermission, "PermissionRequest timeout from HookTimeouts")
        check(rows.first { $0.matcher == "AskUserQuestion" }?.timeout == HookTimeouts.agentQuestion, "--ask timeout from HookTimeouts")
    }
}
