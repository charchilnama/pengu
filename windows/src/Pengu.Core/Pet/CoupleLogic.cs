namespace Pengu.Core;

// Port of CoupleLogic.swift (pure rules): how often a visit happens, where the visitor stands, what the two do and the
// shared walk, mood and affinity, scene selection, reactions to the user. The state machine is CoupleDirector.cs.

/// <summary>One step of the plain visit script (Swift CoupleAct).</summary>
public abstract record CoupleAct
{
    CoupleAct() { }
    /// <summary>A reaction clip played by both (the pet on the right plays the mirrored "-l" version).</summary>
    public sealed record Clip(string Name, double Seconds) : CoupleAct;
    /// <summary>Both walk the same way at the same speed for about Distance design points.</summary>
    public sealed record WalkTogether(double Distance) : CoupleAct;
}

public enum CoupleSlot { Scene, Classic }

public static class CoupleSettingExtensions
{
    /// <summary>Seconds between the end of one visit and the start of the next (a random value in this range).</summary>
    public static RangeD DelayRange(this CoupleFrequency f) => f switch
    {
        CoupleFrequency.Rare => new(360, 900),
        CoupleFrequency.Normal => new(90, 240),
        _ => new(40, 100),
    };

    /// <summary>Chance that one visit slot is a story scene (otherwise a plain cuddle / stroll).</summary>
    public static double SceneChance(this CoupleSceneFrequency f) => f switch
    {
        CoupleSceneFrequency.Off => 0,
        CoupleSceneFrequency.Sometimes => 0.45,
        _ => 0.9,
    };

    /// <summary>Number of slots between greeting and goodbye (closed range).</summary>
    public static (int Lo, int Hi) Slots(this CoupleVisitLength l) => l switch
    {
        CoupleVisitLength.Short => (1, 1),
        CoupleVisitLength.Normal => (1, 2),
        _ => (2, 3),
    };
}

// Mood and affinity

public enum CoupleEvent { Visit, Hug, Poke, TaskFinished }

/// <summary>Her anger (0 calm ... 1 furious, always cools down within AngerSecondsToCalm) and the couple's affinity
/// (0...1, falls a little each day, makes visits more frequent and hearts more likely). Times are passed in (epoch s).</summary>
public sealed record CoupleMood
{
    public double Anger { get; set; }
    public double Affinity { get; set; } = 0.3;
    public double Stamp { get; set; }
    /// <summary>Day number (epoch days) of the last affinity decay.</summary>
    public int Day { get; set; }

    /// <summary>Seconds a fully furious she needs to calm down by herself.</summary>
    public const double AngerSecondsToCalm = 200.0;
    public const double AffinityDailyKeep = 0.92;

    public static double Clamp01(double x) => Math.Min(1, Math.Max(0, x));

    /// <summary>Anger cools down linearly, affinity decays once per day.</summary>
    public void Advance(double now)
    {
        if (Stamp <= 0) { Stamp = now; Day = (int)(now / 86400); return; }
        double dt = Math.Max(0, now - Stamp);
        Stamp = now;
        Anger = Clamp01(Anger - dt / AngerSecondsToCalm);
        int today = (int)(now / 86400);
        int days = Math.Min(60, Math.Max(0, today - Day));
        if (days > 0) Affinity = Clamp01(Affinity * Math.Pow(AffinityDailyKeep, days));
        Day = Math.Max(Day, today);
    }

    public void BumpAnger(double delta) => Anger = Clamp01(Anger + delta);
    public void Add(CoupleEvent e) => Affinity = Clamp01(Affinity + e switch
    {
        CoupleEvent.Visit => 0.03,
        CoupleEvent.Hug => 0.02,
        CoupleEvent.Poke => 0.01,
        _ => 0.04,
    });
    /// <summary>After an abort (drag, sleep, card, screen change ...): she is never left furious.</summary>
    public void CalmAfterAbort() => Anger = Math.Min(Anger, 0.35);

    /// <summary>Multiplier on the delay between visits: 1 with no affinity, 0.6 with full affinity.</summary>
    public double VisitDelayFactor => 1 - 0.4 * Affinity;
    /// <summary>Chance of an extra heart in the couple clips (0.2 ... 0.8).</summary>
    public double HeartChance => 0.2 + 0.6 * Affinity;
}

// Reactions to the user

public enum CoupleTrigger { TaskFinished, Error, NeedsYou, UserReturned, PokeHer, PokeHim, ManyPokesHim, PartnerFellAsleep }

/// <summary>What the couple does extra for one trigger. Clip lists are candidates: the first that exists is played.</summary>
public sealed class CoupleReactionPlan
{
    public double AngerDelta { get; set; }
    public CoupleEvent? Event { get; set; }
    /// <summary>The partner makes a comfort visit within this many seconds.</summary>
    public double? ComfortDelay { get; set; }
    /// <summary>Steps inserted into a visit that is already running.</summary>
    public IReadOnlyList<CoupleStepKind> TogetherSteps { get; set; } = [];
    public IReadOnlyList<string> HimClips { get; set; } = [];
    public IReadOnlyList<string> HerClips { get; set; } = [];
    /// <summary>The second pet reacts a beat later.</summary>
    public double ClipDelay { get; set; }
    /// <summary>He runs over to her (short visit).</summary>
    public bool RunToHer { get; set; }
    public string? JealousScene { get; set; }
    /// <summary>The partner yawns and falls asleep after this many seconds.</summary>
    public double? SleepFollowDelay { get; set; }
}

public static class CoupleReactionLogic
{
    public static CoupleReactionPlan Plan(CoupleTrigger t, bool together, double roll = 0.5)
    {
        var p = new CoupleReactionPlan();
        switch (t)
        {
            case CoupleTrigger.TaskFinished:
                p.AngerDelta = -0.2;
                p.Event = CoupleEvent.TaskFinished;
                if (together) p.TogetherSteps = [new CoupleStepKind.Play("couple-highfive", 2.2), new CoupleStepKind.Play("couple-hug", 3.4)];
                else { p.HerClips = ["couple-highfive-her", "celebrate"]; p.HimClips = ["celebrate"]; p.ClipDelay = 0.5; }
                break;
            case CoupleTrigger.Error:
                p.AngerDelta = 0.35;
                if (together) p.TogetherSteps = [new CoupleStepKind.Play("couple-blame", 2.4), new CoupleStepKind.Play("couple-hug", 3.0)];
                else { p.HimClips = ["couple-worried", "surprised"]; p.HerClips = ["couple-blame"]; p.ComfortDelay = 6 + 2 * Math.Min(1, Math.Max(0, roll)); }
                break;
            case CoupleTrigger.NeedsYou:
                p.ClipDelay = 0.6;
                break;
            case CoupleTrigger.UserReturned:
                p.HimClips = ["couple-wave-him", "wave", "wink"]; p.HerClips = ["wink", "love"]; p.ClipDelay = 0.4;
                break;
            case CoupleTrigger.PokeHer:
                p.AngerDelta = -0.25;
                p.Event = CoupleEvent.Poke;
                p.HimClips = ["wave", "wink"]; p.ClipDelay = 0.5;
                break;
            case CoupleTrigger.PokeHim:
                p.Event = CoupleEvent.Poke;
                p.RunToHer = roll < 0.5;
                break;
            case CoupleTrigger.ManyPokesHim:
                p.AngerDelta = 0.2;
                p.JealousScene = "B8";
                break;
            case CoupleTrigger.PartnerFellAsleep:
                p.HimClips = ["tired"]; p.HerClips = ["tired"];
                p.SleepFollowDelay = 4 + 5 * Math.Min(1, Math.Max(0, roll));
                break;
        }
        return p;
    }

    public static string? FirstExisting(IEnumerable<string> names, Func<string, bool> exists) => names.FirstOrDefault(exists);
}

/// <summary>Counts recent pokes on one pet (many pokes on him make her jealous).</summary>
public sealed class PokeTracker
{
    public const double Window = 20.0;
    public const int ManyThreshold = 5;
    readonly List<double> times = [];
    public IReadOnlyList<double> Times => times;

    /// <summary>Records a poke and returns how many happened inside the window.</summary>
    public int Record(double now)
    {
        times.Add(now);
        times.RemoveAll(t => now - t > Window);
        return times.Count;
    }
    public void Reset() => times.Clear();
    public static bool IsMany(int count) => count >= ManyThreshold;
}

public static class CoupleLogic
{
    public const string MeetClip = "couple-meet", NuzzleClip = "couple-nuzzle", HoldClip = "couple-hold", WaveClip = "couple-wave";

    static double Unit(double x, double top) => Math.Min(top, Math.Max(0, x));

    /// <summary>Seconds until the next visit.</summary>
    public static double NextVisitDelay(CoupleFrequency f, double roll)
    {
        var r = f.DelayRange();
        return r.LowerBound + Unit(roll, 1) * (r.UpperBound - r.LowerBound);
    }

    /// <summary>Distance between the two window origins when they stand side by side (bodies nearly touch).</summary>
    public static double SideGap(double panelWidth) => panelWidth * 0.36;

    /// <summary>Where the visitor stands next to the host. Prefers preferRight; falls back to the other side when the host
    /// is too close to the edge of its walk range.</summary>
    public static (double X, bool VisitorOnRight) MeetSpot(double hostX, RangeD range, double gap, bool preferRight)
    {
        double rightX = hostX + gap, leftX = hostX - gap;
        bool rightFits = rightX <= range.UpperBound, leftFits = leftX >= range.LowerBound;
        bool onRight = preferRight ? (rightFits || !leftFits) : !(leftFits || !rightFits);
        double x = onRight ? rightX : leftX;
        return (Math.Min(Math.Max(x, range.LowerBound), range.UpperBound), onRight);
    }

    /// <summary>The script of one visit: meet, one or two cuddles, maybe a stroll together, wave goodbye.</summary>
    public static IReadOnlyList<CoupleAct> Script(IReadOnlyList<double> rolls)
    {
        double R(int i) => i < rolls.Count ? Unit(rolls[i], 0.999) : 0.5;
        var s = new List<CoupleAct> { new CoupleAct.Clip(MeetClip, 2.6) };
        CoupleAct[] cuddles = [new CoupleAct.Clip(NuzzleClip, 3.8), new CoupleAct.Clip(HoldClip, 4.2)];
        int first = (int)(R(0) * 2);
        s.Add(cuddles[first]);
        if (R(1) < 0.5) s.Add(cuddles[1 - first]);
        if (R(2) < 0.6) s.Add(new CoupleAct.WalkTogether(160 + 140 * R(3)));
        s.Add(new CoupleAct.Clip(WaveClip, 2.4));
        return s;
    }

    /// <summary>Shared walk: both move distance the same way (toward the side with more room), clamped to the range.</summary>
    public static (double Left, double Right, double Direction) WalkTargets(double leftX, double rightX, RangeD range, double distance)
    {
        double roomRight = range.UpperBound - rightX, roomLeft = leftX - range.LowerBound;
        double dir = roomRight >= roomLeft ? 1 : -1;
        double room = Math.Max(0, dir > 0 ? roomRight : roomLeft);
        double d = Math.Min(distance, room) * dir;
        return (leftX + d, rightX + d, dir);
    }

    /// <summary>Clip name for the pet whose partner stands on its right or left.</summary>
    public static string ClipName(string name, bool partnerOnRight) => partnerOnRight ? name : name + "-l";

    // Scene selection

    /// <summary>What each slot of this visit is. rolls[0] = length, then one per slot.</summary>
    public static IReadOnlyList<CoupleSlot> PlanSlots(CoupleSceneFrequency frequency, CoupleVisitLength length, IReadOnlyList<double> rolls)
    {
        double R(int i) => i < rolls.Count ? Unit(rolls[i], 0.999) : 0.5;
        var (lo, hi) = length.Slots();
        int n = lo + (int)(R(0) * (hi - lo + 1));
        return [.. Enumerable.Range(0, n).Select(i => R(i + 1) < frequency.SceneChance() ? CoupleSlot.Scene : CoupleSlot.Classic)];
    }

    /// <summary>A plain cuddle / stroll slot expressed as steps.</summary>
    public static IReadOnlyList<CoupleStepKind> ClassicSteps(double roll, double roll2 = 0.5)
    {
        double r = Unit(roll, 0.999), r2 = Unit(roll2, 1);
        if (r < 0.4) return [new CoupleStepKind.Play(NuzzleClip, 3.8)];
        if (r < 0.8) return [new CoupleStepKind.Play(HoldClip, 4.2)];
        return [new CoupleStepKind.WalkTogether(160 + 140 * r2)];
    }

    /// <summary>Weights of the scene families for the next scene.</summary>
    public static IReadOnlyList<(CoupleSceneKind Kind, double Weight)> FamilyWeights(double anger, CoupleSceneKind? after, int? hour = null)
    {
        if (after == CoupleSceneKind.Fight) return [(CoupleSceneKind.MakeUp, 100), (CoupleSceneKind.Cozy, 1)];
        double cozy = anger < 0.3 ? 2.5 : 0.3;
        if (hour is int h && (h >= 18 || h < 5)) cozy *= 1.5;
        return [(CoupleSceneKind.Fun, 3), (CoupleSceneKind.Tease, 2),
                (CoupleSceneKind.Fight, anger >= 0.45 ? 3 : 0),
                (CoupleSceneKind.MakeUp, anger > 0.2 ? 4 : 0),
                (CoupleSceneKind.Cozy, cozy)];
    }

    /// <summary>Scenes that may be picked right now (random picks never include greetings or reaction-only scenes).</summary>
    public static IReadOnlyList<CoupleEpisode> Eligible(IEnumerable<CoupleEpisode> all, double anger, bool hammerOn, string? lastId,
                                                        CoupleSceneKind? kind = null, bool ignoreAnger = false) =>
        [.. all.Where(e => e.Kind != CoupleSceneKind.Greeting && e.Kind != CoupleSceneKind.Reaction && (kind == null || e.Kind == kind)
            && (ignoreAnger || (anger >= e.AngerRange.LowerBound && anger <= e.AngerRange.UpperBound))
            && (hammerOn || !e.UsesHammer) && e.Id != lastId && e.Weight > 0)];

    /// <summary>Index of the weighted pick; -1 when no weight is positive.</summary>
    public static int WeightedPick(IReadOnlyList<double> weights, double roll)
    {
        double total = weights.Sum(w => Math.Max(0, w));
        if (total <= 0) return -1;
        double t = Unit(roll, 0.999999) * total;
        int last = -1;
        for (int i = 0; i < weights.Count; i++)
        {
            if (weights[i] <= 0) continue;
            if (t < weights[i]) return i;
            t -= weights[i];
            last = i;
        }
        return last;
    }

    /// <summary>A family by weight, then a scene of that family by weight. No repeat of lastId, respects the anger range
    /// and the hammer toggle. forceKind limits it to one family (make-ups after a fight).</summary>
    public static CoupleEpisode? PickEpisode(IEnumerable<CoupleEpisode> all, double anger, bool hammerOn, string? lastId,
                                             CoupleSceneKind? lastKind, double familyRoll, double sceneRoll,
                                             CoupleSceneKind? forceKind = null, bool ignoreAnger = false, int? hour = null)
    {
        var pool = Eligible(all, anger, hammerOn, lastId, forceKind, ignoreAnger);
        if (pool.Count == 0) return null;
        var kinds = forceKind is CoupleSceneKind f ? [(f, 1.0)] : FamilyWeights(anger, lastKind, hour);
        var present = kinds.Where(k => pool.Any(e => e.Kind == k.Kind)).ToList();
        int ki = WeightedPick([.. present.Select(k => k.Weight)], familyRoll);
        var kind = ki < 0 ? pool[0].Kind : present[ki].Kind;
        var inKind = pool.Where(e => e.Kind == kind).ToList();
        int i = WeightedPick([.. inKind.Select(e => e.Weight)], sceneRoll);
        return i < 0 ? inKind.FirstOrDefault() : inKind[i];
    }

    /// <summary>A greeting scene by weight; null when none exists (the plain meet clip is used).</summary>
    public static CoupleEpisode? PickGreeting(IEnumerable<CoupleEpisode> all, double roll)
    {
        var g = all.Where(e => e.Kind == CoupleSceneKind.Greeting && e.Weight > 0).ToList();
        int i = WeightedPick([.. g.Select(e => e.Weight)], roll);
        return i < 0 ? null : g[i];
    }

    /// <summary>Clip a pet plays for name: "name-role" when it exists, else "name", else null.</summary>
    public static string? ResolveClip(string name, CoupleRole role, Func<string, bool> exists)
    {
        var asym = name + "-" + role.Id();
        if (exists(asym)) return asym;
        return exists(name) ? name : null;
    }

    /// <summary>Every Play / PlayAt must resolve for both roles and each resolved clip needs its "-l" twin.</summary>
    public static IReadOnlyList<string> ClipGaps(IEnumerable<CoupleStepKind> steps, Func<string, bool> exists)
    {
        var gaps = new SortedSet<string>(StringComparer.Ordinal);
        foreach (var step in steps)
        {
            var name = step switch { CoupleStepKind.Play p => p.Base, CoupleStepKind.PlayAt a => a.Base, _ => null };
            if (name == null) continue;
            foreach (var role in new[] { CoupleRole.Him, CoupleRole.Her })
            {
                var n = ResolveClip(name, role, exists);
                if (n == null) gaps.Add($"{name}: no clip for {role.Id()}");
                else if (!exists(n + "-l")) gaps.Add($"{n}: missing mirrored twin {n}-l");
            }
        }
        return [.. gaps];
    }
}
