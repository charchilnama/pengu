using System.Text.Json.Nodes;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

/// <summary>The Windows helper's window info (pengu_env.window_*) reaches the session, for "Open terminal".</summary>
public class WindowsHostTests
{
    static HookMessage Event(string json) => new(HookMessageKind.Event, (JsonObject)JsonNode.Parse(json)!, null, DateTimeOffset.Now);

    [Fact]
    public void WindowInfoIsKeptAndMerged()
    {
        var store = new SessionStore();
        var router = new AgentEventRouter(store);
        router.Handle(Event("""{"hook_event_name":"SessionStart","session_id":"w1","cwd":"C:\\w\\proj","pengu_env":{"agent":"claude","window_handle":123456,"window_pid":4321,"window_process":"WindowsTerminal.exe","wt_session":"abc"}}"""));
        var h = store.Session("w1")!.Host;
        Assert.True(h.CanJump);
        Assert.Equal(123456, h.WindowHandle);
        Assert.Equal(4321, h.WindowPid);
        Assert.Equal("WindowsTerminal.exe", h.WindowProcess);
        Assert.Equal("abc", h.WtSession);
        Assert.Equal("proj", store.Session("w1")!.Project);

        // A later event without window info keeps what was known.
        router.Handle(Event("""{"hook_event_name":"UserPromptSubmit","session_id":"w1","cwd":"C:\\w\\proj","prompt":"hi","pengu_env":{"agent":"claude"}}"""));
        Assert.True(store.Session("w1")!.Host.CanJump);

        router.Handle(Event("""{"hook_event_name":"SessionStart","session_id":"w2","cwd":"C:\\w\\other","pengu_env":{"agent":"claude"}}"""));
        Assert.False(store.Session("w2")!.Host.CanJump);
    }

    [Fact]
    public void StaleOrMissingWindowsAreNotJumpedTo()
    {
        Assert.Equal(Pengu.Platform.Agents.TerminalJump.Result.NoWindow, Pengu.Platform.Agents.TerminalJump.Jump(new SessionHost()));
        // A handle that is no window at all.
        Assert.Equal(Pengu.Platform.Agents.TerminalJump.Result.Gone,
            Pengu.Platform.Agents.TerminalJump.Jump(new SessionHost(WindowHandle: 0x7FFF_FFF0, WindowPid: 999_999, WindowProcess: "nope.exe")));
    }
}
