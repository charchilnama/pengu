using System.Numerics;
using Pengu.Core.Outfits;

namespace Pengu.Core;

// FACE half of PenguinScene (Mac PenguinRenderer.encodeFace): brows, `> <` and flat closed eyes, tongue and tears, plus the
// pink "her" look. Cheek blush is in the fur shader, lowered lids in the eye matrices (BuildDraws).

/// <summary>The face channels of one frame (couple scenes), all 0 = the normal face. Brows: -1 sad (inner end up) ... +1 angry
/// (inner end down), BrowLift raises / lowers both; the rest are 0...1. The caller closes the open eyes (EyeOpen = 0) while
/// Squeeze or LineEyes is above 0.</summary>
public record struct FaceState
{
    public float BrowL, BrowR, BrowLift, Squeeze, LineEyes, Tongue, Tear, Blush, LidDroop;
}

public sealed partial class PenguinScene
{
    public const int ArcMesh = -1, BarMesh = -2, BallMesh = -3, DropMesh = -4;

    /// <summary>Pink of the "her" fur: linear rgb and the brightness floor.</summary>
    public static readonly Vector4 HerTint = new(0.98f, 0.48f, 0.63f, 0.52f);

    public FaceState Face;
    float LidDroop => Face.LidDroop;
    float Blush => Face.Blush;
    /// <summary>Couple mode: 1 turns the dark fur pink (the "her" penguin), 0 = the classic black penguin. Per scene, so per pet.</summary>
    public float FurPink;
    public Vector4 FurTint = HerTint;
    /// <summary>Seconds that drive the sliding tears; null = the system uptime. Settable for still renders and tests.</summary>
    public double? FaceClock;

    (float[] V, uint[] I) barMesh, ballMesh, dropMesh;
    int? beakLowerNode;
    Vector3 beakLo, beakHi;

    /// <summary>The meshes that do not come from the GLB (12 floats per vertex), by their DrawItem.Mesh id.</summary>
    public IEnumerable<(int Id, float[] Vertices, uint[] Indices)> GeneratedMeshes =>
        [(ArcMesh, ArcVertices, ArcIndices), (BarMesh, barMesh.V, barMesh.I), (BallMesh, ballMesh.V, ballMesh.I), (DropMesh, dropMesh.V, dropMesh.I)];

    void SetupFace()
    {
        barMesh = MakeRevolved(x => MathF.Abs(x) < 0.55f ? 1 : MathF.Sqrt(MathF.Max(0, 1 - MathF.Pow((MathF.Abs(x) - 0.55f) / 0.45f, 2))));
        ballMesh = MakeRevolved(x => MathF.Sqrt(MathF.Max(0, 1 - x * x)));
        dropMesh = MakeRevolved(x => 0.78f * (1 - x) * MathF.Sqrt(MathF.Max(0, 1 - x * x)) * 0.9f);

        if (!nodeIndex.TryGetValue("beak_lower", out var b0)) return;
        int? bi = Glb.Nodes[b0].Mesh != null ? b0 : Glb.Nodes[b0].Children.Where(c => Glb.Nodes[c].Mesh != null).Select(c => (int?)c).FirstOrDefault();
        if (bi is not int node || Glb.Nodes[node].Mesh is not int mi) return;
        beakLowerNode = node;
        var lo = new Vector3(float.PositiveInfinity);
        var hi = new Vector3(float.NegativeInfinity);
        var v = Glb.Meshes[mi].Vertices;
        for (int k = 0; k < v.Length; k += 12)
        {
            var p = new Vector3(v[k], v[k + 1], v[k + 2]);
            lo = Vector3.Min(lo, p); hi = Vector3.Max(hi, p);
        }
        beakLo = lo; beakHi = hi;
    }

    /// <summary>Surface of revolution about the x axis with radius profile r(x), x in -1...1 (unit size; callers scale it).</summary>
    static (float[], uint[]) MakeRevolved(Func<float, float> profile)
    {
        const int nx = 28, na = 14;
        var verts = new List<float>();
        var idx = new List<uint>();
        for (int i = 0; i <= nx; i++)
        {
            float x = -1 + 2 * (float)i / nx;
            float r = profile(x);
            const float e = 0.002f;
            float x1 = MathF.Min(1, x + e), x0 = MathF.Max(-1, x - e);
            float dr = (profile(x1) - profile(x0)) / (x1 - x0);
            for (int j = 0; j <= na; j++)
            {
                float a = (float)j / na * 2 * MathF.PI;
                var n = Vector3.Normalize(new Vector3(-dr, MathF.Cos(a), MathF.Sin(a)));
                verts.AddRange([x, r * MathF.Cos(a), r * MathF.Sin(a), n.X, n.Y, n.Z, (float)i / nx, (float)j / na, 1, 1, 1, 1]);
            }
        }
        for (int i = 0; i < nx; i++)
            for (int j = 0; j < na; j++)
            {
                uint a = (uint)(i * (na + 1) + j), b = a + 1, c = a + na + 1, d = c + 1;
                idx.AddRange([a, c, b, b, c, d]);
            }
        return (verts.ToArray(), idx.ToArray());
    }

    static Vector4 Opaque(uint hex) { var c = ColorMath.LinearHex(hex); c.W = 1; return c; }

    /// <summary>Appends the face parts, drawn after the fur like the happy arcs (numbers as in the Swift encodeFace).</summary>
    void AddFaceDraws(List<DrawItem> draws)
    {
        if (headIndex is not int head) return;
        var f = Face;
        var hm = WorldMatrix(head);
        var u = DrawU.Default();
        u.Roughness = 0.55f; u.Kind = 1;
        void Draw(int mesh, Mat4 model)
        {
            u.Model = model;
            u.NormalMat = model.NormalMatrix();
            draws.Add(new DrawItem(mesh, u, 0, -1));
        }
        static Mat4 T(float x, float y, float z) => Mat4.Translation(new(x, y, z));
        static Mat4 S(float x, float y, float z) => Mat4.Scaling(new(x, y, z));

        for (int k = 0; k < eyeSides.Count; k++)
        {
            var c = eyeSides[k].Centre;
            float inner = c.X > 0 ? -1 : 1;            // direction from this eye toward the face centre
            var basis = hm * Mat4.Translation(c);
            u.BaseColor = Opaque(0x1A1A1A); u.Clearcoat = 0; u.Roughness = 0.55f; u.Kind = 1;
            // brows (value per eye; L / R follow the eye node names)
            float bv = k == 0 ? f.BrowL : f.BrowR;
            if (MathF.Abs(bv) > 0.02f || MathF.Abs(f.BrowLift) > 0.02f)
            {
                float tilt = -inner * bv * 0.5f;
                float y = 0.2f - f.BrowLift * 0.07f + (bv > 0 ? -0.004f * bv : 0.006f * -bv);
                float len = 0.1f * MathF.Min(1, MathF.Max(MathF.Abs(bv), MathF.Abs(f.BrowLift)) * 4);
                Draw(BarMesh, basis * T(-inner * 0.004f, y, 0.125f) * Mat4.RotationZ(tilt) * S(len, 0.026f, 0.03f));
            }
            // flat closed eyes
            if (f.LineEyes > 0.02f) Draw(BarMesh, basis * T(0, -0.005f, 0.1f) * S(0.125f * f.LineEyes, 0.026f, 0.03f));
            // `> <` chevrons
            if (f.Squeeze > 0.02f)
            {
                const float ang = 0.62f;
                var apex = new Vector3(inner * 0.07f, -0.005f, 0.1f);
                foreach (float sgn in (float[])[1, -1])
                {
                    var dir = new Vector2(-inner * MathF.Cos(ang), sgn * MathF.Sin(ang));
                    float half = 0.09f * f.Squeeze;
                    var ctr = apex + new Vector3(dir.X * half, dir.Y * half, 0);
                    Draw(BarMesh, basis * Mat4.Translation(ctr) * Mat4.RotationZ(MathF.Atan2(dir.Y, dir.X)) * S(half, 0.026f, 0.03f));
                }
            }
            // tears: a welling bead on the lower lid, then two drops sliding down the cheek
            if (f.Tear > 0.02f)
            {
                u.BaseColor = Opaque(0xCFEAFF); u.Kind = 2; u.Clearcoat = 1; u.Roughness = 0.08f;
                float outer = -inner;
                float well = MathF.Min(1, f.Tear * 2);
                Draw(BallMesh, basis * T(outer * 0.07f, -0.15f - 0.01f * well, 0.11f) * Mat4.Scaling(new Vector3(0.036f, 0.028f, 0.028f) * well));
                if (f.Tear > 0.45f)
                {
                    float k2 = MathF.Min(1, (f.Tear - 0.45f) / 0.4f);
                    double clock = FaceClock ?? Environment.TickCount64 / 1000.0;
                    for (int n = 0; n < 2; n++)
                    {
                        float ph = (float)((clock * 0.9 + n * 0.5 + k * 0.17) % 1);
                        float yy = -0.15f - 0.03f - ph * 0.3f;
                        float sz = (0.028f + 0.008f * (1 - ph)) * k2;
                        float fade = 1 - MathF.Max(0, (ph - 0.75f) / 0.25f);
                        Draw(DropMesh, basis * T(outer * 0.07f * 1.1f, yy, 0.11f) * Mat4.RotationZ(MathF.PI / 2) * Mat4.Scaling(new Vector3(1.55f, 1, 1) * sz * fade));
                    }
                }
            }
        }
        // tongue on the lower beak (only visible while the beak is open)
        if (f.Tongue > 0.02f && beakLowerNode is int bi)
        {
            u.BaseColor = Opaque(0xFF8FA3); u.Kind = 1; u.Clearcoat = 0; u.Roughness = 0.45f;
            var p = new Vector3((beakLo.X + beakHi.X) * 0.5f, beakHi.Y - 0.11f, beakHi.Z + 0.08f);
            Draw(BallMesh, WorldMatrix(bi) * Mat4.Translation(p) * Mat4.Scaling(new Vector3(0.1f, 0.1f * 0.35f, 0.1f * 1.3f) * f.Tongue));
        }
    }
}
