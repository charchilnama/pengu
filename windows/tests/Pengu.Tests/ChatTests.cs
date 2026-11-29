using System.Collections.Concurrent;
using System.Diagnostics;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Pengu.Core;
using Pengu.Platform.Chat;
using Xunit;

namespace Pengu.Tests;

// Port of Tests/ChatTests.swift (prompt, CLI arguments, stream-json parsing, path quoting, history, dictation merge),
// with Windows paths, plus Windows-only tests: path quoting and parent folders, the argument round trip through
// ProcessStartInfo.ArgumentList into a real child process (fake-claude.exe), UTF-8 line reading, exit codes, Stop, and
// the ChatSession (ChatModel) flow with a scripted runner.

public class ChatLogicTests
{
    // ---- quotePath (Mac cases, Windows paths) ----

    [Fact]
    public void QuotePath()
    {
        Assert.Equal(@"C:\Users\me\a.txt", ChatLogic.QuotePath(@"C:\Users\me\a.txt"));                    // plain path unchanged
        Assert.Equal("\"C:\\Users\\me\\My File.txt\"", ChatLogic.QuotePath(@"C:\Users\me\My File.txt"));  // space is quoted
        Assert.Equal("\"C:\\tmp\\it's\"", ChatLogic.QuotePath(@"C:\tmp\it's"));                           // a single quote needs no escape
        Assert.Equal("\"C:\\tmp\\a$b;c\"", ChatLogic.QuotePath(@"C:\tmp\a$b;c"));                         // shell characters quoted
        Assert.Equal("\"\"", ChatLogic.QuotePath(""));                                                   // empty quoted
        Assert.Equal("/Users/me/a.txt", ChatLogic.QuotePath("/Users/me/a.txt"));                          // forward slashes are fine too
    }

    [Fact]
    public void QuotePathWindowsRules()
    {
        Assert.Equal(@"\\server\share\f.txt", ChatLogic.QuotePath(@"\\server\share\f.txt"));              // UNC path unchanged
        Assert.Equal("\"C:\\Program Files (x86)\\x\"", ChatLogic.QuotePath(@"C:\Program Files (x86)\x"));
        Assert.Equal("\"C:\\a&b\\c\"", ChatLogic.QuotePath(@"C:\a&b\c"));                                 // cmd metacharacters quoted
        Assert.Equal("\"C:\\Users\\Zoë\\notes.md\"", ChatLogic.QuotePath(@"C:\Users\Zoë\notes.md"));      // non-ASCII quoted
        Assert.Equal(@"D:\", ChatLogic.QuotePath(@"D:\"));                                                // drive root unchanged
    }

    // ---- adding / readDirectories ----

    [Fact]
    public void AddingDedupesAndKeepsOrder()
    {
        Assert.Equal([@"C:\c", @"C:\a", @"C:\b"], ChatLogic.Adding([@"C:\a", @"C:\b", @"C:\a", ""], [@"C:\c"]));
        // Windows: same file in another case is a duplicate.
        Assert.Equal([@"C:\Docs\A.txt"], ChatLogic.Adding([@"c:\docs\a.txt"], [@"C:\Docs\A.txt"]));
    }

    [Fact]
    public void ReadDirectories()
    {
        var dirs = ChatLogic.ReadDirectories([@"C:\x\y\f.txt", @"C:\x\z", @"C:\x\y\g.txt"], p => p == @"C:\x\z");
        Assert.Equal([@"C:\x\y", @"C:\x\z"], dirs);   // parent of files, folder itself, deduped
        Assert.Equal([@"C:\X\Y"], ChatLogic.ReadDirectories([@"C:\X\Y\a.txt", @"c:\x\y\b.txt"], _ => false));   // case-insensitive dedupe
    }

    [Fact]
    public void ParentFolderWindowsRules()
    {
        Assert.Equal(@"C:\", ChatLogic.ParentFolder(@"C:\a.txt"));        // drive root keeps its backslash
        Assert.Equal(@"C:\x", ChatLogic.ParentFolder(@"C:\x\a.txt"));
        Assert.Equal(@"C:\x", ChatLogic.ParentFolder(@"C:\x\y\"));        // trailing separator ignored
        Assert.Equal("C:/x", ChatLogic.ParentFolder("C:/x/a.txt"));       // forward slashes
        Assert.Equal(@"\\srv\share", ChatLogic.ParentFolder(@"\\srv\share\f.txt"));
        Assert.Equal("", ChatLogic.ParentFolder("a.txt"));
        Assert.Equal("", ChatLogic.ParentFolder(""));
        Assert.Equal("/", ChatLogic.ParentFolder("/a"));
    }

    [Fact]
    public void DisplayName()
    {
        Assert.Equal("My File.txt", ChatLogic.DisplayName(@"C:\Users\me\My File.txt"));
        Assert.Equal("proj", ChatLogic.DisplayName(@"C:\src\proj\"));
        Assert.Equal(@"C:\", ChatLogic.DisplayName(@"C:\"));
    }

    // ---- prompt ----

    [Fact]
    public void Prompt()
    {
        Assert.Equal("hi", ChatLogic.BuildPrompt("  hi  ", []));
        var p = ChatLogic.BuildPrompt("what is this", [@"C:\a\b.txt", @"C:\a\my c.txt"]);
        Assert.Equal("what is this\n\nAttached paths:\n- C:\\a\\b.txt\n- \"C:\\a\\my c.txt\"", p);
        Assert.StartsWith("Please look at this:", ChatLogic.BuildPrompt("", [@"C:\a"]));
        Assert.Equal(ChatLogic.MaxPromptCharacters, ChatLogic.BuildPrompt(new string('x', 9000), []).Length);
    }

    // ---- arguments ----

    [Fact]
    public void Arguments()
    {
        var a1 = ChatLogic.Arguments("-hi", "S1", true, [@"C:\d"]);
        Assert.Equal("-p", a1[0]);
        Assert.Equal(["--", "-hi"], a1[^2..]);                                         // prompt after -- terminator
        Assert.True(a1.Contains("--session-id") && !a1.Contains("--resume"));           // first turn creates session id
        Assert.True(a1.Contains("--add-dir") && a1.Contains(@"C:\d"));
        var a2 = ChatLogic.Arguments("again", "S1", false, []);
        Assert.True(a2.Contains("--resume") && !a2.Contains("--session-id"));           // later turn resumes
        Assert.True(a2.Contains("Read,Glob,Grep") && !a2.Contains("Bash") && !a2.Contains("Edit") && !a2.Contains("PowerShell"));
        int i = a2.IndexOf("--setting-sources");
        Assert.Equal("", a2[i + 1]);                                                    // settings (hooks) not loaded
        Assert.DoesNotContain("api", string.Join(" ", a2).ToLowerInvariant());          // no api key anywhere
    }

    [Fact]
    public void CliCandidatesAndVersions()
    {
        Assert.Equal(Path.Combine(@"C:\h", ".local", "bin", "claude.exe"), ChatLogic.CliCandidates(@"C:\h")[0]);
        Assert.All(ChatLogic.CliCandidates(@"C:\h"), c => Assert.EndsWith(".exe", c));   // never a .cmd shim
        Assert.Equal(["2.1.330", "2.1.99", "2.0.0"], ChatLogic.VersionFoldersNewestFirst(["2.1.99", "junk", "2.1.330", "2.0.0", ""]));
    }

    [Fact]
    public void SessionVariablesAreNotInherited()
    {
        foreach (var n in new[] { "CLAUDECODE", "CLAUDE_CODE_SESSION_ID", "claude_code_entrypoint", "CLAUDE_AGENT_SDK_VERSION", "CLAUDE_PID" })
            Assert.True(ChatLogic.IsInheritedSessionVariable(n), n);
        foreach (var n in new[] { "CLAUDE_CONFIG_DIR", "PATH", "USERPROFILE", "ANTHROPIC_API_KEY", "HTTPS_PROXY" })
            Assert.False(ChatLogic.IsInheritedSessionVariable(n), n);   // the user's own settings stay
    }

    // ---- stream parsing ----

    [Fact]
    public void StreamParsing()
    {
        Assert.Equal(new ChatStreamEvent.TextDelta("Hi there,"), ChatLogic.ParseStreamLine("""{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi there,"}},"session_id":"s"}"""));
        Assert.Equal(new ChatStreamEvent.ToolStart("Read"), ChatLogic.ParseStreamLine("""{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t","name":"Read","input":{}}}}"""));
        Assert.Equal(new ChatStreamEvent.ThinkingStart(), ChatLogic.ParseStreamLine("""{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}}"""));
        Assert.Equal(new ChatStreamEvent.AssistantText("Hello world"), ChatLogic.ParseStreamLine("""{"type":"assistant","message":{"content":[{"type":"text","text":"Hello "},{"type":"text","text":"world"}]}}"""));
        Assert.Equal(new ChatStreamEvent.Session("abc"), ChatLogic.ParseStreamLine("""{"type":"system","subtype":"init","session_id":"abc","tools":[]}"""));
        Assert.Null(ChatLogic.ParseStreamLine("""{"type":"system","subtype":"hook_started"}"""));
        Assert.Equal(new ChatStreamEvent.Result("fine", false, "abc"), ChatLogic.ParseStreamLine("""{"type":"result","subtype":"success","is_error":false,"result":"fine","session_id":"abc"}"""));
        Assert.Equal(new ChatStreamEvent.Result("boom", true, null), ChatLogic.ParseStreamLine("""{"type":"result","subtype":"error_during_execution","is_error":true,"result":"boom"}"""));
        Assert.Equal(new ChatStreamEvent.Result("x", true, null), ChatLogic.ParseStreamLine("""{"type":"result","subtype":"error_max_turns","result":"x"}"""));   // no is_error: subtype decides
        Assert.True(ChatLogic.ParseStreamLine("not json") == null && ChatLogic.ParseStreamLine("") == null && ChatLogic.ParseStreamLine("{broken") == null);
        Assert.Null(ChatLogic.ParseStreamLine("""{"type":"rate_limit_event"}"""));
    }

    /// <summary>What claude 2.1.330 printed on this Windows laptop for `-p` when not signed in (fields trimmed):
    /// the text comes as an assistant message, then a result with is_error true and subtype "success".</summary>
    [Fact]
    public void NotLoggedInResultFromRealCli()
    {
        var r = ChatLogic.ParseStreamLine("""{"duration_api_ms":0,"stop_reason":"stop_sequence","session_id":"s","total_cost_usd":0,"is_error":true,"num_turns":1,"subtype":"success","result":"Not logged in · Please run /login","type":"result"}""");
        Assert.Equal(new ChatStreamEvent.Result("Not logged in · Please run /login", true, "s"), r);
        Assert.Equal(ChatLogic.NotLoggedInMessage, ChatLogic.FriendlyResultError("Not logged in · Please run /login"));
        Assert.Equal("boom", ChatLogic.FriendlyResultError("boom"));
        Assert.Equal("Claude reported an error.", ChatLogic.FriendlyResultError(" "));
    }

    // ---- line buffer ----

    static byte[] U(string s) => Encoding.UTF8.GetBytes(s);

    [Fact]
    public void LineBuffer()
    {
        var lb = new LineBuffer();
        var got = lb.Feed(U("{\"a\":1}\n{\"b\""));
        got.AddRange(lb.Feed(U(":2}\nlast")));
        Assert.Equal(["{\"a\":1}", "{\"b\":2}"], got);                     // joins split chunks
        Assert.Equal("last", lb.Flush());
        Assert.Null(lb.Flush());                                         // the unterminated tail once
        Assert.Equal(["héllo ✓"], new LineBuffer().Feed(U("héllo ✓\n")));
        var lb3 = new LineBuffer();
        var bytes = U("é\n");
        Assert.Empty(lb3.Feed(bytes.AsSpan(0, 1)));
        Assert.Equal(["é"], lb3.Feed(bytes.AsSpan(1)));                  // multibyte char split across chunks
        Assert.Equal(["a", "b"], new LineBuffer().Feed(U("a\r\nb\r\n")));   // Windows: CRLF tolerated
        Assert.Equal(["x"], new LineBuffer().Feed(U("\n\nx\n")));          // empty lines skipped
    }

    // ---- history ----

    [Fact]
    public void History()
    {
        var msgs = Enumerable.Range(0, 60).Select(i => new ChatMessage(ChatRole.User, $"m{i}")).ToList();
        var t = ChatLogic.Trimmed(msgs);
        Assert.True(t.Count == 40 && t[0].Text == "m20" && t[^1].Text == "m59");
        Assert.Equal(3, ChatLogic.Trimmed(msgs.Take(3).ToList()).Count);
    }

    // ---- errors / reactions / dictation / prefs ----

    [Fact]
    public void ErrorsReactionsDictationPrefs()
    {
        Assert.Contains("not logged in", ChatLogic.FriendlyError("Error: not logged in", 1));
        Assert.Contains("3", ChatLogic.FriendlyError("", 3));
        Assert.Equal(400, ChatLogic.FriendlyError(new string('z', 1000), 1).Length);
        Assert.True(ChatLogic.Reaction(ChatPhase.Sent) == "thinking" && ChatLogic.Reaction(ChatPhase.Streaming) == "typing"
                    && ChatLogic.Reaction(ChatPhase.Finished) == "love" && ChatLogic.Reaction(ChatPhase.Failed) == "surprised");
        Assert.Equal("hello", ChatLogic.MergeDictation("", "hello"));
        Assert.Equal("see this", ChatLogic.MergeDictation("see", " this "));
        Assert.Equal("see this", ChatLogic.MergeDictation("see ", "this"));
        Assert.Equal("keep", ChatLogic.MergeDictation("keep", ""));
        // Chat and dictation default on, also when the settings file has no "Chat" values yet.
        var d = new ChatPrefs();
        Assert.True(d.ChatEnabled && d.DictationEnabled);
        Assert.True(JsonSerializer.Deserialize<ChatPrefs>("{}")!.ChatEnabled);
        Assert.False(JsonSerializer.Deserialize<ChatPrefs>("""{"ChatEnabled":false}""")!.ChatEnabled);
    }
}

/// <summary>Opt-in (Explicit): the real ChatSession + ClaudeRunner + ClaudeLocator against the user's signed-in claude.
/// Uses the user's Claude subscription (three tiny turns). Run with:
/// dotnet test --project tests\Pengu.Tests -c Release -- --filter-class Pengu.Tests.LiveClaudeTests --explicit only
/// from a shell without the CLAUDE_* / ANTHROPIC_* variables of a Claude Code session.</summary>
[Collection("Child processes")]
public class LiveClaudeTests
{
    [Fact(Explicit = true)]
    public void TwoTurnsAndAnAttachedFile()
    {
        Assert.Null(Environment.GetEnvironmentVariable("ANTHROPIC_BASE_URL"));   // never borrow a Claude session's connection
        var ui = new ConcurrentQueue<Action>();
        var log = new List<string>();
        var reactions = new List<string>();
        var chat = new ChatSession(() => new ClaudeRunner(), ClaudeLocator.Locate, ui.Enqueue, Directory.Exists) { Log = log.Add };
        chat.React += reactions.Add;
        string Turn(string text, params string[] attach)
        {
            chat.AddAttachments(attach);
            chat.Input = text;
            chat.Send();
            var sw = Stopwatch.StartNew();
            while (sw.Elapsed.TotalSeconds < 180)
            {
                while (ui.TryDequeue(out var a)) a();
                if (!chat.IsSending) break;
                Thread.Sleep(20);
            }
            Assert.False(chat.IsSending, "turn timed out");
            var last = chat.Messages[^1];
            Assert.True(last.Role == ChatRole.Assistant, $"{last.Role}: {last.Text}");
            return last.Text;
        }
        string a1 = Turn("Please remember the number 7341. Reply with just OK.");
        string a2 = Turn("What number did I ask you to remember? Reply with just the number.");
        Assert.Contains("7341", a2);                                            // the second turn resumed the session
        string dir = Path.Combine(Path.GetTempPath(), $"pengu chat test {Guid.NewGuid():N}");
        Directory.CreateDirectory(dir);
        string file = Path.Combine(dir, "secret word.txt");                     // a space: quoted path in the prompt
        File.WriteAllText(file, "The secret word is pinecone-42.");
        try
        {
            string a3 = Turn("What is the secret word in this file? Reply with just the word.", file);
            Assert.Contains("pinecone-42", a3);                                 // Read worked through --add-dir
        }
        finally { try { Directory.Delete(dir, true); } catch { } }
        Assert.Equal(6, chat.Messages.Count);
        Assert.Equal(["thinking", "typing", "love"], reactions.Take(3));
        TestContext.Current.SendDiagnosticMessage($"replies: [{a1}] [{a2}] | log: {string.Join(" / ", log)}");
    }
}

public class DropOutlineTests
{
    [Fact]
    public void OutlineMatchesTheMacLook()
    {
        int w = 200, h = 240;
        double s = 1.25;
        var px = DropOutline.Render(w, h, s, (0, 120, 212));
        byte A(int x, int y) => px[(y * w + x) * 4 + 3];
        Assert.Equal(0, A(0, 0));                                   // outside the inset: transparent
        Assert.Equal(0, A(2, h / 2));
        Assert.InRange(A(w / 2, h / 2), 24, 28);                    // 10 % fill inside
        Assert.Equal(0, A(8, 8));                                   // the rounded corner leaves the corner clear
        // Along the left edge (x at the inset, the stroke's centre) dashes and gaps alternate.
        int sx = (int)(DropOutline.Inset * s);
        var edge = Enumerable.Range(60, 100).Select(y => A(sx, y)).ToList();
        Assert.True(edge.Max() >= 200, $"stroke alpha {edge.Max()}");   // 90 % stroke (anti-aliased)
        Assert.True(edge.Min() <= 40, $"gap alpha {edge.Min()}");       // gaps show only the fill
        // Premultiplied: no colour channel above alpha.
        for (int i = 0; i < px.Length; i += 4) Assert.True(px[i] <= px[i + 3] && px[i + 1] <= px[i + 3] && px[i + 2] <= px[i + 3]);
        Assert.Empty(DropOutline.Render(0, 10, 1, (1, 2, 3)));
    }

    [Fact]
    public void ArcLengthRunsClockwiseAroundTheEdge()
    {
        double ax = 50, ay = 80, r = 10;
        var top = DropOutline.DistanceAndArc(0, -(ay + r), ax, ay, r);
        Assert.Equal(0, top.Distance, 6);
        Assert.Equal(ax, top.Arc, 6);                               // middle of the top edge
        var right = DropOutline.DistanceAndArc(ax + r + 3, 0, ax, ay, r);
        Assert.Equal(3, right.Distance, 6);
        Assert.Equal(2 * ax + Math.PI / 2 * r + ay, right.Arc, 6);
        Assert.True(DropOutline.DistanceAndArc(0, 0, ax, ay, r).Distance < 0);
        double perimeter = 4 * ax + 4 * ay + 2 * Math.PI * r;
        var nearEnd = DropOutline.DistanceAndArc(-(ax + r), -ay + 0.01, ax, ay, r);   // left edge, just below the top-left arc
        Assert.InRange(nearEnd.Arc, perimeter - Math.PI / 2 * r - 0.1, perimeter - Math.PI / 2 * r);
    }
}

/// <summary>These tests start child processes: they run alone, after the parallel tests, so they never slow down the
/// timing checks of HookTransportTests (seen once: NoPenguRunningIsSilentAndFast took 1071 ms against its 800 ms limit
/// while fake-claude runs were in flight).</summary>
[CollectionDefinition("Child processes", DisableParallelization = true)]
public sealed class ChildProcessCollection;

/// <summary>The real ClaudeRunner against fake-claude.exe (tests/FakeClaude): a real child process, real pipes.</summary>
[Collection("Child processes")]
public class ClaudeRunnerTests
{
    static string FakePath
    {
        get
        {
            var roots = new[]
            {
                Path.Combine(Repo.Root, "windows", "tests", "FakeClaude", "bin"),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "FakeClaude")),
            };
            return roots.Where(Directory.Exists)
                .SelectMany(r => Directory.GetFiles(r, "fake-claude.exe", SearchOption.AllDirectories))
                .OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault()
                ?? throw new FileNotFoundException("fake-claude.exe not built");
        }
    }

    /// <summary>Runs fake-claude through ClaudeRunner in one mode; returns the outcome, events and what the child saw.</summary>
    static async Task<(ChatOutcome Outcome, List<ChatStreamEvent> Events, JsonObject? Seen)> RunFake(string mode, IReadOnlyList<string> args)
    {
        string outFile = Path.Combine(Path.GetTempPath(), $"pengu-fake-claude-{Guid.NewGuid():N}.json");
        // fake-claude reads its mode from the environment it inherits (FAKE_* is not stripped).
        lock (EnvGate)
        {
            Environment.SetEnvironmentVariable("FAKE_CLAUDE_MODE", mode);
            Environment.SetEnvironmentVariable("FAKE_CLAUDE_OUT", outFile);
            Environment.SetEnvironmentVariable("CLAUDECODE", "1");                 // as inside a Claude Code session
            Environment.SetEnvironmentVariable("CLAUDE_CODE_ENTRYPOINT", "test");
            Environment.SetEnvironmentVariable("CLAUDE_CONFIG_DIR_PENGU_TEST", "kept");
        }
        var events = new ConcurrentQueue<ChatStreamEvent>();
        var runner = new ClaudeRunner();
        var task = runner.Run(new ClaudeCli(FakePath), args, events.Enqueue);
        if (mode == "hang")
        {
            var sw = Stopwatch.StartNew();
            while (events.IsEmpty && sw.Elapsed.TotalSeconds < 10) await Task.Delay(20);
            runner.Cancel();
        }
        var outcome = await task.WaitAsync(TimeSpan.FromSeconds(20));
        JsonObject? seen = File.Exists(outFile) ? JsonNode.Parse(File.ReadAllText(outFile)) as JsonObject : null;
        try { File.Delete(outFile); } catch { }
        return (outcome, events.ToList(), seen);
    }
    static readonly object EnvGate = new();

    [Fact]
    public async Task ArgumentsReachTheChildExactly()
    {
        // ProcessStartInfo.ArgumentList quoting, parsed back by a real child: empty strings, quotes, backslashes before
        // quotes and at the end, newlines, cmd metacharacters, % variables, a leading dash, non-ASCII.
        string tricky = "say \"hi\" \\\"there\\\" & | < > ^ %PATH% !x! 'q'\nline two\ttab é 🐧 C:\\dir\\";
        var args = ChatLogic.Arguments(tricky, "11111111-2222-4333-8444-555555555555", true, [@"C:\Program Files (x86)\a b", @"C:\x\"]);
        var (outcome, _, seen) = await RunFake("stream", args);
        Assert.Equal(ChatOutcomeKind.Finished, outcome.Kind);
        Assert.NotNull(seen);
        var got = seen!["args"]!.AsArray().Select(n => n!.GetValue<string>()).ToList();
        Assert.Equal(args, got);
        Assert.Equal("", got[got.IndexOf("--setting-sources") + 1]);
        Assert.Equal(tricky, got[^1]);
    }

    [Fact]
    public async Task ChildDoesNotInheritSessionVariables()
    {
        var (_, _, seen) = await RunFake("stream", ["-p"]);
        var env = seen!["env"]!.AsArray().Select(n => n!.GetValue<string>()).ToList();
        Assert.DoesNotContain(env, ChatLogic.IsInheritedSessionVariable);
        Assert.Contains("CLAUDE_CONFIG_DIR_PENGU_TEST", env);   // other variables are passed through
        Assert.Equal(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile).TrimEnd('\\'), seen["cwd"]!.GetValue<string>().TrimEnd('\\'));
        Assert.True(seen["stdinClosed"]!.GetValue<bool>());
    }

    [Fact]
    public async Task StreamIsReadAsUtf8Lines()
    {
        var (outcome, events, _) = await RunFake("stream", ["--session-id", "sid-1", "--", "hi"]);
        Assert.Equal(ChatOutcomeKind.Finished, outcome.Kind);
        Assert.Equal(new ChatStreamEvent.Session("sid-1"), events[0]);
        Assert.Equal(new ChatStreamEvent.ToolStart("Read"), events[1]);
        Assert.Equal("Héllo from 🐧", string.Concat(events.OfType<ChatStreamEvent.TextDelta>().Select(d => d.Text)));
        Assert.Equal(new ChatStreamEvent.AssistantText("Héllo from 🐧"), events.OfType<ChatStreamEvent.AssistantText>().Single());
        Assert.Equal(new ChatStreamEvent.Result("Héllo from 🐧", false, "sid-1"), events[^1]);   // unterminated last line
    }

    [Fact]
    public async Task FailuresAndStop()
    {
        var (o1, _, _) = await RunFake("stderr-fail", ["-p"]);
        Assert.Equal(ChatOutcome.Failed(ChatLogic.NotLoggedInMessage), o1);
        var (o2, _, _) = await RunFake("crash", ["-p"]);
        Assert.Equal(ChatOutcome.Failed("Claude stopped unexpectedly (exit code 3)."), o2);
        var (o3, ev3, _) = await RunFake("not-logged-in", ["-p"]);
        Assert.Equal(ChatOutcomeKind.Finished, o3.Kind);   // exit 1 but a result line arrived: the result carries the error
        Assert.Contains(ev3, e => e is ChatStreamEvent.Result { IsError: true });
        var sw = Stopwatch.StartNew();
        var (o4, _, _) = await RunFake("hang", ["-p"]);
        Assert.Equal(ChatOutcomeKind.Cancelled, o4.Kind);
        Assert.True(sw.Elapsed.TotalSeconds < 15, $"stop took {sw.Elapsed.TotalSeconds:F1} s");
        var o5 = await new ClaudeRunner().Run(new ClaudeCli(@"C:\nope\claude.exe"), ["-p"], _ => { });
        Assert.Equal(ChatOutcomeKind.Failed, o5.Kind);
        Assert.StartsWith("Could not start Claude", o5.Message);
    }

    [Fact]
    public void DesktopAppCopyPicksNewestVersion()
    {
        string root = Path.Combine(Path.GetTempPath(), $"pengu-locator-{Guid.NewGuid():N}");
        try
        {
            string cc = Path.Combine(root, "Claude-Data", "claude_abc", "claude-code");
            foreach (var (v, withExe) in new[] { ("2.1.99", true), ("2.1.330", true), ("2.2.0", false), ("notes", true) })
            {
                string h = Path.Combine(cc, v, "hash1");
                Directory.CreateDirectory(h);
                if (withExe) File.WriteAllText(Path.Combine(h, "claude.exe"), "");
            }
            var found = ClaudeLocator.DesktopAppCopy(root);
            Assert.Equal(Path.Combine(cc, "2.1.330", "hash1", "claude.exe"), found?.Executable);   // 2.2.0 has no exe yet
            Assert.Null(ClaudeLocator.DesktopAppCopy(Path.Combine(root, "none")));
        }
        finally { try { Directory.Delete(root, true); } catch { } }
    }
}

/// <summary>ChatSession (Mac: ChatModel) with a scripted runner and a manual "UI thread" queue.</summary>
public class ChatSessionTests
{
    sealed class ScriptRunner(Func<IReadOnlyList<string>, Action<ChatStreamEvent>, Task<ChatOutcome>> script) : IChatRunner
    {
        public bool Cancelled;
        public Task<ChatOutcome> Run(ClaudeCli cli, IReadOnlyList<string> arguments, Action<ChatStreamEvent> onEvent) => script(arguments, onEvent);
        public void Cancel() => Cancelled = true;
    }

    sealed class Rig
    {
        public readonly ConcurrentQueue<Action> Ui = new();
        public readonly List<string> Reactions = [];
        public readonly List<List<string>> Calls = [];
        public Func<IReadOnlyList<string>, Action<ChatStreamEvent>, Task<ChatOutcome>> Script = (_, _) => Task.FromResult(ChatOutcome.Finished);
        public ClaudeCli? Cli = new(@"C:\fake\claude.exe");
        public ScriptRunner? LastRunner;
        public readonly ChatSession Chat;

        public Rig()
        {
            Chat = new ChatSession(() => LastRunner = new ScriptRunner((a, e) => { lock (Calls) Calls.Add(a.ToList()); return Script(a, e); }),
                                   () => Cli, Ui.Enqueue, p => p.EndsWith("dir"));
            Chat.React += Reactions.Add;
        }

        /// <summary>Runs posted UI actions until the turn is over.</summary>
        public void Pump()
        {
            var sw = Stopwatch.StartNew();
            while (sw.Elapsed.TotalSeconds < 10)
            {
                while (Ui.TryDequeue(out var a)) a();
                if (!Chat.IsSending) return;
                Thread.Sleep(5);
            }
            throw new TimeoutException("turn did not finish");
        }
    }

    static Task<ChatOutcome> Reply(Action<ChatStreamEvent> e, string sid, params string[] deltas)
    {
        e(new ChatStreamEvent.Session(sid));
        foreach (var d in deltas) e(new ChatStreamEvent.TextDelta(d));
        e(new ChatStreamEvent.Result(string.Concat(deltas), false, sid));
        return Task.FromResult(ChatOutcome.Finished);
    }

    [Fact]
    public void TwoTurnChat()
    {
        var r = new Rig();
        r.Script = (a, e) => Reply(e, r.Chat.SessionId, "Hi ", "there");
        Assert.False(r.Chat.CanSend);
        r.Chat.Input = "  hello  ";
        Assert.True(r.Chat.CanSend);
        r.Chat.Send();
        Assert.True(r.Chat.IsSending && !r.Chat.CanSend && r.Chat.Input == "" && r.Chat.Activity == "Thinking");
        r.Pump();
        Assert.Equal([ChatRole.User, ChatRole.Assistant], r.Chat.Messages.Select(m => m.Role));
        Assert.Equal("hello", r.Chat.Messages[0].Text);
        Assert.Equal("Hi there", r.Chat.Messages[1].Text);
        Assert.Equal(["thinking", "typing", "love"], r.Reactions);
        Assert.Contains("--session-id", r.Calls[0]);
        Assert.Equal(r.Chat.SessionId, r.Calls[0][r.Calls[0].IndexOf("--session-id") + 1]);

        r.Script = (a, e) => Reply(e, r.Chat.SessionId, "Again!");
        r.Chat.Input = "and again";
        r.Chat.Send();
        r.Pump();
        Assert.Equal(4, r.Chat.Messages.Count);
        Assert.Contains("--resume", r.Calls[1]);                      // second turn resumes the same session
        Assert.Equal(r.Chat.SessionId, r.Calls[1][r.Calls[1].IndexOf("--resume") + 1]);
        Assert.Equal("and again", r.Calls[1][^1]);
    }

    [Fact]
    public void AttachmentsGoIntoThePromptAndAddDir()
    {
        var r = new Rig();
        r.Chat.AddAttachments([@"C:\w\my dir", @"C:\w\a.txt", @"c:\W\A.TXT"]);
        Assert.Equal(2, r.Chat.Attachments.Count);
        Assert.True(r.Chat.CanSend);                                  // attachments alone can be sent
        r.Chat.RemoveAttachment(@"C:\w\a.txt");
        r.Chat.AddAttachments([@"C:\w\b.txt"]);
        r.Script = (a, e) => Reply(e, "s", "ok");
        r.Chat.Send();
        r.Pump();
        var args = r.Calls[0];
        Assert.Equal("Please look at this:\n\nAttached paths:\n- \"C:\\w\\my dir\"\n- C:\\w\\b.txt", args[^1]);
        var dirs = args.Select((x, i) => (x, i)).Where(t => t.x == "--add-dir").Select(t => args[t.i + 1]).ToList();
        Assert.Equal([@"C:\w\my dir", @"C:\w"], dirs);
        Assert.Equal([@"C:\w\my dir", @"C:\w\b.txt"], r.Chat.Messages[0].Attachments);
        Assert.Empty(r.Chat.Attachments);
    }

    [Fact]
    public void NotLoggedInShowsOneFriendlyError()
    {
        var r = new Rig();
        r.Script = (a, e) =>
        {
            e(new ChatStreamEvent.Session("s"));
            e(new ChatStreamEvent.AssistantText("Not logged in · Please run /login"));
            e(new ChatStreamEvent.Result("Not logged in · Please run /login", true, "s"));
            return Task.FromResult(ChatOutcome.Finished);
        };
        r.Chat.Input = "hi";
        r.Chat.Send();
        r.Pump();
        Assert.Equal([ChatRole.User, ChatRole.Error], r.Chat.Messages.Select(m => m.Role));
        Assert.Equal(ChatLogic.NotLoggedInMessage, r.Chat.Messages[1].Text);
        Assert.Equal(["thinking", "surprised"], r.Reactions);
    }

    [Fact]
    public void MissingCliAndFailures()
    {
        var r = new Rig { Cli = null };
        r.Chat.Input = "hi";
        r.Chat.Send();
        r.Pump();
        Assert.Equal(ChatLogic.CliMissingMessage, r.Chat.Messages[^1].Text);
        Assert.Empty(r.Calls);

        var r2 = new Rig();
        r2.Script = (a, e) => Task.FromResult(ChatOutcome.Failed("broke"));
        r2.Chat.Input = "hi";
        r2.Chat.Send();
        r2.Pump();
        Assert.Equal([ChatRole.User, ChatRole.Error], r2.Chat.Messages.Select(m => m.Role));   // empty reply bubble dropped
        Assert.Equal("broke", r2.Chat.Messages[1].Text);

        var r3 = new Rig();
        r3.Script = (a, e) => throw new InvalidOperationException("no");
        r3.Chat.Input = "hi";
        r3.Chat.Send();
        r3.Pump();
        Assert.Equal("Could not start Claude: no", r3.Chat.Messages[^1].Text);
    }

    [Fact]
    public void StopKeepsWhatWasSaidAndShowsNoError()
    {
        var r = new Rig();
        var gate = new TaskCompletionSource<ChatOutcome>();
        r.Script = (a, e) => { e(new ChatStreamEvent.TextDelta("partial")); return gate.Task; };
        r.Chat.Input = "long answer please";
        r.Chat.Send();
        SpinUntil(() => r.LastRunner != null && !r.Ui.IsEmpty);
        while (r.Ui.TryDequeue(out var a)) a();
        r.Chat.Cancel();
        Assert.True(r.LastRunner!.Cancelled);
        gate.SetResult(ChatOutcome.Cancelled);
        r.Pump();
        Assert.Equal([ChatRole.User, ChatRole.Assistant], r.Chat.Messages.Select(m => m.Role));
        Assert.Equal("partial", r.Chat.Messages[1].Text);
        Assert.Equal(["thinking", "typing"], r.Reactions);            // no love / surprised after Stop
    }

    [Fact]
    public void NewChatIgnoresTheCancelledTurn()
    {
        var r = new Rig();
        var gate = new TaskCompletionSource<ChatOutcome>();
        r.Script = (a, e) => gate.Task.ContinueWith(t => { e(new ChatStreamEvent.Session("old")); e(new ChatStreamEvent.TextDelta("late")); return t.Result; });
        r.Chat.Input = "hi";
        r.Chat.Send();
        string oldSid = r.Chat.SessionId;
        r.Chat.NewChat();
        Assert.Empty(r.Chat.Messages);
        Assert.NotEqual(oldSid, r.Chat.SessionId);
        gate.SetResult(ChatOutcome.Cancelled);
        r.Pump();
        Assert.Empty(r.Chat.Messages);                                // late text of the old turn is not shown
        r.Script = (a, e) => Reply(e, "new", "fresh");
        r.Chat.Input = "again";
        r.Chat.Send();
        r.Pump();
        Assert.Contains("--session-id", r.Calls[1]);                  // the new chat starts a new session, not --resume
    }

    [Fact]
    public void ToolAndThinkingActivity()
    {
        var r = new Rig();
        var seen = new List<string>();
        r.Chat.Changed += () => seen.Add(r.Chat.Activity);
        r.Script = (a, e) =>
        {
            e(new ChatStreamEvent.ToolStart("Read"));
            e(new ChatStreamEvent.ThinkingStart());
            e(new ChatStreamEvent.TextDelta("x"));
            return Task.FromResult(ChatOutcome.Finished);
        };
        r.Chat.Input = "hi";
        r.Chat.Send();
        r.Pump();
        Assert.Contains("Using Read", seen);
        Assert.Equal("", r.Chat.Activity);
    }

    [Fact]
    public void HistoryIsTrimmed()
    {
        var r = new Rig();
        r.Script = (a, e) => Reply(e, "s", "ok");
        for (int i = 0; i < 25; i++) { r.Chat.Input = $"m{i}"; r.Chat.Send(); r.Pump(); }
        Assert.Equal(ChatLogic.MaxMessages, r.Chat.Messages.Count);
        Assert.Equal("m24", r.Chat.Messages[^2].Text);
    }

    static void SpinUntil(Func<bool> cond)
    {
        var sw = Stopwatch.StartNew();
        while (!cond() && sw.Elapsed.TotalSeconds < 10) Thread.Sleep(5);
    }
}
