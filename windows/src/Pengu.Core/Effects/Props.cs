namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/Props.swift: props that sit on the 3D penguin (drawn in the overlay,
// anchored to the eyes / crown / shoulders) plus eye overlays.

public static class Props
{
    /// <summary>Runs <paramref name="body"/> in the penguin's head frame: origin = midpoint between the eyes, rotated with
    /// the head, scaled so the eye spacing is 81 px (the prototype's). y down.</summary>
    public static void InHeadFrame(CgContext ctx, PenguinAnchors a, Action body)
    {
        ctx.SaveGState();
        ctx.TranslateBy(a.Head.X, a.Head.Y); ctx.Rotate(a.Tilt); ctx.ScaleBy(a.Scale, a.Scale);
        body();
        ctx.RestoreGState();
    }

    public static void LensPath(CgContext ctx, double x) =>
        ctx.AddPath(CgPath.RoundedRect(new RectD(x - 24, -15, 48, 31), 12, 12));

    /// <summary>Worried brows (br = 1 raised and tilted, -1 relaxed) and an optional sweat drop (p = 0...1 falling).</summary>
    public static void WorriedBrows(CgContext ctx, PenguinAnchors a, double br, double? sweat, double alpha = 1)
    {
        InHeadFrame(ctx, a, () =>
        {
            // Only the raised (worried) phase is drawn; relaxed flat dark brows read as angry, so they fade out.
            double vis = FX.Clamp((br + 0.1) / 0.6);
            if (vis <= 0.01 && sweat == null) return;
            ctx.SetAlpha(alpha * vis); ctx.SetLineCap(LineCap.Round); ctx.SetStrokeColor(new FXColor(0x2a2230u)); ctx.SetLineWidth(3.6);
            double[] xs = [-40.5, 40.5];
            for (int i = 0; i < xs.Length; i++)
            {
                double x = xs[i], di = i == 0 ? 1.0 : -1.0;
                if (vis <= 0.01) continue;
                ctx.BeginPath();
                ctx.Move(x - di * 15, -17 + br * 2); ctx.AddLine(x + di * 11, -19 - 9 * br); ctx.StrokePath();
            }
            if (sweat is { } p)
            {
                double sx = 66.0, sy = -30 + p * 34;
                ctx.SetAlpha(alpha * (1 - p * p));
                ctx.BeginPath(); ctx.Move(sx, sy - 9);
                ctx.AddCurve(sx, sy + 9, sx + 7, sy + 1, sx + 6, sy + 9);
                ctx.AddCurve(sx, sy - 9, sx - 6, sy + 9, sx - 7, sy + 1);
                ctx.SetFillColor(new FXColor(0xa9ddffu)); ctx.SetStrokeColor(new FXColor(0x4a7fb0u)); ctx.SetLineWidth(1.6); ctx.DrawPath(PathMode.FillStroke);
            }
        });
    }

    /// <summary>Sunglasses with a moving reflection glint. <paramref name="off"/> slides them in from above (px),
    /// <paramref name="sweep"/> 0...1 is the glint pass, <paramref name="canopy"/> shows the parachute reflected in the lenses
    /// (shifted by <paramref name="cdx"/>), <paramref name="clouds"/> scrolls the cloud reflection.</summary>
    public static void Sunglasses(CgContext ctx, PenguinAnchors a, double off, double alpha, double sweep, double canopy, double cdx, double clouds)
    {
        double cl = clouds;
        InHeadFrame(ctx, a, () =>
        {
            ctx.TranslateBy(0, -off); ctx.SetAlpha(alpha);
            double[] xs = [-40.5, 40.5];
            ctx.SetStrokeColor(new FXColor(0x15151cu)); ctx.SetLineWidth(3.5); ctx.SetLineCap(LineCap.Round);
            ctx.BeginPath(); ctx.Move(xs[0] + 20, -3); ctx.AddQuadCurve(xs[1] - 20, -3, 0, -9);
            ctx.Move(xs[0] - 23, -4); ctx.AddLine(xs[0] - 36, -8);
            ctx.Move(xs[1] + 23, -4); ctx.AddLine(xs[1] + 36, -8); ctx.StrokePath();
            Art.Shadow(ctx, alpha: 0.35, blur: 6, dy: 3);
            foreach (var x in xs) { ctx.BeginPath(); LensPath(ctx, x); ctx.SetFillColor(new FXColor(0x10131cu)); ctx.FillPath(); }
            Art.NoShadow(ctx);
            for (int li = 0; li < xs.Length; li++)
            {
                double x = xs[li];
                ctx.BeginPath(); LensPath(ctx, x);
                Art.FillLinear(ctx, [(0, new FXColor(0x3a4a66u)), (0.45, new FXColor(0x151824u)), (1, new FXColor(0x07080du))], new PointD(0, -15), new PointD(0, 16));
                ctx.SaveGState(); ctx.BeginPath(); LensPath(ctx, x); ctx.Clip();
                ctx.TranslateBy(x, 0); ctx.Rotate(-a.Tilt);   // reflections stay world-level
                ctx.BeginPath(); ctx.AddRect(new RectD(-34, -26, 68, 40));
                Art.FillLinear(ctx, [(0, new FXColor(0x8ccdffu, 0.9)), (0.5, new FXColor(0xe1eeffu, 0.5)), (1, FXColor.White.Alpha(0))], new PointD(0, -24), new PointD(0, 12));
                ctx.SetFillColor(FXColor.White.Alpha(0.7));
                for (int q = 0; q < 2; q++)
                {
                    double cxp = (cl * 0.05 + q * 33 + li * 11) % 70;
                    double xx = (cxp < 0 ? cxp + 70 : cxp) - 35;
                    Art.Ellipse(ctx, xx, -9 + q * 6, 10, 3.4); ctx.FillPath();
                }
                if (canopy > 0)
                {
                    ctx.SaveGState(); ctx.SetAlpha(0.8 * canopy);
                    ctx.BeginPath(); ctx.AddArc(cdx, -12, 26, Math.PI, 0, clockwise: false);
                    ctx.ClosePath(); ctx.Clip();
                    FXColor[] cc = [new FXColor(0xff5a7au), new FXColor(0xfff6eau)];
                    for (int q = 0; q < 5; q++) { ctx.SetFillColor(cc[q % 2]); ctx.FillRect(new RectD(cdx - 26 + q * 10.4, -30, 10.6, 24)); }
                    ctx.SetFillColor(new FXColor(0x000028u, 0.25)); ctx.FillRect(new RectD(-40, -14, 80, 5));
                    ctx.RestoreGState();
                }
                if (sweep >= 0 && sweep <= 1)
                {
                    ctx.SaveGState(); ctx.SetBlendMode(BlendMode.PlusLighter);
                    ctx.TranslateBy(-34 + 68 * sweep, 0); ctx.Rotate(0.5);
                    ctx.BeginPath(); ctx.AddRect(new RectD(-7, -30, 14, 60));
                    Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0)), (0.5, FXColor.White.Alpha(0.85)), (1, FXColor.White.Alpha(0))], new PointD(-7, 0), new PointD(7, 0));
                    ctx.RestoreGState();
                }
                ctx.RestoreGState();
                ctx.BeginPath(); LensPath(ctx, x); Art.Stroke(ctx, new FXColor(0x15151cu), 3.5);
                ctx.BeginPath(); ctx.Move(x - 17, -10); ctx.AddLine(x - 4, -10); ctx.AddLine(x - 14, 8); ctx.AddLine(x - 21, 8); ctx.ClosePath();
                Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0.5)), (1, FXColor.White.Alpha(0))], new PointD(x - 20, -12), new PointD(x + 10, 10));
            }
        });
    }

    /// <summary>The two red shoulder straps crossing the chest, with a buckle (harness of the parachute).</summary>
    public static void Harness(CgContext ctx, PenguinAnchors a)
    {
        var l = a.Local(18, -44); var r = a.Local(-18, -44);
        ctx.SaveGState(); ctx.SetLineCap(LineCap.Round);
        foreach (var (sh, end) in new[] { (a.ShoulderLeft, l), (a.ShoulderRight, r) })
        {
            ctx.BeginPath(); ctx.Move(sh); ctx.AddLine(end); Art.Stroke(ctx, new FXColor(0xd8453bu), 6.5);
            ctx.BeginPath(); ctx.Move(sh.X, sh.Y - 2); ctx.AddLine(end.X, end.Y - 2); Art.Stroke(ctx, new FXColor(0xff8a7au), 2);
        }
        var b = a.Local(0, -68);
        ctx.SetFillColor(new FXColor(0xc8c8d0u)); ctx.SetStrokeColor(new FXColor(0x555555u)); ctx.SetLineWidth(1.2);
        ctx.AddEllipse(new RectD(b.X - 5.5, b.Y - 5.5, 11, 11)); ctx.DrawPath(PathMode.FillStroke);
        ctx.RestoreGState();
    }
}
