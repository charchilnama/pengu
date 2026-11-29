using System.Buffers.Binary;
using System.IO.Compression;

namespace Pengu.Core;

/// <summary>
/// Minimal PNG reader/writer with no dependencies (8-bit, non-interlaced; grey, grey+alpha, RGB, RGBA, palette).
/// Enough for the penguin maps (1024x512 RGB) and for writing offscreen renders.
/// </summary>
public static class Png
{
    public sealed record Image(int Width, int Height, byte[] Rgba);

    static readonly byte[] Signature = [137, 80, 78, 71, 13, 10, 26, 10];

    public static Image Decode(ReadOnlySpan<byte> data)
    {
        if (data.Length < 8 || !data[..8].SequenceEqual(Signature)) throw new InvalidDataException("not a PNG");
        int pos = 8, width = 0, height = 0, depth = 0, ctype = 0, interlace = 0;
        byte[]? palette = null, trns = null;
        using var idat = new MemoryStream();
        while (pos + 8 <= data.Length)
        {
            int len = (int)BinaryPrimitives.ReadUInt32BigEndian(data[pos..]);
            var type = System.Text.Encoding.ASCII.GetString(data.Slice(pos + 4, 4));
            var body = data.Slice(pos + 8, len);
            switch (type)
            {
                case "IHDR":
                    width = (int)BinaryPrimitives.ReadUInt32BigEndian(body);
                    height = (int)BinaryPrimitives.ReadUInt32BigEndian(body[4..]);
                    depth = body[8]; ctype = body[9]; interlace = body[12];
                    break;
                case "PLTE": palette = body.ToArray(); break;
                case "tRNS": trns = body.ToArray(); break;
                case "IDAT": idat.Write(body); break;
            }
            pos += 12 + len;
            if (type == "IEND") break;
        }
        if (depth != 8) throw new NotSupportedException($"PNG bit depth {depth} not supported");
        if (interlace != 0) throw new NotSupportedException("interlaced PNG not supported");
        int ch = ctype switch { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4, _ => throw new NotSupportedException($"PNG colour type {ctype}") };
        int stride = width * ch;
        var raw = new byte[height * stride];
        idat.Position = 0;
        using (var z = new ZLibStream(idat, CompressionMode.Decompress))
        {
            var prev = new byte[stride];
            var cur = new byte[stride];
            var filterByte = new byte[1];
            for (int y = 0; y < height; y++)
            {
                z.ReadExactly(filterByte);
                z.ReadExactly(cur);
                Unfilter(filterByte[0], cur, prev, ch);
                cur.CopyTo(raw, y * stride);
                (prev, cur) = (cur, prev);
            }
        }
        var rgba = new byte[width * height * 4];
        for (int i = 0, n = width * height; i < n; i++)
        {
            int s = i * ch, d = i * 4;
            switch (ctype)
            {
                case 0: rgba[d] = rgba[d + 1] = rgba[d + 2] = raw[s]; rgba[d + 3] = 255; break;
                case 4: rgba[d] = rgba[d + 1] = rgba[d + 2] = raw[s]; rgba[d + 3] = raw[s + 1]; break;
                case 2: rgba[d] = raw[s]; rgba[d + 1] = raw[s + 1]; rgba[d + 2] = raw[s + 2]; rgba[d + 3] = 255; break;
                case 6: Buffer.BlockCopy(raw, s, rgba, d, 4); break;
                case 3:
                    int p = raw[s];
                    rgba[d] = palette![p * 3]; rgba[d + 1] = palette[p * 3 + 1]; rgba[d + 2] = palette[p * 3 + 2];
                    rgba[d + 3] = trns != null && p < trns.Length ? trns[p] : (byte)255;
                    break;
            }
        }
        return new Image(width, height, rgba);
    }

    static void Unfilter(byte f, byte[] cur, byte[] prev, int bpp)
    {
        switch (f)
        {
            case 0: return;
            case 1: for (int i = bpp; i < cur.Length; i++) cur[i] += cur[i - bpp]; return;
            case 2: for (int i = 0; i < cur.Length; i++) cur[i] += prev[i]; return;
            case 3:
                for (int i = 0; i < cur.Length; i++) cur[i] += (byte)(((i >= bpp ? cur[i - bpp] : 0) + prev[i]) >> 1);
                return;
            case 4:
                for (int i = 0; i < cur.Length; i++)
                {
                    int a = i >= bpp ? cur[i - bpp] : 0, b = prev[i], c = i >= bpp ? prev[i - bpp] : 0;
                    int p = a + b - c, pa = Math.Abs(p - a), pb = Math.Abs(p - b), pc = Math.Abs(p - c);
                    cur[i] += (byte)(pa <= pb && pa <= pc ? a : pb <= pc ? b : c);
                }
                return;
            default: throw new InvalidDataException($"bad PNG filter {f}");
        }
    }

    /// <summary>Writes straight-alpha RGBA8 as a PNG (filter 0 on every row).</summary>
    public static byte[] Encode(int width, int height, ReadOnlySpan<byte> rgba)
    {
        using var ms = new MemoryStream();
        ms.Write(Signature);
        Span<byte> ihdr = stackalloc byte[13];
        BinaryPrimitives.WriteUInt32BigEndian(ihdr, (uint)width);
        BinaryPrimitives.WriteUInt32BigEndian(ihdr[4..], (uint)height);
        ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
        WriteChunk(ms, "IHDR", ihdr);
        using (var raw = new MemoryStream())
        {
            using (var z = new ZLibStream(raw, CompressionLevel.Optimal, leaveOpen: true))
            {
                for (int y = 0; y < height; y++)
                {
                    z.WriteByte(0);
                    z.Write(rgba.Slice(y * width * 4, width * 4));
                }
            }
            WriteChunk(ms, "IDAT", raw.ToArray());
        }
        WriteChunk(ms, "IEND", ReadOnlySpan<byte>.Empty);
        return ms.ToArray();
    }

    static void WriteChunk(Stream s, string type, ReadOnlySpan<byte> body)
    {
        Span<byte> hdr = stackalloc byte[8];
        BinaryPrimitives.WriteUInt32BigEndian(hdr, (uint)body.Length);
        System.Text.Encoding.ASCII.GetBytes(type, hdr[4..]);
        s.Write(hdr);
        s.Write(body);
        uint crc = Crc32(hdr[4..], 0xFFFFFFFF);
        crc = Crc32(body, crc) ^ 0xFFFFFFFF;
        Span<byte> c = stackalloc byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(c, crc);
        s.Write(c);
    }

    static readonly uint[] CrcTable = MakeCrcTable();
    static uint[] MakeCrcTable()
    {
        var t = new uint[256];
        for (uint n = 0; n < 256; n++)
        {
            uint c = n;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
            t[n] = c;
        }
        return t;
    }
    static uint Crc32(ReadOnlySpan<byte> data, uint crc)
    {
        foreach (var b in data) crc = CrcTable[(crc ^ b) & 0xff] ^ (crc >> 8);
        return crc;
    }
}
