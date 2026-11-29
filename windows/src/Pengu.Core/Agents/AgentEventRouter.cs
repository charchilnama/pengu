using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/AgentEventRouter.swift (adapted from Coucou, MIT): maps hook messages from the transport
// into the SessionStore. One router per store; call it from one thread (the Swift class was @MainActor).
//
// Platform seams: ReactionTrigger.post() -> `ReactionPosted`; RecapRecorder.noteHook -> `HookObserved`.
public sealed class AgentEventRouter : IHookMessageHandler
{
    public SessionStore Store { get; }

    /// <summary>Automatic reactions (Swift ReactionTrigger.post(), Brain/ReactionPolicy).</summary>
    public event Action<ReactionTrigger>? ReactionPosted;
    /// <summary>Recap hook (Swift RecapRecorder.noteHook): hook event name, the normalised payload, the message time.</summary>
    public Action<string, JsonObject, DateTimeOffset>? HookObserved { get; set; }

    /// <summary>Pending request id -> "session|tool|canonical input" (stale-card dismissal).</summary>
    readonly Dictionary<Guid, string> inputKeys = [];
    /// <summary>tool_use_ids already shown as a step (Pre + Post produce one step).</summary>
    readonly Dictionary<string, HashSet<string>> seenToolUses = [];
    /// <summary>When the current turn of each session started (UserPromptSubmit), for "long task -> bigger celebration".</summary>
    readonly Dictionary<string, DateTimeOffset> turnStart = [];
    /// <summary>Antigravity (agy) turns are detected statelessly, so the adapter keeps a little state per conversation.</summary>
    readonly AntigravityAdapter antigravity = new();

    public AgentEventRouter(SessionStore store) => Store = store;

    void Post(ReactionTrigger t) => ReactionPosted?.Invoke(t);

    // ---- IHookMessageHandler

    public void Handle(HookMessage message)
    {
        // Other agents' payloads are mapped into Claude's vocabulary first (no-op for Claude).
        var p = CodexPayloadAdapter.Normalise(message.Payload);
        if (AntigravityAdapter.IsAntigravity(p))
        {
            if (antigravity.Normalize(p, isPermission: message.Kind == HookMessageKind.Permission) is not { } mapped)
            {
                // An event Pengu ignores: a waiting helper must still be released so agy falls back to its own prompt.
                if (message.Kind == HookMessageKind.Permission && message.RequestId is { } id) Store.Responder?.Release(id);
                return;
            }
            p = mapped;
        }
        switch (message.Kind)
        {
            case HookMessageKind.Event: ProcessEvent(p, message.ReceivedAt); break;
            case HookMessageKind.Permission: ProcessPermission(p, message.RequestId, message.ReceivedAt); break;
            case HookMessageKind.Question: ProcessQuestion(p, message.RequestId, message.ReceivedAt); break;
            case HookMessageKind.StatusLine: break;   // plan usage: not used in P1
        }
    }

    public void RequestAbandoned(Guid requestId)
    {
        inputKeys.Remove(requestId);
        Store.RemovePending(requestId);
    }

    // ---- Events

    void ProcessEvent(JsonObject p, DateTimeOffset now)
    {
        if (AgentJson.Str(p, "hook_event_name") is not { } name) return;
        var sid = SessionId(p);
        var env = AgentJson.Obj(p, "pengu_env") ?? new JsonObject();
        var cwd = AgentJson.Str(p, "cwd") ?? AgentJson.Str(env, "cwd");
        var agent = AgentRawValues.ParseAgentKind(AgentJson.Str(env, "agent")) ?? AgentKind.Claude;
        var host = Host(env);
        HookObserved?.Invoke(name, p, now);   // Recap: counts/durations only

        void Upsert(Action<AgentSession>? body = null) => Store.Upsert(sid, cwd, agent, host, now, body);

        switch (name)
        {
            case "SessionStart":
                Upsert();
                break;

            case "UserPromptSubmit":
            {
                DismissPending(sid);
                turnStart[sid] = now;
                Post(new ReactionTrigger.TurnStarted());   // automatic reactions
                var prompt = AgentJson.Str(p, "prompt") is { } raw ? DiffEngine.ToOneLine(raw, 300) : null;
                Upsert(s =>
                {
                    s.Phase = SessionPhase.Working;
                    s.LastPrompt = prompt;
                    s.FinalMessage = null;
                });
                break;
            }

            case "PreToolUse":
            {
                if (AgentJson.Str(p, "tool_name") is not { } tool || tool == "AskUserQuestion") { Upsert(); return; }
                var input = AgentJson.Obj(p, "tool_input") ?? new JsonObject();
                var step = MakeStep(tool, input, now);
                if (AgentJson.Str(p, "tool_use_id") is { } useId)
                {
                    if (!seenToolUses.TryGetValue(sid, out var set)) seenToolUses[sid] = set = [];
                    set.Add(useId);
                }
                if (!turnStart.ContainsKey(sid)) turnStart[sid] = now;
                Post(new ReactionTrigger.ToolStarted(ToolKindOf(step.Kind)));   // automatic reactions
                Upsert(s =>
                {
                    if (s.Phase != SessionPhase.WaitingPermission && s.Phase != SessionPhase.WaitingAnswer) s.Phase = SessionPhase.Working;
                    s.Steps.Add(step);
                });
                break;
            }

            case "PostToolUse":
            case "PostToolUseFailure":
            {
                var tool = AgentJson.Str(p, "tool_name") ?? "";
                var input = AgentJson.Obj(p, "tool_input") ?? new JsonObject();
                DismissStale(sid, InputKey(tool, input));
                if (name == "PostToolUseFailure" && AgentJson.Bool(p, "is_interrupt") == true)
                {
                    Upsert(s => s.Phase = SessionPhase.Idle);
                    return;
                }
                var useId = AgentJson.Str(p, "tool_use_id");
                bool alreadyShown = useId != null && seenToolUses.TryGetValue(sid, out var seen) && seen.Contains(useId);
                AgentStep? extra = null;
                if (name == "PostToolUseFailure")
                {
                    Post(new ReactionTrigger.ToolFailed());   // automatic reactions (interrupts returned above)
                    var err = AgentJson.Str(p, "error") is { } e ? DiffEngine.ToOneLine(e, 160) : "";
                    extra = new AgentStep(Guid.NewGuid(), now, AgentStepKind.Other,
                        "Failed: " + OneLine($"{tool} {err}", 80), err.Length == 0 ? null : err, null);
                }
                else if (!alreadyShown && tool != "AskUserQuestion" && tool.Length > 0)
                {
                    extra = MakeStep(tool, input, now);
                }
                Upsert(s =>
                {
                    if (s.Phase != SessionPhase.WaitingPermission && s.Phase != SessionPhase.WaitingAnswer) s.Phase = SessionPhase.Working;
                    if (extra != null) s.Steps.Add(extra);
                });
                break;
            }

            case "Notification":
            {
                var type = AgentJson.Str(p, "notification_type") ?? "";
                Upsert(s =>
                {
                    if (s.Phase == SessionPhase.Finished || s.Phase == SessionPhase.Error) return;
                    if (type == "idle_prompt") s.Phase = SessionPhase.Idle;
                    else if (type == "permission_prompt") { /* the PermissionRequest hook drives this */ }
                    else if (s.Phase == SessionPhase.Idle || s.Phase == SessionPhase.Working) s.Phase = SessionPhase.Thinking;
                });
                break;
            }

            case "Stop":
            {
                DismissPending(sid);
                var msg = AgentJson.Str(p, "last_assistant_message") is { Length: > 0 } m ? m : null;
                Upsert(s =>
                {
                    s.Phase = SessionPhase.Finished;
                    if (msg != null) s.FinalMessage = msg;
                });
                Store.Post(SessionPhase.Finished);
                // Automatic reactions: how long the turn took decides celebrate (long) vs a small love / wink (short).
                double? duration = turnStart.TryGetValue(sid, out var started) ? (now - started).TotalSeconds : null;
                Post(new ReactionTrigger.TaskFinished(duration));
                turnStart.Remove(sid);
                break;
            }

            case "StopFailure":
            {
                DismissPending(sid);
                var err = AgentJson.Str(p, "error") ?? AgentJson.Str(p, "error_details") ?? "Request failed";
                var step = new AgentStep(Guid.NewGuid(), now, AgentStepKind.Other, "Error: " + OneLine(err, 80), err, null);
                Upsert(s => { s.Phase = SessionPhase.Error; s.Steps.Add(step); });
                Store.Post(SessionPhase.Error);
                turnStart.Remove(sid);
                Post(new ReactionTrigger.TaskFailed());   // automatic reactions
                break;
            }

            case "Interrupt":
                DismissPending(sid);
                turnStart.Remove(sid);
                Upsert(s => s.Phase = SessionPhase.Idle);
                break;

            case "SessionEnd":
                DismissPending(sid);
                seenToolUses.Remove(sid);
                turnStart.Remove(sid);
                Store.RemoveSession(sid);
                break;

            case "SubagentStart":
            {
                var type = AgentJson.Str(p, "agent_type") ?? "agent";
                var step = new AgentStep(Guid.NewGuid(), now, AgentStepKind.Task, $"Subagent: {type}", null, null);
                Upsert(s => s.Steps.Add(step));
                break;
            }

            case "SubagentStop":
                Upsert();
                break;
        }
    }

    // ---- Permission / question

    void ProcessPermission(JsonObject p, Guid? requestId, DateTimeOffset now)
    {
        if (requestId is not { } rid) return;
        var sid = SessionId(p);
        var env = AgentJson.Obj(p, "pengu_env") ?? new JsonObject();
        Store.Upsert(sid, AgentJson.Str(p, "cwd") ?? AgentJson.Str(env, "cwd"),
                     AgentRawValues.ParseAgentKind(AgentJson.Str(env, "agent")) ?? AgentKind.Claude, Host(env), now);
        var tool = AgentJson.Str(p, "tool_name") ?? "Tool";
        var input = AgentJson.Obj(p, "tool_input") ?? new JsonObject();
        var suggestions = p["permission_suggestions"] as JsonArray;
        inputKeys[rid] = Key(sid, InputKey(tool, input));
        Store.AddPermission(new PermissionRequest(
            rid, sid, tool, Summary(tool, input), PrettyJson(input), BuildDiff(tool, input),
            suggestions is { Count: > 0 }, now));
    }

    void ProcessQuestion(JsonObject p, Guid? requestId, DateTimeOffset now)
    {
        if (requestId is not { } rid) return;
        var sid = SessionId(p);
        if (AskQuestion.Parse(AgentJson.Obj(p, "tool_input") ?? new JsonObject()) is not { } parsed)
        {
            Store.Responder?.Release(rid);   // malformed: the agent asks in the terminal
            return;
        }
        var env = AgentJson.Obj(p, "pengu_env") ?? new JsonObject();
        Store.Upsert(sid, AgentJson.Str(p, "cwd") ?? AgentJson.Str(env, "cwd"),
                     AgentRawValues.ParseAgentKind(AgentJson.Str(env, "agent")) ?? AgentKind.Claude, Host(env), now);
        Store.AddQuestion(parsed.Request(rid, sid, now));
    }

    // ---- Stale dismissal

    static string Key(string sid, string k) => sid + "\u0001" + k;

    /// <summary>PostToolUse for the same tool+input means the terminal (or another approver) handled it.</summary>
    void DismissStale(string sid, string k)
    {
        var full = Key(sid, k);
        foreach (var p in Store.PendingPermissions.ToList())
            if (p.SessionId == sid && inputKeys.TryGetValue(p.Id, out var have) && have == full) Drop(p.Id);
    }

    /// <summary>Stop / UserPromptSubmit / SessionEnd: nothing for this session can still be waiting.</summary>
    void DismissPending(string sid)
    {
        foreach (var p in Store.PendingPermissions.Where(x => x.SessionId == sid).ToList()) Drop(p.Id);
        foreach (var q in Store.PendingQuestions.Where(x => x.SessionId == sid).ToList()) Drop(q.Id);
    }

    void Drop(Guid id)
    {
        inputKeys.Remove(id);
        Store.Responder?.Release(id);
        Store.RemovePending(id);
    }

    // ---- Step building

    static string SessionId(JsonObject p) => AgentJson.Str(p, "session_id") ?? AgentJson.Str(p, "conversation_id") ?? "unknown";

    public static SessionHost Host(JsonObject env)
    {
        string? S(string k) => AgentJson.Str(env, k) is { Length: > 0 } v ? v : null;
        static long? L(JsonNode? n) => n is JsonValue v && v.TryGetValue<long>(out var x) ? x : null;
        return new SessionHost(S("bundle_id"), S("term_program"), S("term_session_id"), S("iterm_session_id"), S("tty"),
                               L(env["window_handle"]), L(env["window_pid"]) is long p ? (int)p : null, S("window_process"), S("wt_session"));
    }

    /// <summary>Which tool kinds make the pet type (edits and shell runs); everything else only counts as activity.</summary>
    public static ToolKind ToolKindOf(AgentStepKind k) => k switch
    {
        AgentStepKind.Edit or AgentStepKind.Write => ToolKind.Edit,
        AgentStepKind.Run => ToolKind.Run,
        _ => ToolKind.Other,
    };

    public AgentStep MakeStep(string tool, JsonObject input, DateTimeOffset now)
    {
        var file = AgentJson.Str(input, "file_path") ?? AgentJson.Str(input, "path") ?? AgentJson.Str(input, "notebook_path");
        var bn = file == null ? null : AgentJson.LastPathComponent(file);
        AgentStep Step(AgentStepKind kind, string title, string? detail = null, FileDiff? diff = null) =>
            new(Guid.NewGuid(), now, kind, title, detail, diff);

        switch (tool)
        {
            case "Read":
                return Step(AgentStepKind.Read, $"Read {bn ?? "file"}", file);
            case "LS":
                return Step(AgentStepKind.Read, $"List {bn ?? "directory"}", file);
            case "Edit" or "MultiEdit":
            {
                var d = BuildDiff(tool, input);
                return Step(AgentStepKind.Edit, $"Edit {bn ?? "file"}" + Counts(d), file, d);
            }
            case "NotebookEdit":
                return Step(AgentStepKind.Edit, $"Edit {bn ?? "notebook"}", file);
            case "Write":
            {
                var d = BuildDiff(tool, input);
                return Step(AgentStepKind.Write, $"Write {bn ?? "file"}" + Counts(d), file, d);
            }
            case "Bash":
            {
                var cmd = AgentJson.Str(input, "command") ?? "";
                return Step(AgentStepKind.Run, "Run " + OneLine(cmd, 60), cmd.Length == 0 ? null : cmd);
            }
            case "Grep":
                return Step(AgentStepKind.Search, "Search " + OneLine(AgentJson.Str(input, "pattern") ?? "", 50), AgentJson.Str(input, "path"));
            case "Glob":
                return Step(AgentStepKind.Search, "Find " + OneLine(AgentJson.Str(input, "pattern") ?? "", 50), AgentJson.Str(input, "path"));
            case "WebFetch":
            {
                var url = AgentJson.Str(input, "url") ?? "";
                return Step(AgentStepKind.Web, "Fetch " + (UrlHost(url) ?? OneLine(url, 50)), url);
            }
            case "WebSearch":
                return Step(AgentStepKind.Web, "Search web: " + OneLine(AgentJson.Str(input, "query") ?? "", 50));
            case "Task" or "Agent":
            {
                var d = AgentJson.Str(input, "description") ?? AgentJson.Str(input, "subagent_type") ?? "";
                return Step(AgentStepKind.Task, "Agent" + (d.Length == 0 ? "" : ": " + OneLine(d, 50)), AgentJson.Str(input, "prompt"));
            }
            case "TodoWrite":
                return Step(AgentStepKind.Task, "Update tasks");
            default:
                if (tool.StartsWith("mcp__", StringComparison.Ordinal))
                {
                    var rest = tool[5..];
                    var parts = rest.Split("__");
                    var title = parts.Length >= 2 ? $"{parts[0]} · {string.Join("__", parts.Skip(1))}" : rest;
                    return Step(AgentStepKind.Other, title);
                }
                return Step(AgentStepKind.Other, tool);
        }
    }

    /// <summary>Swift `URL(string:)?.host`.</summary>
    static string? UrlHost(string url)
    {
        if (!url.Contains("://") || !Uri.TryCreate(url, UriKind.Absolute, out var u)) return null;
        return u.Host.Length == 0 ? null : u.Host;
    }

    static string Counts(FileDiff? d) => d == null ? "" : d.IsNewFile ? $" +{d.Added}" : $" +{d.Added} -{d.Removed}";

    public static FileDiff? BuildDiff(string tool, JsonObject input)
    {
        switch (tool)
        {
            case "Edit":
            {
                if (AgentJson.Str(input, "old_string") is not { } old || AgentJson.Str(input, "new_string") is not { } @new
                    || AgentJson.Str(input, "file_path") is not { } path || !(old.Length > 0 || @new.Length > 0)) return null;
                var d = DiffEngine.FromEdit(old, @new, path);
                return d.Added > 0 || d.Removed > 0 ? d : null;
            }
            case "MultiEdit":
            {
                if (AgentJson.Str(input, "file_path") is not { } path || AgentJson.ObjArray(input["edits"]) is not { Count: > 0 } edits) return null;
                int added = 0, removed = 0;
                var hunks = new List<DiffHunk>();
                bool large = false;
                foreach (var e in edits)
                {
                    if (AgentJson.Str(e, "old_string") is not { } old || AgentJson.Str(e, "new_string") is not { } @new) continue;
                    var d = DiffEngine.FromEdit(old, @new, path);
                    added += d.Added; removed += d.Removed; hunks.AddRange(d.Hunks); large = large || d.TooLarge;
                }
                if (!(added > 0 || removed > 0)) return null;
                return new FileDiff(path, added, removed, hunks, large, false);
            }
            case "Write":
            {
                if (AgentJson.Str(input, "file_path") is not { } path || AgentJson.Str(input, "content") is not { Length: > 0 } c) return null;
                var d = DiffEngine.FromNew(c, path);
                return d.Added > 0 || d.Removed > 0 ? d : null;
            }
            default:
                return null;
        }
    }

    public static string Summary(string tool, JsonObject input)
    {
        foreach (var k in new[] { "command", "file_path", "path", "notebook_path", "url", "query", "pattern", "description" })
            if (AgentJson.Str(input, k) is { Length: > 0 } s) return OneLine(s, 200);
        return tool;
    }

    /// <summary>Pretty (Swift-style) JSON of the tool input, at most 4000 characters; null for an empty input.</summary>
    public static string? PrettyJson(JsonObject input)
    {
        if (input.Count == 0) return null;
        var s = AgentJson.Pretty(input);
        var cut = AgentJson.PrefixChars(s, 4000, out var more);
        return more ? cut + "…" : s;
    }

    /// <summary>"tool|canonical input" (sorted keys), the stale-dismissal key.</summary>
    public static string InputKey(string tool, JsonObject input) => tool + "|" + AgentJson.Compact(input);

    static readonly char[] NewlineChars = ['\n', '\r', '\u000B', '\u000C', '\u0085', (char)0x2028, (char)0x2029, '\t'];

    public static string OneLine(string text, int limit)
    {
        var parts = new List<string>();
        foreach (var piece in text.Split(NewlineChars, StringSplitOptions.RemoveEmptyEntries))
            parts.Add(piece);
        var c = string.Join(" ", string.Join(" ", parts).Split(' ', StringSplitOptions.RemoveEmptyEntries));
        var cut = AgentJson.PrefixChars(c, limit, out var more);
        return more ? cut + "…" : c;
    }
}
