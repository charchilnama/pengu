using Pengu.Core;
using Pengu.Core.Reactions;

namespace Pengu.Render;

/// <summary>
/// Where the sprite atlas pixels come from. Mac: SpriteAtlas.makeTexture rasterises Resources/sprites/*.svg with NSImage.
/// Windows: a baked premultiplied 1024 x 768 PNG next to the SVGs (<c>atlas.png</c>), if present; otherwise the
/// renderer falls back to the labelled development placeholder (<see cref="SpritePass.PlaceholderAtlas"/>).
/// </summary>
public static class SpriteAtlasFile
{
    public const string FileName = "atlas.png";

    public static (byte[]? Pixels, string Source) TryLoad(string spriteFolder)
    {
        var path = Path.Combine(spriteFolder, FileName);
        if (!File.Exists(path)) return (null, "none");
        var png = Png.Decode(File.ReadAllBytes(path));
        if (png.Width != SpriteAtlasLayout.WidthPx || png.Height != SpriteAtlasLayout.HeightPx)
            throw new InvalidDataException($"{FileName} must be {SpriteAtlasLayout.WidthPx} x {SpriteAtlasLayout.HeightPx}, is {png.Width} x {png.Height}");
        return (png.Rgba, FileName);
    }
}
