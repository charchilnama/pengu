using System.Diagnostics;
using System.Security.Principal;
using System.Text;
using System.Text.Json.Nodes;
using Pengu.Platform.Agents;
using Xunit;

namespace Pengu.Tests;

/// <summary>
/// End to end: the real pengu-hook.exe (built next to the tests) talks to the real HookPipeServer over a private test
/// pipe (PENGU_PIPE), with the Mac protocol (Mac: Tests/test-hook-transport.sh). Short timeouts via the env overrides.
/// </summary>
public class HookTransportTests
{
    static string HelperPath
    {
        get
        {
            // Normal build: src/Pengu.Hook/bin/<cfg>/net10.0/win-x64/pengu-hook.exe. With --artifacts-path:
            // <artifacts>/bin/Pengu.Hook/<cfg>.../pengu-hook.exe, two levels above this test binary.
            var roots = new[]
            {
                Path.Combine(Repo.Root, "windows", "src", "Pengu.Hook", "bin"),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "Pengu.Hook")),
            };
            var hits = roots.Where(Directory.Exists)
                .SelectMany(r => Directory.GetFiles(r, "pengu-hook.exe", SearchOption.AllDirectories))
                .Where(p => !p.Contains($"{Path.DirectorySeparatorChar}publish{Path.DirectorySeparatorChar}"))
                .OrderByDescending(File.GetLastWriteTimeUtc).ToArray();
            return hits.Length > 0 ? hits[0] : throw new FileNotFoundException("build windows/src/Pengu.Hook first");
        }
    }

    sealed record Run(int ExitCode, string Stdout, double Ms);

    static async Task<Run> Helper(string pipe, string stdin, string args = "", Dictionary<string, string>? env = null)
    {
        var psi = new ProcessStartInfo(HelperPath, args)
        {
            RedirectStandardInput = true, RedirectStandardOutput = true, UseShellExecute = false, CreateNoWindow = true,
            StandardOutputEncoding = Encoding.UTF8,
        };
        psi.Environment["PENGU_PIPE"] = pipe;
        foreach (var (k, v) in env ?? []) psi.Environment[k] = v;
        var sw = Stopwatch.StartNew();
        using var p = Process.Start(psi)!;
        var bytes = Encoding.UTF8.GetBytes(stdin);
        await p.StandardInput.BaseStream.WriteAsync(bytes);
        p.StandardInput.Close();
        var outTask = p.StandardOutput.ReadToEndAsync();
        if (!p.WaitForExit(20000)) { p.Kill(); throw new TimeoutException("helper hung"); }
        return new Run(p.ExitCode, (await outTask).Trim(), sw.Elapsed.TotalMilliseconds);
    }

    static (HookPipeServer server, List<HookPipeMessage> got, List<Guid> gone, string pipe) Server(Action<HookPipeServer, HookPipeMessage>? onMessage = null)
    {
        // Known product limit, not a test quirk: an elevated helper rejects the pipe (CurrentUserOnly compares the pipe
        // owner with the token's owner, which is Administrators when elevated; the server sets the user). CI runs elevated.
        Assert.SkipWhen(new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator),
            "elevated process: pengu-hook cannot connect (known limit)");
        string pipe = "pengu-test-" + Guid.NewGuid().ToString("N");
        var got = new List<HookPipeMessage>();
        var gone = new List<Guid>();
        HookPipeServer? s = null;
        s = new HookPipeServer(m => { lock (got) got.Add(m); onMessage?.Invoke(s!, m); }, id => { lock (gone) gone.Add(id); }, pipe);
        s.Start();
        Thread.Sleep(150);
        return (s, got, gone, pipe);
    }

    const string Event = """{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"C:\\Users\\x\\proj","tool_name":"Bash","tool_input":{"command":"ls"}}""";
    const string Permission = """{"hook_event_name":"PermissionRequest","session_id":"s1","cwd":"C:/w/proj","tool_name":"Bash","tool_input":{"command":"rm -rf build"},"permission_suggestions":[{"type":"addRules","rules":[{"toolName":"Bash"}]}]}""";
    const string Question = """{"hook_event_name":"PreToolUse","session_id":"s1","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which?","options":[{"label":"A"},{"label":"B"}]}]}}""";

    [Fact]
    public async Task EventIsDeliveredWithPenguEnvAndPrintsNothing()
    {
        var (s, got, _, pipe) = Server();
        using (s)
        {
            var r = await Helper(pipe, Event);
            Assert.Equal(0, r.ExitCode);
            Assert.Equal("", r.Stdout);
            await Task.Delay(100);
            var m = Assert.Single(got);
            Assert.Equal("event", m.Kind);
            Assert.Null(m.RequestId);
            var env = m.Payload["pengu_env"]!.AsObject();
            Assert.Equal("claude", (string?)env["agent"]);
            Assert.Equal("C:\\Users\\x\\proj", (string?)env["cwd"]);
            Assert.Equal("windows", (string?)env["platform"]);
        }
    }

    [Theory]
    [InlineData("allow", "allow", false)]
    [InlineData("deny", "deny", false)]
    [InlineData("always", "allow", true)]
    public async Task PermissionDecisionBecomesHookOutput(string decision, string behavior, bool updated)
    {
        var (s, got, _, pipe) = Server((srv, m) => { if (m.RequestId is Guid id) srv.RespondPermission(id, decision); });
        using (s)
        {
            var r = await Helper(pipe, Permission);
            Assert.Equal(0, r.ExitCode);
            var o = JsonNode.Parse(r.Stdout)!["hookSpecificOutput"]!;
            Assert.Equal("PermissionRequest", (string?)o["hookEventName"]);
            Assert.Equal(behavior, (string?)o["decision"]!["behavior"]);
            Assert.Equal(updated, o["decision"]!["updatedPermissions"] != null);
            if (decision == "deny") Assert.Equal("Denied from Pengu", (string?)o["decision"]!["message"]);
            Assert.Equal("permission", Assert.Single(got).Kind);
        }
    }

    [Fact]
    public async Task CodexAlwaysIsAPlainAllow()
    {
        var (s, _, _, pipe) = Server((srv, m) => { if (m.RequestId is Guid id) srv.RespondPermission(id, "always"); });
        using (s)
        {
            var r = await Helper(pipe, Permission, "--agent codex");
            var d = JsonNode.Parse(r.Stdout)!["hookSpecificOutput"]!["decision"]!;
            Assert.Equal("allow", (string?)d["behavior"]);
            Assert.Null(d["updatedPermissions"]);
        }
    }

    [Fact]
    public async Task QuestionAnswersGoIntoUpdatedInput()
    {
        var (s, _, _, pipe) = Server((srv, m) =>
        {
            if (m.RequestId is Guid id) srv.RespondQuestion(id, new Dictionary<string, string> { ["Which?"] = "B" });
        });
        using (s)
        {
            var r = await Helper(pipe, Question, "--ask");
            var o = JsonNode.Parse(r.Stdout)!["hookSpecificOutput"]!;
            Assert.Equal("allow", (string?)o["permissionDecision"]);
            Assert.Equal("B", (string?)o["updatedInput"]!["answers"]!["Which?"]);
            Assert.Equal("Which?", (string?)o["updatedInput"]!["questions"]![0]!["question"]);
        }
    }

    [Fact]
    public async Task ReleaseAndServerTimeoutPrintNothing()
    {
        var (s, _, gone, pipe) = Server((srv, m) => { if (m.RequestId is Guid id) srv.Release(id); });
        using (s)
        {
            var r = await Helper(pipe, Permission);
            Assert.Equal(0, r.ExitCode);
            Assert.Equal("", r.Stdout);
        }
        // Server-side timeout: nobody answers; the server gives up first (1 s) and reports the request as abandoned.
        Environment.SetEnvironmentVariable("PENGU_PERMISSION_TIMEOUT", "1");
        try
        {
            var (s2, got2, gone2, pipe2) = Server();
            using (s2)
            {
                var r = await Helper(pipe2, Permission, "", new() { ["PENGU_PERMISSION_WAIT"] = "3" });
                Assert.Equal("", r.Stdout);
                await Task.Delay(200);
                Assert.Equal(Assert.Single(got2).RequestId, Assert.Single(gone2));
            }
        }
        finally { Environment.SetEnvironmentVariable("PENGU_PERMISSION_TIMEOUT", null); }
    }

    [Fact]
    public async Task NoPenguRunningIsSilentAndFast()
    {
        var r = await Helper("pengu-test-nobody-" + Guid.NewGuid().ToString("N"), Event);
        Assert.Equal(0, r.ExitCode);
        Assert.Equal("", r.Stdout);
        Assert.True(r.Ms < 800, $"took {r.Ms:0} ms (must not wait for a pipe that does not exist)");
    }

    [Fact]
    public async Task AntigravityPrintsTheNeutralReplyWhenPenguIsAway()
    {
        string pipe = "pengu-test-nobody-" + Guid.NewGuid().ToString("N");
        var pre = await Helper(pipe, """{"hookEventName":"PreToolUse","toolCall":{"name":"run_command"}}""", "--agent antigravity --approve PreToolUse");
        Assert.Equal("{\"decision\":\"ask\"}", pre.Stdout);
        var other = await Helper(pipe, """{"hookEventName":"PostToolUse"}""", "--agent antigravity PostToolUse");
        Assert.Equal("{}", other.Stdout);
        var bad = await Helper(pipe, "not json", "--agent antigravity PreToolUse");
        Assert.Equal("{\"decision\":\"ask\"}", bad.Stdout);
    }

    [Fact]
    public async Task GarbageAndAskFilterNeverBreakTheAgent()
    {
        var (s, got, _, pipe) = Server();
        using (s)
        {
            Assert.Equal("", (await Helper(pipe, "{broken")).Stdout);
            Assert.Equal("", (await Helper(pipe, Event, "--ask")).Stdout);   // --ask but not AskUserQuestion: ignored
            await Task.Delay(100);
            Assert.Empty(got);
        }
    }

    [Fact]
    public void HelperTimeoutsMatchTheServerOrdering()
    {
        // server < helper < agent, per kind (Mac: HookTimeouts.swift). Helper values are copies in Pengu.Hook/Program.cs.
        var src = File.ReadAllText(Path.Combine(Repo.Root, "windows", "src", "Pengu.Hook", "Program.cs"));
        Assert.Contains("WaitSeconds(\"PENGU_PERMISSION_WAIT\", 115)", src);
        Assert.Contains("WaitSeconds(\"PENGU_QUESTION_WAIT\", 125)", src);
        Assert.True(HookPipeServer.PermissionTimeout < 115 && 115 < 120);
        Assert.True(HookPipeServer.QuestionTimeout < 125 && 125 < 130);
    }
}
