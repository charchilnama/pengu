using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of LoveReaction.swift: smitten, flippers clasp a pulsing heart, hearts and sparkles drift around the head.</summary>
public sealed class LoveReaction : IPetReaction
{
    public static string Name => "love";
    public static string Title => "Love";
    public static double Duration => 3.4;

    static double Beat(double t, double c) => Ease.Smooth(t, c - 0.12, c) * (1 - Ease.Smooth(t, c, c + 0.28));

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var on = Ease.Bump(t, 0.0, 0.4, 2.9, 3.4);
        p.HappyEyes = Ease.Bump(t, 0.1, 0.4, 2.95, 3.3);
        var sway = Ease.Wave(t, hz: 0.7, phase: -0.4);
        p.HeadRoll = on * (0.28 + 0.07 * sway);
        p.HeadPitch = -0.08 * on;
        p.HeadYaw = 0.08 * on * sway;
        p.RootRoll = on * (-0.06 + 0.06 * sway);
        p.RootX = on * 0.04 * sway;
        p.BodyLean = 0.04 * on;
        double b1 = Beat(t, 1.0), b2 = Beat(t, 1.55);
        var b = b1 + b2;
        p.Squash = 0.07 * b - 0.02 * on;
        p.RootY = 0.02 * b;
        var wind = Ease.Bump(t, 0.1, 0.35, 0.4, 0.6);
        var clasp = Ease.Bump(t, 0.4, 0.85, 2.2, 2.7);
        var flutter = Ease.Bump(t, 1.2, 1.4, 2.0, 2.2) * Ease.Wave(t, hz: 3.5);
        var r = 0.3 * wind - 0.95 * clasp + 0.07 * flutter;
        p.FlipperRaiseL = r;
        p.FlipperRaiseR = r;
        p.FlipperSwingL = 0.55 * clasp;
        p.FlipperSwingR = 0.55 * clasp;
        p.BeakOpen = 0.04 * on;
        p.FeetLiftL = 0.012 * on * Max(0, sway);
        p.FeetLiftR = 0.012 * on * Max(0, -sway);

        var s = new List<ReactionSprite>();
        var halo = Ease.Bump(t, 0.1, 0.6, 2.9, 3.4);
        s.Add(Spr(Glow, anchor: Root, x: 0, y: 1.5, z: -0.3, size: 2.6,
                  alpha: 0.42 * halo * (0.85 + 0.15 * Ease.Wave(t, hz: 1.4)),
                  tint: Rgb(1.0, 0.55, 0.75), front: false));
        var pop = Ease.Smooth(t, 0.7, 1.0);
        var held = 1 - Ease.Smooth(t, 2.3, 3.0);
        if (pop > 0.01 && held > 0.01)
        {
            var pulse = 1 + 0.22 * b1 + 0.22 * b2;
            var over = 1 + 0.3 * Sin(Pi * Ease.Clamp01((t - 0.7) / 0.3));
            var flt = Ease.Smooth(t, 2.2, 3.0);
            s.Add(Spr(Heart, anchor: Root, x: 0, y: 0.95 + 0.15 * pop + 0.9 * flt, z: 0.95,
                      size: 0.5 * pop * pulse * over, rotation: 0.1 * sway, alpha: held));
            for (int k = 0; k < 4; k++)
            {
                var u = (t - 0.95) / 0.5;
                if (!(u > 0 && u < 1)) continue;
                var a = (double)k * Pi / 2 + Pi / 4;
                var rr = 0.35 + 0.35 * u;
                s.Add(Spr(Sparkle, anchor: Root, x: rr * Cos(a), y: 1.1 + rr * Sin(a), z: 1.0,
                          size: 0.2 * (1 - u), rotation: u * 2, alpha: 1 - u));
            }
        }
        for (int i = 0; i < 13; i++)
        {
            var start = 0.8 + (double)i * 0.1 + 0.06 * Hash.Signed(i * 7 + 1);
            var life = 1.0 + 0.3 * Hash.Unit(i * 7 + 2);
            var u = (t - start) / life;
            if (!(u > 0 && u < 1)) continue;
            double side = (i % 2 == 0) ? 1 : -1;
            var x0 = side * (0.55 + 0.5 * Hash.Unit(i * 7 + 3));
            var drift = 0.25 * Hash.Signed(i * 7 + 4) * u + 0.12 * Sin(u * 6 + (double)i);
            var size = 0.18 + 0.22 * Hash.Unit(i * 7 + 5);
            var fade = Ease.Smooth(u, 0, 0.15) * (1 - Ease.Smooth(u, 0.65, 1));
            s.Add(Spr(Heart, anchor: Head, x: x0 + drift, y: -0.2 + 1.9 * u, z: 0.5,
                      size: size * (0.6 + 0.4 * Ease.Smooth(u, 0, 0.2)),
                      rotation: 0.35 * Hash.Signed(i * 7 + 6) + 0.15 * Sin(u * 8 + (double)i), alpha: fade));
        }
        for (int i = 0; i < 9; i++)
        {
            var start = 0.5 + (double)i * 0.24;
            var life = 0.8 + 0.3 * Hash.Unit(i * 11 + 1);
            var u = (t - start) / life;
            if (!(u > 0 && u < 1)) continue;
            var ang = Hash.Unit(i * 11 + 2) * 2 * Pi + u * 1.6;
            var rr = 0.95 + 0.25 * Hash.Unit(i * 11 + 3);
            var tw = 0.5 + 0.5 * Sin(u * 14 + (double)i);
            var fade = Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.7, 1));
            s.Add(Spr(Sparkle, anchor: Head, x: rr * Cos(ang), y: 0.35 + 0.7 * Sin(ang) + 0.2 * u, z: 0.55,
                      size: (0.2 + 0.18 * Hash.Unit(i * 11 + 4)) * (0.6 + 0.4 * tw),
                      rotation: u * 2, alpha: fade * (0.6 + 0.4 * tw)));
        }
        p.Sprites = Keep(s, 0.01, 0.01);
        return p.ToPose();
    }
}
