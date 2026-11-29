using System.Text.Json.Nodes;
using Pengu.Platform.Agents;

namespace Pengu.Platform.Agents.Antigravity;

/// <summary>
/// Pure transforms on a parsed agy hooks.json (%USERPROFILE%\.gemini\config\hooks.json). No file access. Port of
/// Sources/Pengu/Agents/Antigravity/AntigravityHooksFile.swift.
/// { "&lt;hook name&gt;": { "enabled"?: bool,
///     "SessionStart"|"PreInvocation"|"PostInvocation"|"Stop": [ handler, ... ],                 // flat
///     "PreToolUse"|"PostToolUse": [ { "matcher": "...", "hooks": [ handler, ... ] } ] } }       // grouped
/// Pengu owns only the handlers whose command contains "pengu-hook" (normally under the name "pengu").
/// </summary>
public static class AntigravityHooksFile
{
    public const string HookName = "pengu";
    public const string Marker = ClaudeHookInstaller.Marker;

    public enum Shape { Flat, Grouped }

    public static readonly IReadOnlyDictionary<string, Shape> Shapes = new Dictionary<string, Shape>
    {
        ["SessionStart"] = Shape.Flat, ["PreInvocation"] = Shape.Flat, ["PostInvocation"] = Shape.Flat, ["Stop"] = Shape.Flat,
        ["PreToolUse"] = Shape.Grouped, ["PostToolUse"] = Shape.Grouped,
    };

    public sealed record Row(string Hook, string Event, string? Matcher, string Command, int Timeout);

    static string? CommandOf(JsonNode? h) =>
        h is JsonObject o && o["command"] is JsonValue v && v.TryGetValue<string>(out var c) ? c : null;

    public static bool IsPengu(JsonNode? h) => CommandOf(h)?.Contains(Marker) == true;

    /// <summary>Coucou (NotchBuddy) registers its own agy hooks under the name "coucou". Never modified.</summary>
    public static bool IsCoucou(JsonNode? h) => CommandOf(h) is { } c && (c.Contains("NotchBuddy") || c.Contains("coucou"));

    static JsonArray ObjectList(JsonNode? value, string name)
    {
        if (value is not JsonArray a || a.Any(x => x is not JsonObject)) throw ClaudeSettingsFile.Failure.UnexpectedHooks(name);
        return a;
    }

    static List<(string? Matcher, JsonObject Handler)> Handlers(JsonNode? value, Shape shape, string name)
    {
        var list = ObjectList(value, name);
        var res = new List<(string?, JsonObject)>();
        foreach (var g in list.OfType<JsonObject>())
        {
            if (shape == Shape.Flat) { res.Add((null, g)); continue; }
            if (g["hooks"] is not JsonArray inner || inner.Any(x => x is not JsonObject)) continue;
            string? m = g["matcher"] is JsonValue mv && mv.TryGetValue<string>(out var ms) ? ms : null;
            res.AddRange(inner.OfType<JsonObject>().Select(h => (m, h)));
        }
        return res;
    }

    static List<Row> Collect(JsonObject root, string name, Func<JsonNode?, bool> keep)
    {
        var rows = new List<Row>();
        foreach (var (hook, specNode) in root)
        {
            if (specNode is not JsonObject spec) continue;
            foreach (var (ev, shape) in Shapes)
            {
                if (!spec.TryGetPropertyValue(ev, out var value) || value == null) continue;
                foreach (var (matcher, h) in Handlers(value, shape, name).Where(x => keep(x.Handler)))
                {
                    int t = h["timeout"] is JsonValue tv && tv.TryGetValue<int>(out var ti) ? ti : -1;
                    rows.Add(new Row(hook, ev, matcher, CommandOf(h) ?? "", t));
                }
            }
        }
        return rows;
    }

    /// <summary>Pengu's handlers, flattened. Unreadable shapes yield nothing (status only; merge still throws).</summary>
    public static List<Row> PenguRows(JsonObject root)
    {
        try { return Collect(root, "hooks.json", IsPengu); } catch (ClaudeSettingsFile.Failure) { return []; }
    }

    public static bool CoucouPresent(JsonObject root)
    {
        try { return Collect(root, "hooks.json", IsCoucou).Count > 0; } catch (ClaudeSettingsFile.Failure) { return false; }
    }

    /// <summary>True when Pengu's own entry carries "enabled": false (agy then ignores it).</summary>
    public static bool PenguDisabled(JsonObject root) =>
        root[HookName] is JsonObject spec && spec["enabled"] is JsonValue v && v.TryGetValue<bool>(out var b) && !b;

    /// <summary>Removes only handlers whose command contains "pengu-hook". A group left empty goes, an event left empty
    /// goes, and a hook spec left with no events (and nothing but "enabled") goes. Everything else is untouched.</summary>
    public static (JsonObject Root, int Removed) Strip(JsonObject root, string name)
    {
        var outRoot = (JsonObject)root.DeepClone();
        int removed = 0;
        foreach (var (hook, specNode) in root)
        {
            if (specNode is not JsonObject) continue;
            var spec = (JsonObject)specNode.DeepClone();
            bool touched = false;
            foreach (var (ev, shape) in Shapes)
            {
                if (!spec.TryGetPropertyValue(ev, out var value) || value == null) continue;
                var list = ObjectList(value, name);
                var kept = new JsonArray();
                foreach (var item in list.OfType<JsonObject>())
                {
                    if (shape == Shape.Flat)
                    {
                        if (IsPengu(item)) { removed++; touched = true; } else kept.Add(item.DeepClone());
                        continue;
                    }
                    if (item["hooks"] is not JsonArray inner || inner.Any(x => x is not JsonObject)) { kept.Add(item.DeepClone()); continue; }
                    var rest = inner.Where(h => !IsPengu(h)).Select(h => h!.DeepClone()).ToList();
                    if (rest.Count == inner.Count) { kept.Add(item.DeepClone()); continue; }
                    removed += inner.Count - rest.Count; touched = true;
                    if (rest.Count == 0) continue;
                    var g = (JsonObject)item.DeepClone();
                    g["hooks"] = new JsonArray(rest.ToArray());
                    kept.Add(g);
                }
                if (kept.Count == 0) spec.Remove(ev); else spec[ev] = kept;
            }
            if (!touched) continue;
            bool hasEvents = Shapes.Keys.Any(k => spec.ContainsKey(k));
            bool onlyEnabled = spec.All(kv => kv.Key == "enabled");
            if (!hasEvents && onlyEnabled) outRoot.Remove(hook); else outRoot[hook] = spec;
        }
        return (outRoot, removed);
    }

    /// <summary>Strips every Pengu handler, then appends <paramref name="rows"/> under the "pengu" hook (keeping anything
    /// else the user put in a spec of that name).</summary>
    public static JsonObject Merged(JsonObject root, IEnumerable<Row> rows, string name)
    {
        var outRoot = Strip(root, name).Root;
        JsonObject spec;
        if (outRoot.TryGetPropertyValue(HookName, out var existing) && existing != null)
            spec = existing as JsonObject ?? throw ClaudeSettingsFile.Failure.UnexpectedHooks(name);
        else spec = [];
        spec = (JsonObject)spec.DeepClone();
        foreach (var row in rows)
        {
            if (!Shapes.TryGetValue(row.Event, out var shape)) continue;
            var handler = new JsonObject { ["type"] = "command", ["command"] = row.Command, ["timeout"] = row.Timeout };
            JsonArray list = spec.TryGetPropertyValue(row.Event, out var cur) && cur is JsonArray a ? a : [];
            if (shape == Shape.Flat) list.Add(handler);
            else list.Add(new JsonObject { ["matcher"] = row.Matcher ?? "*", ["hooks"] = new JsonArray(handler) });
            spec[row.Event] = list.DeepClone();
        }
        outRoot[HookName] = spec;
        return outRoot;
    }

    public static JsonObject Removed(JsonObject root, string name) => Strip(root, name).Root;
}
