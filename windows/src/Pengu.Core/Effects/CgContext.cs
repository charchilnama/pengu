namespace Pengu.Core.Effects;

// PHASE 8 (D9b: Direct2D). The Mac effects overlay draws with CoreGraphics. To port the scenes almost line by line, this
// is a pure C# context with CoreGraphics' semantics (current path in device space, a state stack with CTM, colours, line
// style, alpha, blend mode, shadow and clip, gradients that paint the clip area, text). It turns every drawing call into
// a device-space command for an IDrawSink: Direct2D on screen (Pengu.Render.D2DSink), a recorder in tests.
// Coordinates are y-down (the Mac view is flipped), so the scene code reads exactly like the Swift.

/// <summary>CGAffineTransform: x' = a x + c y + tx, y' = b x + d y + ty.</summary>
public readonly record struct Affine(double A, double B, double C, double D, double Tx, double Ty)
{
    public static readonly Affine Identity = new(1, 0, 0, 1, 0, 0);

    public PointD Apply(double x, double y) => new(A * x + C * y + Tx, B * x + D * y + Ty);
    public PointD Apply(PointD p) => Apply(p.X, p.Y);

    /// <summary>CoreGraphics concatenation (translateBy / rotate / scaleBy): <paramref name="t"/> is applied to user
    /// points first, then this transform.</summary>
    public Affine Prepend(Affine t) => new(
        A * t.A + C * t.B, B * t.A + D * t.B,
        A * t.C + C * t.D, B * t.C + D * t.D,
        A * t.Tx + C * t.Ty + Tx, B * t.Tx + D * t.Ty + Ty);

    public double Determinant => A * D - B * C;

    public Affine? Inverse()
    {
        double det = Determinant;
        if (Math.Abs(det) < 1e-12 || double.IsNaN(det)) return null;
        double ia = D / det, ib = -B / det, ic = -C / det, id = A / det;
        return new Affine(ia, ib, ic, id, -(ia * Tx + ic * Ty), -(ib * Tx + id * Ty));
    }

    public static Affine Translation(double x, double y) => new(1, 0, 0, 1, x, y);
    public static Affine Rotation(double a) { double c = Math.Cos(a), s = Math.Sin(a); return new(c, s, -s, c, 0, 0); }
    public static Affine Scaling(double x, double y) => new(x, 0, 0, y, 0, 0);
}

public enum LineCap { Butt, Round, Square }
public enum LineJoin { Miter, Round, Bevel }
/// <summary>CGPathDrawingMode.</summary>
public enum PathMode { Fill, EoFill, Stroke, FillStroke, EoFillStroke }
/// <summary>The CGBlendMode values the scenes use.</summary>
public enum BlendMode { Normal, PlusLighter }

public enum SegKind { Line, Quad, Cubic }

/// <summary>One segment; the end point is P1 (line), P2 (quad: P1 = control) or P3 (cubic: P1, P2 = controls).</summary>
public readonly record struct PathSeg(SegKind Kind, PointD P1, PointD P2 = default, PointD P3 = default)
{
    public PointD End => Kind switch { SegKind.Line => P1, SegKind.Quad => P2, _ => P3 };
}

public sealed class PathFigure
{
    public PointD Start;
    public readonly List<PathSeg> Segs = [];
    public bool Closed;
    public PathFigure Clone() { var f = new PathFigure { Start = Start, Closed = Closed }; f.Segs.AddRange(Segs); return f; }
}

/// <summary>A path's figures (device space once handed to a sink).</summary>
public sealed class PathData
{
    public readonly List<PathFigure> Figures = [];
    /// <summary>Set by replacePathWithStrokedPath: the path stands for this stroke's outline (stroke style + the CTM it
    /// was taken under). Filling it paints the stroke; clipping to it clips to the stroke area.</summary>
    public StrokeStyle? Outline;
    public Affine OutlineCtm = Affine.Identity;

    public bool IsEmpty => Figures.TrueForAll(f => f.Segs.Count == 0);
    public PathData Clone()
    {
        var p = new PathData { Outline = Outline, OutlineCtm = OutlineCtm };
        foreach (var f in Figures) p.Figures.Add(f.Clone());
        return p;
    }

    /// <summary>Device-space bounding box of all points (controls included; conservative).</summary>
    public RectD Bounds()
    {
        double x0 = double.MaxValue, y0 = double.MaxValue, x1 = double.MinValue, y1 = double.MinValue;
        void Add(PointD p) { x0 = Math.Min(x0, p.X); y0 = Math.Min(y0, p.Y); x1 = Math.Max(x1, p.X); y1 = Math.Max(y1, p.Y); }
        foreach (var f in Figures)
        {
            if (f.Segs.Count == 0) continue;
            Add(f.Start);
            foreach (var s in f.Segs) { Add(s.P1); if (s.Kind != SegKind.Line) Add(s.P2); if (s.Kind == SegKind.Cubic) Add(s.P3); }
        }
        return x0 > x1 ? new RectD(0, 0, 0, 0) : new RectD(x0, y0, x1 - x0, y1 - y0);
    }
}

/// <summary>A reusable path built in its own coordinates (CGPath), added to the context with <see cref="CgContext.AddPath"/>.</summary>
public sealed class CgPath
{
    internal readonly PathData Data = new();
    PathFigure? cur;

    public CgPath MoveTo(double x, double y) { cur = new PathFigure { Start = new(x, y) }; Data.Figures.Add(cur); return this; }
    public CgPath LineTo(double x, double y) { Ensure(x, y); cur!.Segs.Add(new PathSeg(SegKind.Line, new(x, y))); return this; }
    public CgPath QuadTo(double cx, double cy, double x, double y) { Ensure(cx, cy); cur!.Segs.Add(new PathSeg(SegKind.Quad, new(cx, cy), new(x, y))); return this; }
    public CgPath CurveTo(double c1x, double c1y, double c2x, double c2y, double x, double y)
    { Ensure(c1x, c1y); cur!.Segs.Add(new PathSeg(SegKind.Cubic, new(c1x, c1y), new(c2x, c2y), new(x, y))); return this; }
    public CgPath Close() { if (cur != null) { cur.Closed = true; cur = null; } return this; }
    void Ensure(double x, double y) { if (cur == null) MoveTo(x, y); }

    /// <summary>CGPath(roundedRect:cornerWidth:cornerHeight:transform: nil).</summary>
    public static CgPath RoundedRect(RectD r, double cw, double ch)
    {
        cw = Math.Clamp(cw, 0, r.Width / 2); ch = Math.Clamp(ch, 0, r.Height / 2);
        const double k = 0.5522847498307936;   // cubic Bezier circle constant
        double x0 = r.X, y0 = r.Y, x1 = r.X + r.Width, y1 = r.Y + r.Height;
        var p = new CgPath().MoveTo(x0 + cw, y0)
            .LineTo(x1 - cw, y0).CurveTo(x1 - cw + cw * k, y0, x1, y0 + ch - ch * k, x1, y0 + ch)
            .LineTo(x1, y1 - ch).CurveTo(x1, y1 - ch + ch * k, x1 - cw + cw * k, y1, x1 - cw, y1)
            .LineTo(x0 + cw, y1).CurveTo(x0 + cw - cw * k, y1, x0, y1 - ch + ch * k, x0, y1 - ch)
            .LineTo(x0, y0 + ch).CurveTo(x0, y0 + ch - ch * k, x0 + cw - cw * k, y0, x0 + cw, y0);
        p.Data.Figures[^1].Closed = true;
        p.cur = null;
        return p;
    }
}

public readonly record struct StrokeStyle(double Width, LineCap Cap, LineJoin Join, double MiterLimit = 10);

/// <summary>A drop shadow (CGContext.setShadow). Offsets and blur are in DEVICE units, y down.</summary>
public readonly record struct ShadowSpec(double Dx, double Dy, double Blur, FXColor Color);

/// <summary>Per-draw state the sink needs (global alpha, blend mode, shadow).</summary>
public readonly record struct DrawState(double Alpha, BlendMode Blend, ShadowSpec? Shadow);

/// <summary>A gradient in USER space (the sink paints it with <c>ctm</c>). Radial gradients are concentric (the scenes
/// only use one centre). ExtendBefore / ExtendAfter = CGGradientDrawingOptions.</summary>
public sealed record Gradient(bool Radial, IReadOnlyList<(double Pos, FXColor Color)> Stops, PointD Start, PointD End,
                              double R0, double R1, bool ExtendBefore, bool ExtendAfter);

/// <summary>Where a <see cref="CgContext"/> sends device-space drawing (Direct2D on screen, a recorder in tests).</summary>
public interface IDrawSink
{
    void Fill(PathData devicePath, bool evenOdd, FXColor color, in DrawState state);
    /// <summary>Stroke the device-space path with a pen of <paramref name="style"/> in the user space of <paramref name="ctm"/>
    /// (so a non-uniform scale or a rotation shapes the pen like CoreGraphics does).</summary>
    void Stroke(PathData devicePath, FXColor color, StrokeStyle style, Affine ctm, in DrawState state);
    /// <summary>Paint a gradient. <paramref name="area"/> = a device path (or its stroke outline) to fill with it; null =
    /// the whole current clip.</summary>
    void FillGradient(PathData? area, bool evenOdd, Gradient g, Affine ctm, in DrawState state);
    /// <summary>Intersect the clip with a device path. When <see cref="PathData.Outline"/> is set (and for a gradient
    /// area too), the region is that stroke's outline, widened with <see cref="PathData.OutlineCtm"/>.</summary>
    void PushClip(PathData devicePath, bool evenOdd);
    void PopClip();
    /// <summary>Left baseline origin in user space; the sink draws with <paramref name="ctm"/>.</summary>
    void FillText(string text, string font, double size, PointD origin, FXColor color, Affine ctm, in DrawState state);
    /// <summary>Typographic advance width in user units (CTLineGetTypographicBounds).</summary>
    double MeasureText(string text, string font, double size);
    void Clear();
}

/// <summary>A CGContext-like drawing context (method names follow the Swift calls). Not thread-safe; one per layer draw.</summary>
public sealed class CgContext
{
    sealed class GState
    {
        public Affine Ctm = Affine.Identity;
        public FXColor Fill = FXColor.Black, Stroke = FXColor.Black;
        public double LineWidth = 1, MiterLimit = 10;
        public LineCap Cap = LineCap.Butt;
        public LineJoin Join = LineJoin.Miter;
        public double Alpha = 1;
        public BlendMode Blend = BlendMode.Normal;
        public ShadowSpec? Shadow;
        /// <summary>Clips added at THIS level (outer levels keep theirs).</summary>
        public readonly List<ClipEntry> Clips = [];
        public GState Copy() => new()
        {
            Ctm = Ctm, Fill = Fill, Stroke = Stroke, LineWidth = LineWidth, MiterLimit = MiterLimit, Cap = Cap, Join = Join,
            Alpha = Alpha, Blend = Blend, Shadow = Shadow,
        };
    }

    /// <summary>A clip is handed to the sink lazily: the common "add a circle, clip, draw a gradient, restore" pattern then
    /// becomes one gradient fill of the circle instead of a clip layer.</summary>
    sealed class ClipEntry { public required PathData Path; public bool EvenOdd; public bool Pushed; }

    readonly IDrawSink sink;
    readonly List<GState> stack = [new GState()];
    PathData path = new();
    PathFigure? fig;
    PointD current;
    bool hasCurrent;

    public CgContext(IDrawSink sink) { this.sink = sink; }

    GState S => stack[^1];
    DrawState Ds => new(S.Alpha, S.Blend, S.Shadow);

    // ---- state ----

    public void SaveGState() => stack.Add(S.Copy());

    public void RestoreGState()
    {
        if (stack.Count <= 1) return;   // CoreGraphics ignores an unbalanced restore
        var top = stack[^1];
        for (int i = top.Clips.Count - 1; i >= 0; i--) if (top.Clips[i].Pushed) sink.PopClip();
        stack.RemoveAt(stack.Count - 1);
    }

    /// <summary>Restores every saved state (end of a layer draw).</summary>
    public void Finish() { while (stack.Count > 1) RestoreGState(); foreach (var c in Enumerable.Reverse(S.Clips)) if (c.Pushed) sink.PopClip(); S.Clips.Clear(); }

    public Affine Ctm => S.Ctm;
    public void ConcatCtm(Affine t) => S.Ctm = S.Ctm.Prepend(t);
    public void TranslateBy(double x, double y) => ConcatCtm(Affine.Translation(x, y));
    public void Rotate(double angle) => ConcatCtm(Affine.Rotation(angle));
    public void ScaleBy(double x, double y) => ConcatCtm(Affine.Scaling(x, y));

    public void SetFillColor(FXColor c) => S.Fill = c;
    public void SetStrokeColor(FXColor c) => S.Stroke = c;
    public void SetLineWidth(double w) => S.LineWidth = w;
    public void SetLineCap(LineCap c) => S.Cap = c;
    public void SetLineJoin(LineJoin j) => S.Join = j;
    public void SetMiterLimit(double m) => S.MiterLimit = m;
    /// <summary>CGContext.setAlpha: REPLACES the global alpha of this state (not multiplied).</summary>
    public void SetAlpha(double a) => S.Alpha = Math.Clamp(a, 0, 1);
    public void SetBlendMode(BlendMode b) => S.Blend = b;
    /// <summary>Device-space offset (y down) and blur; null colour = no shadow.</summary>
    public void SetShadow(double dx, double dy, double blur, FXColor? color) =>
        S.Shadow = color is { } c && c.A > 0 ? new ShadowSpec(dx, dy, Math.Max(0, blur), c) : null;

    // ---- path ----

    public void BeginPath() { path = new PathData(); fig = null; hasCurrent = false; }

    public bool IsPathEmpty => path.IsEmpty;

    public void Move(double x, double y)
    {
        var p = S.Ctm.Apply(x, y);
        fig = new PathFigure { Start = p };
        path.Figures.Add(fig);
        current = p; hasCurrent = true;
    }
    public void Move(PointD p) => Move(p.X, p.Y);

    public void AddLine(double x, double y)
    {
        if (!hasCurrent) { Move(x, y); return; }   // CoreGraphics would warn; starting a figure is the forgiving choice
        EnsureFigure();
        var p = S.Ctm.Apply(x, y);
        fig!.Segs.Add(new PathSeg(SegKind.Line, p));
        current = p;
    }
    public void AddLine(PointD p) => AddLine(p.X, p.Y);

    /// <summary>addQuadCurve(to: (x, y), control: (cx, cy)).</summary>
    public void AddQuadCurve(double x, double y, double cx, double cy)
    {
        if (!hasCurrent) Move(cx, cy);
        EnsureFigure();
        var c = S.Ctm.Apply(cx, cy); var p = S.Ctm.Apply(x, y);
        fig!.Segs.Add(new PathSeg(SegKind.Quad, c, p));
        current = p;
    }
    public void AddQuadCurve(PointD to, PointD control) => AddQuadCurve(to.X, to.Y, control.X, control.Y);

    /// <summary>addCurve(to: (x, y), control1: (c1x, c1y), control2: (c2x, c2y)).</summary>
    public void AddCurve(double x, double y, double c1x, double c1y, double c2x, double c2y)
    {
        if (!hasCurrent) Move(c1x, c1y);
        EnsureFigure();
        var a = S.Ctm.Apply(c1x, c1y); var b = S.Ctm.Apply(c2x, c2y); var p = S.Ctm.Apply(x, y);
        fig!.Segs.Add(new PathSeg(SegKind.Cubic, a, b, p));
        current = p;
    }
    public void AddCurve(PointD to, PointD control1, PointD control2) => AddCurve(to.X, to.Y, control1.X, control1.Y, control2.X, control2.Y);

    public void ClosePath()
    {
        if (fig == null) return;
        fig.Closed = true;
        current = fig.Start;
        // A following addLine continues from the start point in a NEW figure (CoreGraphics behaviour).
        fig = null;
    }

    void EnsureFigure()
    {
        if (fig != null) return;
        fig = new PathFigure { Start = current };
        path.Figures.Add(fig);
    }

    /// <summary>addArc(center:radius:startAngle:endAngle:clockwise:). Angles in radians in user space; clockwise = false
    /// sweeps with increasing angle (which looks clockwise on the y-down canvas, as on the Mac's flipped view). Adds a
    /// line from the current point to the arc start, or starts a figure there.</summary>
    public void AddArc(double cx, double cy, double radius, double startAngle, double endAngle, bool clockwise)
    {
        double sweep = endAngle - startAngle;
        if (!clockwise) { while (sweep < 0) sweep += 2 * Math.PI; if (sweep > 2 * Math.PI) sweep %= 2 * Math.PI; }
        else { while (sweep > 0) sweep -= 2 * Math.PI; if (sweep < -2 * Math.PI) sweep %= 2 * Math.PI; }
        double sx = cx + radius * Math.Cos(startAngle), sy = cy + radius * Math.Sin(startAngle);
        if (hasCurrent && fig != null) AddLine(sx, sy); else Move(sx, sy);
        if (Math.Abs(sweep) < 1e-12 || radius == 0) return;
        int n = Math.Max(1, (int)Math.Ceiling(Math.Abs(sweep) / (Math.PI / 2) - 1e-9));
        double step = sweep / n, a0 = startAngle;
        for (int i = 0; i < n; i++)
        {
            double a1 = a0 + step, k = 4.0 / 3.0 * Math.Tan((a1 - a0) / 4);
            double x0 = Math.Cos(a0), y0 = Math.Sin(a0), x1 = Math.Cos(a1), y1 = Math.Sin(a1);
            AddCurve(cx + radius * x1, cy + radius * y1,
                     cx + radius * (x0 - k * y0), cy + radius * (y0 + k * x0),
                     cx + radius * (x1 + k * y1), cy + radius * (y1 - k * x1));
            a0 = a1;
        }
    }
    public void AddArc(PointD center, double radius, double startAngle, double endAngle, bool clockwise) =>
        AddArc(center.X, center.Y, radius, startAngle, endAngle, clockwise);

    /// <summary>addRect: a new closed figure (x, y) -> (x + w, y) -> (x + w, y + h) -> (x, y + h).</summary>
    public void AddRect(RectD r)
    {
        Move(r.X, r.Y); AddLine(r.X + r.Width, r.Y); AddLine(r.X + r.Width, r.Y + r.Height); AddLine(r.X, r.Y + r.Height); ClosePath();
    }
    public void AddRect(double x, double y, double w, double h) => AddRect(new RectD(x, y, w, h));

    /// <summary>addEllipse(in:): a new closed figure of four cubic curves.</summary>
    public void AddEllipse(RectD r)
    {
        const double k = 0.5522847498307936;
        double cx = r.X + r.Width / 2, cy = r.Y + r.Height / 2, rx = r.Width / 2, ry = r.Height / 2;
        Move(cx + rx, cy);
        AddCurve(cx, cy + ry, cx + rx, cy + ry * k, cx + rx * k, cy + ry);
        AddCurve(cx - rx, cy, cx - rx * k, cy + ry, cx - rx, cy + ry * k);
        AddCurve(cx, cy - ry, cx - rx, cy - ry * k, cx - rx * k, cy - ry);
        AddCurve(cx + rx, cy, cx + rx * k, cy - ry, cx + rx, cy - ry * k);
        ClosePath();
    }
    public void AddEllipse(double x, double y, double w, double h) => AddEllipse(new RectD(x, y, w, h));

    /// <summary>addPath(CGPath): its figures under the current transform.</summary>
    public void AddPath(CgPath p)
    {
        foreach (var f in p.Data.Figures)
        {
            if (f.Segs.Count == 0) continue;
            Move(f.Start.X, f.Start.Y);
            foreach (var s in f.Segs)
                switch (s.Kind)
                {
                    case SegKind.Line: AddLine(s.P1.X, s.P1.Y); break;
                    case SegKind.Quad: AddQuadCurve(s.P2.X, s.P2.Y, s.P1.X, s.P1.Y); break;
                    default: AddCurve(s.P3.X, s.P3.Y, s.P1.X, s.P1.Y, s.P2.X, s.P2.Y); break;
                }
            if (f.Closed) ClosePath();
        }
    }

    /// <summary>replacePathWithStrokedPath(): the path now stands for its stroke outline (current line style and CTM).</summary>
    public void ReplacePathWithStrokedPath()
    {
        if (path.IsEmpty) return;
        path.Outline = new StrokeStyle(S.LineWidth, S.Cap, S.Join, S.MiterLimit);
        path.OutlineCtm = S.Ctm;
    }

    // ---- painting ----

    PathData TakePath()
    {
        var p = path;
        BeginPath();
        return p;
    }

    public void FillPath() => DrawPath(PathMode.Fill);
    public void FillPathEvenOdd() => DrawPath(PathMode.EoFill);
    public void StrokePath() => DrawPath(PathMode.Stroke);

    public void DrawPath(PathMode mode)
    {
        var p = TakePath();
        if (p.IsEmpty) return;
        FlushClips();
        var ds = Ds;
        bool fill = mode is PathMode.Fill or PathMode.EoFill or PathMode.FillStroke or PathMode.EoFillStroke;
        bool eo = mode is PathMode.EoFill or PathMode.EoFillStroke;
        bool stroke = mode is PathMode.Stroke or PathMode.FillStroke or PathMode.EoFillStroke;
        if (fill)
        {
            if (p.Outline is { } o) sink.Stroke(p, S.Fill, o, p.OutlineCtm, ds);
            else sink.Fill(p, eo, S.Fill, ds);
        }
        if (stroke)
        {
            // CoreGraphics draws fill + stroke as one object for the shadow; the sink gets the shadow on the fill only.
            var sds = fill ? ds with { Shadow = null } : ds;
            sink.Stroke(p, S.Stroke, new StrokeStyle(S.LineWidth, S.Cap, S.Join, S.MiterLimit), S.Ctm, sds);
        }
    }

    /// <summary>fill(CGRect): paints the rectangle with the fill colour; the current path is not touched.</summary>
    public void FillRect(RectD r)
    {
        var keep = path; var keepFig = fig; var keepCur = current; var keepHas = hasCurrent;
        BeginPath(); AddRect(r);
        var p = TakePath();
        path = keep; fig = keepFig; current = keepCur; hasCurrent = keepHas;
        FlushClips();
        sink.Fill(p, false, S.Fill, Ds);
    }
    public void FillRect(double x, double y, double w, double h) => FillRect(new RectD(x, y, w, h));

    /// <summary>clip(): intersects the clip with the current path (nonzero), then clears the path.</summary>
    public void Clip(bool evenOdd = false)
    {
        var p = TakePath();
        if (p.Outline == null && p.IsEmpty) p = new PathData();   // clip to nothing: an empty path clips everything away
        S.Clips.Add(new ClipEntry { Path = p, EvenOdd = evenOdd });
    }

    /// <summary>drawLinearGradient(_:start:end:options:): paints the current clip.</summary>
    public void DrawLinearGradient(IReadOnlyList<(double Pos, FXColor Color)> stops, PointD start, PointD end, bool extendBefore = true, bool extendAfter = true) =>
        PaintGradient(new Gradient(false, stops, start, end, 0, 0, extendBefore, extendAfter));

    /// <summary>drawRadialGradient(_:startCenter:startRadius:endCenter:endRadius:options:) with one centre.</summary>
    public void DrawRadialGradient(IReadOnlyList<(double Pos, FXColor Color)> stops, PointD center, double r0, double r1, bool extendBefore = false, bool extendAfter = true) =>
        PaintGradient(new Gradient(true, stops, center, center, r0, r1, extendBefore, extendAfter));

    void PaintGradient(Gradient g)
    {
        // The last clip of this level, if not yet handed to the sink, becomes the gradient's area (one fill, no layer).
        var mine = S.Clips;
        ClipEntry? last = mine.Count > 0 && !mine[^1].Pushed ? mine[^1] : null;
        FlushClips(except: last);
        sink.FillGradient(last?.Path, last?.EvenOdd ?? false, g, S.Ctm, Ds);
    }

    /// <summary>Text drawn with its left baseline at (x, y) in user space (y down), in the fill colour of the call.</summary>
    public void FillText(string text, string font, double size, double x, double y, FXColor color)
    {
        if (string.IsNullOrEmpty(text) || size <= 0) return;
        FlushClips();
        sink.FillText(text, font, size, new PointD(x, y), color, S.Ctm, Ds);
    }

    public double MeasureText(string text, string font, double size) => sink.MeasureText(text, font, size);

    /// <summary>clear(bounds): the layer becomes transparent.</summary>
    public void Clear() => sink.Clear();

    void FlushClips(ClipEntry? except = null)
    {
        foreach (var st in stack)
            foreach (var c in st.Clips)
            {
                if (c.Pushed || ReferenceEquals(c, except)) continue;
                sink.PushClip(c.Path, c.EvenOdd);
                c.Pushed = true;
            }
    }
}
