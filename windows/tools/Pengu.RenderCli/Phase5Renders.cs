// Phase 5 offscreen checks: reaction frames (the real PenguinBrain playing each clip, sprites included) and every
// 3D outfit from several views. Writes single PNGs plus one contact sheet per set (on a light grey background).
//   --reactions [--fractions 0.25,0.5,0.75]   every clip at those fractions of its duration, pet view
//   --outfits                                  every item alone + one combined outfit, pet / threeQuarter / side / back
//   --thumbs                                   the 9 wardrobe tile pictures (3D, OutfitThumbnail)
//   --atlas                                    the sprite atlas as the renderer gets it (raw + on a checker)
// Common: --size 400x480 --warp --out <dir>
using System.Globalization;
using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;
using Pengu.Render;

static class Phase5Renders
{
    public static bool TryRun(string[] args, out int code)
    {
        code = 0;
        bool reactions = args.Contains("--reactions"), outfits = args.Contains("--outfits"), atlas = args.Contains("--atlas"), thumbs = args.Contains("--thumbs");
        if (!reactions && !outfits && !atlas && !thumbs) return false;
        int w = 400, h = 480;
        bool warp = false;
        string outDir = "";
        double[] fractions = [0.25, 0.5, 0.75];
        for (int i = 0; i < args.Length; i++)
        {
            switch (args[i])
            {
                case "--size": var p = args[++i].Split('x'); w = int.Parse(p[0]); h = int.Parse(p[1]); break;
                case "--warp": warp = true; break;
                case "--out": outDir = args[++i]; break;
                case "--fractions": fractions = args[++i].Split(',').Select(s => double.Parse(s, CultureInfo.InvariantCulture)).ToArray(); break;
            }
        }
        string root = RepoRoot();
        if (outDir == "") outDir = Path.Combine(root, "windows", "out", "renders", "phase5");
        Directory.CreateDirectory(outDir);
        var (device, desc) = GpuDevice.Create(warp);
        Console.WriteLine($"device: {desc}");
        using (var renderer = new PenguinRenderer(device, Path.Combine(root, "Resources", "penguin")))
        using (var target = new OffscreenTarget(device, w, h))
        {
            Console.WriteLine($"sprite atlas: {renderer.Sprites.AtlasSource}");
            if (atlas)
            {
                var (px, from) = SpriteAtlasFile.Load(device, Path.Combine(root, "Resources", "sprites"));
                px ??= SpritePass.PlaceholderAtlas(renderer.Sprites.Layout);
                int aw = SpriteAtlasLayout.WidthPx, ah = SpriteAtlasLayout.HeightPx;
                var grey = new byte[px.Length];
                for (int i = 0; i < px.Length; i += 4)
                {
                    int a = px[i + 3], bg = ((i / 4 % aw / 128) + (i / 4 / aw / 128)) % 2 == 0 ? 205 : 235;   // checker per cell
                    for (int c = 0; c < 3; c++) grey[i + c] = (byte)Math.Min(255, px[i + c] + bg * (255 - a) / 255);
                    grey[i + 3] = 255;
                }
                File.WriteAllBytes(Path.Combine(outDir, "atlas_raw.png"), Png.Encode(aw, ah, px));
                File.WriteAllBytes(Path.Combine(outDir, "atlas_on_grey.png"), Png.Encode(aw, ah, grey));
                Console.WriteLine($"atlas ({from}) written to {outDir}");
            }
            if (thumbs)
            {
                using var tt = new OffscreenTarget(device, OutfitThumbnail.Width, OutfitThumbnail.Height);
                int tw = OutfitThumbnail.Width, th = OutfitThumbnail.Height, n = OutfitMeshes.Ids.Count();
                var sheetPx = new byte[tw * n * th * 4];
                for (int k = 0; k < n; k++)
                {
                    var bgra = OutfitThumbnail.Render(renderer, tt, OutfitMeshes.Ids.ElementAt(k));
                    var rgba = ImageOps.OverBackground(bgra, 250, 250, 250);
                    for (int y = 0; y < th; y++) Array.Copy(rgba, y * tw * 4, sheetPx, (y * tw * n + k * tw) * 4, tw * 4);
                }
                File.WriteAllBytes(Path.Combine(outDir, "sheet_thumbs.png"), Png.Encode(tw * n, th, sheetPx));
                Console.WriteLine($"thumbnails written to {outDir}");
            }
            if (reactions) RenderReactions(renderer, target, w, h, fractions, outDir);
            if (outfits) RenderOutfits(renderer, target, w, h, outDir);
        }
        device.Dispose();
        return true;
    }

    static (byte[] Bgra, string Line) Shot(PenguinRenderer r, OffscreenTarget target, int w, int h, (Mat4 ViewProj, System.Numerics.Vector3 Eye) cam)
    {
        target.Clear();
        r.Encode(target.Rtv, target.Dsv, w, h, cam.ViewProj, cam.Eye);
        var bgra = target.ReadBgra();
        return (bgra, $"{r.LastDrawCalls} draws, {r.LastTriangles} tris");
    }

    static void RenderReactions(PenguinRenderer r, OffscreenTarget target, int w, int h, double[] fractions, string outDir)
    {
        var scene = r.Scene;
        scene.ShellScale = PenguinScene.RecommendedShellScale(h * 180 / 240);
        var sheet = new List<byte[]>();
        foreach (var clip in ReactionCatalog.Shared.All)
        {
            foreach (var f in fractions)
            {
                // a fresh brain per frame: play the clip and step it at 60 Hz up to f * duration
                scene.Pose.Clear(); scene.Sprites.Clear();
                var prefs = new PetPrefs();
                var brain = new PenguinBrain(scene, () => prefs, catalog: ReactionCatalog.Shared, random: BrainMath.MakeBrainRng(7));
                brain.WallClock = () => 1000; brain.LocalHour = () => 12;
                var m = new PetMotion();
                brain.Update(m, 1.0 / 60);
                brain.Handle(new PetEvent.React(clip.Name));
                int frames = (int)Math.Round(f * clip.Duration * 60);
                for (int k = 0; k < frames; k++) brain.Update(m, 1.0 / 60);
                var (bgra, line) = Shot(r, target, w, h, PenguinCamera.Pet((float)w / h));
                string name = $"react_{clip.Name}_{f.ToString("0.00", CultureInfo.InvariantCulture)}";
                var onGrey = ImageOps.OverBackground(bgra, 240, 240, 240);
                File.WriteAllBytes(Path.Combine(outDir, name + ".png"), Png.Encode(w, h, onGrey));
                sheet.Add(onGrey);
                Console.WriteLine($"{name}: {scene.Sprites.Count} sprites ({scene.Sprites.Count(s => !s.Front)} behind), {line}");
            }
        }
        WriteSheet(Path.Combine(outDir, "sheet_reactions.png"), sheet, w, h, fractions.Length);
    }

    static void RenderOutfits(PenguinRenderer r, OffscreenTarget target, int w, int h, string outDir)
    {
        var scene = r.Scene;
        var rest = scene.MakeRest();
        var pose = PenguinPoses.Pose(PenguinAnimationState.Idle, 0.6);
        string[] views = ["pet", "threeQuarter", "side", "back"];
        var sets = OutfitMeshes.Ids.Select(id => (name: id, ids: new[] { id })).ToList();
        sets.Add(("combo", new[] { "partyhat", "roundglasses", "scarf", "backpack" }));
        sets.Add(("combo2", new[] { "headphones", "sunglasses", "bowtie" }));
        var sheet = new List<byte[]>();
        foreach (var (name, ids) in sets)
        {
            foreach (var v in views)
            {
                scene.Pose.Clear(); scene.Sprites.Clear();
                scene.EyeOpen = 1; scene.HappyEyes = 0;
                scene.ApplyRig(PenguinRigTransforms.Make(pose, 1, rest), pose);
                scene.Outfit.Clear();
                foreach (var id in ids) scene.Outfit.Add(new OutfitWear(id, 1));
                scene.OutfitMotion = OutfitSwayState.Default;
                float aspect = (float)w / h;
                var cam = v switch
                {
                    "pet" => PenguinCamera.Pet(aspect),
                    "threeQuarter" => PenguinCamera.Stage(-30, aspect),
                    "side" => PenguinCamera.Stage(90, aspect),
                    _ => PenguinCamera.Stage(180, aspect),
                };
                scene.ShellScale = PenguinScene.RecommendedShellScale(v == "pet" ? h * 180 / 240 : h);
                var (bgra, line) = Shot(r, target, w, h, cam);
                var onGrey = ImageOps.OverBackground(bgra, 240, 240, 240);
                File.WriteAllBytes(Path.Combine(outDir, $"outfit_{name}_{v}.png"), Png.Encode(w, h, onGrey));
                sheet.Add(onGrey);
                Console.WriteLine($"outfit_{name}_{v}: outfit {r.Outfits.LastDrawCalls} draws / {r.Outfits.LastTriangles} tris; total {line}");
            }
        }
        scene.Outfit.Clear();
        WriteSheet(Path.Combine(outDir, "sheet_outfits.png"), sheet, w, h, views.Length);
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
