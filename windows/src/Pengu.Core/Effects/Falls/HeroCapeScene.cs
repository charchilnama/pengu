namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/HeroCapeScene.swift.

/// <summary>4) Hero cape: crouch + launch, banking flight with a 3D verlet cape (normal-shaded), landing with a gust,
/// hero pose, "ta-da!" and a shine on the clasp.</summary>
public sealed class HeroCapeScene : FallScene
{
    public const string SceneId = "cape";
    public override string Id => SceneId;
    public override string Title => "Hero cape";
    public override double Duration => 4.6;
    public override double LandTime => 3.25;
    /// <summary>Glides (holds almost still in the air) while flying; the window sinks at a gentle 60 pt/s.</summary>
    public override double FallSpeedLimit => 60;

    const int NC = 11, NR = 15;
    const double LD = 3.25, TL = 0.42;
    readonly Cloth cloth = new(cols: NC, rows: NR, w0: 110, w1: 200, height: 175);
    bool inited;
    double yF, vyF, fl, vy = 900.0;
    bool launched, didLand, ta;
    double? clasp;
    double? gust;
    readonly PointD[] pins = new PointD[NC];

    public override void FixedStep(double dt)
    {
        double t = T, clock = Clock;
        fl = FX.Ease(FX.Seg(t, TL, TL + 0.55)) * (1 - FX.Ease(FX.Seg(t, 2.75, LD)));
        vy = t < TL ? 900 : t < TL + 0.45 ? 900 * (1 - FX.Ease(FX.Seg(t, TL, TL + 0.45))) : t < LD - 0.3 ? 0 : t < LD ? 170 * FX.Seg(t, LD - 0.3, LD - 0.15) : 0;
        WorldVel = (-900 * fl * (1 + 0.1 * Math.Sin(clock * 7)), -vy);
        if (t >= TL && !launched) { launched = true; Body.St.V += 3.4; Shake = 1.2; Shk = 10; Say(TL, "whoosh!", 72, 70, rot: -0.12); }
        if (t >= LD && !didLand)
        {
            didLand = true; Body.St.X = -0.07; Body.St.V = -3.6; Shake = 5; Shk = 11;
            Particles.Dust(FX.Cx - 60, FX.Base + 3, -1, n: 6, scale: 1.2); Particles.Dust(FX.Cx + 60, FX.Base + 3, 1, n: 6, scale: 1.2);
            Say(LD, "thud!", 62, 436, rot: -0.08, size: 22); gust = LD;
        }
        if (t >= LD + 0.6 && !ta) { ta = true; Say(LD + 0.6, "ta-da!", 300, 92, rot: 0.1, size: 20, dur: 0.9); clasp = LD + 0.65; }
        // flight path and body attitude (banks into the climb / dive, lags behind with a spring)
        double yNew = -34 * fl - 20 * fl * Math.Sin((t - 0.9) * 2.6) + Math.Sin(clock * 3) * 3 * fl;
        double vyRaw = (yNew - yF) / dt;
        vyF += (vyRaw - vyF) * 0.25; yF = yNew;
        double xF = 14 * fl * Math.Sin((t - 0.9) * 2.2);
        double antic = FX.Seg(t, 0.1, 0.2) * (1 - FX.Seg(t, TL - 0.02, TL + 0.06)), hold = t >= LD && t < LD + 0.6 ? 1.0 : 0.0;
        double rT = 1.25 * fl + 0.0016 * vyF * fl - 0.14 * antic + (hold > 0 ? 0.05 : 0);
        Body.Rot.K = t < TL + 0.7 ? 42 : 48;
        Body.Rot.Step(dt, target: rT, force: t < TL ? Math.Sin(clock * 10) * 3 * FX.Seg(t, 0.04, 0.12) * (1 - antic) : 0);
        Body.St.Step(dt, target: t < 0.1 ? 0.05 : antic > 0.3 ? -0.12 : hold > 0 ? -0.17 : fl > 0.5 ? 0.03 : 0);
        _ = Body.HopStep(dt);
        Drive = new BodyDrive { Dx = xF + 36 * fl, Dy = yF + Body.HopY, Rot = Body.Rot.X, PivotUp = 144, Squash = Body.St.X, Scale = 1 - 0.3 * fl };

        double eyeOpen = 1, gazeX = 0, gazeY = 0, happy = 0;
        if (t < 0.12) { eyeOpen = 1.15; gazeY = 0.4; } else if (t < LD) { eyeOpen = 1.0; gazeX = 0.9; } else happy = 1;
        // flippers: arms stretched forward in flight, fists up on the hero pose
        double heroPose = t >= LD ? FX.Seg(t, LD + 0.1, LD + 0.4) * (1 - FX.Seg(t, LD + 1.2, LD + 1.5)) : 0;
        double raise = 0.9 * fl + 0.9 * heroPose;
        Extras = new ReactionPose
        {
            EyeOpen = eyeOpen, GazeX = gazeX, GazeY = gazeY, HappyEyes = happy,
            FlipperRaiseL = raise, FlipperRaiseR = raise, BodyLean = 0,
        };

        // cape: pinned along the shoulders (measured anchors), wind from flight, billow on landing
        var a = Anchors; double upx = Math.Sin(a.Tilt), upy = -Math.Cos(a.Tilt);
        for (int i = 0; i < NC; i++)
        {
            double k = (double)i / (NC - 1);
            pins[i] = new PointD(a.ShoulderLeft.X + (a.ShoulderRight.X - a.ShoulderLeft.X) * k + upx * 14,
                                 a.ShoulderLeft.Y + (a.ShoulderRight.Y - a.ShoulderLeft.Y) * k + upy * 14);
        }
        if (!inited) { inited = true; cloth.Initialise(pins); }
        double gu = gust is { } g0 ? FX.Clamp(1 - (t - g0) / 0.3) : 0;
        var wind = (-1400 * fl - 90 * Math.Sin(clock * 20) * fl, -60 * fl + Math.Sin(clock * 3.1) * 500 * fl - 1700 * gu);
        cloth.K = 0.72 + 0.28 * fl;
        double tb = 1.0 * fl + 0.25 * (t >= LD && t < LD + 0.8 ? 1 : 0) + 0.12;
        for (int s = 0; s < 2; s++) cloth.Step(dt / 2, pins, wind, gravity: fl > 0.2 ? 260 : 1000, turbulence: tb, time: clock, limits: (12, 10, 388, 436));
    }

    public override void DrawLayer(CgContext ctx, OverlayLayer layer)
    {
        double t = T;
        if (layer == OverlayLayer.Behind)
        {
            cloth.Draw(ctx, new FXColor(0xe8365du), sheen: 1);
            return;
        }
        if (t < 0.12) Props.WorriedBrows(ctx, Anchors, br: 1, sweat: (t * 3) % 1);
        else if (t < LD) Props.WorriedBrows(ctx, Anchors, br: -0.9, sweat: null);
        foreach (int i in new[] { 0, NC - 1 })
        {
            var p = pins[i];
            ctx.SaveGState(); ctx.TranslateBy(p.X, p.Y);
            ctx.BeginPath(); Art.Circle(ctx, 0, 0, 6.5);
            Art.FillRadial(ctx, [(0, new FXColor(0xfff1a8u)), (0.55, new FXColor(0xffd93du)), (1, new FXColor(0xc48a00u))], new PointD(-2, -2), 0, 8);
            ctx.BeginPath(); Art.Circle(ctx, 0, 0, 6.5); Art.Stroke(ctx, new FXColor(0x8a6a00u), 1.5);
            ctx.RestoreGState();
        }
        if (clasp is { } c && t >= c && t < c + 0.55)
        {
            double k = (t - c) / 0.55; var p = pins[NC - 1];
            Art.Sparkle(ctx, p.X + 4, p.Y - 2, 17 * Math.Sin(k * Math.PI));
            ctx.SaveGState(); ctx.SetAlpha(Math.Sin(k * Math.PI) * 0.7); ctx.SetLineWidth(2); ctx.SetStrokeColor(new FXColor(1, 1, 1, 1));
            ctx.BeginPath(); ctx.Move(p.X - 26, p.Y - 2); ctx.AddLine(p.X + 34, p.Y - 2);
            ctx.Move(p.X + 4, p.Y - 28); ctx.AddLine(p.X + 4, p.Y + 24); ctx.StrokePath();
            ctx.RestoreGState();
        }
    }
}
