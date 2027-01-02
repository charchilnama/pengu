using System.Numerics;
using Pengu.Core;
using Pengu.Render;
using Xunit;

namespace Pengu.Tests;

/// <summary>Couple mode on WARP: the pink fur and every face channel must change the picture.</summary>
public class CoupleGpuTests
{
    [Fact]
    public void PinkAndEveryFaceChannel_ChangeThePicture()
    {
        var (device, _) = GpuDevice.Create(warp: true);
        using (device)
        using (var r = new PenguinRenderer(device, Repo.Assets))
        using (var t = new OffscreenTarget(device, 400, 480))
        {
            var s = r.Scene;
            s.FaceClock = 0.3;
            var cam = PenguinCamera.Pet(400f / 480);
            byte[] Shot(FaceState face, float eyes = 1, float pink = 0, float beak = 0)
            {
                s.Face = face; s.EyeOpen = eyes; s.FurPink = pink;
                var b = s.RestPose("beak_lower")!.Value;
                s.Pose["beak_lower"] = b with { Rotation = new Vector3(beak, 0, 0) };
                t.Clear();
                r.Encode(t.Rtv, t.Dsv, 400, 480, cam.ViewProj, cam.Eye);
                return t.ReadBgra();
            }
            static int Diff(byte[] a, byte[] b)
            {
                int n = 0;
                for (int i = 0; i < a.Length; i += 4)
                    if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) n++;
                return n;
            }
            var plain = Shot(default);
            Assert.True(Diff(plain, Shot(default, pink: 1)) > 2000, "pink fur");
            Assert.True(Diff(plain, Shot(new() { BrowL = 1, BrowR = 1 })) > 20, "brows");
            Assert.True(Diff(plain, Shot(new() { BrowLift = 1 })) > 20, "brow lift");
            Assert.True(Diff(plain, Shot(new() { Tear = 1 })) > 20, "tears");
            Assert.True(Diff(plain, Shot(new() { Blush = 1 })) > 100, "blush");
            Assert.True(Diff(plain, Shot(new() { LidDroop = 1 })) > 50, "lid droop");
            var closed = Shot(default, eyes: 0);
            Assert.True(Diff(closed, Shot(new() { Squeeze = 1 }, eyes: 0)) > 20, "squeeze");
            Assert.True(Diff(closed, Shot(new() { LineEyes = 1 }, eyes: 0)) > 20, "line eyes");
            Assert.True(Diff(Shot(default, beak: 0.35f), Shot(new() { Tongue = 1 }, beak: 0.35f)) > 10, "tongue");
        }
    }
}
