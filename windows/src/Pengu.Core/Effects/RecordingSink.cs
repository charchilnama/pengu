namespace Pengu.Core.Effects;

/// <summary>PHASE 8. An IDrawSink that only records what was drawn (tests and headless runs of the scenes). Text width is
/// approximated (0.56 em per character), and no pixels are produced.</summary>
public sealed class RecordingSink : IDrawSink
{
    public int Fills, Strokes, Gradients, Texts, Clears;
    public int ClipDepth, MaxClipDepth, Pushes, Pops;
    public readonly List<string> TextsDrawn = [];
    /// <summary>Bounds of every painted device path (fills, strokes, gradient areas).</summary>
    public readonly List<RectD> PaintedBounds = [];
    /// <summary>True once any coordinate was NaN or infinite (a broken scene).</summary>
    public bool SawNonFinite;

    void Check(PathData p)
    {
        foreach (var f in p.Figures)
        {
            if (!Finite(f.Start)) SawNonFinite = true;
            foreach (var s in f.Segs) if (!Finite(s.P1) || !Finite(s.P2) || !Finite(s.P3)) SawNonFinite = true;
        }
        static bool Finite(PointD q) => double.IsFinite(q.X) && double.IsFinite(q.Y);
    }

    public void Fill(PathData devicePath, bool evenOdd, FXColor color, in DrawState state) { Check(devicePath); Fills++; PaintedBounds.Add(devicePath.Bounds()); }
    public void Stroke(PathData devicePath, FXColor color, StrokeStyle style, Affine ctm, in DrawState state) { Check(devicePath); Strokes++; PaintedBounds.Add(devicePath.Bounds()); }
    public void FillGradient(PathData? area, bool evenOdd, Gradient g, Affine ctm, in DrawState state)
    {
        if (area != null) { Check(area); PaintedBounds.Add(area.Bounds()); }
        if (!double.IsFinite(g.Start.X) || !double.IsFinite(g.Start.Y) || !double.IsFinite(g.End.X) || !double.IsFinite(g.End.Y)) SawNonFinite = true;
        Gradients++;
    }
    public void PushClip(PathData devicePath, bool evenOdd) { Check(devicePath); Pushes++; ClipDepth++; MaxClipDepth = Math.Max(MaxClipDepth, ClipDepth); }
    public void PopClip() { Pops++; ClipDepth--; }
    public void FillText(string text, string font, double size, PointD origin, FXColor color, Affine ctm, in DrawState state) { Texts++; TextsDrawn.Add(text); }
    public double MeasureText(string text, string font, double size) => text.Length * size * 0.56;
    public void Clear() => Clears++;
}
