using Pengu.Core.Music;

namespace Pengu.Core;

// Port of Sources/Pengu/Brain/Reactions/BeatDanceGroove.swift: the groove layer, a small ADDITIVE beat pose on top of the
// calm base pose (walking, standing between dances, sitting) while music plays. Pure (no clocks).
//  * GrooveGate   when the layer may run at all.
//  * GrooveLayer  own beat clock (steered to the analyzer when the beat is locked, a slow tempo-free sway otherwise),
//                 per-state weights that cross-fade, a master weight (0.8 s in, 0.25 s out) and damped springs.
//  * WalkCadence  nudges the walk-cycle rate toward the beat (step on the beat) within hard limits.
//  * GrooveRoam   the "a bit more eager to walk while music plays" factor used by the roaming loop.

public enum GrooveMode { Walking, Standing, Sitting }

/// <summary>Everything the gate needs to know; the brain fills it from its own state each frame.</summary>
public readonly record struct GrooveContext
{
    public bool PrefOn { get; init; } = true;
    public bool MusicPlaying { get; init; }
    public bool Sleeping { get; init; }
    public bool Carried { get; init; }
    public bool Hopping { get; init; }
    public bool SceneOn { get; init; }
    public bool Reacting { get; init; }
    public bool Yawning { get; init; }
    public bool AgentAttention { get; init; }
    public bool CardOpen { get; init; }
    public bool OtherClip { get; init; }
    public GrooveContext() { }
}

public static class GrooveGate
{
    /// <summary>True when the layer may be on right now.</summary>
    public static bool Allows(GrooveContext c) =>
        c.PrefOn && c.MusicPlaying && !c.Sleeping && !c.Carried && !c.Hopping && !c.SceneOn && !c.Reacting
        && !c.Yawning && !c.AgentAttention && !c.CardOpen && !c.OtherClip;
}

public static class GrooveLogic
{
    /// <summary>Intensity from the activity pref (Calm / Normal / Lively) as an index 0/1/2.</summary>
    public static double Intensity(int activityIndex) => new[] { 0.75, 1.0, 1.2 }[Math.Min(Math.Max(activityIndex, 0), 2)];
    /// <summary>Reduce motion: much smaller (not zero) and no cadence nudge.</summary>
    public const double ReduceMotionScale = 0.2;
}

/// <summary>A factor on the pause between roaming activities while music plays (0.8 = 20 % shorter pauses).</summary>
public static class GrooveRoam
{
    public static double PauseFactor(bool grooving, bool reduceMotion) => grooving && !reduceMotion ? 0.8 : 1;
}

/// <summary>Port of Swift GrooveLayer.</summary>
public sealed class GrooveLayer
{
    public sealed record Config
    {
        public double Lead { get; init; } = 0.05;
        public double LockOn { get; init; } = 0.5;
        public double LockOff { get; init; } = 0.3;
        public double OnDelay { get; init; } = 0.5;
        public double OffDelay { get; init; } = 1.0;
        public double FadeIn { get; init; } = 0.8;
        public double FadeOut { get; init; } = 0.25;
        public double ModeRamp { get; init; } = 0.5;
        public double Omega { get; init; } = 16.0;
        public double FreeBpm { get; init; } = 88.0;
    }

    public struct Input
    {
        public double Dt;
        /// <summary>Analyzer clock.</summary>
        public double Now;
        public BeatState Beat;
        /// <summary>GrooveGate.Allows.</summary>
        public bool Active;
        public GrooveMode Mode;
        public double Intensity;
        public bool ReduceMotion;
        /// <summary>0...1 how much the standing pose may be groove (0 while the beat dance / the dance clip owns it).</summary>
        public double StandYield;

        public Input(double dt, double now, BeatState beat, bool active, GrooveMode mode)
        {
            Dt = dt; Now = now; Beat = beat; Active = active; Mode = mode; Intensity = 1.0; ReduceMotion = false; StandYield = 1.0;
        }
    }

    public readonly record struct Output(ReactionPose Pose, double Weight, bool BeatLocked, double Bpm, double BeatPos);

    enum Ch { RootX, RootY, RootRoll, Squash, Lean, HeadPitch, HeadRoll, HeadYaw, Raise, RaiseAlt, Swing, Happy, Count }

    public Config Cfg { get; }
    public double Weight { get; private set; }
    public bool Locked { get; private set; }
    public double LockW { get; private set; }
    readonly double[] modeW = new double[3];
    double yieldS = 1.0, timer, beatPos, bpm;
    bool inited;
    double amp = 0.4, ampV;
    readonly double[] x = new double[(int)Ch.Count], v = new double[(int)Ch.Count];

    public GrooveLayer(Config? config = null) { Cfg = config ?? new Config(); bpm = Cfg.FreeBpm; }

    static double Slew(double v, double t, double rate) => t > v ? Math.Min(t, v + rate) : Math.Max(t, v - rate);
    static double Finite(double x, double lo, double hi, double d = 0) => double.IsFinite(x) ? Math.Min(Math.Max(x, lo), hi) : d;

    /// <summary>Forget all motion state (the layer restarts from rest next frame).</summary>
    public void Reset()
    {
        Weight = 0; Locked = false; LockW = 0; Array.Clear(modeW); yieldS = 1; timer = 0; beatPos = 0; bpm = Cfg.FreeBpm;
        inited = false; amp = 0.4; ampV = 0; Array.Clear(x); Array.Clear(v);
    }

    public Output Update(Input i)
    {
        double dt = Finite(i.Dt, 0, 0.1);
        double bpmIn = Finite(i.Beat.Bpm, 0, 400);
        double conf = Finite(i.Beat.Confidence, 0, 1);

        // lock hysteresis (the same shape as BeatDancer)
        bool good = i.Active && bpmIn > 0 && conf >= (Locked ? Cfg.LockOff : Cfg.LockOn);
        if (Locked)
        {
            if (!i.Active) { Locked = false; timer = 0; }
            else if (good) timer = 0;
            else { timer += dt; if (timer >= Cfg.OffDelay) { Locked = false; timer = 0; } }
        }
        else
        {
            if (good) { timer += dt; if (timer >= Cfg.OnDelay) { Locked = true; timer = 0; inited = false; } }
            else timer = 0;
        }
        LockW = Slew(LockW, Locked ? 1 : 0, dt / Cfg.FadeIn);

        // master + per-state weights
        if (Weight <= 0) yieldS = Finite(i.StandYield, 0, 1, 1);   // starting up: no blip when something else owns the stand
        Weight = Slew(Weight, i.Active ? 1 : 0, dt / (i.Active ? Cfg.FadeIn : Cfg.FadeOut));
        for (int m = 0; m < 3; m++) modeW[m] = Slew(modeW[m], m == (int)i.Mode ? 1 : 0, dt / Cfg.ModeRamp);
        yieldS = Slew(yieldS, Finite(i.StandYield, 0, 1, 1), dt / 0.4);

        // own beat clock
        if (Locked)
        {
            double nowL = i.Now + Cfg.Lead;
            if (!inited)
            {
                beatPos = Math.Floor(i.Beat.BeatsSince(nowL)) + i.Beat.Phase(nowL);
                inited = true;
            }
            else
            {
                double err = i.Beat.Phase(nowL) - (beatPos - Math.Floor(beatPos));
                err -= Math.Round(err, MidpointRounding.AwayFromZero);
                beatPos += err * Math.Min(1, dt * 2.0);
            }
        }
        double target = Locked ? bpmIn : Cfg.FreeBpm;
        bpm += (target - bpm) * Math.Min(1, dt / (Locked ? 0.5 : 2.5));
        bpm = Finite(bpm, 40, 220, Cfg.FreeBpm);
        if (Weight > 0 || Locked) beatPos += dt * bpm / 60;
        if (!double.IsFinite(beatPos)) beatPos = 0;
        if (beatPos > 1e6) beatPos -= Math.Floor(1e6);

        // amplitude
        double level = Finite(0.6 * i.Beat.Energy + 0.4 * i.Beat.Bass, 0, 1);
        double speed = Math.Min(1, Math.Max(0.65, 130 / Math.Max(bpm, 60)));
        double beatAmp = (0.45 + 0.55 * level) * speed;
        double ampT = 0.4 + (beatAmp - 0.4) * LockW;
        BeatDancer.Spring(ref amp, ref ampV, ampT, 4, dt);
        double scale = Finite(i.Intensity, 0, 2, 1) * (i.ReduceMotion ? GrooveLogic.ReduceMotionScale : 1);
        double a = amp * scale;

        double bp = beatPos + bpm / 60 * 2 / Cfg.Omega;
        double p = bp - Math.Floor(bp);
        double c = Math.Cos(2 * Math.PI * p);
        double sway = Math.Sin(Math.PI * bp / 2);
        double alt = Math.Sin(Math.PI * bp);
        double yw = Math.Cos(Math.PI * bp / 2);
        var tg = new double[(int)Ch.Count];
        void Add(double w, Ch ch, double val) => tg[(int)ch] += w * val;

        double wk = modeW[(int)GrooveMode.Walking];
        if (wk > 0)
        {
            Add(wk, Ch.RootY, 0.016 * a * (0.5 - 0.5 * c)); Add(wk, Ch.Squash, -0.04 * a * c); Add(wk, Ch.Lean, 0.02 * a * c);
            Add(wk, Ch.HeadPitch, 0.07 * a * c); Add(wk, Ch.HeadRoll, 0.03 * a * sway);
            Add(wk, Ch.Raise, 0.10 * a * (0.5 + 0.5 * c)); Add(wk, Ch.Swing, 0.08 * a * alt);
        }
        double st = modeW[(int)GrooveMode.Standing] * yieldS;
        if (st > 0)
        {
            Add(st, Ch.RootX, 0.022 * a * sway); Add(st, Ch.RootY, 0.02 * a * (0.5 - 0.5 * c)); Add(st, Ch.RootRoll, 0.07 * a * sway);
            Add(st, Ch.Squash, -0.06 * a * c); Add(st, Ch.Lean, 0.03 * a * c);
            Add(st, Ch.HeadPitch, 0.08 * a * c); Add(st, Ch.HeadRoll, -0.10 * a * sway); Add(st, Ch.HeadYaw, 0.06 * a * yw);
            Add(st, Ch.Raise, 0.12 * a * (0.5 + 0.5 * c)); Add(st, Ch.RaiseAlt, 0.10 * a * alt); Add(st, Ch.Swing, 0.10 * a * Math.Cos(Math.PI * bp));
            Add(st, Ch.Happy, 0.5);
        }
        double sit = modeW[(int)GrooveMode.Sitting];
        if (sit > 0)
        {
            Add(sit, Ch.RootX, 0.012 * a * sway); Add(sit, Ch.RootRoll, 0.05 * a * sway); Add(sit, Ch.Squash, -0.025 * a * c);
            Add(sit, Ch.HeadPitch, 0.07 * a * c); Add(sit, Ch.HeadRoll, -0.09 * a * sway); Add(sit, Ch.HeadYaw, 0.05 * a * yw);
            Add(sit, Ch.Raise, 0.05 * a * (0.5 + 0.5 * c)); Add(sit, Ch.Happy, 0.45);
        }
        if (Weight <= 0 && !i.Active)
        {
            Array.Clear(x); Array.Clear(v); Array.Clear(tg);
        }
        for (int k = 0; k < x.Length; k++) BeatDancer.Spring(ref x[k], ref v[k], tg[k], Cfg.Omega, dt);

        double w = Weight;
        var pose = new ReactionPose
        {
            RootX = w * x[(int)Ch.RootX], RootY = w * x[(int)Ch.RootY],
            RootRoll = w * x[(int)Ch.RootRoll], Squash = w * x[(int)Ch.Squash],
            BodyLean = w * x[(int)Ch.Lean],
            HeadPitch = w * x[(int)Ch.HeadPitch], HeadRoll = w * x[(int)Ch.HeadRoll],
            HeadYaw = w * x[(int)Ch.HeadYaw],
            FlipperRaiseL = w * (x[(int)Ch.Raise] + x[(int)Ch.RaiseAlt]),
            FlipperRaiseR = w * (x[(int)Ch.Raise] - x[(int)Ch.RaiseAlt]),
            FlipperSwingL = w * x[(int)Ch.Swing], FlipperSwingR = -w * x[(int)Ch.Swing],
            HappyEyes = w * x[(int)Ch.Happy],
        };
        return new Output(pose, Weight, Locked, bpm, beatPos);
    }
}

/// <summary>Port of Swift WalkCadence: nudges the walk-cycle rate toward the beat within hard limits, smoothed.</summary>
public sealed class WalkCadence
{
    public sealed record Config
    {
        public double StepsPerSecond { get; init; } = 3.2;
        public double MinMul { get; init; } = 0.82;
        public double MaxMul { get; init; } = 1.22;
        public double PhaseGain { get; init; } = 0.35;
        public double PhaseLimit { get; init; } = 0.08;
        public double Tau { get; init; } = 0.6;
        public double MaxSlew { get; init; } = 0.5;
    }

    public Config Cfg { get; }
    public double Multiplier { get; private set; } = 1.0;

    public WalkCadence(Config? config = null) { Cfg = config ?? new Config(); }

    /// <summary>Best step-per-beat ratio and the (unclamped) rate multiplier it would need.</summary>
    public static (double K, double Raw) Plan(double bpm, double baseRate, double stepsPerSecond = 3.2)
    {
        double b = Math.Max(stepsPerSecond * Math.Max(baseRate, 0.1), 0.1);
        var best = (K: 1.0, Raw: bpm / 60 / b);
        foreach (double k in new[] { 0.5, 1.0, 2.0 })
        {
            double m = bpm * k / 60 / b;
            if (Math.Abs(Math.Log(Math.Max(m, 1e-6))) < Math.Abs(Math.Log(Math.Max(best.Raw, 1e-6)))) best = (k, m);
        }
        return best;
    }

    public double Update(double rawDt, bool enabled, double bpm, double beatPos, double stepPhase, double baseRate)
    {
        double dt = Math.Min(Math.Max(double.IsFinite(rawDt) ? rawDt : 0, 0), 0.1);
        double target = 1.0;
        if (enabled && double.IsFinite(bpm) && bpm >= 40 && bpm <= 220 && double.IsFinite(beatPos) && double.IsFinite(stepPhase))
        {
            var (k, raw) = Plan(bpm, baseRate, Cfg.StepsPerSecond);
            double m = Math.Min(Math.Max(raw, Cfg.MinMul), Cfg.MaxMul);
            target = m;
            if (Math.Abs(raw - m) < 0.03)
            {
                double err = stepPhase - k * beatPos;
                err -= Math.Round(err, MidpointRounding.AwayFromZero);
                target = m * (1 + Math.Min(Math.Max(-err * Cfg.PhaseGain, -Cfg.PhaseLimit), Cfg.PhaseLimit));
            }
            target = Math.Min(Math.Max(target, Cfg.MinMul * 0.92), Cfg.MaxMul * 1.08);
        }
        double step = (target - Multiplier) * Math.Min(1, dt / Cfg.Tau);
        double lim = Cfg.MaxSlew * dt;
        Multiplier += Math.Min(Math.Max(step, -lim), lim);
        if (!double.IsFinite(Multiplier)) Multiplier = 1;
        return Multiplier;
    }

    /// <summary>Bounds the multiplier can ever take.</summary>
    public (double Lo, double Hi) Bounds => (Cfg.MinMul * 0.92, Cfg.MaxMul * 1.08);
}
