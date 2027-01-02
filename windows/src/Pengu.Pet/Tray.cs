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

    public enum Cmd : uint { OpenPanel = 3, ToggleVisible = 1, ToggleSleep = 2, Chat = 4 /* PHASE 4 */, Recap = 60 /* PHASE 6 */, CheckUpdates = 70 /* PHASE 7 */, Couple = 80, CoupleOneScreen = 81, VisitNow = 82, ThrowNow = 83, Quit = 999 }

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
    public static uint ShowMenu(nint owner, int x, int y, PetController pet, Settings settings, bool paired)
    {
        // Same order as the Mac status menu (items for later phases are added with them).
        nint menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, (nuint)Cmd.OpenPanel, "Open Pengu Panel..." + Phase6.MenuKey(Pengu.Core.Shortcuts.ShortcutAction.OpenPanel));   // PHASE 6: shortcut text
        AppendMenuW(menu, MF_SEPARATOR, 0, null);
        AppendMenuW(menu, MF_STRING, (nuint)Cmd.ToggleVisible, (pet.IsVisible ? "Hide Pengu" : "Show Pengu") + Phase6.MenuKey(Pengu.Core.Shortcuts.ShortcutAction.ToggleVisible));   // PHASE 6: shortcut text
        AppendMenuW(menu, MF_STRING | (pet.IsVisible ? 0 : MF_GRAYED), (nuint)Cmd.ToggleSleep, pet.IsSleeping ? "Wake Pengu" : "Put Pengu to Sleep");
        AppendMenuW(menu, MF_SEPARATOR, 0, null);
        AppendMenuW(menu, MF_STRING | (settings.Couple.Enabled ? MF_CHECKED : 0), (nuint)Cmd.Couple, "Couple Mode");
        AppendMenuW(menu, MF_STRING | (settings.Couple.SingleScreen ? MF_CHECKED : 0) | (settings.Couple.Enabled ? 0 : MF_GRAYED), (nuint)Cmd.CoupleOneScreen, "Couple Mode on One Screen");
        uint together = MF_STRING | (paired && pet.IsVisible ? 0 : MF_GRAYED);
        AppendMenuW(menu, together, (nuint)Cmd.VisitNow, "Visit Now");
        AppendMenuW(menu, together, (nuint)Cmd.ThrowNow, "Throw Something!");
        AppendMenuW(menu, MF_SEPARATOR, 0, null);
        // Mac order: Chat with Pengu..., Today's Recap (each hidden when its feature is off), Check for Updates..., then a
        // separator before Quit.
        if (ChatCard.Enabled) AppendMenuW(menu, MF_STRING, (nuint)Cmd.Chat, "Chat with Pengu..." + Phase6.MenuKey(Pengu.Core.Shortcuts.ShortcutAction.OpenChat));   // PHASE 4 (+ PHASE 6 shortcut text)
        if (settings.Recap.Enabled) AppendMenuW(menu, MF_STRING, (nuint)Cmd.Recap, "Today's Recap");   // PHASE 6
        AppendMenuW(menu, MF_STRING, (nuint)Cmd.CheckUpdates, "Check for Updates...");   // PHASE 7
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
