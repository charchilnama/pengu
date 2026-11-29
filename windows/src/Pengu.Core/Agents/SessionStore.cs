namespace Pengu.Core;

// Port of Sources/Pengu/Agents/SessionStore.swift (adapted from Coucou, MIT): live agent sessions and pending approvals.
// The card UI observes it (`Changed`); the router writes to it. A normal class, not a singleton: the app owns one instance.
// Not thread-safe: call it from one thread (the UI / main thread), like the Swift @MainActor class.
//
// Platform seams (Swift: Timer, NotificationCenter, RecapRecorder, PenguLog, TerminalJump):
//  - the 30 s prune timer is the host's job: call Prune() every PruneInterval;
//  - penguAgentAttention notification  -> `Attention` event;  ReactionTrigger.post() -> `ReactionPosted` event;
//  - RecapRecorder.notePermission      -> `PermissionNoted` callback;  PenguLog.write -> `Log` callback;
//  - TerminalJump.jump                 -> `JumpToTerminalHandler` callback.
public sealed class SessionStore
{
    public const int MaxSessions = 20;
    public const int MaxSteps = 200;
    /// <summary>Seconds a finished / failed session lingers before it is dropped.</summary>
    public const double FinishedLinger = 600;
    /// <summary>The host should call <see cref="Prune()"/> this often (the Swift store ran a repeating Timer).</summary>
    public static readonly TimeSpan PruneInterval = TimeSpan.FromSeconds(30);

    readonly List<AgentSession> sessions = [];
    readonly List<PermissionRequest> pendingPermissions = [];
    readonly List<QuestionRequest> pendingQuestions = [];
    readonly Dictionary<string, DateTimeOffset> finishedAt = [];
    readonly Func<DateTimeOffset> clock;

    public SessionStore(Func<DateTimeOffset>? clock = null) => this.clock = clock ?? (() => DateTimeOffset.UtcNow);

    /// <summary>Newest update first.</summary>
    public IReadOnlyList<AgentSession> Sessions => sessions;
    public IReadOnlyList<PermissionRequest> PendingPermissions => pendingPermissions;
    public IReadOnlyList<QuestionRequest> PendingQuestions => pendingQuestions;

    /// <summary>Transport to answer waiting helpers. Set by the app at startup.</summary>
    public IHookResponder? Responder { get; set; }

    /// <summary>Raised after every change to sessions / pendingPermissions / pendingQuestions (Swift objectWillChange).</summary>
    public event Action? Changed;
    /// <summary>Swift `.penguAgentAttention` notification: something needs the user's attention (waitingPermission / waitingAnswer)
    /// or a session finished / errored.</summary>
    public event Action<SessionPhase>? Attention;
    /// <summary>Automatic reactions (Swift ReactionTrigger.post()); the store only posts Denied.</summary>
    public event Action<ReactionTrigger>? ReactionPosted;
    /// <summary>Recap hook: a decision was made by a click (decision, session id).</summary>
    public Action<PermissionDecision, string?>? PermissionNoted { get; set; }
    public Action<string>? Log { get; set; }
    /// <summary>"Jump to terminal": the Windows terminal jumper.</summary>
    public Action<SessionHost>? JumpToTerminalHandler { get; set; }

    void Notify() => Changed?.Invoke();

    // ---- Derived

    /// <summary>waitingPermission &gt; waitingAnswer &gt; error &gt; working/thinking &gt; finished &gt; idle.</summary>
    public SessionPhase OverallPhase
    {
        get
        {
            if (pendingPermissions.Count > 0) return SessionPhase.WaitingPermission;
            if (pendingQuestions.Count > 0) return SessionPhase.WaitingAnswer;
            bool Has(SessionPhase p) => sessions.Any(s => s.Phase == p);
            if (Has(SessionPhase.WaitingPermission)) return SessionPhase.WaitingPermission;
            if (Has(SessionPhase.WaitingAnswer)) return SessionPhase.WaitingAnswer;
            if (Has(SessionPhase.Error)) return SessionPhase.Error;
            if (Has(SessionPhase.Working)) return SessionPhase.Working;
            if (Has(SessionPhase.Thinking)) return SessionPhase.Thinking;
            if (Has(SessionPhase.Finished)) return SessionPhase.Finished;
            return SessionPhase.Idle;
        }
    }

    /// <summary>The steady mood the pet shows for the current state (Swift PetController.refreshSteadyMood):
    /// anything pending = NeedsYou; working / thinking = Working; else Quiet.</summary>
    public AgentMood SteadyMood
    {
        get
        {
            if (pendingPermissions.Count > 0 || pendingQuestions.Count > 0) return AgentMood.NeedsYou;
            return OverallPhase is SessionPhase.Working or SessionPhase.Thinking ? AgentMood.Working : AgentMood.Quiet;
        }
    }

    /// <summary>The one-shot mood for an attention notification (Swift PetController.attention): permission / question =
    /// NeedsYou, finished = Finished, error = Error, others none.</summary>
    public static AgentMood? MoodForAttention(SessionPhase phase) => phase switch
    {
        SessionPhase.WaitingPermission or SessionPhase.WaitingAnswer => AgentMood.NeedsYou,
        SessionPhase.Finished => AgentMood.Finished,
        SessionPhase.Error => AgentMood.Error,
        _ => null,
    };

    public AgentSession? Session(string id) => sessions.FirstOrDefault(s => s.Id == id);

    // ---- UI actions

    public void Decide(Guid id, PermissionDecision d)
    {
        Log?.Invoke($"permission {Short(id)}: {d.RawValue()} (user click)");
        var p = pendingPermissions.FirstOrDefault(x => x.Id == id);
        if (p == null) return;
        PermissionNoted?.Invoke(d, p.SessionId);
        Responder?.RespondPermission(id, d);
        RemovePending(id);
        if (d == PermissionDecision.Deny) ReactionPosted?.Invoke(new ReactionTrigger.Denied());   // automatic reactions
    }

    /// <summary>`answers`: question text -> label(s) joined by ", " (see AskQuestion.TransportAnswers).</summary>
    public void Answer(Guid id, IReadOnlyDictionary<string, string> answers)
    {
        if (!pendingQuestions.Any(q => q.Id == id)) return;
        Responder?.RespondQuestion(id, answers);
        RemovePending(id);
    }

    /// <summary>"Reply in terminal": the helper exits without a decision and the agent asks itself.</summary>
    public void ReplyInTerminal(Guid id)
    {
        if (!pendingPermissions.Any(p => p.Id == id) && !pendingQuestions.Any(q => q.Id == id)) return;
        Responder?.Release(id);
        RemovePending(id);
    }

    public void DismissFinished(string sessionId)
    {
        if (Session(sessionId) is not { } s || (s.Phase != SessionPhase.Finished && s.Phase != SessionPhase.Error)) return;
        RemoveSession(sessionId);
    }

    public void JumpToTerminal(string sessionId)
    {
        if (Session(sessionId) is not { } s) return;
        JumpToTerminalHandler?.Invoke(s.Host);
    }

    // ---- Router API

    /// <summary>Creates the session if needed, applies `body`, bumps updatedAt, keeps order/cap. Returns a copy of the result.</summary>
    public AgentSession Upsert(string sessionId, string? cwd, AgentKind? agent, SessionHost? host, DateTimeOffset? now = null,
                               Action<AgentSession>? body = null)
    {
        var t = now ?? clock();
        int idx = sessions.FindIndex(x => x.Id == sessionId);
        AgentSession s;
        if (idx >= 0) s = sessions[idx].Clone();
        else
        {
            var c = cwd ?? "";
            s = new AgentSession
            {
                Id = sessionId, Agent = agent ?? AgentKind.Claude, Project = ProjectFrom(c), Cwd = c,
                Phase = SessionPhase.Idle, Steps = [], LastPrompt = null, FinalMessage = null,
                StartedAt = t, UpdatedAt = t, Host = host ?? new SessionHost(),
            };
        }
        if (!string.IsNullOrEmpty(cwd) && cwd != s.Cwd) { s.Cwd = cwd; s.Project = ProjectFrom(cwd); }
        if (agent is { } a) s.Agent = a;
        if (host != null) s.Host = Merged(s.Host, host);
        var before = s.Phase;
        body?.Invoke(s);
        s.UpdatedAt = t;
        if (s.Steps.Count > MaxSteps) s.Steps.RemoveRange(0, s.Steps.Count - MaxSteps);
        if (s.Phase is SessionPhase.Finished or SessionPhase.Error)
        {
            if (!finishedAt.ContainsKey(s.Id) || before != s.Phase) finishedAt[s.Id] = t;
        }
        else finishedAt.Remove(s.Id);
        idx = sessions.FindIndex(x => x.Id == sessionId);
        if (idx >= 0) sessions[idx] = s; else sessions.Add(s);
        Reorder();
        Prune(t);
        Notify();
        return s;
    }

    public void RemoveSession(string id)
    {
        sessions.RemoveAll(s => s.Id == id);
        finishedAt.Remove(id);
        Notify();
    }

    public void AddPermission(PermissionRequest p)
    {
        pendingPermissions.Add(p);
        SetWaiting(p.SessionId, SessionPhase.WaitingPermission);
        Post(SessionPhase.WaitingPermission);
        Notify();
    }

    public void AddQuestion(QuestionRequest q)
    {
        pendingQuestions.Add(q);
        SetWaiting(q.SessionId, SessionPhase.WaitingAnswer);
        Post(SessionPhase.WaitingAnswer);
        Notify();
    }

    /// <summary>Removes a pending permission/question without answering (caller releases if needed). Returns its session id.</summary>
    public string? RemovePending(Guid id)
    {
        string? sid = null;
        int i = pendingPermissions.FindIndex(p => p.Id == id);
        if (i >= 0) { sid = pendingPermissions[i].SessionId; pendingPermissions.RemoveAt(i); }
        else
        {
            i = pendingQuestions.FindIndex(q => q.Id == id);
            if (i >= 0) { sid = pendingQuestions[i].SessionId; pendingQuestions.RemoveAt(i); }
        }
        if (sid != null) ClearWaiting(sid);
        Notify();
        return sid;
    }

    /// <summary>Posts the attention notification.</summary>
    public void Post(SessionPhase phase) => Attention?.Invoke(phase);

    /// <summary>Drops finished sessions older than 10 min and enforces the cap.</summary>
    public void Prune(DateTimeOffset? now = null)
    {
        var t = now ?? clock();
        foreach (var (id, at) in finishedAt.ToList())
            if ((t - at).TotalSeconds > FinishedLinger) RemoveSession(id);
        while (sessions.Count > MaxSessions)
        {
            // Oldest finished first, else the oldest overall (sessions are newest-first).
            int i = sessions.FindLastIndex(s => s.Phase is SessionPhase.Finished or SessionPhase.Error);
            if (i >= 0) { finishedAt.Remove(sessions[i].Id); sessions.RemoveAt(i); }
            else { finishedAt.Remove(sessions[^1].Id); sessions.RemoveAt(sessions.Count - 1); }
        }
    }

    // ---- Helpers

    void Reorder()
    {
        var sorted = sessions.OrderByDescending(s => s.UpdatedAt).ToList();   // stable
        sessions.Clear();
        sessions.AddRange(sorted);
    }

    void SetWaiting(string sid, SessionPhase phase) => Upsert(sid, null, null, null, null, s => s.Phase = phase);

    /// <summary>After a pending item is gone, a waiting session goes back to working unless something else is pending.</summary>
    void ClearWaiting(string sid)
    {
        if (Session(sid) is not { } s || (s.Phase != SessionPhase.WaitingPermission && s.Phase != SessionPhase.WaitingAnswer)) return;
        SessionPhase? next =
            pendingPermissions.Any(p => p.SessionId == sid) ? SessionPhase.WaitingPermission :
            pendingQuestions.Any(q => q.SessionId == sid) ? SessionPhase.WaitingAnswer : null;
        Upsert(sid, null, null, null, null, x => x.Phase = next ?? SessionPhase.Working);
    }

    /// <summary>Project name from a cwd: its last path segment (both separators, so POSIX and Windows paths work);
    /// "Session" for an empty cwd or a root.</summary>
    public static string ProjectFrom(string cwd)
    {
        var n = AgentJson.LastPathComponent(cwd);
        // "/" (POSIX root) and "C:" (Windows drive root) are not project names.
        bool driveRoot = n.Length == 2 && n[1] == ':' && char.IsAsciiLetter(n[0]);
        return cwd.Length == 0 || n.Length == 0 || n == "/" || driveRoot ? "Session" : n;
    }

    static SessionHost Merged(SessionHost a, SessionHost b) =>
        new(b.BundleId ?? a.BundleId, b.TermProgram ?? a.TermProgram, b.TermSessionId ?? a.TermSessionId,
            b.ItermSessionId ?? a.ItermSessionId, b.Tty ?? a.Tty,
            b.WindowHandle ?? a.WindowHandle, b.WindowPid ?? a.WindowPid, b.WindowProcess ?? a.WindowProcess, b.WtSession ?? a.WtSession);

    static string Short(Guid id) => id.ToString().ToUpperInvariant()[..8];
}
