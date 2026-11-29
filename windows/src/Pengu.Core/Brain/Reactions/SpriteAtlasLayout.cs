using System.Globalization;
using System.Text.RegularExpressions;

namespace Pengu.Core.Reactions;

/// <summary>
/// The layout half of Sources/Pengu/Render/SpriteAtlas.swift: one premultiplied RGBA atlas of 8 x 6 cells of 128 px,
/// cell index = SpriteKind raw value, each artwork filling a centred "content rect" whose aspect (w/h) comes from the
/// SVG viewBox in Resources/sprites/&lt;kindName&gt;.svg (or the Swift procedural fallback's aspect when a file is missing).
/// Pure: the pixels come from elsewhere (see the renderer's SpritePass).
/// </summary>
public sealed partial class SpriteAtlasLayout
{
    public const int CellPx = 128, Cols = 8, Rows = 6, Pad = 4;
    public const int WidthPx = Cols * CellPx, HeightPx = Rows * CellPx;

    readonly double[] aspects;
    /// <summary>True for kinds whose SVG was found and had a viewBox.</summary>
    public IReadOnlyList<bool> FromSvg { get; }

    public SpriteAtlasLayout(string? spriteFolder)
    {
        var kinds = Enum.GetValues<SpriteKind>();
        aspects = new double[kinds.Length];
        var fromSvg = new bool[kinds.Length];
        foreach (var k in kinds)
        {
            double? a = null;
            if (spriteFolder != null)
            {
                var path = Path.Combine(spriteFolder, Name(k) + ".svg");
                if (File.Exists(path) && ViewBox(File.ReadAllText(path)) is { } vb && vb.H > 0) a = vb.W / vb.H;
            }
            fromSvg[(int)k] = a.HasValue;
            aspects[(int)k] = a ?? FallbackAspect(k);
        }
        FromSvg = fromSvg;
    }

    /// <summary>Swift <c>String(describing: kind)</c>: the case name, lower camel case (also the SVG file name).</summary>
    public static string Name(SpriteKind k) { var n = k.ToString(); return char.ToLowerInvariant(n[0]) + n[1..]; }

    [GeneratedRegex("viewBox\\s*=\\s*\"[^\"]*\"")]
    private static partial Regex ViewBoxRx();

    /// <summary>width and height of an SVG viewBox (the Swift regex + number split).</summary>
    public static (double W, double H)? ViewBox(string svg)
    {
        var m = ViewBoxRx().Match(svg);
        if (!m.Success) return null;
        var nums = Regex.Split(m.Value, "[^0-9.\\-]+").Where(s => s.Length > 0)
            .Select(s => double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? (double?)d : null)
            .Where(d => d.HasValue).Select(d => d!.Value).ToArray();
        return nums.Length == 4 ? (nums[2], nums[3]) : null;
    }

    /// <summary>width / height of a sprite's artwork.</summary>
    public double Aspect(SpriteKind k) => aspects[(int)k];

    static double FallbackAspect(SpriteKind k) => k switch
    {
        SpriteKind.Question => 0.78, SpriteKind.Exclamation => 0.5, SpriteKind.Ellipsis => 1.6, SpriteKind.Hmm => 1.5,
        SpriteKind.Brrr => 1.5, SpriteKind.Note => 0.8, SpriteKind.Lightbulb => 0.8, SpriteKind.ThoughtBubble => 1.3,
        SpriteKind.SweatDrop => 0.7, SpriteKind.ColdDrop => 0.8, SpriteKind.Puff => 1.4, SpriteKind.DizzyStars => 1.7,
        SpriteKind.ConfettiRect => 0.5, SpriteKind.Streamer => 0.5, SpriteKind.Balloon => 0.8, SpriteKind.Keyboard => 1.6,
        SpriteKind.LaptopBack => 1.3, SpriteKind.PartyPopper => 0.95, SpriteKind.Banner => 2.4, SpriteKind.Spotlight => 0.67,
        SpriteKind.DiscoBall => 0.8, SpriteKind.PopText => 1.5,
        _ => 1.0,
    };

    /// <summary>Content rect of a kind in atlas pixels (top-left origin): x, y, w, h.</summary>
    public (double X, double Y, double W, double H) PixelRect(SpriteKind k)
    {
        double a = Aspect(k), m = CellPx - 2 * Pad;
        double w = Math.Min(m, m * a), h = Math.Min(m, m / a);
        double cx = (int)k % Cols * CellPx + CellPx / 2.0;
        double cy = (int)k / Cols * CellPx + CellPx / 2.0;
        return (cx - w / 2, cy - h / 2, w, h);
    }

    /// <summary>UV rectangle (u0, v0, u1, v1) of the artwork; v grows downward (texture row 0 = top).</summary>
    public (float U0, float V0, float U1, float V1) Cell(SpriteKind k)
    {
        var r = PixelRect(k);
        return ((float)(r.X / WidthPx), (float)(r.Y / HeightPx), (float)((r.X + r.W) / WidthPx), (float)((r.Y + r.H) / HeightPx));
    }
}
