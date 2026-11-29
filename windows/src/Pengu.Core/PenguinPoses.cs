using System.Numerics;

namespace Pengu.Core;

// Port of Sources/Pengu/Render/PenguinPoses.swift (itself a port of pengu/src/animation/poses.ts + PenguinAnimator.ts).
// Pose values are double (JS numbers); node transforms are float. Rotations: Euler XYZ radians (three.js order).

public struct PenguinPose : IEquatable<PenguinPose>
{
    public double RootY, RootRotX, RootRotZ;
    public double BodyScaleY, BodyScaleXZ;
    public double HeadRotX, HeadRotY, HeadRotZ;
    public double FlipperOut, FlipperSwingL, FlipperSwingR;
    public double FootLiftL, FootLiftR, FootStrideL, FootStrideR, FootPitchL, FootPitchR;
    public double HappyEyes, BeakOpen;

    public PenguinPose()
    {
        RootY = RootRotX = RootRotZ = 0;
        BodyScaleY = BodyScaleXZ = 1;
        HeadRotX = HeadRotY = HeadRotZ = 0;
        FlipperOut = PenguinPoses.FlipperRest;
        FlipperSwingL = FlipperSwingR = 0;
        FootLiftL = FootLiftR = FootStrideL = FootStrideR = FootPitchL = FootPitchR = 0;
        HappyEyes = BeakOpen = 0;
    }

    public static PenguinPose Lerp(PenguinPose a, PenguinPose b, double k)
    {
        double L(double x, double y) => x + (y - x) * k;
        return new PenguinPose
        {
            RootY = L(a.RootY, b.RootY), RootRotX = L(a.RootRotX, b.RootRotX), RootRotZ = L(a.RootRotZ, b.RootRotZ),
            BodyScaleY = L(a.BodyScaleY, b.BodyScaleY), BodyScaleXZ = L(a.BodyScaleXZ, b.BodyScaleXZ),
            HeadRotX = L(a.HeadRotX, b.HeadRotX), HeadRotY = L(a.HeadRotY, b.HeadRotY), HeadRotZ = L(a.HeadRotZ, b.HeadRotZ),
            FlipperOut = L(a.FlipperOut, b.FlipperOut), FlipperSwingL = L(a.FlipperSwingL, b.FlipperSwingL), FlipperSwingR = L(a.FlipperSwingR, b.FlipperSwingR),
            FootLiftL = L(a.FootLiftL, b.FootLiftL), FootLiftR = L(a.FootLiftR, b.FootLiftR),
            FootStrideL = L(a.FootStrideL, b.FootStrideL), FootStrideR = L(a.FootStrideR, b.FootStrideR),
            FootPitchL = L(a.FootPitchL, b.FootPitchL), FootPitchR = L(a.FootPitchR, b.FootPitchR),
            HappyEyes = L(a.HappyEyes, b.HappyEyes), BeakOpen = L(a.BeakOpen, b.BeakOpen),
        };
    }

    public bool Equals(PenguinPose o) =>
        RootY == o.RootY && RootRotX == o.RootRotX && RootRotZ == o.RootRotZ && BodyScaleY == o.BodyScaleY && BodyScaleXZ == o.BodyScaleXZ
        && HeadRotX == o.HeadRotX && HeadRotY == o.HeadRotY && HeadRotZ == o.HeadRotZ && FlipperOut == o.FlipperOut
        && FlipperSwingL == o.FlipperSwingL && FlipperSwingR == o.FlipperSwingR && FootLiftL == o.FootLiftL && FootLiftR == o.FootLiftR
        && FootStrideL == o.FootStrideL && FootStrideR == o.FootStrideR && FootPitchL == o.FootPitchL && FootPitchR == o.FootPitchR
        && HappyEyes == o.HappyEyes && BeakOpen == o.BeakOpen;
    public override bool Equals(object? obj) => obj is PenguinPose p && Equals(p);
    public override int GetHashCode() => HashCode.Combine(RootY, BodyScaleY, HeadRotX, FlipperOut, FootLiftL, HappyEyes);
}

public enum PenguinAnimationState { Idle, Walk, Happy }

public static class PenguinPoses
{
    const double Tau = Math.PI * 2;
    /// <summary>Splayed out from the body like the reference plush.</summary>
    public const double FlipperRest = 0.6;

    /// <summary>Slow breathing, a lazy head drift and relaxed flippers.</summary>
    public static PenguinPose Idle(double t)
    {
        var p = new PenguinPose();
        double breath = Math.Sin(t * Tau / 3.2);
        p.BodyScaleY = 1 + 0.022 * breath;
        p.BodyScaleXZ = 1 - 0.01 * breath;
        p.HeadRotZ = 0.05 * Math.Sin(t * 0.7);
        p.HeadRotX = 0.03 * Math.Sin(t * 0.9 + 1);
        p.HeadRotY = 0.08 * Math.Sin(t * 0.45);
        p.FlipperOut = FlipperRest + 0.04 * breath;
        return p;
    }

    /// <summary>In-place waddle: alternating steps, rocking body, counter-swinging flippers.</summary>
    public static PenguinPose Walk(double t)
    {
        var p = new PenguinPose();
        double w = t * Tau * 1.6;
        double s = Math.Sin(w), c = Math.Cos(w);
        p.FootStrideL = 0.16 * s;
        p.FootStrideR = -0.16 * s;
        p.FootLiftL = 0.13 * Math.Max(0, c);
        p.FootLiftR = 0.13 * Math.Max(0, -c);
        p.FootPitchL = -1.6 * p.FootLiftL;
        p.FootPitchR = -1.6 * p.FootLiftR;
        p.RootRotZ = -0.13 * c;
        p.RootY = 0.04 * Math.Abs(c);
        p.RootRotX = 0.05;
        p.HeadRotZ = 0.07 * c;
        p.HeadRotX = -0.04;
        p.FlipperOut = FlipperRest + 0.08;
        p.FlipperSwingL = -0.45 * s;
        p.FlipperSwingR = 0.45 * s;
        return p;
    }

    /// <summary>Hops with squash on landing, flapping raised flippers and a happy face.</summary>
    public static PenguinPose Happy(double t)
    {
        var p = new PenguinPose();
        const double hopRate = 1.6, air = 0.72;
        double phase = (t * hopRate) % 1.0; // truncating remainder, as Swift truncatingRemainder / JS %
        if (phase < air)
        {
            double a = phase / air;
            p.RootY = 0.42 * Math.Sin(a * Math.PI);
            double stretch = Math.Sin(a * Math.PI) * 0.06;
            p.BodyScaleY = 1 + stretch;
            p.BodyScaleXZ = 1 - stretch * 0.5;
            double pitch = 0.35 * Math.Sin(a * Math.PI);
            p.FootPitchL = pitch;
            p.FootPitchR = pitch;
        }
        else
        {
            double g = (phase - air) / (1 - air);
            double squash = Math.Sin(g * Math.PI) * 0.1;
            p.BodyScaleY = 1 - squash;
            p.BodyScaleXZ = 1 + squash * 0.6;
        }
        double flap = Math.Sin(t * Tau * 3.2);
        p.FlipperOut = 1.35 + 0.3 * flap;
        p.HeadRotZ = 0.1 * Math.Sin(t * Tau * hopRate * 0.5);
        p.HeadRotX = -0.08;
        p.HappyEyes = 1;
        p.BeakOpen = 0.32;
        return p;
    }

    public static PenguinPose Pose(PenguinAnimationState state, double t) => state switch
    {
        PenguinAnimationState.Idle => Idle(t),
        PenguinAnimationState.Walk => Walk(t),
        _ => Happy(t),
    };
}

/// <summary>Plain transform; rotation is Euler XYZ radians.</summary>
public record struct NodeTransform(Vector3 Position, Vector3 Rotation, Vector3 Scale)
{
    public static NodeTransform Default => new(Vector3.Zero, Vector3.Zero, Vector3.One);
}

/// <summary>Rest transforms from the loaded model (components the animator leaves untouched).</summary>
public sealed class PenguinRest
{
    public NodeTransform Root = NodeTransform.Default, Body = NodeTransform.Default, Head = NodeTransform.Default,
        FlipperL = NodeTransform.Default, FlipperR = NodeTransform.Default, FootL = NodeTransform.Default,
        FootR = NodeTransform.Default, BeakLower = NodeTransform.Default;
}

public record struct PenguinEyeState(Vector3 Scale, bool Visible);

public sealed record PenguinRigTransforms(
    NodeTransform Root, NodeTransform Body, NodeTransform Head, NodeTransform FlipperL, NodeTransform FlipperR,
    NodeTransform FootL, NodeTransform FootR, NodeTransform BeakLower, PenguinEyeState EyesOpen, PenguinEyeState EyesHappy)
{
    /// <summary>Port of applyPose (PenguinAnimator.makeTransforms).</summary>
    public static PenguinRigTransforms Make(PenguinPose p, double eyeOpen, PenguinRest r)
    {
        static float F(double v) => (float)v;
        var root = r.Root with { Position = r.Root.Position with { Y = F(p.RootY) }, Rotation = new(F(p.RootRotX), 0, F(p.RootRotZ)) };
        var body = r.Body with { Scale = new(F(p.BodyScaleXZ), F(p.BodyScaleY), F(p.BodyScaleXZ)) };
        var head = r.Head with { Rotation = new(F(p.HeadRotX), F(p.HeadRotY), F(p.HeadRotZ)) };
        var fl = r.FlipperL with { Rotation = new(F(p.FlipperSwingL), 0, F(p.FlipperOut)) };
        var fr = r.FlipperR with { Rotation = new(F(p.FlipperSwingR), 0, F(-p.FlipperOut)) };
        var ftL = r.FootL with
        {
            Position = new(r.FootL.Position.X, r.FootL.Position.Y + F(p.FootLiftL), r.FootL.Position.Z + F(p.FootStrideL)),
            Rotation = r.FootL.Rotation with { X = F(p.FootPitchL) },
        };
        var ftR = r.FootR with
        {
            Position = new(r.FootR.Position.X, r.FootR.Position.Y + F(p.FootLiftR), r.FootR.Position.Z + F(p.FootStrideR)),
            Rotation = r.FootR.Rotation with { X = F(p.FootPitchR) },
        };
        double openY = Math.Max(0.05, eyeOpen) * (1 - p.HappyEyes);
        var eyesOpen = new PenguinEyeState(new(1, F(openY), 1), openY > 0.02);
        var eyesHappy = new PenguinEyeState(new(F(p.HappyEyes)), p.HappyEyes > 0.02);
        var beak = r.BeakLower with { Rotation = r.BeakLower.Rotation with { X = F(p.BeakOpen) } };
        return new(root, body, head, fl, fr, ftL, ftR, beak, eyesOpen, eyesHappy);
    }
}

public static class PenguinRandom
{
    /// <summary>Seeded LCG: next = (s*1664525 + 1013904223) mod 2^32; value = s / 2^32.</summary>
    public static Func<double> Seeded(uint seed = 20261012)
    {
        ulong s = seed;
        return () =>
        {
            s = unchecked(s * 1664525UL + 1013904223UL) % 4294967296UL;
            return s / 4294967296.0;
        };
    }
}

/// <summary>Port of PenguinAnimator (cross-fade between states, seeded blink).</summary>
public sealed class PenguinAnimator
{
    const double CrossfadeSeconds = 0.35, BlinkSeconds = 0.14;
    static double Smoothstep(double x) => x * x * (3 - 2 * x);

    public PenguinAnimationState State { get; private set; } = PenguinAnimationState.Idle;
    PenguinAnimationState previous = PenguinAnimationState.Idle;
    double fade = 1, time = 0, nextBlink = 1.5, blinkT = -1;
    public double WalkRate = 1;
    public double WalkStepPhase => time * 3.2 - 0.5;

    readonly PenguinRest rest;
    readonly Func<double> random;

    public PenguinPose Pose { get; private set; }
    public double EyeOpen { get; private set; } = 1;
    public PenguinRigTransforms Transforms { get; private set; }

    public PenguinAnimator(PenguinRest? rest = null, Func<double>? random = null)
    {
        this.rest = rest ?? new PenguinRest();
        this.random = random ?? PenguinRandom.Seeded();
        Pose = PenguinPoses.Idle(0);
        Transforms = PenguinRigTransforms.Make(Pose, 1, this.rest);
    }

    public void SetState(PenguinAnimationState next)
    {
        if (next == State) return;
        previous = State;
        State = next;
        fade = 0;
    }

    public void Update(double rawDt)
    {
        double dt = Math.Max(0, rawDt);
        time += State == PenguinAnimationState.Walk ? dt * WalkRate : dt;
        fade = Math.Min(1, fade + dt / CrossfadeSeconds);
        var to = PenguinPoses.Pose(State, time);
        var blended = fade < 1 ? PenguinPose.Lerp(PenguinPoses.Pose(previous, time), to, Smoothstep(fade)) : to;
        EyeOpen = UpdateBlink(dt);
        Pose = blended;
        Transforms = PenguinRigTransforms.Make(blended, EyeOpen, rest);
    }

    double UpdateBlink(double dt)
    {
        if (blinkT < 0)
        {
            nextBlink -= dt;
            if (nextBlink <= 0)
            {
                blinkT = 0;
                nextBlink = random() < 0.2 ? 0.25 : 2 + random() * 3;
            }
            return 1;
        }
        blinkT += dt / BlinkSeconds;
        if (blinkT >= 1) { blinkT = -1; return 1; }
        return Math.Abs(1 - 2 * blinkT);
    }
}
