namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Art.swift: shaded vector art helpers on a y-down CgContext.

public static class Art
{
    public static readonly FXColor Ink = new(0x3a2e48u);

    /// <summary>The comic text font (Mac: Arial Rounded MT Bold; the Direct2D sink falls back when it is not installed).</summary>
    public const string ComicFont = "Arial Rounded MT Bold";

    /// <summary>Fills the CURRENT PATH with a linear gradient (the path is consumed).</summary>
    public static void FillLinear(CgContext ctx, IReadOnlyList<(double, FXColor)> stops, PointD a, PointD b)
    {
        if (stops.Count == 0) return;
        ctx.SaveGState(); ctx.Clip();
        ctx.DrawLinearGradient(stops, a, b, extendBefore: true, extendAfter: true);
        ctx.RestoreGState();
    }

    /// <summary>Fills the CURRENT PATH with a radial gradient centred at c.</summary>
    public static void FillRadial(CgContext ctx, IReadOnlyList<(double, FXColor)> stops, PointD c, double r0, double r1)
    {
        if (stops.Count == 0) return;
        ctx.SaveGState(); ctx.Clip();
        ctx.DrawRadialGradient(stops, c, r0, r1, extendBefore: false, extendAfter: true);
        ctx.RestoreGState();
    }

    public static void Ellipse(CgContext ctx, double x, double y, double rx, double ry, double rot = 0)
    {
        ctx.SaveGState(); ctx.TranslateBy(x, y); ctx.Rotate(rot);
        ctx.AddEllipse(new RectD(-rx, -ry, rx * 2, ry * 2)); ctx.RestoreGState();
    }

    public static void Circle(CgContext ctx, double x, double y, double r) => ctx.AddEllipse(new RectD(x - r, y - r, r * 2, r * 2));

    /// <summary>Soft drop shadow under whatever is drawn next (call <see cref="NoShadow"/> after). Offsets in context units (y down).</summary>
    public static void Shadow(CgContext ctx, double alpha = 0.28, double blur = 7, double dy = 4)
    {
        // Mac: offsets live in base space, so they are scaled by the CTM's x scale. Here the sink takes device units, y down.
        double sc = Math.Abs(ctx.Ctm.A);
        ctx.SetShadow(0, dy * sc, blur * sc, new FXColor(0.12, 0.12, 0.24, alpha));
    }
    public static void NoShadow(CgContext ctx) => ctx.SetShadow(0, 0, 0, null);

    /// <summary>Gradient-filled shape with an optional outline: <paramref name="build"/> adds the path (called twice when stroked).</summary>
    public static void Shape(CgContext ctx, IReadOnlyList<(double, FXColor)> stops, PointD a, PointD b, Action build, FXColor? stroke = null, double lw = 2)
    {
        ctx.BeginPath(); build(); FillLinear(ctx, stops, a, b);
        if (stroke is { } s) { ctx.BeginPath(); build(); Stroke(ctx, s, lw); }
    }

    public static void Flat(CgContext ctx, FXColor c, Action build, FXColor? stroke = null, double lw = 2)
    {
        ctx.BeginPath(); build(); ctx.SetFillColor(c);
        if (stroke is { } s) { ctx.SetStrokeColor(s); ctx.SetLineWidth(lw); ctx.DrawPath(PathMode.FillStroke); } else ctx.FillPath();
    }

    public static void Fill(CgContext ctx, FXColor c) { ctx.SetFillColor(c); ctx.FillPath(); }
    public static void Stroke(CgContext ctx, FXColor c, double w) { ctx.SetStrokeColor(c); ctx.SetLineWidth(w); ctx.StrokePath(); }

    /// <summary>Four-point-ish sparkle with a soft glow (like the prototype's <c>sparkle</c>).</summary>
    public static void Sparkle(CgContext ctx, double x, double y, double s, double alpha = 1, FXColor? color = null)
    {
        if (s <= 0) return;
        var col = color ?? new FXColor(0xfff6c2u);
        ctx.SaveGState(); ctx.SetAlpha(alpha); ctx.TranslateBy(x, y);
        Circle(ctx, 0, 0, s * 1.6);
        FillRadial(ctx, [(0, FXColor.White.Alpha(0.9)), (1, FXColor.White.Alpha(0))], new PointD(0, 0), 0, s * 1.6);
        ctx.BeginPath();
        for (int i = 0; i < 8; i++)
        {
            double r = i % 2 == 1 ? s * 0.2 : s;
            double px = Math.Cos(i * Math.PI / 4) * r, py = Math.Sin(i * Math.PI / 4) * r;
            if (i == 0) ctx.Move(px, py); else ctx.AddLine(px, py);
        }
        ctx.ClosePath(); Fill(ctx, col);
        ctx.RestoreGState();
    }

    public static void Heart(CgContext ctx, double x, double y, double s, FXColor color, double alpha = 1)
    {
        var c = color;
        ctx.SaveGState(); ctx.SetAlpha(alpha); ctx.TranslateBy(x, y);
        void HeartPath()
        {
            ctx.BeginPath(); ctx.Move(0, s * 0.9);
            ctx.AddCurve(0, -s * 0.35, -s * 1.4, s * 0.1, -s * 0.8, -s);
            ctx.AddCurve(0, s * 0.9, s * 0.8, -s, s * 1.4, s * 0.1);
            ctx.ClosePath();
        }
        HeartPath();
        ctx.SaveGState();
        FillLinear(ctx, [(0, c.Mixed(FXColor.White, 0.35)), (1, c)], new PointD(0, -s), new PointD(0, s));
        ctx.RestoreGState();
        HeartPath(); ctx.SetLineJoin(LineJoin.Round); Stroke(ctx, c.Mixed(FXColor.Black, 0.45), 1.6);
        ctx.RestoreGState();
    }

    /// <summary>Comic text bubble in the POP! rounded style: yellow starburst, ink outline, red rounded text. Pops in with overshoot.</summary>
    public static void ComicText(CgContext ctx, string text, double x, double y, double rot, double size, double progress)
    {
        double k = progress;
        if (k < 0 || k > 1) return;
        double s = FX.BackOut(FX.Clamp(k / 0.2)) * (1 + 0.03 * Math.Sin(k * 38)), a = FX.Clamp((1 - k) / 0.25);
        double w = ctx.MeasureText(text, ComicFont, size);
        double hw = w / 2 + 19, hh = size * 0.78 + 8;
        ctx.SaveGState(); ctx.TranslateBy(x, y); ctx.Rotate(rot); ctx.ScaleBy(s, s); ctx.SetAlpha(a);
        ctx.BeginPath();
        for (int i = 0; i < 18; i++)
        {
            double an = i * Math.PI / 9, r = i % 2 == 1 ? 0.78 : 1.0;
            double px = Math.Cos(an) * hw * r, py = Math.Sin(an) * hh * r;
            if (i == 0) ctx.Move(px, py); else ctx.AddLine(px, py);
        }
        ctx.ClosePath(); ctx.SetLineJoin(LineJoin.Round);
        ctx.SetFillColor(new FXColor(0xffe14du)); ctx.SetStrokeColor(Ink); ctx.SetLineWidth(3.2);
        ctx.DrawPath(PathMode.FillStroke);
        ctx.FillText(text, ComicFont, size, -w / 2, size * 0.34 + 2, new FXColor(0xe8365du));
        ctx.RestoreGState();
    }
}

/// <summary>A comic text queued on a timeline (like <c>say</c> in the prototype).</summary>
public readonly record struct ComicText(double T0, string Text, double X, double Y, double Rot = -0.08, double Size = 20, double Dur = 0.85);

public enum FXParticleKind { Dust, Smoke, Spark, Heart, Kiss }

/// <summary>A particle (mutable, kept in <see cref="FXParticles.Items"/>).</summary>
public sealed class FXParticle
{
    public FXParticleKind Kind;
    public double X, Y, Vx, Vy, R, S = 8;
    public double Age, Life = 1;
    public FXColor Color = new(0xfff6c2u);
    public double X0, Y0, X1, Y1;
}

/// <summary>Particles shared by the scenes: dust puffs, smoke, sparkles, hearts, kisses (a heart flying from a to b).</summary>
public sealed class FXParticles
{
    readonly List<FXParticle> items = [];
    public FXRandom Rng = new(7);
    public IReadOnlyList<FXParticle> Items => items;
    public int Count => items.Count;
    public void Emit(FXParticle p) => items.Add(p);
    public void RemoveAll() => items.Clear();

    /// <summary>Removes particles whose soft edge would leave the canvas (world-frame particles fly out of the window).</summary>
    public void Cull(double width, double height, double margin = 3) =>
        items.RemoveAll(p =>
        {
            double m = (p.Kind == FXParticleKind.Spark ? p.S * 1.6 : p.Kind == FXParticleKind.Heart ? p.S * 1.4 : p.R) + margin;
            return p.X - m < 0 || p.X + m > width || p.Y - m < 0 || p.Y + m > height;
        });

    /// <summary>Moves every particle by (dx, dy) px (the window flew past them).</summary>
    public void Shift(double dx, double dy)
    {
        foreach (var p in items) { p.X += dx; p.Y += dy; p.X0 += dx; p.X1 += dx; p.Y0 += dy; p.Y1 += dy; }
    }

    public void Dust(double x, double y, double dir, int n = 5, double scale = 1)
    {
        for (int i = 0; i < n; i++)
        {
            double a = Rng.Next(), b = Rng.Next();
            Emit(new FXParticle
            {
                Kind = FXParticleKind.Dust, X = x + dir * (4 + a * 14), Y = y - 2 - b * 4, Vx = dir * (35 + a * 95), Vy = -(8 + b * 24),
                R = (8 + b * 8) * scale, Age = 0, Life = 0.7 + b * 0.25,
            });
        }
    }

    public void Step(double dt)
    {
        foreach (var p in items)
        {
            p.Age += dt;
            switch (p.Kind)
            {
                case FXParticleKind.Dust:
                    p.Vx *= Math.Exp(-3.2 * dt); p.Vy = p.Vy * Math.Exp(-2.2 * dt) - 16 * dt;
                    p.X += p.Vx * dt; p.Y += p.Vy * dt; p.R += 15 * dt;
                    break;
                case FXParticleKind.Smoke:
                    p.Vx *= Math.Exp(-1.5 * dt); p.X += p.Vx * dt; p.Y += p.Vy * dt; p.R += 18 * dt;
                    break;
                case FXParticleKind.Spark:
                case FXParticleKind.Heart:
                    p.X += p.Vx * dt; p.Y += p.Vy * dt;
                    break;
                case FXParticleKind.Kiss:
                    double k = FX.Clamp(p.Age / p.Life), e = FX.Ease(k);
                    p.X = p.X0 + (p.X1 - p.X0) * e;
                    p.Y = p.Y0 + (p.Y1 - p.Y0) * e - 34 * Math.Sin(k * Math.PI);
                    break;
            }
        }
        items.RemoveAll(p => p.Age >= p.Life);
    }

    public void Draw(CgContext ctx)
    {
        foreach (var p in items)
        {
            double k = p.Age / p.Life;
            switch (p.Kind)
            {
                case FXParticleKind.Dust:
                    Art.Circle(ctx, p.X, p.Y, p.R);
                    Art.FillRadial(ctx, [(0, new FXColor(0xfffcf5u, 0.75 * (1 - k))), (1, new FXColor(0xfffcf5u, 0))], new PointD(p.X, p.Y), 0, p.R);
                    break;
                case FXParticleKind.Smoke:
                    Art.Circle(ctx, p.X, p.Y, p.R);
                    Art.FillRadial(ctx, [(0, FXColor.White.Alpha(0.5 * (1 - k))), (1, FXColor.White.Alpha(0))], new PointD(p.X, p.Y), 0, p.R);
                    break;
                case FXParticleKind.Spark:
                    Art.Sparkle(ctx, p.X, p.Y, p.S * Math.Sin(FX.Clamp(k) * Math.PI) + 0.5, alpha: 1 - k * 0.4, color: p.Color);
                    break;
                case FXParticleKind.Heart:
                    Art.Heart(ctx, p.X, p.Y, p.S * (1 - 0.3 * k), p.Color, alpha: 1 - k * k);
                    break;
                case FXParticleKind.Kiss:
                    Art.Heart(ctx, p.X, p.Y, 7 + 3 * Math.Sin(k * Math.PI), new FXColor(0xff6fa5u));
                    break;
            }
        }
    }
}
