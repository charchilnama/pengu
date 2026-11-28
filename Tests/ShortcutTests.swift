import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

@main enum ShortcutTests {
    static func main() {
        let C = ShortcutMods.command, S = ShortcutMods.shift, O = ShortcutMods.option, T = ShortcutMods.control
        let P: UInt32 = 35

        // encode / decode
        let c = ShortcutCombo(keyCode: P, modifiers: T | O)
        check(c.encoded == "35:4096".replacingOccurrences(of: "4096", with: "\(T | O)"), "encode keyCode:mods")
        check(ShortcutCombo.decode(c.encoded) == c, "decode round trip")
        check(ShortcutCombo.decode("") == nil && ShortcutCombo.decode("35") == nil && ShortcutCombo.decode("a:b") == nil, "decode rejects junk")
        check(ShortcutCombo.decode("35:1:2") == nil && ShortcutCombo.decode("-1:256") == nil, "decode rejects extra / negative")
        check(ShortcutCombo.decode("35:1") == nil, "decode rejects unknown modifier bits")
        check(ShortcutCombo.decode("999:256") == nil, "decode rejects unknown key")
        check(ShortcutCombo(keyCode: P, modifiers: 0xFFFF).modifiers == ShortcutMods.all, "init masks stray modifier bits")
        for k in [UInt32(0), 49, 122, 126, 43] {
            let x = ShortcutCombo(keyCode: k, modifiers: C | S)
            check(ShortcutCombo.decode(x.encoded) == x, "round trip key \(k)")
        }

        // display / menu equivalent
        check(c.display == "⌃⌥P", "display \(c.display)")
        check(ShortcutCombo(keyCode: 8, modifiers: C | S).display == "⇧⌘C", "display shift+cmd")
        check(ShortcutCombo(keyCode: 122, modifiers: 0).display == "F1", "display bare F1")
        check(c.menuKeyEquivalent == "p", "menu equivalent lowercase letter")
        check(ShortcutCombo(keyCode: 49, modifiers: C).menuKeyEquivalent == " ", "menu equivalent space")
        check(ShortcutCombo(keyCode: 122, modifiers: 0).menuKeyEquivalent?.unicodeScalars.first?.value == 0xF704, "menu equivalent F1 scalar")

        // validation
        check(c.problem == nil, "ctrl+opt+P valid")
        check(ShortcutCombo(keyCode: P, modifiers: 0).problem == .needsModifier, "bare letter rejected")
        check(ShortcutCombo(keyCode: P, modifiers: O).problem == .needsModifier, "option only rejected")
        check(ShortcutCombo(keyCode: P, modifiers: S | O).problem == .needsModifier, "shift+option rejected")
        check(ShortcutCombo(keyCode: P, modifiers: S).problem == .needsModifier, "shift only rejected")
        check(ShortcutCombo(keyCode: 122, modifiers: 0).problem == nil, "bare F1 allowed")
        check(ShortcutCombo(keyCode: 53, modifiers: C).problem == .unsupportedKey, "Esc not allowed")
        check(ShortcutCombo(keyCode: 51, modifiers: C).problem == .unsupportedKey, "Delete not allowed")
        check(ShortcutCombo(keyCode: 200, modifiers: C).problem == .unsupportedKey, "unknown key not allowed")
        check(ShortcutCombo(keyCode: P, modifiers: C).problem == nil, "cmd+P valid")

        // reserved system combos
        for (name, k, m) in [("cmd+Q", 12, C), ("cmd+W", 13, C), ("cmd+H", 4, C), ("cmd+Tab", 48, C), ("cmd+Space", 49, C),
                             ("ctrl+Space", 49, T), ("cmd+opt+Esc", 53, C | O), ("cmd+shift+4", 21, C | S), ("cmd+C", 8, C),
                             ("ctrl+Left", 123, T), ("cmd+,", 43, C), ("cmd+ctrl+Q", 12, C | T)] as [(String, UInt32, UInt32)] {
            let p = ShortcutCombo(keyCode: k, modifiers: m).problem
            check(p == .reserved || p == .unsupportedKey, "\(name) is not allowed (\(String(describing: p)))")
        }
        check(ShortcutCombo(keyCode: 12, modifiers: C | T | O).problem == nil, "cmd+ctrl+opt+Q is fine (not reserved)")
        check(ShortcutCombo(keyCode: 49, modifiers: T | O).problem == nil, "ctrl+opt+Space is fine")

        // defaults and actions
        let d = ShortcutBindings.defaults
        check(d[.approve] == nil && d[.deny] == nil && d[.openTerminal] == nil, "approve / deny / terminal default UNSET")
        check(d[.toggleVisible] != nil && d[.openChat] != nil && d[.openPanel] != nil, "other three have defaults")
        var seen = Set<ShortcutCombo>()
        for a in ShortcutAction.allCases { if let x = d[a] { check(seen.insert(x).inserted && x.problem == nil, "default \(a.rawValue) unique and valid") } }
        check(Set(ShortcutAction.allCases.map(\.hotKeyID)).count == ShortcutAction.allCases.count, "hot key ids unique")
        check(ShortcutAction.allCases.allSatisfy { ShortcutAction.from(hotKeyID: $0.hotKeyID) == $0 }, "hot key id round trip")
        check(ShortcutAction.allCases.allSatisfy { $0.prefKey == "pengu.pref.shortcut.\($0.rawValue)" }, "pref keys under pengu.pref.shortcut.")

        // conflicts
        var b = ShortcutBindings.defaults
        let chatCombo = d[.openChat]!
        check(b.assign(chatCombo, to: .approve) == .conflict(.openChat), "same combo twice rejected")
        check(b[.approve] == nil, "rejected assign changes nothing")
        check(b.assign(chatCombo, to: .openChat) == nil, "re-assigning own combo is fine")
        check(b.assign(ShortcutCombo(keyCode: 0, modifiers: C), to: .approve) == .reserved, "reserved rejected on assign")
        check(b.assign(ShortcutCombo(keyCode: 0, modifiers: T | O), to: .approve) == nil && b[.approve] != nil, "valid assign")
        check(b.conflict(for: b[.approve]!, excluding: .deny) == .approve, "conflict lookup")
        check(b.conflict(for: b[.approve]!, excluding: .approve) == nil, "no conflict with itself")
        b.clear(.approve)
        check(b[.approve] == nil, "clear")
        b.assign(ShortcutCombo(keyCode: 0, modifiers: T | O), to: .deny)
        b.reset()
        check(b == ShortcutBindings.defaults, "reset restores defaults")

        // persistence
        let suite = "pengu.shortcuttest"
        let ud = UserDefaults(suiteName: suite)!
        ud.removePersistentDomain(forName: suite)
        check(ShortcutBindings.load(from: ud) == .defaults, "empty store loads defaults")
        var p = ShortcutBindings.defaults
        p.assign(ShortcutCombo(keyCode: 0, modifiers: T | O), to: .approve)
        p.clear(.openChat)
        p.save(to: ud)
        check(ud.string(forKey: "pengu.pref.shortcut.approve") == "0:\(T | O)", "saved under pengu.pref.shortcut.approve")
        check(ud.string(forKey: "pengu.pref.shortcut.openChat") == "none", "cleared saved as none")
        let q = ShortcutBindings.load(from: ud)
        check(q == p, "load equals saved (incl. cleared default stays cleared)")
        ud.set("garbage", forKey: "pengu.pref.shortcut.deny")
        check(ShortcutBindings.load(from: ud)[.deny] == nil, "damaged value loads as unset")
        ud.set("12:256", forKey: "pengu.pref.shortcut.deny")   // cmd+Q
        check(ShortcutBindings.load(from: ud)[.deny] == nil, "reserved stored value dropped")
        ud.set(ud.string(forKey: "pengu.pref.shortcut.approve"), forKey: "pengu.pref.shortcut.deny")
        let dup = ShortcutBindings.load(from: ud)
        check(dup[.approve] != nil && dup[.deny] == nil, "duplicate stored value: second one dropped")
        ShortcutBindings.removeStored(from: ud)
        check(ShortcutBindings.load(from: ud) == .defaults, "removeStored returns to defaults")
        ud.removePersistentDomain(forName: suite)

        // gating
        let id = UUID()
        var ctx = ShortcutContext()
        check(ShortcutGate.decide(.approve, ctx) == .ignore("no permission is waiting"), "approve ignored with nothing waiting")
        check(ShortcutGate.decide(.deny, ctx) != .run, "deny ignored with nothing waiting")
        check(ShortcutGate.decide(.openTerminal, ctx) != .run, "terminal ignored with nothing waiting")
        check(ShortcutGate.decide(.toggleVisible, ctx) == .run && ShortcutGate.decide(.openPanel, ctx) == .run, "show/hide and panel always run")
        check(ShortcutGate.decide(.openChat, ctx) == .run, "chat runs when enabled")
        ctx.chatEnabled = false
        check(ShortcutGate.decide(.openChat, ctx) != .run, "chat ignored when disabled")
        ctx.questionSessionIds = ["q1"]
        check(ShortcutGate.decide(.approve, ctx) != .run, "a waiting QUESTION does not enable approve")
        check(ShortcutGate.decide(.openTerminal, ctx) == .run && ShortcutGate.waitingSessionId(ctx) == "q1", "terminal uses the waiting question's session")
        ctx.firstPermissionId = id; ctx.permissionSessionIds = ["p1", "p2"]
        check(ShortcutGate.decide(.approve, ctx) == .run && ShortcutGate.decide(.deny, ctx) == .run, "approve / deny run with a permission waiting")
        check(ShortcutGate.waitingSessionId(ctx) == "p1", "terminal prefers the first waiting permission")

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
