using System.Text;
using System.Text.Json.Nodes;
using Pengu.Core;
using Pengu.Platform.Agents;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/InstallerTests.swift (Mac), on temp folders only. Windows: exec form entries; the symlink and
/// POSIX-permission checks are not ported (symlinks need admin or Developer Mode on Windows).</summary>
public sealed class InstallerTests : IDisposable
{
    readonly string root = Path.Combine(Path.GetTempPath(), "pengu-installer-" + Guid.NewGuid().ToString("N"));
    readonly string claude, settings, bundled, stable;

    public InstallerTests()
    {
        claude = Path.Combine(root, ".claude");
        settings = Path.Combine(claude, "settings.json");
        bundled = Path.Combine(root, "app", "pengu-hook.exe");
        stable = Path.Combine(root, "Local", "Pengu", "bin", "pengu-hook.exe");
        Directory.CreateDirectory(Path.GetDirectoryName(bundled)!);
        File.WriteAllBytes(bundled, [1, 2, 3, 4]);
    }

    public void Dispose() { try { Directory.Delete(root, true); } catch { } }

    ClaudeHookInstaller Inst(string? stablePath = null, string? bundledPath = null, IReadOnlyList<string>? others = null) =>
        new(settings, stablePath ?? stable, bundledPath ?? bundled, others);

    JsonObject Json(string path) => (JsonObject)JsonNode.Parse(File.ReadAllText(path))!;
    static int Count(JsonObject s, string ev) => (s["hooks"]?[ev] as JsonArray)?.Count ?? 0;
    string[] Backups() => Directory.Exists(claude) ? Directory.GetFiles(claude, "settings.json.bak-*") : [];
    static IEnumerable<JsonObject> Entries(JsonObject s, string ev) =>
        (s["hooks"]?[ev] as JsonArray ?? []).OfType<JsonObject>().SelectMany(g => (g["hooks"] as JsonArray ?? []).OfType<JsonObject>());

    const string Existing = """
    {
      "model": "opus",
      "env": { "K": "v" },
      "hooks": {
        "Stop": [ { "hooks": [ { "type": "command", "command": "afplay done.aiff" } ] } ],
        "Custom": [ { "hooks": [ { "type": "command", "command": "echo hi" } ] } ],
        "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "guard.sh" } ] } ]
      }
    }
    """;

    [Fact]
    public void FreshInstallCreatesTheFileWithEveryEvent()
    {
        var inst = Inst();
        var rep = inst.GetReport();
        Assert.True(rep.Status == ClaudeHookInstaller.Status.NotConnected && !rep.SettingsExists && !rep.CoucouPresent);
        var pv = inst.MakePreview(ClaudeHookInstaller.Action.Install);
        Assert.True(pv.WillCreateFile && pv.HasChanges);
        Assert.False(File.Exists(settings), "preview wrote nothing");
        Assert.False(File.Exists(stable), "preview copied nothing");
        var res = inst.Apply(pv);
        Assert.True(res.Backup == null && res.CreatedFile);
        var s = Json(settings);
        Assert.Equal(ClaudeHookInstaller.Events.Select(e => e.Event).Order(), ((JsonObject)s["hooks"]!).Select(kv => kv.Key).Order());
        Assert.Equal(2, Count(s, "PreToolUse"));
        var perm = Entries(s, "PermissionRequest").Single();
        Assert.Equal(120, (int)perm["timeout"]!);
        Assert.Equal(stable.Replace('\\', '/'), (string?)perm["command"]);
        Assert.Empty((JsonArray)perm["args"]!);
        var ask = s["hooks"]!["PreToolUse"]!.AsArray().OfType<JsonObject>().Single(g => (string?)g["matcher"] == "AskUserQuestion");
        var askHook = ask["hooks"]![0]!;
        Assert.Equal(130, (int)askHook["timeout"]!);
        Assert.Equal("--ask", (string?)askHook["args"]![0]);
        Assert.True(File.Exists(stable), "helper copied");
        Assert.Equal(ClaudeHookInstaller.Status.Connected, inst.GetReport().Status);
        Assert.DoesNotContain(Encoding.UTF8.GetString(File.ReadAllBytes(settings)), "\\\\");   // forward slashes, no escaped backslashes
        Assert.False(File.ReadAllBytes(settings).AsSpan().StartsWith(new byte[] { 0xEF, 0xBB, 0xBF }), "no BOM");
    }

    [Fact]
    public void InstallMergesIntoExistingSettingsAndUninstallRestoresTheRest()
    {
        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, Existing);
        var original = File.ReadAllText(settings);
        var inst = Inst();
        var pv = inst.MakePreview(ClaudeHookInstaller.Action.Install);
        Assert.False(pv.WillCreateFile);
        Assert.Contains(pv.Diff, d => d.Kind == ClaudeHookInstaller.DiffKind.Added && d.Text.Contains("pengu-hook"));
        var res = inst.Apply(pv);
        Assert.NotNull(res.Backup);
        Assert.Single(Backups());
        Assert.Equal(original, File.ReadAllText(res.Backup!));
        var s = Json(settings);
        Assert.Equal("opus", (string?)s["model"]);
        Assert.Equal("v", (string?)s["env"]!["K"]);
        Assert.Equal(2, Count(s, "Stop"));
        Assert.Equal(1, Count(s, "Custom"));
        Assert.Equal(3, Count(s, "PreToolUse"));
        Assert.Equal("model", ((JsonObject)s).First().Key);   // key order of the user's file is kept

        // Re-install: no changes, no extra backup, bytes identical.
        var before = File.ReadAllBytes(settings);
        var again = inst.MakePreview(ClaudeHookInstaller.Action.Install);
        Assert.False(again.HasChanges);
        inst.Apply(again);
        Assert.Equal(before, File.ReadAllBytes(settings));
        Assert.Single(Backups());

        // Helper path change -> needsUpdate -> update replaces, no duplicates.
        string stable2 = Path.Combine(root, "Other", "pengu-hook.exe");
        var inst2 = Inst(stable2);
        Assert.Equal(ClaudeHookInstaller.Status.NeedsUpdate, inst2.GetReport().Status);
        inst2.Apply(inst2.MakePreview(ClaudeHookInstaller.Action.Install));
        Assert.Equal(ClaudeHookInstaller.Status.Connected, inst2.GetReport().Status);
        s = Json(settings);
        Assert.Equal(2, Count(s, "Stop"));
        Assert.Equal(3, Count(s, "PreToolUse"));
        var all = File.ReadAllText(settings);
        Assert.DoesNotContain(stable.Replace('\\', '/'), all);
        Assert.Contains(stable2.Replace('\\', '/'), all);

        // A timeout change also needs an update.
        var t = (JsonObject)Json(settings).DeepClone();
        Entries(t, "Stop").First(e => ((string?)e["command"])!.Contains("pengu-hook"))["timeout"] = 99;
        Assert.Equal(ClaudeHookInstaller.Status.NeedsUpdate, inst2.StatusOf(t));

        // Uninstall: ours gone, everything else kept.
        inst2.Apply(inst2.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        Assert.DoesNotContain("pengu-hook", File.ReadAllText(settings));
        s = Json(settings);
        Assert.Equal(1, Count(s, "Stop"));
        Assert.Equal(1, Count(s, "PreToolUse"));
        Assert.Equal(1, Count(s, "Custom"));
        Assert.Equal("opus", (string?)s["model"]);
        Assert.Equal(ClaudeHookInstaller.Status.NotConnected, inst2.GetReport().Status);
        Assert.False(inst2.MakePreview(ClaudeHookInstaller.Action.Uninstall).HasChanges, "second uninstall is a no-op");
    }

    [Fact]
    public void MixedGroupKeepsTheOtherCommandAndEmptyHooksGoAway()
    {
        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, """{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"C:/x/pengu-hook.exe"},{"type":"command","command":"other"}]}]}}""");
        var inst = Inst();
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        Assert.Equal(1, Count(Json(settings), "Stop"));
        Assert.Equal("other", (string?)Entries(Json(settings), "Stop").Single()["command"]);

        File.WriteAllText(settings, """{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"C:/x/pengu-hook.exe"}]}]}}""");
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        Assert.Null(Json(settings)["hooks"]);
    }

    [Fact]
    public void RefusesWhenTheFileChangedSinceThePreview()
    {
        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, Existing);
        var inst = Inst();
        var pv = inst.MakePreview(ClaudeHookInstaller.Action.Install);
        var sneaky = "{\"model\":\"sonnet\"}";
        File.WriteAllText(settings, sneaky);
        int nb = Backups().Length;
        var e = Assert.Throws<ClaudeSettingsFile.Failure>(() => inst.Apply(pv));
        Assert.Contains("changed since the preview", e.Message);
        Assert.Equal(sneaky, File.ReadAllText(settings));
        Assert.Equal(nb, Backups().Length);

        // The file appeared after a preview made when it was absent.
        File.Delete(settings);
        var pv2 = inst.MakePreview(ClaudeHookInstaller.Action.Install);
        File.WriteAllText(settings, sneaky);
        Assert.ThrowsAny<Exception>(() => inst.Apply(pv2));
        Assert.Equal(sneaky, File.ReadAllText(settings));
    }

    [Fact]
    public void InvalidJsonOrOddHooksAreNeverTouched()
    {
        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, "{ not json");
        Assert.Throws<ClaudeSettingsFile.Failure>(() => Inst().MakePreview(ClaudeHookInstaller.Action.Install));
        File.WriteAllText(settings, """{"hooks":"oops"}""");
        Assert.Throws<ClaudeSettingsFile.Failure>(() => Inst().MakePreview(ClaudeHookInstaller.Action.Install));
        File.WriteAllText(settings, """{"hooks":{"Stop":"oops"}}""");
        Assert.Throws<ClaudeSettingsFile.Failure>(() => Inst().MakePreview(ClaudeHookInstaller.Action.Install));
        File.WriteAllText(settings, "  \n ");
        Assert.True(Inst().MakePreview(ClaudeHookInstaller.Action.Install).HasChanges, "a blank file is an empty object");
    }

    [Fact]
    public void CoucouIsDetectedAndNeverModified()
    {
        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, """{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"C:/coucou/nb-hook"}]}],"Notification":[{"hooks":[{"type":"command","command":"C:/NotchBuddy.app/x"}]}]}}""");
        var inst = Inst();
        var rep = inst.GetReport();
        Assert.True(rep.CoucouPresent && rep.Status == ClaudeHookInstaller.Status.NotConnected);
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Install));
        var flat = File.ReadAllText(settings);
        Assert.Contains("coucou/nb-hook", flat);
        Assert.Contains("NotchBuddy.app", flat);
        Assert.True(inst.GetReport().CoucouPresent);
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        var flat2 = File.ReadAllText(settings);
        Assert.Contains("coucou/nb-hook", flat2);
        Assert.Contains("NotchBuddy.app", flat2);
        Assert.DoesNotContain("pengu-hook", flat2);
    }

    [Fact]
    public void HelperCopyRefreshAndMissingHelper()
    {
        var inst = Inst();
        inst.InstallHelperCopy(force: true);
        Assert.False(inst.RefreshHelperCopyIfInstalled(), "no refresh when current");
        File.WriteAllBytes(bundled, [9, 9, 9]);
        Assert.True(inst.RefreshHelperCopyIfInstalled() && inst.HelperCopyIsCurrent(), "refresh when changed");

        Directory.CreateDirectory(claude);
        File.WriteAllText(settings, "{\"model\":\"x\"}");
        var before = File.ReadAllBytes(settings);
        var bad = Inst(bundledPath: Path.Combine(root, "missing.exe"));
        Assert.Throws<ClaudeHookInstaller.Failure>(() => bad.Apply(bad.MakePreview(ClaudeHookInstaller.Action.Install)));
        Assert.Equal(before, File.ReadAllBytes(settings));
    }

    [Fact]
    public void ClaudeConfigDirAndStandardPaths()
    {
        string home = Path.Combine(root, "home");
        string custom = Path.Combine(root, "custom-claude");
        Assert.Equal(custom, ClaudeHookInstaller.ClaudeConfigDir(k => k == "CLAUDE_CONFIG_DIR" ? custom : null, home));
        Assert.Equal(Path.Combine(home, ".claude"), ClaudeHookInstaller.ClaudeConfigDir(k => k == "CLAUDE_CONFIG_DIR" ? "" : null, home));
        Assert.Equal(Path.Combine(home, ".claude"), ClaudeHookInstaller.ClaudeConfigDir(k => k == "CLAUDE_CONFIG_DIR" ? "  " : null, home));
        Assert.Equal(Path.Combine(home, ".claude"), ClaudeHookInstaller.ClaudeConfigDir(_ => null, home));
        var others = HelperCleanup.StandardOtherFiles(home, "claude", _ => null);
        Assert.Contains(Path.Combine(home, ".codex", "hooks.json"), others);
        Assert.Contains(Path.Combine(home, ".gemini", "config", "hooks.json"), others);
        Assert.DoesNotContain(others, p => p.EndsWith("settings.json"));
        Assert.Contains(Path.Combine(root, "cx", "hooks.json"), HelperCleanup.StandardOtherFiles(home, "claude", k => k == "CODEX_HOME" ? Path.Combine(root, "cx") : null));
        Assert.EndsWith(Path.Combine("Pengu", "bin", "pengu-hook.exe"), ClaudeHookInstaller.StableHelperDefault);
    }

    [Fact]
    public void HelperCleanupRules()
    {
        Assert.True(HelperCleanup.ShouldRemove([null, null, null]));
        Assert.True(HelperCleanup.ShouldRemove(["{}", "{\"hooks\":{}}", null]));
        Assert.False(HelperCleanup.ShouldRemove(["{}", "\"C:/x/pengu-hook.exe\" --agent codex", null]));
        Assert.False(HelperCleanup.ShouldRemove([null, null, "C:/x/pengu-hook.exe"]));

        Directory.CreateDirectory(root);
        string h = Path.Combine(root, "pengu-hook.exe");
        File.WriteAllText(h, "x");
        string a = Path.Combine(root, "a.json"), b = Path.Combine(root, "b.json"), c = Path.Combine(root, "c.json");
        File.WriteAllText(a, "{}");
        File.WriteAllText(b, "{\"hooks\":\"C:/x/pengu-hook.exe\"}");
        Assert.Equal(HelperCleanup.Outcome.KeptInUse, HelperCleanup.Run(h, [a, b, c]));
        Assert.True(File.Exists(h));
        Assert.Equal(HelperCleanup.Outcome.Removed, HelperCleanup.Run(h, [a, c]));
        Assert.False(File.Exists(h));
        Assert.Equal(HelperCleanup.Outcome.NothingToRemove, HelperCleanup.Run(h, [a]));

        // apply(uninstall) runs the cleanup, keeping the helper while another agent file references it.
        string other = Path.Combine(root, "codex-hooks.json");
        var inst = Inst(others: [other]);
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Install));
        Assert.True(File.Exists(stable));
        File.WriteAllText(other, "C:/x/pengu-hook.exe");
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        Assert.True(File.Exists(stable), "kept while Codex still uses it");
        File.WriteAllText(other, "{}");
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Install));
        inst.Apply(inst.MakePreview(ClaudeHookInstaller.Action.Uninstall));
        Assert.False(File.Exists(stable), "removed when nothing references it");
        Assert.DoesNotContain("pengu-hook", File.ReadAllText(settings));
    }

    [Fact]
    public void TimeoutOrdering() =>
        Assert.True(HookTimeouts.ServerPermission < HookTimeouts.HelperPermission && HookTimeouts.HelperPermission < HookTimeouts.AgentPermission
                    && HookTimeouts.ServerQuestion < HookTimeouts.HelperQuestion && HookTimeouts.HelperQuestion < HookTimeouts.AgentQuestion);
}
