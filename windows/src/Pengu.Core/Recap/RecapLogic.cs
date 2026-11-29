using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Pengu.Core.Recap;

// Port of Sources/Pengu/Recap/RecapLogic.swift. Pure logic for the local Recap (no UI, no I/O, no network).
//
// PRIVACY CONTRACT: a RecapEvent has no free-text field. It holds a timestamp, a kind, an optional project folder
// name (last path component of the working directory, sanitised and length-capped), an optional duration in seconds and
// an optional tool kind (read/edit/run/...). Prompt text, assistant text, commands, file paths, file contents, tool
// inputs, error messages and MCP tool names are never read by RecapIngest and so can never be stored.
//
// Adaptations: hook payloads are JsonObject; Swift's Calendar becomes RecapCalendar (TimeZoneInfo + first weekday);
// RecapPrefs (UserDefaults in Swift) is a plain data record, storage lives elsewhere.

// ---- Events ----

public enum RecapToolKind { Read, Edit, Run, Search, Web, Agent, Other }

public static class RecapToolKinds
{
    /// <summary>Raw JSON value ("read", "edit", ...).</summary>
    public static string Raw(this RecapToolKind k) => k.ToString().ToLowerInvariant();

    public static RecapToolKind? Parse(string? raw) => raw switch
    {
        "read" => RecapToolKind.Read, "edit" => RecapToolKind.Edit, "run" => RecapToolKind.Run,
        "search" => RecapToolKind.Search, "web" => RecapToolKind.Web, "agent" => RecapToolKind.Agent,
        "other" => RecapToolKind.Other, _ => null,
    };

    public static string Title(this RecapToolKind k) => k switch
    {
        RecapToolKind.Read => "Read", RecapToolKind.Edit => "Edit", RecapToolKind.Run => "Run",
        RecapToolKind.Search => "Search", RecapToolKind.Web => "Web", RecapToolKind.Agent => "Agents",
        _ => "Other",
    };

    /// <summary>Maps a Claude Code tool name to a kind. Unknown and MCP tools are Other (their names are never stored).</summary>
    public static RecapToolKind From(string toolName) => toolName switch
    {
        "Read" or "LS" => RecapToolKind.Read,
        "Edit" or "MultiEdit" or "NotebookEdit" or "Write" => RecapToolKind.Edit,
        "Bash" => RecapToolKind.Run,
        "Grep" or "Glob" => RecapToolKind.Search,
        "WebFetch" or "WebSearch" => RecapToolKind.Web,
        "Task" or "Agent" or "TodoWrite" => RecapToolKind.Agent,
        _ => RecapToolKind.Other,
    };
}

public enum RecapEventKind { SessionStart, SessionEnd, TurnDone, ToolUsed, ToolError, TurnError, PermissionApproved, PermissionDenied }

public static class RecapEventKinds
{
    /// <summary>Raw JSON value ("start", "end", "done", "tool", "toolErr", "turnErr", "allow", "deny").</summary>
    public static string Raw(this RecapEventKind k) => k switch
    {
        RecapEventKind.SessionStart => "start", RecapEventKind.SessionEnd => "end", RecapEventKind.TurnDone => "done",
        RecapEventKind.ToolUsed => "tool", RecapEventKind.ToolError => "toolErr", RecapEventKind.TurnError => "turnErr",
        RecapEventKind.PermissionApproved => "allow", _ => "deny",
    };

    public static RecapEventKind? Parse(string? raw) => raw switch
    {
        "start" => RecapEventKind.SessionStart, "end" => RecapEventKind.SessionEnd, "done" => RecapEventKind.TurnDone,
        "tool" => RecapEventKind.ToolUsed, "toolErr" => RecapEventKind.ToolError, "turnErr" => RecapEventKind.TurnError,
        "allow" => RecapEventKind.PermissionApproved, "deny" => RecapEventKind.PermissionDenied, _ => null,
    };
}

/// <summary>One compact recap event. Exactly five fields (T, K, P, D, U): no text field by design.</summary>
public sealed record RecapEvent
{
    /// <summary>Unix seconds.</summary>
    public long T { get; init; }
    public RecapEventKind K { get; init; }
    /// <summary>Project folder name only.</summary>
    public string? P { get; init; }
    /// <summary>Duration in whole seconds (TurnDone only).</summary>
    public int? D { get; init; }
    /// <summary>Tool kind (ToolUsed only).</summary>
    public RecapToolKind? U { get; init; }

    public RecapEvent(long t, RecapEventKind k, string? p = null, int? d = null, RecapToolKind? u = null)
    { T = t; K = k; P = p; D = d; U = u; }

    public RecapEvent(DateTimeOffset at, RecapEventKind kind, string? project = null, int? seconds = null, RecapToolKind? tool = null)
        : this(at.ToUnixTimeSeconds(), kind, project, seconds, tool) { }

    /// <summary>The instant of the event (Swift `date`; a method so it is not a stored/serialised field).</summary>
    public DateTimeOffset Instant() => DateTimeOffset.FromUnixTimeSeconds(T);
}

public static class RecapLimits
{
    public const int MaxAgeDays = 30;
    public const int MaxEvents = 30_000;
    /// <summary>A turn longer than this is treated as abandoned (laptop closed, forgotten session): its time is capped.</summary>
    public const int MaxTurnSeconds = 3 * 3600;
    public const int MaxProjectNameLength = 60;
    /// <summary>"Big day" thresholds for the celebration.</summary>
    public const int BigDayTasks = 8;
    public const int BigDaySeconds = 2 * 3600;
}

// ---- Calendar ----

/// <summary>Day / week boundaries for a time zone and first weekday (Swift Calendar). DST-safe: a day starts at local midnight.</summary>
public sealed record RecapCalendar(TimeZoneInfo Zone, DayOfWeek FirstDayOfWeek = DayOfWeek.Monday)
{
    public static RecapCalendar Utc(DayOfWeek first = DayOfWeek.Monday) => new(TimeZoneInfo.Utc, first);

    DateTime ToLocal(DateTimeOffset i) => TimeZoneInfo.ConvertTime(i, Zone).DateTime;

    /// <summary>Local wall-clock time to an instant. A time in a DST gap moves forward to the first valid time; an
    /// ambiguous time takes the earlier instant (like Apple's Calendar).</summary>
    public DateTimeOffset FromLocal(DateTime local)
    {
        local = DateTime.SpecifyKind(local, DateTimeKind.Unspecified);
        while (Zone.IsInvalidTime(local)) local = local.AddMinutes(30);
        var off = Zone.IsAmbiguousTime(local) ? Zone.GetAmbiguousTimeOffsets(local).Max() : Zone.GetUtcOffset(local);
        return new DateTimeOffset(local, off);
    }

    public DateTimeOffset StartOfDay(DateTimeOffset i) => FromLocal(ToLocal(i).Date);

    /// <summary>Same wall-clock time n calendar days later (n may be negative).</summary>
    public DateTimeOffset AddDays(DateTimeOffset i, int n) => FromLocal(ToLocal(i).AddDays(n));

    public DateTimeOffset WeekStart(DateTimeOffset i)
    {
        var d = ToLocal(i).Date;
        int back = ((int)d.DayOfWeek - (int)FirstDayOfWeek + 7) % 7;
        return FromLocal(d.AddDays(-back));
    }

    public DateTimeOffset WeekEnd(DateTimeOffset i) => AddDays(WeekStart(i), 7);

    public int Hour(DateTimeOffset i) => ToLocal(i).Hour;

    public (int Year, int Month, int Day) YearMonthDay(DateTimeOffset i) { var l = ToLocal(i); return (l.Year, l.Month, l.Day); }
}

// ---- Ingest (hook payload -> events; the only place that looks at the payload) ----

public sealed class RecapIngest
{
    readonly Dictionary<string, DateTimeOffset> turnStart = [];
    readonly Dictionary<string, string> projects = [];
    readonly HashSet<string> known = [];
    const int MaxTracked = 64;

    /// <summary>Last path component of a working directory, sanitised. Handles `C:\a\proj`, `C:/a/proj`, a trailing
    /// separator and POSIX paths: the text is split on both `\` and `/` and the last non-empty piece wins (Swift
    /// lastPathComponent also ignores a trailing slash). A bare drive `C:\` gives "C:"; only separators gives null.</summary>
    public static string? ProjectName(string? cwd)
    {
        if (string.IsNullOrEmpty(cwd)) return null;
        var parts = cwd.Split(['\\', '/'], StringSplitOptions.RemoveEmptyEntries);
        return parts.Length == 0 ? null : SanitizeProject(parts[^1]);
    }

    public static string? SanitizeProject(string raw)
    {
        var sb = new StringBuilder();
        foreach (var r in raw.EnumerateRunes())
        {
            // CharacterSet.controlCharacters (Cc) and .newlines (LF..CR, NEL, LS, PS)
            if (Rune.GetUnicodeCategory(r) == UnicodeCategory.Control || r.Value is 0x2028 or 0x2029) continue;
            sb.Append(r.ToString());
        }
        // CharacterSet.whitespaces: space separators (and tab, already removed as a control character).
        int a = 0, b = sb.Length;
        while (a < b && char.GetUnicodeCategory(sb[a]) == UnicodeCategory.SpaceSeparator) a++;
        while (b > a && char.GetUnicodeCategory(sb[b - 1]) == UnicodeCategory.SpaceSeparator) b--;
        var s = sb.ToString(a, b - a);
        if (s.Length == 0 || s == "/" || s == ".") return null;
        var info = new StringInfo(s);
        if (info.LengthInTextElements > RecapLimits.MaxProjectNameLength)
            s = info.SubstringByTextElements(0, RecapLimits.MaxProjectNameLength);
        return s;
    }

    static string? Str(JsonObject o, string key) =>
        o[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;

    /// <summary>Turns one hook event into zero or more compact events. Reads ONLY: hook name (given), session_id /
    /// conversation_id, cwd, pengu_env.cwd, tool_name, is_interrupt. Nothing else in the payload is looked at.</summary>
    public List<RecapEvent> Events(string hook, JsonObject payload, DateTimeOffset now)
    {
        var sid = Str(payload, "session_id") ?? Str(payload, "conversation_id") ?? "unknown";
        var env = payload["pengu_env"] as JsonObject;
        var cwd = Str(payload, "cwd") ?? (env is null ? null : Str(env, "cwd"));
        var proj = ProjectName(cwd);
        if (proj is not null) projects[sid] = proj;
        projects.TryGetValue(sid, out var project);
        var output = new List<RecapEvent>();

        void NoteSession() { if (known.Add(sid)) output.Add(new RecapEvent(now, RecapEventKind.SessionStart, project)); }
        void StartTurn()
        {
            if (turnStart.Count >= MaxTracked && !turnStart.ContainsKey(sid)) turnStart.Clear();
            turnStart[sid] = now;
        }

        switch (hook)
        {
            case "SessionStart":
                NoteSession();
                break;
            case "UserPromptSubmit":
                NoteSession();
                StartTurn();   // the prompt text itself is never read
                break;
            case "PreToolUse":
            {
                var tool = Str(payload, "tool_name");
                if (tool is null || tool == "AskUserQuestion") break;
                NoteSession();
                if (!turnStart.ContainsKey(sid)) StartTurn();
                output.Add(new RecapEvent(now, RecapEventKind.ToolUsed, project, tool: RecapToolKinds.From(tool)));
                break;
            }
            case "PostToolUseFailure":
            {
                bool interrupt = payload["is_interrupt"] is JsonValue v && v.TryGetValue<bool>(out var b) && b;
                if (!interrupt) output.Add(new RecapEvent(now, RecapEventKind.ToolError, project));
                break;
            }
            case "Stop":
            {
                NoteSession();
                int? secs = null;
                if (turnStart.TryGetValue(sid, out var s))
                {
                    double elapsed = Math.Truncate((now - s).TotalSeconds);
                    secs = (int)Math.Max(0, Math.Min(RecapLimits.MaxTurnSeconds, elapsed));
                }
                turnStart.Remove(sid);
                output.Add(new RecapEvent(now, RecapEventKind.TurnDone, project, secs));
                break;
            }
            case "StopFailure":
                turnStart.Remove(sid);
                output.Add(new RecapEvent(now, RecapEventKind.TurnError, project));
                break;
            case "Interrupt":
                turnStart.Remove(sid);
                break;
            case "SessionEnd":
                turnStart.Remove(sid);
                known.Remove(sid);
                output.Add(new RecapEvent(now, RecapEventKind.SessionEnd, project));
                projects.Remove(sid);
                break;
        }
        if (known.Count > MaxTracked) known.Clear();
        return output;
    }
}

// ---- Store rules (cap by age and size, lenient decode) ----

public static class RecapStoreRules
{
    /// <summary>Drops events older than 30 days (and ones dated more than a day in the future: clock jumps), then keeps
    /// only the newest maxEvents. Input order is preserved.</summary>
    public static List<RecapEvent> Pruned(IEnumerable<RecapEvent> events, DateTimeOffset now,
        int maxAgeDays = RecapLimits.MaxAgeDays, int maxEvents = RecapLimits.MaxEvents)
    {
        long oldest = now.ToUnixTimeSeconds() - maxAgeDays * 86_400L;
        long newest = now.ToUnixTimeSeconds() + 86_400;
        var kept = events.Where(e => e.T >= oldest && e.T <= newest).ToList();
        if (kept.Count > maxEvents) kept.RemoveRange(0, kept.Count - maxEvents);
        return kept;
    }

    /// <summary>`{"events":[...],"version":1}` with sorted keys; nil fields omitted (Swift JSONEncoder .sortedKeys).</summary>
    public static byte[] Encode(IEnumerable<RecapEvent> events)
    {
        using var ms = new MemoryStream();
        using (var w = new Utf8JsonWriter(ms, new JsonWriterOptions { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping }))
        {
            w.WriteStartObject();
            w.WriteStartArray("events");
            foreach (var e in events)
            {
                w.WriteStartObject();
                if (e.D is int d) w.WriteNumber("d", d);
                w.WriteString("k", e.K.Raw());
                if (e.P is not null) w.WriteString("p", e.P);
                w.WriteNumber("t", e.T);
                if (e.U is RecapToolKind u) w.WriteString("u", u.Raw());
                w.WriteEndObject();
            }
            w.WriteEndArray();
            w.WriteNumber("version", 1);
            w.WriteEndObject();
        }
        return ms.ToArray();
    }

    /// <summary>Unreadable data gives an empty list; single bad events are skipped.</summary>
    public static List<RecapEvent> Decode(byte[] data, DateTimeOffset now)
    {
        var list = new List<RecapEvent>();
        try
        {
            using var doc = JsonDocument.Parse(data);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object) return [];
            if (!root.TryGetProperty("version", out var ver) || ver.ValueKind != JsonValueKind.Number || !ver.TryGetInt64(out _)) return [];
            if (!root.TryGetProperty("events", out var arr) || arr.ValueKind != JsonValueKind.Array) return [];
            foreach (var el in arr.EnumerateArray())
            {
                var e = ParseEvent(el);
                if (e is null) continue;
                var p = e.P is null ? null : RecapIngest.SanitizeProject(e.P);
                int? d = e.D is int dv ? Math.Max(0, Math.Min(RecapLimits.MaxTurnSeconds, dv)) : null;
                list.Add(e with { P = p, D = d });
            }
        }
        catch (JsonException) { return []; }
        return Pruned(list, now);
    }

    static RecapEvent? ParseEvent(JsonElement el)
    {
        if (el.ValueKind != JsonValueKind.Object) return null;
        if (!el.TryGetProperty("t", out var t) || t.ValueKind != JsonValueKind.Number || !t.TryGetInt64(out var tv)) return null;
        if (!el.TryGetProperty("k", out var k) || k.ValueKind != JsonValueKind.String || RecapEventKinds.Parse(k.GetString()) is not { } kind) return null;
        string? p = null; int? d = null; RecapToolKind? u = null;
        if (el.TryGetProperty("p", out var pe) && pe.ValueKind != JsonValueKind.Null)
        {
            if (pe.ValueKind != JsonValueKind.String) return null;
            p = pe.GetString();
        }
        if (el.TryGetProperty("d", out var de) && de.ValueKind != JsonValueKind.Null)
        {
            if (de.ValueKind != JsonValueKind.Number || !de.TryGetInt64(out var dl)) return null;
            d = (int)Math.Max(int.MinValue, Math.Min(int.MaxValue, dl));
        }
        if (el.TryGetProperty("u", out var ue) && ue.ValueKind != JsonValueKind.Null)
        {
            if (ue.ValueKind != JsonValueKind.String || RecapToolKinds.Parse(ue.GetString()) is not { } uk) return null;
            u = uk;
        }
        return new RecapEvent(tv, kind, p, d, u);
    }
}

// ---- Builder ----

public enum RecapRange { Today, Week }

public static class RecapRanges
{
    public static string Title(this RecapRange r) => r == RecapRange.Today ? "Today" : "This week";
}

/// <summary>Aggregated numbers for one range. (ToolsByKind / Days compare by reference in the record equality.)</summary>
public sealed record RecapStats
{
    public sealed record Busiest(string Project, int Tasks, int Seconds);
    public sealed record Longest(int Seconds, string? Project);
    public sealed record Day(DateTimeOffset Start, int Tasks);

    public required RecapRange Range { get; init; }
    public int Tasks { get; set; }
    public int WorkSeconds { get; set; }
    public int Sessions { get; set; }
    public Busiest? TopProject { get; set; }
    public Longest? LongestTask { get; set; }
    public Dictionary<RecapToolKind, int> ToolsByKind { get; set; } = [];
    public int ToolTotal => ToolsByKind.Values.Sum();
    public int Errors { get; set; }
    public int Approved { get; set; }
    public int Denied { get; set; }
    /// <summary>Consecutive days with at least one finished task, ending today (or yesterday while today has none yet).</summary>
    public int StreakDays { get; set; }
    public int TasksToday { get; set; }
    public int TasksThisWeek { get; set; }
    /// <summary>One entry per day of the calendar week (week range only).</summary>
    public List<Day> Days { get; set; } = [];

    public bool IsEmpty => Tasks == 0 && ToolTotal == 0 && Errors == 0 && Approved + Denied == 0;
    /// <summary>Today-only judgement used for the celebration.</summary>
    public bool IsBigDay => Tasks >= RecapLimits.BigDayTasks || WorkSeconds >= RecapLimits.BigDaySeconds;
}

public static class RecapBuilder
{
    /// <summary>Day / week boundaries come from `calendar` (its time zone and first weekday), so the caller controls both.</summary>
    public static RecapStats Build(IReadOnlyList<RecapEvent> events, RecapRange range, DateTimeOffset now, RecapCalendar calendar)
    {
        var cal = calendar;
        var todayStart = cal.StartOfDay(now);
        var weekStart = cal.WeekStart(now);
        var weekEnd = cal.WeekEnd(now);
        var tomorrow = cal.AddDays(todayStart, 1);
        var (from, to) = range == RecapRange.Today ? (todayStart, tomorrow) : (weekStart, weekEnd);

        var s = new RecapStats { Range = range };
        Dictionary<string, int> projTasks = [], projSecs = [];
        var tasksDays = events.Where(e => e.K == RecapEventKind.TurnDone).Select(e => cal.StartOfDay(e.Instant())).ToHashSet();

        foreach (var e in events)
        {
            var d = e.Instant();
            if (e.K == RecapEventKind.TurnDone)
            {
                if (d >= todayStart && d < tomorrow) s.TasksToday++;
                if (d >= weekStart && d < weekEnd) s.TasksThisWeek++;
            }
            if (!(d >= from && d < to)) continue;
            switch (e.K)
            {
                case RecapEventKind.SessionStart: s.Sessions++; break;
                case RecapEventKind.SessionEnd: break;
                case RecapEventKind.TurnDone:
                {
                    s.Tasks++;
                    int secs = e.D ?? 0;
                    s.WorkSeconds += secs;
                    if (e.P is { } p)
                    {
                        projTasks[p] = projTasks.GetValueOrDefault(p) + 1;
                        projSecs[p] = projSecs.GetValueOrDefault(p) + secs;
                    }
                    if (secs > 0 && secs > (s.LongestTask?.Seconds ?? 0)) s.LongestTask = new RecapStats.Longest(secs, e.P);
                    break;
                }
                case RecapEventKind.ToolUsed:
                {
                    var u = e.U ?? RecapToolKind.Other;
                    s.ToolsByKind[u] = s.ToolsByKind.GetValueOrDefault(u) + 1;
                    break;
                }
                case RecapEventKind.ToolError:
                case RecapEventKind.TurnError: s.Errors++; break;
                case RecapEventKind.PermissionApproved: s.Approved++; break;
                case RecapEventKind.PermissionDenied: s.Denied++; break;
            }
        }
        // Busiest: most working time, then most tasks, then name (stable).
        var ordered = projTasks.Keys.OrderByDescending(k => projSecs.GetValueOrDefault(k)).ThenByDescending(k => projTasks[k])
            .ThenBy(k => k, StringComparer.Ordinal).ToList();
        if (ordered.Count > 0)
        {
            var top = ordered[0];
            s.TopProject = new RecapStats.Busiest(top, projTasks[top], projSecs.GetValueOrDefault(top));
        }
        s.StreakDays = Streak(tasksDays, todayStart, cal);
        if (range == RecapRange.Week)
        {
            var day = weekStart;
            while (day < weekEnd && s.Days.Count < 7)
            {
                var next = cal.AddDays(day, 1);
                int n = events.Count(e => e.K == RecapEventKind.TurnDone && e.Instant() >= day && e.Instant() < next);
                s.Days.Add(new RecapStats.Day(day, n));
                day = next;
            }
        }
        return s;
    }

    public static int Streak(ISet<DateTimeOffset> daysWithTasks, DateTimeOffset today, RecapCalendar calendar)
    {
        var day = today;
        if (!daysWithTasks.Contains(day)) day = calendar.AddDays(day, -1);
        int n = 0;
        while (daysWithTasks.Contains(day))
        {
            n++;
            day = calendar.AddDays(day, -1);
        }
        return n;
    }
}

// ---- Plain-language text ----

public static class RecapText
{
    public static string Duration(int seconds)
    {
        if (seconds < 60) return "under a minute";
        int m = seconds / 60;
        if (m < 60) return $"{m} min";
        int h = m / 60, r = m % 60;
        return r == 0 ? $"{h} h" : $"{h} h {r} min";
    }

    public static string Plural(int n, string one, string many) => $"{n} {(n == 1 ? one : many)}";

    /// <summary>One deterministic sentence, e.g. "Today you finished 5 tasks in 2 h 10 min, mostly in my-app."</summary>
    public static string Summary(RecapStats s)
    {
        var when = s.Range == RecapRange.Today ? "today" : "this week";
        var When = s.Range == RecapRange.Today ? "Today" : "This week";
        if (s.Tasks == 0)
            return s.IsEmpty ? $"Nothing to recap {when} yet. Pengu is ready when your agents are."
                             : $"{When} your agents are busy, but no task has finished yet.";
        var o = $"{When} you finished {Plural(s.Tasks, "task", "tasks")}";
        if (s.WorkSeconds >= 60) o += $" in {Duration(s.WorkSeconds)}";
        if (s.TopProject is { } b && s.Tasks >= 2) o += $", mostly in {b.Project}";
        else if (s.TopProject is { } b2) o += $" in {b2.Project}";
        o += ".";
        if (s.Errors > 0) o += $" {Plural(s.Errors, "thing", "things")} went wrong along the way.";
        return o;
    }
}

// ---- Prefs and the once-a-day card ----

/// <summary>Recap preferences (Swift: UserDefaults keys pengu.pref.recapEnabled / recapDailyCard; default on). Storage is elsewhere.</summary>
public sealed record RecapPrefs
{
    public bool Enabled { get; init; } = true;
    public bool DailyCard { get; init; } = true;
}

public static class RecapCardPolicy
{
    public const int EveningHour = 18;

    public static string DayKey(DateTimeOffset date, RecapCalendar calendar)
    {
        var (y, m, d) = calendar.YearMonthDay(date);
        return string.Create(CultureInfo.InvariantCulture, $"{y:D4}-{m:D2}-{d:D2}");
    }

    /// <summary>Show the card by itself: recap and the daily card are on, it is evening (from 18:00 local), work finished
    /// today, and it was not shown yet today.</summary>
    public static bool ShouldShow(DateTimeOffset now, RecapCalendar calendar, bool enabled, bool dailyCard,
        string? lastShownDay, int tasksToday)
    {
        if (!(enabled && dailyCard && tasksToday > 0)) return false;
        if (calendar.Hour(now) < EveningHour) return false;
        return lastShownDay != DayKey(now, calendar);
    }

    /// <summary>Which reaction clip goes with the card ("celebrate" and "love" exist in the reaction catalog).</summary>
    public static string? ReactionClip(RecapStats s)
    {
        if (s.IsBigDay) return "celebrate";
        return s.Tasks > 0 ? "love" : null;
    }
}
