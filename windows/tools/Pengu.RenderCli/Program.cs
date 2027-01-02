// Offscreen renders of the penguin to PNG.
//   dotnet run -c Release -- [--state rest|idle|walk|happy] [--t 0.0] [--view pet|front|threeQuarter|side|back]
//                            [--size 600x720] [--shells auto|1|0.5] [--warp] [--out ..\..\out] [--all]
// --all renders the standard set (rest, idle, walk, happy x pet, front, threeQuarter, side, back).
// --reactions / --outfits: phase 5 checks, see Phase5Renders.cs. --couple: couple mode checks, see CoupleRenders.cs.
using System.Diagnostics;
using Pengu.Core;
using Pengu.Render;

if (Phase5Renders.TryRun(args, out int phase5Code)) return phase5Code;   // PHASE 5: --reactions / --outfits (Phase5Renders.cs)
if (CoupleRenders.TryRun(args, out int coupleCode)) return coupleCode;   // --couple (CoupleRenders.cs)
if (Phase8Renders.TryRun(args, out int phase8Code)) return phase8Code;   // PHASE 8: --effects (Phase8Renders.cs)

string state = "rest", view = "pet", outDir = "", shellsArg = "auto";
double t = 0;
int w = 600, h = 720;
bool warp = false, all = false;
for (int i = 0; i < args.Length; i++)
{
    switch (args[i])
    {
        case "--state": state = args[++i]; break;
        case "--t": t = double.Parse(args[++i], System.Globalization.CultureInfo.InvariantCulture); break;
        case "--view": view = args[++i]; break;
        case "--size": var p = args[++i].Split('x'); w = int.Parse(p[0]); h = int.Parse(p[1]); break;
        case "--shells": shellsArg = args[++i]; break;
        case "--warp": warp = true; break;
        case "--out": outDir = args[++i]; break;
        case "--all": all = true; break;
        default: Console.Error.WriteLine($"unknown argument {args[i]}"); return 2;
    }
}

string assets = FindAssets();
if (outDir == "") outDir = Path.Combine(FindRepoRoot(), "windows", "out", "renders");
Directory.CreateDirectory(outDir);

var (device, desc) = GpuDevice.Create(warp);
Console.WriteLine($"device: {desc}");
var sw = Stopwatch.StartNew();
using var renderer = new PenguinRenderer(device, assets);
Console.WriteLine($"renderer ready in {sw.ElapsedMilliseconds} ms (assets {assets})");
using var target = new OffscreenTarget(device, w, h);
Console.WriteLine($"target {w}x{h}, MSAA x{target.Samples}");

var jobs = new List<(string state, string view, double t)>();
if (all)
{
    foreach (var s in new[] { "rest", "idle", "walk", "happy" })
        foreach (var v in new[] { "pet", "front", "threeQuarter", "side", "back" })
            jobs.Add((s, v, s == "happy" ? 0.22 : s == "walk" ? 0.1 : t));
}
else jobs.Add((state, view, t));

var rest = renderer.Scene.MakeRest();
foreach (var (js, jv, jt) in jobs)
{
    var scene = renderer.Scene;
    scene.Pose.Clear();
    scene.EyeOpen = 1; scene.HappyEyes = 0;
    if (js != "rest")
    {
        var st = js switch { "idle" => PenguinAnimationState.Idle, "walk" => PenguinAnimationState.Walk, "happy" => PenguinAnimationState.Happy,
            _ => throw new ArgumentException($"unknown state {js}") };
        var pose = PenguinPoses.Pose(st, jt);
        scene.ApplyRig(PenguinRigTransforms.Make(pose, 1, rest), pose);
    }
    scene.ShellScale = shellsArg == "auto"
        ? PenguinScene.RecommendedShellScale(jv == "pet" ? h * 180 / 240 : h)
        : float.Parse(shellsArg, System.Globalization.CultureInfo.InvariantCulture);
    float aspect = (float)w / h;
    var cam = jv switch
    {
        "pet" => PenguinCamera.Pet(aspect),
        "front" => PenguinCamera.Stage(0, aspect),
        "threeQuarter" => PenguinCamera.Stage(-30, aspect),
        "side" => PenguinCamera.Stage(90, aspect),
        "back" => PenguinCamera.Stage(180, aspect),
        _ => throw new ArgumentException($"unknown view {jv}"),
    };
    target.Clear();
    var t0 = Stopwatch.GetTimestamp();
    renderer.Encode(target.Rtv, target.Dsv, w, h, cam.ViewProj, cam.Eye);
    var bgra = target.ReadBgra();
    double ms = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
    string name = $"{js}_{jv}_t{jt.ToString("0.00", System.Globalization.CultureInfo.InvariantCulture)}";
    File.WriteAllBytes(Path.Combine(outDir, name + ".png"), Png.Encode(w, h, ImageOps.PremulBgraToRgba(bgra)));
    File.WriteAllBytes(Path.Combine(outDir, name + "_onwhite.png"), Png.Encode(w, h, ImageOps.OverBackground(bgra, 240, 240, 240)));
    int covered = 0;
    for (int i = 3; i < bgra.Length; i += 4) if (bgra[i] > 127) covered++;
    Console.WriteLine($"{name}: {renderer.LastDrawCalls} draws, {renderer.LastTriangles} triangles, shells x{scene.ShellScale:0.00}, " +
                      $"coverage {100.0 * covered / (w * h):0.0} %, {ms:0.0} ms (incl. readback)");
}
Console.WriteLine($"wrote {jobs.Count * 2} PNGs to {outDir}");
device.Dispose();
return 0;

static string FindRepoRoot()
{
    var d = new DirectoryInfo(AppContext.BaseDirectory);
    while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
    return d?.FullName ?? throw new DirectoryNotFoundException("repo root with Resources/penguin not found above " + AppContext.BaseDirectory);
}

static string FindAssets() => Path.Combine(FindRepoRoot(), "Resources", "penguin");
