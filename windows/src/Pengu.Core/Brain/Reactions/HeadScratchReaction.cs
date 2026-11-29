using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of HeadScratchReaction.swift: puzzled scratch, "hmm" bubble, two "?" and a sweat drop.</summary>
public sealed class HeadScratchReaction : IPetReaction
{
    public static string Name => "head-scratch";
    public static string Title => "Scratch head";
    public static double Duration => 3.4;

    static double PopIn(double t, double s, double e)
    {
        var u = Ease.Clamp01((t - s) / 0.32);
        var over = u < 1 ? (1 - Pow(1 - u, 3)) * (1 + 0.25 * Sin(u * Pi)) : 1;
        return over * (1 - Ease.Smooth(t, e, e + 0.3));
    }

    static readonly (double s, double e, double x, double y, double sz, double ph)[] Qs =
        [(1.15, 2.9, 0.55, 1.35, 0.7, 0), (1.6, 2.85, 0.95, 0.85, 0.5, 1.7)];

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var up = Ease.Bump(t, 0.05, 0.55, 2.7, 3.15);
        var scratchEnv = Ease.Bump(t, 0.65, 0.85, 2.3, 2.6);
        var tilt = Ease.Bump(t, 0.1, 0.65, 2.8, 3.25);
        var scr = Ease.Wave(t, hz: 4.5);

        p.FlipperRaiseL = 1.19 * up + 0.1 * scratchEnv * scr;
        p.FlipperSwingL = 0.9 * up + 0.3 * scratchEnv * Ease.Wave(t, hz: 4.5, phase: 1.4);
        p.HeadRoll = -0.48 * tilt + 0.07 * scratchEnv * scr;
        p.HeadYaw = 0.15 * tilt;
        p.HeadPitch = -0.1 * tilt;
        p.GazeX = 0.3 * tilt - 0.35 * Ease.Bump(t, 1.4, 1.7, 1.9, 2.3);
        p.GazeY = -0.55 * tilt;
        p.BodyLean = -0.02 * tilt;
        p.RootRoll = -0.05 * tilt;
        p.RootX = 0.02 * scratchEnv * scr;
        p.Squash = -0.01 * tilt;
        p.EyeOpen = 1 + 0.06 * tilt;
        p.BeakOpen = 0.1 * Ease.Bump(t, 1.0, 1.08, 1.15, 1.23) + 0.08 * Ease.Bump(t, 1.5, 1.58, 1.65, 1.73);
        var blink = Ease.Bump(t, 2.95, 3.08, 3.12, 3.28);
        p.EyeOpen *= 1 - 0.95 * blink;

        var s = new List<ReactionSprite>();
        var hm = PopIn(t, 0.8, 2.75);
        if (hm > 0.01)
        {
            s.Add(Spr(Hmm, x: -0.55, y: 1.0 + 0.04 * Ease.Wave(t, hz: 0.8), z: 0.7,
                      size: 0.65 * hm, rotation: 0.1 + 0.03 * Ease.Wave(t, hz: 1.3), alpha: Min(1, hm)));
        }
        foreach (var q in Qs)
        {
            var k = PopIn(t, q.s, q.e);
            if (k > 0.01)
            {
                var w = 0.3 * Ease.Wave(t, hz: 2.2, phase: q.ph) * Ease.Smooth(t, q.s, q.s + 0.4);
                s.Add(Spr(Question, x: q.x, y: q.y + 0.05 * Ease.Wave(t, hz: 1.1, phase: q.ph),
                          z: 0.7, size: q.sz * k, rotation: w, alpha: Min(1, k)));
            }
        }
        double sd0 = 0.9, sdU = (t - sd0) / 1.5;
        if (sdU > 0 && sdU < 1)
        {
            var a = Ease.Smooth(sdU, 0, 0.15) * (1 - Ease.Smooth(sdU, 0.7, 1));
            s.Add(Spr(SweatDrop, x: -0.72, y: 0.55 - 0.45 * sdU * sdU, z: 0.6,
                      size: 0.4 * (0.6 + 0.4 * Ease.Smooth(sdU, 0, 0.2)), alpha: a));
        }
        p.Sprites = s;
        return p.ToPose();
    }
}
