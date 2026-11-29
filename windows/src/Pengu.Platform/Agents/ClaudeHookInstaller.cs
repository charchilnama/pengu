// Portions adapted from Coucou (MIT, (c) Louis Raille)
using System.Text;
using System.Text.Json.Nodes;
using Pengu.Core;

namespace Pengu.Platform.Agents;

/// <summary>
/// Installs / updates / removes Pengu's Claude Code hooks in %USERPROFILE%\.claude\settings.json (CLAUDE_CONFIG_DIR
/// honoured). Port of Sources/Pengu/Agents/HookInstaller.swift. Flow (the UI enforces it): Preview -> the user reads
/// it -> Apply writes, with a dated backup, and refuses if settings.json changed since the preview.
/// Windows: hooks use Claude Code's exec form ({"command": "C:/.../pengu-hook.exe", "args": [...]}: spawned directly,
/// no shell, documented at code.claude.com/docs/en/hooks), so Git Bash / PowerShell quoting never matters.
/// Only entries whose command contains "pengu-hook" are ever added or removed.
/// </summary>
public sealed class ClaudeHookInstaller
{
    public enum Action { Install, Uninstall }
    public enum Status { NotConnected, Connected, NeedsUpdate }

    public sealed record Report(Status Status, bool CoucouPresent, bool SettingsExists);

    public enum DiffKind { Same, Added, Removed, Gap }
    public sealed record DiffLine(int Id, DiffKind Kind, string Text);

    public sealed class Preview
    {
        public required Action Action { get; init; }
        public required string MergedText { get; init; }
        public required string BeforeText { get; init; }
        public required IReadOnlyList<DiffLine> Diff { get; init; }
        public required bool HasChanges { get; init; }
        public required bool WillCreateFile { get; init; }
        internal byte[] Data { get; init; } = [];
        internal byte[]? Original { get; init; }
    }

    public sealed record ApplyResult(string? Backup, bool CreatedFile);

    public sealed class Failure(string message) : Exception(message);

    public const string Marker = "pengu-hook";

    public string SettingsPath { get; }
    /// <summary>%LOCALAPPDATA%\Pengu\bin\pengu-hook.exe: the path written into settings.json (stable across updates).</summary>
    public string StableHelperPath { get; }
    /// <summary>The helper shipped with Pengu: the source of the stable copy.</summary>
    public string BundledHelperPath { get; }
    /// <summary>The other agents' hook files that may still reference the shared helper.</summary>
    public IReadOnlyList<string> OtherAgentFiles { get; }

    public ClaudeHookInstaller(string settingsPath, string stableHelperPath, string bundledHelperPath, IReadOnlyList<string>? otherAgentFiles = null)
    {
        SettingsPath = settingsPath;
        StableHelperPath = stableHelperPath;
        BundledHelperPath = bundledHelperPath;
        OtherAgentFiles = otherAgentFiles ?? [];
    }

    /// <summary>Claude Code's config folder: CLAUDE_CONFIG_DIR when set and non-empty, else %USERPROFILE%\.claude.</summary>
    public static string ClaudeConfigDir(Func<string, string?>? env = null, string? home = null)
    {
        env ??= Environment.GetEnvironmentVariable;
        home ??= Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var v = env("CLAUDE_CONFIG_DIR");
        if (!string.IsNullOrWhiteSpace(v)) return Environment.ExpandEnvironmentVariables(v.Trim());
        return Path.Combine(home, ".claude");
    }

    public static string StableHelperDefault =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Pengu", "bin", "pengu-hook.exe");

    /// <summary>The real locations. Only the UI creates this, and only acts on a click.</summary>
    public static ClaudeHookInstaller Standard(string bundledHelperPath)
    {
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return new ClaudeHookInstaller(Path.Combine(ClaudeConfigDir(), "settings.json"), StableHelperDefault, bundledHelperPath,
                                       HelperCleanup.StandardOtherFiles(home, excluding: "claude"));
    }

    // ---- expected hooks ----

    /// <summary>(event, matcher, command, args, timeout) rows Pengu installs.</summary>
    public sealed record Row(string Event, string? Matcher, string Command, string Args, int Timeout);

    public static readonly (string Event, int Timeout)[] Events =
    [
        ("SessionStart", 10), ("SessionEnd", 10), ("UserPromptSubmit", 10),
        ("PreToolUse", 10), ("PostToolUse", 10), ("PostToolUseFailure", 10),
        ("PermissionRequest", (int)HookTimeouts.AgentPermission),
        ("Notification", 10), ("Stop", 10), ("StopFailure", 10),
        ("SubagentStart", 10), ("SubagentStop", 10),
    ];

    /// <summary>Forward slashes: valid for CreateProcess and readable in JSON (no escaped backslashes).</summary>
    public string Command => StableHelperPath.Replace('\\', '/');

    public List<Row> ExpectedRows()
    {
        var rows = Events.Select(e => new Row(e.Event, null, Command, "", e.Timeout)).ToList();
        rows.Add(new Row("PreToolUse", "AskUserQuestion", Command, "--ask", (int)HookTimeouts.AgentQuestion));
        return rows;
    }

    static JsonObject Entry(string command, string[] args, int timeout) => new()
    {
        ["type"] = "command",
        ["command"] = command,
        ["args"] = new JsonArray(args.Select(a => (JsonNode?)JsonValue.Create(a)).ToArray()),
        ["timeout"] = timeout,
    };

    // ---- pure transforms ----

    static bool IsPengu(JsonNode? hook) => hook is JsonObject o && o["command"] is JsonValue v && v.TryGetValue<string>(out var c) && c.Contains(Marker);

    public static bool IsCoucou(JsonNode? hook) =>
        hook is JsonObject o && o["command"] is JsonValue v && v.TryGetValue<string>(out var c) && (c.Contains("NotchBuddy") || c.Contains("coucou"));

    /// <summary>Removes only hook entries whose command contains "pengu-hook"; a group left empty goes too.</summary>
    public static (JsonObject Hooks, int Removed) StripPengu(JsonObject hooks, string name)
    {
        var outHooks = (JsonObject)hooks.DeepClone();
        int removed = 0;
        foreach (var ev in hooks.Select(kv => kv.Key).ToList())
        {
            var groups = ClaudeSettingsFile.HookGroups(outHooks, ev, name);
            var kept = new JsonArray();
            foreach (var g in groups.ToList())
            {
                var group = (JsonObject)g!.DeepClone();
                if (group["hooks"] is not JsonArray list) { kept.Add(group); continue; }
                var rest = list.Where(h => !IsPengu(h)).Select(h => h!.DeepClone()).ToList();
                removed += list.Count - rest.Count;
                if (rest.Count == list.Count) { kept.Add(group); continue; }
                if (rest.Count == 0) continue;
                group["hooks"] = new JsonArray(rest.ToArray());
                kept.Add(group);
            }
            if (kept.Count == 0) outHooks.Remove(ev); else outHooks[ev] = kept;
        }
        return (outHooks, removed);
    }

    public JsonObject Merged(JsonObject settings)
    {
        var s = (JsonObject)settings.DeepClone();
        string name = Path.GetFileName(SettingsPath);
        var hooks = StripPengu(ClaudeSettingsFile.Hooks(s, name), name).Hooks;
        foreach (var (ev, timeout) in Events)
        {
            var groups = ClaudeSettingsFile.HookGroups(hooks, ev, name);
            groups.Add(new JsonObject { ["hooks"] = new JsonArray(Entry(Command, [], timeout)) });
            hooks[ev] = groups.DeepClone();
        }
        var pre = ClaudeSettingsFile.HookGroups(hooks, "PreToolUse", name);
        pre.Add(new JsonObject { ["matcher"] = "AskUserQuestion", ["hooks"] = new JsonArray(Entry(Command, ["--ask"], (int)HookTimeouts.AgentQuestion)) });
        hooks["PreToolUse"] = pre.DeepClone();
        s["hooks"] = hooks;
        return s;
    }

    public JsonObject Removed(JsonObject settings)
    {
        var s = (JsonObject)settings.DeepClone();
        if (!s.ContainsKey("hooks")) return s;
        string name = Path.GetFileName(SettingsPath);
        var (hooks, removed) = StripPengu(ClaudeSettingsFile.Hooks(s, name), name);
        if (removed == 0) return s;
        if (hooks.Count == 0) s.Remove("hooks"); else s["hooks"] = hooks;
        return s;
    }

    public static List<Row> PenguRows(JsonObject settings)
    {
        var rows = new List<Row>();
        if (settings["hooks"] is not JsonObject hooks) return rows;
        foreach (var (ev, value) in hooks)
            foreach (var g in (value as JsonArray ?? []).OfType<JsonObject>())
                foreach (var h in (g["hooks"] as JsonArray ?? []).Where(IsPengu).Cast<JsonObject>())
                {
                    string args = string.Join(" ", (h["args"] as JsonArray ?? []).Select(a => a?.ToString() ?? ""));
                    int t = h["timeout"] is JsonValue tv && tv.TryGetValue<int>(out var ti) ? ti : -1;
                    rows.Add(new Row(ev, g["matcher"]?.ToString(), h["command"]?.ToString() ?? "", args, t));
                }
        return rows;
    }

    public static bool CoucouPresent(JsonObject settings) =>
        settings["hooks"] is JsonObject hooks && hooks.Any(kv => (kv.Value as JsonArray ?? []).OfType<JsonObject>()
            .Any(g => (g["hooks"] as JsonArray ?? []).Any(IsCoucou)));

    public Status StatusOf(JsonObject settings)
    {
        var found = PenguRows(settings);
        if (found.Count == 0) return Status.NotConnected;
        static string Key(Row r) => $"{r.Event}|{r.Matcher}|{r.Command}|{r.Args}|{r.Timeout}";
        var a = found.Select(Key).Order().ToList();
        var b = ExpectedRows().Select(Key).Order().ToList();
        return a.SequenceEqual(b) ? Status.Connected : Status.NeedsUpdate;
    }

    // ---- public API ----

    public Report GetReport()
    {
        var (o, bytes) = ClaudeSettingsFile.Read(SettingsPath);
        return new Report(StatusOf(o), CoucouPresent(o), bytes != null);
    }

    /// <summary>Computes what would be written. Writes nothing.</summary>
    public Preview MakePreview(Action action)
    {
        var (o, bytes) = ClaudeSettingsFile.Read(SettingsPath);
        var next = action == Action.Install ? Merged(o) : Removed(o);
        var data = ClaudeSettingsFile.Serialize(next);
        string before = bytes == null ? "" : Encoding.UTF8.GetString(ClaudeSettingsFile.Serialize(o));
        string after = Encoding.UTF8.GetString(data);
        bool unchanged = (bytes != null || action == Action.Uninstall) && before == after;
        return new Preview
        {
            Action = action, MergedText = after, BeforeText = before, Diff = MakeDiff(before, after),
            HasChanges = !unchanged && !(bytes == null && action == Action.Uninstall),
            WillCreateFile = bytes == null && action == Action.Install, Data = data, Original = bytes,
        };
    }

    /// <summary>Writes a previewed change. Backup first; refuses if settings.json changed since the preview.</summary>
    public ApplyResult Apply(Preview p)
    {
        if (!p.HasChanges)
        {
            if (p.Action == Action.Uninstall) CleanupHelper();
            return new ApplyResult(null, false);
        }
        if (p.Action == Action.Install) InstallHelperCopy(force: true);
        var backup = ClaudeSettingsFile.Write(p.Data, SettingsPath, p.Original);
        if (p.Action == Action.Uninstall) CleanupHelper();
        return new ApplyResult(backup, p.Original == null);
    }

    public HelperCleanup.Outcome CleanupHelper() => HelperCleanup.Run(StableHelperPath, [SettingsPath, .. OtherAgentFiles]);

    // ---- helper copy ----

    /// <summary>Copies the bundled helper to the stable location, atomically (temp file + move).</summary>
    public void InstallHelperCopy(bool force)
    {
        if (!File.Exists(BundledHelperPath)) throw new Failure($"The Pengu hook helper was not found at {BundledHelperPath}. Nothing was written.");
        if (!force && HelperCopyIsCurrent()) return;
        string dir = Path.GetDirectoryName(StableHelperPath)!;
        string tmp = Path.Combine(dir, $".pengu-hook.tmp-{Environment.ProcessId}.exe");
        try
        {
            Directory.CreateDirectory(dir);
            File.Copy(BundledHelperPath, tmp, overwrite: true);
            for (int attempt = 0; ; attempt++)
            {
                try { File.Move(tmp, StableHelperPath, overwrite: true); break; }
                catch (IOException) when (attempt < 10) { Thread.Sleep(100); }   // a hook may be running the old copy
            }
        }
        catch (Exception e) when (e is not Failure)
        {
            try { File.Delete(tmp); } catch { }
            throw new Failure($"Could not copy the hook helper to {StableHelperPath}. Nothing was written.");
        }
    }

    public bool HelperCopyIsCurrent()
    {
        try { return File.ReadAllBytes(BundledHelperPath).AsSpan().SequenceEqual(File.ReadAllBytes(StableHelperPath)); }
        catch { return false; }
    }

    /// <summary>On launch: if a stable copy exists and differs from the bundled helper, refresh it (never touches settings).</summary>
    public bool RefreshHelperCopyIfInstalled()
    {
        if (!File.Exists(StableHelperPath) || !File.Exists(BundledHelperPath) || HelperCopyIsCurrent()) return false;
        try { InstallHelperCopy(force: true); return true; } catch { return false; }
    }

    // ---- diff for the preview ----

    /// <summary>Line diff (LCS) with 2 lines of context; unchanged stretches collapse to a gap line (Mac: same).</summary>
    public static List<DiffLine> MakeDiff(string before, string after, int context = 2)
    {
        var a = before.Length == 0 ? [] : before.Split('\n');
        var b = after.Split('\n');
        int n = a.Length, m = b.Length;
        var lcs = new int[n + 1, m + 1];
        for (int i = n - 1; i >= 0; i--)
            for (int j = m - 1; j >= 0; j--)
                lcs[i, j] = a[i] == b[j] ? lcs[i + 1, j + 1] + 1 : Math.Max(lcs[i + 1, j], lcs[i, j + 1]);
        var raw = new List<(DiffKind, string)>();
        int x = 0, y = 0;
        while (x < n || y < m)
        {
            if (x < n && y < m && a[x] == b[y]) { raw.Add((DiffKind.Same, a[x])); x++; y++; }
            else if (y < m && (x == n || lcs[x, y + 1] >= lcs[x + 1, y])) { raw.Add((DiffKind.Added, b[y])); y++; }
            else { raw.Add((DiffKind.Removed, a[x])); x++; }
        }
        var keep = new bool[raw.Count];
        for (int k = 0; k < raw.Count; k++)
            if (raw[k].Item1 != DiffKind.Same)
                for (int z = Math.Max(0, k - context); z <= Math.Min(raw.Count - 1, k + context); z++) keep[z] = true;
        var outLines = new List<DiffLine>();
        bool gap = false;
        for (int k = 0; k < raw.Count; k++)
        {
            if (keep[k]) { outLines.Add(new DiffLine(outLines.Count, raw[k].Item1, raw[k].Item2)); gap = false; }
            else if (!gap) { outLines.Add(new DiffLine(outLines.Count, DiffKind.Gap, "…")); gap = true; }
        }
        return outLines;
    }
}

/// <summary>Removes %LOCALAPPDATA%\Pengu\bin\pengu-hook.exe after an uninstall only when NO agent hook file still has a
/// "pengu-hook" command. A file that exists but cannot be read counts as "still referenced" (fail safe).</summary>
public static class HelperCleanup
{
    public enum Outcome { Removed, KeptInUse, NothingToRemove, Failed }

    public static bool ShouldRemove(IEnumerable<string?> contents) => !contents.Any(c => c?.Contains(ClaudeHookInstaller.Marker) == true);

    public static string? ReadFile(string path)
    {
        if (!File.Exists(path)) return null;
        try { return File.ReadAllText(path); } catch { return ClaudeHookInstaller.Marker; }
    }

    public static Outcome Run(string helper, IEnumerable<string> agentFiles)
    {
        if (!File.Exists(helper)) return Outcome.NothingToRemove;
        if (!ShouldRemove(agentFiles.Select(ReadFile))) return Outcome.KeptInUse;
        try { File.Delete(helper); return Outcome.Removed; } catch { return Outcome.Failed; }
    }

    /// <summary>Codex hooks.json (CODEX_HOME honoured) and Antigravity hooks.json, minus <paramref name="excluding"/>.</summary>
    public static List<string> StandardOtherFiles(string home, string excluding, Func<string, string?>? env = null)
    {
        env ??= Environment.GetEnvironmentVariable;
        var files = new SortedDictionary<string, string>
        {
            ["antigravity"] = Path.Combine(home, ".gemini", "config", "hooks.json"),
            ["claude"] = Path.Combine(ClaudeHookInstaller.ClaudeConfigDir(env, home), "settings.json"),
            ["codex"] = Path.Combine(string.IsNullOrEmpty(env("CODEX_HOME")) ? Path.Combine(home, ".codex") : env("CODEX_HOME")!, "hooks.json"),
        };
        return files.Where(kv => kv.Key != excluding).Select(kv => kv.Value).ToList();
    }
}
