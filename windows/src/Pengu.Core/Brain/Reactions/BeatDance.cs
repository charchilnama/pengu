using Pengu.Core.Music;

namespace Pengu.Core;

// Port of Sources/Pengu/Brain/Reactions/BeatDance.swift: the beat-driven dance pose (pure, no clocks). BeatDancer keeps its
// own beat clock (steered gently toward the analyzer's phase, so tempo drift and phase corrections never jump), turns the
// beat position into target channels (bob / squash down on the beat, sway every 2 beats, head nod, flipper swing,
// alternating feet, hops on strong bass hits) and runs every channel through a critically damped spring. Lock (0...1) is
// how much of the beat dance to use; the brain blends it with the fixed dance clip via ReactionPoseMix.Mixed.

/// <summary>ReactionPose.mixed (BeatDance.swift) and ReactionPose.add (BeatDanceGroove.swift).</summary>
public static class ReactionPoseMix
{
    /// <summary>Linear blend of two poses (w = 0 -> a, w = 1 -> b); sprites cross-fade by alpha.</summary>
    public static ReactionPose Mixed(ReactionPose a, ReactionPose b, double w)
    {
        w = Ease.Clamp01(w);
        if (w <= 0) return a;
        if (w >= 1) return b;
        double L(double x, double y) => x + (y - x) * w;
        var sprites = new List<ReactionSprite>(a.Sprites.Count + b.Sprites.Count);
        foreach (var s in a.Sprites) sprites.Add(s with { Alpha = s.Alpha * (1 - w) });
        foreach (var s in b.Sprites) sprites.Add(s with { Alpha = s.Alpha * w });
        return new ReactionPose
        {
            HeadYaw = L(a.HeadYaw, b.HeadYaw), HeadPitch = L(a.HeadPitch, b.HeadPitch), HeadRoll = L(a.HeadRoll, b.HeadRoll),
            GazeX = L(a.GazeX, b.GazeX), GazeY = L(a.GazeY, b.GazeY),
            EyeOpen = L(a.EyeOpen, b.EyeOpen), HappyEyes = L(a.HappyEyes, b.HappyEyes), BeakOpen = L(a.BeakOpen, b.BeakOpen),
            FlipperRaiseL = L(a.FlipperRaiseL, b.FlipperRaiseL), FlipperRaiseR = L(a.FlipperRaiseR, b.FlipperRaiseR),
            FlipperSwingL = L(a.FlipperSwingL, b.FlipperSwingL), FlipperSwingR = L(a.FlipperSwingR, b.FlipperSwingR),
            Squash = L(a.Squash, b.Squash), BodyLean = L(a.BodyLean, b.BodyLean),
            RootX = L(a.RootX, b.RootX), RootY = L(a.RootY, b.RootY),
            RootRoll = L(a.RootRoll, b.RootRoll), RootYaw = L(a.RootYaw, b.RootYaw),
            RootScale = L(a.RootScale, b.RootScale), RootWidth = L(a.RootWidth, b.RootWidth),
            FeetRotL = L(a.FeetRotL, b.FeetRotL), FeetRotR = L(a.FeetRotR, b.FeetRotR),
            FeetLiftL = L(a.FeetLiftL, b.FeetLiftL), FeetLiftR = L(a.FeetLiftR, b.FeetLiftR),
            Sprites = sprites,
        };
    }

    /// <summary><paramref name="b"/> with the motion channels of <paramref name="layer"/> added (sprites, eye openness and
    /// everything else stay the base's; happy eyes take the larger value like the brain does).</summary>
    public static ReactionPose Add(ReactionPose b, ReactionPose layer) => b with
    {
        HeadYaw = b.HeadYaw + layer.HeadYaw, HeadPitch = b.HeadPitch + layer.HeadPitch, HeadRoll = b.HeadRoll + layer.HeadRoll,
        FlipperRaiseL = b.FlipperRaiseL + layer.FlipperRaiseL, FlipperRaiseR = b.FlipperRaiseR + layer.FlipperRaiseR,
        FlipperSwingL = b.FlipperSwingL + layer.FlipperSwingL, FlipperSwingR = b.FlipperSwingR + layer.FlipperSwingR,
        Squash = b.Squash + layer.Squash, BodyLean = b.BodyLean + layer.BodyLean,
        RootX = b.RootX + layer.RootX, RootY = b.RootY + layer.RootY, RootRoll = b.RootRoll + layer.RootRoll,
        HappyEyes = Math.Max(b.HappyEyes, layer.HappyEyes),
    };
}

/// <summary>Port of Swift BeatDancer.</summary>
public sealed class BeatDancer
{
    public sealed record Config
    {
        /// <summary>Seconds the visual is pulled ahead of the analyzer's clock (capture + output latency + spring lag).</summary>
        public double Lead { get; init; } = 0.05;
        /// <summary>Confidence to start / keep the beat dance.</summary>
        public double LockOn { get; init; } = 0.4;
        public double LockOff { get; init; } = 0.25;
        public double OnDelay { get; init; } = 0.2;
        public double OffDelay { get; init; } = 1.0;
        /// <summary>Spring stiffness (rad/s); its group delay 2/omega is compensated in the clock.</summary>
        public double Omega { get; init; } = 20.0;
        public double HopMinGap { get; init; } = 1.2;
        public double HopStrength { get; init; } = 0.65;
    }

    enum Ch { RootX, RootY, RootRoll, Squash, BodyLean, HeadPitch, HeadRoll, HeadYaw,
              FlipRaiseL, FlipRaiseR, FlipSwingL, FlipSwingR, LiftL, LiftR, RotL, RotR, Happy, Count }

    public Config Cfg { get; set; }
    /// <summary>0...1 how much beat dance is mixed in (smoothed; 0 = fixed dance only).</summary>
    public double Lock { get; private set; }
    /// <summary>True while the beat is considered locked (target for <see cref="Lock"/>).</summary>
    public bool Locked { get; private set; }
    double timer, beatPos, bpm = 120.0, amp = 0.6, ampV;
    readonly double[] x = new double[(int)Ch.Count], v = new double[(int)Ch.Count];
    double hopY, hopV;
    int lastHits;
    double lastHop = -1e9;
    bool inited;

    public BeatDancer(Config? config = null) { Cfg = config ?? new Config(); }

    internal static void Spring(ref double x, ref double v, double target, double w, double dt)
    {
        double d = x - target;
        double tmp = (v + w * d) * dt;
        double e = Math.Exp(-w * dt);
        x = target + (d + tmp) * e;
        v = (v - w * tmp) * e;
    }

    /// <summary>Advance by <paramref name="dt"/> seconds. <paramref name="now"/> is on the analyzer's clock.
    /// <paramref name="active"/> = beat dance allowed right now.</summary>
    public ReactionPose Update(double dt, double now, BeatState beat, bool active)
    {
        dt = Math.Min(Math.Max(dt, 0), 0.1);
        // lock hysteresis
        bool good = active && beat.Bpm > 0 && beat.Confidence >= (Locked ? Cfg.LockOff : Cfg.LockOn);
        if (Locked)
        {
            if (!active) { Locked = false; timer = 0; }
            else if (good) timer = 0;
            else { timer += dt; if (timer >= Cfg.OffDelay) { Locked = false; timer = 0; } }
        }
        else
        {
            if (good) { timer += dt; if (timer >= Cfg.OnDelay) { Locked = true; timer = 0; inited = false; } }
            else timer = 0;
        }
        // lock weight: ramps over ~0.5 s, drops fast when something else takes over
        double rate = Locked ? 2.0 : (active ? 2.0 : 4.0);
        Lock = Locked ? Math.Min(1, Lock + rate * dt) : Math.Max(0, Lock - rate * dt);

        // own beat clock
        if (Locked && beat.Bpm > 0)
        {
            double nowL = now + Cfg.Lead;
            if (!inited || Lock < 0.02)
            {
                beatPos = Math.Floor(beat.BeatsSince(nowL)) + beat.Phase(nowL);   // phase aligned, count arbitrary
                bpm = beat.Bpm; inited = true;
                lastHits = beat.HitCount;
            }
            else
            {
                bpm += (beat.Bpm - bpm) * Math.Min(1, dt / 0.5);
                double err = beat.Phase(nowL) - (beatPos - Math.Floor(beatPos));
                err -= Math.Round(err, MidpointRounding.AwayFromZero);   // -0.5...0.5
                beatPos += err * Math.Min(1, dt * 2.0);                   // gentle steering, never a jump
            }
        }
        if (Lock > 0) beatPos += dt * bpm / 60;

        // amplitude from loudness, tempered at fast tempi
        double level = Locked ? Math.Min(1, 0.6 * beat.Energy + 0.4 * beat.Bass) : 0;
        double speed = Math.Min(1, Math.Max(0.65, 130 / Math.Max(bpm, 60)));
        double ampT = (0.45 + 0.55 * level) * speed;
        Spring(ref amp, ref ampV, ampT, 4, dt);

        // hop on strong bass hits (underdamped spring with a velocity kick)
        if (Locked && beat.HitCount != lastHits)
        {
            lastHits = beat.HitCount;
            if (beat.HitStrength >= Cfg.HopStrength && now - beat.HitTime < 0.3 && now - lastHop > Cfg.HopMinGap)
            {
                hopV += 0.55 + 0.35 * beat.HitStrength; lastHop = now;
            }
        }
        const double wh = 16.0, zeta = 0.5;
        hopV += (-wh * wh * hopY - 2 * zeta * wh * hopV) * dt;
        hopY += hopV * dt;
        if (hopY < 0) { hopY = 0; hopV = Math.Max(0, hopV); }

        // targets
        var tg = new double[(int)Ch.Count];
        if (Lock > 0)
        {
            // the spring delays everything by about 2/omega seconds: run the targets that much ahead
            double bp = beatPos + bpm / 60 * 2 / Cfg.Omega;
            double p = bp - Math.Floor(bp);
            double c = Math.Cos(2 * Math.PI * p);          // +1 on the beat
            double sway = Math.Sin(Math.PI * bp / 2);      // side changes every 2 beats
            double alt = Math.Sin(Math.PI * bp);           // alternates every beat
            double a = amp;
            tg[(int)Ch.RootY] = 0.035 * a * (0.5 - 0.5 * c);
            tg[(int)Ch.Squash] = -0.08 * a * c;
            tg[(int)Ch.RootX] = 0.032 * a * sway;
            tg[(int)Ch.RootRoll] = 0.10 * a * sway;
            tg[(int)Ch.BodyLean] = 0.04 * a * c;
            tg[(int)Ch.HeadPitch] = 0.09 * a * c;
            tg[(int)Ch.HeadRoll] = -0.12 * a * sway;
            tg[(int)Ch.HeadYaw] = 0.12 * a * Math.Cos(Math.PI * bp / 2);
            tg[(int)Ch.FlipRaiseL] = 0.45 + 0.25 * a * alt;
            tg[(int)Ch.FlipRaiseR] = 0.45 - 0.25 * a * alt;
            tg[(int)Ch.FlipSwingL] = 0.30 * a * Math.Cos(Math.PI * bp);
            tg[(int)Ch.FlipSwingR] = -0.30 * a * Math.Cos(Math.PI * bp);
            tg[(int)Ch.LiftL] = 0.04 * a * Math.Max(0, alt);
            tg[(int)Ch.LiftR] = 0.04 * a * Math.Max(0, -alt);
            tg[(int)Ch.RotL] = -0.22 * a * Math.Max(0, alt);
            tg[(int)Ch.RotR] = -0.22 * a * Math.Max(0, -alt);
            tg[(int)Ch.Happy] = 0.9;
        }
        for (int i = 0; i < x.Length; i++) Spring(ref x[i], ref v[i], tg[i], Cfg.Omega, dt);

        return new ReactionPose
        {
            RootX = x[(int)Ch.RootX],
            RootY = x[(int)Ch.RootY] + hopY * 1.2,
            RootRoll = x[(int)Ch.RootRoll],
            Squash = x[(int)Ch.Squash] + hopY * 1.0,
            BodyLean = x[(int)Ch.BodyLean],
            HeadPitch = x[(int)Ch.HeadPitch],
            HeadRoll = x[(int)Ch.HeadRoll],
            HeadYaw = x[(int)Ch.HeadYaw],
            FlipperRaiseL = x[(int)Ch.FlipRaiseL] + 1.5 * hopY,
            FlipperRaiseR = x[(int)Ch.FlipRaiseR] + 1.5 * hopY,
            FlipperSwingL = x[(int)Ch.FlipSwingL],
            FlipperSwingR = x[(int)Ch.FlipSwingR],
            FeetLiftL = x[(int)Ch.LiftL], FeetLiftR = x[(int)Ch.LiftR],
            FeetRotL = x[(int)Ch.RotL], FeetRotR = x[(int)Ch.RotR],
            HappyEyes = x[(int)Ch.Happy],
        };
    }
}
