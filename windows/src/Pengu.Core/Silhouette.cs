namespace Pengu.Core;

/// <summary>Silhouette comparison for the renderer parity test (target: IoU >= 0.99 against Mac reference frames).</summary>
public static class Silhouette
{
    /// <summary>Intersection over union of the alpha masks (alpha >= threshold) of two same-sized RGBA images.</summary>
    public static double IoU(ReadOnlySpan<byte> rgbaA, ReadOnlySpan<byte> rgbaB, byte threshold = 128)
    {
        if (rgbaA.Length != rgbaB.Length) throw new ArgumentException("images differ in size");
        long inter = 0, union = 0;
        for (int i = 3; i < rgbaA.Length; i += 4)
        {
            bool a = rgbaA[i] >= threshold, b = rgbaB[i] >= threshold;
            if (a && b) inter++;
            if (a || b) union++;
        }
        return union == 0 ? 1 : (double)inter / union;
    }

    /// <summary>Bounding box (x0, y0, x1, y1 inclusive) of alpha >= threshold, or null when empty.</summary>
    public static (int X0, int Y0, int X1, int Y1)? Bounds(ReadOnlySpan<byte> rgba, int width, byte threshold = 128)
    {
        int h = rgba.Length / 4 / width, x0 = int.MaxValue, y0 = int.MaxValue, x1 = -1, y1 = -1;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < width; x++)
                if (rgba[(y * width + x) * 4 + 3] >= threshold)
                {
                    if (x < x0) x0 = x; if (x > x1) x1 = x;
                    if (y < y0) y0 = y; if (y > y1) y1 = y;
                }
        return x1 < 0 ? null : (x0, y0, x1, y1);
    }
}
