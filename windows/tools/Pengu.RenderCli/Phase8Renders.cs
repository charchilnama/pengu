// Phase 8 offscreen checks: the fall and drag / throw scene previews played by the real PenguinBrain through the
// EffectsHost, drawn with the Direct2D layers (behind + front) exactly like the pet window. Writes single PNGs plus a
// contact sheet (on a light grey background).
//   --effects [--times 0.25,0.5,0.75]   fractions of each scene's length (drag / throw: of 4 s)
// Common: --size 400x480 --warp --out <dir>
using System.Globalization;
using Pengu.Core;
using Pengu.Core.Effects;
using Pengu.Core.Reactions;
using Pengu.Render;

static class Phase8Renders
{
    static readonly string[] Names =
        ["fall.cool", "fall.plane", "fall.hat", "fall.cape", "fall.small", "drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling"];

    public static bool TryRun(string[] args, out int code)
    {
        code = 0;
        if (!args.Contains("--effects")) return false;
        int w = 400, h = 480;
        bool warp = false;
        string outDir = "";
        double[] fractions = [0.25, 0.5, 0.75];
        for (int i = 0; i < args.Length; i++)
            switch (args[i])
            {
                case "--size": var p = args[++i].Split('x'); w = int.Parse(p[0]); h = int.Parse(p[1]); break;
                case "--warp": warp = true; break;
                case "--out": outDir = args[++i]; break;
                case "--times": fractions = args[++i].Split(',').Select(s => double.Parse(s, CultureInfo.InvariantCulture)).ToArray(); break;
            }
        string root = RepoRoot();
        if (outDir == "") outDir = Path.Combine(root, "windows", "out", "renders", "phase8");
        Directory.CreateDirectory(outDir);
        var (device, desc) = GpuDevice.Create(warp);
        Console.WriteLine($"device: {desc}");
        using var renderer = new PenguinRenderer(device, Path.Combine(root, "Resources", "penguin"));
        using var target = new OffscreenTarget(device, w, h);
        using var layers = new EffectsLayers(device);
        var scene = renderer.Scene;
        scene.ShellScale = PenguinScene.RecommendedShellScale(h * 180 / 240);
        var sheet = new List<byte[]>();
        foreach (var name in Names)
        {
            foreach (var f in fractions)
            {
                scene.Pose.Clear(); scene.Sprites.Clear();
                var prefs = new PetPrefs();
                var host = new EffectsHost();
                var brain = new PenguinBrain(scene, () => prefs, catalog: ReactionCatalog.Shared, effects: host, random: BrainMath.MakeBrainRng(7));
                brain.WallClock = () => 1000; brain.LocalHour = () => 12;
                var m = new PetMotion();
                brain.Update(m, 1.0 / 60);
                brain.Handle(new PetEvent.React(name));
                double length = host.Scene is { } s0 && !name.StartsWith("drag.") && !name.StartsWith("throw.") ? s0.Duration : 4;
                int frames = (int)Math.Round(f * length * 60);
                for (int k = 0; k < frames && host.IsActive; k++) brain.Update(m, 1.0 / 60);
                var cam = PenguinCamera.Pet((float)w / h);
                target.Clear();
                byte[] bgra;
                if (host.IsActive)
                {
                    layers.DrawBehind(w, h, c => host.Draw(c, w, OverlayLayer.Behind));
                    renderer.Encode(target.Rtv, target.Dsv, w, h, cam.ViewProj, cam.Eye, layers.CompositeBehind);
                    bgra = target.ReadBgra(img => layers.DrawFront(img, c => host.Draw(c, w, OverlayLayer.Front)));
                }
                else
                {
                    renderer.Encode(target.Rtv, target.Dsv, w, h, cam.ViewProj, cam.Eye);
                    bgra = target.ReadBgra();
                }
                string file = $"fx_{name.Replace('.', '_')}_{f.ToString("0.00", CultureInfo.InvariantCulture)}";
                var onGrey = ImageOps.OverBackground(bgra, 240, 240, 240);
                File.WriteAllBytes(Path.Combine(outDir, file + ".png"), Png.Encode(w, h, onGrey));
                sheet.Add(onGrey);
                Console.WriteLine($"{file}: scene {(host.IsActive ? host.Scene?.Id ?? "?" : "ended")}, t {host.Scene?.T:0.00}");
            }
        }
        WriteSheet(Path.Combine(outDir, "sheet_effects.png"), sheet, w, h, fractions.Length);
        return true;
    }

    /// <summary>Grid of RGBA images, each halved (2x2 box filter), <paramref name="cols"/> per row.</summary>
    static void WriteSheet(string path, List<byte[]> imgs, int w, int h, int cols)
    {
        int tw = w / 2, th = h / 2, rows = (imgs.Count + cols - 1) / cols;
        int W = tw * cols, H = th * rows;
        var o = new byte[W * H * 4];
        for (int n = 0; n < imgs.Count; n++)
        {
            int ox = n % cols * tw, oy = n / cols * th;
            var src = imgs[n];
            for (int y = 0; y < th; y++)
                for (int x = 0; x < tw; x++)
                    for (int c = 0; c < 4; c++)
                    {
                        int s = 0;
                        for (int dy = 0; dy < 2; dy++) for (int dx = 0; dx < 2; dx++) s += src[((2 * y + dy) * w + 2 * x + dx) * 4 + c];
                        o[((oy + y) * W + ox + x) * 4 + c] = (byte)(s / 4);
                    }
        }
        File.WriteAllBytes(path, Png.Encode(W, H, o));
        Console.WriteLine($"sheet: {path} ({cols} x {rows})");
    }

    static string RepoRoot()
    {
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
        return d?.FullName ?? throw new DirectoryNotFoundException("repo root not found");
    }
}
