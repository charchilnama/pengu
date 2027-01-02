namespace Pengu.Core;

// The host's pure couple decisions (Swift PetController.reconcileScreens / passPartner), apart from the window code.

/// <summary>Which display each of the two penguins lives on.</summary>
public readonly record struct CoupleHomes(nint Primary, nint Partner)
{
    public bool SameDisplay => Primary == Partner;

    /// <summary>Null = no second penguin (couple mode off, or one display without the single-display opt-in).</summary>
    /// <param name="displays">Connected displays.</param>
    /// <param name="current">The display the primary pet is on now.</param>
    /// <param name="primaryHome">The homes so far (null = none yet); they are kept while their display exists.</param>
    public static CoupleHomes? Plan(IReadOnlyList<nint> displays, nint current, nint? primaryHome, nint? partnerHome,
                                    bool enabled, bool singleScreen)
    {
        if (!enabled || displays.Count == 0 || (displays.Count == 1 && !singleScreen)) return null;
        nint mine = primaryHome is { } p && displays.Contains(p) ? p : displays.Contains(current) ? current : displays[0];
        if (displays.Count == 1) return new(mine, mine);
        nint theirs = partnerHome is { } q && q != mine && displays.Contains(q) ? q : displays.First(d => d != mine);
        return new(mine, theirs);
    }
}

public enum PassKind { None, Leap, Stop }

public static class CouplePassing
{
    public const double LeapDuration = 0.65;

    /// <summary>Both on one floor: what a walker does when its path leads into the other penguin. x values are window
    /// origins. Stop is only for a free stroll; a directed walk carries on (the director wants them close).</summary>
    public static (PassKind Kind, double Landing) Decide(double x, double target, double otherX, double panelWidth,
                                                         RangeD range, bool directed)
    {
        double dir = target >= x ? 1 : -1;
        double ahead = (otherX - x) * dir;
        double near = panelWidth * 0.6, clear = panelWidth * 0.75;
        if (!(ahead > 0 && ahead < near)) return (PassKind.None, 0);
        double beyond = (target - otherX) * dir;
        double landing = otherX + dir * clear;
        if (beyond > panelWidth * 0.5 && landing >= range.LowerBound && landing <= range.UpperBound) return (PassKind.Leap, landing);
        return !directed && beyond > -near ? (PassKind.Stop, 0) : (PassKind.None, 0);
    }
}
