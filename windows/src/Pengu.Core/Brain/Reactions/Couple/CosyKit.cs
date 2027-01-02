using static Pengu.Core.Reactions.ClipKit;

namespace Pengu.Core.Reactions;

/// <summary>A scene with a different pose for him and for her; clips are "&lt;base&gt;-him" / "&lt;base&gt;-her" (Swift CosyDuo).</summary>
public interface ICosyDuo
{
    static abstract string Base { get; }
    static abstract string Title { get; }
    static abstract double Duration { get; }
    static virtual bool Walks => false;
    static abstract ReactionPose Pose(bool him, double t);
}

/// <summary>Port of CosyKit (CoupleClipsCosy.swift), shared by the cosy and Dudu clips.</summary>
internal static class CosyKit
{
    /// <summary>x of the point halfway between the two penguins, seen from the pet whose partner stands on its right.</summary>
    public const double Mid = 0.75;

    public static double On(double t, double d, double ramp = 0.45) => Ease.Bump(t, 0, ramp, d - ramp, d);

    /// <summary>Face the partner (screen right in the right-partner frame).</summary>
    public static void Toward(PoseBuilder p, double a, double yaw = 0.4)
    {
        p.RootYaw += yaw * a; p.HeadYaw += 0.3 * a; p.GazeX += 0.55 * a;
    }

    /// <summary>Lean the body toward the partner (negative roll = top tips to the right).</summary>
    public static void Lean(PoseBuilder p, double a, double roll = 0.07, double shift = 0.1)
    {
        p.RootRoll -= roll * a; p.RootX += shift * a; p.HeadRoll -= 0.15 * a;
    }

    public static ReactionSprite Spr(SpriteKind k, SpriteAnchor a = SpriteAnchor.Root, double x = 0, double y = 0, double z = 0.9,
                                     double size = 0.4, double alpha = 1, double rot = 0, SpriteTint? tint = null,
                                     bool front = true, bool flip = false) =>
        ClipKit.Spr(k, a, x, y, z, size, rot, alpha, tint, flip, front);

    /// <summary>A stream of particles that spawn between t0 and t1, live <paramref name="life"/> seconds and rise dy.</summary>
    public static void Rise(List<ReactionSprite> s, SpriteKind kind, double t, double t0, double t1, int n, double life,
                            double x, double spread, double y0, double dy, double size, int seed,
                            SpriteAnchor anchor = SpriteAnchor.Root, double z = 0.9, SpriteTint? tint = null, double gain = 1)
    {
        for (int i = 0; i < n; i++)
        {
            double start = t0 + (t1 - t0) * (double)i / Math.Max(1, n);
            double u = (t - start) / life;
            if (!(u > 0 && u < 1)) continue;
            double fade = Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.6, 1)) * gain;
            double wx = x + spread * Hash.Signed(seed + i * 5 + 1) + 0.08 * Sin(u * 6 + i);
            double sz = size * (0.75 + 0.5 * Hash.Unit(seed + i * 5 + 2));
            s.Add(Spr(kind, anchor, x: wx, y: y0 + dy * u, z: z, size: sz, alpha: fade, rot: 0.3 * Hash.Signed(seed + i * 5 + 3), tint: tint));
        }
    }

    /// <summary>Falling flakes or drops around the pet (looping).</summary>
    public static void Fall(List<ReactionSprite> s, SpriteKind kind, double t, int n, double a, double life, double x,
                            double spread, double top, double size, int seed, double drift = 0.2)
    {
        if (!(a > 0.01)) return;
        for (int i = 0; i < n; i++)
        {
            double h = Hash.Unit(seed + i * 3);
            double u = ((t / life) + h) % 1;
            double wx = x + spread * Hash.Signed(seed + i * 3 + 1) + drift * Sin(u * 7 + i);
            s.Add(Spr(kind, SpriteAnchor.Root, x: wx, y: top * (1 - u) + 0.05, z: 0.4 + 0.8 * Hash.Unit(seed + i * 3 + 2), size: size * (0.7 + 0.6 * h),
                      alpha: a * Ease.Smooth(u, 0, 0.1) * (1 - Ease.Smooth(u, 0.9, 1))));
        }
    }

    public static double Pulse(double t, double c, double w = 0.3) => Ease.Smooth(t, c - 0.12, c) * (1 - Ease.Smooth(t, c, c + w));

    /// <summary>him, him-l, her, her-l (Swift <c>CosyKit.duo(S.self)</c>).</summary>
    public static IReadOnlyList<ReactionClip> Duo<S>() where S : ICosyDuo
    {
        ReactionClip Side(bool him) => new(S.Base + (him ? "-him" : "-her"), S.Title + (him ? " (him)" : " (her)"),
                                          S.Duration, !S.Walks, t => S.Pose(him, t));
        return [.. CoupleClips.WithMirrored(Side(true)), .. CoupleClips.WithMirrored(Side(false))];
    }
}
