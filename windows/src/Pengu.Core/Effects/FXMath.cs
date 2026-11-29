namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/FXMath.swift: pure helpers for the effects overlay. Scenes are written in
// "prototype pixels" (a 400x480 canvas = 2x the 200x240 pt pet window, y down); the overlay scales them to the window.

public static class FX
{
    public const double W = 400.0, H = 480.0;     // prototype canvas (px)
    public const double Cx = 200.0, Base = 428.0; // penguin centre x and feet y in prototype px (y down)

    public static double Clamp(double v, double a = 0, double b = 1) => Math.Min(b, Math.Max(a, v));
    public static double Seg(double t, double a, double b) => Clamp((t - a) / (b - a));
    public static double Ease(double t) => t * t * (3 - 2 * t);
    public static double EaseOut(double t) => 1 - Math.Pow(1 - t, 3);
    public static double BackOut(double t) { const double c = 1.9; return 1 + (c + 1) * Math.Pow(t - 1, 3) + c * Math.Pow(t - 1, 2); }
    public static double Lerp(double a, double b, double k) => a + (b - a) * k;
}

/// <summary>Seeded generator (same sequence for the same seed), like the prototype's <c>rng</c>. A class here (Swift: a
/// struct): every owner keeps its own instance; use <see cref="Clone"/> where the Swift code copies one.</summary>
public sealed class FXRandom
{
    ulong s;
    public FXRandom(ulong seed = 7) { s = Math.Max(1, seed); }
    public double Next()
    {
        s = (s * 16807) % 2147483647;
        return s / 2147483647.0;
    }
    public FXRandom Clone() => new(1) { s = s };
}

/// <summary>Damped spring: x'' = k (target - x) - c x' + f. A class here (Swift: a struct inside the owner's state).</summary>
public sealed class Spring
{
    public double K, C, X, V;
    public Spring(double k, double c, double x = 0) { K = k; C = c; X = x; }
    public double Step(double dt, double target = 0, double force = 0)
    {
        double a = K * (target - X) - C * V + force;
        V += a * dt; X += V * dt;
        return X;
    }
    public Spring Clone() => new(K, C, X) { V = V };
}

/// <summary>RGB colour (0...1) with hex init and mixing, for shaded art (sRGB, straight alpha).</summary>
public readonly record struct FXColor(double R, double G, double B, double A = 1)
{
    public FXColor(uint hex, double a = 1) : this(((hex >> 16) & 255) / 255.0, ((hex >> 8) & 255) / 255.0, (hex & 255) / 255.0, a) { }

    public static readonly FXColor White = new(0xffffffu), Black = new(0x000000u);

    public FXColor Mixed(FXColor o, double k) => new(R + (o.R - R) * k, G + (o.G - G) * k, B + (o.B - B) * k, A + (o.A - A) * k);
    public FXColor Alpha(double x) => this with { A = x };
}
