using System.Text.Json;
using Pengu.Core.Reactions;

namespace Pengu.Pet;

/// <summary>
/// Port of ReactionFeedbackStore (Sources/Pengu/UI/Panel/PenguSettings.swift): Keep / Change / Drop and a note per clip,
/// with the previous round kept as a reminder, plus the Reactions page's "Also play on the desktop Pengu" switch
/// (Mac: pengu.reactionOnDesktop). Stored in %APPDATA%\Pengu\reactions.json. Panel thread only.
/// </summary>
public static class ReactionFeedback
{
    public enum Verdict { None, Keep, Change, Drop }

    public sealed class Entry
    {
        public Verdict Verdict { get; set; }
        public string Note { get; set; } = "";
    }

    sealed class Stored
    {
        public int Round { get; set; }
        public bool AlsoOnDesktop { get; set; } = true;
        public Dictionary<string, Entry> Entries { get; set; } = [];
        public Dictionary<string, Entry> Previous { get; set; } = [];
    }

    /// <summary>Bump when the clips are redone (Mac roundNumber).</summary>
    public const int RoundNumber = 4;

    static readonly Stored data = Load();
    public static string FilePath => Path.Combine(Settings.Folder, "reactions.json");

    public static bool AlsoOnDesktop
    {
        get => data.AlsoOnDesktop;
        set { data.AlsoOnDesktop = value; Save(); }
    }

    public static Entry Get(string name) => data.Entries.TryGetValue(name, out var e) ? e : new Entry();

    /// <summary>What was said about this clip in the previous round, e.g. "Change: add hearts", or null.</summary>
    public static string? PreviousText(string name)
    {
        if (!data.Previous.TryGetValue(name, out var e) || (e.Verdict == Verdict.None && e.Note.Length == 0)) return null;
        var v = e.Verdict == Verdict.None ? "" : e.Verdict.ToString();
        return string.Join(": ", new[] { v, e.Note }.Where(s => s.Length > 0));
    }

    public static void Set(string name, Verdict? verdict = null, string? note = null)
    {
        var e = Get(name);
        var n = new Entry { Verdict = verdict ?? e.Verdict, Note = note ?? e.Note };
        data.Entries[name] = n;
        Save();
    }

    /// <summary>Plain-text summary to paste into the chat.</summary>
    public static string Summary()
    {
        var lines = new List<string> { $"Pengu reaction feedback (round {RoundNumber}):" };
        foreach (var r in ReactionCatalog.Shared.All)
        {
            var e = Get(r.Name);
            if (e.Verdict == Verdict.None && e.Note.Length == 0) continue;
            lines.Add($"- {r.Title} ({r.Name}): {e.Verdict.ToString().ToLowerInvariant()}" + (e.Note.Length == 0 ? "" : " — " + e.Note));
        }
        if (lines.Count == 1) lines.Add("(nothing rated yet)");
        return string.Join("\n", lines);
    }

    static Stored Load()
    {
        Stored s = new();
        try
        {
            if (File.Exists(FilePath)) s = JsonSerializer.Deserialize<Stored>(File.ReadAllText(FilePath)) ?? new Stored();
        }
        catch (Exception e) { Console.Error.WriteLine($"\nreactions: could not read {FilePath} ({e.Message})"); s = new Stored(); }
        if (s.Round < RoundNumber)
        {
            if (s.Entries.Count > 0) s.Previous = s.Entries;
            s.Entries = [];
            s.Round = RoundNumber;
        }
        return s;
    }

    static void Save()
    {
        try
        {
            Directory.CreateDirectory(Settings.Folder);
            var tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(data, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(tmp, FilePath, overwrite: true);
        }
        catch (Exception e) { Console.Error.WriteLine($"\nreactions: could not save ({e.Message})"); }
    }
}
