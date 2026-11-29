namespace Pengu.Core;

// Port of Sources/Pengu/Pet/PetFlight.swift: pure throw-flight physics for the pet window (no windowing): ballistic arc,
// spin, bounces, wall splat, ceiling bonk. Coordinates: panel origin, points, y up. Spin: rad/s, positive = clockwise on screen.
// Keep the operation order identical to the Swift: flights branch on thresholds.

/// <summary>Where the panel origin may go (the body stays inside the visible frame of the pet's screen).</summary>
public readonly record struct FlightBounds(double XMin, double XMax, double FloorY, double YMax)
{
    /// <summary>body = the body rectangle inside the panel (PetGeometry.bodyRect).</summary>
    public static FlightBounds Make(RectD visibleFrame, RectD body, double floorY)
    {
        double xMin = visibleFrame.MinX - body.MinX;
        double xMax = Math.Max(xMin, visibleFrame.MaxX - body.MaxX);
        double yMax = Math.Max(floorY, visibleFrame.MaxY - body.MaxY);
        return new FlightBounds(xMin, xMax, floorY, yMax);
    }

    public PointD Clamp(double x, double y) =>
        new(Math.Min(Math.Max(x, XMin), XMax), Math.Min(Math.Max(y, FloorY), YMax));
}

public enum FlightEventKind { Bounce, WallSplat, CeilingBonk, Settled }

/// <summary>Something that happened during a step. Speed/Normal for Bounce, Side for WallSplat.</summary>
public readonly record struct FlightEvent(FlightEventKind Kind, double Speed = 0, VectorD Normal = default, int Side = 0)
{
    public static FlightEvent Bounce(double speed, VectorD normal) => new(FlightEventKind.Bounce, Speed: speed, Normal: normal);
    public static FlightEvent WallSplat(int side) => new(FlightEventKind.WallSplat, Side: side);
    public static FlightEvent CeilingBonk() => new(FlightEventKind.CeilingBonk);
    public static FlightEvent Settled() => new(FlightEventKind.Settled);
}

public struct FlightState
{
    public enum PhaseKind { Flying, StuckWall, StuckCeiling, Settled }

    /// <summary>Flying, stuckWall(side), stuckCeiling or settled.</summary>
    public readonly record struct Phase(PhaseKind Kind, int Side = 0)
    {
        public static readonly Phase Flying = new(PhaseKind.Flying);
        public static readonly Phase StuckCeiling = new(PhaseKind.StuckCeiling);
        public static readonly Phase Settled = new(PhaseKind.Settled);
        public static Phase StuckWall(int side) => new(PhaseKind.StuckWall, side);
    }

    public double X;
    public double Y;
    public double Vx;
    public double Vy;
    public double Spin;
    public Phase CurrentPhase;
    public double StuckT;
    public double T;
    public int Bounces;
    public double MaxImpact;
    public bool OnFloor;
    /// <summary>Pet size factor: lengths and speeds scale with it (time does not). Events report DESIGN speeds (real / scale).</summary>
    public double Scale;

    public FlightState(double x, double y, VectorD velocity, FlightBounds bounds, double scale = 1)
    {
        Scale = scale;
        var p = bounds.Clamp(x, y);
        X = p.X;
        Y = p.Y;
        double sp = Math.Sqrt(velocity.Dx * velocity.Dx + velocity.Dy * velocity.Dy);
        double cap = PetLogic.MaxReleaseSpeed * scale;
        double k = sp > cap ? cap / sp : 1;
        Vx = velocity.Dx * k;
        Vy = velocity.Dy * k;
        Spin = PetFlight.LaunchSpin(velocity.Dx * k, scale);
        CurrentPhase = Phase.Flying;
        StuckT = 0;
        T = 0;
        Bounces = 0;
        MaxImpact = 0;
        OnFloor = false;
    }
}

public static class PetFlight
{
    /// <summary>
    /// ALL feel constants of a throw in one place. Lengths and speeds are DESIGN points (multiplied by the pet size
    /// factor at run time, time is not), angles in rad, times in seconds.
    /// </summary>
    public static class Tuning
    {
        // --- the arc
        /// <summary>Gravity of a throw (pt/s^2). (The straight drop uses 2400, PetLogic.)</summary>
        public const double Gravity = 1000;
        /// <summary>Linear air drag (1/s).</summary>
        public const double AirDrag = 0.08;
        /// <summary>Spin decay in the air (1/s).</summary>
        public const double SpinDrag = 0.12;
        // --- landing
        /// <summary>Share of the normal speed kept after a bounce.</summary>
        public const double Restitution = 0.45;
        /// <summary>Normal speeds below this do not bounce.</summary>
        public const double MinBounceSpeed = 55;
        /// <summary>Impact speed (pt/s) from which a bounce event is reported.</summary>
        public const double EventSpeed = 60;
        /// <summary>Sliding friction on the floor: constant part (pt/s^2) and exponential part (1/s).</summary>
        public const double FloorDecel = 260;
        public const double FloorExp = 0.7;
        // --- walls and ceiling
        /// <summary>Hard hit into a wall / ceiling (pt/s): sticks (splat / bonk).</summary>
        public const double StickSpeed = 325;
        public const double WallStickHold = 0.4;
        public const double WallStickMax = 1.25;
        public const double WallSlideGravity = 0.3;
        public const double CeilingStick = 0.7;
        // --- body and end of the flight
        /// <summary>Radius of the rolling disc used to couple spin and sliding (pt).</summary>
        public const double BodyRadius = 38;
        /// <summary>Settled when resting on the floor slower than these (pt/s; spin as |spin| * radius).</summary>
        public const double RestVy = 22;
        public const double RestVx = 20;
        public const double RestSurface = 30;
        /// <summary>Hard cap of one flight (s).</summary>
        public const double HardTimeCap = 12;
        /// <summary>Integration step (s).</summary>
        public const double MaxStep = 1.0 / 120;
    }

    public const double Gravity = Tuning.Gravity;
    public const double AirDrag = Tuning.AirDrag;
    public const double SpinDrag = Tuning.SpinDrag;
    public const double Restitution = Tuning.Restitution;
    public const double MinBounceSpeed = Tuning.MinBounceSpeed;
    public const double EventSpeed = Tuning.EventSpeed;
    public const double StickSpeed = Tuning.StickSpeed;
    public const double BodyRadius = Tuning.BodyRadius;
    public const double FloorDecel = Tuning.FloorDecel;
    public const double FloorExp = Tuning.FloorExp;
    public const double WallStickHold = Tuning.WallStickHold;
    public const double WallStickMax = Tuning.WallStickMax;
    public const double WallSlideGravity = Tuning.WallSlideGravity;
    public const double CeilingStick = Tuning.CeilingStick;
    public const double RestVy = Tuning.RestVy;
    public const double RestVx = Tuning.RestVx;
    public const double RestSurface = Tuning.RestSurface;
    public const double HardTimeCap = Tuning.HardTimeCap;
    public const double MaxStep = Tuning.MaxStep;

    public static double LaunchSpin(double vx, double scale = 1) =>
        Math.Min(Math.Max(vx / (130 * scale), -12), 12);

    /// <summary>Translational + rotational kinetic energy per unit mass (solid disc), for tests.</summary>
    public static double Kinetic(in FlightState s)
    {
        double r = BodyRadius * s.Scale;
        return 0.5 * (s.Vx * s.Vx + s.Vy * s.Vy) + 0.25 * r * r * s.Spin * s.Spin;
    }

    /// <summary>Advance by dt (sub-stepped internally). Returns the events that happened.</summary>
    public static List<FlightEvent> Step(ref FlightState s, FlightBounds bounds, double dt)
    {
        var events = new List<FlightEvent>();
        double left = dt;
        while (left > 1e-9 && s.CurrentPhase.Kind != FlightState.PhaseKind.Settled)
        {
            double h = Math.Min(left, MaxStep);
            left -= h;
            Sub(ref s, bounds, h, events);
        }
        return events;
    }

    static void Sub(ref FlightState s, FlightBounds b, double dt, List<FlightEvent> events)
    {
        s.T += dt;
        double d = dt;
        double k = s.Scale;
        switch (s.CurrentPhase.Kind)
        {
            case FlightState.PhaseKind.Settled:
                return;
            case FlightState.PhaseKind.StuckWall:
            {
                int side = s.CurrentPhase.Side;
                s.StuckT += dt;
                s.Spin = 0;
                s.Vx = 0;
                s.X = side < 0 ? b.XMin : b.XMax;
                if (s.StuckT > WallStickHold)
                {
                    s.Vy -= Gravity * k * WallSlideGravity * d;
                    s.Y += s.Vy * d;
                }
                if (s.Y <= b.FloorY) s.Y = b.FloorY;
                if (s.StuckT > WallStickMax || s.Y <= b.FloorY)
                {
                    double nx = side < 0 ? 1 : -1;
                    s.CurrentPhase = FlightState.Phase.Flying;
                    s.Vx = nx * 35 * k;
                    s.Vy = Math.Max(s.Vy, -200 * k);
                    s.Spin = -nx * 1.5;
                }
                break;
            }
            case FlightState.PhaseKind.StuckCeiling:
                s.StuckT += dt;
                s.Spin = 0;
                s.Vx = 0;
                s.Vy = 0;
                s.Y = b.YMax;
                if (s.StuckT > CeilingStick)
                {
                    s.CurrentPhase = FlightState.Phase.Flying;
                    s.Vy = -15 * k;
                    s.Spin = 1.5;
                }
                break;
            case FlightState.PhaseKind.Flying:
            {
                s.OnFloor = false;
                s.Vy -= Gravity * k * d;
                double drag = Math.Exp(-AirDrag * dt);
                s.Vx *= drag;
                s.Vy *= drag;
                s.Spin *= Math.Exp(-SpinDrag * dt);
                s.X += s.Vx * d;
                s.Y += s.Vy * d;
                if (s.Y < b.FloorY) { s.Y = b.FloorY; Contact(ref s, 0, 1, Surface.Floor, dt, events); }
                if (s.Y > b.YMax) { s.Y = b.YMax; Contact(ref s, 0, -1, Surface.Ceiling, dt, events); }
                if (s.X < b.XMin) { s.X = b.XMin; Contact(ref s, 1, 0, Surface.Wall, dt, events); }
                if (s.X > b.XMax) { s.X = b.XMax; Contact(ref s, -1, 0, Surface.Wall, dt, events); }
                if (s.CurrentPhase.Kind == FlightState.PhaseKind.Flying && s.OnFloor
                    && Math.Abs(s.Vy) < RestVy * k && Math.Abs(s.Vx) < RestVx * k
                    && Math.Abs(s.Spin) * BodyRadius * k < RestSurface * k)
                {
                    Settle(ref s, b, events);
                }
                else if (s.T > HardTimeCap && s.CurrentPhase.Kind == FlightState.PhaseKind.Flying)
                {
                    s.Y = b.FloorY;
                    Settle(ref s, b, events);
                }
                break;
            }
        }
    }

    static void Settle(ref FlightState s, FlightBounds b, List<FlightEvent> events)
    {
        s.Vx = 0; s.Vy = 0; s.Spin = 0; s.Y = b.FloorY;
        s.CurrentPhase = FlightState.Phase.Settled;
        events.Add(FlightEvent.Settled());
    }

    public enum Surface { Floor, Ceiling, Wall }

    /// <summary>Collision response against a surface with inward normal (nx, ny). Public for tests.</summary>
    public static void Contact(ref FlightState s, double nx, double ny, Surface surface, double dt, List<FlightEvent> events)
    {
        double k = s.Scale;
        double vn = s.Vx * nx + s.Vy * ny;
        double hit = -vn;
        if (surface == Surface.Floor) s.OnFloor = true;
        if (!(hit > 0)) return;
        if (surface != Surface.Floor && hit >= StickSpeed * k)
        {
            s.MaxImpact = Math.Max(s.MaxImpact, hit / k);
            s.Vx = 0; s.Vy = 0; s.Spin = 0; s.StuckT = 0;
            if (surface == Surface.Wall)
            {
                s.CurrentPhase = FlightState.Phase.StuckWall(nx > 0 ? -1 : 1);
                events.Add(FlightEvent.WallSplat(nx > 0 ? -1 : 1));
            }
            else
            {
                s.CurrentPhase = FlightState.Phase.StuckCeiling;
                events.Add(FlightEvent.CeilingBonk());
            }
            return;
        }
        double e = hit > MinBounceSpeed * k ? Restitution : 0;
        s.Vx -= (1 + e) * vn * nx;
        s.Vy -= (1 + e) * vn * ny;
        // Friction at the contact point couples slip with spin (rolling). Clockwise-positive spin:
        // slip = v.t + spin*R, with t = (-ny, nx). Dissipative (a fraction of a full stick impulse).
        double tx = -ny, ty = nx;
        double radius = BodyRadius * k;
        double slip = s.Vx * tx + s.Vy * ty + s.Spin * radius;
        double f = -slip * Math.Min(1, 14 * dt) / 3;
        s.Vx += f * tx;
        s.Vy += f * ty;
        s.Spin += 2 * f / radius;
        if (surface == Surface.Floor)
        {
            double sp = Math.Abs(s.Vx);
            double dv = Math.Min(sp, FloorDecel * k * dt);
            s.Vx -= (s.Vx >= 0 ? 1 : -1) * dv;
            s.Vx *= Math.Exp(-FloorExp * dt);
            s.Spin *= Math.Exp(-2.5 * dt);
            s.Bounces += hit >= EventSpeed * k ? 1 : 0;
        }
        if (hit >= EventSpeed * k)
        {
            s.MaxImpact = Math.Max(s.MaxImpact, hit / k);
            events.Add(FlightEvent.Bounce(hit / k, new VectorD(nx, ny)));
        }
    }
}
