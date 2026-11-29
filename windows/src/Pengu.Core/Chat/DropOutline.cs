namespace Pengu.Core;

/// <summary>
/// The file-drop highlight (Mac: DropOverlayView.draw): a rounded rectangle inset 6 pt with radius 18 pt, filled with the
/// accent colour at 10 % and stroked at 90 %, 2 pt wide, dashed 6 / 4. CPU-drawn with simple anti-aliasing into
/// premultiplied BGRA for a layered window (no graphics package needed).
/// </summary>
public static class DropOutline
{
    public const double Inset = 6, Radius = 18, LineWidth = 2, Dash = 6, Gap = 4, FillAlpha = 0.10, StrokeAlpha = 0.9;

    public static byte[] Render(int width, int height, double scale, (byte R, byte G, byte B) color)
    {
        var px = new byte[Math.Max(0, width) * Math.Max(0, height) * 4];
        double inset = Inset * scale, lw = LineWidth * scale, dash = Dash * scale, period = (Dash + Gap) * scale;
        double hx = width / 2.0 - inset, hy = height / 2.0 - inset;
        if (hx <= 0 || hy <= 0) return px;
        double r = Math.Min(Radius * scale, Math.Min(hx, hy));
        double ax = hx - r, ay = hy - r;
        double cx = width / 2.0, cy = height / 2.0;
        for (int j = 0; j < height; j++)
            for (int i = 0; i < width; i++)
            {
                double x = i + 0.5 - cx, y = j + 0.5 - cy;
                var (d, t) = DistanceAndArc(x, y, ax, ay, r);
                double fill = Math.Clamp(0.5 - d, 0, 1) * FillAlpha;
                double m = t % period;
                double dashCov = Math.Clamp(Math.Min(m, dash - m) + 0.5, 0, 1);
                double stroke = Math.Clamp(lw / 2 + 0.5 - Math.Abs(d), 0, 1) * dashCov * StrokeAlpha;
                double a = stroke + fill * (1 - stroke);
                if (a <= 0) continue;
                int k = (j * width + i) * 4;
                px[k] = (byte)Math.Round(color.B * a);
                px[k + 1] = (byte)Math.Round(color.G * a);
                px[k + 2] = (byte)Math.Round(color.R * a);
                px[k + 3] = (byte)Math.Round(255 * a);
            }
        return px;
    }

    /// <summary>Signed distance to the rounded rectangle's edge (negative inside) and the arc-length position of the
    /// nearest edge point, clockwise from the left end of the top edge (y down). Inner rectangle half sizes ax, ay.</summary>
    public static (double Distance, double Arc) DistanceAndArc(double x, double y, double ax, double ay, double r)
    {
        double qx = Math.Clamp(x, -ax, ax), qy = Math.Clamp(y, -ay, ay);
        double dx = x - qx, dy = y - qy;
        double q = Math.PI / 2 * r;
        double top = 2 * ax, side = 2 * ay;
        if (dx == 0 && dy == 0)
        {
            // Inside the inner rectangle: nearest straight edge.
            double toTop = y + ay, toBottom = ay - y, toLeft = x + ax, toRight = ax - x;
            double min = Math.Min(Math.Min(toTop, toBottom), Math.Min(toLeft, toRight));
            double arc = min == toTop ? x + ax
                : min == toRight ? top + q + (y + ay)
                : min == toBottom ? top + 2 * q + side + (ax - x)
                : 2 * top + 3 * q + side + (ay - y);
            return (-(min + r), arc);
        }
        double dist = Math.Sqrt(dx * dx + dy * dy) - r;
        double ang = Math.Atan2(dy, dx);
        double t;
        if (dx == 0 && dy < 0) t = x + ax;                                             // top edge
        else if (dx > 0 && dy < 0) t = top + r * (ang + Math.PI / 2);                    // top-right corner
        else if (dx > 0 && dy == 0) t = top + q + (y + ay);                              // right edge
        else if (dx > 0 && dy > 0) t = top + q + side + r * ang;                         // bottom-right corner
        else if (dx == 0 && dy > 0) t = top + 2 * q + side + (ax - x);                   // bottom edge
        else if (dx < 0 && dy > 0) t = 2 * top + 2 * q + side + r * (ang - Math.PI / 2);   // bottom-left corner
        else if (dx < 0 && dy == 0) t = 2 * top + 3 * q + side + (ay - y);               // left edge
        else t = 2 * top + 3 * q + 2 * side + r * (ang + Math.PI);                       // top-left corner
        return (dist, t);
    }
}
