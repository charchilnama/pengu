namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Throw/DragThrowScene.swift.
// Port notes:
// - Swift `override var isFinished` -> `public override bool IsFinished` (FallScene.IsFinished is virtual).
// - eyeKind() is GetEyeKind(); the static `body` tuple is BodyEllipse; the Phase enum is DragPhase (C# cannot nest a
//   type and a member of the same name). The event methods keep the Swift names (OnThrown ... OnSettled).
// - drawBang strokes text (CGTextDrawingMode.stroke), which CgContext has no call for: the 8 px ink outline is drawn as
//   the glyph filled in ink at 16 offsets on a 4 px circle, then the yellow fill on top.

/// <summary>Drag / throw visuals as one overlay scene: HELD (pendulum, moods, shake dizzy), THROW (spin, stretch, ghosts,
/// speed lines, comet sparkles, rocket flame), IMPACTS (squash, dust, stars, ring, comic text), WALL SPLAT / CEILING BONK
/// (stuck) and the dizzy get-up. The brain creates it on PickedUp, feeds it the PetMotion every frame (<see cref="Feed"/>)
/// and forwards the window-physics events. Scripted previews (<see cref="Preview"/>) synthesise the same inputs for the
/// panel stage, where the window cannot move.
/// Units: overlay px (400x480, y down = 2x the pt window); speeds that come from the physics are pt/s (x2 for px).</summary>
public sealed class DragThrowScene : FallScene
{
    public override string Id => "drag";
    public override string Title => "Drag & throw";
    public override double Duration => 4;

    public enum DragPhase { Held, Flying, StuckWall, StuckCeiling, Recover }

    // ---- layout (overlay px) ----

    /// <summary>Body ellipse from the model's hit area (px): centre, half sizes; floor contact y and head-top y.</summary>
    public static readonly (double Cx, double Cy, double Rx, double Ry, double FloorY, double TopY) BodyEllipse = MakeBody();

    static (double, double, double, double, double, double) MakeBody()
    {
        var r = PetGeometry.BodyRectMac;
        double x = r.X, y = r.Y, w = r.W, h = r.H, ph = PetGeometry.Height;
        double midX = x + w / 2, midY = y + h / 2, minY = y, maxY = y + h;
        return (midX * 2, (ph - midY) * 2, w, h, (ph - minY) * 2, (ph - maxY) * 2);
    }

    public const double HeldPivot = 200.0, BellyPivot = 136.0, PendLength = 110.0;
    /// <summary>Soft limit of the pendulum swing (rad): keeps the hanging body inside the window.</summary>
    public const double PendLimit = 0.5;

    /// <summary>The scripted preview names (Swift: the cases of <c>preview(_:)</c>).</summary>
    public static readonly IReadOnlyList<string> PreviewNames = ["drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling"];

    // ---- state ----

    public DragPhase Phase { get; private set; } = DragPhase.Held;
    public DragInput Input { get; private set; } = new();
    DragInput prevInput = new();
    bool finished;
    readonly FXRandom rnd = new(99);

    // held
    (double Rot, double W) pend = (0.0, 0.0);
    double axs, ays, axRaw, ayRaw;
    double tension = 1.0;
    readonly ShakeDetector shakeDet = new();
    double heldIdle;
    double dizzyUntil = -1.0;
    DragLogic.HeldMood mood = DragLogic.HeldMood.Calm;
    DragLogic.HeldMood moodCand = DragLogic.HeldMood.Calm;
    double moodCandT;
    /// <summary>pt/s.</summary>
    public double CursorSpeed { get; private set; }

    // flight / impacts
    double angle, angleW;
    /// <summary>Impact squash spring (prototype's <c>a</c>).</summary>
    double a, av;
    /// <summary>Surface normal, y down (floor = (0, -1)).</summary>
    (double X, double Y) nrm = (0.0, -1.0);
    int bounces;
    bool rocket;
    /// <summary>A thrown flight is (or was) running (the scene itself never reads it, as in the Swift).</summary>
    public bool Flying { get; private set; }
    /// <summary>pt/s.</summary>
    double maxImpact;
    double lastTextT = -9.0;
    double stuckT, slideAcc;
    int stuckSide;
    double recoverT;
    bool recoverDizzy;
    double sparkAcc;
    (double X, double Y) cum = (0.0, 0.0);
    readonly record struct Ghost(double Cx, double Cy, double Ang, double A, double Alpha);
    readonly List<Ghost> ghosts = [];
    double ghostAcc;
    double impactT = -9.0, impactHit;
    double lastSide = 1.0;

    // dizzy
    /// <summary>True while the pet looks dizzy (spiral eyes + orbiting stars): the brain adds its head wobble.</summary>
    public bool DizzyActive { get; private set; }

    // own particles
    sealed class Star { public double X, Y, Vx, Vy, S, Rot, Spin, Age, Life; public FXColor Color; }
    sealed class Ring { public double X, Y, Age, Life, R0, Gr, Nx, Ny; }
    readonly List<Star> stars = [];
    readonly List<Ring> rings = [];

    // script (previews)
    sealed record Seg(double T0, double T1, VectorD V0, VectorD V1, double Spin0 = 0, double Spin1 = 0, bool Airborne = true, bool Stuck = false);
    enum EvKind { Thrown, Bounced, WallSplat, CeilingBonk, Settled }
    readonly record struct Ev(EvKind Kind, VectorD V = default, double Speed = 0, int Side = 0)
    {
        public static Ev Throw(VectorD v) => new(EvKind.Thrown, V: v);
        public static Ev Bounce(double s, VectorD n) => new(EvKind.Bounced, V: n, Speed: s);
        public static Ev Splat(int side) => new(EvKind.WallSplat, Side: side);
        public static readonly Ev Bonk = new(EvKind.CeilingBonk);
        public static readonly Ev Settle = new(EvKind.Settled);
    }
    sealed class Script
    {
        public double Duration;
        public Seg[] Segs = [];
        public (double T, Ev E)[] Events = [];
        public Func<double, (VectorD V, double H)>? Cursor;
    }
    Script? script;
    double scriptT;
    int scriptNext;
    /// <summary>The preview name ("" for a live scene).</summary>
    public string ScriptName { get; private set; } = "";

    // ---- setup ----

    protected override void Setup() { Shk = 14; }

    /// <summary>True when <see cref="Preview"/> knows the name.</summary>
    public static bool HasPreview(string name) => Preview(name) != null;

    /// <summary>Scripted preview for the panel: "drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall",
    /// "throw.ceiling". Null for any other name.</summary>
    public static DragThrowScene? Preview(string name)
    {
        var s = new DragThrowScene { ScriptName = name };
        static VectorD V(double x, double y) => new(x, y);
        var up = V(0, 1);
        switch (name)
        {
            case "drag.held":
                s.script = new Script
                {
                    Duration = 3.6,
                    Cursor = t =>
                    {
                        double k = FX.Ease(FX.Seg(t, 0, 0.4));
                        bool low = t < 1.5;
                        return (V(Math.Sin(t * 2 * Math.PI * 0.75) * 420 * k, Math.Cos(t * 2 * Math.PI * 0.75) * (low ? 40 : 140) * k), low ? 18 : 130);
                    },
                };
                break;
            case "drag.dizzy":
                s.script = new Script
                {
                    Duration = 3.9,
                    Cursor = t =>
                    {
                        double k = t < 1.6 ? FX.Ease(FX.Seg(t, 0, 0.25)) : 0;
                        return (V(Math.Sin(t * 2 * Math.PI * 3.2) * 520 * k, 0), 40);
                    },
                };
                break;
            case "throw.fly":
                s.script = new Script
                {
                    Duration = 6,
                    Segs =
                    [
                        new Seg(0, 0.9, V(520, 380), V(480, -205), Spin0: 4, Spin1: 3.6),
                        new Seg(0.9, 1.45, V(430, 230), V(400, -130), Spin0: 2.4, Spin1: 2),
                        new Seg(1.45, 2.1, V(300, 0), V(0, 0), Spin0: 1, Spin1: 0),
                    ],
                    Events = [(0, Ev.Throw(V(520, 380))), (0.9, Ev.Bounce(410, up)), (1.45, Ev.Bounce(130, up)), (2.1, Ev.Settle)],
                };
                break;
            case "throw.rocket":
                s.script = new Script
                {
                    Duration = 6,
                    Segs =
                    [
                        new Seg(0, 0.9, V(1100, 1100), V(1000, 600), Spin0: 8, Spin1: 6),
                        new Seg(0.9, 1.5, V(700, 480), V(620, -130), Spin0: 3, Spin1: 2.4),
                        new Seg(1.5, 2.2, V(380, 0), V(0, 0), Spin0: 1.2, Spin1: 0),
                    ],
                    Events = [(0, Ev.Throw(V(1100, 1100))), (0.9, Ev.Bounce(820, up)), (1.5, Ev.Bounce(240, up)), (2.2, Ev.Settle)],
                };
                break;
            case "throw.wall":
                s.script = new Script
                {
                    Duration = 6,
                    Segs =
                    [
                        new Seg(0, 0.5, V(-700, 150), V(-690, -175), Spin0: -5, Spin1: -5),
                        new Seg(0.5, 1.25, V(0, 0), V(0, -150), Airborne: true, Stuck: true),
                        new Seg(1.25, 1.7, V(60, -150), V(70, -290), Spin0: 1.5, Spin1: 1.2),
                        new Seg(1.7, 2.3, V(40, 0), V(0, 0), Spin0: 0.6, Spin1: 0),
                    ],
                    Events = [(0, Ev.Throw(V(-700, 150))), (0.5, Ev.Splat(-1)), (1.7, Ev.Bounce(290, up)), (2.3, Ev.Settle)],
                };
                break;
            case "throw.ceiling":
                s.script = new Script
                {
                    Duration = 6,
                    Segs =
                    [
                        new Seg(0, 0.4, V(80, 900), V(80, 640), Spin0: 0.8, Spin1: 0.8),
                        new Seg(0.4, 1.1, V(0, 0), V(0, 0), Airborne: true, Stuck: true),
                        new Seg(1.1, 1.85, V(-30, 0), V(-40, -440), Spin0: 1.5, Spin1: 1.2),
                        new Seg(1.85, 2.5, V(-40, 120), V(0, 0), Spin0: 0.8, Spin1: 0),
                    ],
                    Events = [(0, Ev.Throw(V(80, 900))), (0.4, Ev.Bonk), (1.85, Ev.Bounce(440, up)), (2.5, Ev.Settle)],
                };
                break;
            default:
                return null;
        }
        if (s.script?.Cursor != null) s.Phase = DragPhase.Held; else { s.Phase = DragPhase.Flying; s.Flying = true; }
        return s;
    }

    /// <summary>A live scene for a pet that was just picked up.</summary>
    public void StartHeld() { Phase = DragPhase.Held; Input = Input with { Dragging = true }; }

    /// <summary>Swift <c>override var isFinished</c>.</summary>
    public override bool IsFinished => finished;

    /// <summary>Ends the effect now (overlay is cleared by the host).</summary>
    public void End() { finished = true; }

    // ---- inputs (live) ----

    /// <summary>The brain calls this every frame with the controller's motion, before Update.</summary>
    public void Feed(DragInput i, double dt)
    {
        if (dt > 0)
        {
            double vx = i.CursorVel.Dx * 2, vy = -i.CursorVel.Dy * 2;          // px/s, y down
            double pvx = Input.CursorVel.Dx * 2, pvy = -Input.CursorVel.Dy * 2;
            axRaw = FX.Clamp((vx - pvx) / Math.Max(dt, 1.0 / 120), -6500, 6500);
            ayRaw = FX.Clamp((vy - pvy) / Math.Max(dt, 1.0 / 120), -6500, 6500);
        }
        prevInput = Input;
        Input = i;
    }

    /// <summary>Feeds the controller's motion (Swift <c>feed(DragInput(m), dt:)</c>).</summary>
    public void Feed(PetMotion m, double dt) => Feed(new DragInput(m), dt);

    // ---- events ----

    /// <summary>The pet was flung with v (pt/s, y up).</summary>
    public void OnThrown(VectorD v)
    {
        double sp = double.Hypot(v.Dx, v.Dy);
        Phase = DragPhase.Flying; Flying = true;
        rocket = sp >= DragLogic.RocketSpeed;
        bounces = 0; maxImpact = 0;
        angleW = 0;
        av = Math.Max(av, 0); a = Math.Max(a, 0);
        lastSide = v.Dx >= 0 ? 1 : -1;
        if (DragLogic.LaunchText(sp, rocket) is { } s)
        {
            double side = -lastSide;
            SayHere(s, FX.Cx + side * 108, 66 + (side > 0 ? 0 : 6), force: true);
        }
        ghosts.Clear();
    }

    /// <summary>Speed into the surface (pt/s), normal y up.</summary>
    public void OnBounced(double speed, VectorD n)
    {
        double hit = speed * 2;                                  // px/s
        if (!(speed >= DragLogic.DustSpeed)) return;
        double nx = n.Dx, ny = -n.Dy;                            // y down
        var surface = Math.Abs(n.Dy) > 0.5 ? (n.Dy > 0 ? DragLogic.Surface.Floor : DragLogic.Surface.Ceiling) : DragLogic.Surface.Wall;
        Impact(nx, ny, speed, hit, surface, sticks: false);
        if (surface == DragLogic.Surface.Floor) bounces += 1;
    }

    /// <summary>Hard wall hit: -1 left wall, +1 right wall.</summary>
    public void OnWallSplat(int side)
    {
        double sp = Math.Max(Math.Max(Math.Abs(prevInput.FlightVel.Dx), Math.Abs(Input.FlightVel.Dx)), DragLogic.HardImpact);
        stuckSide = side;
        double nx = -side;
        Phase = DragPhase.StuckWall; stuckT = 0; slideAcc = 0;
        Impact(nx, 0, sp, sp * 2, DragLogic.Surface.Wall, sticks: true);
        angleW = 0;
    }

    /// <summary>Hard ceiling hit.</summary>
    public void OnCeilingBonk()
    {
        double sp = Math.Max(Math.Max(Math.Abs(prevInput.FlightVel.Dy), Math.Abs(Input.FlightVel.Dy)), DragLogic.HardImpact);
        Phase = DragPhase.StuckCeiling; stuckT = 0;
        Impact(0, 1, sp, sp * 2, DragLogic.Surface.Ceiling, sticks: true);
        angleW = 0;
    }

    /// <summary>The flight ended; the get-up (dizzy after a hard hit) plays, then the scene ends.</summary>
    public void OnSettled()
    {
        if (Phase == DragPhase.Held) return;
        Phase = DragPhase.Recover; recoverT = 0;
        recoverDizzy = DragLogic.DizzyAfter(maxImpact);
    }

    void Impact(double nx, double ny, double speed, double hit, DragLogic.Surface surface, bool sticks)
    {
        maxImpact = Math.Max(maxImpact, speed);
        nrm = (nx, ny);
        av = Math.Max(av, Math.Min(9, hit * 0.0075));
        impactT = Clock; impactHit = hit;
        var B = BodyEllipse;
        (double, double) cp = surface switch
        {
            DragLogic.Surface.Floor => (B.Cx, B.FloorY),
            DragLogic.Surface.Ceiling => (B.Cx, B.TopY),
            _ => (B.Cx - nx * B.Rx, B.Cy),
        };
        Dust(cp.Item1, cp.Item2, nx, ny, hit);
        if (speed >= DragLogic.StarburstSpeed) Starburst(cp.Item1, cp.Item2, nx, ny, hit);
        if (DragLogic.ImpactText(speed, surface, sticks, firstRocketBounce: rocket && bounces == 0 && surface == DragLogic.Surface.Floor) is { } s
            && (Clock - lastTextT > 0.3 || hit >= 650))
        {
            // away from the surface, in the top band (never over the face)
            double side = surface == DragLogic.Surface.Wall ? nx : -lastSide;
            SayHere(s, FX.Cx + side * 108, surface == DragLogic.Surface.Ceiling ? 118 : 66, force: false);
        }
    }

    void SayHere(DragLogic.Say s, double x, double y, bool force)
    {
        _ = force;   // unused in the Swift too
        for (int i = 0; i < Texts.Count; i++)
            Texts[i] = Texts[i] with { Dur = Math.Min(Texts[i].Dur, Math.Max(0.05, (T - Texts[i].T0) / 0.8)) };
        double w = s.Text.Length * s.Size * 0.62;
        double hw = w / 2 + 22 + 6;
        Say(T, s.Text, FX.Clamp(x, hw, FX.W - hw), FX.Clamp(y, 40, 200), rot: (rnd.Next() - 0.5) * 0.25, size: s.Size, dur: 0.95);
        lastTextT = Clock;
    }

    void Dust(double x, double y, double nx, double ny, double hit)
    {
        int n = Math.Min(9, 2 + (int)(hit / 140));
        double tx = -ny, ty = nx;
        for (int i = 0; i < n; i++)
        {
            double side = i % 2 == 1 ? 1 : -1, sp = 60 + rnd.Next() * Math.Min(260, hit * 0.3);
            double r = 7 + rnd.Next() * 7;
            // initializer arguments in Swift order: x, y, vx, vy, r, age, life
            double px = x + tx * side * (8 + rnd.Next() * 14);
            double py = y + ty * side * (8 + rnd.Next() * 14);
            double pvx = tx * side * sp + nx * 20 * rnd.Next();
            double pvy = ty * side * sp + ny * (15 + rnd.Next() * 40);
            double life = 0.55 + rnd.Next() * 0.3;
            Particles.Emit(new FXParticle { Kind = FXParticleKind.Dust, X = px, Y = py, Vx = pvx, Vy = pvy, R = r * 0.9, Age = 0, Life = life });
        }
    }

    static readonly FXColor[] StarColors = [new FXColor(0xffe14du), new FXColor(0xff8fc7u), new FXColor(0x7fd0ffu)];
    static readonly FXColor[] SparkColors = [new FXColor(0xfff6c2u), new FXColor(0xffd93du), new FXColor(0xffffffu), new FXColor(0xffb3d9u)];

    void Starburst(double x, double y, double nx, double ny, double hit)
    {
        int n = Math.Min(8, 4 + (int)(hit / 450));
        double @base = Math.Atan2(ny, nx);
        var cols = StarColors;
        for (int i = 0; i < n; i++)
        {
            double an = @base + ((double)i / Math.Max(1, n - 1) - 0.5) * 2.5 + (rnd.Next() - 0.5) * 0.3, sp = 150 + rnd.Next() * 170;
            // Star(...) arguments in Swift order: s, rot, spin draw from rnd
            double ss = 7 + rnd.Next() * 4, rot = rnd.Next() * 6, spin = (rnd.Next() - 0.5) * 14;
            stars.Add(new Star
            {
                X = x + nx * 28, Y = y + ny * 28, Vx = Math.Cos(an) * sp, Vy = Math.Sin(an) * sp - 40, S = ss, Rot = rot,
                Spin = spin, Age = 0, Life = 0.75, Color = cols[i % 3],
            });
        }
        rings.Add(new Ring { X = x, Y = y, Age = 0, Life = 0.35, R0 = 12, Gr = 100, Nx = nx, Ny = ny });
    }

    // ---- step ----

    public override void FixedStep(double dt)
    {
        if (script != null) RunScript(dt);
        var m = Input;
        // impact squash spring
        av += (-450 * a - 18 * av) * dt;
        a = FX.Clamp(a + av * dt, -0.3, 0.45);

        switch (Phase)
        {
            case DragPhase.Held: StepHeld(dt, m); break;
            case DragPhase.Flying: StepFlying(dt, m); break;
            case DragPhase.StuckWall:
            case DragPhase.StuckCeiling: StepStuck(dt, m); break;
            case DragPhase.Recover: StepRecover(dt); break;
        }

        // world: particles and ghosts stay behind while the window flies on
        double wvx = m.FlightVel.Dx * 2, wvy = -m.FlightVel.Dy * 2;
        if (Phase == DragPhase.Flying)
        {
            cum.X += wvx * dt; cum.Y += wvy * dt;
            Particles.Shift(-wvx * dt, -wvy * dt);
            foreach (var st in stars) { st.X -= wvx * dt; st.Y -= wvy * dt; }
        }
        StepParticles(dt);
        DizzyActive = GetEyeKind() == EyeKind.Dizzy;
        BuildDrive(m);
    }

    // ---- held ----

    void StepHeld(double dt, DragInput m)
    {
        if (!(m.Dragging || script != null))
        {
            // never dragged any more but no hand-over event arrived: do not hang around
            heldIdle += dt;
            if (heldIdle > 0.6) finished = true;
            return;
        }
        heldIdle = 0;
        double g = 1800.0, L = PendLength;
        double ka = 1 - Math.Exp(-dt / 0.02);
        axs += (axRaw - axs) * ka; ays += (ayRaw - ays) * ka;
        double f = pend.Rot, geff = Math.Max(g - ays, g * 0.12);
        double acc = (axs * Math.Cos(f) - geff * Math.Sin(f)) / L - 1.3 * pend.W;
        pend.W = FX.Clamp(pend.W + acc * dt, -30, 30);
        pend.Rot += pend.W * dt;
        if (Math.Abs(pend.Rot) > PendLimit) { pend.Rot = pend.Rot > 0 ? PendLimit : -PendLimit; pend.W *= -0.2; }
        tension = (geff * Math.Cos(pend.Rot) + L * pend.W * pend.W) / g;

        var v = m.CursorVel;
        CursorSpeed = double.Hypot(v.Dx, v.Dy);
        if (shakeDet.Feed(Clock, v.Dx, v.Dy)) dizzyUntil = Clock + DragLogic.ShakeDizzyHold;
        // mood with a short debounce (no flicker at the thresholds)
        var want = DragLogic.HeldMoodFor(m.Height, CursorSpeed);
        if (want != moodCand) { moodCand = want; moodCandT = 0; } else moodCandT += dt;
        if (moodCand != mood && moodCandT > 0.12) mood = moodCand;
    }

    // ---- flight ----

    void StepFlying(double dt, DragInput m)
    {
        angle += m.Spin * dt;
        angle -= Math.Round(angle / (2 * Math.PI), MidpointRounding.AwayFromZero) * 2 * Math.PI;
        var v = m.FlightVel;
        double sp = double.Hypot(v.Dx, v.Dy) * 2;
        var B = BodyEllipse;
        if (sp > 650 && bounces == 0)
        {
            sparkAcc += dt;
            while (sparkAcc > 0.026)
            {
                sparkAcc -= 0.026;
                double ux = v.Dx * 2 / sp, uy = -v.Dy * 2 / sp, b = 40 + rnd.Next() * 50, lat = (rnd.Next() - 0.5) * 60;
                var cols = SparkColors;
                var p = new FXParticle
                {
                    Kind = FXParticleKind.Spark, X = B.Cx - ux * (B.Rx + b * 0.5) - uy * lat, Y = B.Cy - uy * (B.Ry * 0.6 + b * 0.5) + ux * lat,
                    Vx = 0, Vy = 0, Life = 0.45,
                };
                p.S = 4 + rnd.Next() * 4 + sp / 600; p.Color = cols[(int)(rnd.Next() * 4) % 4];
                Particles.Emit(p);
                if (rocket)
                {
                    double svx = -ux * 60 + (rnd.Next() - 0.5) * 40, svy = -uy * 60 - 20 + (rnd.Next() - 0.5) * 30, sr = 6 + rnd.Next() * 5;
                    Particles.Emit(new FXParticle { Kind = FXParticleKind.Smoke, X = B.Cx - ux * 66, Y = B.Cy - uy * 66, Vx = svx, Vy = svy, R = sr, Age = 0, Life = 0.7 });
                }
            }
        }
        // afterimages: one sample per frame while fast
        ghostAcc += dt;
        if (ghostAcc >= 1.0 / 60)
        {
            ghostAcc = 0;
            if (bounces == 0 && sp > 700)
                ghosts.Add(new Ghost(cum.X, cum.Y, angle, Math.Max(0, a), FX.Clamp((sp - 500) / 1500, 0.5, 1)));
            else if (ghosts.Count > 0) ghosts.RemoveAt(0);
            while (ghosts.Count > 8) ghosts.RemoveAt(0);
        }
    }

    // ---- stuck ----

    void StepStuck(double dt, DragInput m)
    {
        stuckT += dt;
        angle += (0 - angle) * Math.Min(1, dt * 10);
        a += ((stuckT < 0.4 ? 0.34 : 0.14) - a) * Math.Min(1, dt * 22); av = 0;
        if (Phase == DragPhase.StuckWall && stuckT > 0.4)
        {
            slideAcc += dt;
            if (slideAcc > 0.125)
            {
                slideAcc = 0;
                var B = BodyEllipse;
                Particles.Emit(new FXParticle { Kind = FXParticleKind.Dust, X = B.Cx - nrm.X * B.Rx, Y = B.Cy - B.Ry * 0.2, Vx = nrm.X * 20, Vy = -10, R = 5, Age = 0, Life = 0.4 });
            }
        }
        if (!m.Stuck && (script == null || stuckT > 0.1))
        {
            // peeled off (wall) or fell (ceiling): the flight goes on with its spin
            Phase = DragPhase.Flying; av = 3.2; angleW = 0;
            ghosts.Clear(); bounces = Math.Max(bounces, 1);
        }
    }

    // ---- recover (dizzy get-up) ----

    void StepRecover(double dt)
    {
        recoverT += dt;
        double dur = recoverDizzy ? DragLogic.GetUpDizzy : 0.35;
        double amp = recoverDizzy ? 0.12 * Math.Max(0, 1 - recoverT / dur) : 0;
        double tgt = amp * Math.Sin(recoverT * 6.5);
        angleW += (-70 * (angle - tgt) - 11 * angleW) * dt;
        angle += angleW * dt;
        if (recoverT > dur && Math.Abs(angle) < 0.03 && Math.Abs(angleW) < 0.3 && Math.Abs(a) < 0.03) finished = true;
        if (recoverT > dur + 1.5) finished = true;
    }

    // ---- particles ----

    void StepParticles(double dt)
    {
        foreach (var s in stars)
        {
            s.Age += dt;
            s.Vy += 500 * dt;
            double d = Math.Exp(-1.8 * dt);
            s.Vx *= d; s.Vy *= d;
            s.X += s.Vx * dt; s.Y += s.Vy * dt;
            s.Rot += s.Spin * dt;
            if (s.X < 16 || s.X > FX.W - 16 || s.Y < 16 || s.Y > FX.H - 16) s.Age = s.Life;
        }
        stars.RemoveAll(s => s.Age >= s.Life);
        foreach (var r in rings) r.Age += dt;
        rings.RemoveAll(r => r.Age >= r.Life);
        Particles.Cull(FX.W, FX.H);
    }

    // ---- script (previews) ----

    void RunScript(double dt)
    {
        if (script is not { } sc) return;
        scriptT += dt;
        if (scriptT >= sc.Duration) { finished = true; return; }
        var i = new DragInput();
        if (sc.Cursor is { } cur)
        {
            var (v, h) = cur(scriptT);
            i.Dragging = true; i.CursorVel = v; i.Height = h;
        }
        else
        {
            var s = Array.Find(sc.Segs, q => scriptT >= q.T0 && scriptT < q.T1);
            if (s != null)
            {
                double k = (scriptT - s.T0) / (s.T1 - s.T0);
                i.FlightVel = new VectorD(s.V0.Dx + (s.V1.Dx - s.V0.Dx) * k, s.V0.Dy + (s.V1.Dy - s.V0.Dy) * k);
                i.Spin = s.Spin0 + (s.Spin1 - s.Spin0) * k;
                i.Airborne = s.Airborne; i.Stuck = s.Stuck;
            }
            else if (Phase == DragPhase.Recover)
            {
                i.Airborne = false;
            }
        }
        Feed(i, dt);
        while (scriptNext < sc.Events.Length && scriptT >= sc.Events[scriptNext].T)
        {
            var e = sc.Events[scriptNext].E;
            scriptNext += 1;
            switch (e.Kind)
            {
                case EvKind.Thrown: OnThrown(e.V); break;
                case EvKind.Bounced: OnBounced(e.Speed, e.V); break;
                case EvKind.WallSplat: OnWallSplat(e.Side); break;
                case EvKind.CeilingBonk: OnCeilingBonk(); break;
                case EvKind.Settled: OnSettled(); break;
            }
        }
    }

    // ---- eyes / mood ----

    public enum EyeKind { Normal, Happy, Surprised, Worried, Bonk, Dizzy }

    /// <summary>Swift <c>eyeKind()</c>.</summary>
    public EyeKind GetEyeKind()
    {
        if (Phase == DragPhase.Held)
        {
            if (Clock < dizzyUntil) return EyeKind.Dizzy;
            return mood switch
            {
                DragLogic.HeldMood.Worried => EyeKind.Worried,
                DragLogic.HeldMood.Surprised => EyeKind.Surprised,
                _ => EyeKind.Normal,
            };
        }
        if (Phase == DragPhase.StuckWall || Phase == DragPhase.StuckCeiling) return stuckT < 0.35 ? EyeKind.Bonk : EyeKind.Dizzy;
        if (Phase == DragPhase.Recover) return recoverDizzy && recoverT < DragLogic.GetUpDizzy ? EyeKind.Dizzy : EyeKind.Normal;
        if (Clock - impactT < 0.4 && impactHit >= 700) return EyeKind.Bonk;
        if (Phase == DragPhase.Flying) return rocket && bounces == 0 ? EyeKind.Bonk : (bounces == 0 ? EyeKind.Happy : EyeKind.Surprised);
        return EyeKind.Normal;
    }

    // ---- body drive ----

    void BuildDrive(DragInput m)
    {
        var d = new BodyDrive();
        var e = new ReactionPose();
        var B = BodyEllipse;
        var kind = GetEyeKind();
        switch (kind)
        {
            case EyeKind.Surprised: e = e with { EyeOpen = 1.15 }; break;
            case EyeKind.Worried: e = e with { EyeOpen = 1.1 }; break;
            case EyeKind.Happy: e = e with { HappyEyes = 1, FlipperRaiseL = 0.55, FlipperRaiseR = 0.55 }; break;
        }
        switch (Phase)
        {
            case DragPhase.Held:
            {
                d.PivotUp = HeldPivot;
                double jit = mood == DragLogic.HeldMood.Surprised ? 0.045 * Math.Sin(Clock * 31) : 0;
                d.Rot = pend.Rot + jit + 0.025 * Math.Sin(Clock * 1.7);
                d.Squash = FX.Clamp((tension - 1) * 0.12, -0.04, 0.12);
                double fl = FX.Clamp(axs * 0.00005, -0.3, 0.3);
                e = e with { FeetRotL = fl, FeetRotR = fl * 0.8 };
                break;
            }
            default:
            {
                d.PivotUp = BellyPivot;
                d.Rot = angle;
                if (Phase == DragPhase.Flying)
                {
                    var v = m.FlightVel;
                    double sp = double.Hypot(v.Dx, v.Dy) * 2;
                    if (sp > 20)
                    {
                        double ux = v.Dx * 2 / sp, uy = -v.Dy * 2 / sp;
                        double along = Math.Abs(Math.Sin(angle) * ux - Math.Cos(angle) * uy);          // |body-up . velocity dir|
                        d.Squash += FX.Clamp(sp / 7000, 0, 0.2) * (along * 1.2 - 0.35);
                    }
                }
                // impact squash along the normal (in the body's own axes)
                double ky = Math.Abs(nrm.X * Math.Sin(angle) - nrm.Y * Math.Cos(angle)), kx = Math.Abs(nrm.X * Math.Cos(angle) + nrm.Y * Math.Sin(angle));
                d.Squash += -a * ky * 0.9 + 0.3 * a * kx;
                d.Width = 1 - a * kx * 0.9;
                d.Squash = FX.Clamp(d.Squash, -0.38, 0.38); d.Width = FX.Clamp(d.Width, 0.55, 1.2);
                // keep the pressed side on the surface
                double comp = 0.0;
                if (Math.Abs(nrm.X) > 0.5) comp = Math.Max(0, 1 - d.Width) * B.Rx; else if (nrm.Y > 0.5) comp = Math.Max(0, -d.Squash) * B.Ry * 1.9;
                d.Dx = -nrm.X * comp * (Math.Abs(nrm.Y) < 0.5 ? 1 : 0); d.Dy = -nrm.Y * comp * (nrm.Y > 0.5 ? 1 : 0);
                if (kind == EyeKind.Dizzy) e = e with { EyeOpen = 1 };
                break;
            }
        }
        Drive = d;
        Extras = e;
    }

    // ---- drawing ----

    public override void DrawLayer(CgContext ctx, OverlayLayer layer)
    {
        var m = Input;
        if (layer == OverlayLayer.Behind)
        {
            DrawGhosts(ctx);
            if (Phase == DragPhase.Flying)
                DrawSpeedLines(ctx, m.FlightVel.Dx * 2, -m.FlightVel.Dy * 2, FX.Clamp((double.Hypot(m.FlightVel.Dx, m.FlightVel.Dy) * 2 - 400) / 2200), behindOnly: true);
            if (Phase == DragPhase.Held && mood == DragLogic.HeldMood.Worried)
            {
                double sp = CursorSpeed * 2;
                double dx = -m.CursorVel.Dx * 2;
                double dy = m.CursorVel.Dy * 2;                                   // wind blows against the motion (y down)
                if (sp < 150) dy -= 150;
                DrawSpeedLines(ctx, dx, dy, Math.Max(FX.Clamp(sp / 1100), 0.3), behindOnly: false);
            }
            DrawFlame(ctx);
            if (DizzyActive) DrawDizzyStars(ctx, front: false);
            DrawBurst(ctx, front: false);
        }
        else
        {
            DrawEyes(ctx);
            if (DizzyActive) DrawDizzyStars(ctx, front: true);
            DrawBurst(ctx, front: true);
            if (Phase == DragPhase.Held && mood == DragLogic.HeldMood.Surprised) DrawBang(ctx);
        }
    }

    void DrawGhosts(CgContext ctx)
    {
        if (!(Phase == DragPhase.Flying && ghosts.Count > 0)) return;
        var B = BodyEllipse;
        // the trail is compressed so the oldest ghost sits at most 64 px from the body (the window is small)
        double far = ghosts.Max(g => double.Hypot(cum.X - g.Cx, cum.Y - g.Cy));
        double sc = Math.Min(1, 64 / Math.Max(far, 1));
        for (int i = 0; i < ghosts.Count; i++)
        {
            var g = ghosts[i];
            double k = (double)(i + 1) / ghosts.Count;
            double cx = B.Cx - (cum.X - g.Cx) * sc, cy = B.Cy - (cum.Y - g.Cy) * sc;
            double ex = double.Hypot(B.Rx * Math.Cos(g.Ang), B.Ry * Math.Sin(g.Ang)) + 6, ey = double.Hypot(B.Rx * Math.Sin(g.Ang), B.Ry * Math.Cos(g.Ang)) + 6;
            cx = FX.Clamp(cx, ex, FX.W - ex); cy = FX.Clamp(cy, ey, FX.H - ey);
            ctx.SaveGState(); ctx.TranslateBy(cx, cy); ctx.Rotate(g.Ang);
            ctx.SetAlpha(0.2 * k * g.Alpha);
            Art.Ellipse(ctx, 0, 0, B.Rx * 0.95, B.Ry * 0.97); Art.Fill(ctx, new FXColor(0x2b3350u));
            Art.Ellipse(ctx, 0, B.Ry * 0.12, B.Rx * 0.62, B.Ry * 0.7); Art.Fill(ctx, new FXColor(0xe9eef8u));
            ctx.RestoreGState();
        }
    }

    void DrawSpeedLines(CgContext ctx, double vx, double vy, double I, bool behindOnly)
    {
        if (!(I > 0.02)) return;
        double sp = double.Hypot(vx, vy);
        if (!(sp > 1)) return;
        double ux = vx / sp, uy = vy / sp;
        int n = (int)Math.Round(4 + I * 8, MidpointRounding.AwayFromZero);
        var B = BodyEllipse;
        ctx.SaveGState(); ctx.SetLineCap(LineCap.Round);
        for (int i = 0; i < n; i++)
        {
            double lat = ((i * 0.618) % 1 - 0.5) * 190;
            double k = (Clock * (1.4 + I) + i * 0.37) % 1, al = Math.Sin(k * Math.PI);
            double along = behindOnly ? (40 + k * 160) : (-150 + k * 300);
            double len = 14 + I * 55 * (0.6 + (i * 0.31) % 0.6);
            double cx = B.Cx - ux * along - uy * lat, cy = B.Cy - uy * along + ux * lat;
            if (Math.Pow((cx - B.Cx) / (B.Rx * 0.9), 2) + Math.Pow((cy - B.Cy) / (B.Ry * 0.9), 2) < 1) continue;
            double ex = cx - ux * len * (behindOnly ? 1 : -1), ey = cy - uy * len * (behindOnly ? 1 : -1);
            if (Math.Min(cx, ex) < 10 || Math.Max(cx, ex) > FX.W - 10 || Math.Min(cy, ey) < 10 || Math.Max(cy, ey) > FX.H - 10) continue;
            double la = al * Math.Min(1, I + 0.3);
            ctx.BeginPath(); ctx.Move(cx, cy); ctx.AddLine(ex, ey);
            ctx.SetStrokeColor(new FXColor(0x5a6fb0u, 0.7 * la)); ctx.SetLineWidth(4); ctx.StrokePath();
            ctx.BeginPath(); ctx.Move(cx, cy); ctx.AddLine(ex, ey);
            ctx.SetStrokeColor(FXColor.White.Alpha(0.85 * la)); ctx.SetLineWidth(1.8); ctx.StrokePath();
        }
        ctx.RestoreGState();
    }

    void DrawFlame(CgContext ctx)
    {
        if (!(Phase == DragPhase.Flying && rocket && bounces == 0)) return;
        var v = Input.FlightVel;
        double sp = double.Hypot(v.Dx, v.Dy) * 2;
        if (!(sp > 800)) return;
        var B = BodyEllipse;
        double ux = v.Dx * 2 / sp, uy = -v.Dy * 2 / sp;
        double reach = 1 / Math.Sqrt(Math.Pow(ux / B.Rx, 2) + Math.Pow(uy / B.Ry, 2));      // body radius behind the pet along the flight direction
        double start = reach * 0.8;
        double len = 46 + Math.Sin(Clock * 70) * 9 + sp * 0.02;
        // never longer than the room left in the window
        double ex = B.Cx - ux * (start + len), ey = B.Cy - uy * (start + len);
        if (ex < 12 || ex > FX.W - 12 || ey < 12 || ey > FX.H - 12)
        {
            double kx = ux == 0 ? 1e9 : (ux > 0 ? (B.Cx - ux * start - 12) / (ux * 1) : (FX.W - 12 - (B.Cx - ux * start)) / (-ux));
            double ky = uy == 0 ? 1e9 : (uy > 0 ? (B.Cy - uy * start - 12) / uy : (FX.H - 12 - (B.Cy - uy * start)) / (-uy));
            len = Math.Max(14, Math.Min(Math.Min(len, kx), ky));
        }
        ctx.SaveGState();
        ctx.TranslateBy(B.Cx - ux * start, B.Cy - uy * start); ctx.Rotate(Math.Atan2(uy, ux) + Math.PI);
        ctx.BeginPath(); ctx.Move(0, -17);
        ctx.AddQuadCurve(len, 0, len * 0.5, -19);
        ctx.AddQuadCurve(0, 17, len * 0.5, 19); ctx.ClosePath();
        Art.FillLinear(ctx, [(0, new FXColor(0xfff6c2u)), (0.3, new FXColor(0xffc24du)), (0.7, new FXColor(0xff6a3du)), (1, new FXColor(0xff3c3cu, 0))], new PointD(0, 0), new PointD(len, 0));
        Art.Ellipse(ctx, len * 0.2, 0, len * 0.18, 6); Art.Fill(ctx, FXColor.White.Alpha(0.6));
        ctx.RestoreGState();
    }

    static void StarPath(CgContext ctx, double r)
    {
        ctx.BeginPath();
        for (int i = 0; i < 10; i++)
        {
            double an = -Math.PI / 2 + i * Math.PI / 5, rr = i % 2 == 1 ? r * 0.45 : r;
            double px = Math.Cos(an) * rr, py = Math.Sin(an) * rr;
            if (i == 0) ctx.Move(px, py); else ctx.AddLine(px, py);
        }
        ctx.ClosePath();
    }

    void DrawDizzyStars(CgContext ctx, bool front)
    {
        var c = Anchors.Crown;
        double a0 = Clock * 4.2;
        double cs = Math.Cos(Anchors.Tilt), sn = Math.Sin(Anchors.Tilt);
        for (int i = 0; i < 3; i++)
        {
            double an = a0 + i * 2 * Math.PI / 3;
            if ((Math.Sin(an) > 0) != front) continue;
            double ox = Math.Cos(an) * 52, oy = Math.Sin(an) * 13 - 12;
            double x = c.X + ox * cs - oy * sn, y = c.Y + ox * sn + oy * cs;
            ctx.SaveGState(); ctx.TranslateBy(FX.Clamp(x, 14, FX.W - 14), FX.Clamp(y, 14, FX.H - 14)); ctx.Rotate(Clock * 3 + i);
            StarPath(ctx, 9);
            ctx.SetFillColor(new FXColor(0xffe14du)); ctx.SetStrokeColor(new FXColor(0xe0a600u)); ctx.SetLineWidth(1.8); ctx.SetLineJoin(LineJoin.Round);
            ctx.DrawPath(PathMode.FillStroke);
            ctx.RestoreGState();
        }
    }

    /// <summary>Stars and the shock ring: the part over the body is drawn BEHIND the penguin (so they never cover the face
    /// or body), the part outside it in front.</summary>
    void DrawBurst(CgContext ctx, bool front)
    {
        var B = BodyEllipse;
        if (!front)
        {
            foreach (var r in rings)
            {
                double k = r.Age / r.Life;
                // a ring on the surface: flattened along the normal so it never leaves the window
                double rad = r.R0 + r.Gr * k;
                ctx.SaveGState(); ctx.TranslateBy(r.X, r.Y); ctx.Rotate(Math.Atan2(r.Ny, r.Nx));
                ctx.BeginPath(); Art.Ellipse(ctx, 0, 0, rad * 0.3, rad);
                ctx.SetStrokeColor(FXColor.White.Alpha(0.95 - k)); ctx.SetLineWidth(6 * (1 - k) + 1); ctx.StrokePath();
                ctx.RestoreGState();
            }
        }
        foreach (var s in stars)
        {
            bool inside = Math.Pow((s.X - B.Cx) / (B.Rx * 0.95), 2) + Math.Pow((s.Y - B.Cy) / (B.Ry * 0.95), 2) < 1;
            if (inside == front) continue;
            double k = s.Age / s.Life;
            ctx.SaveGState(); ctx.SetAlpha(1 - FX.Clamp((k - 0.6) / 0.4));
            ctx.TranslateBy(s.X, s.Y); ctx.Rotate(s.Rot);
            StarPath(ctx, s.S);
            ctx.SetFillColor(s.Color); ctx.SetStrokeColor(Art.Ink); ctx.SetLineWidth(1.8); ctx.SetLineJoin(LineJoin.Round);
            ctx.DrawPath(PathMode.FillStroke);
            ctx.RestoreGState();
        }
    }

    /// <summary>Eye overlays that replace the 3D eyes (dizzy spirals, bonk chevrons) and the brows of the moods.</summary>
    void DrawEyes(CgContext ctx)
    {
        var kind = GetEyeKind();
        var eyeWhite = new FXColor(0xf4eee4u);
        switch (kind)
        {
            case EyeKind.Dizzy:
            case EyeKind.Bonk:
                Props.InHeadFrame(ctx, Anchors, () =>
                {
                    ctx.SetLineCap(LineCap.Round); ctx.SetLineJoin(LineJoin.Round);
                    double[] xs = [-40.5, 40.5];
                    for (int i = 0; i < xs.Length; i++)
                    {
                        double x = xs[i];
                        ctx.BeginPath(); Art.Ellipse(ctx, x, 0, 21, 23); Art.Fill(ctx, eyeWhite);
                        ctx.SetStrokeColor(new FXColor(0x1a1a1au));
                        ctx.BeginPath();
                        if (kind == EyeKind.Bonk)
                        {
                            double s = i == 0 ? 1 : -1;
                            ctx.SetLineWidth(5);
                            ctx.Move(x - s * 10, -9); ctx.AddLine(x + s * 8, 1); ctx.AddLine(x - s * 10, 11);
                        }
                        else
                        {
                            ctx.SetLineWidth(2.8);
                            double ph = Clock * 9 * (i == 1 ? -1 : 1);
                            double an = 0.0;
                            bool first = true;
                            while (an <= 2 * Math.PI * 2.4)
                            {
                                double r = 1.5 + an * 1.5, px = x + Math.Cos(an + ph) * r, py = Math.Sin(an + ph) * r;
                                if (first) { ctx.Move(px, py); first = false; } else ctx.AddLine(px, py);
                                an += 0.25;
                            }
                        }
                        ctx.StrokePath();
                    }
                });
                break;
            case EyeKind.Worried:
                Props.WorriedBrows(ctx, Anchors, 1, (Clock * 1.3) % 1);
                break;
            case EyeKind.Surprised:
                Props.InHeadFrame(ctx, Anchors, () =>
                {
                    ctx.SetLineCap(LineCap.Round); ctx.SetStrokeColor(new FXColor(0x1a1a1au)); ctx.SetLineWidth(4);
                    foreach (double x in new[] { -40.5, 40.5 })
                    {
                        ctx.BeginPath(); ctx.AddArc(x, -26, 12, Math.PI * 1.2, Math.PI * 1.8, clockwise: false); ctx.StrokePath();
                    }
                });
                break;
        }
    }

    /// <summary>The yellow "!" next to the head of a pet held low.</summary>
    void DrawBang(CgContext ctx)
    {
        var c = Anchors.Crown;
        double b = Math.Sin(Clock * 9) * 2;
        const double size = 40;
        double w = ctx.MeasureText("!", Art.ComicFont, size);
        ctx.SaveGState();
        ctx.TranslateBy(FX.Clamp(c.X + 70, 20, FX.W - 20), c.Y - 18 + b); ctx.Rotate(0.2);
        // Swift strokes the glyph (line width 8, round joins) and fills it over the stroke. CgContext only fills text:
        // the outline is the glyph in ink at 16 offsets on a circle of half the line width.
        const double half = 4;
        for (int i = 0; i < 16; i++)
        {
            double an = i * Math.PI / 8;
            ctx.FillText("!", Art.ComicFont, size, -w / 2 + Math.Cos(an) * half, 13 + Math.Sin(an) * half, Art.Ink);
        }
        ctx.FillText("!", Art.ComicFont, size, -w / 2, 13, new FXColor(0xffe14du));
        ctx.RestoreGState();
    }
}
