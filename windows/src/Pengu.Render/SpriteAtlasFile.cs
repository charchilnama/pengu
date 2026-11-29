using Pengu.Core;
using Pengu.Core.Reactions;
using Vortice.Direct3D11;

namespace Pengu.Render;

/// <summary>
/// Where the sprite atlas pixels come from. Mac: SpriteAtlas.makeTexture rasterises Resources/sprites/*.svg with NSImage.
/// Windows, in this order: a baked premultiplied 1024 x 768 PNG next to the SVGs (<c>atlas.png</c>, e.g. exported on the
/// Mac with SpriteAtlas.makeImage, pixel-identical), else the SVGs rasterised with Direct2D (<see cref="SvgAtlasBaker"/>),
/// else null (the renderer then uses the labelled development placeholder).
/// </summary>
public static class SpriteAtlasFile
{
    public const string FileName = "atlas.png";

    public static (byte[]? Pixels, string Source) Load(ID3D11Device device, string spriteFolder)
    {
        var path = Path.Combine(spriteFolder, FileName);
        if (File.Exists(path))
        {
            var png = Png.Decode(File.ReadAllBytes(path));
            if (png.Width != SpriteAtlasLayout.WidthPx || png.Height != SpriteAtlasLayout.HeightPx)
                throw new InvalidDataException($"{FileName} must be {SpriteAtlasLayout.WidthPx} x {SpriteAtlasLayout.HeightPx}, is {png.Width} x {png.Height}");
            return (png.Rgba, FileName);
        }
        if (!Directory.Exists(spriteFolder)) return (null, "none");
        try
        {
            var r = SvgAtlasBaker.Bake(device, spriteFolder, new SpriteAtlasLayout(spriteFolder));
            if (r.Missing.Count > 0) Console.Error.WriteLine($"\nsprite atlas: Direct2D could not draw {string.Join(", ", r.Missing)}");
            return (r.PremulRgba, r.Missing.Count == 0 ? "Direct2D SVG" : $"Direct2D SVG ({r.Missing.Count} missing)");
        }
        catch (Exception e)
        {
            Console.Error.WriteLine($"\nsprite atlas: Direct2D SVG failed ({e.Message}); using the placeholder");
            return (null, "none");
        }
    }
}
