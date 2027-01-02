using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Pengu.Core;
using Vortice.D3DCompiler;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Pengu.Render;

/// <summary>
/// Direct3D 11 port of the Mac PenguinRenderer. Owns no window: call <see cref="Encode"/> with any render target
/// (offscreen or a swap chain). Scene logic (poses, eyes, fur uniforms, draw order) lives in Pengu.Core.PenguinScene.
/// </summary>
public sealed class PenguinRenderer : IDisposable
{
    public const Format ColorFormat = Format.B8G8R8A8_UNorm;
    public const Format DepthFormat = Format.D32_Float;

    public ID3D11Device Device { get; }
    public ID3D11DeviceContext Context { get; }
    public PenguinScene Scene { get; }
    public int LastTriangles { get; private set; }
    public int LastDrawCalls { get; private set; }

    readonly ID3D11VertexShader vsMain, vsShadow;
    readonly ID3D11PixelShader psMain, psShadow;
    readonly ID3D11InputLayout layout;
    readonly ID3D11Buffer frameCB, drawCB, shadowCB;
    readonly ID3D11RasterizerState raster;
    readonly ID3D11DepthStencilState depthLess, depthOff;
    readonly ID3D11BlendState opaque, premul;
    readonly ID3D11SamplerState sMap, sStrand, sAlbedo;
    readonly List<ID3D11Buffer> vbufs = [], ibufs = [];
    readonly Dictionary<int, (ID3D11Buffer Vb, ID3D11Buffer Ib, int Count)> generated = [];   // happy arcs + face meshes
    readonly List<ID3D11ShaderResourceView> albedo = [];
    readonly List<ID3D11Texture2D> textures = [];
    readonly ID3D11ShaderResourceView lengthMap, flowMap, strands, clumps, white;
    // PHASE 5: reaction sprites and 3D outfits (SpritePass.cs, OutfitPass.cs)
    public SpritePass Sprites { get; }
    public OutfitPass Outfits { get; }

    /// <param name="assets">Folder with blockout.glb, params.json, length.png, flow.png, strands_512.r8, clumps_256.rgba.</param>
    public PenguinRenderer(ID3D11Device device, string assets)
    {
        Device = device;
        Context = device.ImmediateContext;
        Scene = new PenguinScene(Glb.Load(Path.Combine(assets, "blockout.glb")), FurParams.Load(Path.Combine(assets, "params.json")));

        string src = LoadShaderSource();
        var vsMainCode = Compile(src, "vs_main", "vs_5_0");
        vsMain = device.CreateVertexShader(vsMainCode);
        psMain = device.CreatePixelShader(Compile(src, "fs_main", "ps_5_0"));
        vsShadow = device.CreateVertexShader(Compile(src, "vs_shadow", "vs_5_0"));
        psShadow = device.CreatePixelShader(Compile(src, "fs_shadow", "ps_5_0"));
        layout = device.CreateInputLayout(
        [
            new InputElementDescription("POSITION", 0, Format.R32G32B32_Float, 0, 0),
            new InputElementDescription("NORMAL", 0, Format.R32G32B32_Float, 12, 0),
            new InputElementDescription("TEXCOORD", 0, Format.R32G32_Float, 24, 0),
            new InputElementDescription("COLOR", 0, Format.R32G32B32A32_Float, 32, 0),
        ], vsMainCode);

        frameCB = MakeConstantBuffer<FrameU>();
        drawCB = MakeConstantBuffer<DrawU>();
        shadowCB = MakeConstantBuffer<ShadowU>();

        raster = device.CreateRasterizerState(new RasterizerDescription(CullMode.None, FillMode.Solid)
        {
            FrontCounterClockwise = true,   // glTF winding (Metal: setFrontFacing(.counterClockwise))
            DepthClipEnable = true,
            MultisampleEnable = true,
        });
        depthLess = device.CreateDepthStencilState(new DepthStencilDescription(true, DepthWriteMask.All, ComparisonFunction.Less));
        depthOff = device.CreateDepthStencilState(new DepthStencilDescription(false, DepthWriteMask.Zero, ComparisonFunction.Always));
        opaque = device.CreateBlendState(BlendDescription.Opaque);
        premul = device.CreateBlendState(new BlendDescription(Blend.One, Blend.InverseSourceAlpha));

        sMap = MakeSampler(Filter.MinMagLinearMipPoint, TextureAddressMode.Wrap, TextureAddressMode.Clamp, 0);
        sStrand = MakeSampler(Filter.MinMagMipLinear, TextureAddressMode.Wrap, TextureAddressMode.Wrap, float.MaxValue);
        sAlbedo = MakeSampler(Filter.MinMagMipLinear, TextureAddressMode.Wrap, TextureAddressMode.Wrap, float.MaxValue);

        foreach (var m in Scene.Glb.Meshes)
        {
            vbufs.Add(device.CreateBuffer(m.Vertices, BindFlags.VertexBuffer));
            ibufs.Add(device.CreateBuffer(m.Indices, BindFlags.IndexBuffer));
        }
        foreach (var (id, verts, indices) in Scene.GeneratedMeshes)
            generated[id] = (device.CreateBuffer(verts, BindFlags.VertexBuffer), device.CreateBuffer(indices, BindFlags.IndexBuffer), indices.Length);

        foreach (var img in Scene.Glb.Images)
        {
            var png = Png.Decode(img);
            albedo.Add(MakeTexture(png.Width, png.Height, Format.R8G8B8A8_UNorm_SRgb, png.Rgba, 4, mips: true));
        }
        var len = Png.Decode(File.ReadAllBytes(Path.Combine(assets, "length.png")));
        lengthMap = MakeTexture(len.Width, len.Height, Format.R8G8B8A8_UNorm, len.Rgba, 4, mips: false);
        var flow = Png.Decode(File.ReadAllBytes(Path.Combine(assets, "flow.png")));
        flowMap = MakeTexture(flow.Width, flow.Height, Format.R8G8B8A8_UNorm, flow.Rgba, 4, mips: false);
        strands = MakeTexture(512, 512, Format.R8_UNorm, File.ReadAllBytes(Path.Combine(assets, "strands_512.r8")), 1, mips: true);
        clumps = MakeTexture(256, 256, Format.R8G8B8A8_UNorm, File.ReadAllBytes(Path.Combine(assets, "clumps_256.rgba")), 4, mips: true);
        white = MakeTexture(1, 1, Format.R8G8B8A8_UNorm, [255, 255, 255, 255], 4, mips: false);
        // PHASE 5
        var spriteFolder = Path.Combine(Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(Path.GetFullPath(assets)))!, "sprites");
        Sprites = new SpritePass(device, spriteFolder, SpriteAtlasFile.Load(), SpriteAtlasFile.FileName);
        Outfits = new OutfitPass(device);
    }

    static string LoadShaderSource()
    {
        using var s = typeof(PenguinRenderer).Assembly.GetManifestResourceStream("Penguin.hlsl")
            ?? throw new InvalidOperationException("embedded shader Penguin.hlsl missing");
        using var r = new StreamReader(s);
        return r.ReadToEnd();
    }

    static byte[] Compile(string src, string entry, string profile)
    {
        var res = Compiler.Compile(src, Array.Empty<ShaderMacro>(), null!, entry, "Penguin.hlsl", profile,
            ShaderFlags.OptimizationLevel3, EffectFlags.None, out Blob? blob, out Blob? errors);
        if (res.Failure || blob == null)
        {
            string msg = errors != null ? Marshal.PtrToStringAnsi(errors.BufferPointer) ?? "" : res.ToString();
            throw new InvalidOperationException($"HLSL compile failed ({entry}): {msg}");
        }
        var bytes = blob.AsBytes();
        blob.Dispose();
        errors?.Dispose();
        return bytes;
    }

    ID3D11Buffer MakeConstantBuffer<T>() where T : unmanaged
    {
        uint size = (uint)((Unsafe.SizeOf<T>() + 15) / 16 * 16);
        return Device.CreateBuffer(new BufferDescription(size, BindFlags.ConstantBuffer, ResourceUsage.Dynamic, CpuAccessFlags.Write));
    }

    void Upload<T>(ID3D11Buffer buf, in T value) where T : unmanaged
    {
        var map = Context.Map(buf, 0, MapMode.WriteDiscard, Vortice.Direct3D11.MapFlags.None);
        unsafe { Unsafe.Write((void*)map.DataPointer, value); }
        Context.Unmap(buf, 0);
    }

    ID3D11SamplerState MakeSampler(Filter f, TextureAddressMode u, TextureAddressMode v, float maxLod) =>
        Device.CreateSamplerState(new SamplerDescription
        {
            Filter = f, AddressU = u, AddressV = v, AddressW = TextureAddressMode.Wrap,
            MaxAnisotropy = 1, ComparisonFunc = ComparisonFunction.Never, MinLOD = 0, MaxLOD = maxLod,
        });

    ID3D11ShaderResourceView MakeTexture(int w, int h, Format format, byte[] pixels, int bpp, bool mips)
    {
        var desc = new Texture2DDescription
        {
            Width = (uint)w, Height = (uint)h, ArraySize = 1, MipLevels = mips ? 0u : 1u, Format = format,
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default,
            BindFlags = mips ? BindFlags.ShaderResource | BindFlags.RenderTarget : BindFlags.ShaderResource,
            MiscFlags = mips ? ResourceOptionFlags.GenerateMips : ResourceOptionFlags.None,
        };
        var tex = Device.CreateTexture2D(desc);
        textures.Add(tex);
        Context.UpdateSubresource(pixels, tex, 0, (uint)(w * bpp), 0);
        var srv = Device.CreateShaderResourceView(tex);
        if (mips) Context.GenerateMips(srv);
        return srv;
    }

    /// <summary>Draws the penguin into the bound targets (rtv + dsv, already cleared). Viewport in pixels.
    /// <paramref name="underlay"/> (PHASE 8): drawn first, under the shadow and the penguin (the effects BEHIND layer).</summary>
    public void Encode(ID3D11RenderTargetView rtv, ID3D11DepthStencilView dsv, int width, int height, Mat4 viewProj, System.Numerics.Vector3 camPos,
                       Action<ID3D11DeviceContext>? underlay = null)
    {
        LastTriangles = 0;
        LastDrawCalls = 0;
        var ctx = Context;
        ctx.OMSetRenderTargets(rtv, dsv);
        ctx.RSSetViewport(new Viewport(0, 0, width, height, 0, 1));
        if (underlay != null) { underlay(ctx); LastDrawCalls++; }   // PHASE 8: effects behind layer
        ctx.RSSetState(raster);
        ctx.IASetPrimitiveTopology(PrimitiveTopology.TriangleStrip);

        if (Scene.ShadowUniforms(viewProj) is ShadowU su)
        {
            Upload(shadowCB, su);
            ctx.IASetInputLayout(null);
            ctx.VSSetShader(vsShadow);
            ctx.PSSetShader(psShadow);
            ctx.VSSetConstantBuffer(0, shadowCB);
            ctx.PSSetConstantBuffer(0, shadowCB);
            ctx.OMSetDepthStencilState(depthOff);
            ctx.OMSetBlendState(premul);
            ctx.Draw(4, 0);
            LastTriangles += 2;
            LastDrawCalls++;
        }

        // PHASE 5: sprites behind the penguin
        if (Scene.Sprites.Count > 0) { int n = Sprites.Encode(ctx, Scene, viewProj, camPos, false, premul, depthOff); if (n > 0) { LastTriangles += 2 * n; LastDrawCalls++; } }

        var f = Scene.FrameUniforms(viewProj, camPos);
        Upload(frameCB, f);
        ctx.IASetPrimitiveTopology(PrimitiveTopology.TriangleList);
        ctx.IASetInputLayout(layout);
        ctx.VSSetShader(vsMain);
        ctx.PSSetShader(psMain);
        ctx.VSSetConstantBuffer(1, frameCB);
        ctx.PSSetConstantBuffer(1, frameCB);
        ctx.VSSetConstantBuffer(2, drawCB);
        ctx.PSSetConstantBuffer(2, drawCB);
        ctx.VSSetShaderResources(0, [lengthMap, flowMap]);
        ctx.VSSetSampler(0, sMap);
        ctx.PSSetShaderResources(0, [lengthMap, flowMap, strands, clumps, white]);
        ctx.PSSetSamplers(0, [sMap, sStrand, sAlbedo]);
        ctx.OMSetDepthStencilState(depthLess);
        ctx.OMSetBlendState(opaque);

        foreach (var d in Scene.BuildDraws())
        {
            ctx.PSSetShaderResource(4, d.AlbedoImage >= 0 && d.AlbedoImage < albedo.Count ? albedo[d.AlbedoImage] : white);
            Upload(drawCB, d.U);
            ID3D11Buffer vb, ib;
            int indexCount;
            if (d.Mesh < 0) (vb, ib, indexCount) = generated[d.Mesh];
            else { vb = vbufs[d.Mesh]; ib = ibufs[d.Mesh]; indexCount = Scene.Glb.Meshes[d.Mesh].Indices.Length; }
            ctx.IASetVertexBuffer(0, vb, 48, 0);
            ctx.IASetIndexBuffer(ib, Format.R32_UInt, 0);
            if (d.Instances > 0)
            {
                ctx.DrawIndexedInstanced((uint)indexCount, (uint)d.Instances, 0, 0, 0);
                LastTriangles += indexCount / 3 * d.Instances;
            }
            else
            {
                ctx.DrawIndexed((uint)indexCount, 0, 0);
                LastTriangles += indexCount / 3;
            }
            LastDrawCalls++;
        }

        // PHASE 5: worn 3D items (depth tested against the fur), then the sprites in front
        if (Scene.Outfit.Count > 0) { Outfits.Encode(ctx, frameCB, Scene, opaque, premul); LastTriangles += Outfits.LastTriangles; LastDrawCalls += Outfits.LastDrawCalls; }
        if (Scene.Sprites.Count > 0) { int n = Sprites.Encode(ctx, Scene, viewProj, camPos, true, premul, depthOff); if (n > 0) { LastTriangles += 2 * n; LastDrawCalls++; } }
    }

    public void Dispose()
    {
        Sprites.Dispose(); Outfits.Dispose();   // PHASE 5
        foreach (var b in vbufs) b.Dispose();
        foreach (var b in ibufs) b.Dispose();
        foreach (var s in albedo) s.Dispose();
        foreach (var t in textures) t.Dispose();
        foreach (var g in generated.Values) { g.Vb.Dispose(); g.Ib.Dispose(); }
        lengthMap.Dispose(); flowMap.Dispose(); strands.Dispose(); clumps.Dispose(); white.Dispose();
        sMap.Dispose(); sStrand.Dispose(); sAlbedo.Dispose();
        opaque.Dispose(); premul.Dispose(); depthLess.Dispose(); depthOff.Dispose(); raster.Dispose();
        frameCB.Dispose(); drawCB.Dispose(); shadowCB.Dispose();
        layout.Dispose(); vsMain.Dispose(); psMain.Dispose(); vsShadow.Dispose(); psShadow.Dispose();
    }
}
