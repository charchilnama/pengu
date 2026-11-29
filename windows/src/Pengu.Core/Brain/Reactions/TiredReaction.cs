using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of TiredReaction.swift: droopy eyes, a big yawn, an eye rub, nodding off with a jolt, Zzz.</summary>
public sealed class TiredReaction : IPetReaction
{
    public static string Name => "tired";
    public static string Title => "Tired";
    public static double Duration => 4.9;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var on = Ease.Bump(t, 0.0, 0.5, 4.3, 4.9);
        var yawn = Ease.Bump(t, 0.5, 1.2, 2.0, 2.4);
        var inhale = Ease.Bump(t, 0.4, 0.9, 1.0, 1.2);
        double Nod(double a, double depth) => depth * Ease.Smooth(t, a, a + 0.55) * (1 - Ease.Smooth(t, a + 0.55, a + 0.7));
        var nods = Nod(3.0, 0.4) + Nod(3.85, 0.26);
        var jolt = Ease.Bump(t, 3.55, 3.62, 3.66, 3.9);
        var rub = Ease.Bump(t, 2.45, 2.8, 3.0, 3.3);

        p.HeadPitch = 0.1 * on - 0.46 * yawn + nods - 0.16 * jolt;
        p.HeadRoll = 0.07 * on * Ease.Wave(t, hz: 0.35) + 0.04 * nods + 0.12 * rub;
        p.BodyLean = 0.04 * on - 0.04 * yawn + 0.05 * nods - 0.04 * jolt;
        p.RootY = -0.02 * on - 0.012 * nods + 0.02 * yawn + 0.03 * jolt;
        p.Squash = -0.06 * on + 0.06 * inhale + 0.04 * yawn + 0.05 * jolt;
        p.BeakOpen = 1.15 * Ease.Bump(t, 0.6, 1.2, 1.95, 2.35);

        var slowBlink = Ease.Bump(t, 2.35, 2.5, 2.6, 2.8);
        var wideJolt = Ease.Bump(t, 3.55, 3.62, 3.7, 3.85);
        p.EyeOpen = Max(0.05, 1 - 0.5 * on - 0.25 * nods - 0.45 * yawn - 0.3 * slowBlink - 0.4 * rub + 0.5 * wideJolt);
        p.GazeY = -0.3 * on;

        var rubWave = rub * Ease.Wave(t, hz: 2.2);
        p.FlipperRaiseL = -0.2 * on + 0.45 * yawn + 0.1 * inhale + 0.95 * rub + 0.12 * rubWave;
        p.FlipperRaiseR = -0.2 * on + 0.45 * yawn + 0.1 * inhale;
        p.FlipperSwingL = 0.05 * on * Ease.Wave(t, hz: 0.5) + 0.3 * rub;
        p.FlipperSwingR = 0.05 * on * Ease.Wave(t, hz: 0.5, phase: 0.8);

        var exhale = Ease.Bump(t, 4.2, 4.45, 4.6, 4.9);
        p.Squash += -0.05 * exhale;
        p.BeakOpen += 0.3 * exhale;
        p.HeadPitch += 0.05 * exhale;

        var pu = (t - 1.6) / 1.0;
        if (pu > 0 && pu < 1)
        {
            var a = Ease.Smooth(pu, 0, 0.2) * (1 - Ease.Smooth(pu, 0.55, 1));
            p.Sprites.Add(Spr(Puff, anchor: Head, x: 0.2 + 0.6 * pu, y: 0.25 + 0.5 * pu, z: 0.8, size: 0.65 + 0.45 * pu, alpha: a));
        }
        for (int i = 0; i < 3; i++)
        {
            var u = (t - (2.9 + 0.42 * (double)i)) / 1.15;
            if (!(u > 0 && u < 1)) continue;
            var a = Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.65, 1));
            p.Sprites.Add(Spr(Zzz, anchor: Head, x: 0.5 + 0.22 * (double)i + 0.08 * Ease.Wave(t, hz: 1, phase: (double)i * 2),
                              y: 0.55 + 0.95 * u, z: 0.3, size: 0.4 + 0.25 * u + 0.05 * (double)i,
                              rotation: -0.15 + 0.1 * (double)i, alpha: a));
        }
        var fu = (t - 4.25) / 0.6;
        if (fu > 0 && fu < 1)
        {
            var a = Ease.Smooth(fu, 0, 0.25) * (1 - Ease.Smooth(fu, 0.5, 1));
            p.Sprites.Add(Spr(Puff, anchor: Head, x: -0.1 - 0.4 * fu, y: -0.1 + 0.2 * fu, z: 0.8, size: 0.35 + 0.2 * fu, alpha: 0.75 * a));
        }
        var ju = (t - 3.58) / 0.35;
        if (ju > 0 && ju < 1)
        {
            for (int k = 0; k < 2; k++)
            {
                double sd = k == 0 ? 1 : -1;
                p.Sprites.Add(Spr(Sparkle, anchor: Head, x: sd * (0.75 + 0.2 * ju), y: 0.5, z: 0.4,
                                  size: 0.22 * (1 - ju), rotation: sd * ju, alpha: 1 - ju));
            }
        }
        return p.ToPose();
    }
}
