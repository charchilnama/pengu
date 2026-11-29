namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/PropellerHatScene.swift.

/// <summary>3) Propeller hat: sparkles gather, the hat drops on with a bounce, the rotor spools up and slows the fall
/// (downwash streaks stay outside the face), then the hat pops off as a projectile and bounces on the floor.</summary>
public sealed class PropellerHatScene : FallScene
{
    public const string SceneId = "hat";
    public override string Id => SceneId;
    public override string Title => "Propeller hat";
    public override double Duration => 4.4;
    public override double LandTime => 3.0;
    public override double FallSpeedLimit => 110;

    enum HatState { Wait, Fall, Worn, Fly, Rest }
    const double LD = 3.0, TP = 3.2;
    HatState st = HatState.Wait;
    double hx = FX.Cx, hy = 66.0, hvx, hvy, hrot, hom, hang, hsc, hrom;
    readonly Spring ht = new(110, 6), off = new(520, 22), wb = new(320, 3.4);
    bool didLand, w1, w2;
    double spool, spoolDown = 1.0;
    double vy = 900.0;
    static double Tumble(double t) => (Math.Sin(t * 7.3) * 6 + Math.Sin(t * 12.7 + 1) * 3) * FX.Seg(t, 0.04, 0.3);

    public override void FixedStep(double dt)
    {
        double t = T, clock = Clock;
        double cx = FX.Cx;
        if (t >= 0.15 && !w1) { w1 = true; Say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6); }
        // anticipation: sparkles gather where the hat will appear
        if (t >= 0.28 && t < 0.5 && (int)(t * 60 + 0.5) % 4 == 0)
        {
            double a = Particles.Rng.Next() * 6.28;
            Spark(cx + Math.Cos(a) * 54, 64 + Math.Sin(a) * 40, 6, vx: -Math.Cos(a) * 190, vy: -Math.Sin(a) * 190, life: 0.26);
        }
        if (t >= 0.5 && st == HatState.Wait)
        {
            st = HatState.Fall; hx = cx; hy = 64; hvy = 0;
            Particles.Emit(new FXParticle { Kind = FXParticleKind.Smoke, X = cx, Y = 64, R = 14, Life = 0.5 });
            for (int i = 0; i < 6; i++) { double a = i * 1.05; Spark(cx + Math.Cos(a) * 30, 64 + Math.Sin(a) * 22, 7, vx: Math.Cos(a) * 90, vy: Math.Sin(a) * 90, life: 0.45); }
        }
        var headP = new PointD(Anchors.Crown.X, Anchors.Crown.Y);
        if (st == HatState.Fall || st == HatState.Worn) hsc = Math.Min(1, hsc + dt * 9);
        if (st == HatState.Fall)
        {
            hvy += 2700 * dt; hy += hvy * dt;
            double ty = headP.Y + 6;
            if (hy >= ty)
            {
                hy = ty;
                if (hvy > 200)
                {
                    st = HatState.Worn; hvy = 0; off.X = -9; off.V = -60; ht.V += 2.2;
                    Body.St.X = -0.05; Body.St.V = -2.0; Body.Rot.V += 0.9; Shake = 1.4; Shk = 14;
                    Say(t, "plop!", cx + 88, 100, rot: 0.1, size: 19, dur: 0.7);
                }
            }
        }
        spool = FX.Ease(FX.Seg(t, 0.95, 1.75));
        spoolDown = t < LD ? 1 : 1 - FX.Seg(t, LD, LD + 0.45);
        double target = 44 * spool * spoolDown, dom = (target - hom) * FX.Clamp(dt * 7);
        hom += dom; hang += hom * dt;
        double dacc = dom / dt;
        if (t >= 1.0 && !w2) { w2 = true; Say(1.0, "whirrr", 60, 128, rot: -0.1, size: 19, dur: 0.75); }
        if (t >= LD && !didLand) { didLand = true; Touchdown(strength: 3.0); off.V += -80; }
        if (t >= TP && st == HatState.Worn)
        {
            st = HatState.Fly; hvx = 70; hvy = -380; hrom = 7.7; Shake = 1; Shk = 14; Body.St.V -= 1.0; Body.Rot.V -= 0.5;
            Say(TP, "pop!", cx - 86, 120, rot: -0.12, size: 20, dur: 0.6);
            Particles.Emit(new FXParticle { Kind = FXParticleKind.Smoke, X = headP.X, Y = headP.Y, Vy = -10, R = 10, Life = 0.4 });
            for (int i = 0; i < 5; i++) Spark(headP.X + (i - 2) * 14, headP.Y - 6, 6, vx: (i - 2) * 40, vy: -60, life: 0.4);
        }
        vy = t < 0.76 ? 900 : t < LD - 0.03 ? 170 + 730 * Math.Exp(-(t - 0.76) * 5.5) : 170 * (1 - FX.Seg(t, LD - 0.03, LD));
        if (t >= LD) vy = 0;
        WorldVel = (0, -vy);
        bool worn = st == HatState.Worn;
        double wob = worn ? 0.03 * Math.Sin(clock * 5.5) * spool : 0;
        Body.St.Step(dt, target: t < 0.5 ? 0.06 : (worn && t < LD) ? 0.04 * spool : 0);
        Body.Rot.Step(dt, target: wob, force: (t < 0.76 ? Tumble(t) : 0) + (worn ? -0.015 * dacc : 0));
        if (Body.HopStep(dt)) BounceDust();
        Drive = new BodyDrive { Dx = 0, Dy = Body.HopY, Rot = Body.Rot.X, PivotUp = 144, Squash = Body.St.X, Scale = 1 };

        double eyeOpen = 1, gazeY = 0, happy = 0, raise = 0;
        if (t < 0.76) { eyeOpen = 1.15; gazeY = 0.8; raise = 0.8; }
        else if (t < 1.0) { eyeOpen = 1.1; gazeY = 0.9; }
        else happy = 1;
        double feet = worn ? 0.4 : 0;
        Extras = new ReactionPose
        {
            EyeOpen = eyeOpen, GazeY = gazeY, HappyEyes = happy, FlipperRaiseL = raise, FlipperRaiseR = raise,
            FeetRotL = feet, FeetRotR = feet,
        };
        if (worn)
        {
            off.Step(dt, target: 0);
            ht.Step(dt, target: 0, force: 2.2 * Math.Sin(clock * 8.1) * spool);
            wb.Step(dt, target: 0, force: 16 * Math.Sin(clock * 13) * spool * (t < LD ? 1 : 0));
            hx = headP.X; hy = headP.Y + 6 + off.X; hrot = Anchors.Tilt + ht.X;
        }
        if (st == HatState.Fly)
        {
            hvy += 1700 * dt; hx += hvx * dt; hy += hvy * dt; hrot += hrom * dt;
            const double gy = FX.Base - 4;
            if (hy >= gy)
            {
                hy = gy;
                if (hvy > 90)
                {
                    hvy = -hvy * 0.38; hvx *= 0.75; hrom *= 0.5;
                    Particles.Dust(hx, FX.Base + 3, 1, n: 2, scale: 0.7); Particles.Dust(hx, FX.Base + 3, -1, n: 2, scale: 0.7);
                    Shake = Math.Max(Shake, 1);
                }
                else { hvy = 0; st = HatState.Rest; }
            }
        }
        if (st == HatState.Rest)
        {
            hvx *= 0.9; hx += hvx * dt;
            double tg = Math.Round(hrot / 6.2832, MidpointRounding.AwayFromZero) * 6.2832 + 0.16;
            hrot += (tg - hrot) * FX.Clamp(dt * 9);
        }
        if (st == HatState.Fly || st == HatState.Rest) hom *= Math.Exp(-dt * 1.6);
        Wash = worn && spool > 0.2 ? (hx, hy - 50, 0, 260, 1) : null;
    }

    public override void DrawLayer(CgContext ctx, OverlayLayer layer)
    {
        double t = T, clock = Clock;
        double cx = FX.Cx;
        double fade = 1 - FX.Seg(t, Duration - 0.4, Duration - 0.05);
        double sp = spool * spoolDown; bool worn = st == HatState.Worn;
        bool flying = (st == HatState.Fly || st == HatState.Rest) && hy < 335;
        if (layer == OverlayLayer.Behind)
        {
            // downwash: curving air streaks that peel outward, behind Pengu and away from the face
            if (worn && sp > 0.15)
            {
                ctx.SetLineCap(LineCap.Round);
                for (int i = 0; i < 6; i++)
                {
                    double k = (clock * 1.5 + i * 0.17) % 1, s = i % 2 == 1 ? 1.0 : -1.0;
                    double xx = cx + s * (112 + (i >> 1) * 22 + k * 22), yy = hy - 30 + k * 230;
                    ctx.BeginPath(); ctx.Move(xx, yy); ctx.AddQuadCurve(xx + s * 3, yy + 30, xx + s * 8, yy + 14);
                    Art.Stroke(ctx, FXColor.White.Alpha(0.6 * Math.Sin(k * Math.PI) * sp), 2.4);
                }
            }
            if (flying) DrawHat(ctx, fade);
        }
        else if (!flying && st != HatState.Wait) DrawHat(ctx, fade);
        if (layer == OverlayLayer.Front && t < 1.0) Props.WorriedBrows(ctx, Anchors, br: t < 0.76 ? 1 : -0.2, sweat: t < 0.76 ? (t * 2.2) % 1 : null);
    }

    void DrawHat(CgContext ctx, double fade)
    {
        ctx.SaveGState(); ctx.SetAlpha(fade);
        ctx.TranslateBy(hx, hy); ctx.Rotate(hrot);
        double pop = st == HatState.Fall ? FX.BackOut(FX.Clamp(hsc)) : 1;
        double k = Anchors.Scale;
        ctx.ScaleBy(pop * k, pop * k * (1 + Math.Min(0.1, Math.Max(-0.12, off.X * 0.012))));
        static PointD Pt(double x, double y) => new(x, y);
        var stroke = new FXColor(0x4a3a60u);
        ctx.BeginPath(); Art.Ellipse(ctx, 0, 2, 48, 10); Art.Shadow(ctx, alpha: 0.3, blur: 7, dy: 4); ctx.SetFillColor(new FXColor(0xccccccu)); ctx.FillPath(); Art.NoShadow(ctx);
        void Dome()
        {
            ctx.AddArc(0, 0, 1, 0, 0, clockwise: false);
            ctx.SaveGState(); ctx.TranslateBy(0, 0); ctx.RestoreGState();
            ctx.Move(-46, 0); ctx.AddCurve(46, 0, -46, -42, 46, -42); ctx.ClosePath();
        }
        ctx.SaveGState();
        ctx.BeginPath(); Dome(); ctx.Clip();
        FXColor[] cols = [new FXColor(0xff5a7au), new FXColor(0xffd93du), new FXColor(0x4da3ffu), new FXColor(0x4cc38au)];
        for (int i = 0; i < 4; i++)
        {
            double x0 = -46 + i * 23.0;
            ctx.BeginPath(); ctx.AddRect(new RectD(x0, -34, 24, 36));
            Art.FillLinear(ctx, [(0, cols[i].Mixed(FXColor.Black, 0.2)), (0.5, cols[i].Mixed(FXColor.White, 0.2)), (1, cols[i].Mixed(FXColor.Black, 0.3))], Pt(x0, 0), Pt(x0 + 23, 0));
        }
        ctx.BeginPath(); ctx.AddRect(new RectD(-48, -34, 96, 38));
        Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0.3)), (0.6, FXColor.White.Alpha(0)), (1, new FXColor(0x000028u, 0.28))], Pt(0, -34), Pt(0, 2));
        double sx = FX.Clamp(-17 - hrot * 70, -34, 10);
        ctx.BeginPath(); Art.Ellipse(ctx, sx, -21, 9, 16, rot: 0.5); Art.FillRadial(ctx, [(0, FXColor.White.Alpha(0.85)), (1, FXColor.White.Alpha(0))], Pt(sx, -21), 0, 18);
        Art.Flat(ctx, FXColor.White.Alpha(0.9), () => Art.Ellipse(ctx, sx - 1, -24, 2.6, 5.5, rot: 0.5));
        ctx.RestoreGState();
        ctx.BeginPath(); Dome(); Art.Stroke(ctx, stroke, 1.8);
        Art.Shape(ctx, [(0, new FXColor(0xff9ec4u)), (1, new FXColor(0xe0457fu))], Pt(0, -4), Pt(0, 10), () => ctx.AddPath(CgPath.RoundedRect(new RectD(-50, -3, 100, 13), 6, 6)), stroke, 1.8);
        Art.Flat(ctx, FXColor.White.Alpha(0.55), () => ctx.AddPath(CgPath.RoundedRect(new RectD(-40 + FX.Clamp(-hrot * 70, -10, 10), -1, 34, 3), 2, 2)));
        Art.Shape(ctx, [(0, new FXColor(0xf0f0f5u)), (1, new FXColor(0x9aa0acu))], Pt(-4, 0), Pt(4, 0), () => ctx.AddRect(new RectD(-3.5, -48, 7, 17)), stroke, 1.8);
        // rotor
        ctx.SaveGState(); ctx.TranslateBy(0, -48); ctx.Rotate(wb.X * 0.5);
        double bl = 66.0; bool fast = hom > 14;
        if (fast)
        {
            ctx.BeginPath(); Art.Ellipse(ctx, 0, -2, bl, 8);
            Art.FillRadial(ctx, [(0, new FXColor(0x50506eu, 0.26)), (0.8, new FXColor(0xffe6a0u, 0.18)), (1, FXColor.White.Alpha(0.02))], Pt(0, -2), 0, bl);
            ctx.BeginPath(); Art.Ellipse(ctx, 0, -2, bl * 0.96, 7); Art.Stroke(ctx, FXColor.White.Alpha(0.35), 1.2);
        }
        (double, double)[] ghosts = fast ? [(0, 0.8), (0.45, 0.35), (0.9, 0.2)] : [(0, 1)];
        foreach (var (da, al) in ghosts)
        {
            double w = Math.Max(0.1, Math.Abs(Math.Cos(hang + da)));
            ctx.SaveGState(); ctx.SetAlpha(al * fade); ctx.ScaleBy(w, 1);
            Art.Shape(ctx, [(0, new FXColor(0xffc24du)), (0.5, new FXColor(0xfff0b8u)), (1, new FXColor(0xe08a00u))], Pt(-bl, 0), Pt(bl, 0), () => Art.Ellipse(ctx, 0, 0, bl, 4.6), new FXColor(0x8a5a10u), 1.5 / Math.Max(w, 0.3));
            Art.Flat(ctx, FXColor.White.Alpha(0.55), () => Art.Ellipse(ctx, -bl * 0.35, -1.6, bl * 0.38, 1.1));
            ctx.RestoreGState();
        }
        Art.Shape(ctx, [(0, new FXColor(0xff8a9au)), (1, new FXColor(0xd93a54u))], Pt(0, -6), Pt(0, 6), () => Art.Circle(ctx, 0, 0, 6), new FXColor(0x7a1a30u), 1.6);
        Art.Flat(ctx, FXColor.White.Alpha(0.8), () => Art.Circle(ctx, -2, -2, 1.8));
        ctx.RestoreGState();
        ctx.RestoreGState();
    }
}
