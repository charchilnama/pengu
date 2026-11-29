namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/Canopy.swift.

/// <summary>Deformable parachute canopy: 9 skirt points + apex, verlet with a spring back to the intended shape.</summary>
public sealed class Canopy
{
    public VNode[] S = new VNode[9];
    public VNode A;
    public bool Inited;
    public double Asym;

    public void Step(double dt, double t, (double, double) center, double rot, double width, double height, double asym,
                     double flutter, double stiffness, double gravity, double? floor)
    {
        var C = center;
        double wd = width, hc = height, target = asym, fl = flutter, ks = stiffness, grav = gravity;
        double cs = Math.Cos(rot), sn = Math.Sin(rot);
        (double, double) To(double x, double y) => (C.Item1 + x * cs - y * sn, C.Item2 + x * sn + y * cs);
        Asym += (target - Asym) * 0.12;
        var rs = new (double, double)[10];
        for (int i = 0; i < 9; i++)
        {
            double u = (double)i / 4 - 1, au = Math.Abs(u), sc = 1 + (u < 0 ? 1 : -1) * Asym * 0.13;
            double di = i;
            rs[i] = To(wd * u * sc + fl * 0.35 * Math.Sin(t * (13 + di) + di) * Math.Pow(au, 1.5),
                       5 * (1 - u * u) - fl * Math.Sin(t * (17 + di * 1.9) + di * 2.3) * Math.Pow(au, 1.4));
        }
        rs[9] = To(0, -hc + fl * 0.25 * Math.Sin(t * 9));
        if (!Inited)
        {
            for (int i = 0; i < 9; i++) S[i] = new VNode(rs[i].Item1, rs[i].Item2, rs[i].Item1, rs[i].Item2);
            A = new VNode(rs[9].Item1, rs[9].Item2, rs[9].Item1, rs[9].Item2);
            Inited = true;
        }
        void Integrate(ref VNode q, int i)
        {
            double k = i == 9 ? ks * 0.7 : ks;
            double vx = (q.X - q.Px) * 0.9, vy = (q.Y - q.Py) * 0.9;
            q.Px = q.X; q.Py = q.Y;
            q.X += vx + k * (rs[i].Item1 - q.X) * dt * dt;
            q.Y += vy + (k * (rs[i].Item2 - q.Y) + grav) * dt * dt;
            if (floor is { } f && q.Y > f) { q.Y = f; q.Py = q.Y; }
        }
        for (int i = 0; i < 9; i++) Integrate(ref S[i], i);
        Integrate(ref A, 9);
        for (int i = 1; i < 8; i++)
        {
            VNode p0 = S[i - 1], p1 = S[i + 1];
            S[i].Y += 0.1 * ((p0.Y + p1.Y) / 2 - S[i].Y);
            S[i].X += 0.1 * ((p0.X + p1.X) / 2 - S[i].X);
        }
    }

    public (double, double) Axis()
    {
        double mx = (S[0].X + S[8].X) / 2, my = (S[0].Y + S[8].Y) / 2;
        double ux = A.X - mx, uy = A.Y - my;
        double ul = double.Hypot(ux, uy), l = ul == 0 ? 1 : ul;
        return (ux / l, uy / l);
    }

    (double, double)[] Merid(int i)
    {
        var S0 = S[i];
        var (ux, uy) = Axis();
        double sx = -uy, sy = ux;
        double dxs = (S0.X - A.X) * sx + (S0.Y - A.Y) * sy;
        double h = (A.X - S0.X) * ux + (A.Y - S0.Y) * uy;
        return [(A.X + sx * dxs * 0.6, A.Y + sy * dxs * 0.6), (S0.X + ux * h * 0.55 + sx * dxs * 0.1, S0.Y + uy * h * 0.55 + sy * dxs * 0.1), (S0.X, S0.Y)];
    }

    /// <summary>Adds panel i's outline to the current path (does not begin it).</summary>
    void Pan(CgContext ctx, int i)
    {
        var m0 = Merid(i); var m1 = Merid(i + 1); var S1 = S[i + 1];
        double mx = (S[i].X + S1.X) / 2, my = (S[i].Y + S1.Y) / 2;
        var (ux, uy) = Axis();
        ctx.Move(A.X, A.Y);
        ctx.AddCurve(m0[2].Item1, m0[2].Item2, m0[0].Item1, m0[0].Item2, m0[1].Item1, m0[1].Item2);
        ctx.AddQuadCurve(S1.X, S1.Y, mx + ux * 7, my + uy * 7);
        ctx.AddCurve(A.X, A.Y, m1[1].Item1, m1[1].Item2, m1[0].Item1, m1[0].Item2);
        ctx.ClosePath();
    }

    public void Draw(CgContext ctx, IReadOnlyList<FXColor> colors, double alpha = 1, double highlight = 1)
    {
        var cols = colors; double hl = highlight;
        double wd = Math.Max(1, double.Hypot(S[8].X - S[0].X, S[8].Y - S[0].Y));
        ctx.SaveGState(); ctx.SetAlpha(alpha); ctx.SetLineJoin(LineJoin.Round);
        ctx.BeginPath(); for (int i = 0; i < 8; i++) Pan(ctx, i);
        Art.Shadow(ctx, alpha: 0.3, blur: 10, dy: 6); ctx.SetFillColor(new FXColor(0xccccccu)); ctx.FillPath(); Art.NoShadow(ctx);
        for (int i = 0; i < 8; i++)
        {
            double u = (i + 0.5) / 4 - 1;
            var c = cols[i % cols.Count]; var s0 = S[i]; var s1 = S[i + 1];
            double lit = FX.Clamp(0.55 - 0.28 * u * u - 0.12 * u);
            ctx.BeginPath(); Pan(ctx, i);
            Art.FillLinear(ctx, [(0, c.Mixed(FXColor.Black, 0.3).Mixed(c.Mixed(FXColor.White, 0.12), lit)), (0.45, c.Mixed(FXColor.Black, 0.1).Mixed(c.Mixed(FXColor.White, 0.3), lit)), (1, c.Mixed(FXColor.Black, 0.38).Mixed(c.Mixed(FXColor.White, 0.04), lit))],
                           new PointD(s0.X, s0.Y), new PointD(s1.X, s1.Y));
            ctx.BeginPath(); Pan(ctx, i); Art.Stroke(ctx, new FXColor(0x281432u, 0.35), 1.3);
        }
        ctx.SaveGState();
        ctx.BeginPath(); for (int i = 0; i < 8; i++) Pan(ctx, i); ctx.Clip();
        double my = (S[0].Y + S[8].Y) / 2, mxx = (S[0].X + S[8].X) / 2;
        ctx.BeginPath(); ctx.AddRect(new RectD(mxx - wd, A.Y - 6, 2 * wd, my - A.Y + 16));
        Art.FillLinear(ctx, [(0, FXColor.White.Alpha(0.38)), (0.45, FXColor.White.Alpha(0)), (1, new FXColor(0x000032u, 0.34))], new PointD(0, A.Y), new PointD(0, my + 8));
        ctx.BeginPath(); ctx.AddRect(new RectD(mxx - wd, A.Y - 6, 2 * wd, my - A.Y + 16));
        Art.FillRadial(ctx, [(0, FXColor.White.Alpha(0.55 * hl)), (1, FXColor.White.Alpha(0))], new PointD(mxx - wd * 0.28, A.Y + (my - A.Y) * 0.32), 0, wd * 0.34);
        ctx.RestoreGState();
        ctx.BeginPath(); for (int i = 0; i < 8; i++) Pan(ctx, i); Art.Stroke(ctx, cols[0].Mixed(FXColor.Black, 0.6), 2);
        ctx.RestoreGState();
    }
}
