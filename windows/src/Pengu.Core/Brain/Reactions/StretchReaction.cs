using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of StretchReaction.swift: big morning stretch with a yawn, warm glow, sparkle trails and a happy wiggle.</summary>
public sealed class StretchReaction : IPetReaction
{
    public static string Name => "stretch";
    public static string Title => "Stretch";
    public static double Duration => 3.6;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var crouch = Ease.Bump(t, 0.05, 0.4, 0.4, 0.85);
        var rise = Ease.Bump(t, 0.4, 1.4, 2.1, 2.75);
        var yawn = Ease.Bump(t, 0.8, 1.35, 1.95, 2.4);
        var peak = Ease.Bump(t, 1.3, 1.5, 2.0, 2.2);
        var tremble = peak * Ease.Wave(t, hz: 5.5) * 0.012;

        p.Squash = -0.06 * crouch + 0.13 * rise + tremble;
        p.RootY = 0.07 * rise - 0.015 * crouch;
        p.BodyLean = -0.07 * rise + 0.04 * crouch;
        p.FeetRotL = 0.45 * rise; p.FeetRotR = 0.45 * rise;
        p.FeetLiftL = 0.025 * rise; p.FeetLiftR = 0.025 * rise;

        var up = 1.15 * rise - 0.15 * crouch;
        p.FlipperRaiseL = up + tremble * 3; p.FlipperRaiseR = up - tremble * 3;
        p.FlipperSwingL = -0.5 * rise; p.FlipperSwingR = -0.5 * rise;

        p.HeadPitch = -0.38 * yawn + 0.08 * crouch;
        p.HeadRoll = 0.06 * yawn * Ease.Wave(t, hz: 0.8);
        p.BeakOpen = 0.5 * yawn;
        p.EyeOpen = 1 - 0.85 * yawn;

        var settle = Ease.Bump(t, 2.1, 2.4, 2.8, 3.1);
        p.Squash += -0.04 * settle;
        var shake = settle * Ease.Wave(t, hz: 4.5);
        p.FlipperRaiseL += 0.18 * shake; p.FlipperRaiseR -= 0.18 * shake;
        var wig = Ease.Bump(t, 2.7, 2.85, 3.2, 3.5) * Ease.Wave(t, hz: 3.2);
        p.RootRoll = 0.04 * shake + 0.07 * wig;
        p.RootX = 0.03 * wig;
        p.HeadYaw = 0.1 * shake + 0.1 * wig;
        p.Squash += 0.025 * Ease.Bump(t, 2.7, 2.85, 3.2, 3.5) * Ease.Wave(t, hz: 6.4, phase: 1);
        var blink = Ease.Bump(t, 2.55, 2.7, 3.2, 3.4);
        p.EyeOpen = Min(p.EyeOpen, 1 - 0.9 * blink);
        p.HappyEyes = 0.7 * Ease.Bump(t, 2.5, 2.7, 3.2, 3.45);

        var glow = 0.9 * Ease.Bump(t, 0.6, 1.4, 2.2, 3.0) * (1 + 0.08 * Ease.Wave(t, hz: 3, phase: 1));
        if (glow > 0.005)
        {
            p.Sprites.Add(Spr(Glow, anchor: Root, x: 0, y: 1.4, z: -0.3, size: 2.8, alpha: glow,
                              tint: Rgb(1, 0.82, 0.45), front: false));
        }
        var pu = (t - 2.2) / 0.9;
        if (pu > 0 && pu < 1)
        {
            var a = Ease.Smooth(pu, 0, 0.2) * (1 - Ease.Smooth(pu, 0.5, 1));
            p.Sprites.Add(Spr(Puff, anchor: Head, x: 0.2 + 0.45 * pu, y: -0.1 + 0.4 * pu, z: 0.8,
                              size: 0.42 + 0.3 * pu, alpha: 0.9 * a));
        }
        for (int c = 0; c < 4; c++)
        {
            double side = c % 2 == 0 ? 1 : -1;
            var x0 = side * (0.9 + 0.3 * Hash.Unit(c * 5 + 1));
            var birth = 1.4 + 0.22 * (double)c;
            for (int k = 0; k < 4; k++)
            {
                var u = (t - (birth + 0.09 * (double)k)) / 0.8;
                if (!(u > 0 && u < 1)) continue;
                var a = Ease.Smooth(u, 0, 0.15) * (1 - Ease.Smooth(u, 0.4, 1)) * (0.6 + 0.4 * Ease.Wave(t, hz: 6, phase: (double)(c + k)));
                var sz = (0.28 - 0.045 * (double)k) * (1 - 0.3 * u);
                p.Sprites.Add(Spr(Sparkle, anchor: Root, x: x0 + 0.1 * Sin(u * 5 + (double)c),
                                  y: 1.1 + 1.6 * u + 0.1 * Hash.Signed(c * 5 + 2), z: 0.4,
                                  size: sz, rotation: u * 1.5, alpha: a));
            }
        }
        for (int i = 0; i < 3; i++)
        {
            var u = (t - (2.7 + 0.12 * (double)i)) / 0.6;
            if (!(u > 0 && u < 1)) continue;
            var a = Ease.Smooth(u, 0, 0.2) * (1 - Ease.Smooth(u, 0.55, 1)) * (0.6 + 0.4 * Ease.Wave(t, hz: 6, phase: (double)i));
            var side = i == 1 ? -1.0 : 1.0;
            p.Sprites.Add(Spr(Sparkle, anchor: Head, x: side * (0.65 + 0.2 * Hash.Unit(i)),
                              y: 0.35 + 0.3 * (double)i + 0.2 * u, z: 0.4,
                              size: 0.3 + 0.08 * (double)(i % 2), rotation: u * 1.2, alpha: a));
        }
        p.Sprites = Keep(p.Sprites, 0.01, 0.01);
        return p.ToPose();
    }
}
