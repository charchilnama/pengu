namespace Pengu.Core;

/// <summary>Extra channels of the sitting pose this frame (already weighted by the sit depth, 0 = standing).</summary>
public readonly record struct SitPose
{
    public double Drop { get; init; }
    public double Lean { get; init; }
    public double FeetRot { get; init; }
    public double FlipperSettle { get; init; }
    public double Squash { get; init; }
    public double HeadPitch { get; init; }
    public double EyeOpen { get; init; } = 1.0;
    public double Breath { get; init; }
    public double Depth { get; init; }

    public SitPose() { }
}

/// <summary>Drives the sit-down / stand-up (port of SitMotion in Brain/SitCarry.swift).</summary>
public sealed class SitMotion
{
    public const double DownDuration = 0.8, UpDuration = 0.6;
    public const double BusyDepth = 0.45;

    public double Progress { get; private set; }
    bool goingDown;
    double antic, land, push, crouch, cap = 1.0;

    public bool IsMoving => Progress > 0.0005 && Progress < 0.9995;
    public double Depth => Shape(Progress) * cap;

    public static double Shape(double p) => BrainMath.Smoothstep(p);

    public SitPose Update(double rawDt, bool sitting, bool busy = false, bool reduceMotion = false)
    {
        double dt = BrainMath.Clamp(double.IsFinite(rawDt) ? rawDt : 0, 0, 0.1);
        goingDown = sitting;
        double rate = reduceMotion ? 1 / 0.35 : (sitting ? 1 / DownDuration : 1 / UpDuration);
        Progress = BrainMath.Clamp(Progress + (sitting ? 1 : -1) * rate * dt, 0, 1);
        cap = BrainMath.Approach(cap, busy ? BusyDepth : 1, 6, dt);

        double p = Progress;
        double tAntic = 0, tLand = 0, tPush = 0, tCrouch = 0;
        if (!reduceMotion)
        {
            if (goingDown)
            {
                tAntic = Math.Sin(Math.PI * BrainMath.Clamp(p / 0.25, 0, 1)) * (p < 0.25 ? 1 : 0);
                tLand = Math.Sin(Math.PI * BrainMath.Clamp((p - 0.45) / 0.55, 0, 1));
            }
            else
            {
                tCrouch = Math.Sin(Math.PI * BrainMath.Clamp((p - 0.7) / 0.3, 0, 1));
                tPush = Math.Sin(Math.PI * BrainMath.Clamp((1 - p) / 0.6, 0, 1));
            }
        }
        antic = BrainMath.Approach(antic, tAntic, 18, dt);
        land = BrainMath.Approach(land, tLand, 18, dt);
        push = BrainMath.Approach(push, tPush, 18, dt);
        crouch = BrainMath.Approach(crouch, tCrouch, 18, dt);

        double d = Depth;
        return new SitPose
        {
            Depth = d,
            Drop = 0.085 * d,
            Lean = 0.12 * d,
            FeetRot = -0.5 * d,
            FlipperSettle = d,
            HeadPitch = 0.05 * d,
            EyeOpen = 1 - 0.1 * d,
            Breath = d,
            Squash = 0.045 * antic - 0.07 * land - 0.04 * crouch + 0.05 * push,
        };
    }

    /// <summary>Instant reset (sleep, drag, scene): no transition. Note: like the Swift code, <c>cap</c> is not reset.</summary>
    public void Reset(bool seated = false)
    {
        Progress = seated ? 1 : 0; goingDown = seated;
        antic = 0; land = 0; push = 0; crouch = 0;
    }
}

/// <summary>Damped pendulum for the body while carried (port of CarryPendulum).</summary>
public sealed class CarryPendulum
{
    public const double Omega = 6.0;
    public const double Zeta = 0.28;
    public const double VelScale = 700.0;
    public const double MaxTilt = 0.32;
    public const double IdleSway = 0.035;

    public double Angle { get; private set; }
    double omegaDot, weight, clock;

    /// <summary>Returns the roll to add to the root (radians). <paramref name="velX"/>: drag velocity in pt/s (+ = screen right).</summary>
    public double Update(double rawDt, double velX, bool active, bool reduceMotion)
    {
        double dt = BrainMath.Clamp(double.IsFinite(rawDt) ? rawDt : 0, 0, 0.1);
        weight = BrainMath.Approach(weight, active ? 1 : 0, active ? 8 : 10, dt);
        clock += dt;
        double amp = reduceMotion ? 0.3 : 1.0;
        double v = double.IsFinite(velX) ? velX : 0;
        double target = -BrainMath.Clamp(v / VelScale, -1, 1) * MaxTilt * 0.8 * amp;
        int steps = Math.Max(1, (int)Math.Ceiling(dt / 0.004));
        double h = dt / steps;
        for (int i = 0; i < steps; i++)
        {
            double acc = -Omega * Omega * (Angle - target) - 2 * Zeta * Omega * omegaDot;
            omegaDot += acc * h;
            Angle += omegaDot * h;
        }
        Angle = BrainMath.Clamp(Angle, -MaxTilt, MaxTilt);
        double idle = reduceMotion ? 0 : IdleSway * Math.Sin(clock * 2.2);
        return (Angle + idle) * weight;
    }

    public void Reset() { Angle = 0; omegaDot = 0; weight = 0; }
}
