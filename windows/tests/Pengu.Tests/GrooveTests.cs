using Pengu.Core;
using Pengu.Core.Music;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/GrooveTests.swift (gate, groove layer, walk cadence, roaming factor, ReactionPose add).</summary>
public class GrooveTests
{
    const double Dt = 1.0 / 30;

    static double[] Chans(ReactionPose p) =>
    [
        p.RootX, p.RootY, p.RootRoll, p.Squash, p.BodyLean, p.HeadPitch, p.HeadRoll, p.HeadYaw,
        p.FlipperRaiseL, p.FlipperRaiseR, p.FlipperSwingL, p.FlipperSwingR, p.HappyEyes,
    ];
    static bool Finite(ReactionPose p) => Chans(p).All(double.IsFinite);

    static BeatState Beat(double bpm, double now, double conf = 0.9, double energy = 0.7) => new()
    {
        Bpm = bpm, Confidence = conf, Energy = energy, Bass = energy, LastBeatTime = now - (now % (60 / bpm)), Stamp = now,
    };

    static GrooveContext Ctx() => new() { MusicPlaying = true };

    sealed class Run
    {
        public GrooveLayer Layer = new();
        public double Now = 1000;
        ReactionPose last = new();
        public double[] MaxStep = new double[13], MaxAbs = new double[13];
        public bool Bad;
        public GrooveLayer.Output Out;

        public void Step(double bpm = 120, double conf = 0.9, bool active = true, GrooveMode mode = GrooveMode.Walking,
                         double intensity = 1, bool reduce = false, double yield = 1, double energy = 0.7)
        {
            Now += Dt;
            var i = new GrooveLayer.Input(Dt, Now, Beat(bpm, Now, conf, energy), active, mode) { Intensity = intensity, ReduceMotion = reduce, StandYield = yield };
            Out = Layer.Update(i);
            var c = Chans(Out.Pose); var l = Chans(last);
            for (int k = 0; k < c.Length; k++) { MaxStep[k] = Math.Max(MaxStep[k], Math.Abs(c[k] - l[k])); MaxAbs[k] = Math.Max(MaxAbs[k], Math.Abs(c[k])); }
            if (!Finite(Out.Pose)) Bad = true;
            last = Out.Pose;
        }
        public void ResetStats() { MaxStep = new double[13]; MaxAbs = new double[13]; }
        public double Peak => MaxAbs.Take(12).Max();
        public double PeakStep => MaxStep.Max();
        public void Times(int n, Action<Run> f) { for (int k = 0; k < n; k++) f(this); }
    }

    [Fact]
    public void Gate()
    {
        Assert.True(GrooveGate.Allows(Ctx()));
        Assert.False(GrooveGate.Allows(new GrooveContext()));
        Assert.False(GrooveGate.Allows(Ctx() with { PrefOn = false }));
        foreach (var c in new[] { Ctx() with { Sleeping = true }, Ctx() with { Carried = true }, Ctx() with { Hopping = true },
                                   Ctx() with { SceneOn = true }, Ctx() with { Reacting = true }, Ctx() with { Yawning = true },
                                   Ctx() with { AgentAttention = true }, Ctx() with { CardOpen = true }, Ctx() with { OtherClip = true } })
            Assert.False(GrooveGate.Allows(c));
    }

    [Fact]
    public void AmplitudeAndStates()
    {
        foreach (var m in new[] { GrooveMode.Walking, GrooveMode.Standing, GrooveMode.Sitting })
        {
            var r = new Run();
            r.Times(150, x => x.Step(mode: m)); r.ResetStats(); r.Times(150, x => x.Step(mode: m));
            Assert.True(!r.Bad && r.Peak > 0.01 && r.Peak < 0.5, $"{m}: peak {r.Peak:F3}");
            Assert.True(r.Out.Weight > 0.99 && r.Out.BeatLocked, $"{m}: weight 1, locked");
        }
        var sit = new Run();
        sit.Times(300, x => x.Step(mode: GrooveMode.Sitting)); sit.ResetStats(); sit.Times(120, x => x.Step(mode: GrooveMode.Sitting));
        Assert.True(sit.MaxAbs[10] == 0 && sit.MaxAbs[11] == 0 && sit.MaxAbs[1] == 0, "sitting: no flipper swing, no root lift");
        Assert.True(sit.MaxAbs[5] > 0.02, "sitting: head bob present");
        var off = new Run(); off.Times(90, x => x.Step(active: false));
        Assert.Equal(0, off.Peak);
        var y0 = new Run(); y0.Times(200, x => x.Step(mode: GrooveMode.Standing, yield: 0));
        Assert.Equal(0, y0.Peak);
        double Pk(double inten, bool reduce = false)
        {
            var r = new Run(); r.Times(200, x => x.Step(mode: GrooveMode.Standing, intensity: inten, reduce: reduce));
            r.ResetStats(); r.Times(120, x => x.Step(mode: GrooveMode.Standing, intensity: inten, reduce: reduce)); return r.Peak;
        }
        Assert.True(Pk(0.75) < Pk(1.0) && Pk(1.0) < Pk(1.2));
        Assert.True(Pk(1.0, true) < 0.3 * Pk(1.0));
        double Pe(double e)
        {
            var r = new Run(); r.Times(250, x => x.Step(mode: GrooveMode.Standing, energy: e));
            r.ResetStats(); r.Times(120, x => x.Step(mode: GrooveMode.Standing, energy: e)); return r.Peak;
        }
        Assert.True(Pe(0.1) < Pe(0.95));
    }

    [Fact]
    public void FreeSway()
    {
        var r = new Run();
        r.Times(200, x => x.Step(conf: 0, mode: GrooveMode.Standing)); r.ResetStats(); r.Times(150, x => x.Step(conf: 0, mode: GrooveMode.Standing));
        Assert.True(!r.Out.BeatLocked && r.Out.Weight > 0.99);
        Assert.True(r.Peak > 0.01 && r.Peak < 0.25 && !r.Bad);
        Assert.True(Math.Abs(r.Out.Bpm - 88) < 1);
    }

    [Fact]
    public void CrossfadeContinuity()
    {
        double steady = 0;
        foreach (var m in new[] { GrooveMode.Walking, GrooveMode.Standing, GrooveMode.Sitting })
        {
            var rf = new Run(); rf.Times(300, x => x.Step(mode: m)); rf.ResetStats(); rf.Times(120, x => x.Step(mode: m));
            steady = Math.Max(steady, rf.PeakStep);
        }
        var r = new Run();
        r.Times(150, x => x.Step(mode: GrooveMode.Walking));
        r.Times(150, x => x.Step(mode: GrooveMode.Standing));
        r.Times(150, x => x.Step(mode: GrooveMode.Sitting));
        r.Times(100, x => x.Step(mode: GrooveMode.Walking));
        r.Times(5, x => x.Step(active: false));
        r.Times(60, x => x.Step(active: false));
        r.Times(100, x => x.Step(mode: GrooveMode.Standing, yield: 0));
        r.Times(60, x => x.Step(mode: GrooveMode.Standing, yield: 1));
        r.Times(90, x => x.Step(conf: 0, mode: GrooveMode.Standing));
        r.Times(90, x => x.Step(conf: 0.9, mode: GrooveMode.Standing));
        r.Times(60, x => x.Step(conf: 0.9, reduce: true));
        r.Times(60, x => x.Step(conf: 0.9, reduce: false));
        Assert.False(r.Bad);
        Assert.True(r.PeakStep < 0.045, $"max per-frame step {r.PeakStep:F4}");
        Assert.True(r.PeakStep < 2.2 * steady + 0.005);
        var f = new Run(); f.Step(mode: GrooveMode.Standing);
        Assert.True(f.Peak < 0.002);
        var g = new Run(); g.Times(150, x => x.Step()); g.Times(12, x => x.Step(active: false));
        Assert.True(g.Peak > 0 && g.Out.Weight == 0 && Chans(g.Out.Pose).All(v => v == 0));
        var h = new Run(); h.Times(150, x => x.Step()); h.Times(5, x => x.Step(active: false));
        Assert.True(h.Out.Weight < 0.5 && h.Out.Weight > 0);
        var a = new Run(); int n = 0;
        while (a.Out.Weight < 0.999 && n < 300) { a.Step(); n++; }
        Assert.True(n * Dt > 0.7 && n * Dt < 0.95, $"fade-in {n * Dt}");
        var b2 = new Run(); b2.Times(200, x => x.Step());
        n = 0; while (b2.Out.Weight > 0 && n < 300) { b2.Step(active: false); n++; }
        Assert.True(n * Dt > 0.2 && n * Dt < 0.4, $"fade-out {n * Dt}");
    }

    [Fact]
    public void HostileInputs()
    {
        var rnd = new Random(7);
        var r = new Run();
        var nasty = new (double, double, double)[] { (double.NaN, 0.9, 0.5), (120, double.NaN, 0.5), (double.PositiveInfinity, 0.9, 0.5), (120, 0.9, double.NaN),
                                                     (-50, 0.9, 5), (1e9, 2, -3), (0, 0, 0), (120, 0.9, 1) };
        var modes = new[] { GrooveMode.Walking, GrooveMode.Standing, GrooveMode.Sitting };
        var intens = new[] { -1, 0, 1, 7, double.NaN };
        for (int k = 0; k < 40; k++)
            foreach (var (bpm, conf, en) in nasty)
            {
                r.Now += Dt;
                var b = Beat(120, r.Now) with { Bpm = bpm, Confidence = conf, Energy = en, Bass = en };
                var o = r.Layer.Update(new GrooveLayer.Input(Dt, r.Now, b, true, modes[rnd.Next(3)]) { Intensity = intens[rnd.Next(5)] });
                if (!Finite(o.Pose) || Chans(o.Pose).Any(v => Math.Abs(v) > 1.0)) r.Bad = true;
            }
        Assert.False(r.Bad);
        var d = new GrooveLayer();
        var i = new GrooveLayer.Input(5, 0, Beat(120, 0), true, GrooveMode.Standing);
        d.Update(i); i.Dt = -3; d.Update(i); i.Dt = double.NaN;
        Assert.True(Finite(d.Update(i).Pose));
        var lr = new Run(); lr.Times(30 * 3600, x => x.Step(mode: GrooveMode.Standing));
        Assert.True(!lr.Bad && double.IsFinite(lr.Out.BeatPos) && lr.Out.BeatPos < 1e7);
    }

    [Fact]
    public void LockHysteresisAndTempo()
    {
        var r = new Run();
        r.Times(5, x => x.Step()); Assert.False(r.Out.BeatLocked);
        r.Times(30, x => x.Step()); Assert.True(r.Out.BeatLocked);
        r.Times(15, x => x.Step(conf: 0.1)); Assert.True(r.Out.BeatLocked);
        r.Times(30, x => x.Step(conf: 0.1)); Assert.False(r.Out.BeatLocked);
        var s = new Run(); s.Times(60, x => x.Step()); s.Step(active: false); Assert.False(s.Out.BeatLocked);
        var t = new Run(); t.Times(120, x => x.Step(bpm: 100));
        double maxJump = 0, prev = t.Out.Bpm;
        for (int k = 0; k < 90; k++) { t.Step(bpm: 150); maxJump = Math.Max(maxJump, Math.Abs(t.Out.Bpm - prev)); prev = t.Out.Bpm; }
        Assert.True(Math.Abs(t.Out.Bpm - 150) < 3 && maxJump < 4);
    }

    [Fact]
    public void WalkCadenceRules()
    {
        var (lo, hi) = new WalkCadence().Bounds;
        bool allIn = true;
        for (double bpm = 60; bpm <= 180; bpm += 5)
            foreach (double b in new[] { 0.75, 1.0, 1.35 })
            {
                var cc = new WalkCadence(); double sp = 0, bp = 0, mul = 1, minM = 10, maxM = 0;
                for (int k = 0; k < 30 * 20; k++)
                {
                    mul = cc.Update(Dt, true, bpm, bp, sp, b);
                    sp += Dt * 3.2 * b * mul; bp += Dt * bpm / 60;
                    minM = Math.Min(minM, mul); maxM = Math.Max(maxM, mul);
                }
                if (minM < lo - 1e-9 || maxM > hi + 1e-9 || !double.IsFinite(mul)) allIn = false;
            }
        Assert.True(allIn);
        foreach (double bpm in new[] { 96.0, 120, 150, 170 })
        {
            var cc = new WalkCadence(); double sp = 0.3, bp = 0, mul = 1;
            var (k, raw) = WalkCadence.Plan(bpm, 1);
            for (int f = 0; f < 30 * 40; f++) { mul = cc.Update(Dt, true, bpm, bp, sp, 1); sp += Dt * 3.2 * mul; bp += Dt * bpm / 60; }
            double err = sp - k * bp; err -= Math.Round(err, MidpointRounding.AwayFromZero);
            if (raw >= 0.85 && raw <= 1.2) Assert.True(Math.Abs(err) < 0.06, $"{bpm} BPM phase error {err:F3}");
            else Assert.True(mul <= hi && mul >= lo);
        }
        {
            var cc = new WalkCadence(); double sp = 0, bp = 0, prev = 1, maxD = 0;
            for (int f = 0; f < 30 * 40; f++)
            {
                double bpm = f < 600 ? 100 : f < 900 ? 160 : 75;
                double mul = cc.Update(Dt, true, bpm, bp, sp, 1);
                maxD = Math.Max(maxD, Math.Abs(mul - prev) / Dt); prev = mul;
                sp += Dt * 3.2 * mul; bp += Dt * bpm / 60;
            }
            Assert.True(maxD <= 0.5 + 1e-9);
        }
        var e = new WalkCadence(); double m = 1;
        for (int k = 0; k < 150; k++) m = e.Update(Dt, true, 140, 0.2, 0, 1);
        double held = m, maxStep2 = 0;
        for (int k = 0; k < 150; k++) { double n2 = e.Update(Dt, false, 140, 0.2, 0, 1); maxStep2 = Math.Max(maxStep2, Math.Abs(n2 - m)); m = n2; }
        Assert.True(held != 1 && Math.Abs(m - 1) < 0.01 && maxStep2 < 0.02);
        var z = new WalkCadence(); double zm = 1;
        foreach (double bpm in new[] { 0, double.NaN, double.PositiveInfinity, -5, 1e9, 20 })
            for (int k = 0; k < 60; k++) zm = z.Update(Dt, true, bpm, double.NaN, double.PositiveInfinity, 1);
        Assert.Equal(1, zm);
        double bm = new WalkCadence().Update(100, true, 140, 0, 0, 1);
        Assert.True(Math.Abs(bm - 1) <= 0.5 * 0.1 + 1e-9);
    }

    [Fact]
    public void RoamingAndAdd()
    {
        Assert.Equal(0.8, GrooveRoam.PauseFactor(true, false));
        Assert.Equal(1, GrooveRoam.PauseFactor(false, false));
        Assert.Equal(1, GrooveRoam.PauseFactor(true, true));
        Assert.True(GrooveLogic.Intensity(0) < GrooveLogic.Intensity(1) && GrooveLogic.Intensity(1) < GrooveLogic.Intensity(2));
        Assert.True(GrooveLogic.Intensity(99) == GrooveLogic.Intensity(2) && GrooveLogic.Intensity(-4) == GrooveLogic.Intensity(0));
        var b = new ReactionPose { HeadPitch = 0.1, HappyEyes = 0.2, Sprites = [new ReactionSprite(SpriteKind.Heart)] };
        var l = new ReactionPose { HeadPitch = 0.05, HappyEyes = 0.5, RootY = 0.01 };
        var s = ReactionPoseMix.Add(b, l);
        Assert.True(Math.Abs(s.HeadPitch - 0.15) < 1e-12 && s.HappyEyes == 0.5 && s.RootY == 0.01 && s.Sprites.Count == 1 && s.EyeOpen == 1);
    }
}
