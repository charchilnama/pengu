using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/AgentContract.swift: shared types between the hook transport, the event router /
// session store and the card UI. Swift [String: Any] payloads are System.Text.Json JsonObjects.

/// <summary>What kind of hook message the transport received (Swift HookMessage.Kind).</summary>
public enum HookMessageKind
{
    /// <summary>Fire-and-forget hook event (SessionStart, UserPromptSubmit, PreToolUse, PostToolUse, Stop, ...).</summary>
    Event,
    /// <summary>PermissionRequest: the helper waits for a decision (reply via <see cref="IHookResponder"/>).</summary>
    Permission,
    /// <summary>AskUserQuestion (PreToolUse matcher): the helper waits for answers.</summary>
    Question,
    /// <summary>Claude Code status line (plan usage etc.).</summary>
    StatusLine,
}

/// <summary>One message received from the pengu-hook helper. Payload is the hook's JSON object plus
/// <c>pengu_env</c> added by the helper ({ term_program, term_session_id, iterm_session_id, bundle_id, cwd, tty, agent }).</summary>
public sealed record HookMessage(HookMessageKind Kind, JsonObject Payload, Guid? RequestId, DateTimeOffset ReceivedAt);

/// <summary>Implemented by the hook server. Replies go back to the waiting helper exactly once.</summary>
public interface IHookResponder
{
    /// <summary>Permission decision for a <see cref="HookMessageKind.Permission"/> request.</summary>
    void RespondPermission(Guid requestId, PermissionDecision decision);
    /// <summary>Answers for a question request: question text -> chosen label(s) joined by ", ".</summary>
    void RespondQuestion(Guid requestId, IReadOnlyDictionary<string, string> answers);
    /// <summary>Give up waiting (user chose "reply in terminal", card dismissed, session ended): the helper exits
    /// without a decision and the agent falls back to its own prompt.</summary>
    void Release(Guid requestId);
    /// <summary>True while the helper on the other end is still connected.</summary>
    bool IsWaiting(Guid requestId);
}

/// <summary>Implemented by <see cref="AgentEventRouter"/>. The server calls it for every message, and when a waiting
/// helper disconnects on its own (the agent handled it elsewhere / timed out).</summary>
public interface IHookMessageHandler
{
    void Handle(HookMessage message);
    void RequestAbandoned(Guid requestId);
}

public enum PermissionDecision
{
    Allow,
    Deny,
    /// <summary>Allow and remember (Claude Code's permission_suggestions are applied).</summary>
    Always,
}

public enum AgentKind { Claude, Codex, Antigravity, Gemini, Other }

public enum SessionPhase { Idle, Working, Thinking, WaitingPermission, WaitingAnswer, Finished, Error }

/// <summary>The Swift raw values (used on the wire and in the attention notification).</summary>
public static class AgentRawValues
{
    public static string RawValue(this PermissionDecision d) => d switch
    {
        PermissionDecision.Allow => "allow",
        PermissionDecision.Deny => "deny",
        _ => "always",
    };

    public static string RawValue(this AgentKind k) => k switch
    {
        AgentKind.Claude => "claude",
        AgentKind.Codex => "codex",
        AgentKind.Antigravity => "antigravity",
        AgentKind.Gemini => "gemini",
        _ => "other",
    };

    public static AgentKind? ParseAgentKind(string? raw) => raw switch
    {
        "claude" => AgentKind.Claude,
        "codex" => AgentKind.Codex,
        "antigravity" => AgentKind.Antigravity,
        "gemini" => AgentKind.Gemini,
        "other" => AgentKind.Other,
        _ => null,
    };

    public static string RawValue(this SessionPhase p) => p switch
    {
        SessionPhase.Idle => "idle",
        SessionPhase.Working => "working",
        SessionPhase.Thinking => "thinking",
        SessionPhase.WaitingPermission => "waitingPermission",
        SessionPhase.WaitingAnswer => "waitingAnswer",
        SessionPhase.Finished => "finished",
        _ => "error",
    };

    public static SessionPhase? ParseSessionPhase(string? raw) => raw switch
    {
        "idle" => SessionPhase.Idle,
        "working" => SessionPhase.Working,
        "thinking" => SessionPhase.Thinking,
        "waitingPermission" => SessionPhase.WaitingPermission,
        "waitingAnswer" => SessionPhase.WaitingAnswer,
        "finished" => SessionPhase.Finished,
        "error" => SessionPhase.Error,
        _ => null,
    };
}

/// <summary>Where a session runs, for "jump to terminal". (On Windows bundleId / termProgram carry whatever the
/// Windows helper reports; the field names are kept from the payload.)</summary>
public sealed record SessionHost(
    string? BundleId = null, string? TermProgram = null, string? TermSessionId = null,
    string? ItermSessionId = null, string? Tty = null,
    // Windows (pengu_env from the Windows helper): the nearest ancestor process with a visible top-level window
    // (Windows Terminal, VS Code, the Claude app, a console host...) and Windows Terminal's WT_SESSION.
    long? WindowHandle = null, int? WindowPid = null, string? WindowProcess = null, string? WtSession = null)
{
    public bool CanJump => WindowHandle is > 0 && WindowPid is > 0;
}

public enum AgentStepKind { Read, Edit, Write, Run, Search, Web, Task, Other }

public sealed record AgentStep(
    Guid Id, DateTimeOffset Date, AgentStepKind Kind,
    /// <summary>Short line for the list, e.g. "Edit App.swift  +12 -3" or "Run npm test".</summary>
    string Title,
    /// <summary>Optional longer text (full command, path).</summary>
    string? Detail,
    /// <summary>For edits/writes: the file diff (DiffEngine).</summary>
    FileDiff? Diff);

/// <summary>One agent session. Mutable class; <see cref="SessionStore"/> hands out copies (Swift value semantics).</summary>
public sealed class AgentSession
{
    /// <summary>Claude Code session_id.</summary>
    public required string Id { get; init; }
    public AgentKind Agent { get; set; }
    /// <summary>cwd basename.</summary>
    public string Project { get; set; } = "";
    public string Cwd { get; set; } = "";
    public SessionPhase Phase { get; set; }
    /// <summary>Newest last, capped (SessionStore.MaxSteps).</summary>
    public List<AgentStep> Steps { get; set; } = [];
    public string? LastPrompt { get; set; }
    /// <summary>Last assistant message on Stop.</summary>
    public string? FinalMessage { get; set; }
    public DateTimeOffset StartedAt { get; set; }
    public DateTimeOffset UpdatedAt { get; set; }
    public SessionHost Host { get; set; } = new();

    public AgentSession Clone()
    {
        var c = (AgentSession)MemberwiseClone();
        c.Steps = [.. Steps];
        return c;
    }
}

public sealed record PermissionRequest(
    /// <summary>== HookMessage.RequestId.</summary>
    Guid Id,
    string SessionId,
    /// <summary>Bash, Edit, Write, WebFetch, ...</summary>
    string Tool,
    /// <summary>Command / file path / url.</summary>
    string Summary,
    /// <summary>Full input, pretty.</summary>
    string? Detail,
    /// <summary>For Edit/Write.</summary>
    FileDiff? Diff,
    /// <summary>permission_suggestions present.</summary>
    bool CanAlways,
    DateTimeOffset ReceivedAt);

public sealed record QuestionRequest(Guid Id, string SessionId, IReadOnlyList<QuestionRequest.Question> Questions, DateTimeOffset ReceivedAt)
{
    public sealed record Question(string? Header, string Text, IReadOnlyList<Option> Options, bool MultiSelect);
    public sealed record Option(string Label, string? Description);
}

/// <summary>JSON helpers standing in for Swift's `as? String` / `as? [String: Any]` casts on parsed payloads, plus
/// the two serializations the router needs (sorted-key compact for the stale-dismissal key, pretty for the card detail).</summary>
public static class AgentJson
{
    static readonly JsonSerializerOptions Scalar = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>`node as? String`.</summary>
    public static string? Str(JsonNode? n) => n is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;
    public static string? Str(JsonObject? o, string key) => o == null ? null : Str(o[key]);
    /// <summary>`node as? Bool`.</summary>
    public static bool? Bool(JsonNode? n) => n is JsonValue v && v.TryGetValue<bool>(out var b) ? b : null;
    public static bool? Bool(JsonObject? o, string key) => o == null ? null : Bool(o[key]);
    /// <summary>`node as? [String: Any]`.</summary>
    public static JsonObject? Obj(JsonNode? n) => n as JsonObject;
    public static JsonObject? Obj(JsonObject? o, string key) => o == null ? null : o[key] as JsonObject;

    /// <summary>`node as? [[String: Any]]`: every element must be an object, else nil.</summary>
    public static List<JsonObject>? ObjArray(JsonNode? n)
    {
        if (n is not JsonArray a) return null;
        var list = new List<JsonObject>(a.Count);
        foreach (var e in a)
        {
            if (e is not JsonObject o) return null;
            list.Add(o);
        }
        return list;
    }

    /// <summary>`node as? [String]`: every element must be a string, else nil.</summary>
    public static List<string>? StrArray(JsonNode? n)
    {
        if (n is not JsonArray a) return null;
        var list = new List<string>(a.Count);
        foreach (var e in a)
        {
            if (Str(e) is not { } s) return null;
            list.Add(s);
        }
        return list;
    }

    /// <summary>A detached deep copy (a JsonNode can only have one parent).</summary>
    public static JsonNode? Copy(JsonNode? n) => n?.DeepClone();

    /// <summary>Compact JSON with sorted keys and unescaped slashes (JSONSerialization [.sortedKeys, .withoutEscapingSlashes]).</summary>
    public static string Compact(JsonNode? node)
    {
        var sb = new StringBuilder();
        Write(node, sb, pretty: false, 0);
        return sb.ToString();
    }

    /// <summary>Swift-style pretty JSON ([.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]): 2-space indent, `"key" : value`.</summary>
    public static string Pretty(JsonNode? node)
    {
        var sb = new StringBuilder();
        Write(node, sb, pretty: true, 0);
        return sb.ToString();
    }

    static void Write(JsonNode? node, StringBuilder sb, bool pretty, int depth)
    {
        switch (node)
        {
            case null:
                sb.Append("null");
                break;
            case JsonObject o:
                if (o.Count == 0) { sb.Append("{}"); break; }
                sb.Append('{');
                bool first = true;
                foreach (var key in o.Select(kv => kv.Key).OrderBy(k => k, StringComparer.Ordinal))
                {
                    if (!first) sb.Append(',');
                    first = false;
                    if (pretty) { sb.Append('\n'); sb.Append(' ', (depth + 1) * 2); }
                    sb.Append(JsonSerializer.Serialize(key, Scalar));
                    sb.Append(pretty ? " : " : ":");
                    Write(o[key], sb, pretty, depth + 1);
                }
                if (pretty) { sb.Append('\n'); sb.Append(' ', depth * 2); }
                sb.Append('}');
                break;
            case JsonArray a:
                if (a.Count == 0) { sb.Append("[]"); break; }
                sb.Append('[');
                for (int i = 0; i < a.Count; i++)
                {
                    if (i > 0) sb.Append(',');
                    if (pretty) { sb.Append('\n'); sb.Append(' ', (depth + 1) * 2); }
                    Write(a[i], sb, pretty, depth + 1);
                }
                if (pretty) { sb.Append('\n'); sb.Append(' ', depth * 2); }
                sb.Append(']');
                break;
            default:
                sb.Append(node.ToJsonString(Scalar));
                break;
        }
    }

    /// <summary>Last path component, both separators (Swift URL.lastPathComponent: trailing separators ignored, "/" for a root).</summary>
    public static string LastPathComponent(string path)
    {
        if (path.Length == 0) return "";
        var t = path.TrimEnd('/', '\\');
        if (t.Length == 0) return "/";
        int i = t.LastIndexOfAny(['/', '\\']);
        return i < 0 ? t : t[(i + 1)..];
    }

    /// <summary>Swift Character-count prefix (grapheme clusters, not UTF-16 units). `more` = the text is longer.</summary>
    public static string PrefixChars(string s, int n, out bool more)
    {
        more = false;
        if (n <= 0) { more = s.Length > 0; return ""; }
        if (s.Length <= n) { more = false; /* UTF-16 length is an upper bound on the character count */ return s; }
        var e = StringInfo.GetTextElementEnumerator(s);
        int count = 0, end = 0;
        while (e.MoveNext())
        {
            if (count == n) { more = true; break; }
            count++;
            end = e.ElementIndex + ((string)e.Current).Length;
        }
        return s[..end];
    }
}
