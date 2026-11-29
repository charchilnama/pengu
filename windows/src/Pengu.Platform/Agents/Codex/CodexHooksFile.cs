using System.Text.Json.Nodes;
using Pengu.Core;

namespace Pengu.Platform.Agents.Codex;

/// <summary>
/// Pure transforms on a parsed Codex hooks.json (%USERPROFILE%\.codex\hooks.json). No file access. Port of
/// Sources/Pengu/Agents/Codex/CodexHooksFile.swift.
/// Shape: {"hooks": {"&lt;Event&gt;": [ {"matcher"?: "...", "hooks": [ {type, command, timeout, ...} ]} ]}}.
/// Pengu entries are recognised by "pengu-hook" in <c>command</c>. Codex keys its trust by
/// "&lt;file&gt;:&lt;event_snake&gt;:&lt;group&gt;:&lt;handler&gt;", so Pengu only APPENDS groups after the user's own.
/// </summary>
public static class CodexHooksFile
{
    public sealed record Row(string Event, string? Matcher, string Command, int Timeout);

    public sealed record Entry(Row Row, string StateSuffix);

    /// <summary>(event, timeout seconds). Same list as the Mac: compaction, model-request and subagent events are not installed.</summary>
    public static readonly (string Event, int Timeout)[] Events =
    [
        ("SessionStart", 10), ("UserPromptSubmit", 10),
        ("PreToolUse", 10), ("PostToolUse", 10),
        ("PermissionRequest", HookTimeouts.AgentPermission),
        ("Stop", 10), ("Interrupt", 2), ("SessionEnd", 2),
    ];

    public const string Marker = ClaudeHookInstaller.Marker;

    /// <summary>
    /// THE one place that decides the command string written into hooks.json: a quoted forward-slash path to
    /// pengu-hook.exe, then the arguments. [UNVERIFIED on Windows]: how Codex runs a plain "command" string on
    /// Windows (cmd, PowerShell, direct exec) is not confirmed, and no real Codex run has been done. Change it here
    /// after a real run (for example to a PowerShell call "&amp; '...'" form, or add a "commandWindows" key in Merged).
    /// </summary>
    public static string CommandFor(string helperPath, string args) =>
        "\"" + helperPath.Replace('\\', '/').Replace("\"", "\\\"") + "\" " + args;

    public static string Command(string helperPath) => CommandFor(helperPath, "--agent codex");

    public static List<Row> ExpectedRows(string helperPath)
    {
        var cmd = Command(helperPath);
        return Events.Select(e => new Row(e.Event, null, cmd, e.Timeout)).ToList();
    }

    /// <summary>"PostToolUse" -> "post_tool_use" (the event part of a hooks.state key).</summary>
    public static string SnakeCase(string ev)
    {
        var sb = new System.Text.StringBuilder();
        for (int i = 0; i < ev.Length; i++)
        {
            char c = ev[i];
            if (char.IsUpper(c)) { if (i > 0) sb.Append('_'); sb.Append(char.ToLowerInvariant(c)); }
            else sb.Append(c);
        }
        return sb.ToString();
    }

    static bool IsPengu(JsonNode? hook) =>
        hook is JsonObject o && o["command"] is JsonValue v && v.TryGetValue<string>(out var c) && c.Contains(Marker);

    /// <summary>Installs Pengu's entries. Already exactly as expected: returned unchanged (indices stay put).
    /// Otherwise old Pengu entries are removed and fresh groups appended at the end of each event.</summary>
    public static JsonObject Merged(JsonObject file, string helperPath, string name)
    {
        if (StatusOf(file, helperPath) == ClaudeHookInstaller.Status.Connected) return file;
        var f = (JsonObject)file.DeepClone();
        var existing = ClaudeSettingsFile.Hooks(f, name);
        var hooks = ClaudeHookInstaller.StripPengu(existing, name).Hooks;
        var cmd = Command(helperPath);
        foreach (var (ev, timeout) in Events)
        {
            var groups = ClaudeSettingsFile.HookGroups(hooks, ev, name);
            groups.Add(new JsonObject
            {
                ["hooks"] = new JsonArray(new JsonObject { ["type"] = "command", ["command"] = cmd, ["timeout"] = timeout }),
            });
            hooks[ev] = groups.DeepClone();
        }
        f["hooks"] = hooks;
        return f;
    }

    /// <summary>Removes only Pengu's entries. Nothing to remove: returned unchanged.</summary>
    public static JsonObject Removed(JsonObject file, string name)
    {
        var f = (JsonObject)file.DeepClone();
        if (!f.ContainsKey("hooks")) return f;
        var (hooks, removed) = ClaudeHookInstaller.StripPengu(ClaudeSettingsFile.Hooks(f, name), name);
        if (removed == 0) return f;
        if (hooks.Count == 0) f.Remove("hooks"); else f["hooks"] = hooks;
        return f;
    }

    /// <summary>Every Pengu entry with its trust-state key suffix "event_snake:group:handler".</summary>
    public static List<Entry> PenguEntries(JsonObject file)
    {
        var outList = new List<Entry>();
        if (file["hooks"] is not JsonObject hooks) return outList;
        foreach (var ev in hooks.Select(kv => kv.Key).OrderBy(k => k, StringComparer.Ordinal))
        {
            var groups = (hooks[ev] as JsonArray ?? []).Select(g => g as JsonObject).ToList();
            for (int gi = 0; gi < groups.Count; gi++)
            {
                if (groups[gi] is not JsonObject g) continue;
                var list = (g["hooks"] as JsonArray ?? []).ToList();
                for (int hi = 0; hi < list.Count; hi++)
                {
                    if (!IsPengu(list[hi])) continue;
                    var h = (JsonObject)list[hi]!;
                    int t = h["timeout"] is JsonValue tv && tv.TryGetValue<int>(out var ti) ? ti : -1;
                    string? matcher = g["matcher"] is JsonValue mv && mv.TryGetValue<string>(out var ms) ? ms : null;
                    string cmd = h["command"] is JsonValue cv && cv.TryGetValue<string>(out var cs) ? cs : "";
                    outList.Add(new Entry(new Row(ev, matcher, cmd, t), $"{SnakeCase(ev)}:{gi}:{hi}"));
                }
            }
        }
        return outList;
    }

    public static ClaudeHookInstaller.Status StatusOf(JsonObject file, string helperPath)
    {
        var found = PenguEntries(file).Select(e => e.Row).ToList();
        if (found.Count == 0) return ClaudeHookInstaller.Status.NotConnected;
        static string Key(Row r) => $"{r.Event}|{r.Matcher ?? ""}|{r.Command}|{r.Timeout}";
        var a = found.Select(Key).Order(StringComparer.Ordinal).ToList();
        var b = ExpectedRows(helperPath).Select(Key).Order(StringComparer.Ordinal).ToList();
        return a.SequenceEqual(b) ? ClaudeHookInstaller.Status.Connected : ClaudeHookInstaller.Status.NeedsUpdate;
    }
}
