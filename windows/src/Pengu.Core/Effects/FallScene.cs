namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/FallScene.swift (base of the fall scenes and of DragThrowScene).
// Swift "class var" identity/tuning values are virtual instance properties here; the director makes an instance to
// read them (they never depend on state).

/// <summary>Penguin body motion state shared by the scenes (squash spring, tilt spring, hop), as in the prototype's mkBody.</summary>
public sealed class FallBody
{
    public Spring St = new(380, 13);
    public Spring Rot = new(40, 5);
    public double HopY, HopV;
    public bool HopOn;

    /// <summary>Returns true on the frame the hop bounces off the ground (caller emits dust).</summary>
    public bool HopStep(double dt)
    {
        if (!HopOn) return false;
        HopV += 1750 * dt; HopY += HopV * dt;
        if (HopY >= 0)
        {
            HopY = 0;
            if (HopV > 70) { HopV = -HopV * 0.22; return true; }
            HopV = 0; HopOn = false;
        }
        return false;
    }
}

/// <summary>How the penguin is moved by a scene this frame (prototype px, y down, rotation + = clockwise on screen).</summary>
public struct BodyDrive
{
    public double Dx, Dy, Rot;
    /// <summary>Rotation pivot, px above the feet (the prototype pivots about the belly or the hanging point).</summary>
    public double PivotUp = 136.0;
    public double Squash;
    public double Scale = 1.0;
    /// <summary>Horizontal flattening in the body's own frame (1 = none).</summary>
    public double Width = 1.0;
    public BodyDrive() { }
}

/// <summary>Base class of the fall scenes. A scene is a timeline <see cref="T"/> plus 60 Hz physics. The penguin's body
/// and eyes go through the brain (<see cref="Pose"/>); everything else is drawn by the overlay. Subclasses override
/// <see cref="FixedStep"/> and <see cref="DrawLayer"/>.</summary>
public class FallScene : IOverlayEffect
{
    // identity / tuning (override in subclasses; Swift class vars)
    public virtual string Id => "";
    public virtual string Title => "";
    public virtual double Duration => 4;
    /// <summary>Time at which the penguin touches down in the prototype.</summary>
    public virtual double LandTime => 3;
    /// <summary>Downward speed clamp of the real window while this scene plays (pt/s).</summary>
    public virtual double FallSpeedLimit => 90;
    /// <summary>Minimum drop height (pt) for the scene to be picked.</summary>
    public virtual double MinHeight => 55;

    /// <summary>Feel constants of how a scene is fitted to a real fall.</summary>
    public static class Tuning
    {
        /// <summary>A short live fall plays the timeline up to this many times faster (intro compressed).</summary>
        public const double MaxTimeScale = 2.0;
    }

    /// <summary>Swift <c>class func fallLimit(forHeight:)</c>: downward speed clamp (pt/s) for a live fall from <paramref name="h"/>.
    /// Normally FallSpeedLimit; for a short fall lowered just enough that the fall lasts LandTime / MaxTimeScale.</summary>
    public virtual double FallLimit(double h) => FallLimitFor(LandTime, FallSpeedLimit, h);

    public static double FallLimitFor(double landTime, double fallSpeedLimit, double h)
    {
        double @base = fallSpeedLimit;
        if (!(landTime > 0 && h > 0)) return @base;
        double minFall = landTime / Tuning.MaxTimeScale;
        return Math.Min(@base, Math.Max(8, h / minFall));
    }

    // timeline
    public double T { get; private set; }
    /// <summary>Always advances (T freezes while a live fall is still in the air); used for cosmetic oscillators.</summary>
    public double Clock { get; private set; }
    /// <summary>True when the real window is falling: the scene waits in the air for <see cref="WindowLanded"/>.</summary>
    public bool Live;
    public bool Landed { get; private set; }
    /// <summary>Drop height of a live fall (design pt).</summary>
    public double DropHeight { get; private set; }
    public double TimeScale = 1.0;
    double accum;
    public const double Dt = 1.0 / 60;

    // shared state
    public FallBody Body = new();
    public FXParticles Particles = new();
    public List<ComicText> Texts = [];
    public double Shake, Shk = 11.0;
    public PenguinAnchors Anchors = new();
    public BodyDrive Drive = new();
    /// <summary>Pose channels for the brain (squash/tilt/root offset, eyes, flippers...).</summary>
    public ReactionPose Pose = new();
    /// <summary>Virtual world velocity in px/s (prototype's wv): the world streams past while the window falls.</summary>
    public (double X, double Y) WorldVel;
    (double X, double Y) worldAcc;
    /// <summary>Downwash: air pushed away from a point (hat, plane).</summary>
    public (double X, double Y, double Vx, double Vy, double Amp)? Wash;
    /// <summary>Scenes only report the lift for tests (the ground shadow is the renderer's).</summary>
    public double Hover;

    /// <summary>Virtual: DragThrowScene overrides it (Swift <c>override var isFinished</c>).</summary>
    public virtual bool IsFinished => T >= Duration && !(Live && !Landed);

    public FallScene() { Setup(); }
    /// <summary>Called once from the constructor (derived field initializers have already run).</summary>
    protected virtual void Setup() { }

    // ---- control ----

    /// <summary>A live fall from <paramref name="h"/> (design pt) starts: short falls play the timeline faster (up to
    /// MaxTimeScale) so the intro is compressed instead of skipped.</summary>
    public virtual void ConfigureLive(double h)   // virtual: RescuePlaneScene overrides it (as in Swift)
    {
        DropHeight = h;
        double fall = h / Math.Max(1, FallLimit(h));
        TimeScale = LandTime > 0 ? Math.Min(Math.Max(LandTime / fall, 1), Tuning.MaxTimeScale) : 1;
    }

    /// <summary>Per-frame override of the window's fall speed limit (a "carry"); null = the static FallLimit(DropHeight).</summary>
    public virtual double? LiveFallLimit() => null;
    /// <summary>What the brain hands to the controller each frame while this live scene is in the air.</summary>
    public double WindowFallLimit() => LiveFallLimit() ?? FallLimit(DropHeight);

    /// <summary>The real window touched the floor: jump the timeline to the landing.</summary>
    public virtual void WindowLanded()
    {
        if (Landed) return;
        Landed = true;
        TimeScale = 1;
        if (Live) T = Math.Max(T, LandTime);
    }

    /// <summary>For previews and tests: pretend the window has landed (timeline runs by itself).</summary>
    public void PreviewMode() => Live = false;

    // ---- IOverlayEffect ----

    public virtual void Update(double dt, PenguinAnchors a)
    {
        Anchors = a;
        accum += Math.Min(dt, 0.1) * (Live && !Landed ? TimeScale : 1);
        int n = 0;
        while (accum >= Dt && n < 12)
        {
            accum -= Dt; n++;
            double lim = LandTime - 0.02;
            if (Live && !Landed && T + Dt >= lim) { /* wait in the air */ } else T += Dt;
            Clock += Dt;
            FixedStep(Dt);
            worldAcc.X += WorldVel.X * Dt; worldAcc.Y += WorldVel.Y * Dt;
            Particles.Step(Dt);
            Texts.RemoveAll(tx => tx.T0 + tx.Dur < T - 0.01);
            Shake *= Math.Exp(-Dt * Shk);
        }
        BuildPose();
    }

    public virtual void FixedStep(double dt) { }
    /// <summary>Draw this scene's props. Behind is under the penguin, Front above it.</summary>
    public virtual void DrawLayer(CgContext ctx, OverlayLayer layer) { }

    public virtual void Draw(CgContext ctx, SizeD size, PenguinAnchors a, OverlayLayer layer)
    {
        Anchors = a;
        ctx.SaveGState();
        if (layer == OverlayLayer.Behind) DrawWorldBack(ctx);
        DrawLayer(ctx, layer);
        if (layer == OverlayLayer.Front)
        {
            DrawNear(ctx, 1);
            Particles.Draw(ctx);
            foreach (var tx in Texts) Art.ComicText(ctx, tx.Text, tx.X, tx.Y, tx.Rot, tx.Size, (T - tx.T0) / tx.Dur);
        }
        ctx.RestoreGState();
    }

    // ---- helpers for subclasses ----

    public void Say(double t0, string text, double x, double y, double rot = -0.08, double size = 20, double dur = 0.85) =>
        Texts.Add(new ComicText(t0, text, x, y, rot, size, dur));

    public void Touchdown(double strength)
    {
        Body.St.X = -0.04; Body.St.V = -strength; Body.HopV = -190; Body.HopOn = true;
        Shake = Math.Max(Shake, 4); Shk = 12;
        Particles.Dust(FX.Cx - 52, FX.Base + 3, -1, n: 5); Particles.Dust(FX.Cx + 52, FX.Base + 3, 1, n: 5);
    }

    public void BounceDust()
    {
        Particles.Dust(FX.Cx - 52, FX.Base + 3, -1, n: 3, scale: 0.8);
        Particles.Dust(FX.Cx + 52, FX.Base + 3, 1, n: 3, scale: 0.8);
        Body.St.V -= 1.1;
    }

    public void Spark(double x, double y, double s, double life, double vx = 0, double vy = 0, FXColor? color = null) =>
        Particles.Emit(new FXParticle { Kind = FXParticleKind.Spark, X = x, Y = y, Vx = vx, Vy = vy, S = s, Life = life, Color = color ?? new FXColor(0xfff3b0u) });

    // ---- body pose ----

    /// <summary>Eye and flipper channels set by subclasses before BuildPose (eyes: wide/happy, flippers, feet).</summary>
    public ReactionPose Extras = new();

    /// <summary>Points per model unit at the penguin (measured from the camera).</summary>
    public const double PtPerUnit = 47.0;

    public void BuildPose()
    {
        var d = Drive;
        double h = d.PivotUp / 2;                    // pt above the feet
        double th = -d.Rot;                          // root roll: + = counter-clockwise
        double rx = -h * Math.Sin(th), ry = h * Math.Cos(th);
        double s = d.Scale;
        double ox = d.Dx / 2 + h * 0 - s * rx, oy = -d.Dy / 2 + h - s * ry;
        double sx = Shake * Math.Sin(Clock * 93) / 2, sy = Shake * Math.Cos(Clock * 71) / 2;
        Pose = Extras with
        {
            RootRoll = th,
            RootX = (ox + sx) / PtPerUnit,
            RootY = (oy + sy) / PtPerUnit,
            RootScale = s,
            RootWidth = d.Width,
            Squash = d.Squash,
        };
    }

    // ---- world (parallax clouds, speed streaks, leaves/feathers) ----

    readonly record struct Cloud(double X, double Y, double S);
    readonly record struct NearItem(int K, double X, double Y, double S, double R, double Vr, int Z, double Sw);
    readonly record struct Streak(double X, double Y, double L, double A);

    static readonly (Cloud[] Far, NearItem[] Near, Streak[] Streaks) Layers = MakeLayers();
    static (Cloud[], NearItem[], Streak[]) MakeLayers()
    {
        var r = new FXRandom(11);
        var far = Enumerable.Range(0, 7).Select(_ => new Cloud(r.Next() * FX.W, r.Next() * (FX.H + 200), 0.55 + r.Next() * 0.5)).ToArray();
        int[] kinds = [0, 1, 2, 2, 1];
        var near = Enumerable.Range(0, 18).Select(i =>
        {
            // Swift evaluates the initializer arguments left to right: x, y, s, r, vr, (z), sw.
            double x = r.Next() * FX.W, y = r.Next() * FX.H, s = 0.7 + r.Next() * 0.6, rr = r.Next() * 6, vr = (r.Next() - 0.5) * 3;
            int z = i % 3 == 0 ? 1 : 0;
            double sw = r.Next() * 6;
            return new NearItem(kinds[i % 5], x, y, s, rr, vr, z, sw);
        }).ToArray();
        var st = Enumerable.Range(0, 16).Select(_ => new Streak(r.Next() * FX.W, r.Next() * FX.H, 0.5 + r.Next() * 0.9, 0.4 + r.Next() * 0.6)).ToArray();
        return (far, near, st);
    }

    (double, double) WashOff(double x, double y, double k)
    {
        if (Wash is not { } w || !(w.Amp > 0)) return (0, 0);
        double dx = x - w.X, dy = y - w.Y, d0 = Math.Sqrt(dx * dx + dy * dy), d = d0 == 0 ? 1 : d0;
        double g = Math.Exp(-d * d / (2 * 75 * 75)) * w.Amp * k;
        return ((dx / d * 30 + w.Vx * 0.25) * g, (dy / d * 30 + w.Vy * 0.25) * g);
    }

    /// <summary>Swift ((v % m) + m) % m with truncatingRemainder (C# % on doubles is the same truncating remainder).</summary>
    static double Wrap(double v, double m) => ((v % m) + m) % m;

    /// <summary>Parallax clouds/leaves/streaks on or off (measurement tools switch them off).</summary>
    public static bool WorldEnabled = true;

    void DrawWorldBack(CgContext ctx)
    {
        if (!WorldEnabled) return;
        double sp = Math.Sqrt(WorldVel.X * WorldVel.X + WorldVel.Y * WorldVel.Y);
        if (sp < 3) return;
        double ux = WorldVel.X / sp, uy = WorldVel.Y / sp;
        double al = 0.35 + 0.65 * FX.Clamp(sp / 260);
        (double, double, double)[] puffs = [(0.0, 0.0, 34.0), (30, -8, 26), (-30, -4, 24), (58, 6, 20), (-58, 8, 18), (8, 10, 28)];
        foreach (var c in Layers.Far)
        {
            double x = Wrap(c.X + worldAcc.X * 0.5, FX.W + 260) - 130, y = Wrap(c.Y + worldAcc.Y * 0.5, FX.H + 240) - 120;
            var wo = WashOff(x, y, 0.6);
            foreach (var p in puffs)
            {
                double r = p.Item3 * c.S, X = x + wo.Item1 + p.Item1 * c.S, Y = y + wo.Item2 + p.Item2 * c.S;
                Art.Circle(ctx, X, Y, r);
                Art.FillRadial(ctx, [(0, FXColor.White.Alpha(0.7 * al * 0.55)), (0.6, new FXColor(0xfafaffu, 0.4 * al * 0.55)), (1, FXColor.White.Alpha(0))], new PointD(X, Y - r * 0.2), 0, r);
            }
        }
        double a2 = FX.Clamp(sp / 260);
        ctx.SetLineCap(LineCap.Round);
        foreach (var s in Layers.Streaks)
        {
            double x = Wrap(s.X + worldAcc.X, FX.W), y = Wrap(s.Y + worldAcc.Y, FX.H);
            double len = FX.Clamp(sp * 0.07, 6, 95) * s.L;
            ctx.BeginPath(); ctx.Move(x, y); ctx.AddLine(x - ux * len, y - uy * len);
            ctx.SetLineWidth(2.2);
            ctx.SaveGState(); ctx.ReplacePathWithStrokedPath(); ctx.Clip();
            ctx.DrawLinearGradient([(0, FXColor.White.Alpha(0.7 * a2 * s.A)), (1, FXColor.White.Alpha(0))], new PointD(x, y), new PointD(x - ux * len, y - uy * len));
            ctx.RestoreGState();
        }
        DrawNear(ctx, 0);
    }

    void DrawNear(CgContext ctx, int z)
    {
        if (!WorldEnabled) return;
        double sp = Math.Sqrt(WorldVel.X * WorldVel.X + WorldVel.Y * WorldVel.Y);
        if (sp < 3) return;
        double a = FX.Clamp(sp / 220);
        foreach (var n in Layers.Near)
        {
            if (n.Z != z) continue;
            const double f = 1.25;
            double x = Wrap(n.X + worldAcc.X * f + Math.Sin(Clock * 1.7 + n.Sw) * 8, FX.W + 120) - 60;
            double y = Wrap(n.Y + worldAcc.Y * f, FX.H + 120) - 60;
            var wo = WashOff(x, y, 1.1);
            double al = a * (z == 1 ? 0.85 : 0.75);
            if (z == 1)
            {
                double ddx = Math.Max(0, Math.Abs(x - FX.Cx) - 105), ddy = Math.Max(0, Math.Abs(y - 262) - 85);
                al *= FX.Clamp(Math.Sqrt(ddx * ddx + ddy * ddy) / 30);
            }
            if (al < 0.02) continue;
            ctx.SaveGState(); ctx.SetAlpha(al); ctx.TranslateBy(x + wo.Item1, y + wo.Item2);
            double ang = Math.Atan2(WorldVel.Y, WorldVel.X) + Math.PI;
            switch (n.K)
            {
                case 2: // puff
                    ctx.Rotate(ang); double L = 1 + FX.Clamp(sp / 900) * 1.1; ctx.ScaleBy(L, 1);
                    foreach (var p in new (double, double, double)[] { (0.0, 0.0, 13.0), (11, -3, 10), (-11, -2, 9) })
                    {
                        double r = p.Item3 * n.S;
                        Art.Circle(ctx, p.Item1 * n.S, p.Item2 * n.S, r);
                        Art.FillRadial(ctx, [(0, FXColor.White.Alpha(0.95)), (1, FXColor.White.Alpha(0))], new PointD(p.Item1 * n.S, p.Item2 * n.S), 0, r);
                    }
                    break;
                case 0: // leaf
                    ctx.Rotate(n.R + Clock * n.Vr * 2); ctx.ScaleBy(n.S, n.S * (0.55 + 0.45 * Math.Cos(Clock * 3 + n.Sw)));
                    ctx.BeginPath(); ctx.Move(-10, 0); ctx.AddQuadCurve(10, 0, 0, -8);
                    ctx.AddQuadCurve(-10, 0, 0, 8);
                    Art.FillLinear(ctx, [(0, new FXColor(0x7bc96au)), (1, new FXColor(0x3f9a4eu))], new PointD(-9, 0), new PointD(9, 0));
                    ctx.BeginPath(); ctx.Move(-10, 0); ctx.AddLine(10, 0); Art.Stroke(ctx, new FXColor(0x2d7a3cu), 1);
                    break;
                default: // feather
                    ctx.Rotate(n.R + Math.Sin(Clock * 2 + n.Sw) * 0.7); ctx.ScaleBy(n.S, n.S);
                    ctx.BeginPath(); ctx.Move(-12, 2); ctx.AddQuadCurve(12, -1, -2, -9);
                    ctx.AddQuadCurve(-12, 2, 2, 3);
                    ctx.SetFillColor(FXColor.White); ctx.SetStrokeColor(new FXColor(0x7882a0u, 0.7)); ctx.SetLineWidth(1); ctx.DrawPath(PathMode.FillStroke);
                    ctx.BeginPath(); ctx.Move(-13, 3); ctx.AddLine(10, -1); ctx.StrokePath();
                    break;
            }
            ctx.RestoreGState();
        }
    }
}
