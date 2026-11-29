using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of the payload adapter in Sources/Pengu/Agents/Antigravity/AntigravityAdapter.swift: maps agy (Google Antigravity CLI)
// hook payloads onto the vocabulary AgentEventRouter understands (Claude Code's), and encodes the replies agy expects.
//
// agy payload (camelCase, stdin): conversationId, workspacePaths, transcriptPath, modelName, lastUserInput, hookEventName, cwd,
// + toolCall{id,name,args}, stepIdx, error (tool events), invocationNum (PreInvocation), terminationReason / error (Stop).
public sealed class AntigravityAdapter
{
    public const string Agent = "antigravity";

    /// <summary>agy tool names (lowercase step type) that need approval on the Pengu card when the installer is run with approvals on.
    /// MUST match `agyGatedTools` in the hook helper.</summary>
    public static readonly IReadOnlySet<string> GatedTools = new HashSet<string>
    {
        "run_command", "write_to_file", "replace_file_content", "multi_replace_file_content", "edit_file", "write_file",
    };

    public static bool IsAntigravity(JsonObject payload) => AgentJson.Str(AgentJson.Obj(payload, "pengu_env"), "agent") == Agent;

    /// <summary>Conversations with an open turn. agy has no "prompt submitted" hook: PreInvocation fires before EVERY model call,
    /// so only the first one after a Stop counts as a new prompt.</summary>
    readonly HashSet<string> openTurns = [];

    /// <summary>Router-vocabulary payload, or null when the event carries nothing for the card (repeat PreInvocation,
    /// PostInvocation, unknown events). `isPermission` = the helper is waiting for a decision.</summary>
    public JsonObject? Normalize(JsonObject raw, bool isPermission = false)
    {
        var @out = (JsonObject)raw.DeepClone();
        var ev = AgentJson.Str(raw, "hookEventName") ?? "";
        var sid = AgentJson.Str(raw, "conversationId") is { Length: > 0 } cid ? cid : "unknown";
        @out["session_id"] = sid;
        if (AgentJson.Str(raw, "cwd") is not { Length: > 0 })
        {
            var ws = AgentJson.StrArray(raw["workspacePaths"]) is { Count: > 0 } w ? w[0] : null;
            var env = AgentJson.Str(AgentJson.Obj(raw, "pengu_env"), "cwd");
            var c = ws ?? env;
            if (!string.IsNullOrEmpty(c)) @out["cwd"] = c;
        }
        if (AgentJson.Obj(raw, "toolCall") is { } call && AgentJson.Str(call, "name") is { } name)
        {
            var (mappedName, mappedInput) = MapTool(name, AgentJson.Obj(call, "args") ?? new JsonObject());
            @out["tool_name"] = mappedName;
            @out["tool_input"] = mappedInput;
            if (AgentJson.Str(call, "id") is { } id) @out["tool_use_id"] = id;
        }

        if (isPermission)
        {
            OpenTurn(sid);
            @out["hook_event_name"] = "PreToolUse";
            return @out;
        }

        switch (ev)
        {
            case "SessionStart":
                openTurns.Remove(sid);
                @out["hook_event_name"] = "SessionStart";
                break;
            case "PreInvocation":
                if (openTurns.Contains(sid)) return null;
                OpenTurn(sid);
                @out["hook_event_name"] = "UserPromptSubmit";
                if (AgentJson.Str(raw, "lastUserInput") is { Length: > 0 } prompt) @out["prompt"] = prompt;
                break;
            case "PreToolUse":
                OpenTurn(sid);
                if (@out["tool_name"] == null) return null;
                @out["hook_event_name"] = "PreToolUse";
                break;
            case "PostToolUse":
                OpenTurn(sid);
                if (@out["tool_name"] == null) return null;
                if (AgentJson.Str(raw, "error") is { Length: > 0 } err)
                {
                    @out["hook_event_name"] = "PostToolUseFailure";
                    @out["error"] = err;
                }
                else @out["hook_event_name"] = "PostToolUse";
                break;
            case "Stop":
                openTurns.Remove(sid);
                switch (AgentJson.Str(raw, "terminationReason") ?? "")
                {
                    case "ERROR":
                        @out["hook_event_name"] = "StopFailure";
                        if (AgentJson.Str(raw, "error") is not { Length: > 0 }) @out["error"] = "Request failed";
                        break;
                    case "USER_CANCELED":
                        @out["hook_event_name"] = "Interrupt";
                        break;
                    default:
                        @out["hook_event_name"] = "Stop";
                        break;
                }
                break;
            default:
                return null;   // PostInvocation and anything new
        }
        return @out;
    }

    void OpenTurn(string sid)
    {
        if (openTurns.Count > 500) openTurns.Clear();
        openTurns.Add(sid);
    }

    // ---- Tool vocabulary

    /// <summary>agy tool -> (Claude-style tool name, Claude-style input). The original args are kept in the input too, so the
    /// card's detail view shows everything agy sent. Lookups are tolerant (case-insensitive argument names).</summary>
    public static (string Name, JsonObject Input) MapTool(string name, JsonObject args)
    {
        var input = (JsonObject)args.DeepClone();
        string? Str(params string[] keys)
        {
            foreach (var k in keys)
                foreach (var (key, value) in args)
                    if (string.Equals(key, k, StringComparison.OrdinalIgnoreCase) && AgentJson.Str(value) is { Length: > 0 } s) return s;
            return null;
        }
        var path = Str("TargetFile", "AbsolutePath", "FilePath", "File", "Path", "SearchPath", "DirectoryPath", "Directory");
        switch (name)
        {
            case "run_command" or "shell_exec":
                if (Str("CommandLine", "Command") is { } cmd) input["command"] = cmd;
                return ("Bash", input);
            case "write_to_file" or "write_file":
                if (path != null) input["file_path"] = path;
                if (Str("CodeContent", "Content") is { } content) input["content"] = content;
                return ("Write", input);
            case "replace_file_content" or "edit_file":
                if (path != null) input["file_path"] = path;
                if (Str("TargetContent", "OldString") is { } o) input["old_string"] = o;
                if (Str("ReplacementContent", "NewString") is { } n) input["new_string"] = n;
                return ("Edit", input);
            case "multi_replace_file_content":
                if (path != null) input["file_path"] = path;
                var edits = new JsonArray();
                foreach (var chunk in AgentJson.ObjArray(args["ReplacementChunks"]) ?? [])
                    if (AgentJson.Str(chunk, "TargetContent") is { } to && AgentJson.Str(chunk, "ReplacementContent") is { } rc)
                        edits.Add(new JsonObject { ["old_string"] = to, ["new_string"] = rc });
                if (edits.Count > 0) input["edits"] = edits;
                return ("MultiEdit", input);
            case "view_file" or "read_file" or "view_file_outline":
                if (path != null) input["file_path"] = path;
                return ("Read", input);
            case "list_dir":
                if (path != null) input["path"] = path;
                return ("LS", input);
            case "grep_search":
                if (Str("Query", "Pattern", "SearchPattern") is { } q) input["pattern"] = q;
                if (path != null) input["path"] = path;
                return ("Grep", input);
            case "find_by_name":
                if (Str("Pattern", "Query", "Name") is { } pat) input["pattern"] = pat;
                if (path != null) input["path"] = path;
                return ("Glob", input);
            case "read_url_content":
                if (Str("Url", "URL") is { } u) input["url"] = u;
                return ("WebFetch", input);
            case "search_web":
                if (Str("Query", "query") is { } sq) input["query"] = sq;
                return ("WebSearch", input);
            case "invoke_subagent":
                return ("Task", input);
            default:
                return (name, input);
        }
    }
}

// ---- Reply encoding

/// <summary>What agy reads from the hook's stdout. Mirrors the helper, which cannot import app code.</summary>
public static class AntigravityReply
{
    /// <summary>PreToolUse reply for a Pengu decision. Null (no decision / released / app away) = "ask": agy keeps its own
    /// permission prompt. Never send `{}` on PreToolUse (agy reads an empty object there as a denial).</summary>
    public static JsonObject PreToolUse(PermissionDecision? decision) => decision switch
    {
        PermissionDecision.Allow or PermissionDecision.Always => new JsonObject { ["decision"] = "allow" },
        PermissionDecision.Deny => new JsonObject { ["decision"] = "deny", ["reason"] = "Denied from Pengu" },
        _ => new JsonObject { ["decision"] = "ask" },
    };

    /// <summary>Every other event: nothing to say.</summary>
    public static JsonObject Neutral => new();

    public static JsonObject Reply(string @event, PermissionDecision? decision = null) =>
        @event == "PreToolUse" ? PreToolUse(decision) : Neutral;

    /// <summary>Compact JSON, sorted keys, slashes unescaped.</summary>
    public static string Encode(JsonObject obj) => AgentJson.Compact(obj);
}
