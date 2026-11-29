namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/CoolDropScene.swift.

/// <summary>1) Cool drop: pilot chute -> canopy opens -> sunglasses -> pendulum swing -> flare and collapse on landing.</summary>
public sealed class CoolDropScene : FallScene
{
    public const string SceneId = "cool";
    public override string Id => SceneId;
    public override string Title => "Cool drop";
    public override double Duration => 4.7;
    public override double LandTime => 3.3;
    public override double FallSpeedLimit => 90;

    const double OP = 0.78, LD = 3.3;
    readonly Canopy cn = new();
    readonly Rope[] lines = Enumerable.Range(0, 6).Select(_ => new Rope(6, length: 1)).ToArray();
    double ph, om;
    bool opened, didLand, linesPlaced, whoosh, pinged;
    double vy = 900.0;
    double cx = FX.Cx, cy = 148.0;
    readonly double[] tau = [1, 1, 1, 1, 1, 1];
    const double Lf = 190.0;
    double? sweepT;
    double dxS;

    static double Tumble(double t) => (Math.Sin(t * 7.3) * 6 + Math.Sin(t * 12.7 + 1) * 3) * FX.Seg(t, 0.04, 0.3);

    public override void FixedStep(double dt)
    {
        double t = T, clock = Clock;
        bool air = t < LD;
        vy = t < OP ? 900 - 40 * FX.Seg(t, 0.55, OP) : t < LD - 0.03 ? 160 + 700 * Math.Exp(-(t - OP) * 8.5) : 160 * (1 - FX.Seg(t, LD - 0.03, LD));
        if (t >= LD) vy = 0;
        WorldVel = (0, -vy);
        if (t >= 0.15 && !whoosh) { whoosh = true; Say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6); }
        if (t >= OP && !opened)
        {
            opened = true; Body.St.V += 2.7; om = 0.42; Shake = 3.4; Shk = 10;
            Say(OP + 0.02, "fwump!", 66, 128, rot: -0.1); sweepT = OP + 0.55;
        }
        if (t >= LD && !didLand)
        {
            didLand = true; Touchdown(strength: 3.3);
            Say(LD, "thud!", 62, 436, rot: -0.08, size: 22); om *= 0.3;
        }
        Body.St.Step(dt, target: t < 0.5 ? 0.06 : t < OP ? -0.045 : 0);
        Body.Rot.K = t < OP ? 30 : 40;
        Body.Rot.Step(dt, target: -ph * 0.85, force: t < OP ? Tumble(t) : 0);
        if (Body.HopStep(dt)) BounceDust();
        // swing: real pendulum about the canopy, extra damping on the flare
        const double L = 188.0;
        if (opened && t < LD + 0.9)
        {
            double c = 0.35 + 7 * FX.Seg(t, LD - 0.8, LD) + (t >= LD ? 12 : 0);
            om += (-(1500 / L) * Math.Sin(ph) - c * om + 0.6 * Math.Sin(clock * 1.9)) * dt;
            ph += om * dt;
        }
        else if (t >= LD + 0.9) { ph *= 0.9; om *= 0.9; }
        dxS = opened ? L * Math.Sin(ph) : 0;
        double dyS = opened ? L * (Math.Cos(ph) - 1) : 0;
        Drive = new BodyDrive { Dx = dxS, Dy = dyS + Body.HopY, Rot = Body.Rot.X, PivotUp = FX.Base - 292, Squash = Body.St.X, Scale = 1 };

        // eyes through the brain: worried/wide while falling, happy once the canopy is open
        double eyeOpen = 1, gazeY = 0, happy = 0, raise;
        if (t < OP + 0.25) { eyeOpen = 1.15; gazeY = t < OP ? 0.6 : 0.8; raise = 0.9; }
        else if (t < 1.0) { eyeOpen = 1.1; raise = 0.5; }
        else { happy = 1; raise = 0.35; }
        double feet = 0.5 * FX.Seg(t, OP, OP + 0.3) * (1 - FX.Seg(t, LD - 0.2, LD));
        Extras = new ReactionPose
        {
            EyeOpen = eyeOpen, GazeY = gazeY, HappyEyes = happy, FlipperRaiseL = raise, FlipperRaiseR = raise,
            FeetRotL = feet, FeetRotR = feet,
        };

        if (t > LD + 0.55 && !pinged)
        {
            pinged = true;
            _ = Anchors.Local(-56, -(0.665 * 288) - 16 + 0);   // unused in the Swift too
            Spark(Anchors.EyeLeft.X - 16, Anchors.EyeLeft.Y - 16, 13, life: 0.5, color: FXColor.White);
        }
        // canopy
        double infl = t < OP ? 0 : 0.12 + 0.88 * FX.BackOut(FX.Seg(t, OP, OP + 0.42));
        double br = 1 + 0.045 * Math.Sin((t - OP) * 13) * Math.Exp(-(t - OP) * 2.2);
        double kc = FX.Ease(FX.Seg(t, LD + 0.05, LD + 0.95));
        cx = FX.Cx - 0.1 * dxS + (air ? 0 : 125 * FX.Ease(FX.Seg(t, LD + 0.05, LD + 0.9)));
        cy = (t < OP ? 150 : 108 + 40 * (1 - FX.EaseOut(FX.Seg(t, OP, OP + 0.3)))) + (air ? 0 : (412 - 108) * FX.Ease(FX.Seg(t, LD + 0.05, LD + 0.8)));
        if (t >= OP - 0.02)
        {
            double fl = t < LD ? 10 * Math.Exp(-(t - OP) * 2.5) + 2.5 + Math.Abs(om) * 5 : 2;
            double hc = 55 * infl * br * (1 - kc * 0.92), wd = 92 * infl * br * (1 - kc * 0.5);
            bool pre = t < LD + 0.05;
            cn.Step(dt, t: clock, center: (cx, cy), rot: -ph * 0.3 + 0.05 * Math.Sin(clock * 2.3), width: wd, height: hc, asym: FX.Clamp(om * 0.7, -1, 1),
                    flutter: fl, stiffness: pre ? 420 : 30, gravity: pre ? 0 : 850, floor: pre ? null : 418);
        }
        // six taut lines from skirt points to the shoulder straps (measured shoulder anchors)
        int[] idx = [0, 1, 3, 5, 7, 8];
        for (int i = 0; i < 6; i++)
        {
            var sp = cn.S[idx[i]]; var a = new PointD(sp.X, sp.Y);
            var sh = i < 3 ? Anchors.ShoulderLeft : Anchors.ShoulderRight;
            var b = new PointD(sh.X + (i % 3 - 1) * 5, sh.Y);
            double d = double.Hypot(a.X - b.X, a.Y - b.Y);
            if (!linesPlaced) lines[i].Place(a, b);
            lines[i].Seg = (t < LD ? Math.Min(Lf, d * 1.03 + 4) : Lf) / 5;
            tau[i] = FX.Clamp((d / Lf - 0.9) / 0.1);
            if (opened) lines[i].Step(dt, a: a, b: b, gravity: t < LD ? 250 : 900, damping: 0.95, floor: FX.Base + 6);
        }
        linesPlaced = opened;
    }

    public override void DrawLayer(CgContext ctx, OverlayLayer layer)
    {
        double t = T, clock = Clock;
        double fade = 1 - FX.Seg(t, Duration - 0.55, Duration - 0.1);
        if (layer == OverlayLayer.Behind)
        {
            if (opened)
            {
                cn.Draw(ctx, [new FXColor(0xff5a7au), new FXColor(0xfff6eau)], alpha: fade);
                for (int i = 0; i < lines.Length; i++)
                {
                    lines[i].Draw(ctx, width: 1.2 + 0.5 * tau[i], color: new FXColor(0x372d46u, 0.55 + 0.3 * tau[i]), alpha: (t < OP + 0.4 ? FX.Clamp((t - OP) / 0.1) : 1) * fade);
                }
            }
            return;
        }
        // pilot chute (anticipation): pulled out of the pack, whips up
        if (t > 0.5 && t < OP + 0.28)
        {
            double k = FX.Seg(t, 0.5, 0.74), a = 1 - FX.Seg(t, OP, OP + 0.28);
            double sx = Anchors.Crown.X, sy = Anchors.Crown.Y + 6;
            double px = sx + 7 * Math.Sin(t * 22) * (1 - k * 0.5), py = sy - 72 * FX.EaseOut(k);
            ctx.SaveGState(); ctx.SetAlpha(a);
            ctx.BeginPath(); ctx.Move(sx, sy); ctx.AddQuadCurve(px, py + 6, sx + 10 * Math.Sin(t * 17), (sy + py) / 2);
            Art.Stroke(ctx, new FXColor(0x3c3246u, 0.85), 1.4);
            ctx.TranslateBy(px, py); ctx.Rotate(Math.Sin(t * 20) * 0.2);
            ctx.BeginPath(); ctx.Move(-15, 6); ctx.AddCurve(15, 6, -16, -14, 16, -14);
            ctx.AddQuadCurve(0, 6, 7, 2); ctx.AddQuadCurve(-15, 6, -7, 2); ctx.ClosePath();
            Art.Shadow(ctx, alpha: 0.3, blur: 6, dy: 3);
            Art.FillLinear(ctx, [(0, new FXColor(0xffb52eu)), (0.5, new FXColor(0xffe27au)), (1, new FXColor(0xe08a00u))], new PointD(-14, 0), new PointD(14, 0));
            Art.NoShadow(ctx);
            ctx.RestoreGState();
        }
        if (opened) Props.Harness(ctx, Anchors);
        if (t < OP + 0.25) Props.WorriedBrows(ctx, Anchors, br: t < OP ? 1 : -0.2, sweat: t < OP ? (t * 2.2) % 1 : null);
        if (t > 1.0)
        {
            double gk = FX.Seg(t, 1.0, 1.28);
            Props.Sunglasses(ctx, Anchors, off: (1 - FX.BackOut(gk)) * 70, alpha: FX.EaseOut(gk), sweep: sweepT is { } s0 ? (t - s0) / 0.38 : -9,
                             canopy: cn.Inited ? (t < LD + 0.3 ? 1 : 1 - FX.Seg(t, LD + 0.3, LD + 0.8)) : 0, cdx: -ph * 60, clouds: clock * 60);
        }
        if (t > 1.55 && t < 2.1)
        {
            Art.Sparkle(ctx, Anchors.EyeRight.X + 22, Anchors.EyeRight.Y - 14, 15 * Math.Sin(FX.Seg(t, 1.55, 2.1) * Math.PI));
        }
    }
}
