using static Pengu.Core.Reactions.ClipKit;

namespace Pengu.Core.Reactions;

/// <summary>Port of the four basic clips in CoupleReactions.swift: meet (the greeting), nuzzle, hold, wave (the goodbye).</summary>
internal static class CosyBasicClips
{
    public static IReadOnlyList<ReactionClip> Build() =>
    [
        .. CoupleClips.WithMirrored(new ReactionClip("couple-meet", "Couple: meet", 2.6, true, Meet)),
        .. CoupleClips.WithMirrored(new ReactionClip("couple-nuzzle", "Couple: nuzzle", 3.8, true, Nuzzle)),
        .. CoupleClips.WithMirrored(new ReactionClip("couple-hold", "Couple: hold flippers", 4.2, true, HoldFlippers)),
        .. CoupleClips.WithMirrored(new ReactionClip("couple-wave", "Couple: goodbye", 2.4, true, Wave)),
    ];

    static ReactionSprite MiniHeart(double x, double y, double size, double alpha, double rot = 0) =>
        Spr(SpriteKind.Heart, SpriteAnchor.Head, x: x, y: y, z: 0.5, size: size, rotation: rot, alpha: alpha);

    /// <summary>They spot each other: eyes go wide, a happy hop, a wave, a little heart pops up.</summary>
    static ReactionPose Meet(double t)
    {
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.25, 2.2, 2.6);
        p.RootYaw = 0.5 * on;
        p.HeadYaw = 0.35 * on;
        p.GazeX = 0.8 * on;
        p.EyeOpen = 1 + 0.15 * Ease.Bump(t, 0.0, 0.15, 0.5, 0.7);
        p.HappyEyes = Ease.Bump(t, 0.7, 1.0, 2.2, 2.5);
        foreach (var c in (ReadOnlySpan<double>)[0.55, 1.05])
        {
            double hop = Ease.Smooth(t, c - 0.15, c) * (1 - Ease.Smooth(t, c, c + 0.2));
            p.RootY += 0.09 * hop;
            p.Squash += 0.08 * hop;
        }
        double wave = Ease.Bump(t, 1.2, 1.4, 2.2, 2.4);
        p.FlipperRaiseL = 1.0 * wave;
        p.FlipperSwingL = 0.3 * wave * Ease.Wave(t, 3.2);
        p.BeakOpen = 0.05 * Ease.Bump(t, 0.6, 0.8, 1.6, 1.9);
        double h = Ease.Bump(t, 1.3, 1.7, 2.1, 2.5);
        if (h > 0.01) p.Sprites.Add(MiniHeart(0.45, 0.55 + 0.25 * Ease.Smooth(t, 1.3, 2.4), 0.3 * h, h));
        return p.ToPose();
    }

    /// <summary>Nuzzling: both lean toward each other with a gentle head tilt and rub, hearts drift up between them.</summary>
    static ReactionPose Nuzzle(double t)
    {
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.6, 3.2, 3.8);
        double rub = Ease.Wave(t, 1.1);
        p.RootYaw = 0.45 * on;
        p.RootX = 0.14 * on + 0.015 * on * rub;
        p.BodyLean = 0.05 * on;
        p.HeadYaw = 0.4 * on;
        p.HeadRoll = -0.3 * on + 0.07 * on * rub;
        p.HeadPitch = 0.05 * on;
        p.HappyEyes = Ease.Bump(t, 0.5, 0.9, 3.1, 3.6);
        p.Squash = 0.02 * on;
        p.FlipperRaiseL = 0.25 * on;
        p.FlipperRaiseR = 0.25 * on;
        for (int i = 0; i < 5; i++)
        {
            double start = 0.9 + i * 0.5;
            double u = (t - start) / 1.3;
            if (!(u > 0 && u < 1)) continue;
            double fade = Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.6, 1));
            p.Sprites.Add(MiniHeart(0.5 + 0.2 * Hash.Signed(i * 5 + 1) + 0.1 * Sin(u * 6 + i), 0.3 + 1.4 * u,
                                    0.2 + 0.14 * Hash.Unit(i * 5 + 2), fade, rot: 0.3 * Hash.Signed(i * 5 + 3)));
        }
        return p.ToPose();
    }

    /// <summary>Holding flippers: the inner flippers reach out and meet; a heart floats above them (each pet draws its half
    /// of the pulse).</summary>
    static ReactionPose HoldFlippers(double t)
    {
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.6, 3.6, 4.2);
        double reach = Ease.Bump(t, 0.4, 1.0, 3.3, 3.9);
        double sway = Ease.Wave(t, 0.5);
        p.RootYaw = 0.35 * on;
        p.RootRoll = -0.03 * on * sway;
        p.RootX = 0.06 * on;
        p.HeadYaw = 0.3 * on;
        p.HeadRoll = -0.1 * on + 0.04 * on * sway;
        p.HappyEyes = Ease.Bump(t, 0.6, 1.0, 3.5, 4.0);
        p.FlipperRaiseL = 0.55 * reach;
        p.FlipperSwingL = 0.9 * reach;
        double beat = Ease.Smooth(t, 1.4, 1.5) * (1 - Ease.Smooth(t, 1.5, 1.8)) + Ease.Smooth(t, 2.0, 2.1) * (1 - Ease.Smooth(t, 2.1, 2.4));
        p.Squash = 0.03 * beat;
        double h = Ease.Bump(t, 1.0, 1.4, 3.2, 3.9);
        if (h > 0.01) p.Sprites.Add(MiniHeart(0.75, 0.8 + 0.2 * Ease.Smooth(t, 1.0, 3.9), 0.4 * h * (1 + 0.15 * beat), h));
        return p.ToPose();
    }

    /// <summary>Goodbye wave with a happy face and a tiny heart.</summary>
    static ReactionPose Wave(double t)
    {
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.3, 2.0, 2.4);
        double wave = Ease.Bump(t, 0.2, 0.45, 1.9, 2.2);
        p.RootYaw = 0.3 * on;
        p.HeadYaw = 0.25 * on;
        p.GazeX = 0.6 * on;
        p.HappyEyes = Ease.Bump(t, 0.2, 0.5, 2.0, 2.3);
        p.FlipperRaiseL = 1.25 * wave;
        p.FlipperSwingL = 0.35 * wave * Ease.Wave(t, 3.0);
        p.Squash = 0.03 * wave * Ease.Wave(t, 3.0);
        double h = Ease.Bump(t, 0.9, 1.2, 1.8, 2.3);
        if (h > 0.01) p.Sprites.Add(MiniHeart(0.5, 0.5 + 0.4 * Ease.Smooth(t, 0.9, 2.3), 0.26 * h, h));
        return p.ToPose();
    }
}
