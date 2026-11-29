using System.Buffers.Binary;
using System.Numerics;
using System.Text.Json;

namespace Pengu.Core;

/// <summary>Port of Sources/Pengu/Render/GLB.swift: minimal glTF 2.0 binary reader for the penguin model.</summary>
public sealed class GlbMesh
{
    public required string Name { get; init; }
    /// <summary>Interleaved pos3 normal3 uv2 color4 = 12 floats (48 bytes) per vertex.</summary>
    public required float[] Vertices { get; init; }
    public required uint[] Indices { get; init; }
    public int Material { get; init; }
    public bool HasUV { get; init; }
    public bool HasColor { get; init; }
}

public sealed class GlbMaterial
{
    public required string Name { get; init; }
    public Vector4 BaseColor { get; init; }
    public int? TextureImage { get; init; }
    public float Roughness { get; init; }
    public float Clearcoat { get; init; }
}

public sealed class GlbNode
{
    public required string Name { get; init; }
    public int? Mesh { get; init; }
    public int[] Children { get; init; } = [];
    public Vector3 Translation { get; init; } = Vector3.Zero;
    public Quaternion Rotation { get; init; } = Quaternion.Identity;
    public Vector3 Scale { get; init; } = Vector3.One;
}

public sealed class Glb
{
    public List<GlbMesh> Meshes { get; } = [];
    public List<GlbMaterial> Materials { get; } = [];
    public List<GlbNode> Nodes { get; } = [];
    public List<byte[]> Images { get; } = [];
    public int[] SceneRoots { get; private set; } = [];

    public static Glb Load(string path) => new(File.ReadAllBytes(path));

    public Glb(byte[] data)
    {
        if (BinaryPrimitives.ReadUInt32LittleEndian(data) != 0x46546C67) throw new InvalidDataException("not a glb");
        int jsonLen = (int)BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(12));
        using var doc = JsonDocument.Parse(data.AsMemory(20, jsonLen));
        var json = doc.RootElement;
        int binLen = (int)BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(20 + jsonLen));
        int binStart = 20 + jsonLen + 8;
        var bin = data.AsMemory(binStart, binLen);

        var views = json.GetProperty("bufferViews");
        var accessors = json.GetProperty("accessors");

        (ReadOnlyMemory<byte> data, int stride) ViewData(int vi)
        {
            var v = views[vi];
            int off = Int(v, "byteOffset", 0);
            int len = v.GetProperty("byteLength").GetInt32();
            return (bin.Slice(off, len), Int(v, "byteStride", 0));
        }
        static int Comps(string t) => t switch { "SCALAR" => 1, "VEC2" => 2, "VEC3" => 3, "VEC4" => 4, "MAT4" => 16, _ => throw new InvalidDataException(t) };

        (float[] values, int comps, int count) Floats(int ai)
        {
            var a = accessors[ai];
            int count = a.GetProperty("count").GetInt32();
            int n = Comps(a.GetProperty("type").GetString()!);
            int ct = a.GetProperty("componentType").GetInt32();
            var (d, strideIn) = ViewData(a.GetProperty("bufferView").GetInt32());
            int aoff = Int(a, "byteOffset", 0);
            int csize = ct switch { 5126 => 4, 5123 => 2, 5125 => 4, 5121 => 1, _ => throw new InvalidDataException($"component type {ct}") };
            int stride = strideIn > 0 ? strideIn : csize * n;
            var outv = new float[count * n];
            var span = d.Span;
            for (int i = 0; i < count; i++)
                for (int c = 0; c < n; c++)
                {
                    int o = aoff + i * stride + c * csize;
                    outv[i * n + c] = ct switch
                    {
                        5126 => BinaryPrimitives.ReadSingleLittleEndian(span[o..]),
                        5123 => BinaryPrimitives.ReadUInt16LittleEndian(span[o..]) / 65535f,
                        5121 => span[o] / 255f,
                        _ => BinaryPrimitives.ReadUInt32LittleEndian(span[o..]),
                    };
                }
            return (outv, n, count);
        }
        uint[] Indices(int ai)
        {
            var a = accessors[ai];
            int count = a.GetProperty("count").GetInt32();
            int ct = a.GetProperty("componentType").GetInt32();
            var (d, _) = ViewData(a.GetProperty("bufferView").GetInt32());
            int aoff = Int(a, "byteOffset", 0);
            var span = d.Span;
            var r = new uint[count];
            for (int i = 0; i < count; i++)
                r[i] = ct switch
                {
                    5123 => BinaryPrimitives.ReadUInt16LittleEndian(span[(aoff + i * 2)..]),
                    5121 => span[aoff + i],
                    _ => BinaryPrimitives.ReadUInt32LittleEndian(span[(aoff + i * 4)..]),
                };
            return r;
        }

        foreach (var m in json.GetProperty("meshes").EnumerateArray())
        {
            var prim = m.GetProperty("primitives")[0];
            var attrs = prim.GetProperty("attributes");
            var pos = Floats(attrs.GetProperty("POSITION").GetInt32());
            var nor = Floats(attrs.GetProperty("NORMAL").GetInt32());
            (float[] values, int comps, int count)? uv = attrs.TryGetProperty("TEXCOORD_0", out var uvA) ? Floats(uvA.GetInt32()) : null;
            (float[] values, int comps, int count)? col = attrs.TryGetProperty("COLOR_0", out var cA) ? Floats(cA.GetInt32()) : null;
            var v = new float[pos.count * 12];
            for (int i = 0; i < pos.count; i++)
            {
                int b = i * 12;
                v[b] = pos.values[i * 3]; v[b + 1] = pos.values[i * 3 + 1]; v[b + 2] = pos.values[i * 3 + 2];
                v[b + 3] = nor.values[i * 3]; v[b + 4] = nor.values[i * 3 + 1]; v[b + 5] = nor.values[i * 3 + 2];
                if (uv is { } u) { v[b + 6] = u.values[i * 2]; v[b + 7] = u.values[i * 2 + 1]; }
                if (col is { } cc)
                    for (int c = 0; c < 4; c++) v[b + 8 + c] = c < cc.comps ? cc.values[i * cc.comps + c] : 1;
                else { v[b + 8] = 1; v[b + 9] = 1; v[b + 10] = 1; v[b + 11] = 1; }
            }
            Meshes.Add(new GlbMesh
            {
                Name = Str(m, "name"),
                Vertices = v,
                Indices = Indices(prim.GetProperty("indices").GetInt32()),
                Material = Int(prim, "material", 0),
                HasUV = uv != null,
                HasColor = col != null,
            });
        }

        JsonElement textures = json.TryGetProperty("textures", out var tx) ? tx : default;
        if (json.TryGetProperty("materials", out var mats))
            foreach (var m in mats.EnumerateArray())
            {
                var pbr = m.TryGetProperty("pbrMetallicRoughness", out var p) ? p : default;
                var bc = new Vector4(1, 1, 1, 1);
                int? img = null;
                float rough = 1;
                if (pbr.ValueKind == JsonValueKind.Object)
                {
                    if (pbr.TryGetProperty("baseColorFactor", out var bcf))
                        bc = new((float)bcf[0].GetDouble(), (float)bcf[1].GetDouble(), (float)bcf[2].GetDouble(), (float)bcf[3].GetDouble());
                    if (pbr.TryGetProperty("baseColorTexture", out var t) && t.TryGetProperty("index", out var ti)
                        && textures[ti.GetInt32()].TryGetProperty("source", out var src))
                        img = src.GetInt32();
                    if (pbr.TryGetProperty("roughnessFactor", out var rf)) rough = (float)rf.GetDouble();
                }
                float cc = 0;
                if (m.TryGetProperty("extensions", out var ext) && ext.TryGetProperty("KHR_materials_clearcoat", out var cco)
                    && cco.TryGetProperty("clearcoatFactor", out var ccf))
                    cc = (float)ccf.GetDouble();
                Materials.Add(new GlbMaterial { Name = Str(m, "name"), BaseColor = bc, TextureImage = img, Roughness = rough, Clearcoat = cc });
            }
        if (json.TryGetProperty("images", out var imgs))
            foreach (var im in imgs.EnumerateArray())
                Images.Add(ViewData(im.GetProperty("bufferView").GetInt32()).data.ToArray());

        foreach (var n in json.GetProperty("nodes").EnumerateArray())
        {
            if (n.TryGetProperty("matrix", out _)) throw new InvalidDataException("node matrix not supported");
            var t = n.TryGetProperty("translation", out var tt) ? new Vector3((float)tt[0].GetDouble(), (float)tt[1].GetDouble(), (float)tt[2].GetDouble()) : Vector3.Zero;
            var r = n.TryGetProperty("rotation", out var rr) ? new Quaternion((float)rr[0].GetDouble(), (float)rr[1].GetDouble(), (float)rr[2].GetDouble(), (float)rr[3].GetDouble()) : Quaternion.Identity;
            var s = n.TryGetProperty("scale", out var ss) ? new Vector3((float)ss[0].GetDouble(), (float)ss[1].GetDouble(), (float)ss[2].GetDouble()) : Vector3.One;
            Nodes.Add(new GlbNode
            {
                Name = Str(n, "name"),
                Mesh = n.TryGetProperty("mesh", out var mi) ? mi.GetInt32() : null,
                Children = n.TryGetProperty("children", out var ch) ? ch.EnumerateArray().Select(e => e.GetInt32()).ToArray() : [],
                Translation = t, Rotation = r, Scale = s,
            });
        }
        var scenes = json.GetProperty("scenes");
        int scene = Int(json, "scene", 0);
        SceneRoots = scenes[scene].GetProperty("nodes").EnumerateArray().Select(e => e.GetInt32()).ToArray();
    }

    static int Int(JsonElement e, string k, int def) => e.TryGetProperty(k, out var v) ? v.GetInt32() : def;
    static string Str(JsonElement e, string k) => e.TryGetProperty(k, out var v) ? v.GetString() ?? "" : "";
}
