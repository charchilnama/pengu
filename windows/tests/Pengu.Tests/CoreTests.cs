using System.Numerics;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

static class Repo
{
    /// <summary>Repo root: searched upward from the test binary, then from the current directory (builds with
    /// --artifacts-path put the binary outside the repo), or PENGU_REPO.</summary>
    public static string Root
    {
        get
        {
            foreach (var start in new[] { AppContext.BaseDirectory, Environment.CurrentDirectory })
            {
                var d = new DirectoryInfo(start);
                while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
                if (d != null) return d.FullName;
            }
            var env = Environment.GetEnvironmentVariable("PENGU_REPO");
            if (env != null && Directory.Exists(Path.Combine(env, "Resources", "penguin"))) return env;
            throw new DirectoryNotFoundException("repo root not found (run from inside the repo or set PENGU_REPO)");
        }
    }
    public static string Assets => Path.Combine(Root, "Resources", "penguin");
}

public class MathTests
{
    static void Near(Mat4 a, Mat4 b, float eps = 1e-5f)
    {
        foreach (var (x, y) in new[] { (a.C0, b.C0), (a.C1, b.C1), (a.C2, b.C2), (a.C3, b.C3) })
            Assert.True(Vector4.Distance(x, y) < eps, $"{x} vs {y}");
    }

    [Fact]
    public void InverseTimesMatrixIsIdentity()
    {
        var m = Mat4.Translation(new(1, 2, 3)) * Mat4.EulerXYZ(new(0.3f, -0.7f, 1.1f)) * Mat4.Scaling(new(1.2f, 0.8f, 1.5f));
        Near(m * m.Inverted(), Mat4.Identity);
    }

    [Fact]
    public void EulerSingleAxisMatchesQuaternion()
    {
        Near(Mat4.EulerXYZ(new(0.4f, 0, 0)), Mat4.FromQuaternion(Quaternion.CreateFromAxisAngle(Vector3.UnitX, 0.4f)));
        Near(Mat4.EulerXYZ(new(0, 0.4f, 0)), Mat4.FromQuaternion(Quaternion.CreateFromAxisAngle(Vector3.UnitY, 0.4f)));
        Near(Mat4.EulerXYZ(new(0, 0, 0.4f)), Mat4.FromQuaternion(Quaternion.CreateFromAxisAngle(Vector3.UnitZ, 0.4f)));
    }

    [Fact]
    public void PerspectiveMapsNearToZeroAndFarToOne()
    {
        var p = Mat4.Perspective(30, 1, 0.1f, 100);
        var n = p * new Vector4(0, 0, -0.1f, 1);
        var f = p * new Vector4(0, 0, -100, 1);
        Assert.Equal(0, n.Z / n.W, 4);
        Assert.Equal(1, f.Z / f.W, 4);
    }

    [Fact]
    public void LinearHexMatchesSrgbCurve()
    {
        var c = ColorMath.LinearHex(0xffffff, 0.5f);
        Assert.Equal(0.5f, c.X, 5);
        Assert.Equal(0f, ColorMath.LinearHex(0x000000).X);
    }
}

public class PngTests
{
    [Fact]
    public void EncodeDecodeRoundTrip()
    {
        var rng = new Random(7);
        var px = new byte[37 * 23 * 4];
        rng.NextBytes(px);
        var img = Png.Decode(Png.Encode(37, 23, px));
        Assert.Equal(37, img.Width);
        Assert.Equal(23, img.Height);
        Assert.Equal(px, img.Rgba);
    }

    [Fact]
    public void DecodesPenguinMaps()
    {
        var img = Png.Decode(File.ReadAllBytes(Path.Combine(Repo.Assets, "length.png")));
        Assert.Equal(1024, img.Width);
        Assert.Equal(512, img.Height);
    }
}

public class GlbTests
{
    [Fact]
    public void LoadsThePenguinModel()
    {
        var g = Glb.Load(Path.Combine(Repo.Assets, "blockout.glb"));
        Assert.Equal(24, g.Nodes.Count);
        Assert.Equal(14, g.Meshes.Count);
        Assert.Equal(6, g.Materials.Count);
        Assert.Single(g.Images);
        Assert.Equal([23], g.SceneRoots);
        Assert.Equal("root", g.Nodes[23].Name);
        Assert.All(g.Meshes, m => Assert.Equal(0, m.Vertices.Length % 12));
        Assert.All(g.Meshes, m => Assert.All(m.Indices, i => Assert.True(i < m.Vertices.Length / 12)));
        Assert.True(g.Materials[3].Clearcoat > 0);           // eye
        Assert.True(g.Meshes[1].HasColor);                   // flipper vertex colours
        Assert.Equal(0, g.Materials[0].TextureImage);        // body markings
    }
}

public class PoseTests
{
    [Fact]
    public void IdleAtZeroIsTheRestPoseWithHeadDrift()
    {
        var p = PenguinPoses.Idle(0);
        Assert.Equal(1, p.BodyScaleY, 12);
        Assert.Equal(0.03 * Math.Sin(1), p.HeadRotX, 12);
        Assert.Equal(PenguinPoses.FlipperRest, p.FlipperOut, 12);
    }

    [Fact]
    public void HappyHopsThenSquashes()
    {
        var air = PenguinPoses.Happy(0.2);      // phase 0.32 < 0.72: in the air
        Assert.True(air.RootY > 0.3);
        var land = PenguinPoses.Happy(0.55);    // phase 0.88: squash on landing
        Assert.Equal(0, land.RootY);
        Assert.True(land.BodyScaleY < 1);
        Assert.Equal(1, land.HappyEyes);
    }

    [Fact]
    public void SeededRngIsTheLcg()
    {
        var r = PenguinRandom.Seeded();
        ulong s = (20261012UL * 1664525UL + 1013904223UL) % 4294967296UL;
        Assert.Equal(s / 4294967296.0, r(), 15);
    }

    [Fact]
    public void AnimatorBlinksAfterOneAndAHalfSeconds()
    {
        var a = new PenguinAnimator();
        for (int i = 0; i < 90; i++) a.Update(1.0 / 60);   // 1.5 s
        Assert.Equal(1, a.EyeOpen);
        a.Update(1.0 / 60);                                  // blink starts
        a.Update(0.07);                                      // half way: eyes nearly closed
        Assert.True(a.EyeOpen < 0.2, $"eyeOpen {a.EyeOpen}");
    }
}

public class SceneTests
{
    static PenguinScene Scene() => new(Glb.Load(Path.Combine(Repo.Assets, "blockout.glb")), FurParams.Load(Path.Combine(Repo.Assets, "params.json")));

    [Fact]
    public void RestDrawListIsBaseMeshesThenFourShellDraws()
    {
        var draws = Scene().BuildDraws();
        Assert.Equal(18, draws.Count);                       // 14 meshes + body, 2 flippers, tail shells
        Assert.All(draws.Take(14), d => Assert.Equal(0, d.Instances));
        Assert.All(draws.Skip(14), d => Assert.True(d.Instances > 0));
        Assert.Equal(32, draws[14].Instances);               // body shells from params.json
    }

    [Fact]
    public void HappyHidesOpenEyesAndAddsArcs()
    {
        var s = Scene();
        var pose = PenguinPoses.Happy(0.22);
        s.ApplyRig(PenguinRigTransforms.Make(pose, 1, s.MakeRest()), pose);
        var draws = s.BuildDraws();
        Assert.Equal(2, draws.Count(d => d.Mesh == -1));
        Assert.Equal(8 + 4 + 2, draws.Count);
    }

    [Fact]
    public void ShellScaleKeepsAtLeastSix()
    {
        var s = Scene();
        s.ShellScale = 0.1f;
        Assert.Equal(6, s.ScaledShells(32));
        s.ShellScale = 0.5f;
        Assert.Equal(16, s.ScaledShells(32));
        Assert.Equal(0.5f, PenguinScene.RecommendedShellScale(225));
    }

    [Fact]
    public void BodyHitAreaCoversThePenguinNotTheCorners()
    {
        var b = PetGeometry.BodyRect;
        Assert.True(PetGeometry.IsOverBody((b.X0 + b.X1) / 2, (b.Y0 + b.Y1) / 2));
        Assert.True(PetGeometry.IsOverBody(PetGeometry.HeadPoint.X, PetGeometry.HeadPoint.Y));
        Assert.False(PetGeometry.IsOverBody(5, 5));
        Assert.False(PetGeometry.IsOverBody(PetGeometry.Width - 5, 5));
        Assert.False(PetGeometry.IsOverBody(PetGeometry.Width / 2, PetGeometry.HeadTop.Y - 10));   // above the head
        Assert.InRange(PetGeometry.FeetPoint.Y, PetGeometry.Height * 0.85f, PetGeometry.Height);
    }

    [Fact]
    public void IoUOfIdenticalMasksIsOne()
    {
        var a = new byte[16 * 4];
        a[3] = 255; a[7] = 255;
        Assert.Equal(1, Silhouette.IoU(a, a));
        var b = (byte[])a.Clone(); b[7] = 0;
        Assert.Equal(0.5, Silhouette.IoU(a, b));
    }
}
