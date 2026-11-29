namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Verlet.swift: Verlet simulations ported from the approved prototype
// (tools/brainlab/out/proto/fall-scenes-v3.html). Pure (no drawing dependencies except the Draw methods, which take a
// CgContext). Units: prototype pixels, y down. VNode / CNode are value types as in Swift (arrays of structs, mutated in place).

public struct VNode
{
    public double X, Y, Px, Py;
    public VNode(double x, double y, double px, double py) { X = x; Y = y; Px = px; Py = py; }
}

/// <summary>Rope: chain of <see cref="N"/> points with a fixed segment length; optional pinned ends.</summary>
public sealed class Rope
{
    public readonly int N;
    public double Seg;
    public VNode[] P;

    public Rope(int n, double length) { N = n; Seg = length / (n - 1); P = new VNode[n]; }

    public void Place(PointD a, PointD b)
    {
        for (int i = 0; i < N; i++)
        {
            double k = (double)i / (N - 1);
            double x = a.X + (b.X - a.X) * k, y = a.Y + (b.Y - a.Y) * k;
            P[i] = new VNode(x, y, x, y);
        }
    }

    public void Step(double dt, PointD? a, PointD? b, double gravity = 700, double damping = 0.985, double wind = 0, double? floor = null)
    {
        double g = gravity, d = damping, w = wind;
        int n = N;
        for (int i = 0; i < n; i++)
        {
            double vx = (P[i].X - P[i].Px) * d, vy = (P[i].Y - P[i].Py) * d;
            P[i].Px = P[i].X; P[i].Py = P[i].Y;
            P[i].X += vx + w * dt * dt; P[i].Y += vy + g * dt * dt;
        }
        for (int it = 0; it < 14; it++)
        {
            if (a is { } pa0) { P[0].X = pa0.X; P[0].Y = pa0.Y; }
            if (b is { } pb0) { P[n - 1].X = pb0.X; P[n - 1].Y = pb0.Y; }
            for (int i = 0; i < n - 1; i++)
            {
                double dx = P[i + 1].X - P[i].X, dy = P[i + 1].Y - P[i].Y;
                double l = Hypot(dx, dy);
                double L = l == 0 ? 1 : l;
                double df = (L - Seg) / L * 0.5;
                bool pa = i == 0 && a != null, pb = i == n - 2 && b != null;
                if (pa) { P[i + 1].X -= dx * df * 2; P[i + 1].Y -= dy * df * 2; }
                else if (pb) { P[i].X += dx * df * 2; P[i].Y += dy * df * 2; }
                else { P[i].X += dx * df; P[i].Y += dy * df; P[i + 1].X -= dx * df; P[i + 1].Y -= dy * df; }
            }
            if (floor is { } f) { for (int i = 0; i < n; i++) if (P[i].Y > f) P[i].Y = f; }
        }
        if (a is { } pa1) { P[0].X = pa1.X; P[0].Y = pa1.Y; }
        if (b is { } pb1) { P[n - 1].X = pb1.X; P[n - 1].Y = pb1.Y; }
    }

    /// <summary>Total length of the polyline (for the length-constraint test).</summary>
    public double PolylineLength
    {
        get
        {
            double s = 0;
            for (int i = 0; i < N - 1; i++) s += Hypot(P[i + 1].X - P[i].X, P[i + 1].Y - P[i].Y);
            return s;
        }
    }

    public void Draw(CgContext ctx, double width = 2, FXColor? color = null, double alpha = 1)
    {
        var col = color ?? new FXColor(0x3a2e48u);
        ctx.SaveGState();
        ctx.SetAlpha(alpha); ctx.SetStrokeColor(col); ctx.SetLineWidth(width);
        ctx.SetLineCap(LineCap.Round); ctx.SetLineJoin(LineJoin.Round);
        ctx.BeginPath(); ctx.Move(P[0].X, P[0].Y);
        if (N > 2)
        {
            for (int i = 1; i < N - 1; i++)
            {
                double mx = (P[i].X + P[i + 1].X) / 2, my = (P[i].Y + P[i + 1].Y) / 2;
                ctx.AddQuadCurve(mx, my, P[i].X, P[i].Y);
            }
        }
        ctx.AddLine(P[N - 1].X, P[N - 1].Y);
        ctx.StrokePath(); ctx.RestoreGState();
    }

    /// <summary>Swift hypot.</summary>
    internal static double Hypot(double x, double y) => double.Hypot(x, y);
}

public struct CNode
{
    public double X, Y, Z, Px, Py, Pz;
    public CNode(double x, double y, double z, double px, double py, double pz) { X = x; Y = y; Z = z; Px = px; Py = py; Pz = pz; }
}

/// <summary>Tapered 3D cloth (cape): verlet particles with depth, row 0 pinned, real surface normals for shading.</summary>
public sealed class Cloth
{
    public readonly int C, R;
    public double W0, W1, Dy, K = 1.0;
    public CNode[] P;

    public Cloth(int cols, int rows, double w0, double w1, double height)
    {
        C = cols; R = rows; W0 = w0; W1 = w1; Dy = height / (rows - 1);
        P = new CNode[cols * rows];
    }

    public CNode At(int i, int j) => P[j * C + i];
    public double DxRow(int j) => K * (W0 + (W1 - W0) * j / (R - 1)) / (C - 1);

    public void Initialise(IReadOnlyList<PointD> pins, double rowStep = 9)
    {
        for (int kk = 0; kk < P.Length; kk++)
        {
            int i = kk % C, j = kk / C;
            double x = pins[i].X, y = pins[i].Y + j * rowStep;
            P[kk] = new CNode(x, y, 0, x, y, 0);
        }
    }

    public void Step(double dt, IReadOnlyList<PointD> pins, (double, double) wind, double gravity, double turbulence, double time,
                     (double, double, double, double)? limits)
    {
        double g = gravity, tb = turbulence, tm = time;
        for (int kk = 0; kk < P.Length; kk++)
        {
            int i = kk % C, j = kk / C;
            double f = (double)j / (R - 1);
            double di = i, dj = j;
            double vx = (P[kk].X - P[kk].Px) * 0.975, vy = (P[kk].Y - P[kk].Py) * 0.975, vz = (P[kk].Z - P[kk].Pz) * 0.96;
            P[kk].Px = P[kk].X; P[kk].Py = P[kk].Y; P[kk].Pz = P[kk].Z;
            double tx = (Math.Sin(tm * 7 - dj * 0.8 + di * 0.5) * 700 + Math.Sin(tm * 15 + di * 1.3 + dj * 0.9) * 300) * tb * f;
            double ty = (Math.Sin(tm * 6.3 - dj * 0.9 - di * 0.6) * 1300 + Math.Sin(tm * 13 + di * 0.8 - dj * 1.2) * 400) * tb * f;
            double tz = (Math.Sin(tm * 6.5 - dj * 0.9 + di * 0.6) * 1500 + Math.Sin(tm * 14 + di * 1.1 + dj * 0.7) * 500) * tb * f - 50 * P[kk].Z;
            P[kk].X += vx + (wind.Item1 + tx) * dt * dt;
            P[kk].Y += vy + (g + wind.Item2 + ty) * dt * dt;
            P[kk].Z += vz + tz * dt * dt;
        }
        for (int it = 0; it < 12; it++)
        {
            for (int i = 0; i < C; i++) { P[i].X = pins[i].X; P[i].Y = pins[i].Y; P[i].Z = 0; }
            for (int j = 0; j < R; j++)
            {
                for (int i = 0; i < C; i++)
                {
                    if (i < C - 1) Cons(j * C + i, j * C + i + 1, DxRow(j), 1);
                    if (j < R - 1) Cons(j * C + i, (j + 1) * C + i, Dy * K, 1);
                    if (j < R - 1 && i < C - 1)
                    {
                        double dl = Rope.Hypot(DxRow(j), Dy * K);
                        Cons(j * C + i, (j + 1) * C + i + 1, dl, 0.4);
                        Cons(j * C + i + 1, (j + 1) * C + i, dl, 0.4);
                    }
                }
            }
        }
        for (int i = 0; i < C; i++) { P[i].X = pins[i].X; P[i].Y = pins[i].Y; P[i].Z = 0; }
        if (limits is { } lim)
        {
            for (int kk = 0; kk < P.Length; kk++)
            {
                P[kk].X = FX.Clamp(P[kk].X, lim.Item1, lim.Item3); P[kk].Y = FX.Clamp(P[kk].Y, lim.Item2, lim.Item4); P[kk].Z = FX.Clamp(P[kk].Z, -90, 90);
            }
        }
    }

    void Cons(int a, int b, double L, double k)
    {
        double dx = P[b].X - P[a].X, dy = P[b].Y - P[a].Y, dz = P[b].Z - P[a].Z;
        double d0 = Math.Sqrt(dx * dx + dy * dy + dz * dz), d = d0 == 0 ? 1 : d0;
        double f = (d - L) / d * 0.5 * k;
        P[a].X += dx * f; P[a].Y += dy * f; P[a].Z += dz * f;
        P[b].X -= dx * f; P[b].Y -= dy * f; P[b].Z -= dz * f;
    }

    public void Draw(CgContext ctx, FXColor color, double sheen = 1)
    {
        var col = color;
        double[] L = [-0.45, -0.6, 0.66];
        double Ln = Math.Sqrt(L[0] * L[0] + L[1] * L[1] + L[2] * L[2]);
        double[] Hv = [L[0] / Ln, L[1] / Ln, L[2] / Ln + 1];
        double Hn = Math.Sqrt(Hv[0] * Hv[0] + Hv[1] * Hv[1] + Hv[2] * Hv[2]);
        int cw = C - 1, rh = R - 1;
        var SH = new List<double>(); var SP = new List<double>(); var BK = new List<bool>();
        for (int j = 0; j < rh; j++)
        {
            for (int i = 0; i < cw; i++)
            {
                CNode a = At(i, j), b = At(i + 1, j), d = At(i, j + 1), e = At(i + 1, j + 1);
                double ux = (b.X - a.X + e.X - d.X) / 2, uy = (b.Y - a.Y + e.Y - d.Y) / 2, uz = (b.Z - a.Z + e.Z - d.Z) / 2;
                double vx = (d.X - a.X + e.X - b.X) / 2, vy = (d.Y - a.Y + e.Y - b.Y) / 2, vz = (d.Z - a.Z + e.Z - b.Z) / 2;
                double nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
                double nl0 = Math.Sqrt(nx * nx + ny * ny + nz * nz), nl = nl0 == 0 ? 1 : nl0;
                nx /= nl; ny /= nl; nz /= nl;
                bool back = nz < 0;
                if (back) { nx = -nx; ny = -ny; nz = -nz; }
                double dot = FX.Clamp(nx * L[0] / Ln + ny * L[1] / Ln + nz * L[2] / Ln);
                double hd = FX.Clamp((nx * Hv[0] + ny * Hv[1] + nz * Hv[2]) / Hn);
                SH.Add(0.3 + 0.7 * Math.Pow(dot, 0.8)); SP.Add(Math.Pow(hd, 18)); BK.Add(back);
            }
        }
        double Bl(List<double> arr, int i, int j)
        {
            double s = 0.0, n = 0.0;
            for (int dj = -1; dj <= 1; dj++)
                for (int di = -1; di <= 1; di++)
                {
                    int ii = i + di, jj = j + dj;
                    if (ii < 0 || jj < 0 || ii >= cw || jj >= rh) continue;
                    double w = (di != 0 || dj != 0) ? 1.0 : 1.2;
                    s += arr[jj * cw + ii] * w; n += w;
                }
            return s / n;
        }
        ctx.SaveGState();
        ctx.SetLineJoin(LineJoin.Round); ctx.SetLineCap(LineCap.Round);
        for (int j = 0; j < rh; j++)
        {
            for (int i = 0; i < cw; i++)
            {
                CNode a = At(i, j), b = At(i + 1, j), d = At(i, j + 1), e = At(i + 1, j + 1);
                int k = j * cw + i;
                double sh = Bl(SH, i, j), sp = sheen * Bl(SP, i, j) * 0.6;
                var @base = BK[k] ? col.Mixed(new FXColor(0x7a1040u), 0.35) : col;
                var fill = @base.Mixed(FXColor.Black, 0.4).Mixed(@base.Mixed(FXColor.White, 0.25), sh);
                ctx.SetFillColor(fill); ctx.SetStrokeColor(fill); ctx.SetLineWidth(1.6);
                ctx.BeginPath();
                ctx.Move(a.X, a.Y); ctx.AddLine(b.X, b.Y);
                ctx.AddLine(e.X, e.Y); ctx.AddLine(d.X, d.Y); ctx.ClosePath();
                ctx.DrawPath(PathMode.FillStroke);
                if (sp > 0.03)
                {
                    ctx.SetFillColor(new FXColor(1, 0.925, 0.925, Math.Min(0.7, sp)));
                    ctx.BeginPath();
                    ctx.Move(a.X, a.Y); ctx.AddLine(b.X, b.Y);
                    ctx.AddLine(e.X, e.Y); ctx.AddLine(d.X, d.Y); ctx.ClosePath();
                    ctx.FillPath();
                }
            }
        }
        ctx.SetStrokeColor(col.Mixed(FXColor.Black, 0.55)); ctx.SetLineWidth(2);
        foreach (int side in new[] { 0, C - 1 })
        {
            ctx.BeginPath();
            for (int j = 0; j < R; j++) { var q = At(side, j); if (j == 0) ctx.Move(q.X, q.Y); else ctx.AddLine(q.X, q.Y); }
            ctx.StrokePath();
        }
        // gold hem
        ctx.BeginPath();
        for (int i = 0; i < C; i++) { var q = At(i, R - 1); if (i == 0) ctx.Move(q.X, q.Y); else ctx.AddLine(q.X, q.Y); }
        ctx.SetStrokeColor(new FXColor(0xa87a10u)); ctx.SetLineWidth(5); ctx.StrokePath();
        ctx.BeginPath();
        for (int i = 0; i < C; i++) { var q = At(i, R - 1); if (i == 0) ctx.Move(q.X, q.Y); else ctx.AddLine(q.X, q.Y); }
        ctx.SetStrokeColor(new FXColor(0xffd75au)); ctx.SetLineWidth(3); ctx.StrokePath();
        ctx.RestoreGState();
    }
}
