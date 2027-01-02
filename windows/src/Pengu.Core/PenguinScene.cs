using System.Numerics;
using System.Runtime.InteropServices;
using System.Text.Json;

namespace Pengu.Core;

// The GPU-independent half of Sources/Pengu/Render/PenguinRenderer.swift: node matrices, eyes, fur parameters and the
// ordered draw list with its uniforms. The D3D11 renderer (Pengu.Render) only uploads and draws what this produces,
// so everything here can be unit-tested without a GPU.

/// <summary>Per-frame uniforms. Layout must match FrameCB in Penguin.hlsl (and Frame in PenguinShaders.metal).</summary>
[StructLayout(LayoutKind.Sequential)]
public struct FrameU
{
    public Mat4 ViewProj;
    public Vector4 CamPos;
    public Vector4 KeyDir, KeyCol, FillDir, FillCol, RimDir, RimCol, BackDir, BackCol;
    public Vector4 HemiSky, HemiGround;
    public Vector4 EnvAmbient;
    public Vector4 Misc;
}

/// <summary>Per-draw uniforms. Layout must match DrawCB in Penguin.hlsl (and Draw in PenguinShaders.metal): 400 bytes.</summary>
[StructLayout(LayoutKind.Sequential)]
public struct DrawU
{
    public Mat4 Model, NormalMat, HeadMatrix;
    public Vector4 HeadRange, BaseColor;
    public float FurLength, Inset, ShellCount, Gravity;
    public float Comb, SeatGravity, SeatFloor, Clump;
    public Vector4 SeatY, CombDir;
    public float StrandScale, RootShade, TipLift, TipGrey;
    public float Specular, Roughness, FlowAlign, FragLenCut;
    public float PartDark, BareLift, IvoryScale, IvoryWarm;
    public int IsShell, HasMaps, HasMap, UseVColor;
    public int Kind;
    public float Clearcoat, Pad1;         // Pad1: eye-patch fur (0 open ... 1 closed), body shells only
    public float FurPink, Blush;          // FurPink: 1 = the "her" pink (Swift pad2); Blush: cheek blush 0...1
    public float Pad2, Pad3, Pad4;        // keeps TintCol on a 16 byte boundary, as HLSL / Metal pack it
    public Vector4 TintCol;               // pink fur tint: linear rgb, brightness floor

    public static DrawU Default() => new()
    {
        Model = Mat4.Identity, NormalMat = Mat4.Identity, HeadMatrix = Mat4.Identity,
        HeadRange = new(1, 0, 0, 0), BaseColor = Vector4.One,
        ShellCount = 1, SeatGravity = 1, SeatFloor = -1000,
        SeatY = new(0, 0.01f, 0, 0), CombDir = new(0, -1, 0, 0),
        StrandScale = 1, RootShade = 1, Specular = 1, Roughness = 1, FlowAlign = 1,
        BareLift = 1, IvoryScale = 1, Kind = 1, TintCol = PenguinScene.HerTint,
    };
}

/// <summary>Contact shadow uniforms (ShadowCB): viewProj, geom (cx, cz, rx, rz), params (x: alpha).</summary>
[StructLayout(LayoutKind.Sequential)]
public struct ShadowU
{
    public Mat4 ViewProj;
    public Vector4 Geom;
    public Vector4 Params;
}

/// <summary>Local transform override for a rig node (three.js semantics: T * R(XYZ) * S).</summary>
public record struct NodePose(Vector3 Position, Vector3 Rotation, Vector3 Scale);

/// <summary>One draw in submission order. Mesh &lt; 0 = a generated mesh (<see cref="PenguinScene.ArcMesh"/> and the face meshes).</summary>
public readonly record struct DrawItem(int Mesh, DrawU U, int Instances, int AlbedoImage);

public sealed class FurPart
{
    public int Shells = 16;
    public float StrandScale = 1, Gravity = 0, Comb = 0, Clump = 0;
    public Vector3? CombDir;
}

/// <summary>Values read from Resources/penguin/params.json, with the Mac defaults for missing keys.</summary>
public sealed class FurParams
{
    public float Length = 0.07f, Inset = 0, FlowAlign = 1, SeatGravity = 1, SeatFloor = -1000, FragLenCut = 0,
        PartDark = 0.3f, BareLift = 1, IvoryScale = 1, IvoryWarm = 0;
    public Vector2? SeatY;
    public float RootShade = 0.6f, TipLift = 0, TipGrey = 0, Specular = 1, Roughness = 0.9f;
    public Dictionary<string, FurPart> Parts { get; } = [];

    public static FurParams Load(string path) => Parse(File.ReadAllText(path));

    public static FurParams Parse(string json)
    {
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;
        var p = new FurParams();
        var fur = root.GetProperty("fur");
        var ls = root.GetProperty("lighting_style");
        static float D(JsonElement o, string k, float def) => o.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.Number ? (float)v.GetDouble() : def;
        p.Length = D(fur, "length", 0.07f); p.Inset = D(fur, "inset", 0); p.FlowAlign = D(fur, "flowAlign", 1);
        p.SeatGravity = D(fur, "seat_gravity", 1); p.SeatFloor = D(fur, "seat_floor", -1000); p.FragLenCut = D(fur, "frag_len_cut", 0);
        p.PartDark = D(fur, "part_dark", 0.3f); p.BareLift = D(fur, "bare_lift", 1); p.IvoryScale = D(fur, "ivory_scale", 1);
        p.IvoryWarm = D(fur, "ivory_warm", 0);
        if (fur.TryGetProperty("seat_y", out var sy)) p.SeatY = new((float)sy[0].GetDouble(), (float)sy[1].GetDouble());
        p.RootShade = D(ls, "rootShade", 0.6f); p.TipLift = D(ls, "tipLift", 0); p.TipGrey = D(ls, "tipGrey", 0);
        p.Specular = D(ls, "specular", 1); p.Roughness = D(ls, "roughness", 0.9f);
        foreach (var name in new[] { "body", "flipper", "tail" })
        {
            if (!fur.TryGetProperty(name, out var pc) || pc.ValueKind != JsonValueKind.Object) continue;
            var part = new FurPart
            {
                Shells = (int)D(pc, "shells", 16), StrandScale = D(pc, "strandScale", 1), Gravity = D(pc, "gravity", 0),
                Comb = D(pc, "comb", 0), Clump = D(pc, "clump", 0),
            };
            if (pc.TryGetProperty("comb_dir", out var cd))
                part.CombDir = Vector3.Normalize(new((float)cd[0].GetDouble(), (float)cd[1].GetDouble(), (float)cd[2].GetDouble()));
            p.Parts[name] = part;
        }
        return p;
    }
}

public static class PenguinCamera
{
    // Pet window camera (Mac: PetGeometry): slightly above, looking at the body centre.
    public static readonly Vector3 PetTarget = new(0, 2.09f, 0);
    public const float PetDistance = 9.867f, PetElevation = 0.45f, PetFovY = 30;
    public const float PetAspect = 200f / 240f;

    public static (Mat4 ViewProj, Vector3 Eye) Pet(float aspect = PetAspect)
    {
        var eye = new Vector3(PetTarget.X, PetTarget.Y + PetElevation, PetTarget.Z + PetDistance);
        var proj = Mat4.Perspective(PetFovY, aspect, 0.1f, 100);
        return (proj * Mat4.LookAt(eye, PetTarget), eye);
    }

    /// <summary>Stage presets (Mac: PenguinView): front 0, threeQuarter -30, side 90, back 180 degrees.</summary>
    public static (Mat4 ViewProj, Vector3 Eye) Stage(float degrees, float aspect, float distance = 8.8f, float? fov = null)
    {
        var target = new Vector3(0, 1.22f, 0);
        float a = degrees * MathF.PI / 180;
        var eye = new Vector3(target.X + MathF.Sin(a) * distance, target.Y + 0.55f, target.Z + MathF.Cos(a) * distance);
        var proj = Mat4.Perspective(fov ?? (aspect < 0.8f ? 44 : 30), aspect, 0.1f, 100);
        return (proj * Mat4.LookAt(eye, target), eye);
    }
}

public sealed partial class PenguinScene   // PHASE 5: partial (outfit state + pass helpers in PenguinScene.Outfit.cs)
{
    public static readonly Vector3 NeckPivot = new(0, 1.35f, 0);
    public static readonly Vector2 NeckRange = new(1.2f, 1.5f);
    public const float FlipperRest = 0.6f;

    public Glb Glb { get; }
    public FurParams Fur { get; }

    readonly Dictionary<int, int> parent = [];
    readonly Dictionary<string, int> nodeIndex = [];
    readonly record struct EyeSide(Vector3 Centre, int[] Nodes);
    readonly List<EyeSide> eyeSides = [];
    readonly Dictionary<int, Mat4> eyeRestMatrix = [];
    readonly HashSet<int> eyeNodeSet = [];
    readonly int? headIndex;

    /// <summary>Happy "^ ^" arc mesh: three's TorusGeometry(0.09, 0.024, 10, 32, PI), 12 floats per vertex.</summary>
    public float[] ArcVertices { get; }
    public uint[] ArcIndices { get; }

    // ---- inputs (same names and meaning as the Mac renderer) ----
    public Dictionary<string, NodePose> Pose { get; } = [];
    public bool Bend = true, Mask = false, Shadow = true;
    public float EnvAmbient = 1.5f, EnvSpec = 0.45f;
    public float EyeOpen = 1, HappyEyes = 0;
    public Vector2 Gaze = Vector2.Zero;
    public float ShellScale = 1;
    public float RootYawOffset = 0;
    /// <summary>Props and particles around the penguin this frame (set by the brain; drawn by the sprite pass, phase 5).</summary>
    public List<ReactionSprite> Sprites { get; } = [];

    public PenguinScene(Glb glb, FurParams fur)
    {
        Glb = glb;
        Fur = fur;
        for (int i = 0; i < glb.Nodes.Count; i++)
        {
            foreach (var c in glb.Nodes[i].Children) parent[c] = i;
            nodeIndex.TryAdd(glb.Nodes[i].Name, i);
        }
        headIndex = nodeIndex.TryGetValue("head", out var h) ? h : null;
        SetupEyes();
        (ArcVertices, ArcIndices) = MakeArc();
        SetupFace();
    }

    public int? NodeIndex(string name) => nodeIndex.TryGetValue(name, out var i) ? i : null;

    Mat4 RestLocal(int i)
    {
        var n = Glb.Nodes[i];
        return Mat4.Translation(n.Translation) * Mat4.FromQuaternion(n.Rotation) * Mat4.Scaling(n.Scale);
    }

    void SetupEyes()
    {
        if (headIndex is not int head) return;
        foreach (var side in new[] { "L", "R" })
        {
            if (!nodeIndex.TryGetValue($"eye_{side}", out var ei) || Glb.Nodes[ei].Mesh is not int mi) continue;
            Mat4 HeadSpace(int i)
            {
                var m = RestLocal(i);
                int c = i;
                while (parent.TryGetValue(c, out var p) && p != head) { m = RestLocal(p) * m; c = p; }
                return m;
            }
            var em = HeadSpace(ei);
            var lo = new Vector3(float.PositiveInfinity);
            var hi = new Vector3(float.NegativeInfinity);
            var v = Glb.Meshes[mi].Vertices;
            for (int k = 0; k < v.Length; k += 12)
            {
                var p = new Vector3(v[k], v[k + 1], v[k + 2]);
                lo = Vector3.Min(lo, p); hi = Vector3.Max(hi, p);
            }
            var c4 = em * new Vector4((lo + hi) * 0.5f, 1);
            var nodes = new List<int> { ei };
            foreach (var n in new[] { $"hl_main_{side}", $"hl_small_{side}" })
                if (nodeIndex.TryGetValue(n, out var ni)) nodes.Add(ni);
            foreach (var i in nodes) { eyeRestMatrix[i] = HeadSpace(i); eyeNodeSet.Add(i); }
            eyeSides.Add(new EyeSide(new(c4.X, c4.Y, c4.Z), nodes.ToArray()));
        }
    }

    static (float[], uint[]) MakeArc()
    {
        const float R = 0.09f, r = 0.024f, arc = MathF.PI;
        const int rs = 10, ts = 32;
        var verts = new List<float>();
        var idx = new List<uint>();
        for (int j = 0; j <= rs; j++)
            for (int i = 0; i <= ts; i++)
            {
                float u = (float)i / ts * arc, vv = (float)j / rs * 2 * MathF.PI;
                var p = new Vector3((R + r * MathF.Cos(vv)) * MathF.Cos(u), (R + r * MathF.Cos(vv)) * MathF.Sin(u), r * MathF.Sin(vv));
                var n = Vector3.Normalize(p - new Vector3(R * MathF.Cos(u), R * MathF.Sin(u), 0));
                verts.AddRange([p.X, p.Y, p.Z, n.X, n.Y, n.Z, (float)i / ts, (float)j / rs, 1, 1, 1, 1]);
            }
        for (int j = 1; j <= rs; j++)
            for (int i = 1; i <= ts; i++)
            {
                uint a = (uint)((ts + 1) * j + i - 1), b = (uint)((ts + 1) * (j - 1) + i - 1);
                uint c = (uint)((ts + 1) * (j - 1) + i), d = (uint)((ts + 1) * j + i);
                idx.AddRange([a, b, d, b, c, d]);
            }
        return (verts.ToArray(), idx.ToArray());
    }

    /// <summary>Fur shell count at the current ShellScale (min 6, never above the authored count).</summary>
    public int ScaledShells(int n) => ShellScale >= 1 ? n : Math.Min(n, Math.Max(6, (int)MathF.Round(n * ShellScale, MidpointRounding.AwayFromZero)));

    /// <summary>Smallest shell scale visually indistinguishable from 1.0 at this render height (Mac: recommendedShellScale).</summary>
    public static float RecommendedShellScale(int pixelHeight)
    {
        float px = pixelHeight;
        if (px >= 600) return 1;
        if (px <= 240) return 0.5f;
        return 0.5f + 0.5f * (px - 240) / 360;
    }

    Mat4 LocalMatrix(int i)
    {
        var n = Glb.Nodes[i];
        var rest = Mat4.Translation(n.Translation) * Mat4.FromQuaternion(n.Rotation) * Mat4.Scaling(n.Scale);
        if (!Pose.TryGetValue(n.Name, out var p)) return rest;
        if (n.Name is "flipper_L" or "flipper_R")
        {
            float side = n.Name == "flipper_L" ? 1 : -1;
            return Mat4.Translation(p.Position) * Mat4.EulerXYZ(p.Rotation) * Mat4.Scaling(p.Scale) * Mat4.EulerXYZ(new(0, 0, -side * FlipperRest));
        }
        if (RootYawOffset != 0 && n.Name == "root")
        {
            var r = p.Rotation; r.Y += RootYawOffset;
            return Mat4.Translation(p.Position) * Mat4.EulerXYZ(r) * Mat4.Scaling(p.Scale);
        }
        return Mat4.Translation(p.Position) * Mat4.EulerXYZ(p.Rotation) * Mat4.Scaling(p.Scale);
    }

    public Mat4 WorldMatrix(int i)
    {
        var m = LocalMatrix(i);
        int c = i;
        while (parent.TryGetValue(c, out var p)) { m = LocalMatrix(p) * m; c = p; }
        return m;
    }

    /// <summary>Rest local transform of a node (GLB nodes carry translation only here).</summary>
    public NodePose? RestPose(string name)
    {
        if (!nodeIndex.TryGetValue(name, out var i)) return null;
        var n = Glb.Nodes[i];
        return new NodePose(n.Translation, Vector3.Zero, n.Scale);
    }

    public PenguinRest MakeRest()
    {
        NodeTransform T(string name) => RestPose(name) is NodePose p ? new(p.Position, p.Rotation, p.Scale) : NodeTransform.Default;
        return new PenguinRest
        {
            Root = T("root"), Body = T("body"), Head = T("head"), FlipperL = T("flipper_L"), FlipperR = T("flipper_R"),
            FootL = T("foot_L"), FootR = T("foot_R"), BeakLower = T("beak_lower"),
        };
    }

    /// <summary>Applies animator rig transforms the way the Mac brain does in its simplest form (no reactions):
    /// node poses, eye openness (blink, damped by happy eyes) and happy eyes.</summary>
    public void ApplyRig(PenguinRigTransforms tr, PenguinPose pose, double blinkOpen = 1)
    {
        static NodePose Np(NodeTransform x) => new(x.Position, x.Rotation, x.Scale);
        Pose["root"] = Np(tr.Root);
        Pose["body"] = Np(tr.Body);
        Pose["head"] = Np(tr.Head);
        Pose["flipper_L"] = Np(tr.FlipperL);
        Pose["flipper_R"] = Np(tr.FlipperR);
        Pose["foot_L"] = Np(tr.FootL);
        Pose["foot_R"] = Np(tr.FootR);
        Pose["beak_lower"] = Np(tr.BeakLower);
        float happy = (float)Math.Clamp(pose.HappyEyes, 0, 1);
        HappyEyes = happy;
        EyeOpen = (float)Math.Max(0, blinkOpen * (1 - happy));
    }

    public FrameU FrameUniforms(Mat4 viewProj, Vector3 camPos)
    {
        var f = new FrameU
        {
            ViewProj = viewProj,
            CamPos = new(camPos, 1),
            KeyDir = new(Vector3.Normalize(new(2.5f, 7, 6)), 0), KeyCol = ColorMath.LinearHex(0xfff6ec, 1.9f),
            FillDir = new(Vector3.Normalize(new(-5, 3, 5)), 0), FillCol = ColorMath.LinearHex(0xffffff, 0.6f),
            RimDir = new(Vector3.Normalize(new(-2, 4.5f, -6)), 0), RimCol = ColorMath.LinearHex(0xffffff, 1.3f),
            BackDir = new(Vector3.Normalize(new(1, 3, -6)), 0), BackCol = ColorMath.LinearHex(0xffffff, 0.9f),
            HemiSky = ColorMath.LinearHex(0xffffff, 0.8f), HemiGround = ColorMath.LinearHex(0xdcd8d2, 0.8f),
            EnvAmbient = new(EnvAmbient, EnvAmbient, EnvAmbient, EnvSpec),
            Misc = new(Mask ? 1 : 0, 0, 0, 0),
        };
        return f;
    }

    /// <summary>Contact shadow on y = 0 under the root, or null when there is no root / shadow is off.</summary>
    public ShadowU? ShadowUniforms(Mat4 viewProj)
    {
        if (!Shadow || NodeIndex("root") is not int ri) return null;
        var rp = WorldMatrix(ri).C3;
        float lift = MathF.Max(0, rp.Y);
        float k = 1 / (1 + lift * 0.8f);
        return new ShadowU
        {
            ViewProj = viewProj,
            Geom = new(rp.X, rp.Z + 0.05f, 0.95f * k, 0.6f * k),
            Params = new(0.22f / (1 + lift * 2.5f), 0, 0, 0),
        };
    }

    Vector3 GazeOffset(Vector3 c, float factor)
    {
        var g = new Vector2(Math.Clamp(Gaze.X, -1, 1), Math.Clamp(Gaze.Y, -1, 1));
        float dx = g.X * 0.025f * factor, dy = g.Y * 0.02f * factor;
        const float hc = 0.55f;
        float r2 = c.X * c.X + (c.Y - hc) * (c.Y - hc) + c.Z * c.Z;
        float x = c.X + dx, y = c.Y + dy - hc;
        float z2 = r2 - x * x - y * y;
        return new(dx, dy, z2 > 0 ? MathF.Sqrt(z2) - c.Z : 0);
    }

    static string? FurPartOf(string meshName) => meshName switch
    {
        "body_mesh" => "body",
        "flipper_L_mesh" or "flipper_R_mesh" => "flipper",
        "tail" => "tail",
        _ => null,
    };

    /// <summary>The ordered draw list for one frame: base meshes, fur shells (instanced), happy arcs, then the face parts.</summary>
    public List<DrawItem> BuildDraws()
    {
        var draws = new List<DrawItem>();
        var shellDraws = new List<DrawItem>();
        var headM = Mat4.Identity;
        if (headIndex is int hi) headM = LocalMatrix(hi) * Mat4.Translation(-NeckPivot);

        for (int ni = 0; ni < Glb.Nodes.Count; ni++)
        {
            var node = Glb.Nodes[ni];
            if (node.Mesh is not int mi) continue;
            var mesh = Glb.Meshes[mi];
            var mat = Glb.Materials[mesh.Material];
            var model = WorldMatrix(ni);
            if (eyeNodeSet.Contains(ni) && headIndex is int head && eyeRestMatrix.TryGetValue(ni, out var rest))
            {
                if (EyeOpen <= 0.02f) continue;
                var side = eyeSides.First(s => s.Nodes.Contains(ni));
                var c = side.Centre;
                bool isEye = ni == side.Nodes[0];
                var off = GazeOffset(c, isEye ? 1 : 0.6f);
                model = WorldMatrix(head) * Mat4.Translation(c) * Mat4.Translation(off + new Vector3(0, -0.03f * LidDroop, 0))
                    * Mat4.Scaling(new(1, EyeOpen * (1 - 0.5f * LidDroop), 1)) * Mat4.Translation(-c) * rest;
            }
            var u = DrawU.Default();
            u.Model = model;
            u.NormalMat = model.NormalMatrix();
            u.BaseColor = mat.BaseColor;
            u.Roughness = mat.Roughness;
            u.Clearcoat = mat.Clearcoat;
            u.FurPink = FurPink;
            u.Blush = Blush;
            u.TintCol = FurTint;
            int albedo = -1;
            if (mat.TextureImage is int img) { u.HasMap = 1; albedo = img; }
            u.Kind = mat.Name switch { "eye" => 2, "eye_highlight" => 3, _ => 1 };
            int shells = 0;
            if (FurPartOf(mesh.Name) is string part && Fur.Parts.TryGetValue(part, out var pc))
            {
                u.Kind = 0;
                u.FurLength = Fur.Length; u.Inset = Fur.Inset;
                shells = ScaledShells(pc.Shells);
                u.ShellCount = shells;
                u.StrandScale = pc.StrandScale; u.Gravity = pc.Gravity; u.Comb = pc.Comb; u.Clump = pc.Clump;
                u.RootShade = Fur.RootShade; u.TipLift = Fur.TipLift; u.TipGrey = Fur.TipGrey;
                u.Specular = Fur.Specular; u.Roughness = Fur.Roughness;
                u.FlowAlign = Fur.FlowAlign;
                if (pc.CombDir is Vector3 cd) u.CombDir = new(cd, 0);
                u.SeatGravity = Fur.SeatGravity;
                if (Fur.SeatY is Vector2 sy) u.SeatY = new(sy.X, sy.Y, 0, 0);
                u.SeatFloor = Fur.SeatFloor; u.FragLenCut = Fur.FragLenCut; u.PartDark = Fur.PartDark;
                u.BareLift = Fur.BareLift; u.IvoryScale = Fur.IvoryScale; u.IvoryWarm = Fur.IvoryWarm;
                u.HasMaps = part == "body" ? 1 : 0;
                if (part == "body")
                {
                    float c = 1 - Math.Clamp(EyeOpen, 0, 1);
                    float t = Math.Clamp((c - 0.4f) / 0.45f, 0, 1);
                    u.Pad1 = t * t * (3 - 2 * t);
                }
                u.UseVColor = mesh.HasColor ? 1 : 0;
                if (part == "body" && Bend) { u.HeadRange = new(NeckRange.X, NeckRange.Y, 0, 0); u.HeadMatrix = headM; }
                if (mat.TextureImage == null && mesh.Name != "tail") u.BaseColor = Vector4.One;
            }
            draws.Add(new DrawItem(mi, u, 0, albedo));
            if (shells > 0)
            {
                var su = u;
                su.IsShell = 1;
                shellDraws.Add(new DrawItem(mi, su, shells, su.HasMap != 0 ? albedo : -1));
            }
        }
        draws.AddRange(shellDraws);

        if (HappyEyes > 0.02f && headIndex is int hd && ArcIndices.Length > 0)
        {
            foreach (var side in eyeSides)
            {
                var u = DrawU.Default();
                var bc = ColorMath.LinearHex(0x1A1A1A); bc.W = 1;
                u.BaseColor = bc;
                u.Roughness = 0.5f; u.Kind = 1;
                u.Model = WorldMatrix(hd) * Mat4.Translation(side.Centre) * Mat4.Translation(new(0, -0.032f, 0.063f)) * Mat4.Scaling(new(HappyEyes));
                u.NormalMat = u.Model.NormalMatrix();
                draws.Add(new DrawItem(ArcMesh, u, 0, -1));
            }
        }
        AddFaceDraws(draws);
        return draws;
    }
}
