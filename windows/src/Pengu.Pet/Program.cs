using System.Diagnostics;
using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Render;
using Vortice.Direct3D11;
using static Pengu.Pet.Native;
using static Pengu.Pet.NativeShell;

namespace Pengu.Pet;

// Pengu for Windows, phase 2 host: the D3D11 penguin in a transparent, topmost, non-activating window, driven by the
// ported PetController (roaming, hops, naps, drag / throw / fall, multi-screen, persistence) and PenguinBrain.
// Tray icon with the menu; settings in %APPDATA%\Pengu\settings.json; single instance.
// Options: --warp (software renderer), --nolayer (no WS_EX_LAYERED: no click-through), --quiet (no stats line).
internal static partial class Program
{
    const string ClassName = "PenguPetWindow";
    static nint trayHwnd;
    static bool quiet;
    static PetWindow? primary;
    static PetController? pet => primary?.Controller;
    static PetBridge? bridge;
    static AgentHost? agents;
    static bool appliedTopmost = true;

    /// <summary>The controller (pet thread only; the panel reaches it through <see cref="PetBridge.Post"/>).</summary>
    internal static PetController? Pet => pet;

    // ---- called on the pet thread (directly, or from panel actions run by the bridge) ----

    internal static void ApplyPrefs(PetPrefs p)
    {
        pet!.PrefsChanged(p.Clamped);
        primary!.UpdateShellScale();
        partner?.UpdateShellScale();
        Console.WriteLine($"\nsettings: size {p.SizePercent:0} %, speed {p.WalkSpeedPercent:0} %, {p.Activity}, idle {p.IdleReactions}, on top {p.AlwaysOnTop}, fur {p.FurQuality} (saved)");
        if (p.AlwaysOnTop != appliedTopmost)
        {
            appliedTopmost = p.AlwaysOnTop;
            foreach (var w in new[] { primary, partner })
                if (w != null) SetWindowPos(w.Hwnd, p.AlwaysOnTop ? HWND_TOPMOST : -2 /* HWND_NOTOPMOST */, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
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
        if (fg == 0 || fg == primary?.Hwnd || fg == partner?.Hwnd) return false;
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
    static Settings settings = new();
    static Tray? tray;
    static uint taskbarCreated;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static int frames;
    static double renderMs;
    static ID3D11Device? gpu;
    static nint instance;
    static bool layered = true, moveWindow;
    static BrainPortSet ports;

    static PetWindow CreatePetWindow(bool isPrimary) =>
        PetWindow.Create(instance, ClassName, settings, gpu!, AssetsFolder(), isPrimary, layered, moveWindow,
                         () => clock.Elapsed.TotalSeconds, ports);

    [STAThread]
    static int Main(string[] args)
    {
        InstallHooks.Builder(args).Run();   // PHASE 7: must be first; for an install / update / uninstall hook it runs it and exits
        if (args.Contains("--smoke-couple")) return SmokeCouple(args);
        AppLog.Start();           // PHASE 7: no console (installed Pengu) -> %LOCALAPPDATA%\Pengu\logs\pengu.log
        return Run(args, smoke: false);
    }

    /// <summary>The app. smoke = the CI run: WARP, temporary settings, couple mode forced on, and none of the parts that
    /// reach outside this process (tray, agent pipe and hooks, hotkeys, sound, music, chat, updater, panel).</summary>
    static int Run(string[] args, bool smoke)
    {
        bool warp = smoke || args.Contains("--warp");
        layered = !args.Contains("--nolayer");
        quiet = smoke || args.Contains("--quiet") || AppLog.ToFile;   // the 1 s stats line is for a console only
        moveWindow = args.Contains("--movewindow");
        nint mutex = CreateMutexW(0, true, smoke ? "Local\\Pengu.Pet.Smoke" : "Local\\Pengu.Pet.SingleInstance");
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

        instance = wc.hInstance;

        settings = Settings.Load();
        if (smoke) { settings.Couple = new CoupleSettings { Enabled = true, SingleScreen = true }; settings.SleepMinutes = 0; settings.HideOverFullscreen = false; }
        else Phase6.Create(settings);   // PHASE 6: sound, music, beat (before the brain)
        ports = smoke ? default : new BrainPortSet(Phase6.BrainSound, Phase6.BrainMusic);
        PetPrefs.Current = settings.Prefs;
        PetGeometry.Scale = (float)PetPrefs.Current.Scale;

        trayHwnd = CreateWindowExW(WS_EX_TOOLWINDOW, ClassName, "Pengu tray", WS_POPUP, 0, 0, 0, 0, 0, 0, wc.hInstance, 0);
        if (trayHwnd == 0) { Console.Error.WriteLine("CreateWindowEx failed " + Marshal.GetLastWin32Error()); return 1; }
        var (device, desc) = GpuDevice.Create(warp);
        gpu = device;
        try { primary = CreatePetWindow(isPrimary: true); }
        catch (InvalidOperationException e) { Console.Error.WriteLine(e.Message); return 1; }
        var me = primary.Controller;
        var hwnd = primary.Hwnd;
        me.CoupleEvents = t => director?.Trigger(t);

        if (!smoke)   // a CI runner may report a locked session or a display that is off: the pets would stay hidden
        {
            WTSRegisterSessionNotification(hwnd, 0);
            var g = GUID_CONSOLE_DISPLAY_STATE;
            RegisterPowerSettingNotification(hwnd, ref g, 0);
        }
        taskbarCreated = RegisterWindowMessageW("TaskbarCreated");
        if (!smoke) tray = new Tray(trayHwnd, Tray.MakeIcon(primary.Renderer));

        me.Start();
        appliedTopmost = settings.Prefs.AlwaysOnTop;
        if (!smoke)
        {
            bridge = new PetBridge(hwnd, new PetSnapshot(me.IsVisible, me.IsSleeping, me.RoamingEnabled, PetPrefs.Current,
                                                         settings.SleepMinutes, settings.HideOverFullscreen, settings.OpenPanelAtLaunch));
            agents = new AgentHost(bridge, me, primary.Brain, () => clock.Elapsed.TotalSeconds);
            agents.Router.ReactionPosted += t => partner?.Brain.AgentTrigger(t);
            agents.Store.ReactionPosted += t => partner?.Brain.AgentTrigger(t);
            agents.Start();
            ChatCard.Init(bridge, settings.Chat, p => bridge.Post(() => { settings.Chat = p; settings.Save(); }));   // PHASE 4
            FileDrop.Attach(hwnd, me);   // PHASE 4: drop files on Pengu -> chat box
            Phase6.ChatToggle = ChatCard.Toggle;            // merge: phase 6 shortcut Ctrl+Alt+Shift+C -> phase 4 chat card
            Phase6.ChatShown = () => ChatCard.IsShown;      // merge: the recap card waits while chat is open
            Phase6.ChatEnabled = () => ChatCard.Enabled;    // merge: the chat shortcut is ignored while chat is off
            Phase6.Start(hwnd, me, agents, () => OpenPanel());   // PHASE 6: hotkeys, music watcher, recap recorder
            // PHASE 7: refresh the hook helper copy if this version ships a different one (Mac: the same at launch), then the
            // update checker (20 s after launch, then daily; install only on a button press).
            try { InstallHooks.RefreshHelperCopy(); } catch (Exception e) { Console.Error.WriteLine($"\nhook helper refresh: {e.Message}"); }
            Updater.Init(settings.Update, p => bridge.Post(() => { settings.Update = p; settings.Save(); }), () => bridge.Post(() => DestroyWindow(hwnd)));
            Updater.Start();
            if (InstallHooks.FirstRun) OpenPanel("agents");   // PHASE 7: first run after install opens the setup (Agents) page
            else if (settings.OpenPanelAtLaunch || args.Contains("--panel")) OpenPanel();
        }
        Reconcile();   // couple mode: the second penguin
        if (!quiet)
            Console.WriteLine($"Pengu: {desc}, dpi {primary.Dpi}, window {primary.PxW}x{primary.PxH} px, MSAA x{primary.Surface.Samples}, settings {Settings.FilePath}. " +
                              "Tray icon: menu (Quit there). Drag / throw the body; click = poke.");

        nint timer = CreateWaitableTimerExW(0, null, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
        if (timer == 0) timer = CreateWaitableTimerExW(0, null, 0, TIMER_ALL_ACCESS);
        var handles = new[] { timer };
        double next = clock.Elapsed.TotalSeconds, lastStats = next, lastFullscreenCheck = 0, lastPublish = 0;
        var lastCpu = Process.GetCurrentProcess().TotalProcessorTime;
        double nextDirector = next, started = next;
        bool running = true;
        while (running)
        {
            if (reconcileWanted) { reconcileWanted = false; Reconcile(); }
            double now = clock.Elapsed.TotalSeconds;
            if (now - lastFullscreenCheck >= 1)
            {
                lastFullscreenCheck = now;
                bool fs = settings.HideOverFullscreen && SHQueryUserNotificationState(out int st) == 0
                          && st is QUNS_BUSY or QUNS_RUNNING_D3D_FULL_SCREEN or QUNS_PRESENTATION_MODE;
                me.SetFullscreen(fs);
            }
            double interval = me.IsRunning ? me.WantedInterval : 0.25;
            if (partner is { Controller.IsRunning: true } other) interval = Math.Min(interval, other.Controller.WantedInterval);
            if (now >= next)
            {
                if (me.IsRunning) Frame(primary);
                if (partner is { Controller.IsRunning: true } second) Frame(second);
                next += interval;
                if (now - next > interval) next = now + interval;
            }
            if (!quiet && now - lastStats >= 1)
            {
                var p = Process.GetCurrentProcess();
                double cpu = (p.TotalProcessorTime - lastCpu).TotalSeconds / (now - lastStats) * 100;
                lastCpu = p.TotalProcessorTime;
                var m = me.Motion;
                string state = !me.IsRunning ? "paused" : m.Sleeping ? "sleeping" : m.Dragging ? "dragging" : m.Airborne ? "airborne"
                    : m.Walking ? "walking" : m.Sitting ? "sitting" : m.LookingAround ? "looking" : "standing";
                int n = Math.Max(1, frames);
                Console.Write($"\rfps {frames,3} | cpu {cpu,5:F1} % of one core | render {renderMs / n,5:F2} ms | tick {tickMs / n,5:F2} (move {moveMs / n,5:F2}) | brain {brainMs / n,5:F2} ms | {state,-9} | dpi {primary.Dpi} | {primary.PxW}x{primary.PxH}px   ");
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
                if (appliedTopmost && me.IsVisible && !ShellSurfaceInFront())
                {
                    // Couple mode: back one first, so the one meant to be in front ends on top.
                    var front = partner != null && PetWindow.Front == partner ? partner : primary;
                    var back = front == primary ? partner : primary;
                    if (back != null) ClaimTop(back);
                    ClaimTop(front);
                }
            }
            if (partner != null && now >= nextDirector)
            {
                nextDirector = now + 0.1;
                director?.Tick();
            }
            if (smoke) SmokeTick(now - started);
            double wake = partner != null ? Math.Min(next, nextDirector) : next;
            long due = -(long)Math.Max(0, (wake - clock.Elapsed.TotalSeconds) * 1e7);
            // While the window catches clicks (cursor over the body), re-check every 8 ms so it turns click-through again
            // right after the cursor leaves the body (the area window is much bigger than the pet).
            bool fastPoll = !moveWindow && (!primary.Ignoring && me.IsRunning || partner is { Ignoring: false, Controller.IsRunning: true });
            if (fastPoll) due = Math.Max(due, -80_000);
            SetWaitableTimer(timer, ref due, 0, 0, 0, false);
            MsgWaitForMultipleObjectsEx(1, handles, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
            if (fastPoll) { me.UpdateClickThrough(); partner?.Controller.UpdateClickThrough(); }
            agents?.Tick();
            if (!smoke) Phase6.Tick();   // PHASE 6
            while (PeekMessageW(out var msg, 0, 0, 0, PM_REMOVE))
            {
                if (msg.message == WM_QUIT) { running = false; break; }
                TranslateMessage(ref msg);
                DispatchMessageW(ref msg);
            }
        }
        CloseHandle(timer);
        Phase6.Shutdown();   // PHASE 6
        tray?.Dispose();
        agents?.Dispose();
        WTSUnRegisterSessionNotification(hwnd);
        partner?.Dispose();
        primary.Surface.Dispose();
        primary.Renderer.Dispose();
        device.Dispose();
        GC.KeepAlive(mutex);
        if (!quiet) Console.WriteLine();
        return 0;
    }

    static void ClaimTop(PetWindow w) =>
        SetWindowPos(w.Hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER | SWP_NOSENDCHANGING);

    static double tickMs, brainMs;
    internal static double moveMs;

    static void Frame(PetWindow w)
    {
        var (tick, brain, render) = w.Frame();
        tickMs += tick; brainMs += brain; renderMs += render;
        frames++;
        if (w != primary) return;
        // Where the agent card points: the top of the pet's head, in screen pixels.
        double k = PetGeometry.Scale * w.DpiScale;
        PetAnchor.Set((int)(w.PetLeft + PetGeometry.HeadTop.X * k), (int)(w.PetTop + PetGeometry.HeadTop.Y * k));
    }

    static string AssetsFolder()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
        return Path.Combine(d?.FullName ?? throw new DirectoryNotFoundException("Resources/penguin not found"), "Resources", "penguin");
    }

    static void ShowMenuAtCursor()
    {
        GetCursorPos(out var c);
        uint cmd = Tray.ShowMenu(trayHwnd, c.X, c.Y, pet!, settings, paired: partner != null);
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
            case Tray.Cmd.Couple: ToggleCouple(singleScreen: false); break;
            case Tray.Cmd.CoupleOneScreen: ToggleCouple(singleScreen: true); break;
            case Tray.Cmd.VisitNow: director?.StartVisitNow(); break;
            case Tray.Cmd.ThrowNow: director?.ThrowNow(); break;
            case Tray.Cmd.Quit: DestroyWindow(primary!.Hwnd); return;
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
        var window = h == primary?.Hwnd ? primary : h == partner?.Hwnd ? partner : null;
        var target = window?.Controller;
        bool second = window != null && window == partner;
        // Session, power, display, hotkey and shutdown messages are handled once, by the primary window.
        switch (msg)
        {
            case WM_MOUSEACTIVATE: return 3;   // MA_NOACTIVATE: never steal focus
            case WM_PAINT: ValidateRect(h, 0); return 0;
            case WM_LBUTTONDOWN: SetCapture(h); target?.LeftDown(); return 0;
            case WM_MOUSEMOVE: target?.MouseMoved(); target?.UpdateClickThrough(); return 0;
            case WM_LBUTTONUP: ReleaseCapture(); target?.LeftUp(); return 0;
            case WM_CAPTURECHANGED: return 0;
            case WM_RBUTTONUP:
                // Right-click on Pengu: the agent card (as on the Mac). The Pengu menu is on the tray icon.
                if (target?.RightDown() == true) PanelHost.Run(AgentCard.Toggle);
                return 0;
            case WM_DPICHANGED:
                window?.DpiChanged(HiWord(w));
                target?.ScreensChanged();
                // The user changed the scaling: both pets take the new size. (Not during a visit, which crosses displays.)
                if (!second && partner != null && director?.IsBusy != true && HiWord(w) / 96.0 != primary?.SharedScale) reconcileWanted = true;
                return 0;
            case WM_DISPLAYCHANGE:
                window?.ResetArea();
                if (second) return 0;
                if (settings.Couple.Enabled) reconcileWanted = true;
                pet?.ScreensChanged();
                partner?.Controller.ScreensChanged();
                return 0;
            case WM_SETTINGCHANGE:
                if ((uint)w == SPI_SETWORKAREA) { window?.ResetArea(); target?.ScreensChanged(); }
                return 0;
            case WM_WTSSESSION_CHANGE:
                if (second) return 0;
                if ((uint)w == WTS_SESSION_LOCK) pet?.SetLocked(true);
                else if ((uint)w == WTS_SESSION_UNLOCK) pet?.SetLocked(false);
                return 0;
            case WM_POWERBROADCAST:
                if (!second && (uint)w == PBT_POWERSETTINGCHANGE && l != 0)
                {
                    var ps = Marshal.PtrToStructure<POWERBROADCAST_SETTING>(l);
                    if (ps.PowerSetting == GUID_CONSOLE_DISPLAY_STATE) pet?.SetScreenOff(ps.Data == 0);
                }
                return 1;
            case PetBridge.WakeMessage:
                if (bridge?.Drain() == true) Publish();
                return 0;
            case Hotkeys.WmHotkey: Phase6.OnHotkey(w); return 0;   // PHASE 6: global shortcuts
            case WM_CLOSE:
                if (second) return 0;   // closing the first pet ends Pengu; the second goes with it
                break;
            case WM_DESTROY:
                // The second pet's window is destroyed when couple mode goes off: that must not quit.
                if (h == primary?.Hwnd) PostQuitMessage(0);
                return 0;
        }
        return DefWindowProcW(h, msg, w, l);
    }
}
