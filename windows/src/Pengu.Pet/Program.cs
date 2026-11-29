using System.Diagnostics;
using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Render;
using static Pengu.Pet.Native;
using static Pengu.Pet.NativeShell;

namespace Pengu.Pet;

// Pengu for Windows, phase 2 host: the D3D11 penguin in a transparent, topmost, non-activating window, driven by the
// ported PetController (roaming, hops, naps, drag / throw / fall, multi-screen, persistence) and PenguinBrain.
// Tray icon with the menu; settings in %APPDATA%\Pengu\settings.json; single instance.
// Options: --warp (software renderer), --nolayer (no WS_EX_LAYERED: no click-through), --quiet (no stats line).
internal static class Program
{
    const string ClassName = "PenguPetWindow";
    static nint hwnd, trayHwnd;
    static int dpi = 96, pxW, pxH;
    static bool layered = true, ignoring, quiet, moveWindow;
    static Host? host;
    static PetBridge? bridge;
    static AgentHost? agents;
    static bool appliedTopmost = true;

    /// <summary>The controller (pet thread only; the panel reaches it through <see cref="PetBridge.Post"/>).</summary>
    internal static PetController? Pet => pet;

    // ---- called on the pet thread (directly, or from panel actions run by the bridge) ----

    internal static void ApplyPrefs(PetPrefs p)
    {
        pet!.PrefsChanged(p.Clamped);
        UpdateShellScale();
        Console.WriteLine($"\nsettings: size {p.SizePercent:0} %, speed {p.WalkSpeedPercent:0} %, {p.Activity}, idle {p.IdleReactions}, on top {p.AlwaysOnTop}, fur {p.FurQuality} (saved)");
        if (p.AlwaysOnTop != appliedTopmost)
        {
            appliedTopmost = p.AlwaysOnTop;
            SetWindowPos(hwnd, p.AlwaysOnTop ? HWND_TOPMOST : -2 /* HWND_NOTOPMOST */, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
        Publish();
    }

    internal static void SetSleepMinutes(int m)
    {
        settings.SleepMinutes = m;
        settings.Save();
        Publish();
        Console.WriteLine($"\nsettings: fall asleep after {(m > 0 ? $"{m} min" : "never")} (saved; takes effect at the next wake-up)");
    }
    internal static void SetHideOverFullscreen(bool v) { settings.HideOverFullscreen = v; settings.Save(); Publish(); }
    internal static void SetOpenPanelAtLaunch(bool v) { settings.OpenPanelAtLaunch = v; settings.Save(); Publish(); }

    static void Publish()
    {
        if (bridge == null || pet == null) return;
        bridge.Publish(new PetSnapshot(pet.IsVisible, pet.IsSleeping, pet.RoamingEnabled, PetPrefs.Current, settings.SleepMinutes,
                                       settings.HideOverFullscreen, settings.OpenPanelAtLaunch));
    }

    static readonly HashSet<string> ShellProcesses = new(StringComparer.OrdinalIgnoreCase)
    {
        "explorer", "ShellExperienceHost", "StartMenuExperienceHost", "SearchHost", "SearchApp", "TextInputHost", "ShellHost",
    };
    static readonly HashSet<string> ShellClasses = new(StringComparer.Ordinal)
    {
        "#32768" /* menus, incl. our own tray menu */, "Shell_TrayWnd", "Shell_SecondaryTrayWnd", "NotifyIconOverflowWindow",
        "TopLevelWindowForOverflowXamlIsland", "Windows.UI.Core.CoreWindow", "XamlExplorerHostIslandWindow", "ControlCenterWindow",
    };

    /// <summary>True when the foreground window is a Windows shell surface (or a menu): Pengu must not cover it.</summary>
    static bool ShellSurfaceInFront()
    {
        nint fg = NativeShell.GetForegroundWindow();
        if (fg == 0 || fg == hwnd) return false;
        var sb = new System.Text.StringBuilder(128);
        if (NativeShell.GetClassNameW(fg, sb, sb.Capacity) > 0 && ShellClasses.Contains(sb.ToString())) return true;
        NativeShell.GetWindowThreadProcessId(fg, out uint pid);
        if (pid == Environment.ProcessId) return false;
        try { using var p = Process.GetProcessById((int)pid); return ShellProcesses.Contains(p.ProcessName); }
        catch { return false; }
    }

    /// <summary>The hook helper shipped with Pengu: next to Pengu's exe (packaged, phase 7), else the development
    /// Native AOT build (windows/tools/publish-hook.ps1 -> windows/src/Pengu.Hook/bin/aot/pengu-hook.exe).</summary>
    internal static string BundledHelperPath()
    {
        string local = Path.Combine(AppContext.BaseDirectory, "pengu-hook.exe");
        if (File.Exists(local)) return local;
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "windows", "src", "Pengu.Hook"))) d = d.Parent;
        return d == null ? local : Path.Combine(d.FullName, "windows", "src", "Pengu.Hook", "bin", "aot", "pengu-hook.exe");
    }

    static void OpenPanel(string? page = null)
    {
        Publish();
        try { if (page == null) PanelHost.Show(bridge!); else PanelHost.Show(bridge!, page); }
        catch (Exception e) { Console.Error.WriteLine($"\nsettings panel failed to open: {e}"); }
    }
    static WndProc? proc;
    static CompositionSurface? surface;
    static PenguinRenderer? renderer;
    static PenguinBrain? brain;
    static readonly PetOutfit petOutfit = new();   // PHASE 5: worn 3D outfit (fades, sway, wear list)
    // PHASE 8: fall / drag-throw scenes (the brain's IBrainEffects) and their Direct2D layers (made on first use)
    static readonly Pengu.Core.Effects.EffectsHost effectsHost = new();
    static EffectsLayers? effectLayers;
    static bool effectLayersFailed;
    static string lastEffectsError = "";

    static EffectsLayers? EffectLayers()
    {
        if (effectLayers != null || effectLayersFailed) return effectLayers;
        try { effectLayers = new EffectsLayers(renderer!.Device); }
        catch (Exception e) { effectLayersFailed = true; Console.Error.WriteLine($"\neffects layers unavailable: {e.Message}"); }
        return effectLayers;
    }

    static void LogEffectsError(Exception e)
    {
        if (e.Message == lastEffectsError) return;
        lastEffectsError = e.Message;
        Console.Error.WriteLine($"\neffects behind layer failed: {e}");
    }
    static PetController? pet;
    static Settings settings = new();
    static Tray? tray;
    static uint taskbarCreated;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static int frames;
    static double renderMs;

    sealed class Host : IPetHost
    {
        public double DpiScale => dpi / 96.0;
        public PointD Mouse { get { GetCursorPos(out var p); return Screens.FromPixels(p.X, p.Y, DpiScale); } }

        public void SetOrigin(double x, double y)
        {
            double s = DpiScale;
            var size = PetGeometry.WindowSize;
            int w = (int)Math.Round(size.X * s), h = (int)Math.Round(size.Y * s);
            int left = (int)Math.Round(x * s), top = (int)Math.Round(-(y + size.Y) * s);
            if (w != pxW || h != pxH) { pxW = w; pxH = h; surface?.Resize(w, h); UpdateShellScale(); }
            petLeft = left; petTop = top;
            long t0 = Stopwatch.GetTimestamp();
            if (moveWindow)
            {
                // Old path (--movewindow): the window is the pet's size and moves every frame (~14 % of a core while walking).
                if (left != lastLeft || top != lastTop || w != lastW || h != lastH)
                    SetWindowPos(hwnd, 0, left, top, w, h, SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOCOPYBITS | SWP_NOREDRAW | SWP_NOSENDCHANGING | SWP_NOOWNERZORDER);
            }
            else
            {
                // Area window: covers the pet's monitor work area (plus a strip into the taskbar for the feet and shadow);
                // the penguin moves as a DirectComposition visual offset inside it. The window only moves when the pet
                // changes monitor.
                EnsureArea(left + w / 2, top + h / 2);
                int ox = left - area.Left, oy = top - area.Top;
                if (ox != lastLeft || oy != lastTop) surface?.SetOffset(ox, oy);
                left = ox; top = oy;
            }
            lastLeft = left; lastTop = top; lastW = w; lastH = h;
            moveMs += Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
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
            SetWindowPos(hwnd, 0, r.Left, r.Top, r.Right - r.Left, r.Bottom - r.Top, SWP_NOACTIVATE | SWP_NOZORDER);
            lastLeft = int.MinValue;   // force the offset update
        }

        /// <summary>Recompute the area window on the next move (monitor, work area or DPI changed).</summary>
        public void ResetArea() => areaMonitor = 0;

        /// <summary>The penguin's own rectangle on screen, pixels (for hit tests and diagnostics).</summary>
        public int petLeft, petTop;

        public void SetIgnoreMouse(bool ignore)
        {
            if (!layered || ignore == ignoring) return;
            ignoring = ignore;
            long ex = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
            SetWindowLongPtr(hwnd, GWL_EXSTYLE, ignore ? (nint)(ex | WS_EX_TRANSPARENT) : (nint)(ex & ~WS_EX_TRANSPARENT));
        }

        public void SetVisible(bool visible) => ShowWindow(hwnd, visible ? SW_SHOWNOACTIVATE : 0 /* SW_HIDE */);
    }

    [STAThread]
    static int Main(string[] args)
    {
        InstallHooks.Builder(args).Run();   // PHASE 7: must be first; for an install / update / uninstall hook it runs it and exits
        AppLog.Start();           // PHASE 7: no console (installed Pengu) -> %LOCALAPPDATA%\Pengu\logs\pengu.log
        bool warp = args.Contains("--warp");
        layered = !args.Contains("--nolayer");
        quiet = args.Contains("--quiet") || AppLog.ToFile;   // the 1 s stats line is for a console only
        moveWindow = args.Contains("--movewindow");
        nint mutex = CreateMutexW(0, true, "Local\\Pengu.Pet.SingleInstance");
        if (Marshal.GetLastWin32Error() == ERROR_ALREADY_EXISTS) { Console.WriteLine("Pengu is already running."); return 0; }
        try { SetProcessDpiAwarenessContext(-4); } catch { }

        proc = WndProcImpl;
        var wc = new WNDCLASSEXW
        {
            cbSize = (uint)Marshal.SizeOf<WNDCLASSEXW>(),
            lpfnWndProc = Marshal.GetFunctionPointerForDelegate(proc),
            hInstance = GetModuleHandleW(null),
            hCursor = LoadCursorW(0, IDC_ARROW),
            lpszClassName = ClassName,
        };
        if (RegisterClassExW(ref wc) == 0) { Console.Error.WriteLine("RegisterClassEx failed " + Marshal.GetLastWin32Error()); return 1; }

        settings = Settings.Load();
        Phase6.Create(settings);   // PHASE 6: sound, music, beat (before the brain)
        PetPrefs.Current = settings.Prefs;
        PetGeometry.Scale = (float)PetPrefs.Current.Scale;

        int ex = WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_NOREDIRECTIONBITMAP | (settings.Prefs.AlwaysOnTop ? WS_EX_TOPMOST : 0);
        if (layered) ex |= WS_EX_LAYERED | WS_EX_TRANSPARENT;
        ignoring = layered;
        hwnd = CreateWindowExW(ex, ClassName, "Pengu", WS_POPUP, 0, 0, 200, 240, 0, 0, wc.hInstance, 0);
        trayHwnd = CreateWindowExW(WS_EX_TOOLWINDOW, ClassName, "Pengu tray", WS_POPUP, 0, 0, 0, 0, 0, 0, wc.hInstance, 0);
        if (hwnd == 0 || trayHwnd == 0) { Console.Error.WriteLine("CreateWindowEx failed " + Marshal.GetLastWin32Error()); return 1; }
        if (layered) SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
        dpi = (int)GetDpiForWindow(hwnd);
        var size = PetGeometry.WindowSize;
        pxW = (int)Math.Round(size.X * dpi / 96.0); pxH = (int)Math.Round(size.Y * dpi / 96.0);
        SetWindowPos(hwnd, 0, 0, 0, pxW, pxH, SWP_NOACTIVATE | SWP_NOZORDER);

        var (device, desc) = GpuDevice.Create(warp);
        renderer = new PenguinRenderer(device, AssetsFolder());
        surface = new CompositionSurface(device, hwnd, pxW, pxH);
        UpdateShellScale();
        brain = new PenguinBrain(renderer.Scene, () => PetPrefs.Current,
                                 catalog: Pengu.Core.Reactions.ReactionCatalog.Shared,   // PHASE 5: the 12 reaction clips
                                 sound: Phase6.BrainSound, music: Phase6.BrainMusic,     // PHASE 6: sound + music ports
                                 effects: effectsHost);                                  // PHASE 8: fall and drag-throw scenes
        brain.IdleReactions.SetFrequency(PetPrefs.Current.IdleReactions);
        host = new Host();
        pet = new PetController(host, brain, settings, () => clock.Elapsed.TotalSeconds);

        WTSRegisterSessionNotification(hwnd, 0);
        var g = GUID_CONSOLE_DISPLAY_STATE;
        RegisterPowerSettingNotification(hwnd, ref g, 0);
        taskbarCreated = RegisterWindowMessageW("TaskbarCreated");
        tray = new Tray(trayHwnd, Tray.MakeIcon(renderer));

        pet.Start();
        appliedTopmost = settings.Prefs.AlwaysOnTop;
        bridge = new PetBridge(hwnd, new PetSnapshot(pet.IsVisible, pet.IsSleeping, pet.RoamingEnabled, PetPrefs.Current,
                                                     settings.SleepMinutes, settings.HideOverFullscreen, settings.OpenPanelAtLaunch));
        agents = new AgentHost(bridge, pet, brain, () => clock.Elapsed.TotalSeconds);
        agents.Start();
        ChatCard.Init(bridge, settings.Chat, p => bridge.Post(() => { settings.Chat = p; settings.Save(); }));   // PHASE 4
        FileDrop.Attach(hwnd, pet);   // PHASE 4: drop files on Pengu -> chat box
        Phase6.ChatToggle = ChatCard.Toggle;            // merge: phase 6 shortcut Ctrl+Alt+Shift+C -> phase 4 chat card
        Phase6.ChatShown = () => ChatCard.IsShown;      // merge: the recap card waits while chat is open
        Phase6.ChatEnabled = () => ChatCard.Enabled;    // merge: the chat shortcut is ignored while chat is off
        Phase6.Start(hwnd, pet, agents, () => OpenPanel());   // PHASE 6: hotkeys, music watcher, recap recorder
        // PHASE 7: refresh the hook helper copy if this version ships a different one (Mac: the same at launch), then the
        // update checker (20 s after launch, then daily; install only on a button press).
        try { InstallHooks.RefreshHelperCopy(); } catch (Exception e) { Console.Error.WriteLine($"\nhook helper refresh: {e.Message}"); }
        Updater.Init(settings.Update, p => bridge.Post(() => { settings.Update = p; settings.Save(); }), () => bridge.Post(() => DestroyWindow(hwnd)));
        Updater.Start();
        if (InstallHooks.FirstRun) OpenPanel("agents");   // PHASE 7: first run after install opens the setup (Agents) page
        else if (settings.OpenPanelAtLaunch || args.Contains("--panel")) OpenPanel();
        if (!quiet)
            Console.WriteLine($"Pengu: {desc}, dpi {dpi}, window {pxW}x{pxH} px, MSAA x{surface.Samples}, settings {Settings.FilePath}. " +
                              "Tray icon: menu (Quit there). Drag / throw the body; click = poke.");

        nint timer = CreateWaitableTimerExW(0, null, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
        if (timer == 0) timer = CreateWaitableTimerExW(0, null, 0, TIMER_ALL_ACCESS);
        var handles = new[] { timer };
        double next = clock.Elapsed.TotalSeconds, lastStats = next, lastFullscreenCheck = 0, lastPublish = 0;
        var lastCpu = Process.GetCurrentProcess().TotalProcessorTime;
        bool running = true;
        while (running)
        {
            double now = clock.Elapsed.TotalSeconds;
            if (now - lastFullscreenCheck >= 1)
            {
                lastFullscreenCheck = now;
                bool fs = settings.HideOverFullscreen && SHQueryUserNotificationState(out int st) == 0
                          && st is QUNS_BUSY or QUNS_RUNNING_D3D_FULL_SCREEN or QUNS_PRESENTATION_MODE;
                pet.SetFullscreen(fs);
            }
            double interval = pet.IsRunning ? pet.WantedInterval : 0.25;
            if (now >= next)
            {
                if (pet.IsRunning) Frame();
                next += interval;
                if (now - next > interval) next = now + interval;
            }
            if (!quiet && now - lastStats >= 1)
            {
                var p = Process.GetCurrentProcess();
                double cpu = (p.TotalProcessorTime - lastCpu).TotalSeconds / (now - lastStats) * 100;
                lastCpu = p.TotalProcessorTime;
                var m = pet.Motion;
                string state = !pet.IsRunning ? "paused" : m.Sleeping ? "sleeping" : m.Dragging ? "dragging" : m.Airborne ? "airborne"
                    : m.Walking ? "walking" : m.Sitting ? "sitting" : m.LookingAround ? "looking" : "standing";
                int n = Math.Max(1, frames);
                Console.Write($"\rfps {frames,3} | cpu {cpu,5:F1} % of one core | render {renderMs / n,5:F2} ms | tick {tickMs / n,5:F2} (move {moveMs / n,5:F2}) | brain {brainMs / n,5:F2} ms | {state,-9} | dpi {dpi} | {pxW}x{pxH}px   ");
                frames = 0; renderMs = 0; tickMs = 0; brainMs = 0; moveMs = 0; lastStats = now;
            }
            if (now - lastPublish >= 0.5)
            {
                lastPublish = now;
                Publish();
                // Stay above other always-on-top windows (the Mac's floating level has no Windows equivalent): re-claim
                // the top of the topmost band twice a second (was every frame before the area window; that cost CPU).
                // Give way to the Windows shell (taskbar, Start, search, clock / quick settings flyouts, tray menus): like
                // the Mac, where the floating level stays below system menus. Those surfaces pop up where Pengu stands.
                if (appliedTopmost && pet.IsVisible && !ShellSurfaceInFront())
                    SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_NOSENDCHANGING);
            }
            {
            }
            long due = -(long)Math.Max(0, (next - clock.Elapsed.TotalSeconds) * 1e7);
            // While the window catches clicks (cursor over the body), re-check every 8 ms so it turns click-through again
            // right after the cursor leaves the body (the area window is much bigger than the pet).
            bool fastPoll = !ignoring && pet.IsRunning && !moveWindow;
            if (fastPoll) due = Math.Max(due, -80_000);
            SetWaitableTimer(timer, ref due, 0, 0, 0, false);
            MsgWaitForMultipleObjectsEx(1, handles, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
            if (fastPoll) pet.UpdateClickThrough();
            agents.Tick();
            Phase6.Tick();   // PHASE 6
            while (PeekMessageW(out var msg, 0, 0, 0, PM_REMOVE))
            {
                if (msg.message == WM_QUIT) { running = false; break; }
                TranslateMessage(ref msg);
                DispatchMessageW(ref msg);
            }
        }
        CloseHandle(timer);
        Phase6.Shutdown();   // PHASE 6
        tray.Dispose();
        agents.Dispose();
        WTSUnRegisterSessionNotification(hwnd);
        surface.Dispose();
        renderer.Dispose();
        device.Dispose();
        GC.KeepAlive(mutex);
        if (!quiet) Console.WriteLine();
        return 0;
    }

    static double tickMs, brainMs;
    internal static double moveMs;

    static void Frame()
    {
        long ta = Stopwatch.GetTimestamp();
        double dt = pet!.Tick();
        long tb = Stopwatch.GetTimestamp();
        brain!.Update(pet.Motion, dt);
        petOutfit.Frame(renderer!.Scene, dt);   // PHASE 5
        // Where the agent card points: the top of the pet's head, in screen pixels.
        double k = PetGeometry.Scale * dpi / 96.0;
        PetAnchor.Set((int)(host!.petLeft + PetGeometry.HeadTop.X * k), (int)(host.petTop + PetGeometry.HeadTop.Y * k));
        tickMs += Stopwatch.GetElapsedTime(ta, tb).TotalMilliseconds;
        brainMs += Stopwatch.GetElapsedTime(tb).TotalMilliseconds;
        long t0 = Stopwatch.GetTimestamp();
        var cam = PenguinCamera.Pet((float)pxW / pxH);
        surface!.Clear();
        // PHASE 8: while a fall / throw scene plays, its vector layers are drawn under and over the penguin.
        if (effectsHost.IsActive && EffectLayers() is { } fx)
        {
            try { fx.DrawBehind(pxW, pxH, c => effectsHost.Draw(c, pxW, Pengu.Core.Effects.OverlayLayer.Behind)); }
            catch (Exception e) { fx.ClearBehind(); LogEffectsError(e); }
            renderer!.Encode(surface.Rtv!, surface.Dsv!, pxW, pxH, cam.ViewProj, cam.Eye, fx.HasBehind ? fx.CompositeBehind : null);
            surface.Present(back => fx.DrawFront(back, c => effectsHost.Draw(c, pxW, Pengu.Core.Effects.OverlayLayer.Front)));
        }
        else
        {
            renderer!.Encode(surface.Rtv!, surface.Dsv!, pxW, pxH, cam.ViewProj, cam.Eye);
            surface.Present();
        }
        renderMs += Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        frames++;
    }

    static string AssetsFolder()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
        return Path.Combine(d?.FullName ?? throw new DirectoryNotFoundException("Resources/penguin not found"), "Resources", "penguin");
    }

    /// <summary>Fur detail follows the penguin's own pixel height and the Fur quality setting (Mac: PetView.updateFurQuality).</summary>
    static void UpdateShellScale()
    {
        if (renderer == null) return;
        float auto = PenguinScene.RecommendedShellScale((int)(pxH * PetGeometry.ReferenceHeight / PetGeometry.Height));
        renderer.Scene.ShellScale = PetPrefs.Current.FurQuality.ShellScale(auto);
    }

    static void ShowMenuAtCursor()
    {
        GetCursorPos(out var c);
        uint cmd = Tray.ShowMenu(trayHwnd, c.X, c.Y, pet!, settings);
        Run((Tray.Cmd)cmd, cmd);
    }

    static void Run(Tray.Cmd cmd, uint raw)
    {
        switch (cmd)
        {
            case Tray.Cmd.OpenPanel: OpenPanel(); break;
            case Tray.Cmd.ToggleVisible: pet!.SetVisible(!pet.IsVisible); break;
            case Tray.Cmd.ToggleSleep: if (pet!.IsSleeping) pet.WakeUp(); else pet.SleepNow(); break;
            case Tray.Cmd.Chat: ChatCard.Toggle(); break;   // PHASE 4
            case Tray.Cmd.Recap: Phase6.ShowRecapFromMenu(); break;   // PHASE 6
            case Tray.Cmd.CheckUpdates: OpenPanel("about"); Updater.CheckNow(); break;   // PHASE 7 (Mac: About page + check)
            case Tray.Cmd.Quit: DestroyWindow(hwnd); return;
        }
        Publish();
    }

    static nint WndProcImpl(nint h, uint msg, nint w, nint l)
    {
        if (h == trayHwnd)
        {
            if (msg == Tray.CallbackMessage)
            {
                uint ev = (uint)(l.ToInt64() & 0xFFFF);
                if (ev == 0x7B /* WM_CONTEXTMENU */ || ev == WM_RBUTTONUP) ShowMenuAtCursor();
                else if (ev == WM_LBUTTONUP && pet != null) OpenPanel();   // click: open the panel
                return 0;
            }
            if (msg == taskbarCreated && tray != null) { tray.Add(); return 0; }
            return DefWindowProcW(h, msg, w, l);
        }
        switch (msg)
        {
            case WM_MOUSEACTIVATE: return 3;   // MA_NOACTIVATE: never steal focus
            case WM_PAINT: ValidateRect(h, 0); return 0;
            case WM_LBUTTONDOWN: SetCapture(h); pet?.LeftDown(); return 0;
            case WM_MOUSEMOVE: pet?.MouseMoved(); pet?.UpdateClickThrough(); return 0;
            case WM_LBUTTONUP: ReleaseCapture(); pet?.LeftUp(); return 0;
            case WM_CAPTURECHANGED: return 0;
            case WM_RBUTTONUP:
                // Right-click on Pengu: the agent card (as on the Mac). The Pengu menu is on the tray icon.
                if (pet?.RightDown() == true) PanelHost.Run(AgentCard.Toggle);
                return 0;
            case WM_DPICHANGED:
                dpi = HiWord(w);
                host?.ResetArea();
                pet?.ScreensChanged();
                return 0;
            case WM_DISPLAYCHANGE:
                host?.ResetArea();
                pet?.ScreensChanged();
                return 0;
            case WM_SETTINGCHANGE:
                if ((uint)w == SPI_SETWORKAREA) { host?.ResetArea(); pet?.ScreensChanged(); }
                return 0;
            case WM_WTSSESSION_CHANGE:
                if ((uint)w == WTS_SESSION_LOCK) pet?.SetLocked(true);
                else if ((uint)w == WTS_SESSION_UNLOCK) pet?.SetLocked(false);
                return 0;
            case WM_POWERBROADCAST:
                if ((uint)w == PBT_POWERSETTINGCHANGE && l != 0)
                {
                    var ps = Marshal.PtrToStructure<POWERBROADCAST_SETTING>(l);
                    if (ps.PowerSetting == GUID_CONSOLE_DISPLAY_STATE) pet?.SetScreenOff(ps.Data == 0);
                }
                return 1;
            case PetBridge.WakeMessage:
                if (bridge?.Drain() == true) Publish();
                return 0;
            case Hotkeys.WmHotkey: Phase6.OnHotkey(w); return 0;   // PHASE 6: global shortcuts
            case WM_DESTROY: PostQuitMessage(0); return 0;
        }
        return DefWindowProcW(h, msg, w, l);
    }
}
