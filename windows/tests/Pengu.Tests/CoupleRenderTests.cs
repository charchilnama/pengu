using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;
using Xunit;

namespace Pengu.Tests;

/// <summary>The GPU-independent half of couple mode rendering: baked atlas, face draws, pink fur, role outfit, brain wiring.</summary>
public class CoupleRenderTests
{
    static PenguinScene Scene() => new(Glb.Load(Path.Combine(Repo.Assets, "blockout.glb")), FurParams.Load(Path.Combine(Repo.Assets, "params.json")));

    [Fact]
    public void BakedAtlas_HasEveryKindInItsContentRect()
    {
        var png = Png.Decode(File.ReadAllBytes(Path.Combine(Repo.Root, "windows", "assets", "atlas.png")));
        Assert.Equal((SpriteAtlasLayout.WidthPx, SpriteAtlasLayout.HeightPx), (png.Width, png.Height));
        var layout = new SpriteAtlasLayout(Path.Combine(Repo.Root, "Resources", "sprites"));
        foreach (var k in Enum.GetValues<SpriteKind>())
        {
            var rect = layout.PixelRect(k);
            int cx = (int)k % SpriteAtlasLayout.Cols * SpriteAtlasLayout.CellPx, cy = (int)k / SpriteAtlasLayout.Cols * SpriteAtlasLayout.CellPx;
            int inside = 0, outside = 0;
            for (int y = cy; y < cy + SpriteAtlasLayout.CellPx; y++)
                for (int x = cx; x < cx + SpriteAtlasLayout.CellPx; x++)
                {
                    if (png.Rgba[(y * png.Width + x) * 4 + 3] < 8) continue;
                    if (x >= rect.X - 1 && x < rect.X + rect.W + 1 && y >= rect.Y - 1 && y < rect.Y + rect.H + 1) inside++; else outside++;
                }
            Assert.True(inside > 50, $"{SpriteAtlasLayout.Name(k)}: drawn ({inside} px)");
            // The Mac bake does not clip, so some art spills a few px over its rect; most of it must still be inside.
            Assert.True(inside > outside * 4, $"{SpriteAtlasLayout.Name(k)}: {inside} px inside its content rect, {outside} outside");
        }
        var p = png.Rgba;
        for (int i = 0; i < p.Length; i += 4)
            Assert.True(p[i] <= p[i + 3] + 1 && p[i + 1] <= p[i + 3] + 1 && p[i + 2] <= p[i + 3] + 1, $"premultiplied at byte {i}");
    }

    [Fact]
    public void FaceChannels_AddTheirDraws()
    {
        var s = Scene();
        int Count(FaceState f, int mesh) { s.Face = f; return s.BuildDraws().Count(d => d.Mesh == mesh); }
        Assert.Equal(0, s.BuildDraws().Count(d => d.Mesh < 0));
        Assert.Equal(2, Count(new() { BrowL = 1, BrowR = -1 }, PenguinScene.BarMesh));
        Assert.Equal(1, Count(new() { BrowL = 1 }, PenguinScene.BarMesh));
        Assert.Equal(2, Count(new() { BrowLift = 1 }, PenguinScene.BarMesh));
        Assert.Equal(4, Count(new() { Squeeze = 1 }, PenguinScene.BarMesh));
        Assert.Equal(2, Count(new() { LineEyes = 1 }, PenguinScene.BarMesh));
        Assert.Equal(2, Count(new() { Tear = 0.3f }, PenguinScene.BallMesh));
        Assert.Equal(0, Count(new() { Tear = 0.3f }, PenguinScene.DropMesh));
        Assert.Equal(4, Count(new() { Tear = 1 }, PenguinScene.DropMesh));
        Assert.Equal(1, Count(new() { Tongue = 1 }, PenguinScene.BallMesh));
        Assert.Equal(s.GeneratedMeshes.Select(m => m.Id).Order(), [-4, -3, -2, -1]);
    }

    [Fact]
    public void PinkBlushAndLids_ReachTheUniforms()
    {
        var s = Scene();
        Assert.Equal(400, System.Runtime.CompilerServices.Unsafe.SizeOf<DrawU>());
        Assert.All(s.BuildDraws(), d => Assert.Equal((0f, 0f), (d.U.FurPink, d.U.Blush)));
        var open = s.BuildDraws();
        s.FurPink = 1; s.Face = new() { Blush = 0.5f, LidDroop = 1 };
        var her = s.BuildDraws();
        Assert.All(her, d => Assert.Equal((1f, 0.5f, PenguinScene.HerTint), (d.U.FurPink, d.U.Blush, d.U.TintCol)));
        Assert.Contains(open.Zip(her), p => !p.First.U.Model.Equals(p.Second.U.Model));   // the eyes moved and flattened
    }

    [Fact]
    public void RoleOutfit_HimBowTie_HerHairBow()
    {
        var saved = new OutfitState(); saved.Equip("tophat"); saved.Equip("scarf");
        var him = saved.ForRole(CoupleRole.Him);
        var her = saved.ForRole(CoupleRole.Her);
        Assert.Equal(("tophat", "bowtie"), (him.ItemId(OutfitSlot.Head), him.ItemId(OutfitSlot.Neck)));
        Assert.Equal(("hairbow", "scarf"), (her.ItemId(OutfitSlot.Head), her.ItemId(OutfitSlot.Neck)));
        Assert.Equal(saved, saved.ForRole(null));
        Assert.Equal("tophat", saved.ItemId(OutfitSlot.Head));   // the saved outfit is not changed
        var b = OutfitMeshes.Build("hairbow")!.Bounds;           // Mac OutfitTests: low and small
        Assert.True(b.Lo.Y > 2.0f && b.Hi.Y < 3.3f && b.Hi.X - b.Lo.X < 1.7f, $"hair bow is low and small: {b}");
    }

    [Fact]
    public void Brain_PosesTheFaceAndReportsTheFrontRequest()
    {
        var s = Scene();
        var clip = new ReactionClip("face", "Face", 2, false, _ => new ReactionPose { Squeeze = 1, BrowL = -1, Tongue = 1, InFront = true });
        var prefs = new PetPrefs();
        var brain = new PenguinBrain(s, () => prefs, catalog: new ListReactionCatalog([clip]), random: BrainMath.MakeBrainRng(1));
        brain.AutomaticReactions = false;
        var m = new PetMotion();
        brain.Update(m, 1.0 / 60);
        Assert.Null(brain.FrontRequest);
        brain.Handle(new PetEvent.React("face"));
        for (int i = 0; i < 60; i++) brain.Update(m, 1.0 / 60);
        Assert.True(brain.FrontRequest);
        Assert.True(s.Face.Squeeze > 0.9f && s.Face.BrowL < -0.9f && s.Face.Tongue > 0.9f);
        Assert.Equal(0, s.EyeOpen);
    }
}
