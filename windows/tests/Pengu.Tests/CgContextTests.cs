using Pengu.Core;
using Pengu.Core.Effects;
using Xunit;

namespace Pengu.Tests;

/// <summary>PHASE 8: the CoreGraphics-semantics context the effects scenes are ported against.</summary>
public class CgContextTests
{
    sealed class Probe : IDrawSink
    {
        public readonly List<(string Op, PathData? Path, DrawState State, Affine Ctm, object? Extra)> Ops = [];
        public void Fill(PathData p, bool eo, FXColor c, in DrawState s) => Ops.Add(("fill", p, s, Affine.Identity, c));
        public void Stroke(PathData p, FXColor c, StrokeStyle st, Affine ctm, in DrawState s) => Ops.Add(("stroke", p, s, ctm, st));
        public void FillGradient(PathData? a, bool eo, Gradient g, Affine ctm, in DrawState s) => Ops.Add(("gradient", a, s, ctm, g));
        public void PushClip(PathData p, bool eo) => Ops.Add(("push", p, default, Affine.Identity, null));
        public void PopClip() => Ops.Add(("pop", null, default, Affine.Identity, null));
        public void FillText(string t, string f, double size, PointD o, FXColor c, Affine ctm, in DrawState s) => Ops.Add(("text", null, s, ctm, t));
        public double MeasureText(string t, string f, double size) => t.Length * size * 0.5;
        public void Clear() => Ops.Add(("clear", null, default, Affine.Identity, null));
    }

    static void Near(double a, double b, double tol = 1e-9) => Assert.InRange(a, b - tol, b + tol);

    [Fact]
    public void TransformsApplyInCoreGraphicsOrder()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.TranslateBy(10, 20); c.Rotate(Math.PI / 2); c.ScaleBy(2, 2);
        c.Move(1, 0); c.AddLine(0, 1); c.StrokePath();
        var f = p.Ops.Single().Path!.Figures.Single();
        // (1,0) -> scale (2,0) -> rotate 90 (0,2) -> translate (10,22)
        Near(f.Start.X, 10); Near(f.Start.Y, 22);
        // (0,1) -> (0,2) -> (-2,0) -> (8,20)
        Near(f.Segs[0].End.X, 8); Near(f.Segs[0].End.Y, 20);
    }

    [Fact]
    public void AffineInverseRoundTrips()
    {
        var a = Affine.Identity.Prepend(Affine.Translation(3, -4)).Prepend(Affine.Rotation(0.7)).Prepend(Affine.Scaling(2, 0.5));
        var inv = a.Inverse()!.Value;
        var q = inv.Apply(a.Apply(5, 7));
        Near(q.X, 5, 1e-9); Near(q.Y, 7, 1e-9);
        Assert.Null(Affine.Scaling(0, 1).Inverse());
    }

    [Fact]
    public void ArcSweepsWithIncreasingAngleWhenNotClockwise()
    {
        var p = new Probe(); var c = new CgContext(p);
        // Props.swift canopy reflection: from pi to 0, clockwise false = over the top (y negative on the y-down canvas).
        c.BeginPath(); c.AddArc(0, 0, 10, Math.PI, 0, clockwise: false); c.StrokePath();
        var fig = p.Ops.Single().Path!.Figures.Single();
        Near(fig.Start.X, -10, 1e-9); Near(fig.Start.Y, 0, 1e-9);
        Near(fig.Segs[^1].End.X, 10, 1e-9); Near(fig.Segs[^1].End.Y, 0, 1e-6);
        var mid = fig.Segs[0].End;   // after the first quarter: at angle 3pi/2 = (0, -10)
        Near(mid.X, 0, 1e-9); Near(mid.Y, -10, 1e-9);
        // A full circle bounds the expected box.
        var p2 = new Probe(); var c2 = new CgContext(p2);
        c2.AddArc(5, 5, 3, 0, 2 * Math.PI, false); c2.FillPath();
        var b = p2.Ops.Single().Path!.Bounds();
        Assert.InRange(b.X, 1.9, 2.01); Assert.InRange(b.MaxX, 7.99, 8.1);
    }

    [Fact]
    public void ArcStartsWithALineFromTheCurrentPoint()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.Move(0, 0); c.AddArc(10, 0, 5, Math.PI, 0, false); c.StrokePath();
        var fig = p.Ops.Single().Path!.Figures.Single();
        Assert.Equal(SegKind.Line, fig.Segs[0].Kind);
        Near(fig.Segs[0].End.X, 5); Near(fig.Segs[0].End.Y, 0, 1e-9);
    }

    [Fact]
    public void GradientIntoALazyClipIsOneFillAndClipsBalance()
    {
        var p = new Probe(); var c = new CgContext(p);
        Art.Circle(c, 10, 10, 5);
        Art.FillRadial(c, [(0, FXColor.White), (1, FXColor.White.Alpha(0))], new PointD(10, 10), 0, 5);
        Assert.Equal(["gradient"], p.Ops.Select(o => o.Op));
        Assert.NotNull(p.Ops[0].Path);   // the circle is the gradient's area: no clip layer needed

        // A clip followed by ordinary drawing is pushed once and popped on restore.
        var p2 = new Probe(); var c2 = new CgContext(p2);
        c2.SaveGState(); c2.AddRect(0, 0, 10, 10); c2.Clip();
        c2.AddRect(2, 2, 3, 3); c2.FillPath();
        c2.AddRect(4, 4, 3, 3); c2.FillPath();
        c2.RestoreGState();
        Assert.Equal(["push", "fill", "fill", "pop"], p2.Ops.Select(o => o.Op));
    }

    [Fact]
    public void NestedClipsPopInReverseOrder()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.SaveGState(); c.AddRect(0, 0, 10, 10); c.Clip();
        c.SaveGState(); c.AddRect(1, 1, 5, 5); c.Clip();
        c.AddRect(2, 2, 1, 1); c.FillPath();
        c.RestoreGState();
        c.AddRect(3, 3, 1, 1); c.FillPath();
        c.RestoreGState();
        Assert.Equal(["push", "push", "fill", "pop", "fill", "pop"], p.Ops.Select(o => o.Op));
        // Unbalanced restores are ignored; Finish pops what is left.
        var p2 = new Probe(); var c2 = new CgContext(p2);
        c2.RestoreGState();
        c2.SaveGState(); c2.AddRect(0, 0, 1, 1); c2.Clip(); c2.AddRect(0, 0, 1, 1); c2.FillPath();
        c2.Finish();
        Assert.Equal(1, p2.Ops.Count(o => o.Op == "push"));
        Assert.Equal(1, p2.Ops.Count(o => o.Op == "pop"));
    }

    [Fact]
    public void AlphaReplacesAndIsRestored()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.SetAlpha(0.5);
        c.SaveGState(); c.SetAlpha(0.8); c.AddRect(0, 0, 1, 1); c.FillPath(); c.RestoreGState();
        c.AddRect(0, 0, 1, 1); c.FillPath();
        Assert.Equal(0.8, p.Ops[0].State.Alpha);   // CGContext.setAlpha replaces the global alpha
        Assert.Equal(0.5, p.Ops[1].State.Alpha);
    }

    [Fact]
    public void FillRectKeepsTheCurrentPath()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.Move(0, 0); c.AddLine(5, 0);
        c.FillRect(new RectD(0, 0, 2, 2));
        c.StrokePath();
        Assert.Equal(["fill", "stroke"], p.Ops.Select(o => o.Op));
        Assert.Single(p.Ops[1].Path!.Figures);
        Near(p.Ops[1].Path!.Figures[0].Segs[0].End.X, 5);
    }

    [Fact]
    public void StrokedPathOutlineIsPaintedAsAStroke()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.SetLineWidth(3); c.SetLineCap(LineCap.Round);
        c.Move(0, 0); c.AddLine(10, 0); c.ReplacePathWithStrokedPath(); c.FillPath();
        var op = p.Ops.Single();
        Assert.Equal("stroke", op.Op);
        Assert.Equal(3, ((StrokeStyle)op.Extra!).Width);
        Assert.Equal(LineCap.Round, ((StrokeStyle)op.Extra!).Cap);
    }

    [Fact]
    public void FillStrokeShadowGoesOnTheFillOnly()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.SetShadow(0, 3, 6, new FXColor(0, 0, 0, 0.3));
        c.AddRect(0, 0, 4, 4); c.DrawPath(PathMode.FillStroke);
        Assert.NotNull(p.Ops[0].State.Shadow);
        Assert.Null(p.Ops[1].State.Shadow);
        c.SetShadow(0, 0, 0, null);
        c.AddRect(0, 0, 4, 4); c.FillPath();
        Assert.Null(p.Ops[2].State.Shadow);
    }

    [Fact]
    public void RoundedRectAndEllipseHaveTheirBounds()
    {
        var p = new Probe(); var c = new CgContext(p);
        c.AddPath(CgPath.RoundedRect(new RectD(-24, -15, 48, 31), 12, 12)); c.FillPath();
        c.AddEllipse(new RectD(1, 2, 10, 4)); c.FillPath();
        var r = p.Ops[0].Path!.Bounds();
        Near(r.X, -24); Near(r.Y, -15); Near(r.MaxX, 24); Near(r.MaxY, 16);
        Assert.True(p.Ops[0].Path!.Figures[0].Closed);
        var e = p.Ops[1].Path!.Bounds();
        Near(e.X, 1); Near(e.MaxX, 11); Near(e.Y, 2); Near(e.MaxY, 6);
    }

    [Fact]
    public void ComicTextDrawsItsBubbleAndText()
    {
        var sink = new RecordingSink(); var c = new CgContext(sink);
        Art.ComicText(c, "boing!", 200, 120, 0.1, 20, 0.5);
        Assert.Equal(["boing!"], sink.TextsDrawn);
        Assert.True(sink.Fills + sink.Strokes >= 2);
        Assert.Equal(0, sink.ClipDepth);
        var none = new RecordingSink(); Art.ComicText(new CgContext(none), "x", 0, 0, 0, 20, 1.5);
        Assert.Equal(0, none.Texts);   // outside 0...1 nothing is drawn
    }
}
