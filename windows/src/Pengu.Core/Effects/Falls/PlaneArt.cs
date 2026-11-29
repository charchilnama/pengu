namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/PlaneArt.swift.

/// <summary>The rescue plane's per-frame state (Swift: a struct, built fresh each draw).</summary>
public sealed class PlaneState
{
    public double X, Y, Tilt, Scale = 0.9, T;
    public double Wave, Kiss, Look, Blink, BowK, PropA;
    public bool Wink;
    public VNode[] Scarf = [];
}

/// <summary>The rescue plane with its pilot (side view, faces left), ported from the prototype's <c>plane()</c> and <c>hookGear()</c>.</summary>
public static class PlaneArt
{
    static readonly FXColor Out = new(0x5a4a52u);

    static PointD Pt(double x, double y) => new(x, y);

    public static void Draw(CgContext ctx, PlaneState P)
    {
        ctx.SaveGState();
        ctx.TranslateBy(P.X, P.Y); ctx.Rotate(P.Tilt); ctx.ScaleBy(P.Scale, P.Scale);
        ctx.SetLineJoin(LineJoin.Round);
        double lk = P.Look, bl = P.Blink, t = P.T;
        var ink = new FXColor(0x1a1a1au);
        // tail
        (double, FXColor)[] tailStops = [(0, new FXColor(0xff8a9au)), (1, new FXColor(0xe0485fu))];
        Art.Shape(ctx, tailStops, Pt(0, -38), Pt(0, 10), () =>
        {
            ctx.Move(44, -8); ctx.AddQuadCurve(84, -38, 70, -12); ctx.AddLine(95, -31);
            ctx.AddQuadCurve(66, 9, 84, -8); ctx.ClosePath();
        }, Out, 2.2);
        Art.Shape(ctx, tailStops, Pt(0, -38), Pt(0, 10), () =>
        {
            ctx.Move(62, 2); ctx.AddLine(96, 6); ctx.AddLine(92, 13); ctx.AddLine(56, 10); ctx.ClosePath();
        }, Out, 2.2);
        // pilot: dark body, white face, eyes that blink / look / wink, lashes, blush, beak
        Art.Shape(ctx, [(0, new FXColor(0x43434du)), (1, new FXColor(0x25252cu))], Pt(0, -48), Pt(0, -4), () => Art.Ellipse(ctx, 6, -26 + lk * 1.2, 22, 21), Out, 2.2);
        Art.Flat(ctx, new FXColor(0xf8f8f8u), () => Art.Ellipse(ctx, 2 + lk * 1.5, -21 + lk * 0.8, 15, 13));
        (double, double)[] eyes = [(-5.0, -23.0), (9.0, -23.0)];
        for (int i = 0; i < eyes.Length; i++)
        {
            var p = eyes[i];
            double ex = p.Item1 + lk * 1.6, ey = p.Item2 + lk * 1.4;
            if (bl > 0.5 || (P.Wink && i == 1))
            {
                ctx.BeginPath(); ctx.AddArc(ex, ey + 0.5, 2.8, 0.15, Math.PI - 0.15, clockwise: false);
                Art.Stroke(ctx, ink, 1.9);
            }
            else
            {
                Art.Flat(ctx, ink, () => Art.Ellipse(ctx, ex, ey, 2.7, 3.3));
                Art.Flat(ctx, FXColor.White, () => Art.Circle(ctx, ex - 0.8, ey - 1, 0.9));
            }
        }
        ctx.SetLineCap(LineCap.Round);
        foreach (var l in new (double, double, double, double)[] { (-8.0, -27.0, -11.0, -30.0), (12, -27, 15, -30), (-7, -28, -9, -32.5), (11, -28, 13, -32.5) })
        {
            ctx.BeginPath(); ctx.Move(l.Item1 + lk * 1.6, l.Item2 + lk * 1.4); ctx.AddLine(l.Item3 + lk * 1.6, l.Item4 + lk * 1.4); Art.Stroke(ctx, ink, 1.6);
        }
        foreach (var p in new (double, double)[] { (-11.0, -16.0), (15.0, -16.0) }) Art.Flat(ctx, new FXColor(0xff8296u, 0.5), () => Art.Ellipse(ctx, p.Item1 + lk * 1.5, p.Item2 + lk, 4, 2.6));
        Art.Shape(ctx, [(0, new FXColor(0xffbe4du)), (1, new FXColor(0xf08a00u))], Pt(0, -18), Pt(0, -10), () =>
        {
            ctx.Move(-3 + lk * 1.5, -19 + lk); ctx.AddLine(-17 + lk * 2, -14 + lk); ctx.AddLine(-3 + lk * 1.5, -11 + lk); ctx.ClosePath();
        }, new FXColor(0x8a4b00u), 1.8);
        // bow: loops flutter in the airflow
        double bf = P.BowK;
        (double, FXColor)[] bowStops = [(0, new FXColor(0xff9ec4u)), (1, new FXColor(0xe8478au))];
        foreach (double d in new[] { 1.0, -1.0 })
        {
            double sw0 = d > 0 ? bf * 5 : -bf * 2.5;
            Art.Shape(ctx, bowStops, Pt(0, -60), Pt(0, -36), () =>
            {
                ctx.Move(14, -46); ctx.AddQuadCurve(14 + d * 18 + (d > 0 ? bf * 3 : 0), -42 + sw0 * 0.5, 14 + d * 14, -62 + sw0);
                ctx.AddQuadCurve(14, -46, 14 + d * 12, -36);
            }, new FXColor(0x8a2a55u), 1.8);
        }
        Art.Shape(ctx, bowStops, Pt(0, -60), Pt(0, -36), () => Art.Circle(ctx, 14, -46, 4.6), new FXColor(0x8a2a55u), 1.8);
        // goggles on the forehead
        ctx.BeginPath(); ctx.AddArc(6, -27, 22, Math.PI * 1.12, Math.PI * 1.88, clockwise: false); Art.Stroke(ctx, new FXColor(0x6a4a2au), 4);
        foreach (var p in new (double, double)[] { (-4.0, -40.0), (12.0, -41.0) })
        {
            Art.Shape(ctx, [(0, new FXColor(0xbfe8ffu)), (1, new FXColor(0x5aa6d8u))], Pt(p.Item1, p.Item2 - 7), Pt(p.Item1, p.Item2 + 7), () => Art.Circle(ctx, p.Item1, p.Item2, 7), new FXColor(0x6a4a2au), 2.4);
            Art.Flat(ctx, FXColor.White.Alpha(0.85), () => Art.Circle(ctx, p.Item1 - 2 + Math.Sin(t * 3) * 0.6, p.Item2 - 2.5, 2));
        }
        // windscreen glass (sky reflection + sweeping highlight)
        ctx.SaveGState();
        void Ws() { ctx.Move(-31, -4); ctx.AddQuadCurve(-21, -38, -31, -24); ctx.AddLine(-16, -36); ctx.AddQuadCurve(-23, -4, -23, -22); ctx.ClosePath(); }
        Art.Shape(ctx, [(0, new FXColor(0xc8ebffu, 0.75)), (0.6, new FXColor(0xa0d2fau, 0.4)), (1, FXColor.White.Alpha(0.5))], Pt(-31, -38), Pt(-20, -4), Ws, new FXColor(0x5a4a52u, 0.8), 1.6);
        ctx.BeginPath(); Ws(); ctx.Clip();
        double sw = (t * 0.8 + P.Tilt * 3) % 1, swp = sw < 0 ? sw + 1 : sw;
        ctx.TranslateBy(-32, -38 + swp * 34); ctx.Rotate(-0.35);
        ctx.SetFillColor(FXColor.White.Alpha(0.8)); ctx.FillRect(new RectD(0, -1.5, 14, 3));
        ctx.RestoreGState();
        // fuselage: gradient, sky reflection, moving highlight, bounce light
        ctx.BeginPath(); Art.Ellipse(ctx, 0, 0, 69, 27); Art.Shadow(ctx, alpha: 0.25, blur: 8, dy: 5); ctx.SetFillColor(new FXColor(0xddddddu)); ctx.FillPath(); Art.NoShadow(ctx);
        Art.Shape(ctx, [(0, FXColor.White), (0.45, new FXColor(0xfff0d6u)), (1, new FXColor(0xd8b98eu))], Pt(0, -27), Pt(0, 27), () => Art.Ellipse(ctx, 0, 0, 69, 27), Out, 2.2);
        ctx.SaveGState(); ctx.BeginPath(); Art.Ellipse(ctx, 0, 0, 67, 25); ctx.Clip();
        ctx.BeginPath(); ctx.AddRect(new RectD(-80, 3, 170, 11)); Art.FillLinear(ctx, [(0, new FXColor(0x52d0c4u)), (1, new FXColor(0x2a9c90u))], Pt(0, 3), Pt(0, 14));
        ctx.BeginPath(); ctx.AddRect(new RectD(-70, -27, 140, 24)); Art.FillLinear(ctx, [(0, new FXColor(0x96cdffu, 0.55)), (1, new FXColor(0x96cdffu, 0))], Pt(0, -25), Pt(0, -4));
        double hx = -22 + Math.Sin(t * 1.1) * 16 - P.Tilt * 160;
        ctx.SaveGState(); ctx.SetBlendMode(BlendMode.PlusLighter); ctx.TranslateBy(hx, -8); ctx.Rotate(0.45);
        ctx.BeginPath(); ctx.AddRect(new RectD(-14, -28, 28, 56)); Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0)), (0.5, FXColor.White.Alpha(0.5)), (1, FXColor.White.Alpha(0))], Pt(-14, 0), Pt(14, 0));
        ctx.RestoreGState();
        Art.Flat(ctx, FXColor.White.Alpha(0.6), () => Art.Ellipse(ctx, -8, -18, 46, 4.5, rot: -0.05));
        Art.Flat(ctx, new FXColor(0xffbe78u, 0.28), () => Art.Ellipse(ctx, 0, 26, 64, 8));
        ctx.RestoreGState();
        // wheels + wing
        foreach (double wx in new[] { -30.0, 22.0 })
        {
            ctx.BeginPath(); ctx.Move(wx, 24); ctx.AddLine(wx, 32); Art.Stroke(ctx, Out, 2.2);
            Art.Shape(ctx, [(0, new FXColor(0x555555u)), (1, new FXColor(0x222222u))], Pt(0, 26), Pt(0, 40), () => Art.Circle(ctx, wx, 34, 7), Out, 2.2);
            Art.Flat(ctx, new FXColor(0xccccccu), () => Art.Circle(ctx, wx, 34, 2.6));
        }
        Art.Shape(ctx, [(0, new FXColor(0xff8a9au)), (1, new FXColor(0xd93a54u))], Pt(0, 12), Pt(0, 28), () =>
        {
            ctx.Move(-26, 17); ctx.AddQuadCurve(44, 18, 10, 13); ctx.AddQuadCurve(6, 27, 40, 27); ctx.AddQuadCurve(-26, 17, -18, 27);
        }, Out, 2.2);
        Art.Flat(ctx, FXColor.White.Alpha(0.45), () => Art.Ellipse(ctx, 8, 16, 26, 1.8));
        // flipper: waves, or goes to the beak for the kiss
        ctx.SaveGState(); ctx.TranslateBy(28, -12);
        double w = P.Wave, kiss = P.Kiss;
        ctx.Rotate(-0.2 + Math.Sin(t * 11) * w * 0.6 - w * 0.55 - kiss * 1.7);
        Art.Shape(ctx, [(0, new FXColor(0x43434du)), (1, new FXColor(0x25252cu))], Pt(-6, 0), Pt(6, 0), () => Art.Ellipse(ctx, 0, -13, 6.5, 15), Out, 2.2);
        ctx.RestoreGState();
        // scarf (simulated, trails back)
        if (P.Scarf.Length > 1)
        {
            ctx.SetLineCap(LineCap.Round);
            ctx.BeginPath(); for (int i = 0; i < P.Scarf.Length; i++) { var p = P.Scarf[i]; if (i == 0) ctx.Move(p.X, p.Y); else ctx.AddLine(p.X, p.Y); } Art.Stroke(ctx, new FXColor(0xff6fa5u), 7);
            ctx.BeginPath(); for (int i = 0; i < P.Scarf.Length; i++) { var p = P.Scarf[i]; if (i == 0) ctx.Move(p.X, p.Y - 1.5); else ctx.AddLine(p.X, p.Y - 1.5); } Art.Stroke(ctx, new FXColor(0xffa6c8u), 2.4);
        }
        // nose + propeller (shaded disc, blades with motion ghosts)
        Art.Shape(ctx, [(0, new FXColor(0xffb2bcu)), (0.5, new FXColor(0xff7d90u)), (1, new FXColor(0xc42f4au))], Pt(-9, -9), Pt(9, 9), () => Art.Ellipse(ctx, -68, 0, 9, 9), Out, 2.2);
        Art.Flat(ctx, FXColor.White.Alpha(0.7), () => Art.Ellipse(ctx, -71, -3.5, 2.6, 2));
        ctx.SaveGState(); ctx.TranslateBy(-76, 0);
        ctx.BeginPath(); Art.Ellipse(ctx, 0, 0, 9, 32); Art.FillRadial(ctx, [(0, new FXColor(0x3c3c50u, 0)), (0.65, new FXColor(0x3c3c50u, 0.2)), (1, new FXColor(0x3c3c50u, 0))], Pt(0, 0), 0, 32);
        ctx.BeginPath(); Art.Ellipse(ctx, 0, 0, 7, 30); Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0.28)), (0.5, FXColor.White.Alpha(0)), (1, new FXColor(0x28283fu, 0.18))], Pt(0, -30), Pt(0, 30));
        foreach (var g in new (double, double)[] { (0.0, 0.55), (-0.5, 0.22), (-1.0, 0.12) })
        {
            ctx.SaveGState(); ctx.Rotate(P.PropA + g.Item1);
            ctx.SetFillColor(new FXColor(0x323246u, g.Item2));
            ctx.BeginPath(); Art.Ellipse(ctx, 0, -15, 3.2, 15); Art.Ellipse(ctx, 0, 15, 3.2, 15); ctx.FillPath();
            ctx.RestoreGState();
        }
        Art.Flat(ctx, new FXColor(0xffd4dau), () => Art.Circle(ctx, 0, 0, 2.4));
        ctx.RestoreGState();
        ctx.RestoreGState();
    }

    public static void Hook(CgContext ctx, PointD at, double angle, double alpha = 1)
    {
        var p = at;
        ctx.SaveGState(); ctx.SetAlpha(alpha); ctx.TranslateBy(p.X, p.Y); ctx.Rotate(angle); ctx.TranslateBy(0, -13);
        Art.Shape(ctx, [(0, new FXColor(0xf2f5fau)), (0.5, new FXColor(0xc8d0dcu)), (1, new FXColor(0x7e8998u))], new PointD(-6, 0), new PointD(6, 0), () =>
        {
            ctx.AddPath(CgPath.RoundedRect(new RectD(-5, -3, 10, 13), 3, 3));
        }, new FXColor(0x4a5260u), 1.8);
        ctx.SetLineCap(LineCap.Round);
        ctx.BeginPath(); ctx.AddArc(0, 15, 7, -0.5, Math.PI * 1.25, clockwise: false); Art.Stroke(ctx, new FXColor(0x8c97a6u), 3.6);
        ctx.BeginPath(); ctx.AddArc(0, 15, 7, Math.PI * 0.9, Math.PI * 1.2, clockwise: false); Art.Stroke(ctx, FXColor.White.Alpha(0.7), 1.2);
        ctx.RestoreGState();
    }
}
