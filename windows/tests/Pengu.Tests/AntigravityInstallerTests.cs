using System.Text.Json.Nodes;
using Pengu.Platform.Agents;
using Pengu.Platform.Agents.Antigravity;
using Xunit;
using Act = Pengu.Platform.Agents.ClaudeHookInstaller.Action;
using St = Pengu.Platform.Agents.ClaudeHookInstaller.Status;

namespace Pengu.Tests;

/// <summary>Port of the installer sections of Tests/AntigravityTests.swift. Temp folders only; never touches %USERPROFILE%\.gemini.</summary>
public sealed class AntigravityInstallerTests : IDisposable
{
    readonly string root = Path.Combine(Path.GetTempPath(), "pengu-agy-" + Guid.NewGuid().ToString("N"));
    readonly string cfg, hooks, bundled, stable;

    public AntigravityInstallerTests()
    {
        cfg = Path.Combine(root, "gemini", "config");   // does not exist yet
        hooks = Path.Combine(cfg, "hooks.json");
        bundled = Path.Combine(root, "app", "pengu-hook.exe");
        stable = Path.Combine(root, "Local", "Pengu", "bin", "pengu-hook.exe");
        Directory.CreateDirectory(Path.GetDirectoryName(bundled)!);
        File.WriteAllBytes(bundled, [1, 2, 3]);
    }

    public void Dispose() { try { Directory.Delete(root, true); } catch { } }

    AntigravityInstaller Inst(string? stablePath = null, bool approvals = false, string? bundledPath = null,
                              string[]? others = null, string[]? extra = null) =>
        new(hooks, stablePath ?? stable, bundledPath ?? bundled, approvals, others, extra);

    static JsonObject Obj(string s) => (JsonObject)JsonNode.Parse(s)!;
    JsonObject Json() => Obj(File.ReadAllText(hooks));
    static JsonObject Spec(JsonObject r, string name = "pengu") => r[name] as JsonObject ?? [];
    static string Canon(JsonNode? n) => n?.ToJsonString() ?? "null";
    string[] Backups() => Directory.Exists(cfg) ? Directory.GetFiles(cfg, "hooks.json.bak-*") : [];
    static string Q(string path) => "\"" + path.Replace('\\', '/') + "\"";

    const string Original = """
    {"coucou":{"PostInvocation":[{"command":"/bin/sh \"/Users/a/NotchBuddy/nb-hook\" --agent antigravity PostInvocation","timeout":10,"type":"command"}],
    "PreToolUse":[{"hooks":[{"command":"/bin/sh \"/Users/a/NotchBuddy/nb-hook\" --agent antigravity PreToolUse","timeout":10,"type":"command"}],"matcher":"*"}],
    "Stop":[{"command":"/bin/sh \"/Users/a/NotchBuddy/nb-hook\" --agent antigravity Stop","timeout":10,"type":"command"}]},
    "lint":{"enabled":false,"PostToolUse":[{"matcher":"run_command","hooks":[{"command":"./lint.sh"}]}],"note":"keep"},
    "futureKey":{"x":[1,2]}}
    """;

    [Fact]
    public void FreshInstallCreatesFolderAndFileWithEveryEvent()
    {
        var inst = Inst();
        var rep = inst.GetReport();
        Assert.True(rep.Status == St.NotConnected && !rep.HooksFileExists && !rep.CoucouPresent && !rep.Disabled);
        var pv = inst.MakePreview(Act.Install);
        Assert.True(pv.WillCreateFile && pv.HasChanges);
        Assert.False(File.Exists(hooks) || File.Exists(stable), "preview wrote nothing");
        var res = inst.Apply(pv);
        Assert.True(res.Backup == null && res.CreatedFile);
        var p = Spec(Json());
        Assert.Equal(new[] { "PostToolUse", "PreInvocation", "PreToolUse", "SessionStart", "Stop" }, p.Select(kv => kv.Key).Order());
        var ss = (JsonArray)p["SessionStart"]!;
        Assert.Single(ss);
        Assert.Equal($"{Q(stable)} --agent antigravity SessionStart", (string?)ss[0]!["command"]);
        Assert.Equal(10, (int)ss[0]!["timeout"]!);
        Assert.Equal("command", (string?)ss[0]!["type"]);
        var pre = (JsonArray)p["PreToolUse"]!;
        var preH = pre[0]!["hooks"]![0]!;
        Assert.Single(pre);
        Assert.Equal("*", (string?)pre[0]!["matcher"]);
        Assert.Equal($"{Q(stable)} --agent antigravity PreToolUse", (string?)preH["command"]);
        Assert.Equal(10, (int)preH["timeout"]!);
        Assert.True(File.Exists(stable), "helper copied");
        rep = inst.GetReport();
        Assert.Equal(St.Connected, rep.Status);
        Assert.False(rep.ApprovalsEnabled, "approvals off by default");
        Assert.False(File.ReadAllBytes(hooks).AsSpan().StartsWith(new byte[] { 0xEF, 0xBB, 0xBF }), "no BOM");
        Assert.DoesNotContain("\\\\", File.ReadAllText(hooks));   // forward slashes, no escaped backslashes in the path
    }

    [Fact]
    public void MergesBesideCoucouAndTheUsersOwnHooksThenIsIdempotent()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, Original);
        var inst = Inst();
        var rep = inst.GetReport();
        Assert.True(rep.CoucouPresent && rep.Status == St.NotConnected && rep.HooksFileExists);
        var pv = inst.MakePreview(Act.Install);
        Assert.False(pv.WillCreateFile);
        Assert.Contains(pv.Diff, d => d.Kind == ClaudeHookInstaller.DiffKind.Added && d.Text.Contains("pengu-hook"));
        var res = inst.Apply(pv);
        Assert.Single(Backups());
        Assert.Equal(Original, File.ReadAllText(res.Backup!));
        var r = Json(); var want = Obj(Original);
        foreach (var k in new[] { "coucou", "lint", "futureKey" }) Assert.Equal(Canon(want[k]), Canon(r[k]));
        Assert.NotNull(Spec(r)["PreToolUse"]);
        rep = inst.GetReport();
        Assert.True(rep.Status == St.Connected && rep.CoucouPresent);

        var before = File.ReadAllBytes(hooks);
        var again = inst.MakePreview(Act.Install);
        Assert.False(again.HasChanges);
        inst.Apply(again);
        Assert.Equal(before, File.ReadAllBytes(hooks));
        Assert.Single(Backups());
        Assert.Single((JsonArray)Spec(Json())["Stop"]!);
    }

    [Fact]
    public void PathChangeAndApprovalsToggleNeedAnUpdateThenUninstallRestoresTheFile()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, Original);
        var want = Obj(Original);
        var inst = Inst();
        inst.Apply(inst.MakePreview(Act.Install));

        string stable2 = Path.Combine(root, "Other", "pengu-hook.exe");
        inst = Inst(stable2);
        Assert.Equal(St.NeedsUpdate, inst.GetReport().Status);
        inst.Apply(inst.MakePreview(Act.Install));
        Assert.Equal(St.Connected, inst.GetReport().Status);
        string txt = File.ReadAllText(hooks);
        Assert.DoesNotContain(stable.Replace('\\', '/'), txt);
        Assert.Contains(stable2.Replace('\\', '/'), txt);

        inst = Inst(stable2, approvals: true);
        var rep = inst.GetReport();
        Assert.True(rep.Status == St.NeedsUpdate && !rep.ApprovalsEnabled, "approvals toggle -> needsUpdate");
        inst.Apply(inst.MakePreview(Act.Install));
        var gated = Spec(Json())["PreToolUse"]![0]!["hooks"]![0]!;
        Assert.Equal($"{Q(stable2)} --agent antigravity --approve PreToolUse", (string?)gated["command"]);
        Assert.Equal(125, (int)gated["timeout"]!);
        rep = inst.GetReport();
        Assert.True(rep.Status == St.Connected && rep.ApprovalsEnabled);
        Assert.DoesNotContain("--approve", (string?)Spec(Json())["PostToolUse"]![0]!["hooks"]![0]!["command"]);
        Assert.Equal(Canon(want["coucou"]), Canon(Json()["coucou"]));

        // Approvals back off: another update, timeout back to 10.
        inst = Inst(stable2, approvals: false);
        Assert.Equal(St.NeedsUpdate, inst.GetReport().Status);
        inst.Apply(inst.MakePreview(Act.Install));
        var watch = Spec(Json())["PreToolUse"]![0]!["hooks"]![0]!;
        Assert.DoesNotContain("--approve", (string?)watch["command"]);
        Assert.Equal(10, (int)watch["timeout"]!);

        // Uninstall removes only Pengu: the file equals the original content again.
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.DoesNotContain("pengu-hook", File.ReadAllText(hooks));
        Assert.Null(Json()["pengu"]);
        Assert.Equal(Canon(want), Canon(Json()));
        Assert.Equal(St.NotConnected, inst.GetReport().Status);
        Assert.False(inst.MakePreview(Act.Uninstall).HasChanges, "second uninstall is a no-op");
    }

    [Fact]
    public void UninstallRemovesOnlyPenguHandlersFromMixedSpecs()
    {
        Directory.CreateDirectory(cfg);
        var inst = Inst();
        File.WriteAllText(hooks, """
        {"mine":{"Stop":[{"command":"/a"},{"command":"\"/p/pengu-hook\" --agent antigravity Stop"}],
        "PreToolUse":[{"matcher":"*","hooks":[{"command":"/b"},{"command":"\"/p/pengu-hook\" x"}]}]}}
        """);
        inst.Apply(inst.MakePreview(Act.Uninstall));
        var r = Json();
        Assert.Single((JsonArray)Spec(r, "mine")["Stop"]!);
        Assert.Single((JsonArray)Spec(r, "mine")["PreToolUse"]![0]!["hooks"]!);

        // A spec holding only "enabled" and Pengu's handler goes away entirely.
        File.WriteAllText(hooks, """{"pengu":{"enabled":true,"Stop":[{"command":"/p/pengu-hook"}]}}""");
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.Equal(0, Json().Count);

        // A user's own "pengu" spec with extra content is kept; only our handlers go.
        File.WriteAllText(hooks, """{"pengu":{"Stop":[{"command":"/mine.sh"}]}}""");
        inst.Apply(inst.MakePreview(Act.Install));
        Assert.Equal(2, ((JsonArray)Spec(Json())["Stop"]!).Count);
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.Equal("/mine.sh", (string?)Spec(Json())["Stop"]![0]!["command"]);
        Assert.Equal(1, Spec(Json()).Count);
    }

    [Fact]
    public void DisabledEntryIsReported()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, """{"pengu":{"enabled":false,"Stop":[{"command":"/p/pengu-hook"}]}}""");
        Assert.True(Inst().GetReport().Disabled);
    }

    [Fact]
    public void RefusesWhenTheFileChangedSinceThePreview()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, """{"a":{}}""");
        var inst = Inst();
        var pv = inst.MakePreview(Act.Install);
        const string sneaky = """{"a":{"Stop":[]}}""";
        File.WriteAllText(hooks, sneaky);
        var e = Assert.Throws<ClaudeSettingsFile.Failure>(() => inst.Apply(pv));
        Assert.Contains("changed since the preview", e.Message);
        Assert.Equal(sneaky, File.ReadAllText(hooks));
        Assert.Empty(Backups());

        File.Delete(hooks);
        var pv2 = inst.MakePreview(Act.Install);
        File.WriteAllText(hooks, sneaky);
        Assert.ThrowsAny<Exception>(() => inst.Apply(pv2));
        Assert.Equal(sneaky, File.ReadAllText(hooks));
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("[1,2]")]
    [InlineData("""{"pengu":{"Stop":"x"}}""")]
    [InlineData("""{"other":{"PreToolUse":{"a":1}}}""")]
    [InlineData("""{"pengu":5}""")]
    public void DamagedOrWrongShapedFilesAreNeverReplaced(string bad)
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, bad);
        Assert.Throws<ClaudeSettingsFile.Failure>(() => Inst().MakePreview(Act.Install));
        Assert.Equal(bad, File.ReadAllText(hooks));
        Assert.Empty(Backups());
    }

    [Fact]
    public void BlankFileIsAnEmptyObject()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, "  \n");
        Assert.True(Inst().MakePreview(Act.Install).HasChanges);
    }

    [Fact]
    public void MissingBundledHelperLeavesTheFileUntouched()
    {
        Directory.CreateDirectory(cfg);
        File.WriteAllText(hooks, """{"a":1}""");
        var before = File.ReadAllBytes(hooks);
        var missing = Inst(bundledPath: Path.Combine(root, "nope.exe"));
        Assert.Throws<ClaudeHookInstaller.Failure>(() => missing.Apply(missing.MakePreview(Act.Install)));
        Assert.Equal(before, File.ReadAllBytes(hooks));
    }

    [Fact]
    public void LegacyDuplicateIsReportedReadOnlyAndHelperCleanupHonoursOtherAgents()
    {
        string legacy = Path.Combine(root, "g", "antigravity-cli", "hooks.json");
        string other = Path.Combine(root, "codex-hooks.json");
        var inst = Inst(others: [other], extra: [legacy]);
        Assert.Empty(inst.GetReport().DuplicateSources);
        Directory.CreateDirectory(Path.GetDirectoryName(legacy)!);
        const string legacyText = """{"pengu":{"Stop":[{"type":"command","command":"'/h/pengu-hook' --agent antigravity Stop"}]}}""";
        File.WriteAllText(legacy, legacyText);
        Assert.Equal([legacy], inst.GetReport().DuplicateSources);
        Assert.Equal(legacyText, File.ReadAllText(legacy));
        File.WriteAllText(legacy, """{"other":{}}""");
        Assert.Empty(inst.GetReport().DuplicateSources);

        File.WriteAllText(other, "{}");
        inst.Apply(inst.MakePreview(Act.Install));
        Assert.True(File.Exists(stable));
        File.WriteAllText(other, "pengu-hook");
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.True(File.Exists(stable), "kept while the Codex file references it");
        inst.Apply(inst.MakePreview(Act.Install));
        File.WriteAllText(other, "{}");
        inst.Apply(inst.MakePreview(Act.Uninstall));
        Assert.False(File.Exists(stable), "removed when unused");
    }

    [Fact]
    public void StandardPaths()
    {
        string home = Path.Combine(root, "home");
        Assert.Equal(Path.Combine(home, ".gemini", "config", "hooks.json"), AntigravityInstaller.DefaultHooksPath(home));
        var std = AntigravityInstaller.Standard(bundled, approvals: true);
        Assert.True(std.Approvals);
        Assert.EndsWith(Path.Combine(".gemini", "config", "hooks.json"), std.HooksPath);
        Assert.EndsWith(Path.Combine("Pengu", "bin", "pengu-hook.exe"), std.StableHelperPath);
        Assert.DoesNotContain(std.OtherAgentFiles, p => p.EndsWith(Path.Combine("config", "hooks.json")));
        Assert.Contains(std.ExtraHookFiles, p => p.EndsWith(Path.Combine("antigravity-cli", "hooks.json")));
    }
}
