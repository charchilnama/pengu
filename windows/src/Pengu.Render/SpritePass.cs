using System.Numerics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Core.Reactions;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Pengu.Render;

/// <summary>
/// Port of the sprite pass of the Mac PenguinRenderer (encodeSprites): camera-facing billboards from one atlas, up to
/// 128 instances per draw, sorted back to front, premultiplied blend, no depth test. Drawn twice per frame: the sprites
/// with <c>Front == false</c> before the penguin, the others after the fur and outfits.
/// </summary>
public sealed class SpritePass : IDisposable
{
    public const int MaxSprites = 128;

    [StructLayout(LayoutKind.Sequential)]
    struct SpriteInst { public Vector4 PosSize, UvRect, Tint, RotAspect; }

    [StructLayout(LayoutKind.Sequential)]
    struct SpriteU { public Mat4 ViewProj; public Vector4 CamPos; }

    readonly ID3D11Device device;
    readonly ID3D11VertexShader vs;
    readonly ID3D11PixelShader ps;
    readonly ID3D11Buffer cb, instances;
    readonly ID3D11ShaderResourceView instancesView;
    readonly ID3D11SamplerState sampler;
    readonly ID3D11Texture2D atlasTex;
    readonly ID3D11ShaderResourceView atlas;
    readonly SpriteInst[] staging = new SpriteInst[MaxSprites];

    public SpriteAtlasLayout Layout { get; }
    /// <summary>Where the atlas pixels came from (for logs and the render tool).</summary>
    public string AtlasSource { get; }

    /// <param name="atlasPremulRgba">SpriteAtlasLayout.WidthPx x HeightPx premultiplied RGBA8 (row 0 = top), or null for the placeholder atlas.</param>
    public SpritePass(ID3D11Device device, string? spriteFolder, byte[]? atlasPremulRgba, string atlasSource)
    {
        this.device = device;
        Layout = new SpriteAtlasLayout(spriteFolder);
        string src = ShaderKit.Load("Sprites.hlsl");
        vs = device.CreateVertexShader(ShaderKit.Compile(src, "vs_sprite", "vs_5_0", "Sprites.hlsl"));
        ps = device.CreatePixelShader(ShaderKit.Compile(src, "fs_sprite", "ps_5_0", "Sprites.hlsl"));
        cb = device.CreateBuffer(new BufferDescription((uint)((Unsafe.SizeOf<SpriteU>() + 15) / 16 * 16), BindFlags.ConstantBuffer, ResourceUsage.Dynamic, CpuAccessFlags.Write));
        int stride = Unsafe.SizeOf<SpriteInst>();
        instances = device.CreateBuffer(new BufferDescription((uint)(stride * MaxSprites), BindFlags.ShaderResource, ResourceUsage.Dynamic,
            CpuAccessFlags.Write, ResourceOptionFlags.BufferStructured, (uint)stride));
        instancesView = device.CreateShaderResourceView(instances, new ShaderResourceViewDescription
        {
            Format = Format.Unknown, ViewDimension = ShaderResourceViewDimension.Buffer,
            Buffer = new BufferShaderResourceView { FirstElement = 0, NumElements = MaxSprites },
        });
        sampler = device.CreateSamplerState(new SamplerDescription
        {
            Filter = Filter.MinMagMipLinear, AddressU = TextureAddressMode.Clamp, AddressV = TextureAddressMode.Clamp,
            AddressW = TextureAddressMode.Clamp, MaxAnisotropy = 1, ComparisonFunc = ComparisonFunction.Never, MinLOD = 0, MaxLOD = float.MaxValue,
        });
        var pixels = atlasPremulRgba ?? PlaceholderAtlas(Layout);
        AtlasSource = atlasPremulRgba != null ? atlasSource : "placeholder (no baked atlas)";
        if (pixels.Length != SpriteAtlasLayout.WidthPx * SpriteAtlasLayout.HeightPx * 4)
            throw new ArgumentException($"sprite atlas must be {SpriteAtlasLayout.WidthPx} x {SpriteAtlasLayout.HeightPx} RGBA");
        atlasTex = device.CreateTexture2D(new Texture2DDescription
        {
            Width = SpriteAtlasLayout.WidthPx, Height = SpriteAtlasLayout.HeightPx, ArraySize = 1, MipLevels = 0,
            Format = Format.R8G8B8A8_UNorm, SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default,
            BindFlags = BindFlags.ShaderResource | BindFlags.RenderTarget, MiscFlags = ResourceOptionFlags.GenerateMips,
        });
        device.ImmediateContext.UpdateSubresource(pixels, atlasTex, 0, (uint)(SpriteAtlasLayout.WidthPx * 4), 0);
        atlas = device.CreateShaderResourceView(atlasTex);
        device.ImmediateContext.GenerateMips(atlas);   // Mac: blit.generateMipmaps (premultiplied, so box filtering is correct)
    }

    /// <summary>Draws the sprites of one group (behind or front), back to front. Returns the number drawn.</summary>
    public int Encode(ID3D11DeviceContext ctx, PenguinScene scene, Mat4 viewProj, Vector3 camPos, bool front,
                      ID3D11BlendState premul, ID3D11DepthStencilState depthOff)
    {
        var anchors = new[] { scene.SpriteAnchorPoint(SpriteAnchor.Root), scene.SpriteAnchorPoint(SpriteAnchor.Head), Vector3.Zero };
        var items = new List<(float Dist, SpriteInst Inst)>();
        foreach (var s in scene.Sprites)
        {
            if (s.Front != front || !(s.Alpha > 0.003) || !(s.Size > 0)) continue;
            var a = s.Anchor == SpriteAnchor.Root ? anchors[0] : s.Anchor == SpriteAnchor.Head ? anchors[1] : anchors[2];
            var p = a + new Vector3((float)s.X, (float)s.Y, (float)s.Z);
            var uv = Layout.Cell(s.Kind);
            var inst = new SpriteInst
            {
                PosSize = new(p, (float)s.Size),
                UvRect = new(uv.U0, uv.V0, uv.U1, uv.V1),
                Tint = new((float)s.Tint.R, (float)s.Tint.G, (float)s.Tint.B, (float)Math.Min(1, Math.Max(0, s.Alpha))),
                RotAspect = new((float)Math.Cos(s.Rotation), (float)Math.Sin(s.Rotation), (float)Layout.Aspect(s.Kind), s.FlipX ? -1 : 1),
            };
            items.Add(((p - camPos).Length(), inst));
            if (items.Count >= MaxSprites) break;
        }
        if (items.Count == 0) return 0;
        int n = 0;
        foreach (var it in items.OrderByDescending(x => x.Dist)) staging[n++] = it.Inst;   // stable, like Swift's sort

        var map = ctx.Map(instances, 0, MapMode.WriteDiscard, Vortice.Direct3D11.MapFlags.None);
        unsafe { fixed (SpriteInst* src = staging) Buffer.MemoryCopy(src, (void*)map.DataPointer, Unsafe.SizeOf<SpriteInst>() * MaxSprites, Unsafe.SizeOf<SpriteInst>() * n); }
        ctx.Unmap(instances, 0);
        var u = new SpriteU { ViewProj = viewProj, CamPos = new(camPos, 1) };
        var cm = ctx.Map(cb, 0, MapMode.WriteDiscard, Vortice.Direct3D11.MapFlags.None);
        unsafe { Unsafe.Write((void*)cm.DataPointer, u); }
        ctx.Unmap(cb, 0);

        ctx.IASetInputLayout(null);
        ctx.IASetPrimitiveTopology(PrimitiveTopology.TriangleStrip);
        ctx.VSSetShader(vs);
        ctx.PSSetShader(ps);
        ctx.VSSetConstantBuffer(0, cb);
        ctx.VSSetShaderResource(0, instancesView);
        ctx.PSSetShaderResource(1, atlas);
        ctx.PSSetSampler(0, sampler);
        ctx.OMSetDepthStencilState(depthOff);
        ctx.OMSetBlendState(premul);
        ctx.DrawInstanced(4, (uint)n, 0, 0);
        ctx.VSSetShaderResource(0, null!);
        return n;
    }

    /// <summary>
    /// Development stand-in until the real artwork exists on Windows: each kind's content rect filled with a soft,
    /// premultiplied rounded shape in a per-kind colour, so placement, size, rotation, fades and layering can be checked.
    /// NOT the Mac art.
    /// </summary>
    public static byte[] PlaceholderAtlas(SpriteAtlasLayout layout)
    {
        int W = SpriteAtlasLayout.WidthPx, H = SpriteAtlasLayout.HeightPx;
        var px = new byte[W * H * 4];
        foreach (var k in Enum.GetValues<SpriteKind>())
        {
            var r = layout.PixelRect(k);
            double hue = (int)k * 0.618034 % 1.0;
            double cr = 0.5 + 0.5 * Math.Cos(2 * Math.PI * hue), cg = 0.5 + 0.5 * Math.Cos(2 * Math.PI * (hue - 1.0 / 3)), cbl = 0.5 + 0.5 * Math.Cos(2 * Math.PI * (hue - 2.0 / 3));
            double cx = r.X + r.W / 2, cy = r.Y + r.H / 2, rad = Math.Min(r.W, r.H) * 0.18;
            for (int y = (int)r.Y; y < (int)Math.Ceiling(r.Y + r.H); y++)
                for (int x = (int)r.X; x < (int)Math.Ceiling(r.X + r.W); x++)
                {
                    // rounded-rect signed distance, 1.5 px soft edge; a darker outline ring 3 px wide
                    double qx = Math.Abs(x + 0.5 - cx) - (r.W / 2 - rad), qy = Math.Abs(y + 0.5 - cy) - (r.H / 2 - rad);
                    double d = Math.Sqrt(Math.Max(qx, 0) * Math.Max(qx, 0) + Math.Max(qy, 0) * Math.Max(qy, 0)) + Math.Min(Math.Max(qx, qy), 0) - rad;
                    double a = Math.Clamp(0.5 - d / 1.5, 0, 1);
                    if (a <= 0) continue;
                    double ink = d > -3 ? 0.35 : 1.0;
                    int o = (y * W + x) * 4;
                    px[o] = (byte)Math.Round(255 * cr * ink * a);
                    px[o + 1] = (byte)Math.Round(255 * cg * ink * a);
                    px[o + 2] = (byte)Math.Round(255 * cbl * ink * a);
                    px[o + 3] = (byte)Math.Round(255 * a);
                }
        }
        return px;
    }

    public void Dispose()
    {
        atlas.Dispose(); atlasTex.Dispose(); sampler.Dispose();
        instancesView.Dispose(); instances.Dispose(); cb.Dispose(); ps.Dispose(); vs.Dispose();
    }
}
