using Pengu.Core;
using Pengu.Render;
using Xunit;

namespace Pengu.Tests;

/// <summary>Offscreen renders on WARP (software rasterizer: same result on any machine, no GPU needed).</summary>
public class RenderTests
{
    static byte[] RenderRgba(bool warp, int w, int h, Action<PenguinScene>? setup = null)
    {
        var (device, _) = GpuDevice.Create(warp);
        using (device)
        using (var r = new PenguinRenderer(device, Repo.Assets))
        using (var t = new OffscreenTarget(device, w, h))
        {
            setup?.Invoke(r.Scene);
            var cam = PenguinCamera.Pet((float)w / h);
            t.Clear();
            r.Encode(t.Rtv, t.Dsv, w, h, cam.ViewProj, cam.Eye);
            return ImageOps.PremulBgraToRgba(t.ReadBgra());
        }
    }

    [Fact]
    public void RestPenguinFillsTheExpectedPartOfThePetWindow()
    {
        const int w = 200, h = 240;
        var rgba = RenderRgba(warp: true, w, h);
        var b = Silhouette.Bounds(rgba, w) ?? throw new Exception("nothing rendered");
        int covered = 0;
        for (int i = 3; i < rgba.Length; i += 4) if (rgba[i] >= 128) covered++;
        double coverage = (double)covered / (w * h);
        Assert.InRange(coverage, 0.18, 0.30);                 // measured 23.5 % at 400x480 and 600x720
        Assert.InRange((b.X0 + b.X1) / 2.0, w / 2.0 - 3, w / 2.0 + 3);   // symmetric about the centre
        Assert.InRange(b.Y1, (int)(h * 0.85), h - 1);         // feet near the bottom of the window
        Assert.InRange(b.Y0, (int)(h * 0.25), (int)(h * 0.45)); // headroom above for hops and props
    }

    [Fact]
    public void HardwareAndWarpSilhouettesAgree()
    {
        const int w = 200, h = 240;
        var warp = RenderRgba(warp: true, w, h);
        var hw = RenderRgba(warp: false, w, h);   // falls back to WARP on machines without a GPU
        Assert.True(Silhouette.IoU(warp, hw) >= 0.99, $"IoU {Silhouette.IoU(warp, hw):0.0000}");
    }

    [Fact]
    public void HopLiftsTheSilhouette()
    {
        const int w = 200, h = 240;
        var rest = RenderRgba(true, w, h);
        var hop = RenderRgba(true, w, h, s =>
        {
            var pose = PenguinPoses.Happy(0.22);
            s.ApplyRig(PenguinRigTransforms.Make(pose, 1, s.MakeRest()), pose);
        });
        var br = Silhouette.Bounds(rest, w)!.Value;
        var bh = Silhouette.Bounds(hop, w)!.Value;
        Assert.True(bh.Y1 < br.Y1 - 10, $"feet rest {br.Y1}, hop {bh.Y1}");
    }
}
