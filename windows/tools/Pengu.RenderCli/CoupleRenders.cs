// Couple mode offscreen checks (no GPU needed with --warp). Writes PNGs on light grey plus contact sheets:
//   her / him: pink fur + hair bow, and black + bow tie, pet view and three-quarter
//   each face channel at 1.0 on both, close up
//   every sprite kind after popText (the couple kinds), eight per frame around the penguin
//   --couple [--size 400x480] [--warp] [--out <dir>]
using System.Numerics;
using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;
using Pengu.Render;

static class CoupleRenders
{
    public static bool TryRun(string[] args, out int code)
    {
        code = 0;
        if (!args.Contains("--couple")) return false;
        int w = 400, h = 480;
        bool warp = false;
        string outDir = "";
        for (int i = 0; i < args.Length; i++)
        {
            switch (args[i])
            {
                case "--size": var p = args[++i].Split('x'); w = int.Parse(p[0]); h = int.Parse(p[1]); break;
                case "--warp": warp = true; break;
                case "--out": outDir = args[++i]; break;
            }
        }
        var d = new DirectoryInfo(AppContext.BaseDirectory);
        while (d != null && !Directory.Exists(Path.Combine(d.FullName, "Resources", "penguin"))) d = d.Parent;
        string root = d?.FullName ?? throw new DirectoryNotFoundException("repo root not found");
        if (outDir == "") outDir = Path.Combine(root, "windows", "out", "render", "couple");
        Directory.CreateDirectory(outDir);

        var (device, desc) = GpuDevice.Create(warp);
        Console.WriteLine($"device: {desc}");
        using (var r = new PenguinRenderer(device, Path.Combine(root, "Resources", "penguin")))
        using (var target = new OffscreenTarget(device, w, h))
        {
            var scene = r.Scene;
            var rest = scene.MakeRest();
            var pose = PenguinPoses.Pose(PenguinAnimationState.Idle, 0.6);
            float aspect = (float)w / h;
            var pet = PenguinCamera.Pet(aspect);
            var threeQuarter = PenguinCamera.Stage(-30, aspect);
            // head close-up for the face channels
            var closeEye = new Vector3(0, 2.05f, 6.5f);
            var close = (ViewProj: Mat4.Perspective(28, aspect, 0.1f, 100) * Mat4.LookAt(closeEye, new Vector3(0, 1.75f, 0)), Eye: closeEye);

            void Reset(bool her)
            {
                scene.Pose.Clear(); scene.Sprites.Clear(); scene.Outfit.Clear();
                scene.ApplyRig(PenguinRigTransforms.Make(pose, 1, rest), pose);
                scene.EyeOpen = 1; scene.HappyEyes = 0; scene.Face = default; scene.FaceClock = 0.3;
                scene.FurPink = her ? 1 : 0;
                scene.Outfit.Add(new OutfitWear(her ? "hairbow" : "bowtie", 1));
                scene.OutfitMotion = OutfitSwayState.Default;
            }

            byte[] Shot(string name, (Mat4 ViewProj, Vector3 Eye) cam)
            {
                scene.ShellScale = PenguinScene.RecommendedShellScale(h);
                target.Clear();
                r.Encode(target.Rtv, target.Dsv, w, h, cam.ViewProj, cam.Eye);
                var onGrey = ImageOps.OverBackground(target.ReadBgra(), 240, 240, 240);
                File.WriteAllBytes(Path.Combine(outDir, name + ".png"), Png.Encode(w, h, onGrey));
                Console.WriteLine($"couple/{name}: {r.LastDrawCalls} draws, {r.LastTriangles} tris");
                return onGrey;
            }

            var looks = new List<byte[]>();
            foreach (var her in new[] { true, false })
                foreach (var (view, cam) in new[] { ("pet", pet), ("threeQuarter", threeQuarter) })
                {
                    Reset(her);
                    looks.Add(Shot($"{(her ? "her" : "him")}_{view}", cam));
                }
            Sheet(Path.Combine(outDir, "sheet_looks.png"), looks, w, h, 2);

            (string Name, FaceState Face)[] faces =
            [
                ("normal", default), ("brows_angry", new() { BrowL = 1, BrowR = 1 }), ("brows_sad", new() { BrowL = -1, BrowR = -1 }),
                ("brow_lift", new() { BrowLift = 1 }), ("squeeze", new() { Squeeze = 1 }), ("line_eyes", new() { LineEyes = 1 }),
                ("tongue", new() { Tongue = 1 }), ("tear", new() { Tear = 1 }), ("blush", new() { Blush = 1 }), ("lid_droop", new() { LidDroop = 1 }),
            ];
            var faceSheet = new List<byte[]>();
            foreach (var (name, face) in faces)
                foreach (var her in new[] { true, false })
                {
                    Reset(her);
                    scene.Face = face;
                    if (face.Squeeze > 0 || face.LineEyes > 0) scene.EyeOpen = 0;
                    if (face.Tongue > 0 && scene.Pose.TryGetValue("beak_lower", out var bk))
                        scene.Pose["beak_lower"] = bk with { Rotation = bk.Rotation + new Vector3(0.35f, 0, 0) };
                    faceSheet.Add(Shot($"face_{name}_{(her ? "her" : "him")}", close));
                }
            Sheet(Path.Combine(outDir, "sheet_faces.png"), faceSheet, w, h, 2);

            var kinds = Enum.GetValues<SpriteKind>().Where(k => k > SpriteKind.PopText).ToArray();
            var spriteSheet = new List<byte[]>();
            for (int n = 0; n * 8 < kinds.Length; n++)
            {
                Reset(n % 2 == 0);
                int i = 0;
                foreach (var k in kinds.Skip(n * 8).Take(8))
                {
                    // two columns of four, beside the penguin, in list order
                    scene.Sprites.Add(new ReactionSprite(k) { Anchor = SpriteAnchor.World, X = i % 2 == 0 ? -1.45 : 1.45, Y = 3.5 - i / 2 * 0.95, Z = 0.4, Size = 0.75 });
                    i++;
                }
                Console.WriteLine($"couple/sprites_{n:00}: {string.Join(", ", kinds.Skip(n * 8).Take(8).Select(SpriteAtlasLayout.Name))}");
                spriteSheet.Add(Shot($"sprites_{n:00}", pet));
            }
            Sheet(Path.Combine(outDir, "sheet_sprites.png"), spriteSheet, w, h, 4);
        }
        device.Dispose();
        return true;
    }

    /// <summary>Full size grid of RGBA images.</summary>
    static void Sheet(string path, List<byte[]> imgs, int w, int h, int cols)
    {
        int rows = (imgs.Count + cols - 1) / cols, W = w * cols, H = h * rows;
        var o = new byte[W * H * 4];
        for (int n = 0; n < imgs.Count; n++)
            for (int y = 0; y < h; y++)
                Array.Copy(imgs[n], y * w * 4, o, ((n / cols * h + y) * W + n % cols * w) * 4, w * 4);
        File.WriteAllBytes(path, Png.Encode(W, H, o));
    }
}
