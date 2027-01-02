using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Core.Reactions;
using Vortice.Direct2D1;
using Vortice.Direct3D11;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Pengu.Render;

/// <summary>
/// Windows stand-in for SpriteAtlas.makeTexture (Mac: NSImage rasterises Resources/sprites/&lt;kind&gt;.svg into each cell's
/// content rect). Here Windows' built-in Direct2D SVG renderer (ID2D1DeviceContext5, Windows 10 1703+) draws every SVG
/// into the same content rect of the 8 x 14 premultiplied atlas; colours are drawn as-is (display values), like the Mac.
/// The app itself loads the Mac-baked atlas (<see cref="SpriteAtlasFile"/>); this bake is kept as a Direct2D check.
/// Kinds whose SVG is missing or rejected by Direct2D stay empty and are listed in <see cref="Result.Missing"/>.
/// </summary>
public static class SvgAtlasBaker
{
    public sealed record Result(byte[] PremulRgba, IReadOnlyList<string> Missing);

    [DllImport("shlwapi.dll")]
    static extern nint SHCreateMemStream(byte[] pInit, uint cbInit);

    /// <summary>Replaces (or adds) width / height on the root &lt;svg&gt; element.</summary>
    public static string SizeRoot(string svg, double w, double h)
    {
        var m = System.Text.RegularExpressions.Regex.Match(svg, @"<svg\b[^>]*>");
        if (!m.Success) return svg;
        string tag = System.Text.RegularExpressions.Regex.Replace(m.Value, @"\s(width|height)\s*=\s*""[^""]*""", "");
        var inv = System.Globalization.CultureInfo.InvariantCulture;
        tag = tag.Insert(4, $" width=\"{w.ToString("0.###", inv)}\" height=\"{h.ToString("0.###", inv)}\"");
        return svg[..m.Index] + tag + svg[(m.Index + m.Length)..];
    }

    public static Result Bake(ID3D11Device device, string spriteFolder, SpriteAtlasLayout layout)
    {
        int W = SpriteAtlasLayout.WidthPx, H = SpriteAtlasLayout.HeightPx;
        var missing = new List<string>();
        using var tex = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)W, Height = (uint)H, ArraySize = 1, MipLevels = 1, Format = Format.B8G8R8A8_UNorm,
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default, BindFlags = BindFlags.RenderTarget,
        });
        using var surface = tex.QueryInterface<IDXGISurface>();
        using var dxgiDevice = device.QueryInterface<IDXGIDevice>();
        using var factory = D2D1.D2D1CreateFactory<ID2D1Factory1>(FactoryType.SingleThreaded, DebugLevel.None);
        using var d2dDevice = factory.CreateDevice(dxgiDevice);
        using var dc0 = d2dDevice.CreateDeviceContext(DeviceContextOptions.None);
        using var dc = dc0.QueryInterface<ID2D1DeviceContext5>();
        using var target = dc.CreateBitmapFromDxgiSurface(surface, new BitmapProperties1(
            new Vortice.DCommon.PixelFormat(Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied), 96, 96,
            BitmapOptions.Target | BitmapOptions.CannotDraw));
        dc.Target = target;
        dc.SetDpi(96, 96);
        dc.AntialiasMode = AntialiasMode.PerPrimitive;
        dc.BeginDraw();
        dc.Clear(new Color4(0, 0, 0, 0));
        foreach (var k in Enum.GetValues<SpriteKind>())
        {
            var path = Path.Combine(spriteFolder, SpriteAtlasLayout.Name(k) + ".svg");
            if (!File.Exists(path)) { missing.Add(SpriteAtlasLayout.Name(k)); continue; }
            var r = layout.PixelRect(k);
            // Direct2D sizes the document from the root's width / height attributes (not the viewport) when they are present:
            // set them to the content rect so the viewBox scales into it, like NSImage.draw(in:) on the Mac.
            var bytes = System.Text.Encoding.UTF8.GetBytes(SizeRoot(File.ReadAllText(path), r.W, r.H));
            nint ps = SHCreateMemStream(bytes, (uint)bytes.Length);
            if (ps == 0) { missing.Add(SpriteAtlasLayout.Name(k)); continue; }
            try
            {
                using var stream = new SharpGen.Runtime.Win32.ComStream(ps);
                using var doc = dc.CreateSvgDocument(stream, new Size((float)r.W, (float)r.H));
                dc.Transform = System.Numerics.Matrix3x2.CreateTranslation((float)r.X, (float)r.Y);
                // keep the art inside its rect (Mac: NSImage.draw(in:) draws the image within its bounds)
                dc.PushAxisAlignedClip(new Rect(0, 0, (float)r.W, (float)r.H), AntialiasMode.PerPrimitive);
                dc.DrawSvgDocument(doc);
                dc.PopAxisAlignedClip();
            }
            catch (Exception e)
            {
                missing.Add($"{SpriteAtlasLayout.Name(k)} ({e.Message.Split('\n')[0]})");
            }
        }
        dc.Transform = System.Numerics.Matrix3x2.Identity;
        dc.EndDraw();
        dc.Target = null;

        // read back (BGRA premultiplied) -> RGBA premultiplied for the R8G8B8A8 atlas texture
        using var staging = device.CreateTexture2D(new Texture2DDescription
        {
            Width = (uint)W, Height = (uint)H, ArraySize = 1, MipLevels = 1, Format = Format.B8G8R8A8_UNorm,
            SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Staging, CPUAccessFlags = CpuAccessFlags.Read,
        });
        var ctx = device.ImmediateContext;
        ctx.CopyResource(staging, tex);
        var map = ctx.Map(staging, 0, MapMode.Read, Vortice.Direct3D11.MapFlags.None);
        var o = new byte[W * H * 4];
        unsafe
        {
            for (int y = 0; y < H; y++)
            {
                byte* row = (byte*)map.DataPointer + y * map.RowPitch;
                for (int x = 0; x < W; x++)
                {
                    int i = (y * W + x) * 4;
                    o[i] = row[x * 4 + 2]; o[i + 1] = row[x * 4 + 1]; o[i + 2] = row[x * 4]; o[i + 3] = row[x * 4 + 3];
                }
            }
        }
        ctx.Unmap(staging, 0);
        return new Result(o, missing);
    }
}
