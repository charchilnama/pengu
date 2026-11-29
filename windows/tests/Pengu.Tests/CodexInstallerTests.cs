using System.Text.Json.Nodes;
using Pengu.Platform.Agents;
using Pengu.Platform.Agents.Codex;
using Xunit;
using Act = Pengu.Platform.Agents.ClaudeHookInstaller.Action;
using St = Pengu.Platform.Agents.ClaudeHookInstaller.Status;

namespace Pengu.Tests;

/// <summary>Port of the installer sections of Tests/CodexTests.swift. Temp folders only; never touches %USERPROFILE%\.codex.</summary>
public sealed class CodexInstallerTests : IDisposable
{
    readonly string root = Path.Combine(Path.GetTempPath(), "pengu-codex-" + Guid.NewGuid().ToString("N"));
    readonly string codex, hooks, config, bundled, stable;

    public CodexInstallerTests()
    {
        codex = Path.Combine(root, "codex");
        hooks = Path.Combine(codex, "hooks.json");
        config = Path.Combine(codex, "config.toml");
        bundled = Path.Combine(root, "app", "pengu-hook.exe");
        stable = Path.Combine(root, "Local", "Pengu", "bin", "pengu-hook.exe");
        Directory.CreateDirectory(codex);
        Directory.CreateDirectory(Path.GetDirectoryName(bundled)!);
        File.WriteAllBytes(bundled, [1, 2, 3]);
    }

    public void Dispose() { try { Directory.Delete(root, true); } catch { } }

    CodexInstaller Inst(string? stablePath = null, string? bundledPath = null, string[]? others = null, string[]? extra = null) =>
        new(hooks, config, stablePath ?? stable, bundledPath ?? bundled, others, extra);

    static JsonObject Obj(string s) => (JsonObject)JsonNode.Parse(s)!;
    JsonObject Json() => Obj(File.ReadAllText(hooks));
    string[] Backups() => Directory.GetFiles(codex, "hooks.json.bak-*");
    static JsonArray Groups(JsonObject s, string ev) => s["hooks"]?[ev] as JsonArray ?? [];
    static string Canon(JsonNode? n) => n?.ToJsonString() ?? "null";
    string Cmd(string helper) => $"\"{helper.Replace('\\', '/')}\" --agent codex";

    const string Impeccable = """
    {
      "hooks": {
        "PostToolUse": [
          { "matcher": "Edit|Write|apply_patch",
            "hooks": [ { "type": "command", "command": "node '/x/hook.mjs'", "timeout": 5, "statusMessage": "Checking UI changes",
                         "commandWindows": "if exist \"/x/hook.mjs\" (node \"/x/hook.mjs\" & exit /b)" } ] }
        ],
        "Stop": [ { "hooks": [ { "type": "command", "command": "node '/x/hook2.mjs'", "timeout": 30, "statusMessage": "Design deep pass" } ] } ]
      }
    }
    """;

    [Fact]
    public void FreshInstallWritesEveryEventAndUninstallLeavesAnEmptyObject()
    {
        File.Delete(hooks);
        var inst = Inst();
        var rep = inst.GetReport();
        Assert.True(rep.Status == St.NotConnected && !rep.SettingsExists && rep.UnreviewedCount == 0);
        var pv = inst.MakePreview(Act.Install);
        Assert.True(pv.HasChanges && pv.WillCreateFile);
        Assert.False(File.Exists(hooks), "preview writes nothing");
        Assert.False(File.Exists(stable), "preview copies nothing");
        var res = inst.Apply(pv);
        Assert.True(res.Backup == null && res.CreatedFile);
        Assert.True(File.Exists(stable), "helper copied");
        var s = Json();
        foreach (var (ev, timeout) in CodexHooksFile.Events)
        {
            var g = Groups(s, ev);
            Assert.Single(g);
            var h = g[0]!["hooks"]![0]!;
            Assert.Equal("command", (string?)h["type"]);
            Assert.Equal(timeout, (int)h["timeout"]!);
            Assert.Equal(Cmd(stable), (string?)h["command"]);
            Assert.Null(g[0]!["matcher"]);
        }
        Assert.Equal(CodexHooksFile.Events.Length, ((JsonObject)s["hooks"]!).Count);
        Assert.Equal(120, (int)Groups(s, "PermissionRequest")[0]!["hooks"]![0]!["timeout"]!);
        Assert.False(File.ReadAllBytes(hooks).AsSpan().StartsWith(new byte[] { 0xEF, 0xBB, 0xBF }), "no BOM");
        rep = inst.GetReport();
        Assert.True(rep.Status == St.Connected && rep.SettingsExists);
        Assert.Equal(CodexHooksFile.Events.Length, rep.UnreviewedCount);

        // Idempotent re-install.
        var bytes = File.ReadAllBytes(hooks);
        var again = inst.MakePreview(Act.Install);
        Assert.False(again.HasChanges);
        Assert.Null(inst.Apply(again).Backup);
        Assert.Equal(bytes, File.ReadAllBytes(hooks));

        // Uninstall from a Pengu-only file.
        var un = inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.NotNull(un.Backup);
        Assert.Single(Backups());
        Assert.Equal(0, Json().Count);
        Assert.Equal(St.NotConnected, inst.GetReport().Status);
        Assert.False(inst.MakePreview(Act.Uninstall).HasChanges, "second uninstall is a no-op");
    }

    [Fact]
    public void InstallAppendsAfterTheUsersHooksAndUninstallRestoresThem()
    {
        File.WriteAllText(hooks, Impeccable);
        var original = Obj(Impeccable);
        var inst = Inst();
        var pv = inst.MakePreview(Act.Install);
        Assert.False(pv.WillCreateFile);
        Assert.Contains(pv.Diff, d => d.Kind == ClaudeHookInstaller.DiffKind.Added);
        Assert.DoesNotContain(pv.Diff, d => d.Kind == ClaudeHookInstaller.DiffKind.Removed);
        var res = inst.Apply(pv);
        Assert.Single(Backups());
        Assert.Equal(Impeccable, File.ReadAllText(res.Backup!));
        var s = Json();
        foreach (var ev in new[] { "PostToolUse", "Stop" })
        {
            Assert.Equal(Canon(Groups(original, ev)[0]), Canon(Groups(s, ev)[0]));   // user's group stays at index 0
            Assert.Equal(2, Groups(s, ev).Count);
        }
        var imp = Groups(s, "PostToolUse")[0]!["hooks"]![0]!;
        Assert.Equal("Checking UI changes", (string?)imp["statusMessage"]);
        Assert.Contains("exit /b", (string?)imp["commandWindows"]);
        Assert.Equal(St.Connected, inst.GetReport().Status);

        // Trust records: only Pengu's entries count, and only those without a record.
        File.WriteAllText(config, $"[hooks.state.\"{hooks}:post_tool_use:1:0\"]\ntrusted_hash = \"sha256:aa\"\n\n[hooks.state.\"{hooks}:stop:1:0\"]\ntrusted_hash = \"sha256:bb\"\n");
        Assert.Equal(CodexHooksFile.Events.Length - 2, inst.GetReport().UnreviewedCount);

        Assert.False(inst.MakePreview(Act.Install).HasChanges, "re-install over a mixed file: no changes");

        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.Equal(Canon(original), Canon(Json()));
        Assert.Equal(2, Backups().Length);
    }

    [Fact]
    public void UnknownKeysAndEventsSurvive()
    {
        const string extra = """{"version":3,"hooks":{"PreCompact":[{"hooks":[{"type":"command","command":"echo hi"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo pre","timeout":3,"async":true}]}]}}""";
        File.WriteAllText(hooks, extra);
        var inst = Inst();
        inst.Apply(inst.MakePreview(Act.Install));
        var s = Json();
        Assert.Equal(3, (int)s["version"]!);
        Assert.Single(Groups(s, "PreCompact"));
        Assert.Equal(2, Groups(s, "PreToolUse").Count);
        Assert.Equal(Canon(Groups(Obj(extra), "PreToolUse")[0]), Canon(Groups(s, "PreToolUse")[0]));
        Assert.Equal("version", s.First().Key);
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.Equal(Canon(Obj(extra)), Canon(Json()));
    }

    [Fact]
    public void RefusesWhenTheFileChangedSinceThePreview()
    {
        File.WriteAllText(hooks, Impeccable);
        var inst = Inst();
        var pv = inst.MakePreview(Act.Install);
        string edited = Impeccable.Replace("\"timeout\": 30", "\"timeout\": 31");
        File.WriteAllText(hooks, edited);
        var e = Assert.Throws<ClaudeSettingsFile.Failure>(() => inst.Apply(pv));
        Assert.Contains("changed since the preview", e.Message);
        Assert.Equal(edited, File.ReadAllText(hooks));
        Assert.Empty(Backups());

        File.Delete(hooks);
        var pv2 = inst.MakePreview(Act.Install);
        File.WriteAllText(hooks, "{}");
        Assert.ThrowsAny<Exception>(() => inst.Apply(pv2));
        Assert.Equal("{}", File.ReadAllText(hooks));
    }

    [Theory]
    [InlineData("{ not json")]
    [InlineData("[1,2]")]
    [InlineData("""{"hooks":[1]}""")]
    [InlineData("""{"hooks":{"Stop":"x"}}""")]
    public void DamagedOrOddFilesAreNeverTouched(string bad)
    {
        File.WriteAllText(hooks, bad);
        var inst = Inst();
        Assert.Throws<ClaudeSettingsFile.Failure>(() => inst.MakePreview(Act.Install));
        Assert.Throws<ClaudeSettingsFile.Failure>(() => inst.MakePreview(Act.Uninstall));
        Assert.Equal(bad, File.ReadAllText(hooks));
        Assert.Empty(Backups());
    }

    [Fact]
    public void MissingBundledHelperWritesNothing()
    {
        var inst = Inst(stablePath: Path.Combine(root, "nb", "pengu-hook.exe"), bundledPath: Path.Combine(root, "nonexistent.exe"));
        var pv = inst.MakePreview(Act.Install);
        var e = Assert.Throws<ClaudeHookInstaller.Failure>(() => inst.Apply(pv));
        Assert.Contains("nonexistent.exe", e.Message);
        Assert.False(File.Exists(hooks));
    }

    [Fact]
    public void NeedsUpdateWhenTheHelperMovedAndUpdateReplacesOnlyPenguEntries()
    {
        File.WriteAllText(hooks, Impeccable);
        Inst().Apply(Inst().MakePreview(Act.Install));
        string moved = Path.Combine(root, "elsewhere", "pengu-hook.exe");
        var inst2 = Inst(stablePath: moved);
        Assert.Equal(St.NeedsUpdate, inst2.GetReport().Status);
        inst2.Apply(inst2.MakePreview(Act.Install));
        var s = Json();
        Assert.Equal(St.Connected, inst2.GetReport().Status);
        Assert.Equal(2, Groups(s, "Stop").Count);
        Assert.Equal(2, Groups(s, "PostToolUse").Count);
        Assert.Equal(Canon(Groups(Obj(Impeccable), "Stop")[0]), Canon(Groups(s, "Stop")[0]));
        Assert.DoesNotContain(stable.Replace('\\', '/'), File.ReadAllText(hooks));

        // A changed timeout also needs an update.
        var t = (JsonObject)s.DeepClone();
        Groups(t, "Stop")[1]!["hooks"]![0]!["timeout"] = 99;
        Assert.Equal(St.NeedsUpdate, CodexHooksFile.StatusOf(t, moved));
    }

    [Fact]
    public void CodexHomeIsHonouredAndStandardPathsAreBuilt()
    {
        string home = Path.Combine(root, "home");
        string custom = Path.Combine(root, "custom-codex");
        Assert.Equal(custom, CodexInstaller.CodexHome(k => k == "CODEX_HOME" ? custom : null, home));
        Assert.Equal(Path.Combine(home, ".codex"), CodexInstaller.CodexHome(k => k == "CODEX_HOME" ? "" : null, home));
        Assert.Equal(Path.Combine(home, ".codex"), CodexInstaller.CodexHome(_ => null, home));
        var others = HelperCleanup.StandardOtherFiles(home, "codex", _ => null);
        Assert.DoesNotContain(others, p => p.EndsWith(Path.Combine(".codex", "hooks.json")));
        Assert.Contains(Path.Combine(home, ".claude", "settings.json"), others);
        Assert.Contains(Path.Combine(home, ".gemini", "config", "hooks.json"), others);
        var std = CodexInstaller.Standard(bundled);
        Assert.EndsWith("hooks.json", std.HooksPath);
        Assert.EndsWith("config.toml", std.ConfigPath);
        Assert.EndsWith(Path.Combine("Pengu", "bin", "pengu-hook.exe"), std.StableHelperPath);
    }

    [Fact]
    public void ConfigTomlHelpers()
    {
        Assert.True(CodexConfigToml.HooksDisabled("[features]\nhooks = false\n"));
        Assert.True(CodexConfigToml.HooksDisabled("[features]\r\ncodex_hooks = false # off\r\n"));
        Assert.False(CodexConfigToml.HooksDisabled("[features]\nhooks = true\n"));
        Assert.False(CodexConfigToml.HooksDisabled("[other]\nhooks = false\n"));
        Assert.False(CodexConfigToml.HooksDisabled(""));
        Assert.Equal(["/a/hooks.json:stop:0:0"], CodexConfigToml.TrustedKeys("[hooks.state.\"/a/hooks.json:stop:0:0\"]\ntrusted_hash = \"sha256:1\"\n[x]\ntrusted_hash=\"no\"\n"));
        Assert.Equal("permission_request", CodexHooksFile.SnakeCase("PermissionRequest"));
        Assert.Equal("stop", CodexHooksFile.SnakeCase("Stop"));
        Assert.True(CodexConfigToml.HasInlinePenguHook("[[hooks.Stop.hooks]]\ntype = \"command\"\ncommand = \"'/h/pengu-hook' --agent codex\"\n"));
        Assert.True(CodexConfigToml.HasInlinePenguHook("hooks = { Stop = [{ command = \"pengu-hook\" }] }"));
        Assert.False(CodexConfigToml.HasInlinePenguHook("# command = \"pengu-hook\"\n[hooks.state.\"/a/hooks.json:stop:0:0\"]\ntrusted_hash = \"x\"\n"));
        Assert.False(CodexConfigToml.HasInlinePenguHook("[hooks.state.\"/h/pengu-hook\"]\n"));
        Assert.False(CodexConfigToml.HasInlinePenguHook(""));
    }

    [Fact]
    public void DisabledFlagAndDuplicateSourcesAreReportedReadOnly()
    {
        string sys = Path.Combine(root, "etc-hooks.json");
        var inst = Inst(extra: [sys, hooks]);
        Assert.Empty(inst.GetReport().DuplicateSources);
        File.WriteAllText(config, "[features]\nhooks = false\n[[hooks.Stop.hooks]]\ncommand = \"'/h/pengu-hook' --agent codex\" # dup\n");
        File.WriteAllText(sys, """{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/h/pengu-hook --agent codex"}]}]}}""");
        var before = File.ReadAllBytes(config);
        var rep = inst.GetReport();
        Assert.True(rep.HooksDisabledInConfig);
        Assert.Equal(["config.toml (inline [hooks])", sys], rep.DuplicateSources);
        Assert.Equal(before, File.ReadAllBytes(config));
        Assert.False(File.Exists(hooks), "detection is read only");
        File.WriteAllText(sys, """{"hooks":{}}""");
        File.Delete(config);
        Assert.Empty(inst.GetReport().DuplicateSources);
    }

    [Fact]
    public void UninstallKeepsTheHelperWhileAnotherAgentFileUsesIt()
    {
        string other = Path.Combine(root, "claude-settings.json");
        var inst = Inst(others: [other]);
        File.WriteAllText(other, "{}");
        inst.Apply(inst.MakePreview(Act.Install));
        Assert.True(File.Exists(stable));
        File.WriteAllText(other, """{"hooks":{"Stop":[{"hooks":[{"command":"C:/h/pengu-hook.exe"}]}]}}""");
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.True(File.Exists(stable), "kept while the Claude file still references it");
        inst.Apply(inst.MakePreview(Act.Install));
        File.WriteAllText(other, "{}");
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.False(File.Exists(stable), "removed when unused");
        Assert.Equal(St.NotConnected, inst.GetReport().Status);
    }
}
