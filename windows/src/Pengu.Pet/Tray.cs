using System.Runtime.InteropServices;
using Pengu.Core;
using Pengu.Render;
using static Pengu.Pet.NativeShell;

namespace Pengu.Pet;

/// <summary>
/// Notification-area icon and its menu (Mac: StatusMenuController). The Mac menu also has Open Panel, Show Agents,
/// Chat, Recap, Check for Updates and Release Waiting Requests: they come with their phases. Until the settings panel
/// exists (WinUI 3), a temporary "Settings" submenu exposes the main PetPrefs.
/// </summary>
public sealed class Tray : IDisposable
{
    public const uint CallbackMessage = 0x8000 + 1;   // WM_APP + 1
    readonly nint hwnd;
    nint icon;
    bool added;

    public enum Cmd : uint
    {
        ToggleVisible = 1, ToggleSleep = 2, Quit = 999,
        Size = 100,            // + percent (60..160)
        Activity = 200,        // + ActivityLevel
        IdleReactions = 220,   // + IdleFrequency
        Roaming = 300, ReduceMotion = 310, HideOverFullscreen = 320, LaunchAtLogin = 330, OpenSettingsFile = 340,
    }

    public Tray(nint hwnd, nint icon)
    {
        this.hwnd = hwnd;
        this.icon = icon;
        Add();
    }

    NOTIFYICONDATAW Data() => new()
    {
        cbSize = Marshal.SizeOf<NOTIFYICONDATAW>(), hWnd = hwnd, uID = 1,
        uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP, uCallbackMessage = CallbackMessage,
        hIcon = icon, szTip = "Pengu", szInfo = "", szInfoTitle = "",
    };

    /// <summary>Adds the icon (again after Explorer restarts: call on the "TaskbarCreated" message).</summary>
    public void Add()
    {
        var d = Data();
        added = Shell_NotifyIconW(NIM_ADD, ref d);
        d.uVersion = NOTIFYICON_VERSION_4;
        Shell_NotifyIconW(NIM_SETVERSION, ref d);
    }

    /// <summary>Shows the menu at the cursor and returns the chosen command (0 = none).</summary>
    public static uint ShowMenu(nint owner, int x, int y, PetController pet, Settings settings)
    {
        var p = PetPrefs.Current;
        nint menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, (nuint)Cmd.ToggleVisible, pet.IsVisible ? "Hide Pengu" : "Show Pengu");
        AppendMenuW(menu, MF_STRING | (pet.IsVisible ? 0 : MF_GRAYED), (nuint)Cmd.ToggleSleep, pet.IsSleeping ? "Wake Pengu" : "Put Pengu to Sleep");
        AppendMenuW(menu, MF_SEPARATOR, 0, null);

        nint set = CreatePopupMenu();
        nint size = CreatePopupMenu();
        foreach (int pct in new[] { 60, 80, 100, 120, 140, 160 })
            AppendMenuW(size, MF_STRING | (Math.Abs(p.SizePercent - pct) < 0.5 ? MF_CHECKED : 0), (nuint)((uint)Cmd.Size + (uint)pct), $"{pct} %");
        AppendMenuW(set, MF_POPUP, (nuint)size, "Size");
        nint act = CreatePopupMenu();
        foreach (ActivityLevel l in Enum.GetValues<ActivityLevel>())
            AppendMenuW(act, MF_STRING | (p.Activity == l ? MF_CHECKED : 0), (nuint)((uint)Cmd.Activity + (uint)l), l.Label());
        AppendMenuW(set, MF_POPUP, (nuint)act, "Activity");
        nint idle = CreatePopupMenu();
        foreach (IdleFrequency f in Enum.GetValues<IdleFrequency>())
            AppendMenuW(idle, MF_STRING | (p.IdleReactions == f ? MF_CHECKED : 0), (nuint)((uint)Cmd.IdleReactions + (uint)f), f.Label());
        AppendMenuW(set, MF_POPUP, (nuint)idle, "Idle reactions");
        AppendMenuW(set, MF_STRING | (pet.RoamingEnabled ? MF_CHECKED : 0), (nuint)Cmd.Roaming, "Walk around");
        AppendMenuW(set, MF_STRING | (p.ReduceMotion ? MF_CHECKED : 0), (nuint)Cmd.ReduceMotion, "Reduce motion");
        AppendMenuW(set, MF_STRING | (settings.HideOverFullscreen ? MF_CHECKED : 0), (nuint)Cmd.HideOverFullscreen, "Hide over fullscreen apps");
        AppendMenuW(set, MF_SEPARATOR, 0, null);
        AppendMenuW(set, MF_STRING | (LaunchAtLogin.IsEnabled ? MF_CHECKED : 0), (nuint)Cmd.LaunchAtLogin, "Launch at login");
        AppendMenuW(set, MF_STRING, (nuint)Cmd.OpenSettingsFile, "Open settings folder");
        AppendMenuW(menu, MF_POPUP, (nuint)set, "Settings");
        AppendMenuW(menu, MF_SEPARATOR, 0, null);
        AppendMenuW(menu, MF_STRING, (nuint)Cmd.Quit, "Quit Pengu");

        SetForegroundWindow(owner);   // required so the menu closes when clicking elsewhere
        uint cmd = TrackPopupMenuEx(menu, TPM_RIGHTBUTTON | TPM_RETURNCMD | TPM_NONOTIFY | TPM_BOTTOMALIGN, x, y, owner, 0);
        PostMessageW(owner, 0, 0, 0);  // WM_NULL: documented workaround for the menu focus quirk
        DestroyMenu(menu);             // also destroys the submenus
        return cmd;
    }

    public void Dispose()
    {
        if (added) { var d = Data(); Shell_NotifyIconW(NIM_DELETE, ref d); added = false; }
        if (icon != 0) { DestroyIcon(icon); icon = 0; }
    }

    /// <summary>Renders the penguin (front stage view) into a small icon with the real renderer.</summary>
    public static nint MakeIcon(PenguinRenderer r, int size = 32)
    {
        var scene = r.Scene;
        var saved = new Dictionary<string, NodePose>(scene.Pose);
        bool shadow = scene.Shadow; float eye = scene.EyeOpen, happy = scene.HappyEyes;
        scene.Pose.Clear(); scene.Shadow = false; scene.EyeOpen = 1; scene.HappyEyes = 0;
        try
        {
            using var t = new OffscreenTarget(r.Device, size, size);
            var cam = PenguinCamera.Stage(0, 1, distance: 6.6f, fov: 30);
            t.Clear();
            r.Encode(t.Rtv, t.Dsv, size, size, cam.ViewProj, cam.Eye);
            var bgra = t.ReadBgra();
            for (int i = 0; i < bgra.Length; i += 4)   // icons want straight alpha
            {
                int a = bgra[i + 3];
                if (a == 0) continue;
                bgra[i] = (byte)Math.Min(255, bgra[i] * 255 / a);
                bgra[i + 1] = (byte)Math.Min(255, bgra[i + 1] * 255 / a);
                bgra[i + 2] = (byte)Math.Min(255, bgra[i + 2] * 255 / a);
            }
            nint color = CreateBitmap(size, size, 1, 32, bgra);
            nint mask = CreateBitmap(size, size, 1, 1, new byte[(size + 15) / 16 * 2 * size]);
            var info = new ICONINFO { fIcon = true, hbmColor = color, hbmMask = mask };
            nint h = CreateIconIndirect(ref info);
            DeleteObject(color); DeleteObject(mask);
            return h;
        }
        finally
        {
            scene.Pose.Clear();
            foreach (var kv in saved) scene.Pose[kv.Key] = kv.Value;
            scene.Shadow = shadow; scene.EyeOpen = eye; scene.HappyEyes = happy;
        }
    }
}
