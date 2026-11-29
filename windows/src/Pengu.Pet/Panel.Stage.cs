using System.Diagnostics;
using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Pengu.Core;
using Pengu.Core.Reactions;
using Pengu.Render;

namespace Pengu.Pet;

/// <summary>
/// Port of PenguinStage.swift: a second, live penguin inside the panel (its own renderer, brain and outfit) so reactions
/// and outfits can be watched and played with right there: click to poke, move the mouse and the eyes follow, try walk /
/// sit / sleep; on the wardrobe it turns on a turntable (drag to turn it by hand). Windows: rendered offscreen on the
/// panel thread at 30 fps into an image (the Mac hosts a Metal view). Runs only while a stage view is on screen and is
/// freed when the panel closes.
/// </summary>
internal sealed class PanelStage : IDisposable
{
    public static readonly (double W, double H) ReactionsSize = (300, 360), WardrobeSize = (240, 288);

    readonly Vortice.Direct3D11.ID3D11Device device;
    readonly PenguinRenderer renderer;
    readonly PenguinBrain brain;
    readonly PetMotion motion = new();
    readonly PetOutfit outfit = new();
    // PHASE 8: fall and drag / throw scene previews (Mac: the stage has its own EffectsHost)
    readonly Pengu.Core.Effects.EffectsHost effects = new();
    EffectsLayers? layers;
    bool layersFailed;
    readonly DispatcherQueueTimer timer;
    readonly Stopwatch clock = Stopwatch.StartNew();
    double last;
    OffscreenTarget? target;
    WriteableBitmap? bitmap;
    Image? image;
    (double W, double H) viewSize;
    double scale = 1;

    bool sleeping, walking, sitting, facingRight = true;
    public bool Sleeping { get => sleeping; set { if (sleeping == value) return; sleeping = value; Apply(); brain.Handle(value ? new PetEvent.FellAsleep() : new PetEvent.WokeUp()); } }
    public bool Walking { get => walking; set { walking = value; Apply(); } }
    public bool Sitting { get => sitting; set { sitting = value; Apply(); } }
    public bool FacingRight { get => facingRight; set { facingRight = value; Apply(); } }

    /// <summary>Wardrobe preview: the penguin slowly turns (0.55 rad/s); dragging turns it by hand and pauses the turntable 2 s.</summary>
    public bool Turntable { get; set; } = true;
    bool previewMode;
    float previewYaw;
    double turntableHold;

    public PanelStage()
    {
        var (d, _) = GpuDevice.Create(false);
        device = d;
        renderer = new PenguinRenderer(device, AssetsFolder());
        brain = new PenguinBrain(renderer.Scene, () => PetPrefs.Current, catalog: ReactionCatalog.Shared, effects: effects)   // PHASE 8: effects
        {
            AutomaticReactions = false,   // the preview penguin never reacts to real agents or the clock
        };
        timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(33);
        timer.Tick += (_, _) => Tick();
        Apply();
    }

    /// <summary>Makes an image element showing the stage (one at a time: the newest one on screen wins, like StageHostView).</summary>
    public FrameworkElement MakeView((double W, double H) size, bool wardrobe)
    {
        var img = new Image { Width = size.W, Height = size.H, Stretch = Stretch.Fill };
        var host = new Border
        {
            Width = size.W, Height = size.H, CornerRadius = new CornerRadius(wardrobe ? 14 : 16), Child = img,
            Background = new LinearGradientBrush
            {
                StartPoint = new Windows.Foundation.Point(0, 0), EndPoint = new Windows.Foundation.Point(1, 1),
                GradientStops =
                {
                    new GradientStop { Color = Windows.UI.Color.FromArgb(255, 189, 212, 242), Offset = 0 },   // (0.74, 0.83, 0.95)
                    new GradientStop { Color = Windows.UI.Color.FromArgb(255, 247, 219, 204), Offset = 1 },   // (0.97, 0.86, 0.80)
                },
            },
        };
        img.Loaded += (_, _) => Attach(img, size, wardrobe);
        img.Unloaded += (_, _) => { if (image == img) Detach(); };
        host.Tapped += (_, _) => { if (!previewMode) Poke(); };
        host.PointerMoved += (_, e) => { if (!previewMode) { var p = e.GetCurrentPoint(host).Position; Pointer(p.X, p.Y, size); } };
        host.PointerExited += (_, _) => { motion.CursorOffset = VectorD.Zero; };
        if (wardrobe)
        {
            double? lastX = null;
            host.PointerPressed += (_, e) => { lastX = e.GetCurrentPoint(host).Position.X; host.CapturePointer(e.Pointer); };
            host.PointerMoved += (_, e) =>
            {
                if (lastX is not double lx) return;
                double x = e.GetCurrentPoint(host).Position.X;
                previewYaw += (float)(x - lx) * 0.012f;
                turntableHold = clock.Elapsed.TotalSeconds + 2.0;
                lastX = x;
            };
            host.PointerReleased += (_, e) => { lastX = null; host.ReleasePointerCapture(e.Pointer); };
            host.PointerCaptureLost += (_, _) => lastX = null;
        }
        return host;
    }

    void Attach(Image img, (double W, double H) size, bool wardrobe)
    {
        image = img;
        viewSize = size;
        previewMode = wardrobe;
        if (!wardrobe) previewYaw = 0;
        scale = img.XamlRoot?.RasterizationScale ?? 1;
        int w = Math.Max(16, (int)Math.Round(size.W * scale)), h = Math.Max(16, (int)Math.Round(size.H * scale));
        if (target == null || target.Width != w || target.Height != h)
        {
            target?.Dispose();
            target = new OffscreenTarget(device, w, h);
            bitmap = new WriteableBitmap(w, h);
        }
        renderer.Scene.ShellScale = PenguinScene.RecommendedShellScale((int)(h * PetGeometry.ReferenceHeight / PetGeometry.Height));
        img.Source = bitmap;
        last = clock.Elapsed.TotalSeconds;
        timer.Start();
    }

    void Detach()
    {
        image = null;
        timer.Stop();
    }

    readonly Dictionary<string, WriteableBitmap> thumbs = [];

    /// <summary>Wardrobe tile picture of an item (3D, rendered once with this stage's renderer; see OutfitThumbnail).</summary>
    public WriteableBitmap Thumbnail(string id)
    {
        if (thumbs.TryGetValue(id, out var b)) return b;
        using var t = new OffscreenTarget(device, OutfitThumbnail.Width, OutfitThumbnail.Height);
        var bgra = OutfitThumbnail.Render(renderer, t, id);
        b = new WriteableBitmap(OutfitThumbnail.Width, OutfitThumbnail.Height);
        using (var s = b.PixelBuffer.AsStream()) s.Write(bgra, 0, Math.Min(bgra.Length, (int)b.PixelBuffer.Capacity));
        b.Invalidate();
        thumbs[id] = b;
        return b;
    }

    public void Play(string name)
    {
        if (Sleeping) Sleeping = false;
        brain.Handle(new PetEvent.React(name));
    }

    public void Poke()
    {
        if (Sleeping) Sleeping = false; else brain.Handle(new PetEvent.Poke());
    }

    /// <summary>Pointer inside the stage (DIPs, y down): offset from the pet's head point in Mac design points (y up).</summary>
    void Pointer(double x, double y, (double W, double H) size)
    {
        double k = size.W / PetGeometry.Width;
        var head = PetGeometry.HeadPointMac;
        motion.CursorOffset = new VectorD(x / k - head.X, (size.H - y) / k - head.Y);
    }

    void Apply()
    {
        motion.Sleeping = sleeping;
        motion.Walking = walking && !sleeping;
        motion.Speed = motion.Walking ? 45 : 0;
        motion.Direction = facingRight ? 1 : -1;
        motion.Sitting = sitting && !sleeping && !walking;
    }

    void Tick()
    {
        if (image == null || target == null || bitmap == null) return;
        double now = clock.Elapsed.TotalSeconds, dt = Math.Clamp(now - last, 0, 0.1);
        last = now;
        brain.Update(motion, dt);
        outfit.Frame(renderer.Scene, dt);
        if (previewMode && Turntable && now > turntableHold) previewYaw += 0.55f * (float)dt;
        renderer.Scene.RootYawOffset = previewMode ? previewYaw : 0;
        var cam = PenguinCamera.Pet((float)target.Width / target.Height);
        target.Clear();
        byte[] bgra;   // premultiplied BGRA, top row first: what WriteableBitmap wants
        if (effects.IsActive && Layers() is { } fx)
        {
            // PHASE 8: a fall / throw scene preview: vector layers under and over the penguin
            int tw = target.Width, th = target.Height;
            try { fx.DrawBehind(tw, th, c => effects.Draw(c, tw, Pengu.Core.Effects.OverlayLayer.Behind)); }
            catch (Exception e) { fx.ClearBehind(); PanelHost.LogError("stage effects (behind)", e); }
            renderer.Encode(target.Rtv, target.Dsv, tw, th, cam.ViewProj, cam.Eye, fx.HasBehind ? fx.CompositeBehind : null);
            bgra = target.ReadBgra(img =>
            {
                try { fx.DrawFront(img, c => effects.Draw(c, tw, Pengu.Core.Effects.OverlayLayer.Front)); }
                catch (Exception e) { PanelHost.LogError("stage effects (front)", e); }
            });
        }
        else
        {
            renderer.Encode(target.Rtv, target.Dsv, target.Width, target.Height, cam.ViewProj, cam.Eye);
            bgra = target.ReadBgra();
        }
        using (var s = bitmap.PixelBuffer.AsStream()) s.Write(bgra, 0, Math.Min(bgra.Length, (int)bitmap.PixelBuffer.Capacity));
        bitmap.Invalidate();
    }

    EffectsLayers? Layers()
    {
        if (layers != null || layersFailed) return layers;
        try { layers = new EffectsLayers(device); }
        catch (Exception e) { layersFailed = true; PanelHost.LogError("stage effects layers", e); }
        return layers;
    }

    /// <summary>Same lookup as Program.AssetsFolder: the nearest Resources/penguin above the app folder.</summary>
    static string AssetsFolder()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
        return Path.Combine(d?.FullName ?? throw new DirectoryNotFoundException("Resources/penguin not found"), "Resources", "penguin");
    }

    public void Dispose()
    {
        timer.Stop();
        image = null;
        layers?.Dispose();   // PHASE 8
        target?.Dispose();
        renderer.Dispose();
        device.Dispose();
    }
}
