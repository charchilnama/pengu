using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of ShiverReaction.swift: fake-cold hunch and tremble, "brrr", snowflakes, breath puffs, a shake-off.</summary>
public sealed class ShiverReaction : IPetReaction
{
    public static string Name => "shiver";
    public static string Title => "Shiver";
    public static double Duration => 3.0;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var tuck = Ease.Bump(t, 0.0, 0.35, 2.0, 2.4);
        var trem = Ease.Bump(t, 0.3, 0.8, 1.8, 2.05);
        var shake = Ease.Bump(t, 1.95, 2.05, 2.3, 2.55);
        var sighIn = Ease.Bump(t, 2.4, 2.55, 2.55, 2.65);
        var sigh = Ease.Bump(t, 2.6, 2.7, 2.75, 3.0);

        var f12 = Ease.Wave(t, hz: 12);
        var f9 = Ease.Wave(t, hz: 9, phase: 1.3);
        var chatter = 0.5 + 0.5 * Ease.Wave(t, hz: 10);
        var brr = Ease.Wave(t, hz: 7);

        p.RootRoll = 0.06 * trem * f12 + 0.14 * shake * brr;
        p.RootX = 0.025 * trem * f9 + 0.05 * shake * Ease.Wave(t, hz: 7, phase: 1.6);
        p.RootYaw = 0.1 * shake * Ease.Wave(t, hz: 7, phase: 0.8);
        p.Squash = -0.08 * tuck + 0.05 * trem * Ease.Wave(t, hz: 12, phase: 2) + 0.07 * sighIn - 0.06 * sigh;
        p.BodyLean = 0.07 * tuck - 0.05 * sigh;
        p.RootY = -0.012 * tuck + 0.015 * sighIn + 0.012 * trem * Max(0, Ease.Wave(t, hz: 12, phase: 1));

        p.HeadRoll = 0.06 * trem * f12 + 0.2 * shake * Ease.Wave(t, hz: 7, phase: 0.4);
        p.HeadYaw = 0.25 * shake * Ease.Wave(t, hz: 7, phase: 0.9);
        p.HeadPitch = 0.1 * tuck - 0.15 * sighIn + 0.12 * sigh;

        p.EyeOpen = Max(0.05, 1 - 0.65 * tuck - 0.3 * shake * (1 - tuck) - 0.3 * sigh);
        p.BeakOpen = 0.18 * trem * chatter + 0.2 * sigh + 0.12 * shake * chatter;

        var vib = 0.07 * trem * Ease.Wave(t, hz: 14);
        p.FlipperRaiseL = -0.25 * tuck + vib + 0.6 * shake;
        p.FlipperRaiseR = -0.25 * tuck - vib + 0.6 * shake;
        p.FlipperSwingL = 0.35 * tuck + 0.1 * trem * Ease.Wave(t, hz: 13, phase: 1);
        p.FlipperSwingR = 0.35 * tuck + 0.1 * trem * Ease.Wave(t, hz: 13, phase: 2.5);

        p.FeetLiftL = 0.014 * trem * Max(0, Ease.Wave(t, hz: 12));
        p.FeetLiftR = 0.014 * trem * Max(0, Ease.Wave(t, hz: 12, phase: Pi));

        p.Sprites = Sprites(t, trem);
        return p.ToPose();
    }

    static List<ReactionSprite> Sprites(double t, double trem)
    {
        var o = new List<ReactionSprite>();
        var brrA = Ease.Bump(t, 0.35, 0.6, 2.0, 2.3);
        if (brrA > 0.01)
        {
            var amp = 0.04 + 0.08 * trem;
            o.Add(Spr(Brrr, anchor: Head,
                      x: 0.85 + amp * Ease.Wave(t, hz: 16), y: 1.05 + 0.6 * amp * Ease.Wave(t, hz: 13, phase: 1),
                      z: 0.3, size: 0.85, rotation: 0.12 + 0.14 * trem * Ease.Wave(t, hz: 15), alpha: brrA));
        }
        for (int i = 0; i < 14; i++)
        {
            var life = 1.0;
            var birth = 0.45 + (double)i * 0.1 + 0.05 * Hash.Signed(i * 3 + 1);
            var a = t - birth;
            if (!(a > 0 && a < life)) continue;
            var u = a / life;
            double side = i % 2 == 0 ? 1 : -1;
            var x = side * (0.6 + 0.9 * u) + 0.15 * Hash.Signed(i * 7);
            var y = 1.0 + 0.6 * Hash.Unit(i * 5) + 0.6 * u - 0.9 * u * u;
            var alpha = Ease.Smooth(u, 0, 0.12) * (1 - Ease.Smooth(u, 0.7, 1));
            o.Add(Spr(ColdDrop, anchor: Root, x: x, y: y, z: 0.5,
                      size: 0.45 + 0.15 * Hash.Unit(i * 11), rotation: u * 3 * side, alpha: alpha));
        }
        for (int i = 0; i < 12; i++)
        {
            var a = t - (2.0 + (double)i * 0.025);
            var life = 0.6;
            if (!(a > 0 && a < life)) continue;
            var u = a / life;
            var ang = ((double)i / 12) * 2 * Pi + 0.3 * Hash.Signed(i + 40);
            var r = 0.5 + 1.0 * (1 - (1 - u) * (1 - u));
            o.Add(Spr(ColdDrop, anchor: Head, x: Cos(ang) * r, y: 0.1 + Sin(ang) * r * 0.8 - 0.2 * u * u,
                      z: 0.4, size: 0.45 + 0.12 * Hash.Unit(i + 60), rotation: u * 4 * (i % 2 == 0 ? 1 : -1),
                      alpha: 1 - Ease.Smooth(u, 0.5, 1)));
        }
        for (int i = 0; i < 5; i++)
        {
            var life = 0.8;
            var birth = 0.8 + (double)i * 0.25;
            var a = t - birth;
            if (!(a > 0 && a < life && birth < 2.0)) continue;
            var u = a / life;
            o.Add(Spr(Puff, anchor: Head, x: 0.3 + 0.6 * u + 0.05 * Hash.Signed(i), y: -0.25 + 0.45 * u,
                      z: 0.75, size: 0.3 + 0.3 * u, alpha: Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.5, 1))));
        }
        var sa = t - 2.6;
        if (sa > 0 && sa < 0.39)
        {
            var u = sa / 0.4;
            o.Add(Spr(Puff, anchor: Head, x: 0.4 + 0.5 * u, y: -0.3 + 0.2 * u, z: 0.75,
                      size: 0.4 + 0.4 * u, alpha: Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.5, 1))));
        }
        return o;
    }
}
