using System.Diagnostics;
using System.Runtime.InteropServices;
using Pengu.Core;
using static Pengu.Spike.Native;

namespace Pengu.Spike;

// Pengu Windows spike: a 200x240 DIP transparent, borderless, always-on-top window with a placeholder penguin blob.
// UNVERIFIED: written on macOS, never compiled or run. See windows/spike/README.md.
//
// Technique (deliberately the least risky, no NuGet packages): a layered window (WS_EX_LAYERED) updated with
// UpdateLayeredWindow from a CPU-rasterised premultiplied BGRA DIB. Click-through = WS_EX_TRANSPARENT toggled by a
// 30 Hz cursor poll against the body ellipse (same idea as the Mac PetController.tick). The real app replaces the CPU
// raster with a D3D11 swap chain on a DirectComposition visual (docs/WINDOWS_DESIGN.md section 4).
internal static class Program
{
    const string ClassName = "PenguSpikeWindow";
    static nint hwnd, memDc, dib, bits;
    static int pxW, pxH, dpi = 96;
    static double scale = 1;          // pixels per DIP
    static bool dragging, over, noBob;
    static POINT dragCursor; static POINT dragWin;
    static readonly Stopwatch clock = Stopwatch.StartNew();
    static int framesThisSecond;
    static bool dirty = true;
    static WndProc? proc;             // keep the delegate alive
    static int targetFps = 30;

    [STAThread]
    static int Main(string[] args)
    {
        noBob = args.Contains("--nobob");
        for (int i = 0; i < args.Length - 1; i++) if (args[i] == "--fps" && int.TryParse(args[i + 1], out var f)) targetFps = Math.Clamp(f, 1, 120);
        try { SetProcessDpiAwarenessContext(-4); } catch { /* manifest already set it */ }  // PER_MONITOR_AWARE_V2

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

        SystemParametersInfoW(SPI_GETWORKAREA, 0, out var work, 0);
        // Start at the bottom right of the primary work area (taskbar excluded). Size is fixed after the DPI is known.
        hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, ClassName, "Pengu spike",
            WS_POPUP, work.Right - 300, work.Bottom - 400, 200, 240, 0, 0, wc.hInstance, 0);
        if (hwnd == 0) { Console.Error.WriteLine("CreateWindowEx failed " + Marshal.GetLastWin32Error()); return 1; }

        dpi = (int)GetDpiForWindow(hwnd);
        ResizeSurface(work.Right - (int)(220 * dpi / 96.0), work.Bottom - (int)(240 * dpi / 96.0));
        ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        SetTimer(hwnd, 1, (uint)Math.Max(1, 1000 / targetFps), 0);
        SetTimer(hwnd, 2, 1000, 0);   // stats

        Console.WriteLine($"Pengu spike: dpi {dpi}, window {pxW}x{pxH} px. Drag the body; right-click the body to quit. --fps N, --nobob.");
        while (GetMessageW(out var msg, 0, 0, 0) > 0) { TranslateMessage(ref msg); DispatchMessageW(ref msg); }
        return 0;
    }

    /// <summary>(Re)creates the DIB for the current DPI and moves/sizes the window.</summary>
    static void ResizeSurface(int x, int y)
    {
        scale = dpi / 96.0;
        pxW = (int)Math.Round(PetGeometry.WindowWidth * scale);
        pxH = (int)Math.Round(PetGeometry.WindowHeight * scale);
        if (dib != 0) { DeleteObject(dib); dib = 0; }
        if (memDc == 0) { var sdc = GetDC(0); memDc = CreateCompatibleDC(sdc); ReleaseDC(0, sdc); }
        var bmi = new BITMAPINFO
        {
            bmiHeader = new BITMAPINFOHEADER
            {
                biSize = (uint)Marshal.SizeOf<BITMAPINFOHEADER>(), biWidth = pxW, biHeight = -pxH,  // top-down
                biPlanes = 1, biBitCount = 32, biCompression = 0,
            }
        };
        dib = CreateDIBSection(memDc, ref bmi, 0, out bits, 0, 0);
        SelectObject(memDc, dib);
        SetWindowPos(hwnd, HWND_TOPMOST, x, y, pxW, pxH, SWP_NOACTIVATE);
        dirty = true;
    }

    static nint WndProcImpl(nint h, uint msg, nint w, nint l)
    {
        switch (msg)
        {
            case WM_MOUSEACTIVATE: return 3; // MA_NOACTIVATE: never steal focus
            case WM_TIMER:
                if ((int)w == 1) Tick(); else PrintStats();
                return 0;
            case WM_LBUTTONDOWN:
                dragging = true; SetCapture(h);
                GetCursorPos(out dragCursor); GetWindowRect(h, out var r); dragWin = new POINT { X = r.Left, Y = r.Top };
                return 0;
            case WM_MOUSEMOVE:
                if (dragging)
                {
                    GetCursorPos(out var c);
                    SetWindowPos(h, HWND_TOPMOST, dragWin.X + c.X - dragCursor.X, dragWin.Y + c.Y - dragCursor.Y, 0, 0,
                        SWP_NOSIZE | SWP_NOACTIVATE);
                }
                return 0;
            case WM_LBUTTONUP:
            case WM_CAPTURECHANGED:
                dragging = false; ReleaseCapture(); return 0;
            case WM_RBUTTONUP: DestroyWindow(h); return 0;
            case WM_DPICHANGED:
            {
                // lParam = suggested new rect in physical pixels; the new DPI is in HIWORD(wParam).
                dpi = HiWord(w);
                var rc = Marshal.PtrToStructure<RECT>(l);
                ResizeSurface(rc.Left, rc.Top);
                return 0;
            }
            case WM_DESTROY: PostQuitMessage(0); return 0;
        }
        return DefWindowProcW(h, msg, w, l);
    }

    static void Tick()
    {
        // Click-through except over the body: toggle WS_EX_TRANSPARENT from the cursor position.
        GetCursorPos(out var c); GetWindowRect(hwnd, out var r);
        double dx = (c.X - r.Left) / scale, dy = (c.Y - r.Top) / scale;
        over = dragging || PetGeometry.IsOverBody(dx, dy);
        long ex = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
        bool isTransparent = (ex & WS_EX_TRANSPARENT) != 0;
        if (over == isTransparent) SetWindowLongPtr(hwnd, GWL_EXSTYLE, over ? (nint)(ex & ~WS_EX_TRANSPARENT) : (nint)(ex | WS_EX_TRANSPARENT));

        if (!noBob || dirty) { Render(clock.Elapsed.TotalSeconds); dirty = false; framesThisSecond++; }
    }

    // ---- CPU rasteriser: premultiplied BGRA ----
    static unsafe void Render(double t)
    {
        var px = (uint*)bits;
        new Span<uint>(px, pxW * pxH).Clear();
        double bob = noBob ? 0 : Math.Sin(t * 2 * Math.PI / 3.2) * 0.022;   // same breathing period as PenguinPoses.idle
        double cx = PetGeometry.BodyCx, cy = PetGeometry.BodyCy;
        double rx = PetGeometry.BodyRx, ry = PetGeometry.BodyRy * (1 + bob);
        double feetY = cy + PetGeometry.BodyRy;   // keep feet fixed, grow upward
        cy = feetY - ry;

        Ellipse(px, cx, feetY - 1, 34, 6, 0x000000, 0.25);                  // contact shadow
        Ellipse(px, cx - 20, feetY - 4, 15, 8, 0xFFA726, 1);                // feet
        Ellipse(px, cx + 20, feetY - 4, 15, 8, 0xFFA726, 1);
        Ellipse(px, cx, cy, rx, ry, 0x2D2D34, 1);                           // body #2D2D34
        Ellipse(px, cx - rx * 0.92, cy + 8, 9, 26, 0x2D2D34, 1);            // flippers
        Ellipse(px, cx + rx * 0.92, cy + 8, 9, 26, 0x2D2D34, 1);
        Ellipse(px, cx, cy + ry * 0.22, rx * 0.68, ry * 0.62, 0xF8F8F8, 1); // belly #F8F8F8
        double eyeY = cy - ry * 0.52;
        Ellipse(px, cx - 14, eyeY, 5, 6, 0x1A1A1A, 1);                      // eyes
        Ellipse(px, cx + 14, eyeY, 5, 6, 0x1A1A1A, 1);
        Ellipse(px, cx - 15.5, eyeY - 2, 1.6, 1.6, 0xFFFFFF, 1);
        Ellipse(px, cx + 12.5, eyeY - 2, 1.6, 1.6, 0xFFFFFF, 1);
        Ellipse(px, cx, eyeY + 12, 9, 5.5, 0xFFA726, 1);                    // beak

        var size = new SIZE { cx = pxW, cy = pxH };
        var src = new POINT();
        GetWindowRect(hwnd, out var r);
        var dst = new POINT { X = r.Left, Y = r.Top };
        var blend = new BLENDFUNCTION { BlendOp = AC_SRC_OVER, SourceConstantAlpha = 255, AlphaFormat = AC_SRC_ALPHA };
        UpdateLayeredWindow(hwnd, 0, ref dst, ref size, memDc, ref src, 0, ref blend, ULW_ALPHA);
    }

    /// <summary>Anti-aliased filled ellipse, centre/radii in DIPs (top-left origin), composited with "over".</summary>
    static unsafe void Ellipse(uint* px, double cxD, double cyD, double rxD, double ryD, uint rgb, double opacity)
    {
        double cx = cxD * scale, cy = cyD * scale, rx = rxD * scale, ry = ryD * scale;
        int x0 = Math.Max(0, (int)(cx - rx - 2)), x1 = Math.Min(pxW - 1, (int)(cx + rx + 2));
        int y0 = Math.Max(0, (int)(cy - ry - 2)), y1 = Math.Min(pxH - 1, (int)(cy + ry + 2));
        double minR = Math.Min(rx, ry);
        double sr = ((rgb >> 16) & 0xFF) / 255.0, sg = ((rgb >> 8) & 0xFF) / 255.0, sb = (rgb & 0xFF) / 255.0;
        for (int y = y0; y <= y1; y++)
            for (int x = x0; x <= x1; x++)
            {
                double ex = (x + 0.5 - cx) / rx, ey = (y + 0.5 - cy) / ry;
                double f = Math.Sqrt(ex * ex + ey * ey);               // 1 on the edge
                double cov = Math.Clamp((1 - f) * minR + 0.5, 0, 1) * opacity;
                if (cov <= 0) continue;
                uint d = px[y * pxW + x];
                double da = (d >> 24) / 255.0, dr = ((d >> 16) & 0xFF) / 255.0, dg = ((d >> 8) & 0xFF) / 255.0, db = (d & 0xFF) / 255.0;
                double inv = 1 - cov;                                    // premultiplied over
                uint a = (uint)Math.Round((cov + da * inv) * 255), rr = (uint)Math.Round((sr * cov + dr * inv) * 255);
                uint gg = (uint)Math.Round((sg * cov + dg * inv) * 255), bb = (uint)Math.Round((sb * cov + db * inv) * 255);
                px[y * pxW + x] = (a << 24) | (rr << 16) | (gg << 8) | bb;
            }
    }

    // ---- console readout ----
    static TimeSpan lastCpu = Process.GetCurrentProcess().TotalProcessorTime;
    static double lastWall;
    static void PrintStats()
    {
        var p = Process.GetCurrentProcess();
        double wall = clock.Elapsed.TotalSeconds, dw = Math.Max(0.001, wall - lastWall);
        double cpu = (p.TotalProcessorTime - lastCpu).TotalSeconds / dw / Environment.ProcessorCount * 100;
        lastCpu = p.TotalProcessorTime; lastWall = wall;
        Console.Write($"\rfps {framesThisSecond,3} | cpu {cpu,5:F1} % of {Environment.ProcessorCount} cores | dpi {dpi} | {pxW}x{pxH}px | over-body {over,-5} | dragging {dragging,-5}   ");
        framesThisSecond = 0;
    }
}
