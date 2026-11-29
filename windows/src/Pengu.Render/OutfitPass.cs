using System.Numerics;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Core.Outfits;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;

namespace Pengu.Render;

/// <summary>
/// Port of Sources/Pengu/Render/OutfitRenderer.swift: draws the worn 3D accessories (OutfitMeshes) inside the penguin's
/// pass, after the fur. Each item is generated and uploaded once into static buffers; per frame only matrices change
/// (body_mesh world matrix, the neck-bend matrix, one sway matrix per moving part). Two passes: opaque (depth write),
/// then glass (premultiplied blend, depth test only).
/// </summary>
public sealed class OutfitPass : IDisposable
{
    [StructLayout(LayoutKind.Sequential)]
    struct ODraw
    {
        public Mat4 Item, Model, NormalMat, HeadMatrix;
        public Vector4 Fx;       // x fade, y glow, z time, w fade scale
        public Vector4 Anchor;   // xyz fade-scale anchor (rest space)
    }

    sealed record GpuPart(ID3D11Buffer Vb, ID3D11Buffer Ib, int Count, OPass Pass, OSway Sway, Vector3 Pivot);
    sealed record GpuItem(List<GpuPart> Parts, Vector3 Anchor);

    readonly ID3D11Device device;
    readonly ID3D11VertexShader vs;
    readonly ID3D11PixelShader ps;
    readonly ID3D11InputLayout layout;
    readonly ID3D11Buffer drawCB;
    readonly ID3D11DepthStencilState depthWrite, depthTest;
    readonly Dictionary<string, GpuItem> items = [];
    readonly HashSet<string> missing = [];

    public int LastTriangles { get; private set; }
    public int LastDrawCalls { get; private set; }

    public OutfitPass(ID3D11Device device)
    {
        this.device = device;
        // Outfit.hlsl reuses FrameCB, ggx, envReflect, neutralTonemap and srgbEncode from Penguin.hlsl.
        string src = ShaderKit.Load("Penguin.hlsl") + "\n" + ShaderKit.Load("Outfit.hlsl");
        var vsCode = ShaderKit.Compile(src, "vs_outfit", "vs_5_0", "Outfit.hlsl");
        vs = device.CreateVertexShader(vsCode);
        ps = device.CreatePixelShader(ShaderKit.Compile(src, "fs_outfit", "ps_5_0", "Outfit.hlsl"));
        layout = device.CreateInputLayout(
        [
            new InputElementDescription("POSITION", 0, Format.R32G32B32_Float, 0, 0),
            new InputElementDescription("NORMAL", 0, Format.R32G32B32_Float, 12, 0),
            new InputElementDescription("TEXCOORD", 0, Format.R32G32_Float, 24, 0),
            new InputElementDescription("COLOR", 0, Format.R32G32B32A32_Float, 32, 0),
            new InputElementDescription("COLOR", 1, Format.R32G32B32A32_Float, 48, 0),
            new InputElementDescription("TEXCOORD", 1, Format.R32G32B32A32_Float, 64, 0),
        ], vsCode);
        drawCB = device.CreateBuffer(new BufferDescription((uint)((Unsafe.SizeOf<ODraw>() + 15) / 16 * 16), BindFlags.ConstantBuffer, ResourceUsage.Dynamic, CpuAccessFlags.Write));
        depthWrite = device.CreateDepthStencilState(new DepthStencilDescription(true, DepthWriteMask.All, ComparisonFunction.Less));
        depthTest = device.CreateDepthStencilState(new DepthStencilDescription(true, DepthWriteMask.Zero, ComparisonFunction.Less));
    }

    /// <summary>Builds (once) and uploads an item; null for unknown ids.</summary>
    GpuItem? Item(string id)
    {
        if (items.TryGetValue(id, out var it)) return it;
        if (missing.Contains(id)) return null;
        if (OutfitMeshes.Build(id) is not { } model) { missing.Add(id); return null; }
        var parts = new List<GpuPart>();
        foreach (var p in model.Parts)
        {
            if (p.Mesh.IsEmpty) continue;
            var vb = device.CreateBuffer(p.Mesh.GpuFloats, BindFlags.VertexBuffer);
            var ib = device.CreateBuffer(p.Mesh.Idx.ToArray(), BindFlags.IndexBuffer);
            parts.Add(new GpuPart(vb, ib, p.Mesh.Idx.Count, p.Pass, p.Sway, p.Pivot));
        }
        var g = new GpuItem(parts, model.Anchor);
        items[id] = g;
        return g;
    }

    /// <summary>Rest-space sway transform of a moving part (Mac swayMatrix).</summary>
    public static Mat4 SwayMatrix(OSway s, Vector3 pivot, OutfitSwayState m)
    {
        Mat4 Rot(float z, float x)
        {
            if (z == 0 && x == 0) return Mat4.Identity;
            return Mat4.Translation(pivot) * Mat4.RotationZ(z) * Mat4.RotationX(x) * Mat4.Translation(-pivot);
        }
        return s switch
        {
            OSway.Pom => Rot(m.Pom.X, m.Pom.Y),
            OSway.Streamer => Rot(m.Streamer.X, m.Streamer.Y),
            OSway.TailA => Rot(m.Tail, 0),
            OSway.TailB => Rot(m.Tail2, 0),
            OSway.Tie => Rot(m.Tie, 0),
            _ => Mat4.Identity,
        };
    }

    /// <summary>
    /// Draws the worn items. Expects the frame constant buffer at b1 for both stages (the penguin pass binds it) and the
    /// penguin's rasterizer state (no culling, counter-clockwise front faces).
    /// </summary>
    public void Encode(ID3D11DeviceContext ctx, ID3D11Buffer frameCB, PenguinScene scene, ID3D11BlendState opaque, ID3D11BlendState premul)
    {
        LastTriangles = 0; LastDrawCalls = 0;
        if (scene.Outfit.Count == 0 || scene.BodyMeshMatrix() is not Mat4 body) return;
        var motion = scene.OutfitMotion;
        var baseU = new ODraw
        {
            Item = Mat4.Identity, Model = body, NormalMat = body.NormalMatrix(), HeadMatrix = scene.HeadBendMatrix(),
            Fx = new(1, 0, 0, 1), Anchor = Vector4.Zero,
        };
        ctx.IASetPrimitiveTopology(PrimitiveTopology.TriangleList);
        ctx.IASetInputLayout(layout);
        ctx.VSSetShader(vs);
        ctx.PSSetShader(ps);
        ctx.VSSetConstantBuffer(1, frameCB);
        ctx.PSSetConstantBuffer(1, frameCB);
        ctx.VSSetConstantBuffer(3, drawCB);
        ctx.PSSetConstantBuffer(3, drawCB);
        foreach (var pass in new[] { OPass.Opaque, OPass.Glass })
        {
            ctx.OMSetBlendState(pass == OPass.Opaque ? opaque : premul);
            ctx.OMSetDepthStencilState(pass == OPass.Opaque ? depthWrite : depthTest);
            foreach (var w in scene.Outfit)
            {
                if (!(w.Fade > 0.004f) || Item(w.Id) is not { } it) continue;
                var u = baseU;
                u.Fx = new(w.Fade, motion.Glow, motion.Time, 0.55f + 0.45f * w.Fade);
                u.Anchor = new(it.Anchor, 0);
                foreach (var p in it.Parts)
                {
                    if (p.Pass != pass) continue;
                    u.Item = SwayMatrix(p.Sway, p.Pivot, motion);
                    var map = ctx.Map(drawCB, 0, MapMode.WriteDiscard, Vortice.Direct3D11.MapFlags.None);
                    unsafe { Unsafe.Write((void*)map.DataPointer, u); }
                    ctx.Unmap(drawCB, 0);
                    ctx.IASetVertexBuffer(0, p.Vb, (uint)(OMesh.FloatsPerVertex * 4), 0);
                    ctx.IASetIndexBuffer(p.Ib, Format.R32_UInt, 0);
                    ctx.DrawIndexed((uint)p.Count, 0, 0);
                    LastTriangles += p.Count / 3;
                    LastDrawCalls++;
                }
            }
        }
    }

    public void Dispose()
    {
        foreach (var it in items.Values) foreach (var p in it.Parts) { p.Vb.Dispose(); p.Ib.Dispose(); }
        items.Clear();
        depthWrite.Dispose(); depthTest.Dispose(); drawCB.Dispose(); layout.Dispose(); ps.Dispose(); vs.Dispose();
    }
}
