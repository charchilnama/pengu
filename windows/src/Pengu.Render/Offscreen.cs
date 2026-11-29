using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Pengu.Render;

public static class GpuDevice
{
    /// <summary>Creates a D3D11 device: the hardware GPU, or WARP (software) when asked or when no GPU works.</summary>
    public static (ID3D11Device Device, string Description) Create(bool warp = false)
    {
        FeatureLevel[] levels = [FeatureLevel.Level_11_1, FeatureLevel.Level_11_0];
        var flags = DeviceCreationFlags.BgraSupport;
        if (!warp)
        {
            var r = D3D11.D3D11CreateDevice(null, DriverType.Hardware, flags, levels, out ID3D11Device? hw);
            if (r.Success && hw != null) return (hw, Describe(hw, "hardware"));
        }
        var rw = D3D11.D3D11CreateDevice(null, DriverType.Warp, flags, levels, out ID3D11Device? sw);
        if (rw.Failure || sw == null) throw new InvalidOperationException($"D3D11CreateDevice failed: {rw}");
        return (sw, Describe(sw, "WARP"));
    }

    static string Describe(ID3D11Device d, string kind)
    {
        try
        {
            using var dxgi = d.QueryInterface<IDXGIDevice>();
            using var adapter = dxgi.GetAdapter();
            return $"{kind}: {adapter.Description.Description} (feature level {d.FeatureLevel})";
        }
        catch { return $"{kind} (feature level {d.FeatureLevel})"; }
    }
}

/// <summary>MSAA colour + depth target with a resolve and CPU readback (for tests, IoU and reference renders).</summary>
public sealed class OffscreenTarget : IDisposable
{
    public int Width { get; }
    public int Height { get; }
    public uint Samples { get; }
    readonly ID3D11Device device;
    readonly ID3D11Texture2D color, depth, resolved, staging;
    public ID3D11RenderTargetView Rtv { get; }
    public ID3D11DepthStencilView Dsv { get; }

    public OffscreenTarget(ID3D11Device device, int width, int height, uint samples = 4)
    {
        this.device = device;
        Width = width; Height = height;
        while (samples > 1 && device.CheckMultisampleQualityLevels(PenguinRenderer.ColorFormat, samples) == 0) samples /= 2;
        Samples = samples;
        var sd = new SampleDescription(samples, 0);
        color = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.ColorFormat,
            SampleDescription = sd, Usage = ResourceUsage.Default, BindFlags = BindFlags.RenderTarget,
        });
        depth = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.DepthFormat,
            SampleDescription = sd, Usage = ResourceUsage.Default, BindFlags = BindFlags.DepthStencil,
        });
        resolved = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.ColorFormat,
            // PHASE 8: also a render target, so the effects FRONT layer (Direct2D) can draw on the resolved image.
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default, BindFlags = BindFlags.ShaderResource | BindFlags.RenderTarget,
        });
        staging = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.ColorFormat,
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Staging, CPUAccessFlags = CpuAccessFlags.Read,
        });
        Rtv = device.CreateRenderTargetView(color);
        Dsv = device.CreateDepthStencilView(depth);
    }

    public void Clear()
    {
        var ctx = device.ImmediateContext;
        ctx.ClearRenderTargetView(Rtv, new Color4(0, 0, 0, 0));
        ctx.ClearDepthStencilView(Dsv, DepthStencilClearFlags.Depth, 1, 0);
    }

    /// <summary>Resolves and reads back premultiplied BGRA8 rows (tightly packed, top row first). <paramref name="overlay"/>
    /// (PHASE 8) draws on the resolved image before it is read (effects FRONT layer).</summary>
    public byte[] ReadBgra(Action<ID3D11Texture2D>? overlay = null)
    {
        var ctx = device.ImmediateContext;
        if (Samples > 1) ctx.ResolveSubresource(resolved, 0, color, 0, PenguinRenderer.ColorFormat);
        else ctx.CopyResource(resolved, color);
        overlay?.Invoke(resolved);
        ctx.CopyResource(staging, resolved);
        var map = ctx.Map(staging, 0, MapMode.Read, Vortice.Direct3D11.MapFlags.None);
        var outp = new byte[Width * Height * 4];
        unsafe
        {
            for (int y = 0; y < Height; y++)
                new ReadOnlySpan<byte>((byte*)map.DataPointer + y * map.RowPitch, Width * 4).CopyTo(outp.AsSpan(y * Width * 4));
        }
        ctx.Unmap(staging, 0);
        return outp;
    }

    public void Dispose()
    {
        Rtv.Dispose(); Dsv.Dispose();
        color.Dispose(); depth.Dispose(); resolved.Dispose(); staging.Dispose();
    }
}

public static class ImageOps
{
    /// <summary>Premultiplied BGRA to straight-alpha RGBA (for PNG).</summary>
    public static byte[] PremulBgraToRgba(byte[] bgra)
    {
        var o = new byte[bgra.Length];
        for (int i = 0; i < bgra.Length; i += 4)
        {
            int a = bgra[i + 3];
            if (a == 0) continue;
            o[i] = (byte)Math.Min(255, bgra[i + 2] * 255 / a);
            o[i + 1] = (byte)Math.Min(255, bgra[i + 1] * 255 / a);
            o[i + 2] = (byte)Math.Min(255, bgra[i] * 255 / a);
            o[i + 3] = (byte)a;
        }
        return o;
    }

    /// <summary>Premultiplied BGRA composited over an opaque background colour, as RGBA.</summary>
    public static byte[] OverBackground(byte[] bgra, byte r, byte g, byte b)
    {
        var o = new byte[bgra.Length];
        for (int i = 0; i < bgra.Length; i += 4)
        {
            int ia = 255 - bgra[i + 3];
            o[i] = (byte)Math.Min(255, bgra[i + 2] + r * ia / 255);
            o[i + 1] = (byte)Math.Min(255, bgra[i + 1] + g * ia / 255);
            o[i + 2] = (byte)Math.Min(255, bgra[i] + b * ia / 255);
            o[i + 3] = 255;
        }
        return o;
    }
}
