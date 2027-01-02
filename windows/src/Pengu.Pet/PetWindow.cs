using System.Diagnostics;
using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Render;
using Vortice.Direct3D11;
using static Pengu.Pet.Native;
using static Pengu.Pet.NativeShell;

namespace Pengu.Pet;

/// <summary>
/// One penguin on the desktop: its window, surface, renderer, brain, controller, outfit and scene effects. The primary
/// one always exists; couple mode adds a second. The D3D device is shared. Pet thread only.
/// </summary>
internal sealed class PetWindow : IPetHost, IDisposable
{
    public nint Hwnd { get; private set; }
    public PenguinRenderer Renderer { get; private set; } = null!;
    public CompositionSurface Surface { get; private set; } = null!;
    public PenguinBrain Brain { get; private set; } = null!;
    public PetController Controller { get; private set; } = null!;
    public int Dpi { get; private set; } = 96;
    public int PxW { get; private set; }
    public int PxH { get; private set; }
    /// <summary>Currently click-through (WS_EX_TRANSPARENT).</summary>
    public bool Ignoring { get; private set; }
    /// <summary>The penguin's own rectangle on screen, pixels (for the card anchor and diagnostics).</summary>
    public int PetLeft { get; private set; }
    public int PetTop { get; private set; }
    public int Frames { get; private set; }

    /// <summary>Couple mode: both pets use one points-to-pixels scale, so the director's coordinates mean the same to
    /// both even on displays with different DPI. Null = this window's own DPI (single pet).</summary>
    public double? SharedScale { get; set; }
    public double DpiScale => SharedScale ?? Dpi / 96.0;

    public readonly PetOutfit Outfit = new();   // PHASE 5: worn 3D outfit (fades, sway, wear list)
    // PHASE 8: fall / drag-throw scenes (the brain's IBrainEffects) and their Direct2D layers (made on first use)
    readonly Pengu.Core.Effects.EffectsHost effectsHost = new();
    EffectsLayers? effectLayers;
    bool effectLayersFailed;
    string lastEffectsError = "";
    bool layered, moveWindow;
    (CoupleRole? Role, int Version) headgear = (null, -1);

    /// <summary>The window drawn in front of the other one (couple mode).</summary>
    public static PetWindow? Front { get; set; }

    public static PetWindow Create(nint hInstance, string className, Settings settings, ID3D11Device device, string assets,
                                   bool isPrimary, bool layered, bool moveWindow, Func<double> clock,
                                   BrainPortSet ports)
    {
        var w = new PetWindow { layered = layered, moveWindow = moveWindow };
        int ex = WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_NOREDIRECTIONBITMAP | (settings.Prefs.AlwaysOnTop ? WS_EX_TOPMOST : 0);
        if (layered) ex |= WS_EX_LAYERED | WS_EX_TRANSPARENT;
        w.Ignoring = layered;
        w.Hwnd = CreateWindowExW(ex, className, "Pengu", WS_POPUP, 0, 0, 200, 240, 0, 0, hInstance, 0);
        if (w.Hwnd == 0) throw new InvalidOperationException("CreateWindowEx failed " + Marshal.GetLastWin32Error());
        if (layered) SetLayeredWindowAttributes(w.Hwnd, 0, 255, LWA_ALPHA);
        w.Dpi = (int)GetDpiForWindow(w.Hwnd);
        var size = PetGeometry.WindowSize;
        w.PxW = (int)Math.Round(size.X * w.Dpi / 96.0); w.PxH = (int)Math.Round(size.Y * w.Dpi / 96.0);
        SetWindowPos(w.Hwnd, 0, 0, 0, w.PxW, w.PxH, SWP_NOACTIVATE | SWP_NOZORDER);
        w.Renderer = new PenguinRenderer(device, assets);
        w.Surface = new CompositionSurface(device, w.Hwnd, w.PxW, w.PxH);
        w.UpdateShellScale();
        w.Brain = new PenguinBrain(w.Renderer.Scene, () => PetPrefs.Current,
                                   catalog: Pengu.Core.Reactions.ReactionCatalog.Shared,   // PHASE 5: the 12 reaction clips
                                   sound: ports.Sound, music: ports.Music,                  // PHASE 6: sound + music ports
                                   effects: w.effectsHost);                                 // PHASE 8: fall and drag-throw scenes
        w.Brain.IdleReactions.SetFrequency(PetPrefs.Current.IdleReactions);
        w.Controller = new PetController(w, w.Brain, settings, clock, isPrimary);
        return w;
    }

    public void Dispose()
    {
        if (Front == this) Front = null;
        effectLayers?.Dispose();
        Surface.Dispose();
        Renderer.Dispose();
        if (Hwnd != 0) DestroyWindow(Hwnd);
    }

    // ---- IPetHost ----

    public PointD Mouse { get { GetCursorPos(out var p); return Screens.FromPixels(p.X, p.Y, DpiScale); } }

    public void SetOrigin(double x, double y)
    {
        double s = DpiScale;
        var size = PetGeometry.WindowSize;
        int w = (int)Math.Round(size.X * s), h = (int)Math.Round(size.Y * s);
        int left = (int)Math.Round(x * s), top = (int)Math.Round(-(y + size.Y) * s);
        if (w != PxW || h != PxH) { PxW = w; PxH = h; Surface.Resize(w, h); UpdateShellScale(); }
        PetLeft = left; PetTop = top;
        long t0 = Stopwatch.GetTimestamp();
        if (moveWindow)
        {
            // Old path (--movewindow): the window is the pet's size and moves every frame (~14 % of a core while walking).
            if (left != lastLeft || top != lastTop || w != lastW || h != lastH)
                SetWindowPos(Hwnd, 0, left, top, w, h, SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOCOPYBITS | SWP_NOREDRAW | SWP_NOSENDCHANGING | SWP_NOOWNERZORDER);
        }
        else
        {
            // Area window: covers the pet's monitor work area (plus a strip into the taskbar for the feet and shadow);
            // the penguin moves as a DirectComposition visual offset inside it. The window only moves when the pet
            // changes monitor.
            EnsureArea(left + w / 2, top + h / 2);
            int ox = left - area.Left, oy = top - area.Top;
            if (ox != lastLeft || oy != lastTop) Surface.SetOffset(ox, oy);
            left = ox; top = oy;
        }
        lastLeft = left; lastTop = top; lastW = w; lastH = h;
        Program.moveMs += Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
    }
    int lastLeft = int.MinValue, lastTop = int.MinValue, lastW, lastH;
    nint areaMonitor;
    Native.RECT area;

    /// <summary>Puts the window over the monitor containing (px, py), pixels. Never exactly the whole monitor, so
    /// Windows does not take it for a fullscreen app (which would change taskbar behaviour and trip D11).</summary>
    void EnsureArea(int px, int py)
    {
        nint mon = MonitorFromPoint(new Native.POINT { X = px, Y = py }, MONITOR_DEFAULTTONEAREST);
        if (mon == areaMonitor) return;
        var mi = new MONITORINFO { cbSize = Marshal.SizeOf<MONITORINFO>() };
        if (!GetMonitorInfoW(mon, ref mi)) return;
        var r = mi.rcWork;
        int strip = (int)Math.Ceiling(80 * DpiScale * Math.Max(1, PetGeometry.Scale));   // feet, shadow and squash below the work area
        r.Bottom = Math.Min(mi.rcMonitor.Bottom, r.Bottom + strip);
        if (r.Left == mi.rcMonitor.Left && r.Top == mi.rcMonitor.Top && r.Right == mi.rcMonitor.Right && r.Bottom == mi.rcMonitor.Bottom)
            r.Top += 1;
        areaMonitor = mon;
        area = r;
        SetWindowPos(Hwnd, 0, r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top, SWP_NOACTIVATE | SWP_NOZORDER);
        lastLeft = int.MinValue;   // force the offset update
    }

    /// <summary>Recompute the area window on the next move (monitor, work area or DPI changed).</summary>
    public void ResetArea() => areaMonitor = 0;

    public void DpiChanged(int dpi) { Dpi = dpi; ResetArea(); }

    public void SetIgnoreMouse(bool ignore)
    {
        if (!layered || ignore == Ignoring) return;
        Ignoring = ignore;
        long ex = GetWindowLongPtr(Hwnd, GWL_EXSTYLE);
        SetWindowLongPtr(Hwnd, GWL_EXSTYLE, ignore ? (nint)(ex | WS_EX_TRANSPARENT) : (nint)(ex & ~WS_EX_TRANSPARENT));
    }

    public void SetVisible(bool visible) => ShowWindow(Hwnd, visible ? SW_SHOWNOACTIVATE : 0 /* SW_HIDE */);

    public void OrderAbove(IPetHost other)
    {
        if (other is not PetWindow under || Front == this) return;
        // Insert the other window below this one.
        SetWindowPos(under.Hwnd, Hwnd, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
        Front = this;
    }

    // ---- frame ----

    /// <summary>Fur detail follows the penguin's own pixel height and the Fur quality setting (Mac: PetView.updateFurQuality).</summary>
    public void UpdateShellScale()
    {
        if (Renderer == null) return;
        float auto = PenguinScene.RecommendedShellScale((int)(PxH * PetGeometry.ReferenceHeight / PetGeometry.Height));
        Renderer.Scene.ShellScale = PetPrefs.Current.FurQuality.ShellScale(auto);
    }

    /// <summary>Couple role: outfit, pink fur and the head item's hit area (her hair bow replaces the wardrobe's hat).</summary>
    void ApplyRole()
    {
        var role = Controller.CoupleRole;
        Outfit.Role = role;
        if (headgear == (role, OutfitStore.Version)) return;
        headgear = (role, OutfitStore.Version);
        Controller.Headgear = role == null ? null : PetGeometry.HeadgearRectsFor(OutfitStore.State.ForRole(role).ItemId(OutfitSlot.Head));
    }

    /// <summary>One frame: controller, brain, outfit, render. Returns the tick and brain times (ms) for the stats line.</summary>
    public (double Tick, double Brain, double Render) Frame()
    {
        long ta = Stopwatch.GetTimestamp();
        double dt = Controller.Tick();
        long tb = Stopwatch.GetTimestamp();
        Brain.Update(Controller.Motion, dt);
        ApplyRole();
        Outfit.Frame(Renderer.Scene, dt);   // PHASE 5
        double tickMs = Stopwatch.GetElapsedTime(ta, tb).TotalMilliseconds, brainMs = Stopwatch.GetElapsedTime(tb).TotalMilliseconds;
        long t0 = Stopwatch.GetTimestamp();
        var cam = PenguinCamera.Pet((float)PxW / PxH);
        Surface.Clear();
        // PHASE 8: while a fall / throw scene plays, its vector layers are drawn under and over the penguin.
        if (effectsHost.IsActive && EffectLayers() is { } fx)
        {
            int pxW = PxW, pxH = PxH;
            try { fx.DrawBehind(pxW, pxH, c => effectsHost.Draw(c, pxW, Pengu.Core.Effects.OverlayLayer.Behind)); }
            catch (Exception e) { fx.ClearBehind(); LogEffectsError(e); }
            Renderer.Encode(Surface.Rtv!, Surface.Dsv!, pxW, pxH, cam.ViewProj, cam.Eye, fx.HasBehind ? fx.CompositeBehind : null);
            Surface.Present(back => fx.DrawFront(back, c => effectsHost.Draw(c, pxW, Pengu.Core.Effects.OverlayLayer.Front)));
        }
        else
        {
            Renderer.Encode(Surface.Rtv!, Surface.Dsv!, PxW, PxH, cam.ViewProj, cam.Eye);
            Surface.Present();
        }
        Frames++;
        return (tickMs, brainMs, Stopwatch.GetElapsedTime(t0).TotalMilliseconds);
    }

    EffectsLayers? EffectLayers()
    {
        if (effectLayers != null || effectLayersFailed) return effectLayers;
        try { effectLayers = new EffectsLayers(Renderer.Device); }
        catch (Exception e) { effectLayersFailed = true; Console.Error.WriteLine($"\neffects layers unavailable: {e.Message}"); }
        return effectLayers;
    }

    void LogEffectsError(Exception e)
    {
        if (e.Message == lastEffectsError) return;
        lastEffectsError = e.Message;
        Console.Error.WriteLine($"\neffects behind layer failed: {e}");
    }
}

/// <summary>The brain's sound and music ports (Phase6; silent ones for the smoke test).</summary>
internal readonly record struct BrainPortSet(IBrainSound? Sound, IMusicSignal? Music);
