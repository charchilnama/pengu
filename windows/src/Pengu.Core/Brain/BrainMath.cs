namespace Pengu.Core;

/// <summary>Port of Brain/BrainMath.swift: pure helpers for the penguin brain (no rendering, no OS APIs).</summary>
public static class BrainMath
{
    // Swift's min/max pick their result with a single comparison, which differs from Math.Min/Max for NaN
    // (Swift: max(x, y) = y >= x ? y : x; min(x, y) = y < x ? y : x). Kept so the port clamps NaN the same way.
    internal static double SwiftMax(double x, double y) => y >= x ? y : x;
    internal static double SwiftMin(double x, double y) => y < x ? y : x;

    public static double Clamp(double x, double lo, double hi) => SwiftMin(hi, SwiftMax(lo, x));
    public static double Lerp(double a, double b, double k) => a + (b - a) * k;
    public static double Smoothstep(double x) { var k = Clamp(x, 0, 1); return k * k * (3 - 2 * k); }

    /// <summary>Frame-rate independent exponential smoothing; <paramref name="rate"/> is 1/seconds.</summary>
    public static double Approach(double current, double target, double rate, double dt) =>
        current + (target - current) * (1 - Math.Exp(-SwiftMax(0, rate) * SwiftMax(0, dt)));

    /// <summary>Cursor offset (points, y up) to -1...1 per axis (tanh).</summary>
    public static (double X, double Y) Gaze(double dx, double dy, double reach = 250) =>
        (Math.Tanh(dx / reach), Math.Tanh(dy / reach));

    public static double Envelope(double t, double duration, double attack, double release)
    {
        if (t < 0 || t > duration) return 0;
        var up = attack > 0 ? Smoothstep(t / attack) : 1;
        var down = release > 0 ? Smoothstep((duration - t) / release) : 1;
        return SwiftMin(up, down);
    }

    static readonly (double X, double Y)[] HopKeys = [(0, -0.12), (0.12, 0.09), (0.5, 0.06), (0.82, 0.02), (0.94, -0.13), (1, -0.13)];
    static readonly (double X, double Y)[] AlertKeys = [(0, 0), (0.1, -0.10), (0.26, 0.10), (0.42, -0.03), (0.6, 0)];

    public static double HopSquash(double h)
    {
        var keys = HopKeys;
        var x = Clamp(h, 0, 1);
        for (int i = 1; i < keys.Length; i++)
        {
            if (x <= keys[i].X)
            {
                var (x0, y0) = keys[i - 1];
                var (x1, y1) = keys[i];
                return Lerp(y0, y1, Smoothstep((x - x0) / (x1 - x0)));
            }
        }
        return keys[^1].Y;
    }

    public static double Shake(double t, double duration, double cycles, double attack = 0.15, double release = 0.3) =>
        Envelope(t, duration, attack, release) * Math.Sin(2 * Math.PI * cycles * t / SwiftMax(duration, 1e-6));

    public static double AlertSquash(double t)
    {
        var keys = AlertKeys;
        if (t <= 0) return 0;
        for (int i = 1; i < keys.Length; i++)
        {
            if (t <= keys[i].X)
            {
                var (x0, y0) = keys[i - 1];
                var (x1, y1) = keys[i];
                return Lerp(y0, y1, Smoothstep((t - x0) / (x1 - x0)));
            }
        }
        return 0;
    }

    public static double LandingSquash(double amp, double t)
    {
        if (t < 0) return 0;
        return -amp * Math.Exp(-7 * t) * Math.Cos(11 * t) * Smoothstep(t / 0.04);
    }

    public static double LandingAmp(double speed) => Clamp(0.05 + speed / 1800, 0.05, 0.28);

    /// <summary>Port of makeBrainRNG(seed:): LCG s = (s * 1664525 + 1013904223) mod 2^32, value s / 2^32.</summary>
    public static Func<double> MakeBrainRng(uint seed = 7)
    {
        ulong s = seed;
        return () =>
        {
            s = unchecked(s * 1664525UL + 1013904223UL) % 4294967296UL;
            return s / 4294967296.0;
        };
    }
}

/// <summary>Blink timer: a blink every 2.5...6 s (~0.14 s long), 20 % of them as a double blink.</summary>
public sealed class BlinkScheduler
{
    public const double Duration = 0.14;
    readonly Func<double> random;
    double wait;
    double blinkT = -1;
    public int Count { get; private set; }

    public BlinkScheduler(Func<double> random)
    {
        this.random = random;
        wait = 2.5 + random() * 3.5;
    }

    /// <summary>Returns eye openness 1 -> 0 -> 1.</summary>
    public double Update(double dt)
    {
        if (blinkT < 0)
        {
            wait -= dt;
            if (wait <= 0)
            {
                blinkT = 0;
                Count++;
                wait = random() < 0.2 ? 0.12 : 2.5 + random() * 3.5;
            }
            return 1;
        }
        blinkT += dt / Duration;
        if (blinkT >= 1) { blinkT = -1; return 1; }
        return Math.Abs(1 - 2 * blinkT);
    }
}

/// <summary>Fires every random interval in [Lower, Upper] seconds; <see cref="Update"/> returns true on the frame it fires.</summary>
public sealed class IntervalTimer
{
    public double Lower { get; }
    public double Upper { get; }
    readonly Func<double> random;
    double wait;

    public IntervalTimer(double lower, double upper, Func<double> random)
    {
        Lower = lower; Upper = upper; this.random = random;
        wait = lower + random() * (upper - lower);
    }

    public bool Update(double dt)
    {
        wait -= dt;
        if (wait > 0) return false;
        wait = Lower + random() * (Upper - Lower);
        return true;
    }

    public void Reset() => wait = Lower + random() * (Upper - Lower);
}

/// <summary>Counts pokes in a sliding window; true when a poke makes <see cref="Threshold"/> within <see cref="Window"/> seconds (then resets).</summary>
public sealed class PokeCounter
{
    public double Window { get; set; } = 2.0;
    public int Threshold { get; set; } = 3;
    readonly List<double> times = [];

    public bool Poke(double time)
    {
        times.RemoveAll(x => time - x > Window);
        times.Add(time);
        if (times.Count >= Threshold) { times.Clear(); return true; }
        return false;
    }

    public void Reset() => times.Clear();
}
