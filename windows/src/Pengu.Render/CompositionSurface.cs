using Vortice.DirectComposition;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Pengu.Render;

/// <summary>
/// Transparent per-pixel-alpha surface for a top-level window: a flip-model swap chain (premultiplied alpha) set as the
/// content of a DirectComposition visual. Renders into an MSAA target and resolves into the back buffer
/// (flip-model swap chains cannot be multisampled). The window must have WS_EX_NOREDIRECTIONBITMAP.
/// </summary>
public sealed class CompositionSurface : IDisposable
{
    readonly ID3D11Device device;
    readonly IDXGISwapChain1 swapChain;
    readonly IDCompositionDevice dcomp;
    readonly IDCompositionTarget target;
    readonly IDCompositionVisual visual;
    ID3D11Texture2D? msaa, depth;
    public ID3D11RenderTargetView? Rtv { get; private set; }
    public ID3D11DepthStencilView? Dsv { get; private set; }
    public int Width { get; private set; }
    public int Height { get; private set; }
    public uint Samples { get; }

    public CompositionSurface(ID3D11Device device, nint hwnd, int width, int height, uint samples = 4)
    {
        this.device = device;
        while (samples > 1 && device.CheckMultisampleQualityLevels(PenguinRenderer.ColorFormat, samples) == 0) samples /= 2;
        Samples = samples;
        using var dxgiDevice = device.QueryInterface<IDXGIDevice>();
        using var adapter = dxgiDevice.GetAdapter();
        using var factory = adapter.GetParent<IDXGIFactory2>();
        var desc = new SwapChainDescription1
        {
            Width = (uint)width, Height = (uint)height, Format = PenguinRenderer.ColorFormat,
            SampleDescription = new SampleDescription(1, 0), BufferUsage = Usage.RenderTargetOutput, BufferCount = 2,
            Scaling = Scaling.Stretch, SwapEffect = SwapEffect.FlipSequential, AlphaMode = AlphaMode.Premultiplied,
        };
        swapChain = factory.CreateSwapChainForComposition(device, desc);
        dcomp = DComp.DCompositionCreateDevice<IDCompositionDevice>(dxgiDevice);
        dcomp.CreateTargetForHwnd(hwnd, true, out target).CheckError();
        visual = dcomp.CreateVisual();
        visual.SetContent(swapChain);
        target.SetRoot(visual);
        dcomp.Commit();
        CreateTargets(width, height);
    }

    void CreateTargets(int width, int height)
    {
        Width = width; Height = height;
        var sd = new SampleDescription(Samples, 0);
        msaa = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.ColorFormat,
            SampleDescription = sd, Usage = ResourceUsage.Default, BindFlags = BindFlags.RenderTarget,
        });
        depth = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)width, Height = (uint)height, ArraySize = 1, MipLevels = 1, Format = PenguinRenderer.DepthFormat,
            SampleDescription = sd, Usage = ResourceUsage.Default, BindFlags = BindFlags.DepthStencil,
        });
        Rtv = device.CreateRenderTargetView(msaa);
        Dsv = device.CreateDepthStencilView(depth);
    }

    void ReleaseTargets()
    {
        device.ImmediateContext.OMSetRenderTargets((ID3D11RenderTargetView?)null, null!);
        Rtv?.Dispose(); Dsv?.Dispose(); msaa?.Dispose(); depth?.Dispose();
        Rtv = null; Dsv = null; msaa = null; depth = null;
    }

    public void Resize(int width, int height)
    {
        if (width == Width && height == Height) return;
        ReleaseTargets();
        device.ImmediateContext.Flush();
        swapChain.ResizeBuffers(2, (uint)width, (uint)height, PenguinRenderer.ColorFormat, SwapChainFlags.None);
        CreateTargets(width, height);
    }

    /// <summary>Moves the drawing inside the window (pixels from the window's top-left). Cheap: the compositor moves
    /// the visual, the window itself stays put.</summary>
    public void SetOffset(float x, float y)
    {
        visual.SetOffsetX(x);
        visual.SetOffsetY(y);
        dcomp.Commit();
    }

    public void Clear()
    {
        var ctx = device.ImmediateContext;
        ctx.ClearRenderTargetView(Rtv!, new Color4(0, 0, 0, 0));
        ctx.ClearDepthStencilView(Dsv!, DepthStencilClearFlags.Depth, 1, 0);
    }

    /// <summary>Resolves the MSAA target into the back buffer and presents (no vsync wait: the caller paces frames).
    /// <paramref name="overlay"/> (PHASE 8) draws on the resolved back buffer before it is presented (effects FRONT layer).</summary>
    public void Present(Action<ID3D11Texture2D>? overlay = null)
    {
        using var back = swapChain.GetBuffer<ID3D11Texture2D>(0);
        device.ImmediateContext.ResolveSubresource(back, 0, msaa!, 0, PenguinRenderer.ColorFormat);
        if (overlay != null)
        {
            try { overlay(back); }
            catch (Exception e) { Console.Error.WriteLine($"\neffects front layer failed: {e.Message}"); }
        }
        swapChain.Present(0, PresentFlags.None);
    }

    public void Dispose()
    {
        ReleaseTargets();
        visual.Dispose(); target.Dispose(); dcomp.Dispose(); swapChain.Dispose();
    }
}
