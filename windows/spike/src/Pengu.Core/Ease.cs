namespace Pengu.Core;

/// <summary>Port of the Swift `Ease` helpers (Brain/Reactions/ReactionCore.swift). Pure functions.</summary>
public static class Ease
{
    public static double Clamp01(double x) => Math.Min(1, Math.Max(0, x));

    public static double Smooth(double x, double a, double b)
    {
        double t = Clamp01((x - a) / (b - a));
        return t * t * (3 - 2 * t);
    }

    public static double Bump(double x, double a, double b, double c, double d)
        => Smooth(x, a, b) * (1 - Smooth(x, c, d));

    public static double Wave(double t, double hz, double phase = 0)
        => Math.Sin(2 * Math.PI * hz * t + phase);
}
