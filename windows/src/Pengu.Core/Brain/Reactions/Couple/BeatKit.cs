namespace Pengu.Core.Reactions;

/// <summary>
/// Port of BeatKit.swift: timing helpers for couple scenes, pure functions of time. The clip duration must include the
/// sum of all stops; hit times in <c>at</c> are CONTENT times (before the remap).
/// </summary>
public static class BeatKit
{
    /// <summary>A partner starts to react this long after the actor's impact.</summary>
    public const double ReactionDelay = 0.10;

    public static double Clamp01(double x) => BrainMath.SwiftMin(1, BrainMath.SwiftMax(0, x));

    /// <summary>0 -> 1 smoothstep between a and b (clamped).</summary>
    public static double Ramp(double t, double a, double b)
    {
        double s = Clamp01((t - a) / BrainMath.SwiftMax(1e-9, b - a));
        return s * s * (3 - 2 * s);
    }

    /// <summary>Wind-up (to -1) then strike (to +1, reached exactly at <paramref name="at"/>), stays +1.</summary>
    public static double Anticipate(double t, double at, double pull = 0.12, double snap = 0.06)
    {
        double t0 = at - snap - pull, t1 = at - snap;
        if (t <= t0) return 0;
        if (t < t1) return -Ramp(t, t0, t1);
        return -1 + 2 * Ramp(t, t1, at);
    }

    /// <summary>Impact envelope: 0 before at, 1 for stop seconds, then decays to 0 over decay.</summary>
    public static double Hit(double t, double at, double stop = 0.08, double decay = 0.2)
    {
        if (t < at) return 0;
        if (t <= at + stop) return 1;
        return 1 - Ramp(t, at + stop, at + stop + decay);
    }

    /// <summary>Time remap that freezes every channel at each impact.</summary>
    public static double HitStop(double t, params (double At, double Stop)[] hits)
    {
        double shift = 0.0;
        foreach (var h in hits.OrderBy(h => h.At))
        {
            double start = h.At + shift;
            if (t < start) return t - shift;
            if (t <= start + h.Stop) return h.At;
            shift += h.Stop;
        }
        return t - shift;
    }

    /// <summary>Total duration added by the freezes.</summary>
    public static double TotalStop(params (double At, double Stop)[] hits)
    {
        double sum = 0;
        foreach (var h in hits) sum += h.Stop;
        return sum;
    }

    /// <summary>Damped spring that starts at 1 at <paramref name="at"/> and rings to 0.</summary>
    public static double Settle(double t, double at, double hz = 3.5, double damp = 6)
    {
        if (t < at) return 0;
        double u = t - at;
        return Math.Exp(-damp * u) * Math.Cos(2 * Math.PI * hz * u);
    }

    /// <summary>Same spring but starting at 0 (sine).</summary>
    public static double Wobble(double t, double at, double hz = 3.5, double damp = 6)
    {
        if (t < at) return 0;
        double u = t - at;
        return Math.Exp(-damp * u) * Math.Sin(2 * Math.PI * hz * u);
    }

    /// <summary>0 -> 1 over [a, b] with a back-ease overshoot, ends exactly at 1.</summary>
    public static double Overshoot(double t, double a, double b, double c = 1.70158)
    {
        double s = Clamp01((t - a) / BrainMath.SwiftMax(1e-9, b - a)) - 1;
        return 1 + (c + 1) * s * s * s + c * s * s;
    }

    /// <summary>0 before a, rises over ramp, holds 1, falls over ramp from b to b + ramp.</summary>
    public static double Hold(double t, double a, double b, double ramp = 0.08) => Ramp(t, a, a + ramp) * (1 - Ramp(t, b, b + ramp));

    /// <summary>One smooth bump (0 -> 1 -> 0) in [at, at + width].</summary>
    public static double Pulse(double t, double at, double width)
    {
        double s = Clamp01((t - at) / BrainMath.SwiftMax(1e-9, width));
        return Math.Sin(Math.PI * s) * Math.Sin(Math.PI * s);
    }
}
