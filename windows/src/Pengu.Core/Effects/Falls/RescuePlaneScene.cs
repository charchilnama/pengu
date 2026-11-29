namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/RescuePlaneScene.swift.

/// <summary>2) Rescue plane: a pilot penguin flies in, a rope with a hook catches a ring on Pengu's head, the plane's
/// acceleration swings it, then it is set down; kiss, hearts and the plane flies off.</summary>
public sealed class RescuePlaneScene : FallScene
{
    public const string SceneId = "plane";
    public override string Id => SceneId;
    public override string Title => "Rescue plane";
    public override double Duration => 5.5;
    public override double LandTime => 4.7;
    /// <summary>Fallback limit only (the carry below steers the real window each frame).</summary>
    public override double FallSpeedLimit => 70;
    public override double MinHeight => 75;

    const double LD = 4.7, TH = 1.75, sc = 0.9;
    readonly Rope rope = new(12, length: 1);
    readonly Rope scarf = new(6, length: 1);
    double ph, om;
    bool hooked, hookDone, rel, rp, w1, kiss2, pop, h1;
    double px = FX.Cx + 340, py = 74.0, vxp, axp;
    PointD H = new(FX.Cx, 100);
    double Lr = 8.0, lift, tilt, wave, wx, wxp, pa;
    double LrRel;
    double vy = 900.0;
    int lastSmoke = -1;

    // ---- carry (the real window follows the scene's own descent profile) ----

    /// <summary>Prototype descent speed (px/s of the virtual world) at timeline t: free tumble, catch, hang, set-down.</summary>
    static double Profile(double t, double TH = 1.75, double LD = 4.7) =>
        t < 0.5 ? 900 : t < TH ? 160 + 740 * Math.Exp(-(t - 0.5) * 3.6) : t < 3.95 ? 160 * (1 - FX.Seg(t, TH, TH + 0.3)) : t < LD ? 130 * FX.Seg(t, 3.95, 4.15) : 0;
    /// <summary>A little residual descent while it hangs (px/s) so the window never freezes in the air.</summary>
    const double HangDrift = 12.0;
    static readonly double CarryTotal = ComputeCarryTotal();
    static double ComputeCarryTotal()
    {
        double a = 0.0, t = 0.0;
        while (t < 4.7) { a += Math.Max(Profile(t), HangDrift) / 240; t += 1.0 / 240; }
        return a;
    }
    /// <summary>Window speed caps (pt/s): fast before the catch (it is falling), gentle once hooked.</summary>
    const double CarryCapFall = 420.0, CarryCapHooked = 200.0;
    double? carry;
    double sunk;

    /// <summary>The window descends WITH the scene: the same fraction of its drop at the same time as the prototype's world
    /// scrolls, so it lands at LandTime for any height. A fall that cannot keep up is caught up smoothly.</summary>
    public override double? LiveFallLimit() => Landed ? null : carry;

    /// <summary>Swift override of configureLive(height:): the plane carries the window itself (no time-scale fitting).</summary>
    public override void ConfigureLive(double h)
    {
        base.ConfigureLive(h);
        TimeScale = 1;
        sunk = 0;
        carry = Math.Min(CarryCapFall, h * 0.9);
    }

    void StepCarry(double dt)
    {
        if (!(Live && !Landed && DropHeight > 0)) return;
        double h = DropHeight, t = T;
        double ideal = h * Math.Max(Profile(t, TH, LD), HangDrift) / CarryTotal * 1.05;
        double catchUp = Math.Max(0, h - sunk) / Math.Max(0.35, LD + 0.25 - t);
        double cap = t < TH + 0.3 ? CarryCapFall : CarryCapHooked;
        double v = Math.Min(cap, Math.Max(ideal, catchUp));
        carry = v;
        sunk += v * dt;
    }

    protected override void Setup()
    {
        scarf.Seg = 8;
        scarf.Place(new PointD(18, -26), new PointD(58, -24));
    }
    static double Tumble(double t) => (Math.Sin(t * 7.3) * 6 + Math.Sin(t * 12.7 + 1) * 3) * FX.Seg(t, 0.04, 0.3);

    public override void FixedStep(double dt)
    {
        double t = T;
        double cx = FX.Cx;
        StepCarry(dt);
        vy = Profile(t, TH, LD);
        double wxT = 210 * FX.Ease(FX.Seg(t, 1.85, 2.8)) * (1 - FX.Ease(FX.Seg(t, 3.7, 4.55)));
        wx = wxT;
        double ax = -(wxT - wxp) / dt; wxp = wxT;
        WorldVel = (wx, -vy);
        // plane path and attitude
        double pxT;
        if (t < 0.35) pxT = cx + 340; else if (t < 4.85) pxT = cx + 340 * (1 - FX.EaseOut(FX.Seg(t, 0.35, 1.4))); else pxT = cx - (cx + 330) * Math.Pow(FX.Seg(t, 4.85, 5.5), 2);
        double vx = (pxT - px) / dt, axpNew = (vx - vxp) / dt; vxp = vx;
        axp += (axpNew - axp) * 0.2; px = pxT;
        py = 72 + 5 * Math.Sin(t * 2.1) + 2 * Math.Sin(t * 5.3) + 9 * FX.Ease(FX.Seg(t, 3.9, 4.7)) - 9 * FX.Ease(FX.Seg(t, 4.7, 4.9)) - 26 * FX.Ease(FX.Seg(t, 4.9, 5.5));
        double wag = t > 0.9 && t < 1.2 ? 0.1 * Math.Sin((t - 0.9) * 30) * Math.Sin(FX.Seg(t, 0.9, 1.2) * Math.PI) : 0;
        double tT = FX.Clamp(axp * 0.00008, -0.14, 0.2) + 0.02 * Math.Sin(t * 2.2) + wag + (t > 4.85 ? 0.14 * FX.Seg(t, 4.85, 5.3) : 0) - 0.04 * (wx / 210);
        tilt += (tT - tilt) * FX.Clamp(dt * 9);
        H = new PointD(px + (6 * Math.Cos(tilt) - 28 * Math.Sin(tilt)) * sc, py + (6 * Math.Sin(tilt) + 28 * Math.Cos(tilt)) * sc);
        pa += dt * 40;
        wave = (t > 0.9 && t < 2.6) || t > 4.7 ? 1 : 0.1;
        // winch: lowers the hook, reels in a little, lowers for the set-down, retracts after release
        lift = 26 * FX.Ease(FX.Seg(t, TH + 0.05, 2.5)) * (1 - FX.Ease(FX.Seg(t, 3.9, LD)));
        double Hy = H.Y, full = 160 - lift - Hy;
        if (t < 1.0) Lr = 8; else if (t < TH) Lr = 8 + (160 - Hy - 8) * FX.EaseOut(FX.Seg(t, 1.0, TH - 0.05)); else if (t < LD) Lr = Math.Max(24, full);
        else
        {
            if (!rel) { rel = true; LrRel = Lr; }
            Lr = LrRel + (14 - LrRel) * FX.Ease(FX.Seg(t, LD + 0.1, LD + 0.55));
        }
        if (t >= TH && !hookDone) { hookDone = true; hooked = true; Body.St.V += 2.3; Shake = 1.8; Shk = 10; om = 0.25; Say(TH, "clink!", cx + 86, 128, rot: 0.1, size: 19, dur: 0.7); }
        if (t >= 0.15 && !w1) { w1 = true; Say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6); }
        if (t >= LD && hooked) { hooked = false; Touchdown(strength: 3.0); Say(LD, "thud!", 62, 436, rot: -0.08, size: 22); om *= 0.2; }
        // pendulum of the hanging penguin (the hook accelerates with the plane)
        if (hooked)
        {
            double L = Lr + 92, c = 0.35 + 6 * FX.Seg(t, 4.2, LD);
            om += (-(1300 / L) * Math.Sin(ph) - (ax / L) * Math.Cos(ph) - c * om) * dt;
            ph += om * dt;
        }
        else { ph *= 0.8; om *= 0.8; }
        Body.St.Step(dt, target: t < 1.2 ? 0.06 : 0);
        Body.Rot.Step(dt, target: hooked ? -ph * 0.8 : 0, force: t < 0.9 ? Tumble(t) : 0);
        if (Body.HopStep(dt)) BounceDust();
        // rope sim
        rope.Seg = Math.Max(2, Lr) / 11 * (hooked ? 1.012 : 1);
        if (!rp) { rope.Place(H, new PointD(H.X, H.Y + 8)); rp = true; }
        var Rg = new PointD(H.X + Lr * Math.Sin(ph), H.Y + Lr * Math.Cos(ph));
        // while hooked the rope ends at the real ring on the head (measured crown anchor)
        var ring = new PointD(Anchors.Crown.X, Anchors.Crown.Y + 3);
        if (t >= TH - 0.2 && t < TH)
        {
            rope.P[11].X += (ring.X - rope.P[11].X) * 0.2; rope.P[11].Y += (ring.Y - rope.P[11].Y) * 0.2;
        }
        rope.Step(dt, a: H, b: hooked ? Rg : null, gravity: hooked ? 500 : 1000, damping: 0.97, wind: wx * 2.4);
        Drive = new BodyDrive { Dx = hooked ? Rg.X - cx : 0, Dy = (hooked ? Rg.Y - 160 : 0) + Body.HopY, Rot = Body.Rot.X, PivotUp = FX.Base - 160, Squash = Body.St.X, Scale = 1 };
        scarf.Step(dt, a: new PointD(18, -26), b: null, gravity: 140, damping: 0.9, wind: 900 + wx * 2 - axp * 1.5);

        double eyeOpen = 1, gazeX = 0, gazeY = 0, happy = 0;
        if (t < 0.95) { eyeOpen = 1.15; gazeY = 0.6; } else if (t < 2.15) { eyeOpen = 1.12; gazeX = -0.2; gazeY = 0.8; } else happy = 1;
        double dang = hooked ? 0.45 : 0;
        double raise = hooked ? 0.25 : 0.1;
        Extras = new ReactionPose
        {
            EyeOpen = eyeOpen, GazeX = gazeX, GazeY = gazeY, HappyEyes = happy,
            FeetRotL = dang, FeetRotR = dang, FlipperRaiseL = raise, FlipperRaiseR = raise,
        };
        Wash = (px - 54, py, 140, 10, px < FX.W + 80 && px > -80 ? 1 : 0);
        int sm = (int)(t * 14);
        if (t > 0.4 && t < 5.4 && sm != lastSmoke) Particles.Emit(new FXParticle { Kind = FXParticleKind.Smoke, X = px + 92 * sc, Y = py + 3, Vx = 50 + wx * 0.3, Vy = -5, R = 4, Life = 0.9 });
        lastSmoke = sm;
        if (t >= 4.95 && !kiss2)
        {
            kiss2 = true;
            Particles.Emit(new FXParticle { Kind = FXParticleKind.Kiss, Life = 0.55, X0 = px - 17 * sc, Y0 = py - 14 * sc, X1 = cx - 92, Y1 = 176 });
        }
        if (kiss2 && !pop && t >= 4.95 + 0.55)
        {
            pop = true;
            for (int i = 0; i < 3; i++) Particles.Emit(new FXParticle { Kind = FXParticleKind.Heart, X = cx - 92 + (i - 1) * 14, Y = 170, Vx = (i - 1) * 26, Vy = -48 - i * 8, S = 8 - i, Life = 0.7, Color = new FXColor(0xff5a8au) });
        }
        if (t >= LD + 0.08 && !h1)
        {
            h1 = true;
            (double, double, uint)[] hs = [(-72.0, 150.0, 0xff5a8au), (74, 140, 0xff7aa8u), (2, 112, 0xff5a8au)];
            for (int i = 0; i < hs.Length; i++)
            {
                var p = hs[i];
                Particles.Emit(new FXParticle { Kind = FXParticleKind.Heart, X = cx + p.Item1, Y = p.Item2, Vx = (i - 1) * 10, Vy = -40, S = 9 - i, Life = 0.95, Color = new FXColor(p.Item3) });
            }
        }
    }

    public override void DrawLayer(CgContext ctx, OverlayLayer layer)
    {
        if (layer != OverlayLayer.Front) return;
        double t = T, clock = Clock;
        bool vis = px > -130 && px < FX.W + 150;
        double bl = (t * 1000) % 1900 < 130 || (t * 1000 + 700) % 3100 < 120 ? 1.0 : 0.0;
        double lookP = t > 1.2 && t < 4.8 ? 1.0 : 0.0;
        Props.Harness(ctx, Anchors);
        if (hooked || (t >= TH - 0.05 && t < LD + 0.2))
        {
            ctx.BeginPath(); Art.Circle(ctx, Anchors.Crown.X, Anchors.Crown.Y + 3, 7); Art.Stroke(ctx, new FXColor(0xd8453bu), 4);
        }
        if (t < 2.15) Props.WorriedBrows(ctx, Anchors, br: t < 0.95 ? 1 : -0.1, sweat: t < 0.95 ? (t * 2.2) % 1 : null);
        if (t >= 1.0 && vis)
        {
            var p = rope.P; VNode q = p[10], e = p[11];
            rope.Draw(ctx, width: 3, color: new FXColor(0xa8793au));
            PlaneArt.Hook(ctx, at: new PointD(e.X, e.Y), angle: Math.Atan2(-(e.X - q.X), e.Y - q.Y));
        }
        if (vis)
        {
            var P = new PlaneState { X = px, Y = py, Tilt = tilt, Scale = sc, T = clock };
            P.Wave = wave; P.Look = lookP; P.Blink = bl;
            P.Kiss = t > 4.82 && t < 5.1 ? Math.Sin(FX.Seg(t, 4.82, 5.1) * Math.PI) : 0;
            P.Wink = t > 5.0 && t < 5.25;
            P.Scarf = (VNode[])scarf.P.Clone();
            P.BowK = Math.Sin(clock * 16) * (0.4 + Math.Abs(wx) / 300);
            P.PropA = pa;
            PlaneArt.Draw(ctx, P);
        }
    }
}
