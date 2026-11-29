using System.Text;
using Pengu.Core;
using Pengu.Platform.Agents;

namespace Pengu.Platform.Agents.Antigravity;

/// <summary>
/// Installs / updates / removes Pengu's agy (Google Antigravity CLI) hooks in %USERPROFILE%\.gemini\config\hooks.json.
/// Port of Sources/Pengu/Agents/Antigravity/AntigravityInstaller.swift. Same flow as the Claude installer: MakePreview ->
/// the user reads it -> Apply writes (helper copy, dated backup, atomic write) and refuses if hooks.json changed.
/// [UNVERIFIED on Windows]: that the agy CLI exists on Windows, loads this file, and how it runs the command string
/// (see <see cref="CommandFor"/>).
/// </summary>
public sealed class AntigravityInstaller
{
    public sealed record Report(
        ClaudeHookInstaller.Status Status, bool CoucouPresent, bool HooksFileExists, bool Disabled, bool ApprovalsEnabled,
        IReadOnlyList<string> DuplicateSources);

    public sealed class Preview
    {
        public required ClaudeHookInstaller.Action Action { get; init; }
        public required string MergedText { get; init; }
        public required string BeforeText { get; init; }
        public required IReadOnlyList<ClaudeHookInstaller.DiffLine> Diff { get; init; }
        public required bool HasChanges { get; init; }
        public required bool WillCreateFile { get; init; }
        internal byte[] Data { get; init; } = [];
        internal byte[]? Original { get; init; }
    }

    public const string AgentArgument = "antigravity";

    public string HooksPath { get; }
    public string StableHelperPath { get; }
    public string BundledHelperPath { get; }
    /// <summary>Opt-in: PreToolUse waits for Allow / Deny on the Pengu card for the gated tools. Off = watch only.</summary>
    public bool Approvals { get; }
    /// <summary>Claude settings.json + Codex hooks.json: the helper copy is removed on uninstall only if none still use it.</summary>
    public IReadOnlyList<string> OtherAgentFiles { get; }
    /// <summary>Other user-level agy hooks files (read only, duplicate detection).</summary>
    public IReadOnlyList<string> ExtraHookFiles { get; }

    public AntigravityInstaller(string hooksPath, string stableHelperPath, string bundledHelperPath, bool approvals = false,
                                IReadOnlyList<string>? otherAgentFiles = null, IReadOnlyList<string>? extraHookFiles = null)
    {
        HooksPath = hooksPath;
        StableHelperPath = stableHelperPath;
        BundledHelperPath = bundledHelperPath;
        Approvals = approvals;
        OtherAgentFiles = otherAgentFiles ?? [];
        ExtraHookFiles = extraHookFiles ?? [];
    }

    public static string DefaultHooksPath(string? home = null) =>
        Path.Combine(home ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".gemini", "config", "hooks.json");

    /// <summary>The real locations. Only the UI creates this, and only acts on a click.</summary>
    public static AntigravityInstaller Standard(string bundledHelperPath, bool approvals = false)
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return new AntigravityInstaller(DefaultHooksPath(home), ClaudeHookInstaller.StableHelperDefault, bundledHelperPath, approvals,
                                        HelperCleanup.StandardOtherFiles(home, excluding: "antigravity"),
                                        [Path.Combine(home, ".gemini", "antigravity-cli", "hooks.json")]);
    }

    // ---- expected hooks ----

    /// <summary>
    /// THE one place that decides the command string: <c>"C:/.../pengu-hook.exe" --agent antigravity [--approve] &lt;Event&gt;</c>
    /// (the Mac writes the same shape with a quoted path; the event name is also on the command line so the helper still
    /// works when a payload lacks hookEventName). [UNVERIFIED on Windows]: how agy runs this string (cmd, PowerShell, direct
    /// exec) is unknown; a PowerShell host would need a leading "&amp; ". Change it here after a real agy run.
    /// </summary>
    public string CommandFor(string ev)
    {
        string gate = Approvals && ev == "PreToolUse" ? " --approve" : "";
        return $"\"{StableHelperPath.Replace('\\', '/').Replace("\"", "\\\"")}\" --agent {AgentArgument}{gate} {ev}";
    }

    public List<AntigravityHooksFile.Row> ExpectedRows()
    {
        AntigravityHooksFile.Row R(string ev, string? matcher = null, int timeout = HookTimeouts.EventAgent) =>
            new(AntigravityHooksFile.HookName, ev, matcher, CommandFor(ev), timeout);
        return
        [
            R("SessionStart"), R("PreInvocation"),
            R("PreToolUse", "*", Approvals ? HookTimeouts.AgyApprovalAgent : HookTimeouts.EventAgent),
            R("PostToolUse", "*"), R("Stop"),
        ];
    }

    public ClaudeHookInstaller.Status StatusOf(System.Text.Json.Nodes.JsonObject root)
    {
        var found = AntigravityHooksFile.PenguRows(root);
        if (found.Count == 0) return ClaudeHookInstaller.Status.NotConnected;
        static string Key(AntigravityHooksFile.Row r) => $"{r.Hook}|{r.Event}|{r.Matcher ?? ""}|{r.Command}|{r.Timeout}";
        var a = found.Select(Key).Order(StringComparer.Ordinal).ToList();
        var b = ExpectedRows().Select(Key).Order(StringComparer.Ordinal).ToList();
        return a.SequenceEqual(b) ? ClaudeHookInstaller.Status.Connected : ClaudeHookInstaller.Status.NeedsUpdate;
    }

    // ---- public API ----

    /// <summary>Read-only status. A hooks.json that cannot be read or parsed throws.</summary>
    public Report GetReport()
    {
        var (o, bytes) = ClaudeSettingsFile.Read(HooksPath);
        var found = AntigravityHooksFile.PenguRows(o);
        string me; try { me = Path.GetFullPath(HooksPath); } catch { me = HooksPath; }
        var dups = ExtraHookFiles
            .Where(f => { string n; try { n = Path.GetFullPath(f); } catch { n = f; } return !string.Equals(n, me, StringComparison.OrdinalIgnoreCase); })
            .Where(f => HelperCleanup.ReadFile(f)?.Contains(ClaudeHookInstaller.Marker) == true)
            .ToList();
        return new Report(StatusOf(o), AntigravityHooksFile.CoucouPresent(o), bytes != null, AntigravityHooksFile.PenguDisabled(o),
                          found.Any(r => r.Event == "PreToolUse" && r.Command.Contains(" --approve ")), dups);
    }

    /// <summary>Computes what would be written. Writes nothing.</summary>
    public Preview MakePreview(ClaudeHookInstaller.Action action)
    {
        string name = Path.GetFileName(HooksPath);
        var (o, bytes) = ClaudeSettingsFile.Read(HooksPath);
        var next = action == ClaudeHookInstaller.Action.Install
            ? AntigravityHooksFile.Merged(o, ExpectedRows(), name)
            : AntigravityHooksFile.Removed(o, name);
        var data = ClaudeSettingsFile.Serialize(next);
        string before = bytes == null ? "" : Encoding.UTF8.GetString(ClaudeSettingsFile.Serialize(o));
        string after = Encoding.UTF8.GetString(data);
        bool unchanged = (bytes != null || action == ClaudeHookInstaller.Action.Uninstall) && before == after;
        return new Preview
        {
            Action = action, MergedText = after, BeforeText = before, Diff = ClaudeHookInstaller.MakeDiff(before, after),
            HasChanges = !unchanged && !(bytes == null && action == ClaudeHookInstaller.Action.Uninstall),
            WillCreateFile = bytes == null && action == ClaudeHookInstaller.Action.Install, Data = data, Original = bytes,
        };
    }

    /// <summary>Writes a previewed change. Helper copy, backup first; refuses if hooks.json changed since the preview.</summary>
    public ClaudeHookInstaller.ApplyResult Apply(Preview p)
    {
        if (!p.HasChanges)
        {
            if (p.Action == ClaudeHookInstaller.Action.Uninstall) CleanupHelper();
            return new ClaudeHookInstaller.ApplyResult(null, false);
        }
        if (p.Action == ClaudeHookInstaller.Action.Install)
            new ClaudeHookInstaller(HooksPath, StableHelperPath, BundledHelperPath, OtherAgentFiles).InstallHelperCopy(force: true);
        var backup = ClaudeSettingsFile.Write(p.Data, HooksPath, p.Original);
        if (p.Action == ClaudeHookInstaller.Action.Uninstall) CleanupHelper();
        return new ClaudeHookInstaller.ApplyResult(backup, p.Original == null);
    }

    public HelperCleanup.Outcome CleanupHelper() => HelperCleanup.Run(StableHelperPath, [HooksPath, .. OtherAgentFiles]);
}
