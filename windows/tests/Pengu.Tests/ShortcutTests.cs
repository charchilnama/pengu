using Pengu.Core.Shortcuts;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/ShortcutTests.swift plus the Windows rules (names, VK table, reserved set, recorder).</summary>
public class ShortcutTests
{
    const uint A = ShortcutMods.Alt, C = ShortcutMods.Ctrl, S = ShortcutMods.Shift, W = ShortcutMods.Win;
    const uint P = 'P';

    static ShortcutCombo Combo(uint vk, uint mods) => new(vk, mods);

    // ---- encode / decode ----

    [Fact]
    public void EncodeDecode()
    {
        var c = Combo(P, C | A | S);
        Assert.Equal("ctrl+alt+shift+p", c.Encoded);
        Assert.Equal(c, ShortcutCombo.Decode(c.Encoded));
        Assert.Equal("f5", Combo(0x74, 0).Encoded);
        Assert.Equal("ctrl+alt+comma", Combo(0xBC, C | A).Encoded);
        Assert.Equal("ctrl+alt+shift+win+p", Combo(P, C | A | S | W).Encoded);
        Assert.Equal(P, ShortcutCombo.Decode("ctrl+alt+shift+p")!.Value.Vk);
        Assert.Equal(C | A | S, ShortcutCombo.Decode("ctrl+alt+shift+p")!.Value.Modifiers);
    }

    [Fact]
    public void DecodeIsTolerantAndStrict()
    {
        Assert.Equal(Combo(P, C | A), ShortcutCombo.Decode("  Ctrl + ALT +  P "));
        Assert.Equal(Combo(0x74, 0), ShortcutCombo.Decode("F5"));
        foreach (var bad in new[] { "", "   ", "ctrl+", "+p", "ctrl++p", "ctrl", "ctrl+alt", "ctrl+bogus", "bogus", "ctrl+ctrl+p",
                                    "ctrl+p+q", "p+ctrl", "ctrl+p+", "35:4096", "a:b", "ctrl+alt+shift+win+win+p", "ctrl alt p", "+" })
            Assert.Null(ShortcutCombo.Decode(bad));
        Assert.Null(ShortcutCombo.Decode(null));
        // Swift rejected unknown keys; the key names Esc/Backspace/Delete are known (only Problem rejects them).
        Assert.Equal(Combo(ShortcutKeys.Esc, C), ShortcutCombo.Decode("ctrl+esc"));
    }

    [Fact]
    public void InitMasksStrayModifierBits()
    {
        Assert.Equal(ShortcutMods.All, Combo(P, 0xFFFF).Modifiers);
        Assert.Equal(0x1u | 0x2 | 0x4 | 0x8, ShortcutMods.All);
    }

    [Fact]
    public void RoundTripEveryKeyName()
    {
        var names = new List<string>();
        for (char ch = 'a'; ch <= 'z'; ch++) names.Add(ch.ToString());
        for (char ch = '0'; ch <= '9'; ch++) names.Add(ch.ToString());
        for (int f = 1; f <= 24; f++) names.Add($"f{f}");
        names.AddRange(["enter", "tab", "space", "left", "up", "right", "down", "semicolon", "equals", "comma", "minus", "period",
                        "slash", "backquote", "bracketleft", "backslash", "bracketright", "quote", "esc", "backspace", "delete"]);
        var seen = new HashSet<uint>();
        foreach (var n in names)
        {
            var vk = ShortcutKeys.VkForName(n);
            Assert.NotNull(vk);
            Assert.True(seen.Add(vk!.Value), n);
            var x = Combo(vk.Value, C | S);
            Assert.Equal($"ctrl+shift+{n}", x.Encoded);
            Assert.Equal(x, ShortcutCombo.Decode(x.Encoded));
        }
        Assert.Equal(names.Count, seen.Count);
    }

    [Fact]
    public void KeyTableCodes()
    {
        Assert.Equal(0x41u, ShortcutKeys.VkForName("a"));
        Assert.Equal(0x5Au, ShortcutKeys.VkForName("z"));
        Assert.Equal(0x30u, ShortcutKeys.VkForName("0"));
        Assert.Equal(0x39u, ShortcutKeys.VkForName("9"));
        Assert.Equal(0x70u, ShortcutKeys.VkForName("f1"));
        Assert.Equal(0x87u, ShortcutKeys.VkForName("f24"));
        Assert.Equal(0x0Du, ShortcutKeys.VkForName("enter"));
        Assert.Equal(0x09u, ShortcutKeys.VkForName("tab"));
        Assert.Equal(0x20u, ShortcutKeys.VkForName("space"));
        Assert.Equal(new uint?[] { 0x25, 0x26, 0x27, 0x28 }, new[] { "left", "up", "right", "down" }.Select(ShortcutKeys.VkForName).ToArray());
        Assert.Equal(new uint?[] { 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xC0, 0xDB, 0xDC, 0xDD, 0xDE },
            new[] { "semicolon", "equals", "comma", "minus", "period", "slash", "backquote", "bracketleft", "backslash", "bracketright", "quote" }
                .Select(ShortcutKeys.VkForName).ToArray());
        Assert.Equal(0x1Bu, ShortcutKeys.VkForName("esc"));
        Assert.Equal(0x08u, ShortcutKeys.VkForName("backspace"));
        Assert.Equal(0x2Eu, ShortcutKeys.VkForName("delete"));
        Assert.Null(ShortcutKeys.Name(0x07));
        Assert.Null(ShortcutKeys.Name(0x88));
    }

    // ---- display ----

    [Fact]
    public void Display()
    {
        Assert.Equal("Ctrl+Alt+P", Combo(P, C | A).Display);
        Assert.Equal("Ctrl+Alt+Shift+Win+P", Combo(P, C | A | S | W).Display);
        Assert.Equal("Ctrl+Shift+C", Combo('C', C | S).Display);
        Assert.Equal("F1", Combo(0x70, 0).Display);
        Assert.Equal("Ctrl+,", Combo(0xBC, C).Display);
        Assert.Equal("Alt+;", Combo(0xBA, A).Display);
        Assert.Equal("Alt+`", Combo(0xC0, A).Display);
        Assert.Equal("Alt+\\", Combo(0xDC, A).Display);
        Assert.Equal("Ctrl+Enter", Combo(0x0D, C).Display);
        Assert.Equal("Ctrl+Space", Combo(0x20, C).Display);
        Assert.Equal("Ctrl+Left", Combo(0x25, C).Display);
        Assert.Equal("Ctrl+Down", Combo(0x28, C).Display);
        Assert.Equal("Ctrl+5", Combo('5', C).Display);
        Assert.Equal("Esc", Combo(0x1B, 0).Display);
        Assert.Equal("Backspace", Combo(0x08, 0).Display);
        Assert.Equal("Delete", Combo(0x2E, 0).Display);
        Assert.Equal("?", Combo(0x07, 0).Display);
    }

    // ---- validation ----

    [Fact]
    public void Validation()
    {
        Assert.Null(Combo(P, C | A).Problem);
        Assert.Equal(ShortcutProblem.NeedsModifier, Combo(P, 0).Problem);
        Assert.Equal(ShortcutProblem.NeedsModifier, Combo(P, S).Problem);
        Assert.Equal(ShortcutProblem.NeedsModifier, Combo('5', 0).Problem);
        Assert.Null(Combo(P, A).Problem);
        Assert.Equal(ShortcutProblem.Reserved, Combo(P, C).Problem);   // Ctrl+P is on the list
        Assert.Null(Combo(P, A | S).Problem);
        Assert.Null(Combo(0x70, 0).Problem);          // bare F1
        Assert.Null(Combo(0x87, 0).Problem);          // bare F24
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0x1B, C | A).Problem);   // Esc
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0x08, C | A).Problem);   // Backspace
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0x2E, C | A).Problem);   // Delete
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0xFF, C).Problem);
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0xFF, 0).Problem);       // unsupported wins over needsModifier
        Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(0x1B, W).Problem);       // unsupported wins over reserved
    }

    [Fact]
    public void FunctionKeysAreTheOnlyBareKeys()
    {
        for (uint vk = 0x70; vk <= 0x87; vk++)
        {
            Assert.True(ShortcutKeys.IsFunctionKey(vk));
            var p = Combo(vk, 0).Problem;
            if (vk == 0x7B) Assert.Equal(ShortcutProblem.Reserved, p); else Assert.Null(p);
        }
        Assert.False(ShortcutKeys.IsFunctionKey(0x6F));
        Assert.False(ShortcutKeys.IsFunctionKey(0x88));
    }

    [Fact]
    public void ReservedCombos()
    {
        // Any Win combo.
        Assert.Equal(ShortcutProblem.Reserved, Combo('E', W | C).Problem);
        Assert.Equal(ShortcutProblem.Reserved, Combo('D', W | C | A).Problem);
        Assert.Equal(ShortcutProblem.Reserved, Combo(0x70, W).Problem);
        Assert.Equal(ShortcutProblem.Reserved, Combo(P, C | A | S | W).Problem);
        // Bare F12, but not with a modifier.
        Assert.Equal(ShortcutProblem.Reserved, Combo(0x7B, 0).Problem);
        Assert.Null(Combo(0x7B, C).Problem);
        Assert.Null(Combo(0x7B, A).Problem);
        // Exact-modifier list.
        foreach (var k in "CVXZASYFPWNT")
            Assert.Equal(ShortcutProblem.Reserved, Combo(k, C).Problem);
        Assert.Null(Combo('C', C | A).Problem);
        Assert.Null(Combo('C', C | S).Problem);
        Assert.Null(Combo('P', C | A | S).Problem);
        Assert.Null(Combo('P', A).Problem);
        // Alt+Tab, Alt+F4 (F4 is allowed, Tab is a real key).
        Assert.Equal(ShortcutProblem.Reserved, Combo(0x09, A).Problem);
        Assert.Equal(ShortcutProblem.Reserved, Combo(0x73, A).Problem);
        Assert.Null(Combo(0x73, A | C).Problem);
        Assert.Null(Combo(0x09, C | A).Problem);
        // Esc / Delete variants are rejected earlier as unsupported but are listed anyway.
        foreach (var (vk, m) in new (uint, uint)[] { (0x1B, A), (0x1B, C), (0x1B, C | S), (0x2E, C | A) })
        {
            Assert.Equal(ShortcutProblem.UnsupportedKey, Combo(vk, m).Problem);
            Assert.True(ShortcutReserved.IsReserved(Combo(vk, m)));
        }
        Assert.False(ShortcutReserved.IsReserved(Combo(0x1B, C | A)));
    }

    [Fact]
    public void ProblemMessages()
    {
        Assert.Equal("That key can't be used.", ShortcutProblem.UnsupportedKey.Message);
        Assert.Equal("Hold Ctrl or Alt with the key.", ShortcutProblem.NeedsModifier.Message);
        Assert.Equal("Windows already uses that combination.", ShortcutProblem.Reserved.Message);
        Assert.Equal("Already used for \"Chat with Pengu\".", ShortcutProblem.ConflictWith(ShortcutAction.OpenChat).Message);
    }

    // ---- defaults and actions ----

    [Fact]
    public void DefaultsAndActions()
    {
        var d = ShortcutBindings.Defaults();
        Assert.Null(d[ShortcutAction.Approve]);
        Assert.Null(d[ShortcutAction.Deny]);
        Assert.Null(d[ShortcutAction.OpenTerminal]);
        Assert.Null(d[ShortcutAction.OpenPanel]);   // D8: the Mac's panel default is dropped on Windows
        Assert.Equal(Combo(P, C | A | S), d[ShortcutAction.ToggleVisible]);
        Assert.Equal(Combo('C', C | A | S), d[ShortcutAction.OpenChat]);
        var seen = new HashSet<ShortcutCombo>();
        foreach (var a in ShortcutActions.All) if (d[a] is { } x) Assert.True(seen.Add(x) && x.Problem == null, a.RawValue());
        Assert.Equal(new[] { "toggleVisible", "openChat", "openPanel", "approve", "deny", "openTerminal" }, ShortcutActions.All.Select(a => a.RawValue()));
        Assert.Equal(new uint[] { 1, 2, 3, 4, 5, 6 }, ShortcutActions.All.Select(a => a.HotKeyId()));
        Assert.True(ShortcutActions.All.All(a => ShortcutActions.FromHotKeyId(a.HotKeyId()) == a));
        Assert.Null(ShortcutActions.FromHotKeyId(0));
        Assert.Null(ShortcutActions.FromHotKeyId(7));
        Assert.Equal("Show / hide Pengu", ShortcutAction.ToggleVisible.Title());
        Assert.Equal("Open the Pengu panel", ShortcutAction.OpenPanel.Title());
        Assert.Equal("Approve the waiting permission", ShortcutAction.Approve.Title());
        Assert.Equal("Deny the waiting permission", ShortcutAction.Deny.Title());
        Assert.Equal("Open terminal for the waiting session", ShortcutAction.OpenTerminal.Title());
    }

    // ---- conflicts ----

    [Fact]
    public void ConflictsAndAssign()
    {
        var d = ShortcutBindings.Defaults();
        var b = ShortcutBindings.Defaults();
        var chatCombo = d[ShortcutAction.OpenChat]!.Value;
        Assert.Equal(ShortcutProblem.ConflictWith(ShortcutAction.OpenChat), b.Assign(chatCombo, ShortcutAction.Approve));
        Assert.Null(b[ShortcutAction.Approve]);
        Assert.Null(b.Assign(chatCombo, ShortcutAction.OpenChat));
        Assert.Equal(ShortcutProblem.Reserved, b.Assign(Combo('A', C), ShortcutAction.Approve));
        Assert.Equal(ShortcutProblem.Reserved, b.Assign(Combo('K', W | C), ShortcutAction.Approve));
        Assert.Null(b.Assign(Combo('A', C | A), ShortcutAction.Approve));
        Assert.NotNull(b[ShortcutAction.Approve]);
        Assert.Equal(ShortcutAction.Approve, b.Conflict(b[ShortcutAction.Approve]!.Value, ShortcutAction.Deny));
        Assert.Null(b.Conflict(b[ShortcutAction.Approve]!.Value, ShortcutAction.Approve));
        b.Clear(ShortcutAction.Approve);
        Assert.Null(b[ShortcutAction.Approve]);
        b.Assign(Combo('A', C | A), ShortcutAction.Deny);
        Assert.NotEqual(ShortcutBindings.Defaults(), b);
        b.Reset();
        Assert.Equal(ShortcutBindings.Defaults(), b);
        // A validity problem wins over a conflict.
        Assert.Equal(ShortcutProblem.NeedsModifier, b.ProblemFor(Combo(P, 0), ShortcutAction.Approve));
    }

    // ---- persistence ----

    [Fact]
    public void Persistence()
    {
        Assert.Equal(ShortcutBindings.Defaults(), ShortcutBindings.Load(new Dictionary<string, string>()));
        Assert.Equal(ShortcutBindings.Defaults(), ShortcutBindings.Load(null));
        var p = ShortcutBindings.Defaults();
        p.Assign(Combo('A', C | A), ShortcutAction.Approve);
        p.Clear(ShortcutAction.OpenChat);
        var store = new Dictionary<string, string>();
        p.Save(store);
        Assert.Equal(6, store.Count);
        Assert.Equal("ctrl+alt+a", store["approve"]);
        Assert.Equal("none", store["openChat"]);
        Assert.Equal("none", store["deny"]);
        Assert.Equal("ctrl+alt+shift+p", store["toggleVisible"]);
        Assert.Equal(p, ShortcutBindings.Load(store));   // a cleared default stays cleared

        store["deny"] = "garbage";
        Assert.Null(ShortcutBindings.Load(store)[ShortcutAction.Deny]);
        store["deny"] = "ctrl+c";                         // reserved
        Assert.Null(ShortcutBindings.Load(store)[ShortcutAction.Deny]);
        store["deny"] = "win+q";                          // reserved (Win)
        Assert.Null(ShortcutBindings.Load(store)[ShortcutAction.Deny]);
        store["deny"] = "ctrl+alt+esc";                   // unsupported key
        Assert.Null(ShortcutBindings.Load(store)[ShortcutAction.Deny]);
        store["deny"] = store["approve"];                 // duplicate: the second one is dropped
        var dup = ShortcutBindings.Load(store);
        Assert.NotNull(dup[ShortcutAction.Approve]);
        Assert.Null(dup[ShortcutAction.Deny]);
    }

    [Fact]
    public void LoadNeverFallsBackToAClashingDefault()
    {
        // openPanel stored with the toggleVisible default combo: it must end up unset, not clash.
        var store = new Dictionary<string, string> { ["openPanel"] = "ctrl+alt+shift+p" };
        var b = ShortcutBindings.Load(store);
        Assert.NotNull(b[ShortcutAction.ToggleVisible]);
        Assert.Null(b[ShortcutAction.OpenPanel]);
        // A damaged entry for a defaulted action is unset, not the default.
        Assert.Null(ShortcutBindings.Load(new Dictionary<string, string> { ["toggleVisible"] = "???" })[ShortcutAction.ToggleVisible]);
        // Removing the stored values (an empty dictionary) returns to defaults.
        Assert.Equal(ShortcutBindings.Defaults(), ShortcutBindings.Load(new Dictionary<string, string>()));
    }

    // ---- gating ----

    [Fact]
    public void Gating()
    {
        var ctx = new ShortcutContext();
        Assert.Equal(ShortcutDecision.Ignore("no permission is waiting"), ShortcutGate.Decide(ShortcutAction.Approve, ctx));
        Assert.False(ShortcutGate.Decide(ShortcutAction.Deny, ctx).Run);
        Assert.False(ShortcutGate.Decide(ShortcutAction.OpenTerminal, ctx).Run);
        Assert.True(ShortcutGate.Decide(ShortcutAction.ToggleVisible, ctx).Run && ShortcutGate.Decide(ShortcutAction.OpenPanel, ctx).Run);
        Assert.True(ShortcutGate.Decide(ShortcutAction.OpenChat, ctx).Run);
        ctx = ctx with { ChatEnabled = false };
        Assert.False(ShortcutGate.Decide(ShortcutAction.OpenChat, ctx).Run);
        Assert.Equal("chat is off", ShortcutGate.Decide(ShortcutAction.OpenChat, ctx).Reason);
        ctx = ctx with { QuestionSessionIds = ["q1"] };
        Assert.False(ShortcutGate.Decide(ShortcutAction.Approve, ctx).Run);   // a waiting question does not enable approve
        Assert.True(ShortcutGate.Decide(ShortcutAction.OpenTerminal, ctx).Run);
        Assert.Equal("q1", ShortcutGate.WaitingSessionId(ctx));
        ctx = ctx with { FirstPermissionId = "perm-1", PermissionSessionIds = ["p1", "p2"] };
        Assert.True(ShortcutGate.Decide(ShortcutAction.Approve, ctx).Run && ShortcutGate.Decide(ShortcutAction.Deny, ctx).Run);
        Assert.Equal("p1", ShortcutGate.WaitingSessionId(ctx));
        Assert.Equal("nothing is waiting", ShortcutGate.Decide(ShortcutAction.OpenTerminal, new ShortcutContext()).Reason);
    }

    // ---- recorder ----

    [Fact]
    public void RecorderClassify()
    {
        foreach (uint vk in new uint[] { 0x10, 0x11, 0x12, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C })
        {
            Assert.Equal(RecorderKey.Ignore, ShortcutRecorder.Classify(vk, 0));
            Assert.Equal(RecorderKey.Ignore, ShortcutRecorder.Classify(vk, C | A));
        }
        Assert.Equal(RecorderKey.Cancel, ShortcutRecorder.Classify(0x1B, 0));
        Assert.Equal(RecorderKey.Clear, ShortcutRecorder.Classify(0x08, 0));
        Assert.Equal(RecorderKey.Clear, ShortcutRecorder.Classify(0x2E, 0));
        // With a modifier they are recorded (and then rejected by validation).
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(0x1B, C));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(0x08, A));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(0x2E, C | A));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(P, C | A));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(P, 0));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(0x70, 0));
        Assert.Equal(RecorderKey.Record, ShortcutRecorder.Classify(0x0D, 0));
    }
}
