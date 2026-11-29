using System.Globalization;
using System.Text.Json.Nodes;
using Pengu.Core;
using Pengu.Core.Recap;

namespace Pengu.Pet;

/// <summary>
/// Port of Sources/Pengu/Recap/RecapRecorder.swift (pet thread). Records compact recap events (see RecapLogic.cs for the
/// privacy contract: times, counts, durations, tool kinds and project folder names only) into
/// %APPDATA%\Pengu\recap.json (the user's own profile folder), capped by age (30 days) and size (30 000 events), saved
/// at most every 5 s with an atomic replace. Local only: nothing leaves this PC.
/// </summary>
internal sealed class RecapRecorder
{
    public static string FilePath => Path.Combine(Settings.Folder, "recap.json");

    readonly Func<RecapPrefs> prefs;
    readonly Func<string, string?> projectOfSession;
    readonly string file;
    RecapIngest ingest = new();
    List<RecapEvent> events = [];
    bool loaded;
    double saveAt = double.PositiveInfinity;
    readonly Func<double> clock;

    /// <summary>Bumped on every change so the panel refreshes.</summary>
    public int Revision { get; private set; }

    public RecapRecorder(Func<RecapPrefs> prefs, Func<string, string?> projectOfSession, Func<double> clock, string? file = null)
    {
        this.prefs = prefs; this.projectOfSession = projectOfSession; this.clock = clock; this.file = file ?? FilePath;
    }

    public static RecapCalendar Calendar => new(TimeZoneInfo.Local, CultureInfo.CurrentCulture.DateTimeFormat.FirstDayOfWeek);

    // ---- recording ----

    /// <summary>A hook event from the agent router (AgentEventRouter.HookObserved). Only the fields RecapIngest lists are read.</summary>
    public void NoteHook(string name, JsonObject payload, DateTimeOffset now)
    {
        if (!prefs().Enabled) return;
        Append(ingest.Events(name, payload, now));
    }

    /// <summary>The user answered a permission card on Pengu (SessionStore.PermissionNoted; allow / always = approved).</summary>
    public void NotePermission(PermissionDecision decision, string? sessionId)
    {
        if (!prefs().Enabled) return;
        string? project = sessionId != null && projectOfSession(sessionId) is { } p ? RecapIngest.SanitizeProject(p) : null;
        Append([new RecapEvent(DateTimeOffset.Now, decision == PermissionDecision.Deny ? RecapEventKind.PermissionDenied : RecapEventKind.PermissionApproved, project)]);
    }

    // ---- reading and clearing ----

    public RecapStats Stats(RecapRange range)
    {
        LoadIfNeeded();
        return RecapBuilder.Build(events, range, DateTimeOffset.Now, Calendar);
    }

    public int EventCount { get { LoadIfNeeded(); return events.Count; } }

    /// <summary>"Clear recap data": empties memory and deletes the file.</summary>
    public void Clear()
    {
        events = [];
        loaded = true;
        ingest = new RecapIngest();
        saveAt = double.PositiveInfinity;
        try { File.Delete(file); } catch (Exception e) { Console.WriteLine($"\nrecap: could not delete the file ({e.Message})"); }
        Revision++;
    }

    // ---- storage ----

    void Append(List<RecapEvent> add)
    {
        if (add.Count == 0) return;
        LoadIfNeeded();
        events.AddRange(add);
        if (events.Count > RecapLimits.MaxEvents + 500) events = RecapStoreRules.Pruned(events, DateTimeOffset.Now);
        Revision++;
        if (double.IsPositiveInfinity(saveAt)) saveAt = clock() + 5;
    }

    void LoadIfNeeded()
    {
        if (loaded) return;
        loaded = true;
        try { if (File.Exists(file)) events = RecapStoreRules.Decode(File.ReadAllBytes(file), DateTimeOffset.Now); }
        catch (Exception e) { Console.WriteLine($"\nrecap: could not read the file ({e.Message})"); }
    }

    /// <summary>Pet thread: the delayed save.</summary>
    public void Tick()
    {
        if (clock() >= saveAt) SaveNow();
    }

    public void SaveNow()
    {
        saveAt = double.PositiveInfinity;
        if (!loaded) return;
        events = RecapStoreRules.Pruned(events, DateTimeOffset.Now);
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            string tmp = file + ".tmp";
            File.WriteAllBytes(tmp, RecapStoreRules.Encode(events));
            File.Move(tmp, file, overwrite: true);
        }
        catch (Exception e) { Console.WriteLine($"\nrecap save failed: {e.Message}"); }
    }
}
