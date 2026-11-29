using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/Codex/CodexPayloadAdapter.swift: Codex hook payload -> the shape AgentEventRouter already
// understands (Claude's). Pure functions, no I/O. Unknown payloads pass through unchanged.
//  - the file-edit tool "apply_patch" (tool_input.command = patch text) becomes Edit/Write with file_path
//    (and content for a pure "Add File"); the original name is kept in pengu_env.codex_tool_name.
//  - Codex has no permission_suggestions: canAlways stays false.
public static class CodexPayloadAdapter
{
    public static bool IsCodex(JsonObject payload) => AgentJson.Str(AgentJson.Obj(payload, "pengu_env"), "agent") == "codex";

    /// <summary>Router entry point: returns the payload unchanged (same instance) unless it came from Codex; otherwise a modified copy.</summary>
    public static JsonObject Normalise(JsonObject payload)
    {
        if (!IsCodex(payload)) return payload;
        var p = (JsonObject)payload.DeepClone();
        if (AgentJson.Str(p, "tool_name") is not { } tool || tool != "apply_patch") return p;
        var input = AgentJson.Obj(p, "tool_input") ?? new JsonObject();
        var patch = AgentJson.Str(input, "command") ?? AgentJson.Str(input, "input") ?? "";
        var files = PatchFiles(patch);
        var env = AgentJson.Obj(p, "pengu_env") ?? new JsonObject();
        env["codex_tool_name"] = tool;
        p["pengu_env"] = env.DeepClone();
        if (files.Count == 0) { p["tool_name"] = "Edit"; return p; }
        var first = files[0];
        input = (JsonObject)input.DeepClone();
        input["file_path"] = first.Path;
        if (files.Count == 1 && first.Kind == PatchKind.Add && AddedContent(patch) is { } content) input["content"] = content;
        p["tool_input"] = input;
        p["tool_name"] = files.Count == 1 && first.Kind == PatchKind.Add ? "Write" : "Edit";
        return p;
    }

    // ---- apply_patch parsing

    public enum PatchKind { Add, Update, Delete }
    public sealed record PatchFile(PatchKind Kind, string Path);

    static readonly (string Prefix, PatchKind Kind)[] Headers =
    [
        ("*** Add File: ", PatchKind.Add), ("*** Update File: ", PatchKind.Update), ("*** Delete File: ", PatchKind.Delete),
    ];

    /// <summary>"*** Add File: p" / "*** Update File: p" / "*** Delete File: p" headers, in order.</summary>
    public static List<PatchFile> PatchFiles(string patch)
    {
        var o = new List<PatchFile>();
        foreach (var line in patch.Split('\n'))
            foreach (var (prefix, kind) in Headers)
            {
                if (!line.StartsWith(prefix, StringComparison.Ordinal)) continue;
                var path = line[prefix.Length..].Trim(' ', '\t', '\r');   // '\r': a CRLF patch (Windows) must not leak into the path
                if (path.Length > 0) o.Add(new PatchFile(kind, path));
            }
        return o;
    }

    /// <summary>The "+" lines of an Add File section, without the "+".</summary>
    public static string? AddedContent(string patch)
    {
        var lines = new List<string>();
        bool inAdd = false;
        foreach (var line in patch.Split('\n'))
        {
            if (line.StartsWith("*** Add File: ", StringComparison.Ordinal)) { inAdd = true; continue; }
            if (line.StartsWith("*** ", StringComparison.Ordinal)) { inAdd = false; continue; }
            if (inAdd && line.StartsWith('+')) lines.Add(line[1..]);
        }
        return lines.Count == 0 ? null : string.Join("\n", lines) + "\n";
    }

    // ---- Permission reply (documents what pengu-hook --agent codex prints)

    /// <summary>The stdout JSON for a card decision ("allow" | "always" | "deny"). Null = print nothing (Codex's own prompt).
    /// "always" is a plain allow: Codex fails closed on updatedPermissions.</summary>
    public static JsonObject? PermissionReply(string decision) => decision switch
    {
        "allow" or "always" => new JsonObject
        {
            ["hookSpecificOutput"] = new JsonObject
            {
                ["hookEventName"] = "PermissionRequest",
                ["decision"] = new JsonObject { ["behavior"] = "allow" },
            },
        },
        "deny" => new JsonObject
        {
            ["hookSpecificOutput"] = new JsonObject
            {
                ["hookEventName"] = "PermissionRequest",
                ["decision"] = new JsonObject { ["behavior"] = "deny", ["message"] = "Denied from Pengu" },
            },
        },
        _ => null,
    };
}
