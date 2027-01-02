using System.Numerics;
using Pengu.Core;
using static Pengu.Core.Outfits.MeshKit;

namespace Pengu.Core.Outfits;

// Port of Sources/Pengu/Render/OutfitMeshes.swift: the 9 wardrobe items as 3D meshes in the penguin's rest-world
// space (see MeshKit, BodyTable). Pure geometry, no GPU.

/// <summary>Secondary-motion group a part belongs to (the renderer rotates the part about its pivot).</summary>
public enum OSway : byte { None, Pom, TailA, TailB, Streamer, Tie }

public enum OPass { Opaque, Glass }

public sealed class OPart
{
    public OMesh Mesh;
    public OPass Pass;
    public OSway Sway;
    public Vector3 Pivot;

    public OPart(OMesh mesh, OPass pass = OPass.Opaque, OSway sway = OSway.None, Vector3 pivot = default)
    { Mesh = mesh; Pass = pass; Sway = sway; Pivot = pivot; }
}

public sealed class OutfitModel
{
    public string Id;
    public List<OPart> Parts;
    /// <summary>Fade-scale anchor (rest-world): the item shrinks toward it while it fades out.</summary>
    public Vector3 Anchor;

    public OutfitModel(string id, List<OPart> parts, Vector3 anchor) { Id = id; Parts = parts; Anchor = anchor; }

    public int TriangleCount => Parts.Sum(p => p.Mesh.TriangleCount);
    public int VertexCount => Parts.Sum(p => p.Mesh.V.Count);

    public (Vector3 Lo, Vector3 Hi) Bounds
    {
        get
        {
            var lo = new Vector3(float.PositiveInfinity); var hi = new Vector3(float.NegativeInfinity);
            foreach (var p in Parts)
            {
                if (p.Mesh.IsEmpty) continue;
                var b = p.Mesh.Bounds; lo = Vector3.Min(lo, b.Lo); hi = Vector3.Max(hi, b.Hi);
            }
            return (lo, hi);
        }
    }
}

/// <summary>Lookups on the measured plush surface (BodyTable): where the head, neck and belly are, in rest-world space.</summary>
public static class Fit
{
    private static (int, int, float) RowPos(float y)
    {
        float t = Math.Min(Math.Max((y - 0.05f) / 0.1f, 0), 28);
        int k = (int)t;
        return (k, Math.Min(k + 1, 29), t - k);
    }

    /// <summary>One row sampled at lateral |x| (bilinear, cells outside the body replaced by the last valid cell).</summary>
    private static float? Sample(float[][] table, int k, float x)
    {
        var row = table[k];
        if (!(row[0] > -8)) return null;
        float t = Math.Min(Math.Max(MathF.Abs(x) / 0.1f, 0), 11);
        int j = (int)t; float f = t - j;
        float At(int c) { c = Math.Min(c, 11); while (c > 0 && row[c] < -8) c -= 1; return row[c]; }
        return At(j) * (1 - f) + At(j + 1) * f;
    }

    private static float Lookup(float[][] table, float x, float y)
    {
        var (k0, k1, f) = RowPos(y);
        float a = Sample(table, k0, x) ?? Sample(table, Math.Max(0, k0 - 1), x) ?? 0;
        float b = Sample(table, k1, x) ?? a;
        return a * (1 - f) + b * f;
    }

    public static float Front(float x, float y) => Lookup(BodyTable.Front, x, y);
    public static float Back(float x, float y) => Lookup(BodyTable.Back, x, y);

    public static float HalfWidth(float y)
    {
        var (k0, k1, f) = RowPos(y);
        float a = BodyTable.HalfWidth[k0], b = BodyTable.HalfWidth[k1];
        return a * (1 - f) + b * f;
    }

    /// <summary>Elliptical cross-section of the body at height y, grown by pad (fur + fabric).</summary>
    public static Ring RingAt(float y, float pad)
    {
        float zf = Front(0, y) + pad, zb = Back(0, y) - pad;
        return new Ring(y, HalfWidth(y) + pad, (zf - zb) / 2, (zf + zb) / 2);
    }

    /// <summary>A closed loop around the body at height y.</summary>
    public static List<Vector3> Loop(float y, float pad, int n = 40, Func<float, float>? yOffset = null)
    {
        var r = RingAt(y, pad);
        var pts = new List<Vector3>(n);
        for (int i = 0; i < n; i++)
        {
            float a = (float)i / n * 2 * MathF.PI;
            pts.Add(new Vector3(r.Rx * MathF.Sin(a), y + (yOffset?.Invoke(a) ?? 0), r.Cz + r.Rz * MathF.Cos(a)));
        }
        return pts;
    }

    /// <summary>Radial reference for flat bands lying on the body (their thin side faces outward).</summary>
    public static Vector3 OutwardRef(Vector3 p) =>
        Vector3.Normalize(new Vector3(p.X, Math.Max(0, p.Y - 1.0f) * 1.5f, p.Z - 0.05f) + new Vector3(0, 0, 1e-4f));

    public static readonly Vector3 HeadCentre = new(0, 2.0f, 0.08f);
}

public static class OutfitMeshes
{
    public static readonly string[] Ids = { "beanie", "partyhat", "tophat", "headphones", "sunglasses", "roundglasses", "scarf", "bowtie", "backpack", "hairbow" };

    public static OutfitModel? Build(string id) => id switch
    {
        "beanie" => Beanie(),
        "partyhat" => PartyHat(),
        "tophat" => TopHat(),
        "headphones" => Headphones(),
        "sunglasses" => Sunglasses(),
        "roundglasses" => RoundGlasses(),
        "scarf" => Scarf(),
        "bowtie" => BowTie(),
        "backpack" => Backpack(),
        "hairbow" => HairBow(),
        _ => null,
    };

    // helpers ----------------------------------------------------------------------------------------------------------
    private static OStyle S(OStyle.Mat mat, uint hex, float alpha = 1, uint? hex2 = null, OStyle.Pattern pattern = OStyle.Pattern.None, float count = 0, float glow = 0)
        => new(mat, hex, alpha, hex2, pattern, count, glow);
    private static OMesh Head(OMesh m, OStyle s) => m.Styled(s).Skinned(1);
    private static OMesh Neck(OMesh m, OStyle s) => m.Styled(s).Skinned(null);
    private static OMesh BodyOnly(OMesh m, OStyle s) => m.Styled(s).Skinned(0);
    private static Mat4 Tr(Vector3 t) => Mat4.Translation(t);
    private static Mat4 Q(float angle, Vector3 axis) => AxisAngle(angle, axis);
    private static Vector3 V3(float x, float y, float z) => new(x, y, z);
    private static Vector2 V2(float x, float y) => new(x, y);

    /// <summary>Merges meshes into one part.</summary>
    private static OPart Part(IEnumerable<OMesh> ms, OPass pass = OPass.Opaque, OSway sway = OSway.None, Vector3 pivot = default)
    {
        var m = new OMesh(); foreach (var x in ms) m.Append(x);
        return new OPart(m, pass, sway, pivot);
    }

    /// <summary>Ring dome that follows the head from y0 up to the crown and closes over it.</summary>
    private static List<Ring> Dome(float y0, float y1, Func<float, float> pad, float apex, int steps = 7)
    {
        var rings = new List<Ring>();
        for (int i = 0; i <= steps; i++) { float y = y0 + (y1 - y0) * i / steps; rings.Add(Fit.RingAt(y, pad(y))); }
        var top = rings[^1];
        for (int k = 1; k <= 5; k++)
        {
            float a = (float)k / 5 * MathF.PI / 2;
            rings.Add(new Ring(top.Y + (apex - top.Y) * MathF.Sin(a), Math.Max(1e-4f, top.Rx * MathF.Cos(a)), Math.Max(1e-4f, top.Rz * MathF.Cos(a)), top.Cz));
        }
        return rings;
    }

    private static float SmoothBump(Vector3 d, float amp) =>
        1 + amp * MathF.Sin(13 * d.X + 4) * MathF.Sin(11 * d.Y + 1) * MathF.Sin(17 * d.Z + 2);

    // 1. beanie --------------------------------------------------------------------------------------------------------
    public static OutfitModel Beanie()
    {
        const uint red = 0xB3363A, cream = 0xF1E2C4;
        const float apexY = 3.2f;
        var domeRings = Dome(2.36f, 2.80f, y => 0.065f + 0.11f * (y - 2.36f) / 0.44f, apexY);
        var domeMesh = Lathe(domeRings, segs: 48, steps: 28);
        // cuff: rolled band, thicker than the dome, rounded edges tucked toward the fur
        float[] cuffY = { 2.085f, 2.11f, 2.15f, 2.24f, 2.33f, 2.375f, 2.395f };
        float[] cuffPad = { 0.04f, 0.085f, 0.108f, 0.118f, 0.108f, 0.088f, 0.066f };
        var cuffRings = cuffY.Zip(cuffPad, (y, p) => Fit.RingAt(y, p)).ToList();
        var cuff = Lathe(cuffRings, segs: 48, steps: 16);
        var stripe = Tube(Fit.Loop(2.19f, 0.124f, 36), _ => V2(0.016f, 0.016f), closed: true, segs: 6, steps: 72);
        var pomC = V3(0, apexY + 0.08f, Fit.RingAt(2.8f, 0).Cz);
        var pom = Ellipsoid(pomC, new Vector3(0.2f), segs: 22, rings: 14, bump: d => SmoothBump(d, 0.07f));
        var tilt = Rotate(-0.07f, V3(1, 0, 0), V3(0, 2.1f, 0.05f));
        var fab = S(OStyle.Mat.Fabric, red, pattern: OStyle.Pattern.Ribs, count: 28);
        var body = Part(new[] { Head(domeMesh, fab), Head(cuff, fab), Head(stripe, S(OStyle.Mat.Fabric, cream, pattern: OStyle.Pattern.Knit, count: 1)) }.Select(m => m.Transformed(tilt)));
        var pomP = Part(new[] { Head(pom, S(OStyle.Mat.Fuzz, cream)) }.Select(m => m.Transformed(tilt)), sway: OSway.Pom, pivot: V3(0, apexY, pomC.Z));
        return new OutfitModel("beanie", new List<OPart> { body, pomP }, Fit.HeadCentre);
    }

    // 2. party hat -----------------------------------------------------------------------------------------------------
    public static OutfitModel PartyHat()
    {
        const float h = 1.3f, r0 = 0.52f;
        var rings = new List<Ring>();
        for (int i = 0; i <= 12; i++)
        {
            float t = (float)i / 12;
            rings.Add(new Ring(h * t, r0 * MathF.Pow(1 - t, 0.92f) + 1e-4f, r0 * MathF.Pow(1 - t, 0.92f) * 0.97f + 1e-4f, 0));
        }
        var place = Tr(V3(0.02f, 2.6f, 0.04f)) * Rotate(0, V3(0, 0, 1)) * Q(-0.24f, V3(0, 0, 1)) * Q(0.10f, V3(1, 0, 0));
        var cone = Lathe(rings, segs: 40, steps: 18);
        var basePts = new List<Vector3>();
        for (int i = 0; i < 28; i++) { float a = (float)i / 28 * 2 * MathF.PI; basePts.Add(V3(r0 * MathF.Sin(a), 0.0f, r0 * 0.97f * MathF.Cos(a))); }
        var baseRing = Tube(basePts, _ => V2(0.026f, 0.026f), closed: true, segs: 6, steps: 56);
        var under = Disc(0.0f, r0, r0 * 0.97f, segs: 32, down: true);
        var apex = V3(0, h + 0.02f, 0);
        var ball = Ellipsoid(apex, new Vector3(0.09f), segs: 16, rings: 10);
        OMesh Streamer(float dx, float dz, float len)
        {
            var pts = new List<Vector3>();
            for (int i = 0; i <= 4; i++) { float t = (float)i / 4; pts.Add(apex + V3(dx * t + 0.04f * MathF.Sin(t * 5), -len * t, dz * t)); }
            return Tube(pts, _ => V2(0.03f, 0.008f), segs: 6, up: V3(0, 0, 1));
        }
        // elastic strap: a soft flat ribbon hugging the fur from the hat rim down the cheeks and under the chin
        List<Vector3> Side(float s) => new float[] { 2.40f, 2.12f, 1.84f, 1.60f }.Select(y => { var r = Fit.RingAt(y, 0.03f); return V3(s * r.Rx * 0.97f, y, r.Cz - 0.02f); }).ToList();
        Vector3 Chin(float x, float y) => V3(x, y, Fit.Front(x, y) + 0.03f);
        var strapPts = new List<Vector3> { V3(-0.40f, 2.62f, 0.05f) };
        strapPts.AddRange(Side(-1));
        strapPts.AddRange(new[] { Chin(-0.66f, 1.43f), Chin(-0.33f, 1.38f), Chin(0, 1.36f), Chin(0.33f, 1.38f), Chin(0.66f, 1.43f) });
        var sideR = Side(1); sideR.Reverse(); strapPts.AddRange(sideR);
        strapPts.Add(V3(0.50f, 2.58f, 0.05f));
        var strap = Tube(strapPts, _ => V2(0.06f, 0.02f), segs: 6, steps: 70, upFn: p => Vector3.Normalize(V3(p.X, 0.0f, p.Z - 0.05f) + V3(0, 0.35f, 0)));
        var hatParts = new[] { Head(cone, S(OStyle.Mat.Fabric, 0xE9739B, hex2: 0xFBEFD9, pattern: OStyle.Pattern.Party, count: 9)), Head(under, S(OStyle.Mat.Fabric, 0xFBEFD9)),
                               Head(baseRing, S(OStyle.Mat.Metal, 0xF2C14E)) }.Select(m => m.Transformed(place)).ToList();
        var pomPart = Part(new[] { Head(ball, S(OStyle.Mat.Metal, 0xF6CE5C)).Transformed(place) }, sway: OSway.Pom, pivot: place.TransformPoint(apex));
        var cols = new (uint, float, float, float)[] { (0x38B6B0, 0.12f, 0.04f, 0.34f), (0xF28A52, -0.10f, 0.05f, 0.30f), (0xE9739B, 0.02f, -0.12f, 0.26f) };
        var streamers = Part(cols.Select(c => Head(Streamer(c.Item2, c.Item3, c.Item4), S(OStyle.Mat.Satin, c.Item1)).Transformed(place)), sway: OSway.Streamer, pivot: place.TransformPoint(apex));
        hatParts.Add(Head(strap, S(OStyle.Mat.Satin, 0xE9739B)));
        return new OutfitModel("partyhat", new List<OPart> { Part(hatParts), pomPart, streamers }, Fit.HeadCentre);
    }

    // 3. top hat -------------------------------------------------------------------------------------------------------
    public static OutfitModel TopHat()
    {
        Ring Lr(float y, float r, float rzK = 0.96f) => new(y, r, r * rzK, 0);
        var crownRings = new[] { Lr(0.0f, 0.54f), Lr(0.03f, 0.57f), Lr(0.4f, 0.575f), Lr(0.74f, 0.55f), Lr(0.805f, 0.53f), Lr(0.835f, 0.47f), Lr(0.848f, 0.33f), Lr(0.852f, 0.14f), Lr(0.853f, 1e-4f) };
        var crown = Lathe(crownRings, segs: 40, steps: 32);
        var brimRings = new[] { Lr(0.04f, 0.56f, 0.97f), Lr(0.04f, 0.85f, 0.93f), Lr(0.055f, 1.0f, 0.92f), Lr(0.075f, 1.07f, 0.92f), Lr(0.04f, 1.075f, 0.92f), Lr(-0.006f, 1.03f, 0.92f), Lr(-0.016f, 0.9f, 0.93f), Lr(-0.016f, 0.58f, 0.97f) };
        var brim = Lathe(brimRings, segs: 44, steps: 24);
        var bandRings = new[] { Lr(0.07f, 0.585f), Lr(0.085f, 0.592f), Lr(0.2f, 0.592f), Lr(0.3f, 0.592f), Lr(0.315f, 0.585f) };
        var band = Lathe(bandRings, segs: 40, steps: 6);
        // buckle: gold frame with a tongue, on the front of the band
        OMesh Bar(float x, float y, float w, float hh) => Superellipsoid(V3(x, y, 0.605f), V3(w, hh, 0.02f), 0.3f, segs: 10, rings: 6);
        var buckle = new[] { Bar(0, 0.25f, 0.1f, 0.012f), Bar(0, 0.13f, 0.1f, 0.012f), Bar(-0.1f, 0.19f, 0.012f, 0.062f), Bar(0.1f, 0.19f, 0.012f, 0.062f), Bar(0, 0.19f, 0.012f, 0.062f) };
        var place = Tr(V3(0, 2.745f, 0.08f)) * Q(-0.10f, V3(1, 0, 0)) * Q(0.04f, V3(0, 0, 1));
        var ms = new List<OMesh> { Head(crown, S(OStyle.Mat.Satin, 0x1A1A1F)), Head(brim, S(OStyle.Mat.Satin, 0x16161A)), Head(band, S(OStyle.Mat.Satin, 0xB8323A)) };
        ms.AddRange(buckle.Select(b => Head(b, S(OStyle.Mat.Metal, 0xE2B93B))));
        return new OutfitModel("tophat", new List<OPart> { Part(ms.Select(m => m.Transformed(place))) }, Fit.HeadCentre);
    }

    // 4. headphones ----------------------------------------------------------------------------------------------------
    public static OutfitModel Headphones()
    {
        const float cupX = 1.17f, cupY = 1.80f, cupZ = 0.06f;
        // arch over the head: follows the silhouette 0.11 outside
        List<Vector3> ArchSide(float s) => new[] { 2.02f, 2.18f, 2.34f, 2.5f, 2.64f, 2.76f, 2.86f }.Select(y => V3(s * (Fit.HalfWidth(y) + 0.085f), y, 0.07f)).ToList();
        var pts = new List<Vector3>(ArchSide(-1));
        pts.AddRange(new[] { V3(-0.2f, 2.97f, 0.08f), V3(0, 3.0f, 0.08f), V3(0.2f, 2.97f, 0.08f) });
        var archR = ArchSide(1); archR.Reverse(); pts.AddRange(archR);
        var band = Tube(pts, _ => V2(0.05f, 0.036f), segs: 10, steps: 60, up: V3(0, 0, 1));
        var sleeve = Tube(pts.GetRange(4, 7), _ => V2(0.062f, 0.048f), segs: 10, steps: 24, up: V3(0, 0, 1));
        var ms = new List<OMesh> { Head(band, S(OStyle.Mat.Plastic, 0x646A74)), Head(sleeve, S(OStyle.Mat.Satin, 0x2C2F35)) };
        var glow = new List<OMesh>();
        foreach (float s in new[] { -1f, 1f })
        {
            var place = Tr(V3(s * cupX, cupY, cupZ)) * Q(s * 0.12f, V3(0, 0, 1));
            var cup = Superellipsoid(Vector3.Zero, V3(0.14f, 0.37f, 0.34f), 0.5f, segs: 32, rings: 20);
            var pad = Superellipsoid(V3(-s * 0.1f, 0, 0), V3(0.075f, 0.31f, 0.285f), 0.5f, segs: 20, rings: 12);
            var inlay = Superellipsoid(V3(s * 0.115f, 0, 0), V3(0.035f, 0.27f, 0.245f), 0.7f, segs: 24, rings: 12);
            var ringPts = new List<Vector3>();
            for (int i = 0; i < 24; i++) { float a = (float)i / 24 * 2 * MathF.PI; ringPts.Add(V3(s * 0.158f, 0.285f * MathF.Cos(a), 0.262f * MathF.Sin(a))); }
            var ring = Tube(ringPts, _ => V2(0.02f, 0.02f), closed: true, segs: 6, steps: 48, up: V3(s, 0, 0));
            var yoke = Tube(new[] { V3(0, 0.2f, 0), V3(0, 0.34f, 0.0f), V3(-s * 0.03f, 0.48f, 0) }, _ => V2(0.045f, 0.045f), segs: 8, steps: 10);
            ms.Add(Head(cup, S(OStyle.Mat.Plastic, 0xD6582B)).Transformed(place));
            ms.Add(Head(pad, S(OStyle.Mat.Satin, 0x2A2C31)).Transformed(place));
            ms.Add(Head(inlay, S(OStyle.Mat.Plastic, 0xFF9A5C)).Transformed(place));
            glow.Add(Head(ring, S(OStyle.Mat.Emissive, 0xFFB46A, glow: 1)).Transformed(place));
            ms.Add(Head(yoke, S(OStyle.Mat.Plastic, 0x646A74)).Transformed(place));
        }
        return new OutfitModel("headphones", new List<OPart> { Part(ms), Part(glow) }, Fit.HeadCentre);
    }

    // 5/6. glasses -----------------------------------------------------------------------------------------------------
    private static readonly Vector3 gC = new(0, 1.86f, 0.06f);
    private const float gR = 1.2f;

    /// <summary>Lens frame on the sphere (gC, gR): centre direction yaw, angular radius a0, shape sh(phi) (1 = circle).</summary>
    private static Vector3 LensPoint(float s, float lx, float a0, float phi, float k, Func<float, float> sh, float dy = 0)
    {
        float yaw = MathF.Asin(lx / gR) * s;
        var d0 = V3(MathF.Sin(yaw), 0, MathF.Cos(yaw));
        var e2 = Vector3.Normalize(Vector3.Cross(d0, V3(0, 1, 0)));
        var e1 = V3(0, 1, 0);
        float al = a0 * sh(phi) * k;
        var dir = d0 * MathF.Cos(al) + (e2 * MathF.Cos(phi) + e1 * MathF.Sin(phi)) * MathF.Sin(al);
        return gC + dir * gR + V3(0, dy, 0);
    }

    private static OMesh GlassesFrame(float s, float lx, float a0, Func<float, float> sh, Vector2 rim, float dy)
    {
        var pts = new List<Vector3>();
        for (int i = 0; i < 48; i++) pts.Add(LensPoint(s, lx, a0, (float)i / 48 * 2 * MathF.PI, 1, sh, dy));
        var d0 = V3(MathF.Sin(MathF.Asin(lx / gR) * s), 0, MathF.Cos(MathF.Asin(lx / gR) * s));
        return Tube(pts, _ => rim, closed: true, segs: 10, steps: 48, up: d0);
    }

    private static OMesh LensDisc(float s, float lx, float a0, Func<float, float> sh, float dy)
    {
        var m = Surface(40, 6, (u, v) => LensPoint(s, lx, a0, u * 2 * MathF.PI, v, sh, dy));
        return Outward(m, gC);
    }

    /// <summary>Arm that leaves the lens corner, runs along the head surface (pad hugging the fur) and ends at the ear.</summary>
    private static OMesh Temple(float s, Vector3 p0, float r)
    {
        float y = p0.Y;
        Vector3 At(float deg, float pad)
        {
            var ring = Fit.RingAt(y, pad);
            float a = deg * MathF.PI / 180;
            return V3(s * ring.Rx * MathF.Sin(a), y, ring.Cz + ring.Rz * MathF.Cos(a));
        }
        var pts = new[] { p0, At(50, r + 0.05f), At(66, r + 0.02f), At(80, r * 0.9f + 0.012f), At(94, r * 0.8f + 0.008f), At(106, r * 0.7f) };
        return Tube(pts, t => V2(r, r * (1 - 0.15f * t)), segs: 8, steps: 24);
    }

    public static OutfitModel Sunglasses()
    {
        Func<float, float> sh = phi =>
        {
            // squarish: superellipse with a wider-than-tall aspect
            float c = MathF.Abs(MathF.Cos(phi)) / 1.12f, sn = MathF.Abs(MathF.Sin(phi)) / 0.86f;
            return 1 / MathF.Pow(MathF.Pow(c, 3.4f) + MathF.Pow(sn, 3.4f), 1 / 3.4f);
        };
        const float lx = 0.48f, a0 = 0.235f, dy = 0;
        var frameStyle = S(OStyle.Mat.Plastic, 0x0E0F12);
        var fr = new List<OMesh>(); var lens = new List<OMesh>();
        foreach (float s in new[] { -1f, 1f })
        {
            fr.Add(Head(GlassesFrame(s, lx, a0, sh, V2(0.04f, 0.04f), dy), frameStyle));
            lens.Add(Head(LensDisc(s, lx, a0 * 0.96f, sh, dy), S(OStyle.Mat.Glass, 0x0A1424, alpha: 0.88f)));
            var outer = LensPoint(s, lx, a0, s > 0 ? 0 : MathF.PI, 1, sh, dy);
            fr.Add(Head(Temple(s, outer + V3(0, 0.03f, 0), 0.05f), frameStyle));
        }
        var bridge = Tube(new[] { V3(-0.2f, 1.93f, 1.13f), V3(-0.08f, 1.99f, 1.17f), V3(0.08f, 1.99f, 1.17f), V3(0.2f, 1.93f, 1.13f) }, _ => V2(0.03f, 0.026f), segs: 8);
        fr.Add(Head(bridge, frameStyle));
        return new OutfitModel("sunglasses", new List<OPart> { Part(fr), Part(lens, pass: OPass.Glass) }, V3(0, 1.86f, 0.6f));
    }

    public static OutfitModel RoundGlasses()
    {
        Func<float, float> sh = _ => 1;
        const float lx = 0.47f, a0 = 0.215f;
        var gold = S(OStyle.Mat.Metal, 0xD9A93F);
        var fr = new List<OMesh>(); var lens = new List<OMesh>();
        foreach (float s in new[] { -1f, 1f })
        {
            fr.Add(Head(GlassesFrame(s, lx, a0, sh, V2(0.021f, 0.021f), 0), gold));
            lens.Add(Head(LensDisc(s, lx, a0 * 0.99f, sh, 0), S(OStyle.Mat.Glass, 0xDDEBF5, alpha: 0.10f)));
            var outer = LensPoint(s, lx, a0, s > 0 ? 0 : MathF.PI, 1, sh);
            fr.Add(Head(Temple(s, outer, 0.03f), gold));
        }
        var bridge = Tube(new[] { V3(-0.25f, 1.9f, 1.1f), V3(-0.12f, 1.99f, 1.16f), V3(0.12f, 1.99f, 1.16f), V3(0.25f, 1.9f, 1.1f) }, _ => V2(0.02f, 0.02f), segs: 8);
        fr.Add(Head(bridge, gold));
        return new OutfitModel("roundglasses", new List<OPart> { Part(fr), Part(lens, pass: OPass.Glass) }, V3(0, 1.86f, 0.6f));
    }

    // 7. scarf ---------------------------------------------------------------------------------------------------------
    public static OutfitModel Scarf()
    {
        const uint teal = 0x2FA39B, cream = 0xF4EBD6;
        var r = Fit.RingAt(1.25f, 0.1f);
        var loop = new List<Vector3>();
        for (int i = 0; i < 36; i++)
        {
            float a = (float)i / 36 * 2 * MathF.PI;
            loop.Add(V3(r.Rx * MathF.Sin(a), 1.235f + 0.085f * (1 - MathF.Cos(a)) / 2, r.Cz + r.Rz * MathF.Cos(a)));
        }
        var band = Tube(loop, t => V2(0.155f + 0.01f * MathF.Sin(t * 2 * MathF.PI * 7), 0.17f), closed: true, segs: 14, steps: 72, uvScale: V2(1, 1));
        var knotC = V3(0.40f, 1.19f, Fit.Front(0.4f, 1.19f) + 0.09f);
        // chunky knot: a fat rounded body with two crossing wraps of cloth round it
        var knot = Ellipsoid(knotC, V3(0.29f, 0.25f, 0.22f), segs: 24, rings: 14, bump: d => SmoothBump(d, 0.05f));
        OMesh Wrap(float tilt)
        {
            var m = Rotate(tilt, V3(0, 0, 1), knotC);
            var pts = new List<Vector3>();
            for (int i = 0; i < 20; i++) { float a = (float)i / 20 * 2 * MathF.PI; pts.Add(knotC + V3(0.30f * MathF.Sin(a), 0.0f, 0.245f * MathF.Cos(a))); }
            return Tube(pts, _ => V2(0.06f, 0.08f), closed: true, segs: 8, steps: 40).Transformed(m);
        }
        var wraps = new[] { Wrap(0.5f), Wrap(-0.5f) };
        OMesh Tail(float x0, float x1, float yEnd, float zPad)
        {
            float[] ys = { 1.14f, 1.0f, 0.86f, 0.72f, yEnd };
            var pts = new List<Vector3>();
            for (int i = 0; i < ys.Length; i++)
            {
                float y = ys[i];
                float t = (float)i / (ys.Length - 1);
                float x = x0 + (x1 - x0) * t;
                pts.Add(V3(x, y, Fit.Front(x, y) + zPad));
            }
            return Tube(pts, _ => V2(0.15f, 0.036f), segs: 8, steps: 24, up: V3(0, 0, 1), uvScale: V2(1, 1));
        }
        var st = S(OStyle.Mat.Fabric, teal, hex2: cream, pattern: OStyle.Pattern.Stripes, count: 13);
        var tA = Neck(Tail(0.44f, 0.50f, 0.5f, 0.075f), S(OStyle.Mat.Fabric, teal, hex2: cream, pattern: OStyle.Pattern.Stripes, count: 7));
        var tB = Neck(Tail(0.30f, 0.27f, 0.62f, 0.095f), S(OStyle.Mat.Fabric, teal, hex2: cream, pattern: OStyle.Pattern.Stripes, count: 6));
        var main = new List<OMesh> { Neck(band, st), Neck(knot, S(OStyle.Mat.Fabric, teal, pattern: OStyle.Pattern.Knit, count: 1)) };
        main.AddRange(wraps.Select(w => Neck(w, S(OStyle.Mat.Fabric, teal, hex2: cream, pattern: OStyle.Pattern.Stripes, count: 3))));
        return new OutfitModel("scarf", new List<OPart> { Part(main), Part(new[] { tA }, sway: OSway.TailA, pivot: knotC), Part(new[] { tB }, sway: OSway.TailB, pivot: knotC) },
                               V3(0, 1.25f, 0.3f));
    }

    // 8. bow tie -------------------------------------------------------------------------------------------------------
    public static OutfitModel BowTie()
    {
        const uint navy = 0x1F2F86;
        const float cy = 1.2f;
        float cz = Fit.Front(0, 1.2f) + 0.075f;
        OMesh Wing(float s)
        {
            const float e = 0.6f;
            float Sp(float x) => (x < 0 ? -1 : 1) * MathF.Pow(MathF.Abs(x), e);
            var m = Surface(36, 24, (u, v) =>
            {
                float a = (u - 0.5f) * 2 * MathF.PI, b = (v - 0.5f) * MathF.PI;
                var p = V3(0.42f * Sp(MathF.Cos(b)) * Sp(MathF.Sin(a)), 0.25f * Sp(MathF.Sin(b)), 0.095f * Sp(MathF.Cos(b)) * Sp(MathF.Cos(a)));
                float k = Math.Min(1, MathF.Abs(p.X) / 0.32f);
                p.Y *= 0.30f + 0.70f * k;
                p.Z *= 0.7f + 0.5f * k;
                float x = p.X + 0.40f * s;
                return V3(x, cy + p.Y + 0.05f * MathF.Abs(x), cz + p.Z - 0.30f * x * x);
            });
            return Outward(m, V3(0.4f * s, cy, cz - 0.1f));
        }
        var knot = Ellipsoid(V3(0, cy, cz + 0.015f), V3(0.13f, 0.15f, 0.1f), segs: 20, rings: 12);
        var style = S(OStyle.Mat.Satin, navy, hex2: 0xFFFFFF, pattern: OStyle.Pattern.Dots, count: 2.6f);
        var part = Part(new[] { Neck(Wing(-1), style), Neck(Wing(1), style), Neck(knot, S(OStyle.Mat.Satin, 0x2C40B0)) }, sway: OSway.Tie, pivot: V3(0, cy, cz));
        return new OutfitModel("bowtie", new List<OPart> { part }, V3(0, cy, cz));
    }

    // 9. backpack ------------------------------------------------------------------------------------------------------
    public static OutfitModel Backpack()
    {
        const uint canvas = 0xD79A2B;
        var bagC = V3(0, 0.76f, -1.0f);
        var bag = Superellipsoid(bagC, V3(0.90f, 0.52f, 0.31f), 0.34f, segs: 36, rings: 20);
        var flap = Superellipsoid(V3(0, 1.0f, -1.0f), V3(0.86f, 0.26f, 0.37f), 0.34f, segs: 30, rings: 16);
        var ms = new List<OMesh> { BodyOnly(bag, S(OStyle.Mat.Canvas, canvas, pattern: OStyle.Pattern.Weave, count: 6)), BodyOnly(flap, S(OStyle.Mat.Canvas, 0xC4871F, pattern: OStyle.Pattern.Weave, count: 6)) };
        foreach (float s in new[] { -1f, 1f })
        {
            var pocket = Superellipsoid(V3(s * 0.95f, 0.52f, -0.9f), V3(0.12f, 0.26f, 0.24f), 0.4f, segs: 16, rings: 10);
            ms.Add(BodyOnly(pocket, S(OStyle.Mat.Canvas, 0xC4871F, pattern: OStyle.Pattern.Weave, count: 6)));
        }
        // shoulder straps: bag top, over the shoulder, down the chest IN FRONT of the flippers to the chest buckle
        OMesh Strap(float s)
        {
            float f0 = Fit.Front(0.55f, 1.1f) + 0.06f, f1 = Fit.Front(0.55f, 0.93f) + 0.065f, f2 = Fit.Front(0.5f, 0.78f) + 0.065f;
            var pts = new[] { V3(0.5f, 1.22f, -0.62f), V3(0.62f, 1.2f, -0.25f), V3(0.66f, 1.15f, 0.12f), V3(0.6f, 1.1f, f0 - 0.2f), V3(0.56f, 1.02f, f0),
                              V3(0.55f, 0.93f, f1), V3(0.52f, 0.78f, f2) }
                .Select(p => V3(p.X * s, p.Y, p.Z)).ToList();
            return Tube(pts, t => V2(0.062f, 0.02f + 0.0f * t), segs: 8, steps: 40, upFn: p => Fit.OutwardRef(p));
        }
        var brown = S(OStyle.Mat.Fabric, 0x7A4A22);
        var strapMeshes = new[] { Strap(-1), Strap(1) }.Select(m => Neck(m, brown)).ToList();
        // chest strap + buckle
        float cf = Fit.Front(0, 0.93f) + 0.085f;
        var chest = Tube(new[] { V3(-0.58f, 0.935f, Fit.Front(0.55f, 0.93f) + 0.07f), V3(-0.3f, 0.93f, Fit.Front(0.3f, 0.93f) + 0.08f), V3(0.3f, 0.93f, Fit.Front(0.3f, 0.93f) + 0.08f), V3(0.58f, 0.935f, Fit.Front(0.55f, 0.93f) + 0.07f) },
                         _ => V2(0.03f, 0.018f), segs: 8, steps: 20, up: V3(0, 0, 1));
        var buckle = Superellipsoid(V3(0, 0.93f, cf + 0.005f), V3(0.055f, 0.04f, 0.02f), 0.3f, segs: 12, rings: 8);
        ms.AddRange(strapMeshes);
        ms.Add(Neck(chest, brown));
        return new OutfitModel("backpack", new List<OPart> { Part(ms), Part(new[] { Neck(buckle, S(OStyle.Mat.Metal, 0xC9CED6)) }) }, V3(0, 0.8f, -0.7f));
    }

    // 10. hair bow -----------------------------------------------------------------------------------------------------
    /// <summary>A small pink ribbon bow perched on the top-side of the head (toward the penguin's left ear), tilted a little.
    /// Low on purpose (it barely rises above the fur).</summary>
    public static OutfitModel HairBow()
    {
        const uint pink = 0xFFF2F6, deep = 0xE0457F;   // cream bow, rose knot: shows on black and on pink fur
        // local frame: wings along x, face toward +z, origin = knot centre
        OMesh Wing(float s)
        {
            const float e = 0.62f;
            float Sp(float x) => (x < 0 ? -1 : 1) * MathF.Pow(MathF.Abs(x), e);
            var m = Surface(32, 22, (u, v) =>
            {
                float a = (u - 0.5f) * 2 * MathF.PI, b = (v - 0.5f) * MathF.PI;
                var p = V3(0.27f * Sp(MathF.Cos(b)) * Sp(MathF.Sin(a)), 0.20f * Sp(MathF.Sin(b)), 0.065f * Sp(MathF.Cos(b)) * Sp(MathF.Cos(a)));
                float k = Math.Min(1, MathF.Abs(p.X) / 0.2f);
                p.Y *= 0.28f + 0.72f * k;
                p.Z *= 0.65f + 0.55f * k;
                return V3(p.X + 0.26f * s, p.Y, p.Z);
            });
            return Outward(m, V3(0.26f * s, 0, -0.1f));
        }
        OMesh Tail(float s)
        {
            var pts = new List<Vector3> { V3(0.02f * s, -0.03f, -0.01f), V3(0.07f * s, -0.14f, -0.03f), V3(0.14f * s, -0.25f, -0.05f), V3(0.19f * s, -0.33f, -0.06f) };
            return Tube(pts, t => V2(0.055f - 0.012f * t, 0.014f), segs: 6, steps: 16, up: V3(0, 0, 1));
        }
        var knot = Ellipsoid(V3(0, 0, 0.01f), V3(0.09f, 0.105f, 0.08f), segs: 18, rings: 12);
        var c = V3(0.50f, 2.72f, Fit.RingAt(2.70f, 0).Cz + 0.10f);
        var place = Tr(c) * Q(-0.38f, V3(0, 0, 1)) * Q(-0.16f, V3(1, 0, 0)) * Mat4.Scaling(V3(1.45f, 1.45f, 1.45f));
        var satin = S(OStyle.Mat.Satin, pink, hex2: 0xF07AA6, pattern: OStyle.Pattern.Dots, count: 3.2f);
        var ms = new[] { Head(Wing(-1), satin), Head(Wing(1), satin), Head(Tail(-1), S(OStyle.Mat.Satin, pink)), Head(Tail(1), S(OStyle.Mat.Satin, pink)),
                         Head(knot, S(OStyle.Mat.Satin, deep)) }.Select(m => m.Transformed(place));
        return new OutfitModel("hairbow", new List<OPart> { Part(ms, sway: OSway.Tie, pivot: c) }, c);
    }
}
