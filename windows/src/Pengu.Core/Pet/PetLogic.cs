namespace Pengu.Core;

// Port of Sources/Pengu/Pet/PetLogic.swift. Portions adapted from Coucou (MIT, (c) Louis Raille): walkRange, clampOrigin,
// stepToward, fall velocity and the activity-roll idea (DesktopMochiLogic.swift).

/// <summary>What Pengu does next while roaming.</summary>
public enum PetActivity
{
    Walk,
    LookAround,
    Hop,
    Rest,
    /// <summary>Eased move to another screen.</summary>
    Travel,
}

/// <summary>A planned activity with its parameters.</summary>
/// <param name="Activity">The activity.</param>
/// <param name="Duration">Seconds (lookAround / rest). Walks and hops are driven by distance / fixed duration.</param>
/// <param name="TargetX">Walk target (panel origin x). Unused for other activities.</param>
/// <param name="Speed">Walk speed in pt/s.</param>
public readonly record struct PetPlan(PetActivity Activity, double Duration = 0, double TargetX = 0, double Speed = 0);

/// <summary>Pure pet logic (no windowing): fully unit-testable.</summary>
public static class PetLogic
{
    // MARK: Constants
    public static readonly RangeD WalkSpeedRange = new(40, 55);
    public const double MinWalkDistance = 80;
    public const double HopDuration = 0.55;
    public const double HopHeight = 28;
    public const double TravelDuration = 0.9;
    public const double TravelChance = 0.15;
    public const double NoticeDistance = 130;
    public const double SleepCursorDistance = 150;
    public static readonly RangeD SleepDelayRange = new(180, 300);
    public static readonly RangeD LookDuration = new(2, 5);
    public static readonly RangeD RestDuration = new(3, 8);
    public static readonly RangeD PauseBetween = new(0.4, 1.2);
    public const double DragMargin = 24;
    public const double DragThreshold = 3;
    public const double Gravity = 2400;
    public const double MaxFallSpeed = 1400;
    public const double FloorLift = 2;

    // MARK: Geometry

    /// <summary>Panel origin y that puts the feet (at feetY above the panel bottom) on the bottom of visibleMinY.</summary>
    public static double FloorY(double visibleMinY, double feetY) => visibleMinY - feetY + FloorLift;

    /// <summary>Range of panel origin x that keeps the body on screen (0.2 panel-width edge allowance).</summary>
    public static RangeD WalkRange(RectD visibleFrame, double panelWidth)
    {
        double edge = panelWidth * 0.2;
        double lo = visibleFrame.MinX - edge;
        double hi = Math.Max(lo, visibleFrame.MaxX - panelWidth + edge);
        return new RangeD(lo, hi);
    }

    public static (double X, bool Arrived) StepToward(double x, double target, double speed, double dt)
    {
        double maxStep = speed * dt;
        double d = target - x;
        if (Math.Abs(d) <= maxStep) return (target, true);
        return (x + (d > 0 ? maxStep : -maxStep), false);
    }

    /// <summary>Clamp a panel origin to visibleFrame with margin at the sides and top; y never goes below floorY.</summary>
    public static PointD ClampDragOrigin(PointD o, SizeD panelSize, RectD visibleFrame, double margin, double floorY)
    {
        double xHi = Math.Max(visibleFrame.MinX + margin, visibleFrame.MaxX - panelSize.Width - margin);
        double yHi = Math.Max(floorY, visibleFrame.MaxY - panelSize.Height - margin);
        return new PointD(Math.Min(Math.Max(o.X, visibleFrame.MinX + margin), xHi),
                          Math.Min(Math.Max(o.Y, floorY), yHi));
    }

    public static double Clamp(double x, RangeD range) => Math.Min(Math.Max(x, range.LowerBound), range.UpperBound);

    public static double Direction(double x, double target, double last) => target > x ? 1 : (target < x ? -1 : last);

    // MARK: Motion curves

    /// <summary>Hop arc height at progress 0...1 (sine).</summary>
    public static double HopOffset(double progress, double scale = 1) =>
        HopHeight * scale * Math.Sin(Math.PI * Math.Min(Math.Max(progress, 0), 1));

    public static double EaseInOut(double t)
    {
        double c = Math.Min(Math.Max(t, 0), 1);
        return c * c * (3 - 2 * c);
    }

    /// <summary>
    /// Fall integration. y is the panel origin y, v the downward speed. Returns the landing speed when touched down.
    /// speedLimit (parachute, hat...) clamps the downward speed when non-null.
    /// scale = pet size factor: lengths and speeds scale, time does not.
    /// </summary>
    public static (double Y, double V, double? LandedSpeed) FallStep(double y, double v, double floorY, double dt,
                                                                      double? speedLimit = null, double scale = 1)
    {
        double nv = Math.Min(v + Gravity * scale * dt, MaxFallSpeed * scale);
        if (speedLimit is { } lim) nv = Math.Min(nv, Math.Max(0, lim));
        double ny = y - nv * dt;
        if (ny <= floorY) return (floorY, 0, nv);
        return (ny, nv, null);
    }

    // MARK: Release (drop / throw / rocket)

    /// <summary>Release speed (pt/s) from which a release is a throw / a rocket.</summary>
    public const double ThrowSpeed = 225;
    public const double RocketSpeed = 1150;
    /// <summary>Release velocity cap (pt/s).</summary>
    public const double MaxReleaseSpeed = 1650;
    /// <summary>Window of recent pointer samples used for the release velocity (seconds).</summary>
    public const double VelocityWindow = 0.1;

    public enum ReleaseKind { Drop, Throw, Rocket }

    public static ReleaseKind ClassifyRelease(double speed)
    {
        if (speed >= RocketSpeed) return ReleaseKind.Rocket;
        if (speed >= ThrowSpeed) return ReleaseKind.Throw;
        return ReleaseKind.Drop;
    }

    public readonly record struct PointerSample(double T, PointD P);

    /// <summary>
    /// Pointer velocity (pt/s, screen coordinates, y up) from recent samples: least-squares slope of x(t) and y(t)
    /// over the samples within window of now. Fewer than 2 samples or a span under 20 ms gives zero. The length is
    /// capped at MaxReleaseSpeed.
    /// </summary>
    public static VectorD ReleaseVelocity(IReadOnlyList<PointerSample> samples, double now, double window = VelocityWindow)
    {
        var s = new List<PointerSample>();
        foreach (var q in samples)
            if (now - q.T <= window && q.T <= now + 0.001) s.Add(q);
        if (s.Count < 2) return VectorD.Zero;
        var first = s[0];
        var last = s[^1];
        if (!(last.T - first.T >= 0.02)) return VectorD.Zero;
        // A pointer that stopped well before the release: the newest sample is stale.
        if (!(now - last.T <= window * 0.6)) return VectorD.Zero;
        double n = s.Count;
        double sumT = 0, sumX = 0, sumY = 0;
        foreach (var q in s) sumT += q.T;
        foreach (var q in s) sumX += q.P.X;
        foreach (var q in s) sumY += q.P.Y;
        double mt = sumT / n;
        double mx = sumX / n;
        double my = sumY / n;
        double stt = 0.0, stx = 0.0, sty = 0.0;
        foreach (var q in s)
        {
            double dt = q.T - mt;
            stt += dt * dt;
            stx += dt * (q.P.X - mx);
            sty += dt * (q.P.Y - my);
        }
        if (!(stt > 1e-9)) return VectorD.Zero;
        var v = new VectorD(stx / stt, sty / stt);
        double sp = Math.Sqrt(v.Dx * v.Dx + v.Dy * v.Dy);
        if (sp > MaxReleaseSpeed) v = new VectorD(v.Dx * MaxReleaseSpeed / sp, v.Dy * MaxReleaseSpeed / sp);
        return v;
    }

    // MARK: Resize (pet size setting)

    /// <summary>
    /// New panel origin after the pet window changes size, keeping the feet (bottom centre) where they were, the pet on
    /// the floor when grounded, and the whole window inside visibleFrame horizontally and under the top of the screen.
    /// floorY is the origin y with the feet on the floor at the NEW size.
    /// </summary>
    public static PointD ResizedOrigin(PointD origin, PointD oldFeet, PointD newFeet, SizeD newSize,
                                       RectD visibleFrame, double floorY, bool grounded)
    {
        double fx = origin.X + oldFeet.X, fy = origin.Y + oldFeet.Y;
        var range = WalkRange(visibleFrame, newSize.Width);
        double x = Clamp(fx - newFeet.X, range);
        if (grounded) return new PointD(x, floorY);
        double yHi = Math.Max(floorY, visibleFrame.MaxY - newSize.Height);
        return new PointD(x, Math.Min(Math.Max(fy - newFeet.Y, floorY), yHi));
    }

    /// <summary>Pause between activities, stretched or shortened by the activity level.</summary>
    public static double PauseDuration(double roll, ActivityLevel level) => Lerp(PauseBetween, roll) * level.PauseFactor();

    // MARK: Cursor and sleep

    public static bool NoticesCursor(double distance, double scale = 1) => distance < NoticeDistance * scale;

    /// <summary>Cursor activity near the pet (resets the sleep clock): close and actually moving.</summary>
    public static bool IsCursorActive(double distance, double moved, double scale = 1) =>
        distance < SleepCursorDistance * scale && moved > 1;

    /// <summary>Quiet time before falling asleep for a user-chosen number of minutes (0 = never), +/- 15 %.</summary>
    public static double SleepDelay(int minutes, double roll, ActivityLevel level = ActivityLevel.Normal)
    {
        if (!(minutes > 0)) return double.PositiveInfinity;
        return (double)minutes * 60 * (0.85 + 0.3 * roll) * level.SleepFactor();
    }

    public static double SleepDelay(double roll) =>
        SleepDelayRange.LowerBound + roll * (SleepDelayRange.UpperBound - SleepDelayRange.LowerBound);

    public static bool ShouldSleep(double idleFor, double delay, double cursorDistance, double scale = 1) =>
        idleFor >= delay && cursorDistance >= SleepCursorDistance * scale;

    // MARK: Activity choice (roll in 0..<1)

    public static double Lerp(RangeD r, double roll) => r.LowerBound + roll * (r.UpperBound - r.LowerBound);

    /// <summary>
    /// Weighted pick (see ActivityLevel for the cut points). Normal, roaming: walk 55 %, look 20 %, hop 10 %, rest 15 %.
    /// Not roaming: no walking.
    /// </summary>
    public static PetActivity NextActivity(double roll, bool roaming, ActivityLevel level = ActivityLevel.Normal)
    {
        if (roaming)
        {
            var c = level.RoamingCuts();
            if (roll < c.Walk) return PetActivity.Walk;
            if (roll < c.Look) return PetActivity.LookAround;
            if (roll < c.Hop) return PetActivity.Hop;
            return PetActivity.Rest;
        }
        var s = level.StationaryCuts();
        if (roll < s.Look) return PetActivity.LookAround;
        if (roll < s.RestCut) return PetActivity.Rest;
        return PetActivity.Hop;
    }

    /// <summary>
    /// Walk target at least minDistance from x within range; null when there is no room.
    /// side and pos are rolls in 0..&lt;1.
    /// </summary>
    public static double? WalkTarget(double x, RangeD range, double side, double pos, double minDistance = MinWalkDistance)
    {
        double leftHi = Math.Min(x - minDistance, range.UpperBound);
        double rightLo = Math.Max(x + minDistance, range.LowerBound);
        double leftLen = Math.Max(0, leftHi - range.LowerBound);
        double rightLen = Math.Max(0, range.UpperBound - rightLo);
        double total = leftLen + rightLen;
        if (!(total > 0)) return null;
        double p = side * total;
        if (p < leftLen || rightLen == 0)
            return range.LowerBound + pos * leftLen;
        return rightLo + pos * rightLen;
    }

    /// <summary>
    /// Plans the next activity. roll supplies uniform randoms in 0..&lt;1 (inject for tests); the ORDER of draws is part of
    /// the contract. level = activity level, speedFactor = walking speed setting (1 = 100 %), scale = pet size factor.
    /// The planned walk speed is in DESIGN pt/s; the walk distance limit scales with the pet.
    /// </summary>
    public static PetPlan Plan(double x, RangeD range, bool roaming, bool multiScreen,
                               ActivityLevel level = ActivityLevel.Normal, double speedFactor = 1,
                               double scale = 1, Func<double>? roll = null)
    {
        ArgumentNullException.ThrowIfNull(roll);
        switch (NextActivity(roll(), roaming, level))
        {
            case PetActivity.Walk:
                if (multiScreen && roll() < TravelChance) return new PetPlan(PetActivity.Travel);
                double side = roll();
                double pos = roll();
                if (WalkTarget(x, range, side, pos, MinWalkDistance * scale) is { } t)
                {
                    double s = (WalkSpeedRange.LowerBound + roll() * (WalkSpeedRange.UpperBound - WalkSpeedRange.LowerBound)) * speedFactor;
                    return new PetPlan(PetActivity.Walk, TargetX: t, Speed: s);
                }
                return new PetPlan(PetActivity.LookAround, Duration: Lerp(LookDuration, roll()));
            case PetActivity.LookAround:
                return new PetPlan(PetActivity.LookAround, Duration: Lerp(LookDuration, roll()));
            case PetActivity.Rest:
                return new PetPlan(PetActivity.Rest, Duration: Lerp(RestDuration, roll()));
            case PetActivity.Hop:
                return new PetPlan(PetActivity.Hop);
            default:
                return new PetPlan(PetActivity.Travel);
        }
    }
}

