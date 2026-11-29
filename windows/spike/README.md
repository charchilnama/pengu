# Pengu Windows spike (one day)

STATUS: UNVERIFIED. Nothing here was compiled or run: it was written on macOS, where `dotnet` is not installed (`which dotnet` found nothing) and nothing was installed. Expect a few compile fixes on the first `dotnet build` (typos in P/Invoke signatures are the likeliest). Treat every behaviour claim below as "intended", not "observed".

## What it is

A 200x240 DIP window, borderless, transparent, always on top, that shows a placeholder orange/black penguin blob (palette #2D2D34 / #F8F8F8 / #FFA726). It is click-through everywhere except over the body ellipse, can be dragged by the body, and prints fps and CPU % to one console line.

Deliberate choices (least risk for an untested first run):
- Plain Win32 through hand-written P/Invoke on `net8.0`. No NuGet packages, no WinUI 3, no Vortice, no CsWin32 (so nothing to restore and nothing that can fail to resolve).
- Layered window + `UpdateLayeredWindow` from a CPU-rasterised premultiplied BGRA bitmap. This is NOT the final technique (the real app uses a D3D11 swap chain on a DirectComposition visual, see `docs/WINDOWS_DESIGN.md` section 4). It answers: does a transparent topmost window, click-through toggling, dragging and per-monitor DPI behave on your machine, and what does a 30 fps update cost. A GPU/DComp variant is phase 1.
- Click-through: a 30 Hz timer reads the cursor and toggles `WS_EX_TRANSPARENT` depending on the body ellipse (same idea as the Mac `PetController.tick`). `WM_NCHITTEST`/`HTTRANSPARENT` is not used because it only passes clicks to windows of the same thread (documented Win32 behaviour, from memory: verify if you care).

Layout:
```
windows/spike/src/Pengu.Core/    pure logic (PetGeometry body ellipse, Ease): no Windows API
windows/spike/src/Pengu.Spike/   Program.cs (window, drag, hit toggle, raster, stats), Native.cs (P/Invoke), app.manifest (PerMonitorV2)
```

## Build and run on Windows (10 1809+ or 11)

1. Install the .NET 10 SDK (the project targets `net10.0`, the current LTS; it was retargeted from `net8.0` on 2026-11-29 because .NET 8 support ended on 2026-11-10):
   `winget install Microsoft.DotNet.SDK.10` (or download from dot.net). No Visual Studio is needed; the `dotnet` CLI is enough. (VS 2022 with the ".NET desktop development" workload also works: open the folder or the csproj.)
2. In PowerShell:
   ```powershell
   cd windows\spike\src\Pengu.Spike
   dotnet build -c Release
   dotnet run -c Release
   # options: dotnet run -c Release -- --fps 60      (timer rate)
   #          dotnet run -c Release -- --nobob       (no animation: redraws only on drag / DPI change, to see the idle cost)
   ```
3. The window appears at the bottom right of the primary work area. Quit: right-click the body, or Ctrl+C in the console.

If `dotnet build` fails, send me the first 10 error lines.

## What to check (please report each as OK / not OK / notes)

Transparency
- [ ] Only the penguin is visible: no black or white rectangle, no frame, soft anti-aliased edge, faint shadow under the feet.
- [ ] Over a white window and over a dark window the edge looks clean (no dark halo = premultiplied alpha is right).
- [ ] No taskbar button and no Alt+Tab entry (it is a tool window).

Always on top / focus
- [ ] It stays above a maximised normal window. Does it stay above a fullscreen video or game? (Expected: not above exclusive fullscreen; note what you see.)
- [ ] Clicking or dragging it never takes keyboard focus from the app you were typing in.
- [ ] After pressing Win+D and back it is still there.

Click-through
- [ ] Clicking in the empty part of the 200x240 area (corners, above the head) reaches the window behind it.
- [ ] Clicking on the body does NOT reach the window behind; dragging the body moves the pet smoothly with no lag or jump at the start.
- [ ] The console shows `over-body True` when the cursor is on the body and `False` off it.
- [ ] Any flicker of the cursor or missed clicks right at the body edge? (30 Hz toggle: a click in the first ~33 ms after entering the body might pass through. Note it.)

DPI and monitors
- [ ] At 100 %, 125 %, 150 % display scaling the penguin is the same physical size relative to the scaling and not blurry (console shows `dpi 96/120/144`).
- [ ] Drag between two monitors with different scaling: the window resizes on crossing (the console dpi value changes). Any flash or wrong size?
- [ ] With the taskbar at the bottom, the start position is above it. (Drag clamping to the work area is NOT implemented in the spike.)

Performance
- [ ] Task Manager: Pengu.Spike CPU while idle-animating at 30 fps (console `cpu` is % of ALL cores: multiply by core count for the Task Manager per-core figure). Target for the real app: under 5 % of one core idle, like the Mac Release build (about 4-5 %).
- [ ] Same with `--nobob` (should be about 0 %).
- [ ] fps in the console is about 30 (the Windows timer resolution may give 30 to 32; 64 if you ask for 60: note the numbers).
- [ ] While dragging: smooth, console fps stays near 30.

Please also note: Windows version/build, GPU, monitor setup, whether HDR or "night light" is on.

## Known limits of the spike
- No D3D, no GLB, no fur. No tray icon, no hotkeys, no hook pipe.
- No taskbar/work-area clamping, no walking, no multi-monitor roaming, no fullscreen detection.
- Right-click quits (a stand-in for the tray menu).
- `Pengu.Core` has two tiny classes only (body ellipse and the `Ease` helpers). The body ellipse values were computed by hand from the Swift camera constants (see the comment in `PetGeometry.cs`), not exported from Swift.
