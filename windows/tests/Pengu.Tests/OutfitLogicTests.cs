using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;
using Pengu.Render;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of the logic parts of Tests/OutfitTests.swift (catalog, slots, stored form, scenes, random, motion driver),
/// plus phase 5 render checks (sprite and outfit passes on WARP).</summary>
public class OutfitLogicTests
{
    [Fact]
    public void CatalogAndSlots()
    {
        var ids = OutfitLogic.Catalog.Select(i => i.Id).ToArray();
        Assert.Equal(["beanie", "partyhat", "tophat", "headphones", "hairbow", "sunglasses", "roundglasses", "scarf", "bowtie", "backpack"], ids);
        Assert.Equal(["beanie", "partyhat", "tophat", "headphones", "hairbow"], OutfitLogic.Items(OutfitSlot.Head).Select(i => i.Id));
        Assert.Equal(2, OutfitLogic.Items(OutfitSlot.Face).Count);
        Assert.Equal(2, OutfitLogic.Items(OutfitSlot.Neck).Count);
        Assert.Single(OutfitLogic.Items(OutfitSlot.Back));
        Assert.Equal(ids.Order(), OutfitMeshes.Ids.Order());   // every catalog item has a 3D mesh and vice versa

        var s = new OutfitState();
        Assert.False(s.HasItems); Assert.True(s.HideInScenes);
        Assert.True(s.Equip("beanie")); Assert.Equal("beanie", s.ItemId(OutfitSlot.Head));
        Assert.True(s.Equip("headphones")); Assert.Equal("headphones", s.ItemId(OutfitSlot.Head)); Assert.Single(s.Worn);
        Assert.True(s.Equip("sunglasses") && s.Equip("scarf") && s.Equip("backpack")); Assert.Equal(4, s.Worn.Count);
        Assert.False(s.Equip("nope")); Assert.Equal(4, s.Worn.Count);
        Assert.Equal(["headphones", "sunglasses", "scarf", "backpack"], s.WornItems.Select(i => i.Id));
        s.Equip("bowtie");
        Assert.Equal("bowtie", s.ItemId(OutfitSlot.Neck)); Assert.False(s.IsWearing("scarf"));
        s.Clear(OutfitSlot.Face); Assert.Null(s.ItemId(OutfitSlot.Face));
        s.HideInScenes = false; s.Reset();
        Assert.False(s.HasItems); Assert.False(s.HideInScenes);
    }

    [Fact]
    public void StoredForm_RoundTripAndJunkDropped()
    {
        Assert.Equal(new OutfitState(), OutfitState.FromStored(null, null));
        var s = new OutfitState(); s.Equip("tophat"); s.Equip("roundglasses"); s.Equip("bowtie"); s.Equip("backpack"); s.HideInScenes = false;
        var d = s.ToStored();
        Assert.Equal("tophat", d["head"]); Assert.Equal("roundglasses", d["face"]); Assert.Equal("bowtie", d["neck"]); Assert.Equal("backpack", d["back"]);
        Assert.Equal(s, OutfitState.FromStored(d, false));
        s.Clear(OutfitSlot.Head);
        Assert.Equal("", s.ToStored()["head"]);
        var junk = new Dictionary<string, string> { ["head"] = "scarf", ["face"] = "not-an-item", ["neck"] = "backpack", ["back"] = "backpack" };
        var l = OutfitState.FromStored(junk, null);
        Assert.Null(l.ItemId(OutfitSlot.Head)); Assert.Null(l.ItemId(OutfitSlot.Face)); Assert.Null(l.ItemId(OutfitSlot.Neck));
        Assert.Equal("backpack", l.ItemId(OutfitSlot.Back)); Assert.True(l.HideInScenes);
    }

    [Fact]
    public void Scenes_AndFades()
    {
        foreach (var (id, slot) in new[] { ("hat", OutfitSlot.Head), ("cool", OutfitSlot.Face), ("cape", OutfitSlot.Neck) })
        {
            Assert.Equal([slot], OutfitLogic.SuppressedSlots(id, true));
            Assert.Empty(OutfitLogic.SuppressedSlots(id, false));
        }
        foreach (var id in new[] { "plane", "small", null, "drag.held", "throw.fly" }) Assert.Empty(OutfitLogic.SuppressedSlots(id, true));
        double a = 1;
        for (int i = 0; i < 12; i++) a = OutfitLogic.Fade(a, 0, 0.01);
        Assert.True(Math.Abs(a - 0.4) < 1e-9, $"fade at 0.12 s = 0.4, got {a}");
        for (int i = 0; i < 10; i++) a = OutfitLogic.Fade(a, 0, 0.01);
        Assert.Equal(0, a);
        for (int i = 0; i < 25; i++) a = OutfitLogic.Fade(a, 1, 0.01);
        Assert.Equal(1, a);
        Assert.Equal(1, OutfitLogic.BeatPulse(0));
        Assert.True(OutfitLogic.BeatPulse(0.5) < OutfitLogic.BeatPulse(0.2) && OutfitLogic.BeatPulse(0.99) < 0.01 + 0.0067);
    }

    [Fact]
    public void Random_NeverEmpty_EveryItemReachable()
    {
        var seen = new HashSet<string>();
        for (ulong seed = 0; seed < 400; seed++)
        {
            ulong st = seed * 7919 + 1;
            double Next() { st = st * 6364136223846793005UL + 1442695040888963407UL; return (st >> 11) / 9007199254740992.0; }
            var r = OutfitState.Random(Next);
            Assert.True(r.HasItems);
            foreach (var (slot, id) in r.Worn) { Assert.Equal(slot, OutfitLogic.Item(id)!.Slot); seen.Add(id); }
        }
        Assert.Equal(10, seen.Count);
        double[] z = [0.99, 0.99, 0.99, 0.99, 0.5, 0.5]; int zi = 0;
        Assert.Single(OutfitState.Random(() => z[zi++ % z.Length]).Worn);
        Assert.Equal(4, OutfitState.Random(() => 0.0, fill: 1).Worn.Count);
        Assert.False(OutfitState.Random(() => 0.0, hideInScenes: false).HideInScenes);
    }

    static OutfitAnchors Anchors(double nod = 0, double t = 0) => new(new(200, 172 + nod), new(200, 346 + t));

    [Fact]
    public void MotionDriver_WearList_Springs_SceneFades()
    {
        var fx = new OutfitMotionDriver();
        Assert.False(fx.IsWorn);
        var st = new OutfitState(); st.Equip("beanie"); st.Equip("scarf"); st.Equip("headphones");
        Assert.True(fx.Apply(st));
        Assert.False(fx.Apply(st));
        Assert.Equal([new OutfitWear("headphones", 1), new OutfitWear("scarf", 1)], fx.WearList());

        for (int i = 0; i < 30; i++) fx.Update(1.0 / 30, Anchors());
        double peakPom = 0;
        for (int i = 0; i < 30; i++)
        {
            fx.Update(1.0 / 30, Anchors(nod: i < 2 ? 18 : 0, t: i < 2 ? 14 : 0));
            var m = fx.Motion;
            peakPom = Math.Max(peakPom, Math.Abs(m.Pom.Y));
            Assert.True(float.IsFinite(m.Pom.X) && float.IsFinite(m.Tail) && float.IsFinite(m.Streamer.X));
            Assert.InRange(m.Tail, OutfitMotionDriver.TailLo - 1e-6, OutfitMotionDriver.TailHi + 1e-6);
        }
        Assert.InRange(peakPom, 0.01, 0.5);
        double peakSide = 0;
        OutfitAnchors b = Anchors();
        for (int i = 0; i < 45; i++)
        {
            double x = 200 + (i < 6 ? i * 6 : 36);
            b = new(new(x, 172), new(x, 346));
            fx.Update(1.0 / 30, b);
            peakSide = Math.Max(peakSide, Math.Abs(fx.Motion.Tail));
        }
        Assert.InRange(peakSide, 0.04, 0.32 + 1e-6);
        for (int i = 0; i < 200; i++) fx.Update(1.0 / 30, b);
        Assert.True(Math.Abs(fx.Motion.Pom.X) < 0.05 && Math.Abs(fx.Motion.Tail) < 0.08 && Math.Abs(fx.Motion.Tie) < 0.01);
        fx.BeatPulseProvider = () => 0.9;
        fx.Update(1.0 / 30, b);
        Assert.True(Math.Abs(fx.Motion.Glow - 0.9) < 1e-6);
        fx.BeatPulseProvider = null;

        fx.SceneId = "hat";
        double t = 0;
        while (t < 0.1) { fx.Update(1.0 / 30, Anchors()); t += 1.0 / 30; }
        Assert.InRange(fx.SlotAlpha(OutfitSlot.Head), 1e-9, 1 - 1e-9);
        while (t < 0.3) { fx.Update(1.0 / 30, Anchors()); t += 1.0 / 30; }
        Assert.Equal(0, fx.SlotAlpha(OutfitSlot.Head)); Assert.Equal(1, fx.SlotAlpha(OutfitSlot.Neck));
        Assert.Equal([new OutfitWear("scarf", 1)], fx.WearList());
        fx.SceneId = null;
        for (int i = 0; i < 8; i++) fx.Update(1.0 / 30, Anchors());
        Assert.Equal(1, fx.SlotAlpha(OutfitSlot.Head));
        var st2 = st.Clone(); st2.Clear(OutfitSlot.Head); fx.Apply(st2);
        Assert.Equal([new OutfitWear("scarf", 1)], fx.WearList());
    }

    [Fact]
    public void SpriteAtlasLayout_MatchesTheSwiftCells()
    {
        var l = new SpriteAtlasLayout(Path.Combine(Repo.Root, "Resources", "sprites"));
        // Only the first 39 kinds have SVG artwork; the couple kinds are drawn procedurally on the Mac (fallback aspects).
        Assert.All(Enum.GetValues<SpriteKind>().Where(k => k <= SpriteKind.PopText), k => Assert.True(l.FromSvg[(int)k], $"{SpriteAtlasLayout.Name(k)}.svg"));
        Assert.Equal(1.5, l.Aspect(SpriteKind.PopText), 9);   // viewBox 0 0 192 128
        Assert.Equal(1.0, l.Aspect(SpriteKind.Heart), 9);
        var r = l.PixelRect(SpriteKind.PopText);              // cell 38 = column 6, row 4; content 120 x 80 centred
        Assert.Equal((6 * 128 + 4.0, 4 * 128 + 24.0, 120.0, 80.0), r);
        var c = l.Cell(SpriteKind.Heart);
        Assert.Equal((4f / 1024, 4f / 1792, 124f / 1024, 124f / 1792), c);
    }

    // ---- renders (WARP: runs anywhere) ----

    static byte[] Render(Action<PenguinScene> setup)
    {
        var (device, _) = GpuDevice.Create(warp: true);
        using (device)
        using (var r = new PenguinRenderer(device, Repo.Assets))
        using (var t = new OffscreenTarget(device, 200, 240))
        {
            setup(r.Scene);
            var cam = PenguinCamera.Pet(200f / 240);
            t.Clear();
            r.Encode(t.Rtv, t.Dsv, 200, 240, cam.ViewProj, cam.Eye);
            return t.ReadBgra();
        }
    }

    static int Diff(byte[] a, byte[] b)
    {
        int n = 0;
        for (int i = 0; i < a.Length; i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) + Math.Abs(a[i + 3] - b[i + 3]) > 24) n++;
        return n;
    }

    [Fact]
    public void Render_EveryOutfitDrawsAroundThePenguin()
    {
        var bare = Render(_ => { });
        foreach (var id in OutfitMeshes.Ids)
        {
            var img = Render(s => s.Outfit.Add(new OutfitWear(id, 1)));
            Assert.True(Diff(bare, img) > 150, $"{id} changes the picture");
        }
        var faded = Render(s => s.Outfit.Add(new OutfitWear("tophat", 0.001f)));
        Assert.True(Diff(bare, faded) < 20, "a fully faded item draws nothing");
    }

    [Fact]
    public void Render_SpritesBehindAndInFront()
    {
        var bare = Render(_ => { });
        var front = Render(s => s.Sprites.Add(new ReactionSprite(SpriteKind.Heart) { Anchor = SpriteAnchor.Head, Y = 0.6, Z = 0.5, Size = 0.8 }));
        var behind = Render(s => s.Sprites.Add(new ReactionSprite(SpriteKind.Heart) { Anchor = SpriteAnchor.Head, Y = 0.6, Z = 0.5, Size = 0.8, Front = false }));
        int df = Diff(bare, front), db = Diff(bare, behind);
        Assert.True(df > 100, $"front sprite visible ({df} px)");
        Assert.True(db < df / 2, $"the same sprite behind the penguin is mostly hidden by it ({db} vs {df} px)");
        var clear = Render(s => s.Sprites.Add(new ReactionSprite(SpriteKind.Heart) { Anchor = SpriteAnchor.Head, Y = 0.6, Z = 0.5, Size = 0.8, Alpha = 0.002 }));
        Assert.Equal(0, Diff(bare, clear));
    }
}
