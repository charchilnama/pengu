using System.Globalization;
using System.Text;

namespace Pengu.Core;

// The couple settings the Mac keeps in UserDefaults (PetController.couple*, CoupleNames.swift, CoupleSceneSettings.swift,
// CoupleDirector mood keys). Plain data: the app's Settings stores one instance and saves it.

public enum CoupleFrequency { Rare, Normal, Often }
/// <summary>How often a visit includes a story scene instead of a plain cuddle.</summary>
public enum CoupleSceneFrequency { Off, Sometimes, Often }
/// <summary>How long a visit lasts (number of slots between greeting and goodbye).</summary>
public enum CoupleVisitLength { Short, Normal, Long }

public sealed class CoupleSettings
{
    public bool Enabled { get; set; } = true;
    /// <summary>Opt-in: both penguins even with a single screen.</summary>
    public bool SingleScreen { get; set; }
    public CoupleFrequency Frequency { get; set; } = CoupleFrequency.Normal;
    public CoupleSceneFrequency Scenes { get; set; } = CoupleSceneFrequency.Sometimes;
    public CoupleVisitLength VisitLength { get; set; } = CoupleVisitLength.Normal;
    public bool Hammer { get; set; } = true;
    public bool Throws { get; set; } = true;
    /// <summary>False: the pet on the first screen is "him"; true: "her".</summary>
    public bool Swapped { get; set; }

    public string NameHim { get; set; } = CoupleNames.DefaultHim;
    public string NameHer { get; set; } = CoupleNames.DefaultHer;
    /// <summary>Scene ids switched off in the gallery (all on by default).</summary>
    public List<string> DisabledScenes { get; set; } = [];

    // mood, persisted by the director
    public double Anger { get; set; }
    public double Affinity { get; set; } = 0.3;
    public double MoodStamp { get; set; }
    public int AffinityDay { get; set; }

    public bool IsSceneEnabled(string id) => !DisabledScenes.Contains(id);

    public void SetSceneEnabled(bool on, params string[] ids)
    {
        var s = new SortedSet<string>(DisabledScenes, StringComparer.Ordinal);
        foreach (var id in ids) if (on) s.Remove(id); else s.Add(id);
        DisabledScenes = [.. s];
    }

    /// <summary>Scenes the director may pick (greetings stay on always).</summary>
    public IReadOnlyList<CoupleEpisode> Pool(IEnumerable<CoupleEpisode> all) =>
        [.. all.Where(e => e.Kind == CoupleSceneKind.Greeting || IsSceneEnabled(e.Id))];
}

public static class CoupleNames
{
    public const string DefaultHim = "Him", DefaultHer = "Her";
    public const int MaxLength = 20;

    /// <summary>Trimmed, single-line, at most <see cref="MaxLength"/> characters; null when empty.</summary>
    public static string? Clean(string s)
    {
        var t = string.Join(" ", s.Split(['\n', '\r', '\u000B', '\u000C', '\u0085', '\u2028', '\u2029'])).Trim();
        if (t.Length == 0) return null;
        var e = StringInfo.GetTextElementEnumerator(t);
        var sb = new StringBuilder();
        for (int n = 0; n < MaxLength && e.MoveNext(); n++) sb.Append(e.GetTextElement());
        return sb.ToString();
    }
}
