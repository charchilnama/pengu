using System.Runtime.InteropServices;
using System.Runtime.InteropServices.Marshalling;
using Pengu.Core;
using static Pengu.Pet.Native;

namespace Pengu.Pet;

/// <summary>
/// Dropping files or folders onto Pengu attaches their paths to the chat box (text only; contents are never read).
/// Port of Sources/Pengu/Chat/FileDropController.swift, Windows design approved by the user on 2026-11-29:
/// the pet window is an OLE drop target. It is click-through except over the body, so a drag from Explorer finds it only
/// over the body; once a file drag has entered (and chat is on) <see cref="Armed"/> is set, and the pet controller keeps
/// the window hit-testable over the pet's whole rectangle + <see cref="ArmMargin"/> (Mac: the pet window frame + 12 pt)
/// until the drag leaves or drops. Non-file drags are refused and never arm. While a file is over the drop area a dashed
/// accent outline (Mac: DropOverlayView, inset 6, radius 18, 10 % fill) is drawn in a small click-through layered popup.
/// All callbacks run on the pet thread (the one that called RegisterDragDrop; its loop pumps the OLE messages).
/// Known limit: for up to one pet frame after the cursor leaves the area the window can still take the drop; it is then
/// refused (no effect) instead of reaching the window behind.
/// </summary>
internal static partial class FileDrop
{
    public const double ArmMargin = 12;

    /// <summary>A file drag is over Pengu (pet thread).</summary>
    public static volatile bool Armed;

    static PetController? pet;
    static DropTarget? target;
    static StrategyBasedComWrappers? wrappers;
    static Outline? outline;

    /// <summary>Pet thread, once: registers the pet window as a drop target.</summary>
    public static void Attach(nint petHwnd, PetController controller)
    {
        pet = controller;
        int hr = OleInitialize(0);
        if (hr < 0) { Console.Error.WriteLine($"\nfile drop: OleInitialize failed 0x{hr:X8}"); return; }
        target = new DropTarget();
        wrappers = new StrategyBasedComWrappers();
        nint unk = wrappers.GetOrCreateComInterfaceForObject(target, CreateComInterfaceFlags.None);
        Guid iid = typeof(IDropTarget).GUID;
        hr = Marshal.QueryInterface(unk, in iid, out nint pTarget);
        if (hr >= 0)
        {
            hr = RegisterDragDrop(petHwnd, pTarget);   // keeps its own reference
            Marshal.Release(pTarget);
        }
        Marshal.Release(unk);
        Console.WriteLine(hr >= 0 ? "\nfile drop: ready (drop files on Pengu to attach them to the chat)" : $"\nfile drop: RegisterDragDrop failed 0x{hr:X8}");
    }

    // ---- drop target logic (pet thread) ----

    const uint DROPEFFECT_NONE = 0, DROPEFFECT_COPY = 1;

    static uint Over()
    {
        bool inArea = Armed && pet != null && pet.InDropArea();
        if (inArea) (outline ??= new Outline()).Show(pet!.PixelRect());
        else outline?.Hide();
        return inArea ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    }

    static void Disarm()
    {
        Armed = false;
        outline?.Hide();
    }

    [GeneratedComClass]
    internal sealed partial class DropTarget : IDropTarget
    {
        // Exceptions would be turned into an HRESULT by the COM wrapper without a trace: log them.
        static int Guard(string what, Func<int> body)
        {
            try { return body(); }
            catch (Exception e) { Console.Error.WriteLine($"\nfile drop: {what} failed: {e}"); Disarm(); return 0; }
        }

        public int DragEnter(nint dataObject, uint keyState, POINTL pt, ref uint effect)
        {
            Console.WriteLine("\nfile drop: drag entered");
            uint fx = DROPEFFECT_NONE;
            int hr = Guard("DragEnter", () =>
            {
                bool files = HasFiles(dataObject);
                Armed = ChatCard.Enabled && files;
                fx = Over();
                Console.WriteLine($"\nfile drop: files {(files ? "yes" : "no")}, chat {(ChatCard.Enabled ? "on" : "off")}, over the drop area {(fx == DROPEFFECT_COPY ? "yes" : "no")}");
                return 0;
            });
            effect = fx;
            return hr;
        }

        public int DragOver(uint keyState, POINTL pt, ref uint effect)
        {
            uint fx = DROPEFFECT_NONE;
            int hr = Guard("DragOver", () => { fx = Over(); return 0; });
            effect = fx;
            return hr;
        }

        public int DragLeave()
        {
            if (Armed) Console.WriteLine("\nfile drop: drag left");
            Disarm();
            return 0;
        }

        public int Drop(nint dataObject, uint keyState, POINTL pt, ref uint effect)
        {
            Console.WriteLine("\nfile drop: drop");
            uint fx = DROPEFFECT_NONE;
            int hr = Guard("Drop", () => { fx = DoDrop(dataObject); return 0; });
            effect = fx;
            return hr;
        }

        static uint DoDrop(nint dataObject)
        {
            bool ok = Over() == DROPEFFECT_COPY;
            Disarm();
            var paths = ok ? Files(dataObject) : [];
            if (paths.Count > 0 && ChatCard.Enabled)
            {
                Console.WriteLine($"\nfile drop: {paths.Count} path(s) added to the chat");
                ChatCard.AddDroppedPaths(paths);
                pet?.PlayReaction("love");
            }
            else Console.WriteLine($"\nfile drop: nothing added (over the area {(ok ? "yes" : "no")}, {paths.Count} path(s))");
            return paths.Count > 0 ? DROPEFFECT_COPY : DROPEFFECT_NONE;
        }
    }

    // ---- IDataObject (only GetData and QueryGetData, called through the vtable) ----

    const ushort CF_HDROP = 15;
    const uint DVASPECT_CONTENT = 1, TYMED_HGLOBAL = 1;

    [StructLayout(LayoutKind.Sequential)]
    struct FORMATETC { public ushort cfFormat; public nint ptd; public uint dwAspect; public int lindex; public uint tymed; }

    [StructLayout(LayoutKind.Sequential)]
    struct STGMEDIUM { public uint tymed; public nint handle; public nint pUnkForRelease; }

    static FORMATETC Hdrop() => new() { cfFormat = CF_HDROP, dwAspect = DVASPECT_CONTENT, lindex = -1, tymed = TYMED_HGLOBAL };

    static unsafe bool HasFiles(nint dataObject)
    {
        if (dataObject == 0) return false;
        var vtbl = *(nint**)dataObject;
        var fe = Hdrop();
        return ((delegate* unmanaged[Stdcall]<nint, FORMATETC*, int>)vtbl[5])(dataObject, &fe) == 0;   // QueryGetData
    }

    static unsafe List<string> Files(nint dataObject)
    {
        var list = new List<string>();
        if (dataObject == 0) return list;
        var vtbl = *(nint**)dataObject;
        var fe = Hdrop();
        STGMEDIUM stg;
        if (((delegate* unmanaged[Stdcall]<nint, FORMATETC*, STGMEDIUM*, int>)vtbl[3])(dataObject, &fe, &stg) != 0) return list;   // GetData
        try
        {
            if (stg.tymed != TYMED_HGLOBAL || stg.handle == 0) return list;
            uint n = DragQueryFileW(stg.handle, 0xFFFFFFFF, null, 0);
            for (uint i = 0; i < n; i++)
            {
                uint len = DragQueryFileW(stg.handle, i, null, 0);
                var buf = new char[len + 1];
                fixed (char* p = buf) DragQueryFileW(stg.handle, i, p, len + 1);
                var s = new string(buf, 0, (int)len);
                if (s.Length > 0) list.Add(s);
            }
        }
        finally { ReleaseStgMedium(&stg); }
        return list;
    }

    // ---- the outline popup ----

    /// <summary>A click-through, non-activating layered popup over the pet's rectangle with the dashed outline.</summary>
    sealed class Outline
    {
        const string ClassName = "PenguDropOutline";
        readonly nint hwnd;
        int w, h;
        bool visible;

        public Outline()
        {
            nint inst = GetModuleHandleW(null);
            var wc = new WNDCLASSEXW
            {
                cbSize = (uint)Marshal.SizeOf<WNDCLASSEXW>(), hInstance = inst, lpszClassName = ClassName,
                lpfnWndProc = NativeLibrary.GetExport(NativeLibrary.Load("user32.dll"), "DefWindowProcW"),
            };
            RegisterClassExW(ref wc);
            hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_TOPMOST,
                                   ClassName, "Pengu drop", WS_POPUP, 0, 0, 1, 1, 0, 0, inst, 0);
        }

        public void Show((int Left, int Top, int Width, int Height) r)
        {
            if (hwnd == 0 || r.Width <= 0 || r.Height <= 0) return;
            if (r.Width != w || r.Height != h || !visible) { w = r.Width; h = r.Height; Paint(r.Left, r.Top); }
            SetWindowPos(hwnd, HWND_TOPMOST, r.Left, r.Top, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE | 0x40 /* SWP_SHOWWINDOW */);
            visible = true;
        }

        public void Hide()
        {
            if (!visible) return;
            visible = false;
            ShowWindow(hwnd, 0);
        }

        unsafe void Paint(int left, int top)
        {
            var px = DropOutline.Render(w, h, GetDpiForWindow(hwnd) / 96.0, AccentColor());
            nint screen = GetDC(0), mem = CreateCompatibleDC(screen);
            var bi = new BITMAPINFOHEADER { biSize = (uint)sizeof(BITMAPINFOHEADER), biWidth = w, biHeight = -h, biPlanes = 1, biBitCount = 32 };
            nint bmp = CreateDIBSection(screen, ref bi, 0, out nint bits, 0, 0);
            if (bmp != 0)
            {
                Marshal.Copy(px, 0, bits, px.Length);
                nint old = SelectObject(mem, bmp);
                var pos = new POINT { X = left, Y = top };
                var size = new SIZE { cx = w, cy = h };
                var src = new POINT();
                var blend = new BLENDFUNCTION { BlendOp = 0, SourceConstantAlpha = 255, AlphaFormat = 1 /* AC_SRC_ALPHA */ };
                UpdateLayeredWindow(hwnd, screen, ref pos, ref size, mem, ref src, 0, ref blend, 2 /* ULW_ALPHA */);
                SelectObject(mem, old);
                NativeShell.DeleteObject(bmp);
            }
            DeleteDC(mem);
            ReleaseDC(0, screen);
        }

        static (byte R, byte G, byte B) AccentColor()
        {
            try
            {
                var c = new Windows.UI.ViewManagement.UISettings().GetColorValue(Windows.UI.ViewManagement.UIColorType.Accent);
                return (c.R, c.G, c.B);
            }
            catch { return (0, 120, 212); }
        }
    }

    // ---- native ----

    [StructLayout(LayoutKind.Sequential)] public struct POINTL { public int x, y; }
    [StructLayout(LayoutKind.Sequential)] struct SIZE { public int cx, cy; }
    [StructLayout(LayoutKind.Sequential)] struct BLENDFUNCTION { public byte BlendOp, BlendFlags, SourceConstantAlpha, AlphaFormat; }
    [StructLayout(LayoutKind.Sequential)]
    struct BITMAPINFOHEADER
    {
        public uint biSize; public int biWidth, biHeight; public ushort biPlanes, biBitCount;
        public uint biCompression, biSizeImage; public int biXPelsPerMeter, biYPelsPerMeter; public uint biClrUsed, biClrImportant;
    }

    [DllImport("ole32.dll")] static extern int OleInitialize(nint reserved);
    [DllImport("ole32.dll")] static extern int RegisterDragDrop(nint hwnd, nint dropTarget);
    [DllImport("ole32.dll")] static extern unsafe void ReleaseStgMedium(STGMEDIUM* medium);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern unsafe uint DragQueryFileW(nint hDrop, uint index, char* file, uint size);
    [DllImport("user32.dll")] static extern nint GetDC(nint hwnd);
    [DllImport("user32.dll")] static extern int ReleaseDC(nint hwnd, nint dc);
    [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(nint hwnd, nint dst, ref POINT pos, ref SIZE size, nint src, ref POINT srcPos, uint key, ref BLENDFUNCTION blend, uint flags);
    [DllImport("gdi32.dll")] static extern nint CreateCompatibleDC(nint dc);
    [DllImport("gdi32.dll")] static extern bool DeleteDC(nint dc);
    [DllImport("gdi32.dll")] static extern nint SelectObject(nint dc, nint obj);
    [DllImport("gdi32.dll")] static extern nint CreateDIBSection(nint dc, ref BITMAPINFOHEADER bmi, uint usage, out nint bits, nint section, uint offset);
}

/// <summary>OLE IDropTarget (oleidl.h), implemented through the SDK's COM source generator (no built-in COM interop).</summary>
[GeneratedComInterface]
[Guid("00000122-0000-0000-C000-000000000046")]
internal partial interface IDropTarget
{
    [PreserveSig] int DragEnter(nint dataObject, uint keyState, FileDrop.POINTL pt, ref uint effect);
    [PreserveSig] int DragOver(uint keyState, FileDrop.POINTL pt, ref uint effect);
    [PreserveSig] int DragLeave();
    [PreserveSig] int Drop(nint dataObject, uint keyState, FileDrop.POINTL pt, ref uint effect);
}
