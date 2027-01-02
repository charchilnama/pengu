using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;
using Pengu.Render;
using Xunit;

namespace Pengu.Tests;

/// <summary>The Direct2D SVG sprite atlas (Windows stand-in for SpriteAtlas.makeTexture) and the 3D wardrobe thumbnails.</summary>
public class SpriteAtlasTests
{
    static string Sprites => Path.Combine(Repo.Root, "Resources", "sprites");

    [Fact]
    public void SizeRoot_ReplacesTheRootSizeOnly()
    {
        const string svg = "<svg xmlns=\"x\" viewBox=\"0 0 192 128\" width=\"192\" height=\"128\"><rect width=\"5\" height=\"6\"/></svg>";
        var o = SvgAtlasBaker.SizeRoot(svg, 120, 80);
        Assert.Equal("<svg width=\"120\" height=\"80\" xmlns=\"x\" viewBox=\"0 0 192 128\"><rect width=\"5\" height=\"6\"/></svg>", o);
        Assert.Contains("width=\"12.5\"", SvgAtlasBaker.SizeRoot("<svg viewBox=\"0 0 1 1\"></svg>", 12.5, 3));
    }

    [Fact]
    public void Direct2DBake_DrawsEveryKindInsideItsCell()
    {
        var (device, _) = GpuDevice.Create(warp: true);
        using (device)
        {
            var layout = new SpriteAtlasLayout(Sprites);
            var r = SvgAtlasBaker.Bake(device, Sprites, layout);
            // The couple kinds have no SVG (the Mac draws them in code); they come from the baked windows/assets/atlas.png.
            Assert.Equal(Enum.GetValues<SpriteKind>().Where(k => !layout.FromSvg[(int)k]).Select(SpriteAtlasLayout.Name), r.Missing);
            int W = SpriteAtlasLayout.WidthPx;
            foreach (var k in Enum.GetValues<SpriteKind>().Where(k => layout.FromSvg[(int)k]))
            {
                var rect = layout.PixelRect(k);
                int inside = 0, outside = 0;
                int cx0 = (int)k % SpriteAtlasLayout.Cols * SpriteAtlasLayout.CellPx, cy0 = (int)k / SpriteAtlasLayout.Cols * SpriteAtlasLayout.CellPx;
                for (int y = cy0; y < cy0 + SpriteAtlasLayout.CellPx; y++)
                    for (int x = cx0; x < cx0 + SpriteAtlasLayout.CellPx; x++)
                    {
                        if (r.PremulRgba[(y * W + x) * 4 + 3] < 8) continue;
                        bool inRect = x >= rect.X - 1 && x < rect.X + rect.W + 1 && y >= rect.Y - 1 && y < rect.Y + rect.H + 1;
                        if (inRect) inside++; else outside++;
                    }
                Assert.True(inside > 150, $"{SpriteAtlasLayout.Name(k)}: drawn ({inside} px)");
                Assert.True(outside == 0, $"{SpriteAtlasLayout.Name(k)}: {outside} px outside its content rect");
            }
            // premultiplied: no channel above alpha
            for (int i = 0; i < r.PremulRgba.Length; i += 4)
                Assert.True(r.PremulRgba[i] <= r.PremulRgba[i + 3] + 1 && r.PremulRgba[i + 1] <= r.PremulRgba[i + 3] + 1 && r.PremulRgba[i + 2] <= r.PremulRgba[i + 3] + 1);
        }
    }

    [Fact]
    public void RendererUsesTheDirect2DAtlas_AndThumbnailsRender()
    {
        var (device, _) = GpuDevice.Create(warp: true);
        using (device)
        using (var r = new PenguinRenderer(device, Repo.Assets))
        using (var t = new OffscreenTarget(device, OutfitThumbnail.Width, OutfitThumbnail.Height))
        {
            Assert.Equal(SpriteAtlasFile.FileName, r.Sprites.AtlasSource);
            // a couple kind has no SVG: it only shows up if the renderer really loaded the Mac-baked atlas
            var eye = new System.Numerics.Vector3(0, 0, 6);
            var vp = Mat4.Perspective(30, (float)t.Width / t.Height, 0.1f, 100) * Mat4.LookAt(eye, System.Numerics.Vector3.Zero);
            int Visible(params ReactionSprite[] sprites)
            {
                r.Scene.Sprites.Clear(); r.Scene.Sprites.AddRange(sprites);
                r.Scene.Shadow = false; r.Scene.Pose["root"] = r.Scene.RestPose("root")!.Value with { Position = new(0, 100, 0) };   // penguin out of view
                t.Clear();
                r.Encode(t.Rtv, t.Dsv, t.Width, t.Height, vp, eye);
                var px = t.ReadBgra();
                r.Scene.Shadow = true; r.Scene.Pose.Clear(); r.Scene.Sprites.Clear();
                int n = 0;
                for (int i = 3; i < px.Length; i += 4) if (px[i] > 127) n++;
                return n;
            }
            Assert.Equal(0, Visible());
            Assert.True(Visible(new ReactionSprite(SpriteKind.HairBowProp) { Anchor = SpriteAnchor.World, Size = 1.5 }) > 200, "couple sprite drawn from the baked atlas");
            r.Scene.Sprites.Add(new ReactionSprite(SpriteKind.Heart));
            foreach (var id in OutfitMeshes.Ids)
            {
                var bgra = OutfitThumbnail.Render(r, t, id);
                int covered = 0;
                for (int i = 3; i < bgra.Length; i += 4) if (bgra[i] > 127) covered++;
                Assert.True(covered > bgra.Length / 4 / 10, $"{id} thumbnail shows something ({covered} px)");
            }
            Assert.Single(r.Scene.Sprites);        // state restored
            Assert.Empty(r.Scene.Outfit);
        }
    }
}
