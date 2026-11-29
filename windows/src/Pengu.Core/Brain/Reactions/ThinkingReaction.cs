using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of ThinkingReaction.swift: the thinker pose, a thought bubble with "?", "..." then a lightbulb "aha!".</summary>
public sealed class ThinkingReaction : IPetReaction
{
    public static string Name => "thinking";
    public static string Title => "Thinking";
    public static double Duration => 4.6;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var settle = Ease.Smooth(t, 0.0, 0.6);
        var ponder = settle * (1 - Ease.Smooth(t, 3.0, 3.35));
        var sway = Ease.Wave(t, hz: 0.4) * ponder;
        var pace = Ease.Wave(t, hz: 0.55, phase: 0.5) * ponder;
        var dip = Ease.Bump(t, 2.95, 3.12, 3.12, 3.3);
        var hop = Ease.Bump(t, 3.3, 3.5, 3.55, 3.9);
        var up = Ease.Bump(t, 3.25, 3.5, 3.8, 4.4);

        p.HeadRoll = 0.3 * ponder + 0.05 * sway;
        p.HeadPitch = -0.1 * ponder + 0.03 * Ease.Wave(t, hz: 0.6, phase: 1) * ponder;
        p.HeadYaw = 0.16 * ponder + 0.05 * sway;
        p.GazeX = 0.55 * ponder;
        p.GazeY = 0.55 * ponder;
        var hand = Ease.Smooth(t, 0.2, 0.9) * (1 - Ease.Smooth(t, 3.0, 3.3));
        var tap = 0.05 * Ease.Wave(t, hz: 1.1) * hand;
        p.FlipperRaiseL = 0.72 * hand + tap;
        p.FlipperSwingL = 1.0 * hand;
        p.FlipperRaiseR = -0.25 * ponder;
        p.RootRoll = -0.09 * ponder + 0.03 * sway;
        p.BodyLean = 0.05 * ponder;
        p.RootX = 0.05 * pace;
        p.RootYaw = 0.06 * pace;
        var blink = Ease.Bump(t, 1.75, 1.95, 2.0, 2.25);
        p.EyeOpen = 1 - (0.08 + 0.92 * blink) * ponder;
        p.Squash = -0.07 * dip + 0.12 * up;
        p.RootY = 0.1 * hop;
        if (t > 3.0) p.EyeOpen = 1.0 + 0.15 * up;
        p.BeakOpen = 0.1 * Ease.Bump(t, 3.3, 3.4, 3.6, 3.8);
        p.FlipperRaiseL += 0.55 * up;
        p.FlipperRaiseR += 0.6 * up;

        var s = new List<ReactionSprite>();
        double bx = 1.05, by = 1.35;
        var bubble = Ease.Smooth(t, 0.35, 0.8) * (1 - Ease.Smooth(t, 4.05, 4.4));
        for (int i = 0; i < 3; i++)
        {
            var a = Ease.Smooth(t, 0.2 + 0.12 * (double)i, 0.45 + 0.12 * (double)i) * (1 - Ease.Smooth(t, 4.0, 4.3));
            var f = (double)i;
            s.Add(Spr(ThoughtDot, x: 0.3 + 0.2 * f, y: 0.55 + 0.2 * f, z: 0.2, size: 0.12 + 0.04 * f, alpha: a));
        }
        for (int i = 0; i < 2; i++)
        {
            var a = Ease.Smooth(t, 0.9 + 0.15 * (double)i, 1.15 + 0.15 * (double)i) * (1 - Ease.Smooth(t, 3.0, 3.3));
            s.Add(Spr(ThoughtDot, x: -0.45 - 0.2 * (double)i, y: 0.75 + 0.18 * (double)i, z: 0.2,
                      size: 0.09 + 0.03 * (double)i, alpha: a * 0.8 + 0, tint: Rgb(0.8, 0.85, 1)));
        }
        var bob = 0.03 * Ease.Wave(t, hz: 0.5);
        var pop = 0.8 + 0.2 * Ease.Smooth(t, 0.35, 0.8);
        s.Add(Spr(ThoughtBubble, x: bx, y: by + bob, z: 0.3, size: 1.3 * pop, alpha: bubble));
        double G(double a, double b) => Ease.Bump(t, a, a + 0.15, b - 0.15, b);
        double qA = G(0.8, 1.95), eA = G(1.9, 3.0), bA = G(3.05, 4.2);
        var wob = 0.1 * Ease.Wave(t, hz: 1.0);
        s.Add(Spr(Question, x: bx, y: by + bob + 0.02, z: 0.4, size: 0.65, rotation: wob, alpha: qA));
        var q2 = G(1.3, 2.3);
        s.Add(Spr(Question, x: -0.55, y: 1.15 + 0.1 * Ease.Wave(t, hz: 0.7), z: 0.4, size: 0.3,
                  rotation: -0.25 + wob, alpha: q2 * 0.8));
        s.Add(Spr(Ellipsis, x: bx, y: by + bob + 0.02, z: 0.4,
                  size: 0.36 * (1 + 0.06 * Ease.Wave(t, hz: 1.6)), alpha: eA));
        var ahaT = t - 3.05;
        if (ahaT > 0 && bA > 0)
        {
            var flash = Ease.Bump(t, 3.05, 3.2, 3.4, 4.2);
            var gl = 1 + 0.1 * Ease.Wave(t, hz: 3);
            s.Add(Spr(Glow, x: bx, y: by + bob, z: 0.35, size: 2.6 * gl, alpha: 0.75 * flash, tint: Rgb(1, 0.95, 0.55)));
            s.Add(Spr(Glow, anchor: Head, x: 0, y: 0.1, z: 0.1, size: 2.4, alpha: 0.28 * flash,
                      tint: Rgb(1, 0.95, 0.6), front: false));
            var sc = 0.62 + 0.28 * Ease.Bump(t, 3.05, 3.25, 3.3, 3.6) + 0.04 * Ease.Wave(t, hz: 4);
            s.Add(Spr(Lightbulb, x: bx, y: by + bob + 0.02, z: 0.45, size: sc, alpha: bA));
            for (int i = 0; i < 12; i++)
            {
                var born = 3.15 + 0.045 * (double)i;
                var u = (t - born) / 1.0;
                if (!(u > 0 && u < 1)) continue;
                var ang = (double)i / 12 * 2 * Pi + Hash.Signed(i) * 0.25;
                var r = 0.4 + (0.5 + 0.35 * Hash.Unit(i + 20)) * (1 - (1 - u) * (1 - u));
                s.Add(Spr(i % 3 == 0 ? Star : Sparkle, x: Min(1.6, bx + Cos(ang) * r), y: by + 0.05 + Sin(ang) * r * 0.9, z: 0.5,
                          size: (0.3 + 0.12 * Hash.Unit(i + 40)) * (1 - 0.5 * u), rotation: ang + u * 2,
                          alpha: (1 - u) * (0.7 + 0.3 * Ease.Wave(t, hz: 6, phase: (double)i))));
            }
        }
        p.Sprites = Keep(s, 0.002);
        return p.ToPose();
    }
}
