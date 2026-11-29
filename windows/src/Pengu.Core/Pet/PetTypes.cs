namespace Pengu.Core;

// Port of Sources/Pengu/Pet/PetTypes.swift (partial): ActivityLevel, IdleFrequency, FurQuality, PetPrefs and
// IdleReactionScheduler. PetMotion, PetEvent, AgentMood and PetBrain are NOT ported here (the brain integration comes later).

/// <summary>A closed range of doubles (Swift ClosedRange&lt;Double/CGFloat&gt;).</summary>
public readonly record struct RangeD(double LowerBound, double UpperBound);

/// <summary>Swift CGPoint.</summary>
public readonly record struct PointD(double X, double Y);

/// <summary>Swift CGSize.</summary>
public readonly record struct SizeD(double Width, double Height);

/// <summary>Swift CGVector.</summary>
public readonly record struct VectorD(double Dx, double Dy)
{
    public static readonly VectorD Zero = new(0, 0);
}

/// <summary>Swift CGRect (origin bottom-left, y up).</summary>
public readonly record struct RectD(double X, double Y, double Width, double Height)
{
    public double MinX => X;
    public double MinY => Y;
    public double MaxX => X + Width;
    public double MaxY => Y + Height;
}

/// <summary>How lively the pet is: how often it roams, sits, sleeps.</summary>
public enum ActivityLevel
{
    Calm = 0,
    Normal = 1,
    Lively = 2,
}

public static class ActivityLevelExtensions
{
    public static string Label(this ActivityLevel l) => new[] { "Calm", "Normal", "Lively" }[(int)l];

    /// <summary>Multiplier on the pause between activities (calm waits longer).</summary>
    public static double PauseFactor(this ActivityLevel l) => new[] { 1.8, 1.0, 0.55 }[(int)l];

    /// <summary>Multiplier on the "fall asleep after" delay (calm dozes off sooner, lively stays up longer).</summary>
    public static double SleepFactor(this ActivityLevel l) => new[] { 0.7, 1.0, 1.5 }[(int)l];

    /// <summary>Cumulative weights walk / look / hop (rest takes the rest) when roaming.</summary>
    public static (double Walk, double Look, double Hop) RoamingCuts(this ActivityLevel l) => l switch
    {
        ActivityLevel.Calm => (0.35, 0.60, 0.65),
        ActivityLevel.Normal => (0.55, 0.75, 0.85),
        _ => (0.70, 0.82, 0.95),
    };

    /// <summary>Cumulative weights look / rest (hop takes the rest) when not roaming.</summary>
    public static (double Look, double RestCut) StationaryCuts(this ActivityLevel l) => l switch
    {
        ActivityLevel.Calm => (0.30, 0.90),
        ActivityLevel.Normal => (0.45, 0.80),
        _ => (0.40, 0.60),
    };
}

/// <summary>How often the brain plays a random idle reaction (stretch, head scratch, love, wink).</summary>
public enum IdleFrequency
{
    Off = 0,
    Rare = 1,
    Normal = 2,
    Often = 3,
}

public static class IdleFrequencyExtensions
{
    public static string Label(this IdleFrequency f) => new[] { "Off", "Rare", "Normal", "Often" }[(int)f];

    /// <summary>Seconds between reactions (min...max), null = never.</summary>
    public static RangeD? Interval(this IdleFrequency f) => f switch
    {
        IdleFrequency.Off => null,
        IdleFrequency.Rare => new RangeD(90, 180),
        IdleFrequency.Normal => new RangeD(40, 90),
        _ => new RangeD(18, 40),
    };
}

/// <summary>Fur shell detail: Auto follows the pixel height (the original behaviour).</summary>
public enum FurQuality
{
    Auto = 0,
    Low = 1,
    High = 2,
}

public static class FurQualityExtensions
{
    public static string Label(this FurQuality q) => new[] { "Auto", "Low", "High" }[(int)q];

    /// <summary>Final fur shell scale for a given automatic recommendation (0.5...1). Swift Float.</summary>
    public static float ShellScale(this FurQuality q, float auto) => q switch
    {
        FurQuality.Auto => auto,
        FurQuality.Low => Math.Min(auto, 0.5f),
        _ => 1f,
    };
}

/// <summary>
/// Settings the pet reads (a plain value). The settings store (load/save, the Swift UserDefaults part) comes later;
/// until then use the defaults or set the properties directly.
/// </summary>
public sealed record PetPrefs
{
    public static readonly RangeD SizeRange = new(60, 160);
    public static readonly RangeD SpeedRange = new(50, 150);

    public double SizePercent { get; init; } = 100;
    public double WalkSpeedPercent { get; init; } = 100;
    public ActivityLevel Activity { get; init; } = ActivityLevel.Normal;
    public IdleFrequency IdleReactions { get; init; } = IdleFrequency.Normal;
    /// <summary>Automatic reactions to agent activity.</summary>
    public bool ReactToAgents { get; init; } = true;
    public bool FallScenes { get; init; } = true;
    public bool ThrowEffects { get; init; } = true;
    public bool ReduceMotion { get; init; } = false;
    public bool AlwaysOnTop { get; init; } = true;
    public bool AllSpaces { get; init; } = true;
    public FurQuality FurQuality { get; init; } = FurQuality.Auto;

    /// <summary>Window scale factor (1 = the original 200x240 pt window).</summary>
    public double Scale => Math.Min(Math.Max(SizePercent, SizeRange.LowerBound), SizeRange.UpperBound) / 100;

    public double WalkFactor => Math.Min(Math.Max(WalkSpeedPercent, SpeedRange.LowerBound), SpeedRange.UpperBound) / 100;

    /// <summary>Big fall scenes (parachute, plane, hat, cape).</summary>
    public bool AllowsFallScenes => FallScenes && !ReduceMotion;

    /// <summary>Drag held effects, throw trails, impacts and the dizzy overlay.</summary>
    public bool AllowsThrowEffects => ThrowEffects && !ReduceMotion;

    /// <summary>The small "boing" hop with dust after a short drop.</summary>
    public bool AllowsSmallDropScene => !ReduceMotion;

    public enum Section { Size, Behaviour, Effects, Window, Quality }

    /// <summary>Returns a copy with one panel section put back to its defaults.</summary>
    public PetPrefs Reset(Section section)
    {
        var d = new PetPrefs();
        return section switch
        {
            Section.Size => this with { SizePercent = d.SizePercent },
            Section.Behaviour => this with
            {
                WalkSpeedPercent = d.WalkSpeedPercent,
                Activity = d.Activity,
                IdleReactions = d.IdleReactions,
                ReactToAgents = d.ReactToAgents,
            },
            Section.Effects => this with { FallScenes = d.FallScenes, ThrowEffects = d.ThrowEffects, ReduceMotion = d.ReduceMotion },
            Section.Window => this with { AlwaysOnTop = d.AlwaysOnTop, AllSpaces = d.AllSpaces },
            _ => this with { FurQuality = d.FurQuality },
        };
    }

    /// <summary>Clamps the sliders to their ranges.</summary>
    public PetPrefs Clamped => this with
    {
        SizePercent = Math.Min(Math.Max(SizePercent, SizeRange.LowerBound), SizeRange.UpperBound),
        WalkSpeedPercent = Math.Min(Math.Max(WalkSpeedPercent, SpeedRange.LowerBound), SpeedRange.UpperBound),
    };

    // Persistence (Swift: Key, load(from: UserDefaults), save(to:)) is not ported: the settings store comes later.

    /// <summary>The values the pet reads right now. Written by the settings object.</summary>
    public static PetPrefs Current { get; set; } = new();
}

/// <summary>Random idle reactions: counts down while the pet is idle and awake, then names a reaction to play.</summary>
public sealed class IdleReactionScheduler
{
    public static readonly string[] Reactions = ["stretch", "head-scratch", "love", "wink"];

    readonly Func<double> random;

    public double Remaining { get; private set; }
    public IdleFrequency Frequency { get; private set; }

    public IdleReactionScheduler(IdleFrequency frequency, Func<double> random)
    {
        Frequency = frequency;
        this.random = random;
        Remaining = 0;
        Remaining = NextDelay(frequency, random());
    }

    public static double NextDelay(IdleFrequency f, double roll)
    {
        if (f.Interval() is not { } r) return double.PositiveInfinity;
        return r.LowerBound + Math.Min(Math.Max(roll, 0), 1) * (r.UpperBound - r.LowerBound);
    }

    public void SetFrequency(IdleFrequency f)
    {
        if (f == Frequency) return;
        Frequency = f;
        Remaining = NextDelay(f, random());
    }

    /// <summary>
    /// Advance by <paramref name="dt"/>. The clock only runs while <paramref name="eligible"/> (idle, awake, not walking,
    /// not busy, card closed). Returns a reaction name when one should play now.
    /// </summary>
    public string? Tick(double dt, bool eligible)
    {
        if (Frequency == IdleFrequency.Off || !eligible) return null;
        Remaining -= dt;
        if (!(Remaining <= 0)) return null;
        Remaining = NextDelay(Frequency, random());
        int i = Math.Min(Reactions.Length - 1, (int)(random() * Reactions.Length));
        return Reactions[i];
    }
}

