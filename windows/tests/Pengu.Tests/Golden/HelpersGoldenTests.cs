using System.Globalization;
using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>Replays windows/spec/golden/helpers.json (Hash, Ease, BrainMath, seeded LCGs, BlinkScheduler).</summary>
public class HelpersGoldenTests
{
    const double Abs = 1e-8;
    static JsonElement G => Spec.Golden("helpers.json");
    static double D(JsonElement e, string name) => e.GetProperty(name).GetDouble();
    static double[] Args(string key, string prefix) =>
        key[(prefix.Length + 1)..].Split('_').Select(s => double.Parse(s, CultureInfo.InvariantCulture)).ToArray();

    [Fact]
    public void Hash_Unit_And_Signed()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("hash").EnumerateArray())
        {
            long seed = c.GetProperty("seed").GetInt64();
            m.Near(Hash.Unit(seed), D(c, "unit"), 1e-9, 0, $"Hash.Unit({seed})");
            m.Near(Hash.Signed(seed), D(c, "signed"), 2e-9, 0, $"Hash.Signed({seed})");
        }
        m.AssertNone("hash");
    }

    [Fact]
    public void Hash_Mantissa53_IsExact()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("hashMantissa53").EnumerateArray())
        {
            long seed = c.GetProperty("seed").GetInt64();
            m.Equal(Hash.Mantissa53(seed), c.GetProperty("mantissa53").GetUInt64(), $"Mantissa53({seed})");
        }
        Assert.True(m.Checked > 0);
        m.AssertNone("hashMantissa53");
    }

    [Fact]
    public void Ease_Functions()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("ease").EnumerateArray())
        {
            double x = D(c, "x");
            foreach (var p in c.EnumerateObject())
            {
                if (p.Name == "x") continue;
                double exp = p.Value.GetDouble(), act;
                if (p.Name == "clamp01") act = Ease.Clamp01(x);
                else if (p.Name.StartsWith("smooth_")) { var a = Args(p.Name, "smooth"); act = Ease.Smooth(x, a[0], a[1]); }
                else if (p.Name.StartsWith("bump_")) { var a = Args(p.Name, "bump"); act = Ease.Bump(x, a[0], a[1], a[2], a[3]); }
                else { m.Equal(p.Name, "<known ease function>", "unknown key"); continue; }
                m.Near(act, exp, Abs, 0, $"Ease.{p.Name}({x})");
            }
        }
        foreach (var c in G.GetProperty("easeWave").EnumerateArray())
            m.Near(Ease.Wave(D(c, "t"), D(c, "hz"), D(c, "phase")), D(c, "value"), Abs, 0,
                $"Ease.Wave(t={D(c, "t")}, hz={D(c, "hz")}, phase={D(c, "phase")})");
        Assert.True(m.Checked > 100);
        m.AssertNone("ease");
    }

    [Fact]
    public void BrainMath_Functions()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("brainMath").EnumerateArray())
        {
            double x = D(c, "x");
            foreach (var p in c.EnumerateObject())
            {
                if (p.Name == "x") continue;
                double exp = p.Value.GetDouble(), act;
                if (p.Name == "smoothstep") act = BrainMath.Smoothstep(x);
                else if (p.Name == "hopSquash") act = BrainMath.HopSquash(x);
                else if (p.Name == "alertSquash") act = BrainMath.AlertSquash(x);
                else if (p.Name.StartsWith("envelope_")) { var a = Args(p.Name, "envelope"); act = BrainMath.Envelope(x, a[0], a[1], a[2]); }
                else if (p.Name.StartsWith("shake_")) { var a = Args(p.Name, "shake"); act = BrainMath.Shake(x, a[0], a[1]); }
                else if (p.Name.StartsWith("landingSquash_")) { var a = Args(p.Name, "landingSquash"); act = BrainMath.LandingSquash(a[0], x); }
                else { m.Equal(p.Name, "<known brainMath function>", "unknown key"); continue; }
                m.Near(act, exp, Abs, 0, $"BrainMath.{p.Name}({x})");
            }
        }
        foreach (var c in G.GetProperty("brainMathLandingAmp").EnumerateArray())
            m.Near(BrainMath.LandingAmp(D(c, "speed")), D(c, "landingAmp"), Abs, 0, $"LandingAmp({D(c, "speed")})");
        foreach (var c in G.GetProperty("brainMathApproach").EnumerateArray())
            m.Near(BrainMath.Approach(D(c, "current"), D(c, "target"), D(c, "rate"), D(c, "dt")), D(c, "value"), Abs, 0,
                $"Approach({D(c, "current")}, {D(c, "target")}, {D(c, "rate")}, {D(c, "dt")})");
        foreach (var c in G.GetProperty("brainMathGaze").EnumerateArray())
        {
            var (gx, gy) = BrainMath.Gaze(D(c, "dx"), D(c, "dy"));
            m.Near(gx, D(c, "x"), Abs, 0, $"Gaze.x({D(c, "dx")},{D(c, "dy")})");
            m.Near(gy, D(c, "y"), Abs, 0, $"Gaze.y({D(c, "dx")},{D(c, "dy")})");
        }
        foreach (var c in G.GetProperty("brainMathLerp").EnumerateArray())
            m.Near(BrainMath.Lerp(D(c, "a"), D(c, "b"), D(c, "k")), D(c, "value"), Abs, 0, $"Lerp({D(c, "a")},{D(c, "b")},{D(c, "k")})");
        Assert.True(m.Checked > 100);
        m.AssertNone("brainMath");
    }

    // The golden RNG values are printed with 9 significant digits (%.9g), so the README's 1e-15 cannot hold for
    // them. The exact check: formatting our double with 9 significant digits must give the stored number. That is
    // tighter than any 1e-9 tolerance and still bit-exact in the integer state.
    static void CheckRng(string key, Func<double> rng, Mismatches m)
    {
        int i = 0;
        foreach (var e in G.GetProperty(key).EnumerateArray())
        {
            double v = rng();
            double rounded = double.Parse(v.ToString("G9", CultureInfo.InvariantCulture), CultureInfo.InvariantCulture);
            m.Equal(rounded, e.GetDouble(), $"{key}[{i}] (raw {v:R})");
            m.Near(v, e.GetDouble(), 1e-9, 0, $"{key}[{i}] abs 1e-9");
            i++;
        }
        m.Equal(i, 100, $"{key} count");
    }

    [Fact]
    public void BrainRng_Seed7_First100()
    {
        var m = new Mismatches();
        CheckRng("makeBrainRNG_seed7_first100", BrainMath.MakeBrainRng(7), m);
        m.AssertNone("makeBrainRNG(seed: 7)");
    }

    [Fact]
    public void PenguinSeededRng_Default_First100()
    {
        var m = new Mismatches();
        CheckRng("makePenguinSeededRNG_default_first100", PenguinRandom.Seeded(), m);
        m.AssertNone("PenguinRandom.Seeded()");
    }

    [Fact]
    public void BlinkScheduler_EyeOpen_60Hz_20s()
    {
        var eye = G.GetProperty("blinkScheduler").GetProperty("eyeOpen");
        var blink = new BlinkScheduler(BrainMath.MakeBrainRng(7));
        var m = new Mismatches();
        int i = 0;
        foreach (var e in eye.EnumerateArray())
        {
            m.Near(blink.Update(1.0 / 60.0), e.GetDouble(), Abs, 0, $"eyeOpen[{i}]");
            i++;
        }
        m.Equal(i, 1200, "frame count");
        Assert.True(blink.Count > 0);
        m.AssertNone("blinkScheduler");
    }

    [Fact]
    public void PokeCounter_And_IntervalTimer_Behave()
    {
        var p = new PokeCounter();
        Assert.False(p.Poke(0)); Assert.False(p.Poke(0.5)); Assert.True(p.Poke(1.0));
        Assert.False(p.Poke(1.1));
        Assert.False(p.Poke(5.0)); // earlier pokes expired
        var t = new IntervalTimer(1, 2, BrainMath.MakeBrainRng(7));
        int fired = 0;
        for (int i = 0; i < 600; i++) if (t.Update(1.0 / 60)) fired++;
        Assert.InRange(fired, 5, 10);
    }
}
