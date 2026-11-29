using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of WinkReaction.swift: hop with a sly tilt, squint wink, finger-gun flipper, sparkles and a tiny heart.</summary>
public sealed class WinkReaction : IPetReaction
{
    public static string Name => "wink";
    public static string Title => "Wink";
    public static double Duration => 2.2;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var a1 = Ease.Clamp01((t - 0.4) / 0.55);
        var a2 = Ease.Clamp01((t - 1.15) / 0.35);
        var hop = (t > 0.4 && t < 0.95 ? Sin(Pi * a1) : 0) + 0.5 * (t > 1.15 && t < 1.5 ? Sin(Pi * a2) : 0);
        p.RootY = 0.13 * hop;
        var crouch = Ease.Bump(t, 0.1, 0.38, 0.4, 0.46);
        var land = Ease.Bump(t, 0.93, 1.02, 1.05, 1.2) + 0.6 * Ease.Bump(t, 1.48, 1.54, 1.58, 1.7);
        var stretch = Ease.Bump(t, 0.4, 0.55, 0.7, 0.85) + 0.5 * Ease.Bump(t, 1.15, 1.25, 1.3, 1.4);
        p.Squash = -0.09 * crouch + 0.1 * stretch - 0.08 * land;
        var tilt = Ease.Bump(t, 0.3, 0.55, 1.6, 2.0);
        p.HeadRoll = -0.45 * tilt + 0.04 * tilt * Ease.Wave(t, hz: 2.5);
        p.HeadYaw = 0.16 * tilt;
        p.HeadPitch = -0.05 * tilt;
        p.RootRoll = 0.06 * tilt;
        var close = Ease.Bump(t, 0.5, 0.6, 1.0, 1.15);
        var pop = Ease.Bump(t, 1.12, 1.2, 1.3, 1.5);
        p.EyeOpen = 1 - 0.88 * close + 0.12 * pop;
        p.HappyEyes = 0.85 * Ease.Bump(t, 0.54, 0.62, 0.98, 1.1);
        var aim = Ease.Bump(t, 0.35, 0.65, 1.5, 1.9);
        var recoil = Ease.Bump(t, 1.0, 1.06, 1.1, 1.25);
        p.FlipperRaiseL = 1.12 * aim + 0.12 * recoil + 0.05 * aim * Ease.Wave(t, hz: 4);
        p.FlipperRaiseR = -0.15 * Ease.Bump(t, 0.4, 0.6, 1.4, 1.7);
        p.BeakOpen = 0.06 * Ease.Bump(t, 0.4, 0.55, 1.5, 1.8);
        p.FeetLiftL = 0.05 * hop; p.FeetLiftR = 0.05 * hop;

        var s = new List<ReactionSprite>();
        var fl = Ease.Bump(t, 0.52, 0.62, 0.95, 1.25);
        if (fl > 0.01)
        {
            var tw = 0.8 + 0.2 * Ease.Wave(t, hz: 5);
            s.Add(Spr(Sparkle, anchor: Head, x: 0.62, y: 0.3, z: 0.75,
                      size: 0.6 * (0.5 + 0.5 * fl) * tw, rotation: 0.4 * (t - 0.5), alpha: fl));
            s.Add(Spr(Sparkle, anchor: Head, x: 1.0, y: 0.7, z: 0.6,
                      size: 0.32 * fl, rotation: -0.3 + t, alpha: fl * 0.9));
            s.Add(Spr(Sparkle, anchor: Head, x: 0.95, y: 0.0, z: 0.6,
                      size: 0.26 * fl, rotation: t * 0.8, alpha: fl * 0.85));
            s.Add(Spr(Sparkle, anchor: Head, x: 0.35, y: 0.7, z: 0.7,
                      size: 0.2 * fl * tw, alpha: fl * 0.8));
        }
        var bu = (t - 1.02) / 0.45;
        if (bu > 0 && bu < 1)
        {
            var fade = Ease.Smooth(bu, 0, 0.15) * (1 - Ease.Smooth(bu, 0.5, 1));
            s.Add(Spr(Star, anchor: Root, x: 1.2 + 0.1 * bu, y: 1.55 + 0.1 * bu, z: 0.7,
                      size: 0.38 * (0.5 + 0.5 * Ease.Smooth(bu, 0, 0.3)), rotation: bu * 2, alpha: fade));
            s.Add(Spr(Sparkle, anchor: Root, x: 1.35, y: 1.8 + 0.1 * bu, z: 0.7,
                      size: 0.2 * (1 - bu), alpha: fade));
        }
        var u = (t - 1.3) / 0.8;
        if (u > 0 && u < 1)
        {
            var fade = Ease.Smooth(u, 0, 0.15) * (1 - Ease.Smooth(u, 0.55, 1));
            s.Add(Spr(Heart, anchor: Head, x: 0.55 + 0.15 * u, y: 0.5 + 0.9 * u, z: 0.5,
                      size: 0.34 * (0.5 + 0.5 * Ease.Smooth(u, 0, 0.25)), rotation: -0.25 + 0.2 * Sin(u * 6), alpha: fade));
            s.Add(Spr(Star, anchor: Head, x: -0.75 - 0.1 * u, y: 0.5 + 0.7 * u, z: 0.5,
                      size: 0.2 * (0.5 + 0.5 * Ease.Smooth(u, 0, 0.25)), rotation: 1.2 * u, alpha: fade * 0.9));
        }
        p.Sprites = Keep(s, 0.01, 0.01);
        return p.ToPose();
    }
}
