using System.Text;
using Pengu.Platform.Agents;

namespace Pengu.Platform.Agents.Codex;

/// <summary>
/// Installs / updates / removes Pengu's Codex CLI hooks in %USERPROFILE%\.codex\hooks.json (CODEX_HOME honoured). Port of
/// Sources/Pengu/Agents/Codex/CodexInstaller.swift. Flow: MakePreview -> the user reads it -> Apply writes (helper copy,
/// dated backup, atomic write) and refuses if hooks.json changed since the preview. config.toml is only READ.
/// Codex asks the user to review new hooks (/hooks in the CLI); Pengu cannot record that trust, so
/// <see cref="Report.UnreviewedCount"/> says how many Pengu entries have no trust record yet.
/// [UNVERIFIED on Windows]: the command form (see CodexHooksFile.CommandFor) and the trust-key path spelling.
/// </summary>
public sealed class CodexInstaller
{
    public sealed record Report(
        ClaudeHookInstaller.Status Status, bool SettingsExists, bool HooksDisabledInConfig, int UnreviewedCount,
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

    public string HooksPath { get; }
    /// <summary>config.toml next to hooks.json, read only. May not exist.</summary>
    public string ConfigPath { get; }
    public string StableHelperPath { get; }
    public string BundledHelperPath { get; }
    /// <summary>Claude settings.json + Antigravity hooks.json: the helper copy is removed on uninstall only if none still use it.</summary>
    public IReadOnlyList<string> OtherAgentFiles { get; }
    /// <summary>Other hooks files Codex also loads (read only, duplicate detection).</summary>
    public IReadOnlyList<string> ExtraHookFiles { get; }

    public CodexInstaller(string hooksPath, string configPath, string stableHelperPath, string bundledHelperPath,
                          IReadOnlyList<string>? otherAgentFiles = null, IReadOnlyList<string>? extraHookFiles = null)
    {
        HooksPath = hooksPath;
        ConfigPath = configPath;
        StableHelperPath = stableHelperPath;
        BundledHelperPath = bundledHelperPath;
        OtherAgentFiles = otherAgentFiles ?? [];
        ExtraHookFiles = extraHookFiles ?? [];
    }

    /// <summary>Codex's home: CODEX_HOME when set and non-empty, else %USERPROFILE%\.codex.</summary>
    public static string CodexHome(Func<string, string?>? env = null, string? home = null)
    {
        env ??= Environment.GetEnvironmentVariable;
        home ??= Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var v = env("CODEX_HOME");
        return !string.IsNullOrWhiteSpace(v) ? Environment.ExpandEnvironmentVariables(v.Trim()) : Path.Combine(home, ".codex");
    }

    /// <summary>The real locations. Only the UI creates this, and only acts on a click. The Mac also scans
    /// /etc/codex/hooks.json for duplicates; no Windows system-level location is known, so none is scanned.</summary>
    public static CodexInstaller Standard(string bundledHelperPath)
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        string codexHome = CodexHome(null, home);
        return new CodexInstaller(Path.Combine(codexHome, "hooks.json"), Path.Combine(codexHome, "config.toml"),
                                  ClaudeHookInstaller.StableHelperDefault, bundledHelperPath,
                                  HelperCleanup.StandardOtherFiles(home, excluding: "codex"));
    }

    string Name => Path.GetFileName(HooksPath);

    ClaudeHookInstaller HelperInstaller => new(HooksPath, StableHelperPath, BundledHelperPath, OtherAgentFiles);

    static string ReadText(string path)
    {
        try { return File.Exists(path) ? File.ReadAllText(path) : ""; } catch { return ""; }
    }

    static string Norm(string p) { try { return Path.GetFullPath(p); } catch { return p; } }

    public Report GetReport()
    {
        var (o, bytes) = ClaudeSettingsFile.Read(HooksPath);
        string config = ReadText(ConfigPath);
        var entries = CodexHooksFile.PenguEntries(o);
        var trusted = CodexConfigToml.TrustedKeys(config);
        // Codex's spelling of the file in a trust key on Windows is UNVERIFIED: accept backslash and slash forms.
        string full = Norm(HooksPath);
        int unreviewed = entries.Count(e =>
            !trusted.Contains($"{HooksPath}:{e.StateSuffix}") && !trusted.Contains($"{full}:{e.StateSuffix}")
            && !trusted.Contains($"{full.Replace('\\', '/')}:{e.StateSuffix}"));
        return new Report(CodexHooksFile.StatusOf(o, StableHelperPath), bytes != null, CodexConfigToml.HooksDisabled(config),
                          unreviewed, DuplicateSourcesOf(config));
    }

    List<string> DuplicateSourcesOf(string config)
    {
        var outList = new List<string>();
        if (CodexConfigToml.HasInlinePenguHook(config)) outList.Add($"{Path.GetFileName(ConfigPath)} (inline [hooks])");
        foreach (var f in ExtraHookFiles)
        {
            if (string.Equals(Norm(f), Norm(HooksPath), StringComparison.OrdinalIgnoreCase)) continue;
            if (HelperCleanup.ReadFile(f)?.Contains(ClaudeHookInstaller.Marker) == true) outList.Add(f);
        }
        return outList;
    }

    /// <summary>Computes what would be written. Writes nothing.</summary>
    public Preview MakePreview(ClaudeHookInstaller.Action action)
    {
        var (o, bytes) = ClaudeSettingsFile.Read(HooksPath);
        var next = action == ClaudeHookInstaller.Action.Install
            ? CodexHooksFile.Merged(o, StableHelperPath, Name)
            : CodexHooksFile.Removed(o, Name);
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

    /// <summary>Writes a previewed change: helper copy, dated backup, then the file; refuses if hooks.json changed.</summary>
    public ClaudeHookInstaller.ApplyResult Apply(Preview p)
    {
        if (!p.HasChanges)
        {
            if (p.Action == ClaudeHookInstaller.Action.Uninstall) CleanupHelper();
            return new ClaudeHookInstaller.ApplyResult(null, false);
        }
        if (p.Action == ClaudeHookInstaller.Action.Install) HelperInstaller.InstallHelperCopy(force: true);
        var backup = ClaudeSettingsFile.Write(p.Data, HooksPath, p.Original);
        if (p.Action == ClaudeHookInstaller.Action.Uninstall) CleanupHelper();
        return new ClaudeHookInstaller.ApplyResult(backup, p.Original == null);
    }

    /// <summary>After an uninstall: removes the shared helper copy when no agent file still references it.</summary>
    public HelperCleanup.Outcome CleanupHelper() => HelperCleanup.Run(StableHelperPath, [HooksPath, .. OtherAgentFiles]);
}
