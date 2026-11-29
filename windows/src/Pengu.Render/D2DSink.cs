using System.Numerics;
using Pengu.Core;
using Pengu.Core.Effects;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;
using CgJoin = Pengu.Core.Effects.LineJoin;
using D2DJoin = Vortice.Direct2D1.LineJoin;
using CgBlend = Pengu.Core.Effects.BlendMode;

namespace Pengu.Render;

/// <summary>
/// PHASE 8 (D9b: Direct2D). Replays <see cref="CgContext"/> commands on a Direct2D device context that is already in
/// BeginDraw. Device-space paths become path geometries; strokes are drawn under the CTM they were made with (so the pen
/// is shaped like CoreGraphics does); clips are geometric-mask layers; gradients are linear / radial brushes in user
/// space; "plusLighter" is the additive primitive blend; text uses DirectWrite.
/// Shadows are approximated (an offset copy plus a soft widened edge; Direct2D's blur needs an image pipeline). Mac
/// differences: noted in docs/WINDOWS_DESIGN.md 8.6.
/// </summary>
public sealed class D2DSink : IDrawSink, IDisposable
{
    readonly ID2D1Factory1 factory;
    readonly ID2D1DeviceContext dc;
    readonly IDWriteFactory dwrite;
    readonly ID2D1SolidColorBrush solid;
    readonly Dictionary<(LineCap, CgJoin, double), ID2D1StrokeStyle> strokeStyles = [];
    readonly Dictionary<(string, double), IDWriteTextFormat> formats = [];
    readonly Dictionary<string, string> fontFallback = [];
    readonly Stack<ID2D1Geometry> clipGeometries = new();
    /// <summary>Device-space size of the target (for "paint the whole clip" gradients).</summary>
    public SizeD TargetSize { get; set; }

    public D2DSink(ID2D1Factory1 factory, ID2D1DeviceContext dc, IDWriteFactory dwrite)
    {
        this.factory = factory; this.dc = dc; this.dwrite = dwrite;
        solid = dc.CreateSolidColorBrush(new Color4(0, 0, 0, 1));
    }

    static Color4 C(FXColor c, double alpha = 1) => new((float)c.R, (float)c.G, (float)c.B, (float)Math.Clamp(c.A * alpha, 0, 1));
    static Vector2 V(PointD p) => new((float)p.X, (float)p.Y);
    static Matrix3x2 M(Affine a) => new((float)a.A, (float)a.B, (float)a.C, (float)a.D, (float)a.Tx, (float)a.Ty);

    ID2D1PathGeometry Geometry(PathData p, bool evenOdd)
    {
        var g = factory.CreatePathGeometry();
        using var s = g.Open();
        s.SetFillMode(evenOdd ? FillMode.Alternate : FillMode.Winding);
        foreach (var f in p.Figures)
        {
            if (f.Segs.Count == 0) continue;
            s.BeginFigure(V(f.Start), FigureBegin.Filled);
            foreach (var seg in f.Segs)
                switch (seg.Kind)
                {
                    case SegKind.Line: s.AddLine(V(seg.P1)); break;
                    case SegKind.Quad: s.AddQuadraticBezier(new QuadraticBezierSegment { Point1 = V(seg.P1), Point2 = V(seg.P2) }); break;
                    default: s.AddBezier(new BezierSegment { Point1 = V(seg.P1), Point2 = V(seg.P2), Point3 = V(seg.P3) }); break;
                }
            s.EndFigure(f.Closed ? FigureEnd.Closed : FigureEnd.Open);
        }
        s.Close();
        return g;
    }

    ID2D1StrokeStyle StrokeStyleFor(StrokeStyle st)
    {
        var key = (st.Cap, st.Join, st.MiterLimit);
        if (strokeStyles.TryGetValue(key, out var s)) return s;
        var cap = st.Cap switch { LineCap.Round => CapStyle.Round, LineCap.Square => CapStyle.Square, _ => CapStyle.Flat };
        var join = st.Join switch { CgJoin.Round => D2DJoin.Round, CgJoin.Bevel => D2DJoin.Bevel, _ => D2DJoin.MiterOrBevel };
        s = factory.CreateStrokeStyle(new StrokeStyleProperties
        {
            StartCap = cap, EndCap = cap, DashCap = cap, LineJoin = join, MiterLimit = (float)st.MiterLimit, DashStyle = DashStyle.Solid,
        });
        strokeStyles[key] = s;
        return s;
    }

    /// <summary>The area a path paints: itself, or (after replacePathWithStrokedPath) its widened stroke, in device space.</summary>
    ID2D1Geometry Area(PathData p, bool evenOdd)
    {
        var g = Geometry(p, evenOdd);
        if (p.Outline is not { } o || p.OutlineCtm.Inverse() is not { } inv) return g;
        using (g)
        using (var user = factory.CreateTransformedGeometry(g, M(inv)))
        {
            var w = factory.CreatePathGeometry();
            using var ws = w.Open();
            user.Widen((float)o.Width, StrokeStyleFor(o), M(p.OutlineCtm), 0.25f, ws);
            ws.Close();
            return w;
        }
    }

    void Begin(in DrawState st)
    {
        dc.PrimitiveBlend = st.Blend == CgBlend.PlusLighter ? PrimitiveBlend.Add : PrimitiveBlend.SourceOver;
    }

    void End() => dc.PrimitiveBlend = PrimitiveBlend.SourceOver;

    /// <summary>Approximate drop shadow of a device-space area: an offset copy (60 %) plus a widened soft edge (40 %).</summary>
    void DrawShadow(ID2D1Geometry area, ShadowSpec sh, double alpha)
    {
        dc.Transform = Matrix3x2.CreateTranslation((float)sh.Dx, (float)sh.Dy);
        solid.Color = C(sh.Color, alpha * 0.6);
        dc.FillGeometry(area, solid);
        if (sh.Blur > 0.5)
        {
            solid.Color = C(sh.Color, alpha * 0.25);
            dc.DrawGeometry(area, solid, (float)sh.Blur, StrokeStyleFor(new StrokeStyle(1, LineCap.Round, CgJoin.Round)));
        }
        dc.Transform = Matrix3x2.Identity;
    }

    public void Fill(PathData devicePath, bool evenOdd, FXColor color, in DrawState state)
    {
        using var g = Area(devicePath, evenOdd);
        Begin(state);
        if (state.Shadow is { } sh) DrawShadow(g, sh, state.Alpha);
        dc.Transform = Matrix3x2.Identity;
        solid.Color = C(color, state.Alpha);
        dc.FillGeometry(g, solid);
        End();
    }

    public void Stroke(PathData devicePath, FXColor color, StrokeStyle style, Affine ctm, in DrawState state)
    {
        if (ctm.Inverse() is not { } inv || style.Width <= 0) return;
        using var g = Geometry(devicePath, false);
        using var user = factory.CreateTransformedGeometry(g, M(inv));
        Begin(state);
        if (state.Shadow is { } sh)
        {
            dc.Transform = M(ctm) * Matrix3x2.CreateTranslation((float)sh.Dx, (float)sh.Dy);
            solid.Color = C(sh.Color, state.Alpha * 0.6);
            dc.DrawGeometry(user, solid, (float)style.Width, StrokeStyleFor(style));
        }
        dc.Transform = M(ctm);
        solid.Color = C(color, state.Alpha);
        dc.DrawGeometry(user, solid, (float)style.Width, StrokeStyleFor(style));
        dc.Transform = Matrix3x2.Identity;
        End();
    }

    public void FillGradient(PathData? area, bool evenOdd, Gradient grad, Affine ctm, in DrawState state)
    {
        if (ctm.Inverse() is not { } inv || grad.Stops.Count == 0) return;
        using var stops = MakeStops(grad, state.Alpha);
        using ID2D1Brush brush = grad.Radial
            ? dc.CreateRadialGradientBrush(new RadialGradientBrushProperties(V(grad.Start), Vector2.Zero, (float)grad.R1, (float)grad.R1), stops)
            : dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(V(grad.Start), V(grad.End)), stops);
        Begin(state);
        if (area != null)
        {
            using var g = Area(area, evenOdd);
            using var user = factory.CreateTransformedGeometry(g, M(inv));
            dc.Transform = M(ctm);
            dc.FillGeometry(user, brush);
        }
        else
        {
            // Paint the whole current clip: the target rectangle in user space.
            var w = TargetSize.Width > 0 ? TargetSize.Width : 4096; var h = TargetSize.Height > 0 ? TargetSize.Height : 4096;
            PointD[] corners = [inv.Apply(0, 0), inv.Apply(w, 0), inv.Apply(0, h), inv.Apply(w, h)];
            float x0 = (float)corners.Min(c => c.X), y0 = (float)corners.Min(c => c.Y), x1 = (float)corners.Max(c => c.X), y1 = (float)corners.Max(c => c.Y);
            dc.Transform = M(ctm);
            dc.FillRectangle(new Rect(x0, y0, x1 - x0, y1 - y0), brush);
        }
        dc.Transform = Matrix3x2.Identity;
        End();
    }

    /// <summary>Gradient stops with global alpha. A radial gradient starting at r0 &gt; 0 without "draws before start"
    /// is transparent inside r0 (CoreGraphics), done by remapping the stops onto 0...r1.</summary>
    ID2D1GradientStopCollection MakeStops(Gradient g, double alpha)
    {
        var list = new List<GradientStop>();
        double r0 = g.Radial && g.R1 > 0 ? Math.Clamp(g.R0 / g.R1, 0, 1) : 0;
        if (r0 > 0 && !g.ExtendBefore)
        {
            list.Add(new GradientStop { Position = 0, Color = new Color4(0, 0, 0, 0) });
            list.Add(new GradientStop { Position = (float)Math.Max(0, r0 - 1e-4), Color = new Color4(0, 0, 0, 0) });
        }
        foreach (var (pos, color) in g.Stops)
            list.Add(new GradientStop { Position = (float)(r0 + pos * (1 - r0)), Color = C(color, alpha) });
        if (!g.ExtendAfter)
        {
            float last = list[^1].Position;
            list.Add(new GradientStop { Position = Math.Min(1, last + 1e-4f), Color = new Color4(0, 0, 0, 0) });
        }
        return dc.CreateGradientStopCollection(list.ToArray(), Gamma.StandardRgb, ExtendMode.Clamp);
    }

    public void PushClip(PathData devicePath, bool evenOdd)
    {
        var g = Area(devicePath, evenOdd);
        clipGeometries.Push(g);
        dc.Transform = Matrix3x2.Identity;
        dc.PushLayer(new LayerParameters1
        {
            ContentBounds = new Rect(-1e6f, -1e6f, 2e6f, 2e6f), GeometricMask = g, MaskAntialiasMode = AntialiasMode.PerPrimitive,
            MaskTransform = Matrix3x2.Identity, Opacity = 1, LayerOptions = LayerOptions1.None,
        }, null!);   // no layer object: Direct2D manages it (Windows 8+)
    }

    public void PopClip()
    {
        dc.PopLayer();
        if (clipGeometries.Count > 0) clipGeometries.Pop().Dispose();
    }

    string Family(string font)
    {
        if (fontFallback.TryGetValue(font, out var f)) return f;
        using var col = dwrite.GetSystemFontCollection(false);
        bool exists = col.FindFamilyName(font, out _);
        // Mac: Arial Rounded MT Bold (ships with Office on Windows). Fallback: Segoe UI Bold (always present).
        f = exists ? font : "Segoe UI";
        fontFallback[font] = f;
        return f;
    }

    IDWriteTextFormat Format(string font, double size)
    {
        var key = (font, Math.Round(size, 2));
        if (formats.TryGetValue(key, out var tf)) return tf;
        string fam = Family(font);
        var weight = fam == font ? FontWeight.Normal : FontWeight.Bold;   // Arial Rounded MT Bold is a bold face already
        tf = dwrite.CreateTextFormat(fam, weight, FontStyle.Normal, FontStretch.Normal, (float)size);
        tf.WordWrapping = WordWrapping.NoWrap;
        formats[key] = tf;
        return tf;
    }

    public double MeasureText(string text, string font, double size)
    {
        using var layout = dwrite.CreateTextLayout(text, Format(font, size), 10000, 10000);
        return layout.Metrics.WidthIncludingTrailingWhitespace;
    }

    public void FillText(string text, string font, double size, PointD origin, FXColor color, Affine ctm, in DrawState state)
    {
        using var layout = dwrite.CreateTextLayout(text, Format(font, size), 10000, 10000);
        var lines = layout.LineMetrics;
        float baseline = lines.Length > 0 ? lines[0].Baseline : (float)(size * 0.8);
        Begin(state);
        dc.Transform = M(ctm);
        solid.Color = C(color, state.Alpha);
        dc.DrawTextLayout(new Vector2((float)origin.X, (float)(origin.Y - baseline)), layout, solid, DrawTextOptions.None);
        dc.Transform = Matrix3x2.Identity;
        End();
    }

    public void Clear() { /* the host clears its own layer targets */ }

    public void Dispose()
    {
        while (clipGeometries.Count > 0) clipGeometries.Pop().Dispose();
        foreach (var s in strokeStyles.Values) s.Dispose();
        foreach (var f in formats.Values) f.Dispose();
        solid.Dispose();
    }
}
