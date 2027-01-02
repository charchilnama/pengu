namespace Pengu.Core.Reactions;

/// <summary>Timings and clip names that both the director (engine) and the clips need (ThrowClips.swift, ScreenTurnClips.swift).</summary>
public static class CoupleTiming
{
    /// <summary>ThrowKit: window origins this far apart (design pt), and the same distance in model units.</summary>
    public const double ThrowGap = 150.0, ThrowDistance = 3.33;
    public const double ThrowRelease = 0.8, ThrowDuration = 3.0;

    public const string ThrowHimHerClip = "throwhim-her", ThrowHimHimClip = "throwhim-him";
    public const double ThrowHimHerDuration = 3.0, ThrowHimHimDuration = 0.95, ThrowHimLaunchAt = 0.95;

    public const string TurnPushClip = "couple-turn-push", TurnWatchClip = "couple-turn-watch";
    public const double TurnPushDuration = 1.9, TurnAt = 1.25;
}

public enum ThrowOutcome { Hit, Splat, Duck, CatchIt }

/// <summary>Which throws exist (ThrowClips.table / random).</summary>
public static class ThrowTable
{
    public static readonly IReadOnlyList<string> Styles = ["over", "lob", "spin"];

    public static readonly IReadOnlyList<(string Item, IReadOnlyList<ThrowOutcome> Outcomes)> Items =
    [
        ("snowball", [ThrowOutcome.Splat, ThrowOutcome.Duck, ThrowOutcome.CatchIt]), ("pie", [ThrowOutcome.Splat, ThrowOutcome.Duck]),
        ("fish", [ThrowOutcome.Hit, ThrowOutcome.Duck, ThrowOutcome.CatchIt]), ("pan", [ThrowOutcome.Hit, ThrowOutcome.Duck]),
        ("ball", [ThrowOutcome.Hit, ThrowOutcome.Duck, ThrowOutcome.CatchIt]), ("bouquet", [ThrowOutcome.Hit, ThrowOutcome.CatchIt]),
        ("anvil", [ThrowOutcome.Hit, ThrowOutcome.Duck]),
    ];

    /// <summary>The outcome as it appears in clip names ("catch" for CatchIt).</summary>
    public static string Id(ThrowOutcome o) => o == ThrowOutcome.CatchIt ? "catch" : o.ToString().ToLowerInvariant();

    /// <summary>A random throw: every item equally likely, then a style and an ending. <paramref name="avoid"/> = the item thrown last.</summary>
    public static (string Her, string Him, string Item) Random(string? avoid, Func<double>? random = null)
    {
        var next = random ?? System.Random.Shared.NextDouble;
        T Pick<T>(IReadOnlyList<T> l) => l[Math.Min(l.Count - 1, (int)(next() * l.Count))];
        var pick = Pick(Items.Where(i => i.Item != avoid).ToArray());
        var style = Pick(Styles);
        var tail = $"{style}-{pick.Item}-{Id(Pick(pick.Outcomes))}";
        return ("toss-" + tail, "got-" + tail, pick.Item);
    }
}
