using System.Numerics;
using System.Runtime.InteropServices;

namespace Pengu.Core;

/// <summary>
/// 4x4 float matrix stored as four COLUMNS, exactly like Swift simd float4x4 (Mac reference: PenguinRenderer.swift).
/// Products follow the column-vector convention: (A * B) * v = A * (B * v). Uploaded to HLSL as-is (column_major).
/// </summary>
[StructLayout(LayoutKind.Sequential)]
public struct Mat4
{
    public Vector4 C0, C1, C2, C3;

    public Mat4(Vector4 c0, Vector4 c1, Vector4 c2, Vector4 c3) { C0 = c0; C1 = c1; C2 = c2; C3 = c3; }

    public static Mat4 Identity => new(new(1, 0, 0, 0), new(0, 1, 0, 0), new(0, 0, 1, 0), new(0, 0, 0, 1));

    public static Vector4 operator *(Mat4 m, Vector4 v) => m.C0 * v.X + m.C1 * v.Y + m.C2 * v.Z + m.C3 * v.W;

    public static Mat4 operator *(Mat4 a, Mat4 b) => new(a * b.C0, a * b.C1, a * b.C2, a * b.C3);

    public Vector3 TransformPoint(Vector3 p) { var r = this * new Vector4(p, 1); return new(r.X, r.Y, r.Z); }

    public static Mat4 Translation(Vector3 t) { var m = Identity; m.C3 = new(t, 1); return m; }

    public static Mat4 Scaling(Vector3 s) => new(new(s.X, 0, 0, 0), new(0, s.Y, 0, 0), new(0, 0, s.Z, 0), new(0, 0, 0, 1));

    /// <summary>Rotation matrix of a unit quaternion (x, y, z, w), same as simd float4x4(simd_quatf).</summary>
    public static Mat4 FromQuaternion(Quaternion q)
    {
        float x = q.X, y = q.Y, z = q.Z, w = q.W;
        return new(
            new(1 - 2 * (y * y + z * z), 2 * (x * y + w * z), 2 * (x * z - w * y), 0),
            new(2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x), 0),
            new(2 * (x * z + w * y), 2 * (y * z - w * x), 1 - 2 * (x * x + y * y), 0),
            new(0, 0, 0, 1));
    }

    public static Mat4 RotationX(float a) { float c = MathF.Cos(a), s = MathF.Sin(a); return new(new(1, 0, 0, 0), new(0, c, s, 0), new(0, -s, c, 0), new(0, 0, 0, 1)); }
    public static Mat4 RotationY(float a) { float c = MathF.Cos(a), s = MathF.Sin(a); return new(new(c, 0, -s, 0), new(0, 1, 0, 0), new(s, 0, c, 0), new(0, 0, 0, 1)); }
    public static Mat4 RotationZ(float a) { float c = MathF.Cos(a), s = MathF.Sin(a); return new(new(c, s, 0, 0), new(-s, c, 0, 0), new(0, 0, 1, 0), new(0, 0, 0, 1)); }

    /// <summary>three.js Euler order 'XYZ': R = Rx * Ry * Rz (Mac: eulerXYZ).</summary>
    public static Mat4 EulerXYZ(Vector3 e) => RotationX(e.X) * RotationY(e.Y) * RotationZ(e.Z);

    /// <summary>Right-handed perspective, depth 0...1 (Mac: perspective(fovyDeg:aspect:near:far:)).</summary>
    public static Mat4 Perspective(float fovyDeg, float aspect, float near, float far)
    {
        float y = 1 / MathF.Tan(fovyDeg * MathF.PI / 360);
        float x = y / aspect;
        float z = far / (near - far);
        return new(new(x, 0, 0, 0), new(0, y, 0, 0), new(0, 0, z, -1), new(0, 0, z * near, 0));
    }

    /// <summary>Mac: lookAt(eye:target:up:).</summary>
    public static Mat4 LookAt(Vector3 eye, Vector3 target, Vector3? upOpt = null)
    {
        var up = upOpt ?? Vector3.UnitY;
        var z = Vector3.Normalize(eye - target);
        var x = Vector3.Normalize(Vector3.Cross(up, z));
        var y = Vector3.Cross(z, x);
        return new(new(x.X, y.X, z.X, 0), new(x.Y, y.Y, z.Y, 0), new(x.Z, y.Z, z.Z, 0),
                   new(-Vector3.Dot(x, eye), -Vector3.Dot(y, eye), -Vector3.Dot(z, eye), 1));
    }

    public Mat4 Transposed() => new(
        new(C0.X, C1.X, C2.X, C3.X), new(C0.Y, C1.Y, C2.Y, C3.Y),
        new(C0.Z, C1.Z, C2.Z, C3.Z), new(C0.W, C1.W, C2.W, C3.W));

    /// <summary>General inverse (via System.Numerics on the transposed layout: inv(T(M)) = T(inv(M))).</summary>
    public Mat4 Inverted()
    {
        // System.Numerics rows hold our columns, i.e. N = transpose(M).
        var n = new Matrix4x4(C0.X, C0.Y, C0.Z, C0.W, C1.X, C1.Y, C1.Z, C1.W,
                              C2.X, C2.Y, C2.Z, C2.W, C3.X, C3.Y, C3.Z, C3.W);
        if (!Matrix4x4.Invert(n, out var i)) return Identity;
        return new(new(i.M11, i.M12, i.M13, i.M14), new(i.M21, i.M22, i.M23, i.M24),
                   new(i.M31, i.M32, i.M33, i.M34), new(i.M41, i.M42, i.M43, i.M44));
    }

    /// <summary>Normal matrix: transpose(inverse(M)).</summary>
    public Mat4 NormalMatrix() => Inverted().Transposed();
}

public static class ColorMath
{
    /// <summary>sRGB hex to linear rgb * intensity, w = 0 (Mac: linearHex).</summary>
    public static Vector4 LinearHex(uint hex, float intensity = 1)
    {
        static float Lin(float c) => c <= 0.04045f ? c / 12.92f : MathF.Pow((c + 0.055f) / 1.055f, 2.4f);
        float r = ((hex >> 16) & 0xff) / 255f, g = ((hex >> 8) & 0xff) / 255f, b = (hex & 0xff) / 255f;
        return new(Lin(r) * intensity, Lin(g) * intensity, Lin(b) * intensity, 0);
    }
}
