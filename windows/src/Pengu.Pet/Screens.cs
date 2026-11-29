using Pengu.Core;
using static Pengu.Pet.NativeShell;

namespace Pengu.Pet;

/// <summary>A monitor in the controller's Mac-like space: points (DIPs at the pet's DPI), origin at the primary
/// monitor's top-left x, y UP (y = -pixelY / scale). Frame = whole monitor, Visible = work area (taskbar excluded).</summary>
public sealed record Screen(nint Handle, RectD Frame, RectD Visible, bool Primary);

internal static class Screens
{
    /// <summary>Points per pixel conversion uses one DPI scale (the pet window's). Mixed-DPI setups are approximate
    /// (not testable on the development laptop, which has one panel).</summary>
    public static List<Screen> All(double scale)
    {
        var list = new List<Screen>();
        EnumDisplayMonitors(0, 0, (nint h, nint dc, ref Native.RECT r, nint data) =>
        {
            var mi = new MONITORINFO { cbSize = System.Runtime.InteropServices.Marshal.SizeOf<MONITORINFO>() };
            if (GetMonitorInfoW(h, ref mi))
                list.Add(new Screen(h, ToRect(mi.rcMonitor, scale), ToRect(mi.rcWork, scale), (mi.dwFlags & MONITORINFOF_PRIMARY) != 0));
            return true;
        }, 0);
        return list;
    }

    public static RectD ToRect(Native.RECT r, double s) =>
        new(r.Left / s, -r.Bottom / s, (r.Right - r.Left) / s, (r.Bottom - r.Top) / s);

    public static PointD FromPixels(int x, int y, double s) => new(x / s, -y / s);

    public static bool Contains(RectD r, PointD p) => p.X >= r.MinX && p.X < r.MaxX && p.Y >= r.MinY && p.Y < r.MaxY;
}
