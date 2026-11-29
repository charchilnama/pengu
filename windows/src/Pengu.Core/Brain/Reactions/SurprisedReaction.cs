using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of SurprisedReaction.swift: an "!" with impact lines, sweat drops, a stretched jump and a dusty landing.</summary>
public sealed class SurprisedReaction : IPetReaction
{
    public static string Name => "surprised";
    public static string Title => "Surprised";
    public static double Duration => 2.2;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var hit = Ease.Smooth(t, 0.0, 0.07);
        var hold = 1 - Ease.Smooth(t, 1.0, 1.7);
        var s = hit * hold;
        var air = Ease.Bump(t, 0.0, 0.1, 0.22, 0.45);
        var land = Ease.Bump(t, 0.4, 0.47, 0.5, 0.72);
        var tremor = 0.015 * s * Ease.Wave(t, hz: 16) * Ease.Smooth(t, 0.2, 0.3);

        p.RootY = 0.1 * air;
        p.Squash = 0.14 * air - 0.12 * land + 0.03 * s;
        p.BodyLean = -0.08 * s;
        p.RootRoll = tremor;
        p.HeadPitch = -0.22 * s;
        p.HeadRoll = 0.04 * s * Ease.Wave(t, hz: 14) * Ease.Smooth(t, 0.25, 0.35);
        p.GazeY = 0.1 * s;

        var blink = Ease.Bump(t, 1.6, 1.74, 1.8, 1.95);
        p.EyeOpen = 1 + 0.15 * s - 0.95 * blink;
        p.BeakOpen = 0.3 * Ease.Smooth(t, 0.0, 0.08) * (1 - Ease.Smooth(t, 1.2, 1.6));

        var over = 1 + 0.18 * Ease.Bump(t, 0.06, 0.12, 0.16, 0.3);
        p.FlipperRaiseL = 1.1 * s * over;
        p.FlipperRaiseR = 1.1 * s * over;
        p.FlipperSwingL = -0.15 * s;
        p.FlipperSwingR = -0.15 * s;
        p.FeetLiftL = 0.05 * air; p.FeetLiftR = 0.05 * air;
        p.FeetRotL = 0.25 * air; p.FeetRotR = 0.25 * air;

        p.Sprites = Sprites(t);
        return p.ToPose();
    }

    static List<ReactionSprite> Sprites(double t)
    {
        var o = new List<ReactionSprite>();
        var tr = Ease.Smooth(t, 0.3, 0.4);
        var fl = t - 0.0;
        if (fl >= 0 && fl < 0.22)
        {
            var u = fl / 0.22;
            o.Add(Spr(Glow, anchor: Head, y: 0.6, z: 0.2, size: 2.6 + 0.6 * u,
                      alpha: 0.9 * Ease.Smooth(u, 0, 0.15) * (1 - Ease.Smooth(u, 0.15, 1)), front: false));
        }
        var ex = Ease.Bump(t, 0.02, 0.1, 1.4, 1.8);
        if (ex > 0.01)
        {
            var pop = 1 + 0.4 * Ease.Bump(t, 0.03, 0.1, 0.12, 0.3);
            o.Add(Spr(Exclamation, anchor: Head, x: 0.05 + 0.02 * Ease.Wave(t, hz: 16) * tr,
                      y: 1.3 + 0.05 * Ease.Smooth(t, 0, 0.15), z: 0.3, size: 1.0 * pop * (0.6 + 0.4 * Ease.Smooth(t, 0, 0.08)),
                      rotation: 0.06 * Ease.Wave(t, hz: 16) * tr, alpha: ex));
        }
        var ia = t - 0.04;
        if (ia > 0 && ia < 0.6)
        {
            var u = ia / 0.6;
            var grow = 1 - (1 - u) * (1 - u);
            o.Add(Spr(Impact, anchor: Head, x: 0.05, y: 1.35, z: 0.2, size: 1.1 + 0.8 * grow, alpha: 1 - Ease.Smooth(u, 0.3, 1)));
            o.Add(Spr(Impact, anchor: Head, x: 0.05, y: 1.35, z: 0.19, size: 1.4 + 0.9 * grow, rotation: 0.5, alpha: 0.7 * (1 - Ease.Smooth(u, 0.2, 0.9))));
            o.Add(Spr(Impact, anchor: Head, x: 0.05, y: 1.35, z: 0.18, size: 0.8 + 1.4 * grow, rotation: 0.25, alpha: 0.6 * (1 - Ease.Smooth(u, 0.1, 0.7))));
        }
        var sw = t - 0.12;
        if (sw > 0 && sw < 0.9)
        {
            var u = sw / 0.9;
            o.Add(Spr(SweatDrop, anchor: Head, x: 0.7 + 0.5 * u, y: 0.5 + 0.7 * u - 1.6 * u * u,
                      z: 0.5, size: 0.4 * (1 - 0.3 * u), alpha: Ease.Smooth(u, 0, 0.1) * (1 - Ease.Smooth(u, 0.7, 1))));
        }
        var sw2 = t - 0.3;
        if (sw2 > 0 && sw2 < 0.8)
        {
            var u = sw2 / 0.8;
            o.Add(Spr(SweatDrop, anchor: Head, x: -0.7 - 0.4 * u, y: 0.4 + 0.6 * u - 1.4 * u * u,
                      z: 0.5, size: 0.32, alpha: Ease.Smooth(u, 0, 0.1) * (1 - Ease.Smooth(u, 0.7, 1))));
        }
        var a = t - 0.44;
        if (a > 0 && a < 0.75)
        {
            var u = a / 0.75;
            var g = 1 - (1 - u) * (1 - u);
            foreach (var side in new[] { -1.0, 1.0 })
            {
                o.Add(Spr(Puff, anchor: Root, x: side * (0.4 + 0.65 * g), y: 0.12 + 0.2 * g, z: 0.65,
                          size: 0.3 + 0.4 * g, alpha: 0.95 * (1 - Ease.Smooth(u, 0.25, 1))));
                o.Add(Spr(Puff, anchor: Root, x: side * (0.2 + 0.4 * g), y: 0.1 + 0.1 * g, z: 0.7,
                          size: 0.22 + 0.3 * g, alpha: 0.8 * (1 - Ease.Smooth(u, 0.2, 0.9))));
            }
        }
        return o;
    }
}
