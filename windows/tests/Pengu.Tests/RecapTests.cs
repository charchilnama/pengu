using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Pengu.Core.Recap;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/RecapTests.swift.</summary>
public class RecapTests
{
    static RecapCalendar Cal(TimeZoneInfo tz, DayOfWeek first = DayOfWeek.Monday) => new(tz, first);

    static TimeZoneInfo Tz(string iana, string windows)
    {
        try { return TimeZoneInfo.FindSystemTimeZoneById(iana); }
        catch (TimeZoneNotFoundException) { return TimeZoneInfo.FindSystemTimeZoneById(windows); }
    }

    static DateTimeOffset Date(int y, int m, int d, int h, int mi, RecapCalendar c) => c.FromLocal(new DateTime(y, m, d, h, mi, 0));
    static RecapEvent Done(DateTimeOffset d, string? proj, int? secs) => new(d, RecapEventKind.TurnDone, proj, secs);
    static JsonObject P(string json) => JsonNode.Parse(json)!.AsObject();

    static readonly RecapCalendar Utc = Cal(TimeZoneInfo.Utc);
    // 2026-11-27 is a Friday; the week starts Monday 23 Nov.
    static readonly DateTimeOffset Now = Date(2026, 11, 27, 20, 0, Utc);

    [Fact]
    public void IngestAndPrivacy()
    {
        var ing = new RecapIngest();
        var t0 = Date(2026, 11, 27, 10, 0, Utc);
        var evs = new List<RecapEvent>();
        evs.AddRange(ing.Events("SessionStart", P("""{"session_id":"s1","cwd":"/Users/me/code/my-app"}"""), t0));
        evs.AddRange(ing.Events("UserPromptSubmit", P("""{"session_id":"s1","cwd":"/Users/me/code/my-app","prompt":"SECRET-PROMPT sk-abc123"}"""), t0.AddSeconds(5)));
        evs.AddRange(ing.Events("PreToolUse", P("""{"session_id":"s1","tool_name":"Bash","tool_input":{"command":"echo SECRET-CMD"}}"""), t0.AddSeconds(10)));
        evs.AddRange(ing.Events("PreToolUse", P("""{"session_id":"s1","tool_name":"Edit","tool_input":{"file_path":"/etc/SECRET-PATH","old_string":"SECRET-OLD","new_string":"x"}}"""), t0.AddSeconds(20)));
        evs.AddRange(ing.Events("PreToolUse", P("""{"session_id":"s1","tool_name":"mcp__secretserver__dothing"}"""), t0.AddSeconds(21)));
        evs.AddRange(ing.Events("PreToolUse", P("""{"session_id":"s1","tool_name":"AskUserQuestion"}"""), t0.AddSeconds(22)));
        evs.AddRange(ing.Events("PostToolUseFailure", P("""{"session_id":"s1","tool_name":"Bash","error":"SECRET-ERR"}"""), t0.AddSeconds(30)));
        evs.AddRange(ing.Events("PostToolUseFailure", P("""{"session_id":"s1","is_interrupt":true}"""), t0.AddSeconds(31)));
        evs.AddRange(ing.Events("Stop", P("""{"session_id":"s1","last_assistant_message":"SECRET-REPLY"}"""), t0.AddSeconds(65)));
        evs.AddRange(ing.Events("SessionEnd", P("""{"session_id":"s1"}"""), t0.AddSeconds(70)));
        Assert.Single(evs, e => e.K == RecapEventKind.SessionStart);
        Assert.Equal([RecapToolKind.Run, RecapToolKind.Edit, RecapToolKind.Other], evs.Where(e => e.K == RecapEventKind.ToolUsed).Select(e => e.U!.Value));
        Assert.Single(evs, e => e.K == RecapEventKind.ToolError);   // tool failure counted, interrupt not
        Assert.Equal(60, evs.First(e => e.K == RecapEventKind.TurnDone).D);
        Assert.All(evs, e => Assert.True(e.P is null || e.P == "my-app"));
        Assert.True(evs[^1].K == RecapEventKind.SessionEnd && evs[^1].P == "my-app");

        // privacy: serialised output contains none of the secrets and only allow-listed keys
        var bytes = RecapStoreRules.Encode(evs);
        var json = Encoding.UTF8.GetString(bytes);
        foreach (var secret in new[] { "SECRET", "sk-abc123", "/etc", "/Users", "echo", "secretserver" })
            Assert.DoesNotContain(secret, json);
        var keys = new HashSet<string>();
        foreach (var e in JsonNode.Parse(json)!["events"]!.AsArray()) foreach (var kv in e!.AsObject()) keys.Add(kv.Key);
        Assert.Subset(new HashSet<string> { "t", "k", "p", "d", "u" }, keys);
        Assert.Equal(["d", "k", "p", "t", "u"], typeof(RecapEvent).GetProperties().Select(p => p.Name.ToLowerInvariant()).Order().ToArray());
        Assert.StartsWith("{\"events\":[", json);
        Assert.EndsWith("],\"version\":1}", json);

        // turn without a start: no duration; very long turn capped; interrupt clears
        var i2 = new RecapIngest();
        Assert.Null(i2.Events("Stop", P("""{"session_id":"x"}"""), t0).First(e => e.K == RecapEventKind.TurnDone).D);
        i2.Events("UserPromptSubmit", P("""{"session_id":"y"}"""), t0);
        Assert.Equal(RecapLimits.MaxTurnSeconds, i2.Events("Stop", P("""{"session_id":"y"}"""), t0.AddSeconds(20 * 3600)).First(e => e.K == RecapEventKind.TurnDone).D);
        i2.Events("UserPromptSubmit", P("""{"session_id":"z"}"""), t0);
        i2.Events("Interrupt", P("""{"session_id":"z"}"""), t0.AddSeconds(5));
        Assert.Null(i2.Events("Stop", P("""{"session_id":"z"}"""), t0.AddSeconds(50)).First(e => e.K == RecapEventKind.TurnDone).D);
        Assert.Equal([RecapEventKind.TurnError], i2.Events("StopFailure", P("""{"session_id":"z","error":"SECRET"}"""), t0).Select(e => e.K));
        Assert.Empty(i2.Events("Notification", P("""{"session_id":"z","message":"SECRET"}"""), t0));

        // wrong JSON types count as absent; is_interrupt must be a real boolean true
        var i3 = new RecapIngest();
        Assert.Single(i3.Events("PostToolUseFailure", P("""{"session_id":"q","is_interrupt":"true"}"""), t0));
        Assert.Empty(i3.Events("PostToolUseFailure", P("""{"session_id":"q","is_interrupt":true}"""), t0));
        Assert.Empty(i3.Events("PreToolUse", P("""{"session_id":"q","tool_name":5}"""), t0));
        Assert.Equal("proj", i3.Events("Stop", P("""{"session_id":7,"conversation_id":"c","pengu_env":{"cwd":"C:\\w\\proj"}}"""), t0).Last().P);

        // project names
        var ctl = RecapIngest.ProjectName("/a/b\nc\u0007d");
        Assert.True(ctl is not null && !ctl.Contains('\n') && !ctl.Contains('\u0007'));
        Assert.True(RecapIngest.ProjectName("/") is null && RecapIngest.ProjectName("") is null && RecapIngest.ProjectName(null) is null);
        Assert.Equal(RecapLimits.MaxProjectNameLength, RecapIngest.ProjectName("/x/" + new string('a', 300))?.Length ?? 0);
    }

    [Fact]
    public void WindowsAndPosixCwdPaths()
    {
        Assert.Equal("proj", RecapIngest.ProjectName(@"C:\Users\x\proj"));
        Assert.Equal("proj", RecapIngest.ProjectName("C:/Users/x/proj"));
        Assert.Equal("proj", RecapIngest.ProjectName(@"C:\proj\"));
        Assert.Equal("proj", RecapIngest.ProjectName("/home/x/proj"));
        Assert.Equal("proj", RecapIngest.ProjectName("/home/x/proj/"));
        Assert.Equal("proj", RecapIngest.ProjectName(@"C:\a/b\proj"));
        Assert.Equal("C:", RecapIngest.ProjectName(@"C:\"));
        Assert.Null(RecapIngest.ProjectName(@"\"));
        Assert.Null(RecapIngest.ProjectName("."));
        Assert.Equal("my project", RecapIngest.ProjectName(@"D:\work\  my project  "));
        // cap counts grapheme clusters, not UTF-16 units
        var emoji = RecapIngest.ProjectName("/x/" + string.Concat(Enumerable.Repeat("\U0001F427", 100)));
        Assert.Equal(60, new System.Globalization.StringInfo(emoji!).LengthInTextElements);
    }

    [Fact]
    public void StoreCapsAndLenientDecode()
    {
        var old = new RecapEvent(Now.AddSeconds(-31 * 86_400), RecapEventKind.TurnDone, "o", 1);
        var edge = new RecapEvent(Now.AddSeconds(-29 * 86_400), RecapEventKind.TurnDone, "e", 1);
        var future = new RecapEvent(Now.AddSeconds(3 * 86_400), RecapEventKind.TurnDone, "f", 1);
        var pr = RecapStoreRules.Pruned([old, edge, future, Done(Now, "n", 5)], Now);
        Assert.Equal(["e", "n"], pr.Select(e => e.P));
        var many = Enumerable.Range(0, 50).Select(i => new RecapEvent(Now.AddSeconds(-i), RecapEventKind.ToolUsed, tool: RecapToolKind.Read)).ToList();
        Assert.Equal(10, RecapStoreRules.Pruned(many, Now, maxEvents: 10).Count);
        var asc = Enumerable.Reverse(many).ToList();   // oldest first, as stored
        Assert.Equal(many[9].T, RecapStoreRules.Pruned(asc, Now, maxEvents: 10)[0].T);
        var bad = Encoding.UTF8.GetBytes($$"""{"version":1,"events":[{"t":1,"k":"nope"},{"t":{{Now.ToUnixTimeSeconds()}},"k":"done","p":"ok","d":99999999}]}""");
        var dec = RecapStoreRules.Decode(bad, Now);
        Assert.True(dec.Count == 1 && dec[0].D == RecapLimits.MaxTurnSeconds);
        Assert.Empty(RecapStoreRules.Decode(Encoding.UTF8.GetBytes("garbage"), Now));
        Assert.Equal([Done(Now, "p", 7)], RecapStoreRules.Decode(RecapStoreRules.Encode([Done(Now, "p", 7)]), Now));
        // every raw kind round-trips, project is re-sanitised on decode
        var all = Enum.GetValues<RecapEventKind>().Select(k => new RecapEvent(Now, k, "p", null, k == RecapEventKind.ToolUsed ? RecapToolKind.Web : null)).ToList();
        Assert.Equal(all, RecapStoreRules.Decode(RecapStoreRules.Encode(all), Now));
        Assert.Equal(["start", "end", "done", "tool", "toolErr", "turnErr", "allow", "deny"], Enum.GetValues<RecapEventKind>().Select(k => k.Raw()));
        var dirty = Encoding.UTF8.GetBytes($$"""{"version":1,"events":[{"t":{{Now.ToUnixTimeSeconds()}},"k":"tool","p":"a\nb","u":"edit"}]}""");
        Assert.Equal("ab", RecapStoreRules.Decode(dirty, Now)[0].P);
    }

    [Fact]
    public void BuilderTodayWeekAndZones()
    {
        var events = new List<RecapEvent>
        {
            Done(Date(2026, 11, 22, 23, 59, Utc), "sun", 100),   // Sunday: previous week
            Done(Date(2026, 11, 23, 0, 0, Utc), "mon", 600),     // Monday 00:00: this week, not today
            Done(Date(2026, 11, 26, 23, 59, Utc), "thu", 60),
            Done(Date(2026, 11, 27, 0, 0, Utc), "app", 1800),
            Done(Date(2026, 11, 27, 9, 0, Utc), "app", 3600),
            Done(Date(2026, 11, 27, 15, 0, Utc), "api", 120),
            new(Date(2026, 11, 27, 9, 1, Utc), RecapEventKind.ToolUsed, "app", tool: RecapToolKind.Edit),
            new(Date(2026, 11, 27, 9, 2, Utc), RecapEventKind.ToolUsed, "app", tool: RecapToolKind.Edit),
            new(Date(2026, 11, 27, 9, 3, Utc), RecapEventKind.ToolUsed, "app", tool: RecapToolKind.Run),
            new(Date(2026, 11, 27, 9, 4, Utc), RecapEventKind.ToolError, "app"),
            new(Date(2026, 11, 27, 9, 5, Utc), RecapEventKind.TurnError, "app"),
            new(Date(2026, 11, 27, 9, 6, Utc), RecapEventKind.PermissionApproved, "app"),
            new(Date(2026, 11, 27, 9, 7, Utc), RecapEventKind.PermissionDenied, "app"),
            new(Date(2026, 11, 27, 8, 0, Utc), RecapEventKind.SessionStart, "app"),
        };
        var td = RecapBuilder.Build(events, RecapRange.Today, Now, Utc);
        Assert.Equal(3, td.Tasks);
        Assert.Equal(5520, td.WorkSeconds);
        Assert.Equal(new RecapStats.Busiest("app", 2, 5400), td.TopProject);
        Assert.Equal(new RecapStats.Longest(3600, "app"), td.LongestTask);
        Assert.True(td.ToolsByKind[RecapToolKind.Edit] == 2 && td.ToolsByKind[RecapToolKind.Run] == 1 && td.ToolTotal == 3);
        Assert.True(td.Errors == 2 && td.Approved == 1 && td.Denied == 1 && td.Sessions == 1);
        var wk = RecapBuilder.Build(events, RecapRange.Week, Now, Utc);
        Assert.True(wk.Tasks == 5 && wk.TasksToday == 3 && wk.TasksThisWeek == 5);
        Assert.Equal([1, 0, 0, 1, 3, 0, 0], wk.Days.Select(d => d.Tasks));
        Assert.Equal(3600, wk.LongestTask?.Seconds);
        var sun = RecapBuilder.Build(events, RecapRange.Week, Now, Cal(TimeZoneInfo.Utc, DayOfWeek.Sunday));
        Assert.True(sun.Days.Count == 7 && sun.Tasks == 6);
        Assert.Equal(3, RecapBuilder.Build(events, RecapRange.Today, Date(2026, 11, 27, 23, 59, Utc), Utc).Tasks);
        Assert.Equal(0, RecapBuilder.Build(events, RecapRange.Today, Date(2026, 11, 28, 0, 0, Utc), Utc).Tasks);
        Assert.True(RecapBuilder.Build([], RecapRange.Today, Now, Utc).IsEmpty);

        // time zones: the same instant is a different day
        var tokyo = Cal(Tz("Asia/Tokyo", "Tokyo Standard Time"));
        var la = Cal(Tz("America/Los_Angeles", "Pacific Standard Time"));
        var instant = Date(2026, 11, 27, 6, 0, la);   // 23:00 on Nov 27 in Tokyo
        var ev = new List<RecapEvent> { Done(instant, "p", 60) };
        var nowLA = Date(2026, 11, 27, 12, 0, la);    // 05:00 on Nov 28 in Tokyo
        Assert.Equal(1, RecapBuilder.Build(ev, RecapRange.Today, nowLA, la).Tasks);
        Assert.Equal(0, RecapBuilder.Build(ev, RecapRange.Today, nowLA, tokyo).Tasks);
        Assert.Equal(1, RecapBuilder.Build(ev, RecapRange.Today, instant.AddSeconds(1800), tokyo).Tasks);
        var dst = new List<RecapEvent> { Done(Date(2026, 11, 1, 0, 30, la), "a", 1), Done(Date(2026, 11, 1, 23, 30, la), "a", 1), Done(Date(2026, 11, 2, 0, 30, la), "a", 1) };
        Assert.Equal(2, RecapBuilder.Build(dst, RecapRange.Today, Date(2026, 11, 1, 12, 0, la), la).Tasks);   // 25-hour day
        // spring-forward week in LA still has 7 distinct days
        var spring = RecapBuilder.Build([], RecapRange.Week, Date(2026, 3, 11, 12, 0, la), la);
        Assert.Equal(7, spring.Days.Count);
        Assert.Equal(7, spring.Days.Select(d => d.Start).Distinct().Count());
    }

    [Fact]
    public void StreakTextAndCardPolicy()
    {
        DateTimeOffset Day(int n) => Utc.AddDays(Utc.StartOfDay(Now), -n);
        Assert.Equal(3, RecapBuilder.Streak(new HashSet<DateTimeOffset> { Day(0), Day(1), Day(2), Day(4) }, Day(0), Utc));
        Assert.Equal(2, RecapBuilder.Streak(new HashSet<DateTimeOffset> { Day(1), Day(2) }, Day(0), Utc));
        Assert.Equal(0, RecapBuilder.Streak(new HashSet<DateTimeOffset> { Day(2) }, Day(0), Utc));
        Assert.Equal(0, RecapBuilder.Streak(new HashSet<DateTimeOffset>(), Day(0), Utc));
        var st = Enumerable.Range(0, 4).Select(i => Done(Utc.AddDays(Now, -i), "p", 60)).ToList();
        Assert.Equal(4, RecapBuilder.Build(st, RecapRange.Today, Now, Utc).StreakDays);

        // text
        Assert.True(RecapText.Duration(30) == "under a minute" && RecapText.Duration(600) == "10 min" && RecapText.Duration(3600) == "1 h" && RecapText.Duration(7800) == "2 h 10 min");
        var events = new List<RecapEvent>
        {
            Done(Date(2026, 11, 27, 0, 0, Utc), "app", 1800), Done(Date(2026, 11, 27, 9, 0, Utc), "app", 3600), Done(Date(2026, 11, 27, 15, 0, Utc), "api", 120),
            new(Date(2026, 11, 27, 9, 4, Utc), RecapEventKind.ToolError, "app"), new(Date(2026, 11, 27, 9, 5, Utc), RecapEventKind.TurnError, "app"),
        };
        var td = RecapBuilder.Build(events, RecapRange.Today, Now, Utc);
        Assert.Equal("Today you finished 3 tasks in 1 h 32 min, mostly in app. 2 things went wrong along the way.", RecapText.Summary(td));
        Assert.StartsWith("Nothing to recap today", RecapText.Summary(RecapBuilder.Build([], RecapRange.Today, Now, Utc)));
        Assert.Equal("This week you finished 1 task in x.", RecapText.Summary(RecapBuilder.Build([Done(Now, "x", 30)], RecapRange.Week, Now, Utc)));
        Assert.DoesNotContain("\n", RecapText.Summary(td));
        Assert.Equal("1 thing", RecapText.Plural(1, "thing", "things"));
        Assert.Equal("Agents", RecapToolKind.Agent.Title());
        Assert.Equal(RecapToolKind.Read, RecapToolKinds.From("LS"));
        Assert.Equal(RecapToolKind.Other, RecapToolKinds.From("mcp__x__y"));

        // card policy
        var evening = Date(2026, 11, 27, 18, 0, Utc); var afternoon = Date(2026, 11, 27, 17, 59, Utc);
        bool Show(DateTimeOffset n, bool enabled = true, bool daily = true, string? last = null, int tasks = 3) =>
            RecapCardPolicy.ShouldShow(n, Utc, enabled, daily, last, tasks);
        Assert.True(Show(evening));
        Assert.False(Show(afternoon));
        Assert.False(Show(evening, last: "2026-11-27"));
        Assert.True(Show(evening, last: "2026-11-26"));
        Assert.True(!Show(evening, enabled: false) && !Show(evening, daily: false));
        Assert.False(Show(evening, tasks: 0));
        Assert.Equal("2026-11-27", RecapCardPolicy.DayKey(evening, Utc));
        Assert.Equal("celebrate", RecapCardPolicy.ReactionClip(new RecapStats { Range = RecapRange.Today, Tasks = 8 }));
        Assert.Equal("celebrate", RecapCardPolicy.ReactionClip(new RecapStats { Range = RecapRange.Today, Tasks = 1, WorkSeconds = 2 * 3600 }));
        Assert.Equal("love", RecapCardPolicy.ReactionClip(new RecapStats { Range = RecapRange.Today, Tasks = 2 }));
        Assert.Null(RecapCardPolicy.ReactionClip(new RecapStats { Range = RecapRange.Today }));
        var prefs = new RecapPrefs();
        Assert.True(prefs.Enabled && prefs.DailyCard);   // prefs default on
    }
}
