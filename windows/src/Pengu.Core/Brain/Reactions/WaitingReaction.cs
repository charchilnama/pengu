using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of WaitingReaction.swift: foot taps, crossed flippers, a filling "..." bubble, a sigh, a hopeful perk-up.</summary>
public sealed class WaitingReaction : IPetReaction
{
    public static string Name => "waiting";
    public static string Title => "Waiting";
    public static double Duration => 4.6;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var env = Ease.Bump(t, 0.0, 0.3, 4.3, 4.6);

        var tapEnv = Ease.Bump(t, 0.3, 0.45, 2.3, 2.5);
        var tapPh = Max(0, Sin(2 * Pi * 2.4 * t));
        p.FeetLiftR = 0.2 * tapPh * tapEnv;
        p.FeetRotR = -0.5 * tapPh * tapEnv;
        var tap2 = Ease.Bump(t, 3.0, 3.1, 3.7, 3.8);
        var tap2Ph = Max(0, Sin(2 * Pi * 2.4 * t + 1));
        p.FeetLiftL = 0.15 * tap2Ph * tap2;

        p.RootRoll = -0.03 * tapEnv * tapPh + 0.03 * tapEnv;
        p.RootY = -0.02 * tapEnv * (1 - tapPh) * 0;
        p.RootYaw = 0.05 * Ease.Wave(t, hz: 0.3, phase: 1) * env;

        var tuck = Ease.Bump(t, 0.3, 0.6, 1.7, 2.0);
        var flick = Ease.Bump(t, 2.0, 2.15, 3.0, 3.2);
        var fw = Ease.Wave(t, hz: 3.2);
        p.FlipperRaiseL = -0.45 * tuck + (0.95 + 0.3 * fw) * flick;
        p.FlipperRaiseR = -0.45 * tuck + (0.9 - 0.3 * fw) * flick;
        p.FlipperSwingL = -0.2 * tuck; p.FlipperSwingR = -0.2 * tuck;
        p.BodyLean = 0.02 * tuck;

        var viewer = Ease.Bump(t, 0.5, 0.75, 1.2, 1.45);
        var away = Ease.Bump(t, 1.5, 1.7, 2.1, 2.3);
        var watch = Ease.Bump(t, 2.3, 2.5, 2.95, 3.15);
        p.HeadYaw = -0.2 * away - 0.05 * viewer;
        p.GazeX = -0.55 * away;
        p.GazeY = 0.4 * viewer + 0.1 * away + 0.55 * watch;
        p.HeadPitch = 0.1 * viewer + 0.14 * watch;
        p.HeadRoll = 0.05 * Ease.Wave(t, hz: 0.5) * env;

        var inhale = Ease.Bump(t, 3.1, 3.4, 3.45, 3.55);
        var exhale = Ease.Bump(t, 3.5, 3.7, 3.9, 4.2);
        p.Squash = 0.05 * inhale - 0.07 * exhale;
        p.BeakOpen = 0.09 * Ease.Bump(t, 3.5, 3.6, 3.85, 4.0);
        p.HeadPitch += 0.12 * exhale;
        p.EyeOpen = 1 + 0.08 * env - 0.3 * exhale;
        var perk = Ease.Bump(t, 4.0, 4.2, 4.3, 4.55);
        p.Squash += 0.04 * perk;
        p.HeadPitch -= 0.1 * perk;
        p.EyeOpen += 0.1 * perk;
        p.FlipperRaiseL += 0.3 * perk; p.FlipperRaiseR += 0.3 * perk;

        var s = new List<ReactionSprite>();
        double bx = 1.0, by = 1.4;
        var eb = Ease.Bump(t, 0.45, 0.8, 3.1, 3.45);
        var bbob = 0.04 * Ease.Wave(t, hz: 0.9);
        if (eb > 0.01)
        {
            s.Add(Spr(ThoughtBubble, x: bx, y: by + bbob, z: 0.3, size: 1.0 * (0.8 + 0.2 * eb), alpha: eb));
            for (int k = 0; k < 2; k++)
            {
                var f = (double)k;
                var ta = Ease.Smooth(t, 0.4 + 0.1 * f, 0.7 + 0.1 * f) * (1 - Ease.Smooth(t, 3.1, 3.4));
                s.Add(Spr(ThoughtDot, x: 0.35 + 0.22 * f, y: 0.72 + 0.26 * f, z: 0.25, size: 0.13 + 0.05 * f, alpha: ta));
            }
            for (int i = 0; i < 3; i++)
            {
                var born = 0.85 + 0.5 * (double)i;
                var k = Ease.Smooth(t, born, born + 0.18) * (1 - Ease.Smooth(t, 3.1 + 0.08 * (double)i, 3.4 + 0.08 * (double)i));
                if (k > 0.01)
                {
                    var pulse = 1 + 0.35 * Ease.Bump(t, born + 0.1, born + 0.2, born + 0.25, born + 0.45);
                    var hop = 0.05 * Ease.Bump(t, born + 0.1, born + 0.2, born + 0.25, born + 0.45);
                    s.Add(Spr(ThoughtDot, x: bx - 0.26 + 0.26 * (double)i, y: by + bbob - 0.02 + hop, z: 0.5,
                              size: 0.2 * k * pulse, alpha: k * eb, tint: Rgb(0.25, 0.2, 0.35)));
                }
            }
        }
        if (tapEnv > 0.05)
        {
            var k = Floor(2.4 * t);
            var ph = 2.4 * t - k;
            if (ph < 0.3)
            {
                var a = 1 - ph / 0.3;
                s.Add(Spr(Impact, anchor: Root, x: -0.55, y: 0.1, z: 0.9, size: 0.75 * (0.6 + 0.6 * ph / 0.3), alpha: a * tapEnv));
                var id = (long)k;
                s.Add(Spr(Puff, anchor: Root, x: -0.85 - 0.3 * ph, y: 0.12 + 0.2 * ph, z: 0.9,
                          size: 0.2 + 0.2 * ph, rotation: Hash.Signed(id), alpha: 0.5 * a * tapEnv));
            }
        }
        var fl = Ease.Bump(t, 2.0, 2.15, 3.0, 3.2);
        if (fl > 0.3)
        {
            var pk = Max(0, Ease.Wave(t, hz: 3.2));
            s.Add(Spr(Impact, anchor: Root, x: 0.95, y: 1.5, z: 0.7, size: 0.4 * pk, rotation: 0.6, alpha: pk * fl * 0.8));
            s.Add(Spr(Impact, anchor: Root, x: -0.95, y: 1.4, z: 0.7, size: 0.3 * (1 - pk), rotation: -0.6, alpha: (1 - pk) * fl * 0.6));
        }
        for (int j = 0; j < 2; j++)
        {
            var pu = (t - 3.5 - 0.1 * (double)j) / 0.95;
            if (pu > 0 && pu < 1)
            {
                s.Add(Spr(Puff, x: 0.15 + 0.7 * pu + 0.2 * (double)j, y: 0.2 - 0.1 * pu + 0.25 * (double)j * pu, z: 0.9,
                          size: 0.45 + 0.5 * pu, rotation: 0.4 * (double)j, alpha: 0.9 * (1 - pu) * (1 - 0.2 * (double)j)));
            }
        }
        p.Sprites = Keep(s, 0.002);
        return p.ToPose();
    }
}
