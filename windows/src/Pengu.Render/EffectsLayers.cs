using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Core.Effects;
using Vortice.D3DCompiler;
using Vortice.Direct2D1;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DirectWrite;
using Vortice.DXGI;
using Vortice.Mathematics;
using D2DFactoryType = Vortice.Direct2D1.FactoryType;
using D3DBlendDescription = Vortice.Direct3D11.BlendDescription;
using D3DBlend = Vortice.Direct3D11.Blend;
using D3DBlendOperation = Vortice.Direct3D11.BlendOperation;
using D3DFillMode = Vortice.Direct3D11.FillMode;
using D2DInterpolationMode = Vortice.Direct2D1.InterpolationMode;

namespace Pengu.Render;

/// <summary>
/// PHASE 8. The two vector layers of the effects overlay (Mac: two EffectsOverlayViews, one under and one over the Metal
/// penguin). BEHIND is drawn by Direct2D into a texture that the renderer composites first (under the ground shadow and
/// the penguin); FRONT is drawn by Direct2D straight onto the resolved image before it is presented. Both fade out near
/// the window edge (Mac: the 12 pt edge mask). Only used while a scene plays. One instance per D3D device and thread.
/// </summary>
public sealed class EffectsLayers : IDisposable
{
    readonly ID3D11Device device;
    readonly ID2D1Factory1 factory;
    readonly ID2D1Device d2dDevice;
    readonly ID2D1DeviceContext dc;
    readonly IDWriteFactory dwrite;
    readonly D2DSink sink;
    readonly ID3D11VertexShader vs;
    readonly ID3D11PixelShader ps;
    readonly ID3D11BlendState premul;
    readonly ID3D11DepthStencilState depthOff;
    readonly ID3D11RasterizerState noCull;
    ID3D11Texture2D? behindTex;
    ID3D11ShaderResourceView? behindSrv;
    ID2D1Bitmap1? behindTarget;
    ID2D1Bitmap1? mask;
    ID2D1BitmapBrush1? maskBrush;
    int w, h, maskW, maskH;

    /// <summary>True when the last <see cref="DrawBehind"/> produced a layer to composite.</summary>
    public bool HasBehind { get; private set; }

    const string Hlsl = """
        Texture2D layerTex : register(t0);
        struct VO { float4 pos : SV_Position; };
        VO vs_main(uint id : SV_VertexID)
        {
            VO o;
            float2 uv = float2((id << 1) & 2, id & 2);
            o.pos = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1);
            return o;
        }
        float4 ps_main(VO i) : SV_Target { return layerTex.Load(int3(i.pos.xy, 0)); }
        """;

    public EffectsLayers(ID3D11Device device)
    {
        this.device = device;
        using var dxgiDevice = device.QueryInterface<IDXGIDevice>();
        factory = D2D1.D2D1CreateFactory<ID2D1Factory1>(D2DFactoryType.SingleThreaded, DebugLevel.None);
        d2dDevice = factory.CreateDevice(dxgiDevice);
        dc = d2dDevice.CreateDeviceContext(DeviceContextOptions.None);
        dc.SetDpi(96, 96);
        dc.AntialiasMode = AntialiasMode.PerPrimitive;
        dc.TextAntialiasMode = Vortice.Direct2D1.TextAntialiasMode.Grayscale;   // transparent target: no ClearType
        dwrite = DWrite.DWriteCreateFactory<IDWriteFactory>();
        sink = new D2DSink(factory, dc, dwrite);

        vs = device.CreateVertexShader(Compile("vs_main", "vs_5_0"));
        ps = device.CreatePixelShader(Compile("ps_main", "ps_5_0"));
        var bd = new D3DBlendDescription();
        bd.RenderTarget[0] = new RenderTargetBlendDescription
        {
            BlendEnable = true, SourceBlend = D3DBlend.One, DestinationBlend = D3DBlend.InverseSourceAlpha, BlendOperation = D3DBlendOperation.Add,
            SourceBlendAlpha = D3DBlend.One, DestinationBlendAlpha = D3DBlend.InverseSourceAlpha, BlendOperationAlpha = D3DBlendOperation.Add,
            RenderTargetWriteMask = ColorWriteEnable.All,
        };
        premul = device.CreateBlendState(bd);
        depthOff = device.CreateDepthStencilState(new DepthStencilDescription(false, DepthWriteMask.Zero, ComparisonFunction.Always));
        noCull = device.CreateRasterizerState(new RasterizerDescription(CullMode.None, D3DFillMode.Solid) { DepthClipEnable = true });
    }

    static byte[] Compile(string entry, string profile)
    {
        var res = Compiler.Compile(Hlsl, Array.Empty<ShaderMacro>(), null!, entry, "EffectsLayer.hlsl", profile,
            ShaderFlags.OptimizationLevel3, EffectFlags.None, out Blob? blob, out Blob? errors);
        if (res.Failure || blob == null)
        {
            string msg = errors != null ? Marshal.PtrToStringAnsi(errors.BufferPointer) ?? "" : res.ToString();
            throw new InvalidOperationException($"HLSL compile failed ({entry}): {msg}");
        }
        var bytes = blob.AsBytes();
        blob.Dispose(); errors?.Dispose();
        return bytes;
    }

    static readonly BitmapProperties1 TargetProps = new(
        new Vortice.DCommon.PixelFormat(Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied), 96, 96,
        BitmapOptions.Target | BitmapOptions.CannotDraw);

    void EnsureBehind(int width, int height)
    {
        if (behindTex != null && width == w && height == h) return;
        behindTarget?.Dispose(); behindSrv?.Dispose(); behindTex?.Dispose();
        w = width; h = height;
        behindTex = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)w, Height = (uint)h, ArraySize = 1, MipLevels = 1, Format = Format.B8G8R8A8_UNorm,
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default, BindFlags = BindFlags.RenderTarget | BindFlags.ShaderResource,
        });
        behindSrv = device.CreateShaderResourceView(behindTex);
        using var surface = behindTex.QueryInterface<IDXGISurface>();
        behindTarget = dc.CreateBitmapFromDxgiSurface(surface, TargetProps);
    }

    /// <summary>Mac EffectsOverlayView.edgeMask: alpha 1 inside, smoothly 0 at the border (fade = 12 pt of a 200 pt window).</summary>
    void EnsureMask(int width, int height)
    {
        if (mask != null && width == maskW && height == maskH) return;
        maskBrush?.Dispose(); mask?.Dispose();
        maskW = width; maskH = height;
        double fade = Math.Max(1, 12.0 * width / PetGeometry.Width);
        var px = new byte[width * height * 4];
        for (int y = 0; y < height; y++)
        {
            double dy = Math.Min(y, height - 1 - y);
            for (int x = 0; x < width; x++)
            {
                double d = Math.Min(dy, Math.Min(x, width - 1 - x)) / fade;
                double t = Math.Clamp(d, 0, 1);
                byte a = (byte)(255 * t * t * (3 - 2 * t));
                int i = (y * width + x) * 4;
                px[i] = a; px[i + 1] = a; px[i + 2] = a; px[i + 3] = a;   // premultiplied white
            }
        }
        var handle = GCHandle.Alloc(px, GCHandleType.Pinned);
        try
        {
            mask = dc.CreateBitmap(new SizeI(width, height), handle.AddrOfPinnedObject(), (uint)(width * 4),
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied), 96, 96));
        }
        finally { handle.Free(); }
        maskBrush = dc.CreateBitmapBrush(mask, new BitmapBrushProperties1(ExtendMode.Clamp, ExtendMode.Clamp, D2DInterpolationMode.NearestNeighbor));
    }

    void Run(ID2D1Bitmap1 target, int width, int height, bool clear, Action<CgContext> draw)
    {
        EnsureMask(width, height);
        dc.Target = target;
        dc.BeginDraw();
        if (clear) dc.Clear(new Color4(0, 0, 0, 0));
        dc.Transform = System.Numerics.Matrix3x2.Identity;
        dc.PushLayer(new LayerParameters1
        {
            ContentBounds = new Rect(0, 0, width, height), MaskAntialiasMode = AntialiasMode.PerPrimitive,
            MaskTransform = System.Numerics.Matrix3x2.Identity, Opacity = 1, OpacityBrush = maskBrush, LayerOptions = LayerOptions1.None,
        }, null!);   // no layer object: Direct2D manages it (Windows 8+)
        sink.TargetSize = new SizeD(width, height);
        var ctx = new CgContext(sink);
        try { draw(ctx); }
        finally
        {
            ctx.Finish();
            dc.PopLayer();
            dc.EndDraw();
            dc.Target = null;
        }
    }

    /// <summary>Draws the BEHIND layer into its own texture (cleared first).</summary>
    public void DrawBehind(int width, int height, Action<CgContext> draw)
    {
        EnsureBehind(width, height);
        Run(behindTarget!, width, height, clear: true, draw);
        HasBehind = true;
    }

    /// <summary>No behind layer this frame.</summary>
    public void ClearBehind() => HasBehind = false;

    /// <summary>Composites the behind layer into the render target the caller has bound (premultiplied, no depth).
    /// Called by the renderer before anything else is drawn.</summary>
    public void CompositeBehind(ID3D11DeviceContext ctx)
    {
        if (!HasBehind || behindSrv == null) return;
        ctx.IASetInputLayout(null);
        ctx.IASetPrimitiveTopology(PrimitiveTopology.TriangleList);
        ctx.VSSetShader(vs);
        ctx.PSSetShader(ps);
        ctx.PSSetShaderResource(0, behindSrv);
        ctx.OMSetBlendState(premul);
        ctx.OMSetDepthStencilState(depthOff);
        ctx.RSSetState(noCull);
        ctx.Draw(3, 0);
        ctx.PSSetShaderResource(0, (ID3D11ShaderResourceView?)null!);
    }

    /// <summary>Draws the FRONT layer onto <paramref name="target"/> (the resolved image, not cleared).</summary>
    public void DrawFront(ID3D11Texture2D target, Action<CgContext> draw)
    {
        var d = target.Description;
        using var surface = target.QueryInterface<IDXGISurface>();
        using var bmp = dc.CreateBitmapFromDxgiSurface(surface, TargetProps);
        Run(bmp, (int)d.Width, (int)d.Height, clear: false, draw);
    }

    public void Dispose()
    {
        sink.Dispose();
        maskBrush?.Dispose(); mask?.Dispose();
        behindTarget?.Dispose(); behindSrv?.Dispose(); behindTex?.Dispose();
        vs.Dispose(); ps.Dispose(); premul.Dispose(); depthOff.Dispose(); noCull.Dispose();
        dwrite.Dispose(); dc.Dispose(); d2dDevice.Dispose(); factory.Dispose();
    }
}
