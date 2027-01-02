using Pengu.Core;
using Pengu.Core.Reactions;

namespace Pengu.Render;

/// <summary>
/// The sprite atlas pixels: <c>windows/assets/atlas.png</c>, baked on the Mac with SpriteAtlas.makeImage (premultiplied
/// bytes, 8 x 14 cells of 128 px). The couple kinds are drawn in Swift code and have no SVG, so the Mac bake is the only
/// complete source. It is embedded in this assembly, so the app, the render tool and the tests all carry the same one.
/// </summary>
public static class SpriteAtlasFile
{
    public const string FileName = "atlas.png";

    /// <summary>Premultiplied RGBA8, row 0 = top, SpriteAtlasLayout.WidthPx x HeightPx.</summary>
    public static byte[] Load()
    {
        using var s = typeof(SpriteAtlasFile).Assembly.GetManifestResourceStream(FileName)
            ?? throw new InvalidOperationException($"embedded {FileName} missing");
        using var m = new MemoryStream();
        s.CopyTo(m);
        var png = Png.Decode(m.ToArray());
        if (png.Width != SpriteAtlasLayout.WidthPx || png.Height != SpriteAtlasLayout.HeightPx)
            throw new InvalidDataException($"{FileName} must be {SpriteAtlasLayout.WidthPx} x {SpriteAtlasLayout.HeightPx}, is {png.Width} x {png.Height}");
        return png.Rgba;
    }
}
