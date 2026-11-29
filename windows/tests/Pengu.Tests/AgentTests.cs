using System.Text.Json.Nodes;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

// Ports of Tests/AgentRouterTests.swift (router, store, AskQuestion), Tests/CodexRouterTests.swift and the adapter parts of
// Tests/CodexTests.swift + Tests/AntigravityTests.swift (fixtures hand-written from the agents' hook docs), plus DiffEngine,
// Windows cwd and mood tests. The Swift TerminalTarget / installer tests belong to files that are not ported here.

sealed class MockResponder : IHookResponder
{
    public List<(Guid, PermissionDecision)> Permissions = [];
    public List<(Guid, IReadOnlyDictionary<string, string>)> Questions = [];
    public List<Guid> Released = [];
    public void RespondPermission(Guid requestId, PermissionDecision decision) => Permissions.Add((requestId, decision));
    public void RespondQuestion(Guid requestId, IReadOnlyDictionary<string, string> answers) => Questions.Add((requestId, answers));
    public void Release(Guid requestId) => Released.Add(requestId);
    public bool IsWaiting(Guid requestId) => true;
}

/// <summary>A store + router + responder + the events they raise.</summary>
sealed class Rig
{
    public const string Env = "\"pengu_env\":{\"term_program\":\"iTerm.app\",\"iterm_session_id\":\"w0t1p0:ABC-123\",\"bundle_id\":\"com.googlecode.iterm2\",\"cwd\":\"/Users/x/proj/app\",\"tty\":\"/dev/ttys004\",\"agent\":\"claude\"}";
    public const string S = "\"session_id\":\"s1\",\"cwd\":\"/Users/x/proj/app\"";

    public readonly SessionStore Store = new();
    public readonly AgentEventRouter Router;
    public readonly MockResponder Resp = new();
    public readonly List<string> Seen = [];
    public readonly List<ReactionTrigger> Reactions = [];
    public int Changes;
    public string EnvJson = Env;
    public static readonly DateTimeOffset T0 = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);

    public Rig()
    {
        Router = new AgentEventRouter(Store);
        Store.Responder = Resp;
        Store.Attention += p => Seen.Add(p.RawValue());
        Store.Changed += () => Changes++;
        Store.ReactionPosted += Reactions.Add;
        Router.ReactionPosted += Reactions.Add;
    }

    public static JsonObject J(string s) => (JsonObject)JsonNode.Parse(s)!;

    public void Ev(string body, DateTimeOffset? at = null) =>
        Router.Handle(new HookMessage(HookMessageKind.Event, J("{" + body + "," + EnvJson + "}"), null, at ?? T0));

    public Guid Perm(string body, DateTimeOffset? at = null)
    {
        var id = Guid.NewGuid();
        Router.Handle(new HookMessage(HookMessageKind.Permission, J("{" + body + "," + EnvJson + "}"), id, at ?? T0));
        return id;
    }

    public Guid Question(string fullPayload)
    {
        var id = Guid.NewGuid();
        Router.Handle(new HookMessage(HookMessageKind.Question, J(fullPayload), id, T0));
        return id;
    }
}

public class AgentRouterTests
{
    static string Pre(string tool, string input, string id = "t1") => "\"session_id\":\"s1\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"" + tool + "\",\"tool_use_id\":\"" + id + "\",\"tool_input\":" + input;

    [Fact]
    public void SessionStartCreatesSessionWithProjectAndHost()
    {
        var r = new Rig();
        r.Ev($$"""{{Rig.S}},"hook_event_name":"SessionStart","source":"startup" """.Trim());
        Assert.Single(r.Store.Sessions);
        var s = r.Store.Sessions[0];
        Assert.Equal("app", s.Project);
        Assert.Equal("com.googlecode.iterm2", s.Host.BundleId);
        Assert.Equal("w0t1p0:ABC-123", s.Host.ItermSessionId);
        Assert.Equal("/dev/ttys004", s.Host.Tty);
        Assert.Equal(AgentKind.Claude, s.Agent);
        Assert.Equal(SessionPhase.Idle, r.Store.OverallPhase);
        Assert.True(r.Changes > 0);
    }

    [Fact]
    public void PromptEditPostAndNotificationFlow()
    {
        var r = new Rig();
        r.Ev(Rig.S + ",\"hook_event_name\":\"SessionStart\"");
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"Fix the **login** bug\"");
        Assert.Equal(SessionPhase.Working, r.Store.Sessions[0].Phase);
        Assert.Equal("Fix the login bug", r.Store.Sessions[0].LastPrompt);

        const string edit = "\"tool_name\":\"Edit\",\"tool_use_id\":\"t1\",\"tool_input\":{\"file_path\":\"/Users/x/proj/app/App.swift\",\"old_string\":\"a\\nb\\nc\",\"new_string\":\"a\\nB\\nc\\nd\"}";
        r.Ev(Rig.S + ",\"hook_event_name\":\"PreToolUse\"," + edit);
        var st = r.Store.Sessions[0].Steps;
        Assert.Single(st);
        Assert.Equal(AgentStepKind.Edit, st[0].Kind);
        Assert.Equal("Edit App.swift +2 -1", st[0].Title);
        Assert.Equal(2, st[0].Diff!.Added);
        Assert.Equal(1, st[0].Diff!.Removed);

        r.Ev(Rig.S + ",\"hook_event_name\":\"PostToolUse\"," + edit + ",\"tool_response\":{}");
        Assert.Single(r.Store.Sessions[0].Steps);   // same tool_use_id: no duplicate

        r.Ev(Rig.S + ",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Read\",\"tool_use_id\":\"t9\",\"tool_input\":{\"file_path\":\"/p/README.md\"}");
        Assert.Equal("Read README.md", r.Store.Sessions[0].Steps[^1].Title);
        Assert.Equal(AgentStepKind.Read, r.Store.Sessions[0].Steps[^1].Kind);

        r.Ev(Rig.S + ",\"hook_event_name\":\"Notification\",\"notification_type\":\"elicitation_dialog\",\"message\":\"?\"");
        Assert.Equal(SessionPhase.Thinking, r.Store.Sessions[0].Phase);
        r.Ev(Rig.S + ",\"hook_event_name\":\"Notification\",\"notification_type\":\"idle_prompt\"");
        Assert.Equal(SessionPhase.Idle, r.Store.Sessions[0].Phase);
        r.Ev(Rig.S + ",\"hook_event_name\":\"PostToolUseFailure\",\"tool_name\":\"Bash\",\"tool_use_id\":\"t5\",\"tool_input\":{\"command\":\"false\"},\"error\":\"Command exited with 1\"");
        Assert.StartsWith("Failed:", r.Store.Sessions[0].Steps[^1].Title);
        Assert.Equal(SessionPhase.Working, r.Store.Sessions[0].Phase);

        r.Ev(Rig.S + ",\"hook_event_name\":\"Stop\",\"last_assistant_message\":\"All done.\"");
        Assert.Equal(SessionPhase.Finished, r.Store.Sessions[0].Phase);
        Assert.Equal("All done.", r.Store.Sessions[0].FinalMessage);
        Assert.Equal(SessionPhase.Finished, r.Store.OverallPhase);
        Assert.Equal(["finished"], r.Seen);
        r.Ev(Rig.S + ",\"hook_event_name\":\"Notification\",\"notification_type\":\"idle_prompt\"");
        Assert.Equal(SessionPhase.Finished, r.Store.Sessions[0].Phase);   // idle_prompt does not clear finished
        r.Ev(Rig.S + ",\"hook_event_name\":\"StopFailure\",\"error\":\"rate_limit\"");
        Assert.Equal(SessionPhase.Error, r.Store.Sessions[0].Phase);
        Assert.Equal(SessionPhase.Error, r.Store.OverallPhase);
        Assert.Equal("error", r.Seen[^1]);
        Assert.Equal("Error: rate_limit", r.Store.Sessions[0].Steps[^1].Title);
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"again\"");
        Assert.Equal(SessionPhase.Working, r.Store.Sessions[0].Phase);
        Assert.Null(r.Store.Sessions[0].FinalMessage);
        r.Ev(Rig.S + ",\"hook_event_name\":\"SubagentStart\",\"agent_type\":\"Explore\"");
        Assert.Equal("Subagent: Explore", r.Store.Sessions[0].Steps[^1].Title);
        r.Ev(Rig.S + ",\"hook_event_name\":\"SessionEnd\",\"reason\":\"clear\"");
        Assert.Empty(r.Store.Sessions);
    }

    [Theory]
    [InlineData("Bash", """{"command":"npm test"}""", AgentStepKind.Run, "Run npm test")]
    [InlineData("Write", """{"file_path":"/a/new.txt","content":"l1\nl2\nl3\n"}""", AgentStepKind.Write, "Write new.txt +3")]
    [InlineData("Grep", """{"pattern":"TODO"}""", AgentStepKind.Search, "Search TODO")]
    [InlineData("Glob", """{"pattern":"**/*.swift"}""", AgentStepKind.Search, "Find **/*.swift")]
    [InlineData("WebFetch", """{"url":"https://example.com/a"}""", AgentStepKind.Web, "Fetch example.com")]
    [InlineData("WebFetch", """{"url":"not a url at all"}""", AgentStepKind.Web, "Fetch not a url at all")]
    [InlineData("WebSearch", """{"query":"swift actors"}""", AgentStepKind.Web, "Search web: swift actors")]
    [InlineData("Task", """{"description":"Explore repo"}""", AgentStepKind.Task, "Agent: Explore repo")]
    [InlineData("Agent", """{}""", AgentStepKind.Task, "Agent")]
    [InlineData("TodoWrite", """{"todos":[]}""", AgentStepKind.Task, "Update tasks")]
    [InlineData("mcp__github__list_prs", "{}", AgentStepKind.Other, "github \u00B7 list_prs")]
    [InlineData("mcp__a__b__c", "{}", AgentStepKind.Other, "a \u00B7 b__c")]
    [InlineData("mcp__solo", "{}", AgentStepKind.Other, "solo")]
    [InlineData("Whatever", "{}", AgentStepKind.Other, "Whatever")]
    [InlineData("Read", """{"file_path":"C:\\Users\\x\\proj\\README.md"}""", AgentStepKind.Read, "Read README.md")]
    [InlineData("LS", """{"path":"/a/b/"}""", AgentStepKind.Read, "List b")]
    [InlineData("LS", "{}", AgentStepKind.Read, "List directory")]
    [InlineData("NotebookEdit", """{"notebook_path":"/n/x.ipynb"}""", AgentStepKind.Edit, "Edit x.ipynb")]
    [InlineData("MultiEdit", """{"file_path":"/a/b.swift","edits":[{"old_string":"x","new_string":"y"},{"old_string":"p","new_string":"q\nr"}]}""", AgentStepKind.Edit, "Edit b.swift +3 -2")]
    public void MakeStepTitles(string tool, string input, AgentStepKind kind, string title)
    {
        var s = new AgentEventRouter(new SessionStore()).MakeStep(tool, Rig.J(input), Rig.T0);
        Assert.Equal(kind, s.Kind);
        Assert.Equal(title, s.Title);
    }

    [Fact]
    public void LongBashTitleIsTruncated()
    {
        var s = new AgentEventRouter(new SessionStore()).MakeStep("Bash", Rig.J("{\"command\":\"" + new string('x', 100) + "\"}"), Rig.T0);
        Assert.Equal(4 + 60 + 1, s.Title.Length);
        Assert.EndsWith("\u2026", s.Title);
    }

    [Fact]
    public void PermissionQueuedDecidedAndFifo()
    {
        var r = new Rig();
        const string pbody = "\"session_id\":\"s2\",\"cwd\":\"/w/p\",\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf build\",\"description\":\"clean\"},\"permission_suggestions\":[{\"type\":\"addRules\"}]";
        var pid = r.Perm(pbody);
        Assert.Single(r.Store.PendingPermissions);
        var pr = r.Store.PendingPermissions[0];
        Assert.Equal(pid, pr.Id);
        Assert.Equal("Bash", pr.Tool);
        Assert.Equal("rm -rf build", pr.Summary);
        Assert.True(pr.CanAlways);
        Assert.Null(pr.Diff);
        Assert.Contains("clean", pr.Detail);
        Assert.Equal(SessionPhase.WaitingPermission, r.Store.Session("s2")!.Phase);
        Assert.Equal(SessionPhase.WaitingPermission, r.Store.OverallPhase);
        Assert.Equal("waitingPermission", r.Seen[^1]);

        r.Store.Decide(pid, PermissionDecision.Allow);
        Assert.Equal((pid, PermissionDecision.Allow), r.Resp.Permissions[0]);
        Assert.Empty(r.Store.PendingPermissions);
        Assert.Equal(SessionPhase.Working, r.Store.Session("s2")!.Phase);
        Assert.DoesNotContain(r.Reactions, t => t is ReactionTrigger.Denied);

        var eid = r.Perm("""
            "session_id":"s2","cwd":"/w/p","tool_name":"Edit","tool_input":{"file_path":"/w/p/a.swift","old_string":"1","new_string":"2"}
            """);
        Assert.Equal(1, r.Store.PendingPermissions[0].Diff!.Added);
        Assert.False(r.Store.PendingPermissions[0].CanAlways);
        r.Store.Decide(eid, PermissionDecision.Deny);
        Assert.Equal(PermissionDecision.Deny, r.Resp.Permissions[^1].Item2);
        Assert.Contains(r.Reactions, t => t is ReactionTrigger.Denied);

        // deciding something that is not pending does nothing
        int n = r.Resp.Permissions.Count;
        r.Store.Decide(eid, PermissionDecision.Allow);
        Assert.Equal(n, r.Resp.Permissions.Count);

        // always passes through as Always
        var alw = r.Perm(pbody);
        r.Store.Decide(alw, PermissionDecision.Always);
        Assert.Equal(PermissionDecision.Always, r.Resp.Permissions[^1].Item2);

        // FIFO
        var a = r.Perm(pbody);
        var b = r.Perm(pbody.Replace("rm -rf build", "ls"));
        Assert.Equal([a, b], r.Store.PendingPermissions.Select(p => p.Id).ToArray());
    }

    [Fact]
    public void StaleDismissalStopAbandonAndReplyInTerminal()
    {
        var r = new Rig();
        const string pbody = "\"session_id\":\"s2\",\"cwd\":\"/w/p\",\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf build\",\"description\":\"clean\"}";
        var a = r.Perm(pbody);
        var b = r.Perm(pbody.Replace("rm -rf build", "ls"));
        // PostToolUse with matching tool+input (keys in another order) dismisses only that card
        r.Ev("\"session_id\":\"s2\",\"cwd\":\"/w/p\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\",\"tool_use_id\":\"z\",\"tool_input\":{\"description\":\"clean\",\"command\":\"rm -rf build\"}");
        Assert.Equal([b], r.Store.PendingPermissions.Select(p => p.Id).ToArray());
        Assert.Contains(a, r.Resp.Released);
        // a PostToolUse from ANOTHER session with the same input does not
        r.Ev("\"session_id\":\"other\",\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"Bash\",\"tool_use_id\":\"z2\",\"tool_input\":{\"command\":\"ls\",\"description\":\"clean\"}");
        Assert.Single(r.Store.PendingPermissions);
        // Stop dismisses the rest
        r.Ev("\"session_id\":\"s2\",\"hook_event_name\":\"Stop\"");
        Assert.Empty(r.Store.PendingPermissions);
        Assert.Contains(b, r.Resp.Released);

        // abandoned (the helper disconnected / server timed out)
        var c = r.Perm(pbody);
        r.Router.RequestAbandoned(c);
        Assert.Empty(r.Store.PendingPermissions);
        Assert.NotEqual(SessionPhase.WaitingPermission, r.Store.Session("s2")!.Phase);

        // replyInTerminal
        var d = r.Perm(pbody);
        r.Store.ReplyInTerminal(d);
        Assert.Contains(d, r.Resp.Released);
        Assert.Empty(r.Store.PendingPermissions);
        // twice is a no-op
        int released = r.Resp.Released.Count;
        r.Store.ReplyInTerminal(d);
        Assert.Equal(released, r.Resp.Released.Count);
    }

    [Fact]
    public void PermissionWaitsKeepOtherPendingPhase()
    {
        var r = new Rig();
        const string body = "\"session_id\":\"s2\",\"cwd\":\"/w/p\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"a\"}";
        var p1 = r.Perm(body);
        var q = r.Question("""{"session_id":"s2","tool_input":{"questions":[{"question":"Q?","options":[{"label":"A"},{"label":"B"}]}]}}""");
        Assert.Equal(SessionPhase.WaitingAnswer, r.Store.Session("s2")!.Phase);   // the latest add wins
        r.Store.Decide(p1, PermissionDecision.Allow);
        Assert.Equal(SessionPhase.WaitingAnswer, r.Store.Session("s2")!.Phase);   // the question is still pending
        r.Store.Answer(q, new Dictionary<string, string> { ["Q?"] = "A" });
        Assert.Equal(SessionPhase.Working, r.Store.Session("s2")!.Phase);
    }

    [Fact]
    public void QuestionsQueuedAnsweredMalformedAndDismissed()
    {
        var r = new Rig();
        const string qin = """{"questions":[{"question":"Which DB?","header":"Database","multiSelect":false,"options":[{"label":"Postgres","description":"SQL"},{"label":"SQLite","description":""}]},{"question":"Features?","header":"F","multiSelect":true,"options":[{"label":"A","description":""},{"label":"B","description":""}]}]}""";
        var qid = r.Question("{\"session_id\":\"s3\",\"cwd\":\"/w/q\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"AskUserQuestion\",\"tool_input\":" + qin + "," + Rig.Env + "}");
        Assert.Single(r.Store.PendingQuestions);
        Assert.Equal(2, r.Store.PendingQuestions[0].Questions.Count);
        Assert.Equal("Database", r.Store.PendingQuestions[0].Questions[0].Header);
        Assert.Null(r.Store.PendingQuestions[0].Questions[0].Options[1].Description);
        Assert.Equal("SQL", r.Store.PendingQuestions[0].Questions[0].Options[0].Description);
        Assert.Equal(SessionPhase.WaitingAnswer, r.Store.OverallPhase);
        Assert.Equal("waitingAnswer", r.Seen[^1]);
        r.Store.Answer(qid, new Dictionary<string, string> { ["Which DB?"] = "Postgres", ["Features?"] = "A, B" });
        Assert.Equal("A, B", r.Resp.Questions[0].Item2["Features?"]);
        Assert.Empty(r.Store.PendingQuestions);

        var bad = r.Question("""{"session_id":"s3","tool_input":{"questions":[]}}""");
        Assert.Empty(r.Store.PendingQuestions);
        Assert.Contains(bad, r.Resp.Released);

        var q2 = r.Question("{\"session_id\":\"s3\",\"tool_input\":" + qin + "}");
        r.Ev("\"session_id\":\"s3\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"x\"");
        Assert.Empty(r.Store.PendingQuestions);
        Assert.Contains(q2, r.Resp.Released);

        // abandoned question
        var q3 = r.Question("{\"session_id\":\"s3\",\"tool_input\":" + qin + "}");
        r.Router.RequestAbandoned(q3);
        Assert.Empty(r.Store.PendingQuestions);
        // replyInTerminal on a question
        var q4 = r.Question("{\"session_id\":\"s3\",\"tool_input\":" + qin + "}");
        r.Store.ReplyInTerminal(q4);
        Assert.Contains(q4, r.Resp.Released);
        // a permission/question message without a request id is ignored
        r.Router.Handle(new HookMessage(HookMessageKind.Permission, Rig.J("{\"session_id\":\"zz\"}"), null, Rig.T0));
        Assert.Null(r.Store.Session("zz"));
    }

    [Fact]
    public void OrderingLingerAndCaps()
    {
        var r = new Rig();
        var t0 = Rig.T0;
        r.Ev("\"session_id\":\"a\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"", t0);
        r.Ev("\"session_id\":\"b\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"", t0.AddSeconds(1));
        Assert.Equal(["b", "a"], r.Store.Sessions.Select(s => s.Id).ToArray());
        r.Ev("\"session_id\":\"a\",\"hook_event_name\":\"Stop\"", t0.AddSeconds(2));
        Assert.Equal(["a", "b"], r.Store.Sessions.Select(s => s.Id).ToArray());
        r.Store.Prune(t0.AddSeconds(2 + 599));
        Assert.NotNull(r.Store.Session("a"));
        r.Store.Prune(t0.AddSeconds(2 + 601));
        Assert.Null(r.Store.Session("a"));
        Assert.NotNull(r.Store.Session("b"));

        for (int i = 0; i < 30; i++)
            r.Ev($"\"session_id\":\"c{i}\",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"", t0.AddSeconds(10 + i));
        Assert.Equal(20, r.Store.Sessions.Count);
        r.Store.DismissFinished("c29");
        Assert.NotNull(r.Store.Session("c29"));   // running: ignored
        r.Ev("\"session_id\":\"c29\",\"hook_event_name\":\"Stop\"", t0.AddSeconds(100));
        r.Store.DismissFinished("c29");
        Assert.Null(r.Store.Session("c29"));
    }

    [Fact]
    public void StepsCappedAtTwoHundredNewestLast()
    {
        var r = new Rig();
        for (int i = 0; i < 230; i++)
            r.Ev($"\"session_id\":\"z\",\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Read\",\"tool_use_id\":\"u{i}\",\"tool_input\":{{\"file_path\":\"/f{i}\"}}");
        Assert.Equal(200, r.Store.Sessions[0].Steps.Count);
        Assert.Equal("Read f229", r.Store.Sessions[0].Steps[^1].Title);
        r.Router.Handle(new HookMessage(HookMessageKind.StatusLine, Rig.J("{}"), null, Rig.T0));   // ignored
    }

    [Fact]
    public void InterruptAndSessionEnd()
    {
        var r = new Rig();
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"");
        r.Ev(Rig.S + ",\"hook_event_name\":\"PostToolUseFailure\",\"tool_name\":\"Bash\",\"tool_input\":{},\"error\":\"x\",\"is_interrupt\":true");
        Assert.Equal(SessionPhase.Idle, r.Store.Sessions[0].Phase);
        Assert.DoesNotContain(r.Reactions, t => t is ReactionTrigger.ToolFailed);
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"");
        r.Ev(Rig.S + ",\"hook_event_name\":\"Interrupt\"");
        Assert.Equal(SessionPhase.Idle, r.Store.Sessions[0].Phase);
        r.Ev(Rig.S + ",\"hook_event_name\":\"SubagentStop\"");
        r.Ev(Rig.S + ",\"hook_event_name\":\"SomethingNew\"");   // unknown events are ignored
        Assert.Single(r.Store.Sessions);
    }

    [Fact]
    public void ReactionTriggersPerEvent()
    {
        var r = new Rig();
        var t0 = Rig.T0;
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"", t0);
        Assert.IsType<ReactionTrigger.TurnStarted>(r.Reactions[^1]);
        r.Ev(Pre("Edit", """{"file_path":"/a/b.swift","old_string":"1","new_string":"2"}"""), t0.AddSeconds(1));
        Assert.Equal(new ReactionTrigger.ToolStarted(ToolKind.Edit), r.Reactions[^1]);
        r.Ev(Pre("Bash", """{"command":"ls"}""", "t2"), t0.AddSeconds(2));
        Assert.Equal(new ReactionTrigger.ToolStarted(ToolKind.Run), r.Reactions[^1]);
        r.Ev(Pre("Read", """{"file_path":"/x"}""", "t3"), t0.AddSeconds(3));
        Assert.Equal(new ReactionTrigger.ToolStarted(ToolKind.Other), r.Reactions[^1]);
        r.Ev(Rig.S + ",\"hook_event_name\":\"PostToolUseFailure\",\"tool_name\":\"Bash\",\"tool_input\":{},\"error\":\"x\"", t0.AddSeconds(4));
        Assert.IsType<ReactionTrigger.ToolFailed>(r.Reactions[^1]);
        r.Ev(Rig.S + ",\"hook_event_name\":\"Stop\"", t0.AddSeconds(200));
        Assert.Equal(new ReactionTrigger.TaskFinished(200), r.Reactions[^1]);
        // a Stop without a UserPromptSubmit/PreToolUse start has unknown duration
        r.Ev("\"session_id\":\"n\",\"hook_event_name\":\"Stop\"", t0.AddSeconds(201));
        Assert.Equal(new ReactionTrigger.TaskFinished(null), r.Reactions[^1]);
        r.Ev("\"session_id\":\"f\",\"hook_event_name\":\"StopFailure\"", t0.AddSeconds(202));
        Assert.IsType<ReactionTrigger.TaskFailed>(r.Reactions[^1]);
        Assert.Equal("Error: Request failed", r.Store.Session("f")!.Steps[^1].Title);
        Assert.Equal("error", r.Seen[^1]);
    }

    [Fact]
    public void TurnStartedByFirstToolWhenNoPrompt()
    {
        var r = new Rig();
        var t0 = Rig.T0;
        r.Ev(Pre("Read", """{"file_path":"/x"}"""), t0);
        r.Ev(Rig.S + ",\"hook_event_name\":\"Stop\"", t0.AddSeconds(30));
        Assert.Equal(new ReactionTrigger.TaskFinished(30), r.Reactions[^1]);
    }

    [Fact]
    public void MoodMapping()
    {
        var r = new Rig();
        Assert.Equal(AgentMood.Quiet, r.Store.SteadyMood);
        r.Ev(Rig.S + ",\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"p\"");
        Assert.Equal(AgentMood.Working, r.Store.SteadyMood);
        r.Ev(Rig.S + ",\"hook_event_name\":\"Notification\",\"notification_type\":\"x\"");
        r.Ev(Rig.S + ",\"hook_event_name\":\"Stop\"");
        Assert.Equal(AgentMood.Quiet, r.Store.SteadyMood);   // finished is a one-shot, not a steady mood
        var id = r.Perm("\"session_id\":\"s1\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"x\"}");
        Assert.Equal(AgentMood.NeedsYou, r.Store.SteadyMood);
        r.Store.Decide(id, PermissionDecision.Allow);
        Assert.Equal(AgentMood.Working, r.Store.SteadyMood);

        Assert.Equal(AgentMood.NeedsYou, SessionStore.MoodForAttention(SessionPhase.WaitingPermission));
        Assert.Equal(AgentMood.NeedsYou, SessionStore.MoodForAttention(SessionPhase.WaitingAnswer));
        Assert.Equal(AgentMood.Finished, SessionStore.MoodForAttention(SessionPhase.Finished));
        Assert.Equal(AgentMood.Error, SessionStore.MoodForAttention(SessionPhase.Error));
        Assert.Null(SessionStore.MoodForAttention(SessionPhase.Working));
    }

    [Fact]
    public void OverallPhasePriority()
    {
        var store = new SessionStore();
        void Set(string id, SessionPhase p) => store.Upsert(id, null, null, null, Rig.T0, s => s.Phase = p);
        Assert.Equal(SessionPhase.Idle, store.OverallPhase);
        Set("a", SessionPhase.Finished);
        Assert.Equal(SessionPhase.Finished, store.OverallPhase);
        Set("b", SessionPhase.Thinking);
        Assert.Equal(SessionPhase.Thinking, store.OverallPhase);
        Set("c", SessionPhase.Working);
        Assert.Equal(SessionPhase.Working, store.OverallPhase);
        Set("d", SessionPhase.Error);
        Assert.Equal(SessionPhase.Error, store.OverallPhase);
        Set("e", SessionPhase.WaitingAnswer);
        Assert.Equal(SessionPhase.WaitingAnswer, store.OverallPhase);
        Set("f", SessionPhase.WaitingPermission);
        Assert.Equal(SessionPhase.WaitingPermission, store.OverallPhase);
    }

    [Fact]
    public void ClockAndJumpCallbacks()
    {
        var now = Rig.T0;
        var store = new SessionStore(() => now);
        var s = store.Upsert("a", "/x/y", AgentKind.Claude, new SessionHost(BundleId: "b"));
        Assert.Equal(now, s.StartedAt);
        now = now.AddSeconds(5);
        store.Upsert("a", null, null, new SessionHost(Tty: "t"));
        var got = store.Session("a")!;
        Assert.Equal(now, got.UpdatedAt);
        Assert.Equal("b", got.Host.BundleId);   // hosts merge field by field
        Assert.Equal("t", got.Host.Tty);
        SessionHost? jumped = null;
        store.JumpToTerminalHandler = h => jumped = h;
        store.JumpToTerminal("a");
        Assert.Equal("t", jumped!.Tty);
        store.JumpToTerminal("missing");
        // the session Upsert returns is a copy
        s.Phase = SessionPhase.Error;
        Assert.Equal(SessionPhase.Idle, store.Session("a")!.Phase);
    }

    // ---- project name from cwd (Windows + POSIX)

    [Theory]
    [InlineData("/Users/x/proj/app", "app")]
    [InlineData("/Users/x/proj/app/", "app")]
    [InlineData(@"C:\Users\x\proj", "proj")]
    [InlineData("C:/Users/x/proj", "proj")]
    [InlineData(@"C:\Users\x\proj\", "proj")]
    [InlineData(@"\\server\share\code\thing", "thing")]
    [InlineData(@"C:\mixed/path\last", "last")]
    [InlineData("proj", "proj")]
    [InlineData("", "Session")]
    [InlineData("/", "Session")]
    [InlineData(@"C:\", "Session")]
    public void ProjectFromCwd(string cwd, string project) => Assert.Equal(project, SessionStore.ProjectFrom(cwd));

    [Fact]
    public void WindowsCwdFromPayloadAndEnv()
    {
        var r = new Rig { EnvJson = "\"pengu_env\":{\"agent\":\"claude\",\"cwd\":\"C:\\\\Users\\\\x\\\\envproj\"}" };
        r.Ev("\"session_id\":\"w1\",\"hook_event_name\":\"SessionStart\",\"cwd\":\"C:\\\\Users\\\\x\\\\payloadproj\"");
        Assert.Equal("payloadproj", r.Store.Session("w1")!.Project);
        Assert.Equal(@"C:\Users\x\payloadproj", r.Store.Session("w1")!.Cwd);
        r.Ev("\"session_id\":\"w2\",\"hook_event_name\":\"SessionStart\"");
        Assert.Equal("envproj", r.Store.Session("w2")!.Project);
        // cwd change updates the project
        r.Ev("\"session_id\":\"w2\",\"hook_event_name\":\"SessionStart\",\"cwd\":\"C:/Users/x/other\"");
        Assert.Equal("other", r.Store.Session("w2")!.Project);
    }

    [Fact]
    public void ConversationIdFallbackAndUnknown()
    {
        var r = new Rig();
        r.Ev("\"conversation_id\":\"conv\",\"hook_event_name\":\"SessionStart\"");
        r.Ev("\"hook_event_name\":\"SessionStart\"");
        r.Ev("\"foo\":1");   // no event name: ignored
        Assert.Equal(["unknown", "conv"], r.Store.Sessions.Select(s => s.Id).OrderByDescending(x => x).ToArray());
    }

    [Fact]
    public void PrettyJsonAndInputKey()
    {
        var input = Rig.J("""{"b":1,"a":{"z":[1,2],"y":"/p/q"},"e":[]}""");
        Assert.Equal("{\n  \"a\" : {\n    \"y\" : \"/p/q\",\n    \"z\" : [\n      1,\n      2\n    ]\n  },\n  \"b\" : 1,\n  \"e\" : []\n}", AgentEventRouter.PrettyJson(input));
        Assert.Null(AgentEventRouter.PrettyJson(new JsonObject()));
        Assert.Equal("""Bash|{"a":{"y":"/p/q","z":[1,2]},"b":1,"e":[]}""", AgentEventRouter.InputKey("Bash", input));
        var big = Rig.J("{\"k\":\"" + new string('x', 5000) + "\"}");
        var pretty = AgentEventRouter.PrettyJson(big)!;
        Assert.Equal(4001, pretty.Length);
        Assert.EndsWith("\u2026", pretty);
        Assert.Equal("x", AgentEventRouter.Summary("T", Rig.J("""{"command":"","file_path":"x"}""")));
        Assert.Equal("T", AgentEventRouter.Summary("T", Rig.J("{}")));
    }
}

public class AskQuestionTests
{
    static JsonObject J(string s) => Rig.J(s);
    const string Opt1 = """{"label":"Postgres","description":"Full-text search"}""";
    const string Opt2 = """{"label":"Meilisearch","description":""}""";
    const string Opt3 = """{"label":"Algolia","description":"Managed search"}""";

    static string Qs(string question, string header, string opts, bool multi) =>
        $$"""{"question":"{{question}}","header":"{{header}}","options":[{{opts}}],"multiSelect":{{(multi ? "true" : "false")}}}""";

    [Fact]
    public void ParsesSingleAndMulti()
    {
        var single = AskQuestion.Parse(J("{\"questions\":[" + Qs("Which search engine?", "Search", $"{Opt1},{Opt2},{Opt3}", false) + "]}"))!;
        Assert.Equal("Which search engine?", single.Questions[0].Question);
        Assert.Equal(3, single.Questions[0].Options.Count);
        Assert.Equal("Search", single.Questions[0].Header);
        Assert.True(single.Questions[0].HasDescriptions);
        Assert.False(single.Questions[0].MultiSelect);
        var multi = AskQuestion.Parse(J("{\"questions\":[" + Qs("Pick features", "Features", $"{Opt1},{Opt2},{Opt3}", true) + "]}"))!;
        Assert.True(multi.Questions[0].MultiSelect);
        var noDesc = AskQuestion.Parse(J("{\"questions\":[{\"question\":\"Q?\",\"options\":[{\"label\":\"a\"},{\"label\":\"b\"}]}]}"))!;
        Assert.False(noDesc.Questions[0].HasDescriptions);
        Assert.Equal("", noDesc.Questions[0].Header);
    }

    [Fact]
    public void HeaderTruncatedToTwelve()
    {
        var q = AskQuestion.Parse(J("{\"questions\":[" + Qs("Q?", "This is a very long header", $"{Opt1},{Opt2}", false) + "]}"))!;
        Assert.Equal(12, q.Questions[0].Header.Length);
        Assert.Equal("This is a ve", q.Questions[0].Header);
    }

    [Fact]
    public void LimitsAndMalformedInput()
    {
        var q = Qs("Q?", "", $"{Opt1},{Opt2}", false);
        Assert.NotNull(AskQuestion.Parse(J("{\"questions\":[" + string.Join(",", Enumerable.Repeat(q, 4)) + "]}")));
        Assert.Null(AskQuestion.Parse(J("{\"questions\":[" + string.Join(",", Enumerable.Repeat(q, 5)) + "]}")));
        Assert.Null(AskQuestion.Parse(J("""{"questions":[{"question":"Q?","options":[{"label":"a"}]}]}""")));   // 1 option
        Assert.Null(AskQuestion.Parse(J("""{"questions":[{"options":[{"label":"a"},{"label":"b"}]}]}""")));    // no question
        Assert.Null(AskQuestion.Parse(J("""{"questions":[]}""")));
        Assert.Null(AskQuestion.Parse(J("{}")));
        Assert.Null(AskQuestion.Parse(null));
        Assert.Null(AskQuestion.Parse(J("""{"questions":[{"question":"Q?","options":[{"label":""},{"label":"b"}]}]}""")));   // empty label
        Assert.Null(AskQuestion.Parse(J("""{"questions":[{"question":"Q?","options":[{"label":"a"},{"label":"b"},{"label":"c"},{"label":"d"},{"label":"e"}]}]}""")));
        Assert.Null(AskQuestion.Parse(J("""{"questions":[{"question":"Q?","options":[{"label":"a"},{"label":"b"}]}, 3]}""")));   // non-object element
    }

    [Fact]
    public void BuildAnswersAndTransport()
    {
        var multi = AskQuestion.Parse(J("{\"questions\":[" + Qs("Pick features", "Features", $"{Opt1},{Opt2},{Opt3}", true) + "]}"))!.Questions;
        var single = AskQuestion.Parse(J("{\"questions\":[" + Qs("Which search engine?", "Search", $"{Opt1},{Opt2},{Opt3}", false) + "]}"))!.Questions;
        var items = multi.Concat(single).ToList();
        var a1 = AskQuestion.BuildAnswers(items, [["Postgres"], ["Meilisearch"]]);
        Assert.Equal(new List<string> { "Postgres" }, Assert.IsType<List<string>>(a1["Pick features"]));
        Assert.Equal("Meilisearch", Assert.IsType<string>(a1["Which search engine?"]));
        var a2 = AskQuestion.BuildAnswers(items, [["Postgres", "Algolia"], []]);
        Assert.Equal(new List<string> { "Postgres", "Algolia" }, (List<string>)a2["Pick features"]);
        Assert.False(a2.ContainsKey("Which search engine?"));   // unanswered omitted
        Assert.Empty(AskQuestion.BuildAnswers(items, [[], []]));
        Assert.Single(AskQuestion.BuildAnswers(items, [["x"]]));   // fewer selections than questions
        var t = AskQuestion.TransportAnswers(items, [["Postgres", "Algolia"], ["Meilisearch"]]);
        Assert.Equal("Postgres, Algolia", t["Pick features"]);
        Assert.Equal("Meilisearch", t["Which search engine?"]);
    }

    [Fact]
    public void RequestModelMapsEmptyToNull()
    {
        var id = Guid.NewGuid();
        var req = AskQuestion.Parse(J("{\"questions\":[" + Qs("Q?", "", $"{Opt1},{Opt2}", false) + "]}"))!.Request(id, "s", Rig.T0);
        Assert.Equal(id, req.Id);
        Assert.Equal("s", req.SessionId);
        Assert.Null(req.Questions[0].Header);
        Assert.Equal("Full-text search", req.Questions[0].Options[0].Description);
        Assert.Null(req.Questions[0].Options[1].Description);
    }
}

public class DiffEngineTests
{
    [Fact]
    public void SimpleEditHunk()
    {
        var d = DiffEngine.FromEdit("a\nb\nc", "a\nB\nc\nd", "/x/App.swift");
        Assert.Equal(2, d.Added);
        Assert.Equal(1, d.Removed);
        Assert.False(d.TooLarge);
        Assert.False(d.IsNewFile);
        Assert.Equal("App.swift", d.Name);
        var h = Assert.Single(d.Hunks);
        Assert.Equal(1, h.OrigStart);
        Assert.Equal(1, h.NewStart);
        Assert.Equal(
        [
            new DiffLine(DiffLineKind.Context, "a", 1, 1),
            new DiffLine(DiffLineKind.Removed, "b", 2, -1),
            new DiffLine(DiffLineKind.Added, "B", -1, 2),
            new DiffLine(DiffLineKind.Context, "c", 3, 3),
            new DiffLine(DiffLineKind.Added, "d", -1, 4),
        ], h.Lines);
    }

    [Fact]
    public void FarApartChangesMakeTwoHunks()
    {
        var old = string.Join("\n", Enumerable.Range(1, 20).Select(i => "L" + i));
        var @new = old.Replace("L1\n", "X1\n").Replace("\nL20", "\nX20");
        var d = DiffEngine.FromEdit(old, @new, "f");
        Assert.Equal(2, d.Hunks.Count);
        Assert.Equal(1, d.Hunks[0].OrigStart);
        Assert.Equal(5, d.Hunks[0].Lines.Count);
        Assert.Equal(17, d.Hunks[1].OrigStart);
        Assert.Equal(17, d.Hunks[1].NewStart);
        Assert.Equal(5, d.Hunks[1].Lines.Count);
        Assert.Equal(2, d.Added);
        Assert.Equal(2, d.Removed);
    }

    [Fact]
    public void CloseChangesMergeIntoOneHunk()
    {
        var old = string.Join("\n", Enumerable.Range(1, 12).Select(i => "L" + i));
        var @new = old.Replace("L2\n", "X2\n").Replace("L9\n", "X9\n");   // gap of 6 context lines: ranges touch -> merged
        Assert.Single(DiffEngine.FromEdit(old, @new, "f").Hunks);
    }

    [Fact]
    public void CrlfIsNormalisedAndTrailingNewlineIgnored()
    {
        var d = DiffEngine.FromEdit("a\r\nb\r\n", "a\nb\nc\n", "f");
        Assert.Equal(1, d.Added);
        Assert.Equal(0, d.Removed);
    }

    [Fact]
    public void IdenticalAndEmptyEdits()
    {
        var same = DiffEngine.FromEdit("a\nb", "a\nb", "f");
        Assert.Equal(0, same.Added + same.Removed);
        Assert.Empty(same.Hunks);
        var del = DiffEngine.FromEdit("only\nlines", "", "f");
        Assert.Equal(2, del.Removed);
        Assert.Equal(0, del.Added);
        var ins = DiffEngine.FromEdit("", "x", "f");
        Assert.Equal(1, ins.Added);
        Assert.Equal(1, ins.Hunks[0].OrigStart);   // pure add: first orig line > 0 does not exist -> 1
        Assert.Equal(1, ins.Hunks[0].NewStart);
    }

    [Fact]
    public void FromNewBuildsOneHunk()
    {
        var d = DiffEngine.FromNew("l1\nl2\nl3\n", "/a/new.txt");
        Assert.True(d.IsNewFile);
        Assert.Equal(3, d.Added);
        var h = Assert.Single(d.Hunks);
        Assert.Equal(0, h.OrigStart);
        Assert.Equal(1, h.NewStart);
        Assert.Equal(new DiffLine(DiffLineKind.Added, "l3", -1, 3), h.Lines[2]);
        Assert.Empty(DiffEngine.FromNew("", "f").Hunks);
    }

    [Fact]
    public void TooLargeFallsBackToCounts()
    {
        var old = string.Join("\n", Enumerable.Range(0, 1500).Select(i => "o" + i));
        var @new = string.Join("\n", Enumerable.Range(0, 1500).Select(i => "n" + i));
        var d = DiffEngine.FromEdit(old, @new, "f");   // 1500 * 1500 > 1,000,000
        Assert.True(d.TooLarge);
        Assert.Empty(d.Hunks);
        Assert.Equal(1500, d.Added);
        Assert.Equal(1500, d.Removed);
        var bytes = DiffEngine.FromEdit(new string('a', 150 * 1024), new string('b', 60 * 1024), "f");
        Assert.True(bytes.TooLarge);
        Assert.Equal(1, bytes.Added);
        var big = DiffEngine.FromNew(string.Join("\n", Enumerable.Repeat("x", 5000)), "f");
        Assert.True(big.TooLarge);
        Assert.True(big.IsNewFile);
        Assert.Equal(5000, big.Added);
    }

    [Theory]
    [InlineData("Fix the **login** bug", "Fix the login bug")]
    [InlineData("**Fixed** the `bug`\n\nsecond paragraph", "Fixed the bug")]
    [InlineData("# Title\n- item", "Title item")]
    [InlineData("---\n1. first\n2. second", "first second")]
    [InlineData("| a | b |\nreal   text", "real text")]
    [InlineData("\n\n  \nbody", "body")]
    [InlineData("* bullet one\n* bullet two", "bullet one bullet two")]
    [InlineData("\u2022 dot", "dot")]
    [InlineData("__x__", "x")]
    [InlineData("***\n", "")]
    [InlineData("", "")]
    public void ToOneLine(string input, string expected) => Assert.Equal(expected, DiffEngine.ToOneLine(input));

    [Fact]
    public void ToOneLineHonoursMaxChars()
    {
        Assert.Equal("abcde", DiffEngine.ToOneLine("abcdefgh", 5));
        Assert.Equal(300, DiffEngine.ToOneLine(new string('y', 1000), 300).Length);
    }

    [Fact]
    public void DiffStepEncoding()
    {
        var s = DiffStep.Make("App.swift", 12, 3, 7);
        Assert.Equal("\uE001App.swift\t12:3:7", s);
        Assert.True(DiffStep.IsDiffStep(s));
        Assert.Equal(("App.swift", 12, 3, 7), DiffStep.Parse(s));
        Assert.Null(DiffStep.Parse("plain"));
        Assert.Null(DiffStep.Parse("\uE001nofields"));
        Assert.Null(DiffStep.Parse("\uE001f\t1:2"));
        Assert.Null(DiffStep.Parse("\uE001f\ta:b:c"));
    }

    [Fact]
    public void FileDiffNameHandlesBothSeparators()
    {
        Assert.Equal("c.cs", new FileDiff(@"C:\a\b\c.cs", 0, 0, [], false, false).Name);
        Assert.Equal("c.cs", new FileDiff("C:/a/b/c.cs", 0, 0, [], false, false).Name);
    }
}

public class CodexAdapterTests
{
    static JsonObject J(string s) => Rig.J(s);
    const string Env = "\"pengu_env\":{\"agent\":\"codex\",\"cwd\":\"/Users/x/proj/app\",\"tty\":\"/dev/ttys004\",\"term_program\":\"iTerm.app\"}";
    const string Base = "\"session_id\":\"019a-x\",\"transcript_path\":\"/t.jsonl\",\"cwd\":\"/p\",\"model\":\"gpt-5\",\"permission_mode\":\"default\"";

    static JsonObject Norm(string body) => CodexPayloadAdapter.Normalise(J("{" + Base + "," + body + "," + Env + "}"));
    static string Canon(JsonNode? n) => AgentJson.Compact(n);

    [Fact]
    public void NonCodexPayloadUntouched()
    {
        var claude = J("""{"hook_event_name":"PreToolUse","tool_name":"apply_patch","tool_input":{"command":"*** Update File: a"},"pengu_env":{"agent":"claude"}}""");
        Assert.Same(claude, CodexPayloadAdapter.Normalise(claude));
        Assert.False(CodexPayloadAdapter.IsCodex(claude));
    }

    [Theory]
    [InlineData("""{"hook_event_name":"SessionStart","source":"startup"}""")]
    [InlineData("""{"hook_event_name":"UserPromptSubmit","turn_id":"t1","prompt":"fix it"}""")]
    [InlineData("""{"hook_event_name":"PreToolUse","turn_id":"t1","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"ls"}}""")]
    [InlineData("""{"hook_event_name":"PostToolUse","tool_use_id":"c1","tool_name":"Bash","tool_input":{"command":"ls"},"tool_response":{"output":"x"}}""")]
    [InlineData("""{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"rm x","description":"remove"}}""")]
    [InlineData("""{"hook_event_name":"PreToolUse","tool_use_id":"c2","tool_name":"mcp__fs__read","tool_input":{"path":"/a"}}""")]
    [InlineData("""{"hook_event_name":"Stop","turn_id":"t1","stop_hook_active":false,"last_assistant_message":"Done."}""")]
    [InlineData("""{"hook_event_name":"Interrupt","turn_id":"t1"}""")]
    [InlineData("""{"hook_event_name":"SessionEnd","reason":"other"}""")]
    public void PassThroughEvents(string body)
    {
        var src = J("{" + Base + "," + body[1..^1] + "," + Env + "}");
        Assert.Equal(Canon(src), Canon(CodexPayloadAdapter.Normalise(src)));
    }

    [Fact]
    public void ApplyPatchUpdateBecomesEdit()
    {
        const string upd = "*** Begin Patch\\n*** Update File: src/a.swift\\n@@\\n-old\\n+new\\n*** End Patch";
        var p = Norm("\"hook_event_name\":\"PreToolUse\",\"tool_use_id\":\"c3\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"" + upd + "\"}");
        var input = (JsonObject)p["tool_input"]!;
        Assert.Equal("Edit", (string?)p["tool_name"]);
        Assert.Equal("src/a.swift", (string?)input["file_path"]);
        Assert.Equal(upd.Replace("\\n", "\n"), (string?)input["command"]);
        Assert.Equal("apply_patch", (string?)p["pengu_env"]!["codex_tool_name"]);
    }

    [Fact]
    public void ApplyPatchAddBecomesWriteWithContent()
    {
        const string add = "*** Begin Patch\\n*** Add File: n.txt\\n+one\\n+two\\n*** End Patch";
        var p = Norm("\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"" + add + "\"}");
        var input = (JsonObject)p["tool_input"]!;
        Assert.Equal("Write", (string?)p["tool_name"]);
        Assert.Equal("n.txt", (string?)input["file_path"]);
        Assert.Equal("one\ntwo\n", (string?)input["content"]);
    }

    [Fact]
    public void MultiFileAndGarbagePatches()
    {
        const string multi = "*** Begin Patch\\n*** Add File: n.txt\\n+x\\n*** Delete File: old.txt\\n*** End Patch";
        var p = Norm("\"hook_event_name\":\"PostToolUse\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"" + multi + "\"},\"tool_response\":{}");
        Assert.Equal("Edit", (string?)p["tool_name"]);
        Assert.Equal("n.txt", (string?)p["tool_input"]!["file_path"]);
        Assert.Null(p["tool_input"]!["content"]);
        var g = Norm("\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"apply_patch\",\"tool_input\":{}");
        Assert.Equal("Edit", (string?)g["tool_name"]);
        Assert.Equal("apply_patch", (string?)g["pengu_env"]!["codex_tool_name"]);
        // Codex may send the patch under tool_input.input
        var alt = Norm("\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"input\":\"*** Update File: z.cs\\n\"}");
        Assert.Equal("z.cs", (string?)alt["tool_input"]!["file_path"]);
    }

    [Fact]
    public void PrePostAndPermissionNormaliseToSameStaleKey()
    {
        const string upd = "*** Begin Patch\\n*** Update File: src/a.swift\\n@@\\n-old\\n+new\\n*** End Patch";
        string Key(string ev)
        {
            var q = Norm($"\"hook_event_name\":\"{ev}\",\"tool_name\":\"apply_patch\",\"tool_input\":{{\"command\":\"{upd}\"}}");
            return AgentEventRouter.InputKey((string)q["tool_name"]!, (JsonObject)q["tool_input"]!);
        }
        Assert.Equal(Key("PreToolUse"), Key("PostToolUse"));
        Assert.Equal(Key("PostToolUse"), Key("PermissionRequest"));
    }

    [Fact]
    public void PatchFilesAndCrlf()
    {
        Assert.Equal(["a", "b"], CodexPayloadAdapter.PatchFiles("*** Update File: a\n*** Update File: b").Select(f => f.Path).ToArray());
        Assert.Equal("a.cs", CodexPayloadAdapter.PatchFiles("*** Update File: a.cs\r\n")[0].Path);
        Assert.Equal(CodexPayloadAdapter.PatchKind.Delete, CodexPayloadAdapter.PatchFiles("*** Delete File: x")[0].Kind);
        Assert.Empty(CodexPayloadAdapter.PatchFiles("*** Update File:   \n"));
        Assert.Null(CodexPayloadAdapter.AddedContent("*** Update File: a\n+x"));
    }

    [Fact]
    public void PermissionReplyEncoding()
    {
        Assert.Equal("""{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}""", Canon(CodexPayloadAdapter.PermissionReply("allow")));
        Assert.Equal(Canon(CodexPayloadAdapter.PermissionReply("allow")), Canon(CodexPayloadAdapter.PermissionReply("always")));
        Assert.Equal("""{"hookSpecificOutput":{"decision":{"behavior":"deny","message":"Denied from Pengu"},"hookEventName":"PermissionRequest"}}""", Canon(CodexPayloadAdapter.PermissionReply("deny")));
        Assert.Null(CodexPayloadAdapter.PermissionReply("release"));
    }

    // ---- through the router (Tests/CodexRouterTests.swift)

    [Fact]
    public void CodexSessionThroughRouter()
    {
        var r = new Rig { EnvJson = Env };
        const string S = "\"session_id\":\"cx1\",\"cwd\":\"/Users/x/proj/app\"";
        void Ev(string body) => r.Ev(S + "," + body);
        Guid Perm(string body) => r.Perm(S + "," + body);

        Ev("\"hook_event_name\":\"SessionStart\",\"source\":\"startup\"");
        Assert.Equal(AgentKind.Codex, r.Store.Sessions[0].Agent);
        Assert.Equal("app", r.Store.Sessions[0].Project);
        Ev("\"hook_event_name\":\"UserPromptSubmit\",\"turn_id\":\"t1\",\"prompt\":\"add tests\"");
        Assert.Equal(SessionPhase.Working, r.Store.Sessions[0].Phase);
        Assert.Equal("add tests", r.Store.Sessions[0].LastPrompt);
        Ev("\"hook_event_name\":\"PreToolUse\",\"tool_use_id\":\"c1\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"swift test\"}");
        Assert.Equal("Run swift test", r.Store.Sessions[0].Steps[^1].Title);
        Ev("\"hook_event_name\":\"PostToolUse\",\"tool_use_id\":\"c1\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"swift test\"},\"tool_response\":{}");
        Assert.Single(r.Store.Sessions[0].Steps);

        const string patch = "*** Begin Patch\\n*** Update File: /Users/x/proj/app/App.swift\\n@@\\n-a\\n+b\\n*** End Patch";
        Ev("\"hook_event_name\":\"PreToolUse\",\"tool_use_id\":\"c2\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"" + patch + "\"}");
        Assert.Equal(AgentStepKind.Edit, r.Store.Sessions[0].Steps[^1].Kind);
        Assert.Equal("Edit App.swift", r.Store.Sessions[0].Steps[^1].Title);

        var rid = Perm("\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf build\",\"description\":\"clean\"}");
        Assert.Equal("rm -rf build", r.Store.PendingPermissions[0].Summary);
        Assert.False(r.Store.PendingPermissions[0].CanAlways);
        Ev("\"hook_event_name\":\"PostToolUse\",\"tool_use_id\":\"c3\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"rm -rf build\",\"description\":\"clean\"},\"tool_response\":{}");
        Assert.Empty(r.Store.PendingPermissions);
        Assert.Contains(rid, r.Resp.Released);

        const string add = "*** Begin Patch\\n*** Add File: /Users/x/proj/app/N.swift\\n+let a = 1\\n*** End Patch";
        Perm("\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"apply_patch\",\"tool_input\":{\"command\":\"" + add + "\"}");
        Assert.Equal("Write", r.Store.PendingPermissions[0].Tool);
        Assert.Equal(1, r.Store.PendingPermissions[0].Diff!.Added);
        Ev("\"hook_event_name\":\"Interrupt\",\"turn_id\":\"t1\"");
        Assert.Empty(r.Store.PendingPermissions);
        Assert.Equal(SessionPhase.Idle, r.Store.Sessions[0].Phase);

        Ev("\"hook_event_name\":\"UserPromptSubmit\",\"prompt\":\"again\"");
        Ev("\"hook_event_name\":\"Stop\",\"turn_id\":\"t2\",\"stop_hook_active\":false,\"last_assistant_message\":\"All done.\"");
        Assert.Equal(SessionPhase.Finished, r.Store.Sessions[0].Phase);
        Assert.Equal("All done.", r.Store.Sessions[0].FinalMessage);
        Ev("\"hook_event_name\":\"SessionEnd\",\"reason\":\"other\"");
        Assert.Empty(r.Store.Sessions);
    }
}

public class AntigravityAdapterTests
{
    static JsonObject J(string s) => Rig.J(s);
    const string Common = "\"conversationId\":\"conv-1\",\"workspacePaths\":[\"/work/app\"],\"transcriptPath\":\"/t.jsonl\",\"modelName\":\"auto\",\"lastUserInput\":\"Fix the failing test\",\"cwd\":\"/work/app\",\"pengu_env\":{\"agent\":\"antigravity\",\"cwd\":\"/work/app\"}";
    static JsonObject P(string extra)
    {
        var o = J("{" + Common + "}");
        if (extra.Length > 0) foreach (var (k, v) in J("{" + extra + "}")) o[k] = v?.DeepClone();   // extra keys override Common
        return o;
    }
    static string? S(JsonObject? d, string k) => (string?)d?[k];
    const string RunCmd = "\"toolCall\":{\"id\":\"t1\",\"name\":\"run_command\",\"args\":{\"CommandLine\":\"npm test\",\"Cwd\":\"/work/app\"}}";

    [Fact]
    public void Detection()
    {
        Assert.True(AntigravityAdapter.IsAntigravity(P("")));
        Assert.False(AntigravityAdapter.IsAntigravity(J("""{"pengu_env":{"agent":"claude"}}""")));
    }

    [Fact]
    public void SessionAndPromptFlow()
    {
        var a = new AntigravityAdapter();
        var o = a.Normalize(P("\"hookEventName\":\"SessionStart\""));
        Assert.Equal("SessionStart", S(o, "hook_event_name"));
        Assert.Equal("conv-1", S(o, "session_id"));
        Assert.Equal("/work/app", S(o, "cwd"));

        o = a.Normalize(P("\"hookEventName\":\"PreInvocation\",\"invocationNum\":1"));
        Assert.Equal("UserPromptSubmit", S(o, "hook_event_name"));
        Assert.Equal("Fix the failing test", S(o, "prompt"));
        Assert.Null(a.Normalize(P("\"hookEventName\":\"PreInvocation\",\"invocationNum\":2")));   // repeat dropped

        o = a.Normalize(P("\"hookEventName\":\"PreToolUse\",\"stepIdx\":3," + RunCmd));
        Assert.Equal("PreToolUse", S(o, "hook_event_name"));
        Assert.Equal("Bash", S(o, "tool_name"));
        Assert.Equal("t1", S(o, "tool_use_id"));
        Assert.Equal("npm test", (string?)o!["tool_input"]!["command"]);
        Assert.Equal("/work/app", (string?)o["tool_input"]!["Cwd"]);   // original args kept

        o = a.Normalize(P("\"hookEventName\":\"PostToolUse\"," + RunCmd));
        Assert.Equal("PostToolUse", S(o, "hook_event_name"));
        o = a.Normalize(P("\"hookEventName\":\"PostToolUse\",\"error\":\"exit status 1\"," + RunCmd));
        Assert.Equal("PostToolUseFailure", S(o, "hook_event_name"));
        Assert.Equal("exit status 1", S(o, "error"));
    }

    [Fact]
    public void StopVariantsAndNewTurn()
    {
        var a = new AntigravityAdapter();
        a.Normalize(P("\"hookEventName\":\"PreInvocation\""));
        Assert.Equal("Stop", S(a.Normalize(P("\"hookEventName\":\"Stop\",\"terminationReason\":\"NO_TOOL_CALL\"")), "hook_event_name"));
        var o = a.Normalize(P("\"hookEventName\":\"Stop\",\"terminationReason\":\"ERROR\",\"error\":\"quota\""));
        Assert.Equal("StopFailure", S(o, "hook_event_name"));
        Assert.Equal("quota", S(o, "error"));
        Assert.Equal("Request failed", S(a.Normalize(P("\"hookEventName\":\"Stop\",\"terminationReason\":\"ERROR\"")), "error"));
        Assert.Equal("Interrupt", S(a.Normalize(P("\"hookEventName\":\"Stop\",\"terminationReason\":\"USER_CANCELED\"")), "hook_event_name"));
        o = a.Normalize(P("\"hookEventName\":\"PreInvocation\",\"lastUserInput\":\"second\""));   // a new turn after Stop
        Assert.Equal("UserPromptSubmit", S(o, "hook_event_name"));
        Assert.Equal("second", S(o, "prompt"));
    }

    [Fact]
    public void ToolEventsOpenTheTurnAndConversationsAreIndependent()
    {
        var b = new AntigravityAdapter();
        b.Normalize(P("\"hookEventName\":\"PreToolUse\",\"toolCall\":{\"name\":\"view_file\",\"args\":{}}"));
        Assert.Null(b.Normalize(P("\"hookEventName\":\"PreInvocation\"")));
        var o = b.Normalize(P("\"hookEventName\":\"PreInvocation\",\"conversationId\":\"conv-2\""));
        Assert.Equal("UserPromptSubmit", S(o, "hook_event_name"));
        Assert.Equal("conv-2", S(o, "session_id"));
        // SessionStart reopens
        b.Normalize(P("\"hookEventName\":\"SessionStart\""));
        Assert.NotNull(b.Normalize(P("\"hookEventName\":\"PreInvocation\"")));
    }

    [Fact]
    public void DroppedEventsAndCwdFallbacks()
    {
        var a = new AntigravityAdapter();
        Assert.Null(a.Normalize(P("\"hookEventName\":\"PostInvocation\"")));
        Assert.Null(a.Normalize(P("\"hookEventName\":\"Whatever\"")));
        Assert.Null(a.Normalize(P("\"hookEventName\":\"PreToolUse\"")));    // tool event without toolCall
        Assert.Null(a.Normalize(P("\"hookEventName\":\"PostToolUse\"")));
        var o = a.Normalize(J("""{"hookEventName":"SessionStart","conversationId":"c","workspacePaths":["/ws"],"pengu_env":{"agent":"antigravity","cwd":"/env"}}"""));
        Assert.Equal("/ws", S(o, "cwd"));
        o = a.Normalize(J("""{"hookEventName":"SessionStart","pengu_env":{"agent":"antigravity","cwd":"/env"}}"""));
        Assert.Equal("/env", S(o, "cwd"));
        Assert.Equal("unknown", S(o, "session_id"));
        o = a.Normalize(J("""{"hookEventName":"SessionStart","conversationId":"c","cwd":"","pengu_env":{"agent":"antigravity","cwd":"C:\\Users\\x\\proj"}}"""));
        Assert.Equal(@"C:\Users\x\proj", S(o, "cwd"));
    }

    [Fact]
    public void PermissionPayload()
    {
        var a = new AntigravityAdapter();
        var o = a.Normalize(P("\"hookEventName\":\"PreToolUse\",\"toolCall\":{\"id\":\"t9\",\"name\":\"write_to_file\",\"args\":{\"TargetFile\":\"/work/app/a.txt\",\"CodeContent\":\"hello\"}}"), isPermission: true)!;
        Assert.Equal("Write", S(o, "tool_name"));
        Assert.Equal("/work/app/a.txt", (string?)o["tool_input"]!["file_path"]);
        Assert.Equal("hello", (string?)o["tool_input"]!["content"]);
        Assert.Equal("PreToolUse", S(o, "hook_event_name"));
        // a permission request is never dropped, even for an event Pengu would ignore
        Assert.NotNull(a.Normalize(P("\"hookEventName\":\"PostInvocation\""), isPermission: true));
    }

    [Fact]
    public void ToolMappingTable()
    {
        static (string, JsonObject) M(string n, string args) => AntigravityAdapter.MapTool(n, J(args));
        var e = M("replace_file_content", """{"TargetFile":"/a","TargetContent":"x","ReplacementContent":"y"}""");
        Assert.Equal("Edit", e.Item1);
        Assert.Equal("x", (string?)e.Item2["old_string"]);
        Assert.Equal("y", (string?)e.Item2["new_string"]);
        Assert.Equal("/a", (string?)e.Item2["file_path"]);
        var mm = M("multi_replace_file_content", """{"TargetFile":"/a","ReplacementChunks":[{"TargetContent":"1","ReplacementContent":"2"},{"TargetContent":"only"}]}""");
        Assert.Equal("MultiEdit", mm.Item1);
        Assert.Single((JsonArray)mm.Item2["edits"]!);
        var rd = M("view_file", """{"AbsolutePath":"/a"}""");
        Assert.Equal(("Read", "/a"), (rd.Item1, (string?)rd.Item2["file_path"]));
        Assert.Equal("Grep", M("grep_search", """{"Query":"foo","SearchPath":"/a"}""").Item1);
        Assert.Equal("foo", (string?)M("grep_search", """{"Query":"foo","SearchPath":"/a"}""").Item2["pattern"]);
        Assert.Equal("https://x", (string?)M("read_url_content", """{"Url":"https://x"}""").Item2["url"]);
        Assert.Equal("WebSearch", M("search_web", """{"query":"q"}""").Item1);
        Assert.Equal("LS", M("list_dir", """{"DirectoryPath":"/d"}""").Item1);
        Assert.Equal("Glob", M("find_by_name", """{"Pattern":"*.cs"}""").Item1);
        Assert.Equal("Task", M("invoke_subagent", "{}").Item1);
        Assert.Equal("Bash", M("shell_exec", """{"command":"ls"}""").Item1);
        Assert.Equal("ls", (string?)M("shell_exec", """{"commandline":"ls"}""").Item2["command"]);   // case-insensitive lookup
        Assert.Equal("browser_click_element", M("browser_click_element", "{}").Item1);
        Assert.Contains("run_command", AntigravityAdapter.GatedTools);
        Assert.DoesNotContain("view_file", AntigravityAdapter.GatedTools);
    }

    [Fact]
    public void ReplyEncoding()
    {
        string Enc(PermissionDecision? d) => AntigravityReply.Encode(AntigravityReply.PreToolUse(d));
        Assert.Equal("""{"decision":"allow"}""", Enc(PermissionDecision.Allow));
        Assert.Equal("""{"decision":"allow"}""", Enc(PermissionDecision.Always));
        Assert.Equal("""{"decision":"deny","reason":"Denied from Pengu"}""", Enc(PermissionDecision.Deny));
        Assert.Equal("""{"decision":"ask"}""", Enc(null));
        foreach (var ev in new[] { "SessionStart", "PreInvocation", "PostToolUse", "Stop", "PostInvocation" })
            Assert.Equal("{}", AntigravityReply.Encode(AntigravityReply.Reply(ev)));
        Assert.Equal("""{"decision":"ask"}""", AntigravityReply.Encode(AntigravityReply.Reply("PreToolUse")));
    }

    // ---- through the router

    [Fact]
    public void AntigravityConversationThroughRouter()
    {
        var r = new Rig();
        void Send(string extra, HookMessageKind kind = HookMessageKind.Event, Guid? id = null) =>
            r.Router.Handle(new HookMessage(kind, P(extra), id, Rig.T0));
        Send("\"hookEventName\":\"SessionStart\"");
        Assert.Equal(AgentKind.Antigravity, r.Store.Sessions[0].Agent);
        Assert.Equal("conv-1", r.Store.Sessions[0].Id);
        Assert.Equal("app", r.Store.Sessions[0].Project);
        Send("\"hookEventName\":\"PreInvocation\"");
        Assert.Equal(SessionPhase.Working, r.Store.Sessions[0].Phase);
        Assert.Equal("Fix the failing test", r.Store.Sessions[0].LastPrompt);
        Send("\"hookEventName\":\"PreToolUse\"," + RunCmd);
        Assert.Equal("Run npm test", r.Store.Sessions[0].Steps[^1].Title);
        Send("\"hookEventName\":\"PostToolUse\"," + RunCmd);
        Assert.Single(r.Store.Sessions[0].Steps);   // Pre + Post: one step

        // approval request on a gated tool becomes a card; the decision goes back through the responder
        var id = Guid.NewGuid();
        Send("\"hookEventName\":\"PreToolUse\",\"toolCall\":{\"id\":\"t2\",\"name\":\"write_to_file\",\"args\":{\"TargetFile\":\"/work/app/a.txt\",\"CodeContent\":\"hi\"}}", HookMessageKind.Permission, id);
        Assert.Equal("Write", r.Store.PendingPermissions[0].Tool);
        Assert.Equal(1, r.Store.PendingPermissions[0].Diff!.Added);
        r.Store.Decide(id, PermissionDecision.Allow);
        Assert.Equal((id, PermissionDecision.Allow), r.Resp.Permissions[0]);

        // an ignored event with a waiting helper releases it (agy falls back to its own prompt)
        var id2 = Guid.NewGuid();
        Send("\"hookEventName\":\"PostInvocation\"", HookMessageKind.Event);
        Assert.Empty(r.Resp.Released);
        // (a Permission-kind message is never mapped to null, so release happens only for event kinds that would be dropped)
        Send("\"hookEventName\":\"Stop\",\"terminationReason\":\"ERROR\",\"error\":\"quota\"");
        Assert.Equal(SessionPhase.Error, r.Store.Sessions[0].Phase);
        Assert.Contains("quota", r.Store.Sessions[0].Steps[^1].Title);
        Assert.NotEqual(Guid.Empty, id2);
    }
}

public class HookTimeoutTests
{
    [Fact]
    public void OrderingHoldsPerRequestKind()
    {
        Assert.True(HookTimeouts.ServerPermission < HookTimeouts.HelperPermission);
        Assert.True(HookTimeouts.HelperPermission < HookTimeouts.AgentPermission);
        Assert.True(HookTimeouts.ServerQuestion < HookTimeouts.HelperQuestion);
        Assert.True(HookTimeouts.HelperQuestion < HookTimeouts.AgentQuestion);
        Assert.Equal(114, HookTimeouts.ServerPermission);
        Assert.Equal(115, HookTimeouts.HelperPermission);
        Assert.Equal(120, HookTimeouts.AgentPermission);
        Assert.Equal(120, HookTimeouts.ServerQuestion);
        Assert.Equal(125, HookTimeouts.HelperQuestion);
        Assert.Equal(130, HookTimeouts.AgentQuestion);
        Assert.Equal(125, HookTimeouts.AgyApprovalAgent);
        Assert.Equal(10, HookTimeouts.EventAgent);
    }

    [Fact]
    public void OverrideReadsPositiveNumbersOnly()
    {
        Assert.Equal(3, HookTimeouts.Override("K", 114, _ => "3"));
        Assert.Equal(0.5, HookTimeouts.Override("K", 114, _ => "0.5"));
        Assert.Equal(114, HookTimeouts.Override("K", 114, _ => "0"));
        Assert.Equal(114, HookTimeouts.Override("K", 114, _ => "-2"));
        Assert.Equal(114, HookTimeouts.Override("K", 114, _ => "abc"));
        Assert.Equal(114, HookTimeouts.Override("K", 114, _ => null));
    }
}
