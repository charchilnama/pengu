using System.Numerics;

namespace Pengu.Core.Outfits;

// Port of Sources/Pengu/Render/MeshKit.swift: tiny procedural geometry kit for the 3D outfit items (pure, no GPU).
// Built in the penguin's REST-WORLD space (x = penguin's left, y up, z = front). Normals come from the
// parametrisation (central differences), UVs are the parameters.

/// <summary>One vertex. Color.W = opacity, Color2.W = skin weight (0 body, 1 head), Params = (material, glow, pattern, count).</summary>
public struct OVertex
{
    public Vector3 Pos;
    public Vector3 Normal;
    public Vector2 Uv;
    public Vector4 Color;
    public Vector4 Color2;
    public Vector4 Params;
}

/// <summary>Surface look, stamped onto every vertex of a mesh.</summary>
public readonly struct OStyle
{
    public enum Mat { Fabric = 0, Satin = 1, Plastic = 2, Metal = 3, Glass = 4, Emissive = 5, Fuzz = 6, Canvas = 7 }
    public enum Pattern { None = 0, Ribs = 1, Stripes = 2, Party = 3, Dots = 4, Weave = 5, Knit = 6 }

    public readonly Mat Material;
    public readonly Vector4 C1;
    public readonly Vector4 C2;
    public readonly Pattern Pat;
    public readonly float Count;
    public readonly float Glow;

    public OStyle(Mat mat, uint hex, float alpha = 1, uint? hex2 = null, Pattern pattern = Pattern.None, float count = 0, float glow = 0)
    {
        Material = mat;
        var c1 = ColorMath.LinearHex(hex); c1.W = alpha; C1 = c1;
        var c2 = ColorMath.LinearHex(hex2 ?? hex); c2.W = 1; C2 = c2;
        Pat = pattern; Count = count; Glow = glow;
    }
}

public sealed class OMesh
{
    public const int FloatsPerVertex = 20;

    public List<OVertex> V = new();
    public List<uint> Idx = new();

    public bool IsEmpty => V.Count == 0;
    public int TriangleCount => Idx.Count / 3;

    public void Append(OMesh o)
    {
        uint b = (uint)V.Count;
        V.AddRange(o.V);
        foreach (var i in o.Idx) Idx.Add(i + b);
    }

    public OMesh Clone() => new() { V = new List<OVertex>(V), Idx = new List<uint>(Idx) };

    /// <summary>Applies an affine transform to positions (and normals by the inverse transpose). Returns a copy.</summary>
    public OMesh Transformed(Mat4 m)
    {
        var o = Clone();
        var nm = m.Inverted().Transposed();
        for (int i = 0; i < o.V.Count; i++)
        {
            var x = o.V[i];
            var p = m * new Vector4(x.Pos, 1);
            x.Pos = new Vector3(p.X, p.Y, p.Z);
            var n = nm * new Vector4(x.Normal, 0);
            var nn = new Vector3(n.X, n.Y, n.Z);
            x.Normal = nn.Length() > 1e-8f ? Vector3.Normalize(nn) : x.Normal;
            o.V[i] = x;
        }
        return o;
    }

    /// <summary>Stamps the style onto every vertex. Returns a copy.</summary>
    public OMesh Styled(OStyle s)
    {
        var o = Clone();
        for (int i = 0; i < o.V.Count; i++)
        {
            var x = o.V[i];
            x.Color = s.C1;
            x.Color2 = new Vector4(s.C2.X, s.C2.Y, s.C2.Z, x.Color2.W);
            x.Params = new Vector4((float)s.Material, s.Glow, (float)s.Pat, s.Count);
            o.V[i] = x;
        }
        return o;
    }

    /// <summary>Skin weight: 0 body, 1 head, null = the fur body's own neck blend (smoothstep over y 1.2...1.5). Returns a copy.</summary>
    public OMesh Skinned(float? w)
    {
        var o = Clone();
        for (int i = 0; i < o.V.Count; i++)
        {
            var x = o.V[i];
            float y = x.Pos.Y;
            float k;
            if (w.HasValue) k = w.Value;
            else { float t = Math.Min(1, Math.Max(0, (y - 1.2f) / 0.3f)); k = t * t * (3 - 2 * t); }
            x.Color2.W = k;
            o.V[i] = x;
        }
        return o;
    }

    public (Vector3 Lo, Vector3 Hi) Bounds
    {
        get
        {
            var lo = new Vector3(float.PositiveInfinity); var hi = new Vector3(float.NegativeInfinity);
            foreach (var x in V) { lo = Vector3.Min(lo, x.Pos); hi = Vector3.Max(hi, x.Pos); }
            return (lo, hi);
        }
    }

    /// <summary>Flat floats in the GPU layout (20 per vertex: pos3 normal3 uv2 color4 color2(4) params4).</summary>
    public float[] GpuFloats
    {
        get
        {
            var f = new float[V.Count * FloatsPerVertex];
            int k = 0;
            foreach (var x in V)
            {
                f[k++] = x.Pos.X; f[k++] = x.Pos.Y; f[k++] = x.Pos.Z;
                f[k++] = x.Normal.X; f[k++] = x.Normal.Y; f[k++] = x.Normal.Z;
                f[k++] = x.Uv.X; f[k++] = x.Uv.Y;
                f[k++] = x.Color.X; f[k++] = x.Color.Y; f[k++] = x.Color.Z; f[k++] = x.Color.W;
                f[k++] = x.Color2.X; f[k++] = x.Color2.Y; f[k++] = x.Color2.Z; f[k++] = x.Color2.W;
                f[k++] = x.Params.X; f[k++] = x.Params.Y; f[k++] = x.Params.Z; f[k++] = x.Params.W;
            }
            return f;
        }
    }
}

public static class MeshKit
{
    /// <summary>Catmull-Rom through pts evaluated at t in 0...1 (open) or periodic (closed).</summary>
    public static Vector3 Catmull(IReadOnlyList<Vector3> pts, float t, bool closed = false) =>
        CatmullCore(pts, t, closed, (a, b) => a + b, (a, b) => a - b, (a, k) => a * k);

    public static Vector4 Catmull(IReadOnlyList<Vector4> pts, float t, bool closed = false) =>
        CatmullCore(pts, t, closed, (a, b) => a + b, (a, b) => a - b, (a, k) => a * k);

    private static T CatmullCore<T>(IReadOnlyList<T> pts, float t, bool closed, Func<T, T, T> add, Func<T, T, T> sub, Func<T, float, T> mul)
    {
        int n = pts.Count;
        if (n == 1) return pts[0];
        int segs = closed ? n : n - 1;
        float s = (closed ? t - MathF.Floor(t) : Math.Min(Math.Max(t, 0), 1)) * segs;
        int i = Math.Min((int)s, segs - 1);
        float f = s - i;
        T P(int k)
        {
            if (closed) return pts[((k % n) + n) % n];
            if (k < 0) return add(pts[0], sub(pts[0], pts[1]));
            if (k >= n) return add(pts[n - 1], sub(pts[n - 1], pts[n - 2]));
            return pts[k];
        }
        T p0 = P(i - 1), p1 = P(i), p2 = P(i + 1), p3 = P(i + 2);
        float f2 = f * f, f3 = f2 * f;
        T a = mul(p1, 2f);
        T b = mul(sub(p2, p0), f);
        T c = mul(sub(add(sub(mul(p0, 2f), mul(p1, 5f)), mul(p2, 4f)), p3), f2);
        T d = mul(add(sub(sub(mul(p1, 3f), p0), mul(p2, 3f)), p3), f3);
        return mul(add(add(add(a, b), c), d), 0.5f);
    }

    /// <summary>A parametric surface on a (nu x nv) grid; normals = cross(dP/du, dP/dv), winding agrees; flip reverses both.</summary>
    public static OMesh Surface(int nu, int nv, Func<float, float, Vector3> f, bool flip = false, Vector2? uvScale = null)
    {
        var uvs = uvScale ?? new Vector2(1, 1);
        var m = new OMesh();
        const float e = 1e-3f;
        for (int j = 0; j <= nv; j++)
        {
            float v = (float)j / nv;
            for (int i = 0; i <= nu; i++)
            {
                float u = (float)i / nu;
                var p = f(u, v);
                // derivatives away from the poles / seams
                float vc = Math.Min(Math.Max(v, 0.004f), 0.996f);
                var du = f(u + e, vc) - f(u - e, vc);
                var dv = f(u, Math.Min(1, vc + e)) - f(u, Math.Max(0, vc - e));
                var n = Vector3.Cross(du, dv);
                float len = n.Length();
                n = len > 1e-12f ? n / len : new Vector3(0, 1, 0);
                if (flip) n = -n;
                m.V.Add(new OVertex { Pos = p, Normal = n, Uv = new Vector2(u * uvs.X, v * uvs.Y), Color = new Vector4(1, 1, 1, 1), Color2 = new Vector4(1, 1, 1, 0), Params = Vector4.Zero });
            }
        }
        int row = nu + 1;
        for (int j = 0; j < nv; j++)
            for (int i = 0; i < nu; i++)
            {
                uint a = (uint)(j * row + i), b = a + 1, c = a + (uint)row + 1, d = a + (uint)row;
                if (flip) m.Idx.AddRange(new[] { a, c, b, a, d, c }); else m.Idx.AddRange(new[] { a, b, c, a, c, d });
            }
        return m;
    }

    /// <summary>Flips the mesh if its normals mostly point toward the centre (so closed solids end up outward).</summary>
    public static OMesh Outward(OMesh m, Vector3 from)
    {
        float s = 0;
        foreach (var x in m.V) s += Vector3.Dot(x.Normal, x.Pos - from);
        if (!(s < 0)) return m;
        var o = m.Clone();
        for (int i = 0; i < o.V.Count; i++) { var x = o.V[i]; x.Normal = -x.Normal; o.V[i] = x; }
        for (int t = 0; t < o.Idx.Count; t += 3) (o.Idx[t + 1], o.Idx[t + 2]) = (o.Idx[t + 2], o.Idx[t + 1]);
        return o;
    }

    /// <summary>Elliptical ring at height Y (radii Rx, Rz, centre Cz / Cx).</summary>
    public readonly record struct Ring(float Y, float Rx, float Rz, float Cz, float Cx = 0);

    /// <summary>Elliptical rings stacked along y, smooth between them; optional radius ripple (ribs).</summary>
    public static OMesh Lathe(IReadOnlyList<Ring> rings, int segs = 48, int? steps = null, (float n, float amp)? ripple = null, bool flip = false, Vector2? uvScale = null)
    {
        var pts = rings.Select(r => new Vector4(r.Y, r.Rx, r.Rz, r.Cz)).ToList();
        var cxs = rings.Select(r => new Vector4(r.Cx, 0, 0, 0)).ToList();
        int nv = steps ?? Math.Max(8, rings.Count * 4);
        return Surface(segs, nv, (u, v) =>
        {
            var r = Catmull(pts, v); float cx = Catmull(cxs, v).X;
            float a = u * 2 * MathF.PI;
            float rip = ripple.HasValue ? 1 + ripple.Value.amp * MathF.Cos(ripple.Value.n * a) : 1;
            return new Vector3(cx + r.Y * rip * MathF.Sin(a), r.X, r.W + r.Z * rip * MathF.Cos(a));
        }, flip, uvScale);
    }

    /// <summary>Ellipsoid / sphere.</summary>
    public static OMesh Ellipsoid(Vector3 centre, Vector3 radii, int segs = 24, int rings = 14, Func<Vector3, float>? bump = null)
    {
        return Surface(segs, rings, (u, v) =>
        {
            float a = u * 2 * MathF.PI, b = v * MathF.PI;
            var d = new Vector3(MathF.Sin(b) * MathF.Sin(a), MathF.Cos(b), MathF.Sin(b) * MathF.Cos(a));
            float k = bump?.Invoke(d) ?? 1;
            return centre + new Vector3(d.X * radii.X, d.Y * radii.Y, d.Z * radii.Z) * k;
        }, flip: true);
    }

    /// <summary>Superellipsoid (rounded box for exponent ~0.3, 1 = ellipsoid).</summary>
    public static OMesh Superellipsoid(Vector3 centre, Vector3 half, float exponent, int segs = 40, int rings = 28)
    {
        float Sp(float x) => (x < 0 ? -1 : 1) * MathF.Pow(MathF.Abs(x), exponent);
        return Surface(segs, rings, (u, v) =>
        {
            float a = u * 2 * MathF.PI, b = (v - 0.5f) * MathF.PI;   // b: -pi/2 ... pi/2 (south -> north pole)
            return centre + new Vector3(half.X * Sp(MathF.Cos(b)) * Sp(MathF.Sin(a)), half.Y * Sp(MathF.Sin(b)), half.Z * Sp(MathF.Cos(b)) * Sp(MathF.Cos(a)));
        });
    }

    /// <summary>Sweep of an (optionally elliptical) cross-section along a Catmull-Rom path. radius(t) = (across, along-up) half sizes.</summary>
    public static OMesh Tube(IReadOnlyList<Vector3> path, Func<float, Vector2> radius, bool closed = false, int segs = 12, int? steps = null,
                             Vector3? up = null, Func<Vector3, Vector3>? upFn = null, bool caps = true, Vector2? uvScale = null)
    {
        var upV = up ?? new Vector3(0, 1, 0);
        int n = steps ?? Math.Max(12, path.Count * 6);
        (Vector3 p, Vector3 side, Vector3 nrm) Frame(float t)
        {
            var p = Catmull(path, t, closed);
            const float e = 1e-3f;
            var tan = Catmull(path, closed ? t + e : Math.Min(1, t + e), closed) - Catmull(path, closed ? t - e : Math.Max(0, t - e), closed);
            tan = tan.Length() > 1e-9f ? Vector3.Normalize(tan) : new Vector3(0, 0, 1);
            var rf = upFn?.Invoke(p) ?? upV;
            if (MathF.Abs(Vector3.Dot(rf, tan)) > 0.97f) rf = new Vector3(1, 0, 0);
            var nrm = Vector3.Normalize(rf - tan * Vector3.Dot(rf, tan));   // "up" in the section plane
            var side = Vector3.Cross(tan, nrm);
            return (p, side, nrm);
        }
        Vector3 Eval(float u, float v)
        {
            var f = Frame(v); var r = radius(v); float a = u * 2 * MathF.PI;
            return f.p + f.side * (MathF.Cos(a) * r.X) + f.nrm * (MathF.Sin(a) * r.Y);
        }
        var m = Surface(segs, n, Eval, uvScale: uvScale);
        // Surface() orients by (dP/du x dP/dv); make it outward by testing against the path centre line
        float s = 0;
        for (int k = 0; k < m.V.Count; k += 7)
        {
            float v = (float)(k / (segs + 1)) / n;
            s += Vector3.Dot(m.V[k].Normal, m.V[k].Pos - Frame(v).p);
        }
        if (s < 0) m = Surface(segs, n, Eval, flip: true, uvScale: uvScale);
        if (caps && !closed)
        {
            foreach (float end in new[] { 0f, 1f })
            {
                var f = Frame(end); var r = radius(end);
                var c = Surface(segs, 1, (u, v) =>
                {
                    float a = u * 2 * MathF.PI;
                    return f.p + (f.side * (MathF.Cos(a) * r.X) + f.nrm * (MathF.Sin(a) * r.Y)) * v;
                });
                c = OutwardCap(c, end == 0 ? -Vector3.Cross(f.side, f.nrm) : Vector3.Cross(f.side, f.nrm));
                m.Append(c);
            }
        }
        return m;
    }

    /// <summary>Forces a flat cap to face the given normal (normals + winding).</summary>
    private static OMesh OutwardCap(OMesh m, Vector3 normal)
    {
        var o = m.Clone();
        for (int i = 0; i < o.V.Count; i++) { var x = o.V[i]; x.Normal = normal; o.V[i] = x; }
        // winding: make geometric normal agree
        for (int t = 0; t < o.Idx.Count; t += 3)
        {
            var a = o.V[(int)o.Idx[t]].Pos; var b = o.V[(int)o.Idx[t + 1]].Pos; var c = o.V[(int)o.Idx[t + 2]].Pos;
            if (Vector3.Dot(Vector3.Cross(b - a, c - a), normal) < 0) (o.Idx[t + 1], o.Idx[t + 2]) = (o.Idx[t + 2], o.Idx[t + 1]);
        }
        return o;
    }

    /// <summary>Flat annulus / disc facing +y at height y (inner 0 = disc), elliptical (rx, rz) around (cx, cz).</summary>
    public static OMesh Disc(float y, float rx, float rz, float inner = 0, float cx = 0, float cz = 0, int segs = 48, bool down = false)
    {
        var m = Surface(segs, 1, (u, v) =>
        {
            float a = u * 2 * MathF.PI, k = inner + (1 - inner) * v;
            return new Vector3(cx + rx * k * MathF.Sin(a), y, cz + rz * k * MathF.Cos(a));
        });
        return OutwardCap(m, new Vector3(0, down ? -1 : 1, 0));
    }

    /// <summary>Matrix of an axis-angle rotation (simd float4x4(simd_quatf(angle:axis:))).</summary>
    public static Mat4 AxisAngle(float angle, Vector3 axis) => Mat4.FromQuaternion(Quaternion.CreateFromAxisAngle(Vector3.Normalize(axis), angle));

    /// <summary>Rotation about an axis through a pivot.</summary>
    public static Mat4 Rotate(float angle, Vector3 axis, Vector3? about = null)
    {
        var pivot = about ?? Vector3.Zero;
        return Mat4.Translation(pivot) * AxisAngle(angle, axis) * Mat4.Translation(-pivot);
    }

    /// <summary>Cheap deterministic hash noise in -1...1 (for the pom-pom fuzz).</summary>
    public static float HashNoise(float a, float b)
    {
        float s = MathF.Sin(a * 127.1f + b * 311.7f) * 43758.5453f;
        return (s - MathF.Floor(s)) * 2 - 1;
    }
}
