using System.Numerics;
using Pengu.Core;
using Pengu.Core.Outfits;
using Xunit;

namespace Pengu.Tests;

// Tests for the port of MeshKit.swift / BodyTable.swift / OutfitMeshes.swift (pure geometry).
public class OutfitMeshTests
{
    // id -> expected (pass, sway) per part, read off the Swift builders.
    static readonly Dictionary<string, (OPass, OSway)[]> Expected = new()
    {
        ["beanie"] = new[] { (OPass.Opaque, OSway.None), (OPass.Opaque, OSway.Pom) },
        ["partyhat"] = new[] { (OPass.Opaque, OSway.None), (OPass.Opaque, OSway.Pom), (OPass.Opaque, OSway.Streamer) },
        ["tophat"] = new[] { (OPass.Opaque, OSway.None) },
        ["headphones"] = new[] { (OPass.Opaque, OSway.None), (OPass.Opaque, OSway.None) },
        ["sunglasses"] = new[] { (OPass.Opaque, OSway.None), (OPass.Glass, OSway.None) },
        ["roundglasses"] = new[] { (OPass.Opaque, OSway.None), (OPass.Glass, OSway.None) },
        ["scarf"] = new[] { (OPass.Opaque, OSway.None), (OPass.Opaque, OSway.TailA), (OPass.Opaque, OSway.TailB) },
        ["bowtie"] = new[] { (OPass.Opaque, OSway.Tie) },
        ["hairbow"] = new[] { (OPass.Opaque, OSway.Tie) },
        ["backpack"] = new[] { (OPass.Opaque, OSway.None), (OPass.Opaque, OSway.None) },
    };

    public static IEnumerable<object[]> AllIds() => OutfitMeshes.Ids.Select(i => new object[] { i });

    [Fact]
    public void IdsAreTheNineInOrder() =>
        Assert.Equal(new[] { "beanie", "partyhat", "tophat", "headphones", "sunglasses", "roundglasses", "scarf", "bowtie", "backpack", "hairbow" }, OutfitMeshes.Ids);

    [Fact]
    public void UnknownIdIsNull() => Assert.Null(OutfitMeshes.Build("nope"));

    [Theory, MemberData(nameof(AllIds))]
    public void PartsPassAndSway(string id)
    {
        var m = OutfitMeshes.Build(id);
        Assert.NotNull(m);
        Assert.Equal(id, m!.Id);
        var exp = Expected[id];
        Assert.Equal(exp.Length, m.Parts.Count);
        for (int i = 0; i < exp.Length; i++)
        {
            Assert.Equal(exp[i].Item1, m.Parts[i].Pass);
            Assert.Equal(exp[i].Item2, m.Parts[i].Sway);
        }
    }

    [Theory, MemberData(nameof(AllIds))]
    public void MeshesAreWellFormed(string id)
    {
        var m = OutfitMeshes.Build(id)!;
        Assert.True(m.TriangleCount > 0);
        Assert.True(m.VertexCount > 0);
        foreach (var p in m.Parts)
        {
            var mesh = p.Mesh;
            Assert.False(mesh.IsEmpty);
            Assert.Equal(0, mesh.Idx.Count % 3);
            Assert.All(mesh.Idx, i => Assert.True(i < mesh.V.Count));
            foreach (var v in mesh.V)
            {
                Assert.True(float.IsFinite(v.Pos.X) && float.IsFinite(v.Pos.Y) && float.IsFinite(v.Pos.Z), "pos");
                Assert.True(float.IsFinite(v.Normal.X) && float.IsFinite(v.Normal.Y) && float.IsFinite(v.Normal.Z), "normal");
                Assert.InRange(v.Normal.Length(), 0.999f, 1.001f);
                Assert.InRange(v.Color2.W, 0f, 1f);
                Assert.True(float.IsFinite(v.Uv.X) && float.IsFinite(v.Uv.Y));
            }
            Assert.Equal(mesh.V.Count * OMesh.FloatsPerVertex, mesh.GpuFloats.Length);
        }
        Assert.True(float.IsFinite(m.Anchor.X + m.Anchor.Y + m.Anchor.Z));
    }

    [Fact]
    public void HatsSitAboveTheHead()
    {
        foreach (var id in new[] { "beanie", "partyhat", "tophat" })
            Assert.True(OutfitMeshes.Build(id)!.Bounds.Hi.Y > 3.0f, id);
        Assert.True(OutfitMeshes.Build("headphones")!.Bounds.Hi.Y > 2.9f);
    }

    [Fact]
    public void BackpackIsBehind()
    {
        var b = OutfitMeshes.Build("backpack")!.Bounds;
        Assert.True(b.Lo.Z < -1.0f);
        Assert.True(b.Hi.Z > 0.3f); // straps reach the chest
    }

    [Theory]
    [InlineData("sunglasses")]
    [InlineData("roundglasses")]
    public void GlassesSitOnTheFace(string id)
    {
        var b = OutfitMeshes.Build(id)!.Bounds;
        Assert.InRange(b.Hi.Z, 1.0f, 1.3f);
        Assert.InRange(b.Hi.Y, 1.8f, 2.2f);
    }

    [Fact]
    public void GpuLayoutOrder()
    {
        var mesh = new OMesh();
        mesh.V.Add(new OVertex { Pos = new(1, 2, 3), Normal = new(4, 5, 6), Uv = new(7, 8), Color = new(9, 10, 11, 12), Color2 = new(13, 14, 15, 16), Params = new(17, 18, 19, 20) });
        Assert.Equal(Enumerable.Range(1, 20).Select(i => (float)i), mesh.GpuFloats);
    }

    [Fact]
    public void TransformStyleSkinReturnCopies()
    {
        var m = MeshKit.Ellipsoid(Vector3.Zero, new Vector3(1), segs: 6, rings: 4);
        var p0 = m.V[3].Pos; var w0 = m.V[3].Color2.W;
        var t = m.Transformed(Mat4.Translation(new Vector3(5, 0, 0)));
        var s = m.Styled(new OStyle(OStyle.Mat.Metal, 0xFF0000, alpha: 0.5f));
        var k = m.Skinned(1);
        Assert.Equal(p0, m.V[3].Pos);
        Assert.Equal(w0, m.V[3].Color2.W);
        Assert.Equal(p0.X + 5, t.V[3].Pos.X, 4);
        Assert.Equal(0.5f, s.V[3].Color.W);
        Assert.Equal((float)OStyle.Mat.Metal, s.V[3].Params.X);
        Assert.Equal(1f, k.V[3].Color2.W);
    }

    [Fact]
    public void CatmullPassesThroughControlPoints()
    {
        var pts = new List<Vector3> { new(0, 0, 0), new(1, 2, 0), new(3, 1, 1), new(4, 4, 2) };
        for (int i = 0; i < pts.Count; i++)
        {
            var q = MeshKit.Catmull(pts, (float)i / (pts.Count - 1));
            Assert.True((q - pts[i]).Length() < 1e-4f, $"i={i} got {q}");
        }
        var loop = new List<Vector3> { new(1, 0, 0), new(0, 1, 0), new(-1, 0, 0), new(0, -1, 0) };
        for (int i = 0; i < loop.Count; i++)
            Assert.True((MeshKit.Catmull(loop, (float)i / loop.Count, closed: true) - loop[i]).Length() < 1e-4f);
    }

    [Fact]
    public void RotateQuarterTurnAboutZ()
    {
        var m = MeshKit.Rotate(MathF.PI / 2, new Vector3(0, 0, 1));
        var r = m.TransformPoint(new Vector3(1, 0, 0));
        Assert.True((r - new Vector3(0, 1, 0)).Length() < 1e-5f, r.ToString());
        // about a pivot
        var m2 = MeshKit.Rotate(MathF.PI / 2, new Vector3(0, 0, 1), new Vector3(1, 0, 0));
        Assert.True((m2.TransformPoint(new Vector3(2, 0, 0)) - new Vector3(1, 1, 0)).Length() < 1e-5f);
    }
}
