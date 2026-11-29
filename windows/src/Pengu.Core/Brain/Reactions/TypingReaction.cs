using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of TypingReaction.swift: taps on a small laptop, key flashes, code particles, a glance at the viewer.</summary>
public sealed class TypingReaction : IPetReaction
{
    public static string Name => "typing";
    public static string Title => "Typing";
    public static double Duration => 3.8;

    static double TapPhase(double t) =>
        2 * Pi * (2.8 * t + 0.25 * Sin(2 * Pi * 0.9 * t) + 0.1 * Sin(2 * Pi * 2.3 * t));

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var work = Ease.Smooth(t, 0.0, 0.4) * (1 - Ease.Smooth(t, 3.2, 3.4));
        var satisfied = Ease.Bump(t, 3.25, 3.5, 3.55, 3.8);
        var prop = Ease.Smooth(t, 0.05, 0.4) * (1 - Ease.Smooth(t, 3.45, 3.75));
        var glance = Ease.Bump(t, 1.5, 1.75, 2.0, 2.25);
        var typing = work * (1 - glance);

        var ph = TapPhase(t);
        var tapL = Pow(Max(0, Sin(ph)), 0.7);
        var tapR = Pow(Max(0, Sin(ph + Pi)), 0.7);
        double sL = 0.85 + 0.15 * Sin(t * 7.3), sR = 0.85 + 0.15 * Sin(t * 6.1 + 1);
        var hover = 0.95 * work;
        p.FlipperRaiseL = hover + 0.3 * tapL * sL * work - 0.25 * (1 - tapL) * work * 0;
        p.FlipperRaiseR = hover + 0.3 * tapR * sR * work;
        p.FlipperRaiseL -= 0.2 * (1 - tapL) * typing;
        p.FlipperRaiseR -= 0.2 * (1 - tapR) * typing;
        p.FlipperSwingL = 0.3 * work;
        p.FlipperSwingR = 0.3 * work;

        p.HeadPitch = (0.2 + 0.05 * (tapL + tapR)) * typing - 0.15 * glance - 0.2 * satisfied;
        p.HeadRoll = 0.03 * Ease.Wave(t, hz: 0.7) * work + 0.08 * glance;
        p.BodyLean = 0.1 * typing - 0.03 * glance - 0.05 * satisfied;
        p.RootY = -0.01 * work;
        p.Squash = -0.02 * work + 0.06 * satisfied;
        p.RootRoll = 0.02 * (tapL - tapR) * work;

        var line = (t * 1.6) % 1;   // Swift truncatingRemainder(dividingBy: 1)
        var sweep = Ease.Smooth(line, 0.05, 0.12) * 2 - 1 - 2 * Ease.Smooth(line, 0.8, 0.9);
        p.GazeX = 0.5 * sweep * typing;
        p.GazeY = -0.3 * typing + 0.3 * glance;
        p.HeadYaw = 0.08 * sweep * typing;
        p.EyeOpen = 1 - 0.2 * typing + 0.2 * satisfied + 0.1 * glance;
        p.BeakOpen = 0.06 * satisfied;

        var s = new List<ReactionSprite>();
        s.Add(Spr(LaptopBack, anchor: Root, x: 0, y: 0.12, z: 1.05, size: 0.85, alpha: prop));
        var scr = Ease.Bump(t, 0.4, 0.8, 3.1, 3.45);
        s.Add(Spr(Glow, anchor: Root, x: 0, y: 1.9, z: 0.95, size: 1.3 + 0.1 * Sin(t * 5), alpha: 0.28 * scr,
                  tint: Rgb(0.5, 0.85, 1)));
        for (int side = 0; side < 2; side++)
        {
            var ph0 = side == 0 ? ph : ph + Pi;
            var cyc = Floor(ph0 / (2 * Pi));
            var frac = (ph0 / (2 * Pi)) - cyc;
            var age = (frac - 0.2) / 0.3;
            if (age > 0 && age < 1 && work > 0.3)
            {
                var id = (long)cyc * 2 + side;
                var x = (side == 0 ? 0.28 : -0.28) + 0.12 * Hash.Signed(id);
                s.Add(Spr(KeyPress, anchor: Root, x: x, y: 0.2 + 0.12 * Hash.Unit(id + 50), z: 1.15,
                          size: 0.22 * (1 + 0.4 * age), alpha: (1 - age) * work));
            }
        }
        for (int i = 0; i < 14; i++)
        {
            var born = 0.3 + 0.17 * (double)i;
            var u = (t - born) / 1.0;
            if (!(u > 0 && u < 1)) continue;
            var kind = i % 3 == 0 ? Note : (i % 3 == 1 ? Sparkle : ThoughtDot);
            var x0 = (i % 2 == 0 ? 1.0 : -1.0) * (0.75 + 0.35 * Hash.Unit(i + 10));
            var x = x0 * (1 - 0.6 * u) + 0.08 * Sin(u * 6 + (double)i);
            s.Add(Spr(kind, anchor: Root, x: x, y: 0.6 + 1.1 * u, z: 0.95,
                      size: (kind == ThoughtDot ? 0.1 : 0.2) * (1 - 0.3 * u), rotation: 0.4 * Hash.Signed(i),
                      alpha: Min(1, u * 6) * (1 - u) * 0.9,
                      tint: kind == ThoughtDot ? Rgb(0.4, 0.9, 0.6) : Rgb(1, 1, 1)));
        }
        for (int j = 0; j < 2; j++)
        {
            var fu = (t - 3.25 - 0.1 * (double)j) / 0.45;
            if (fu > 0 && fu < 1)
            {
                s.Add(Spr(Sparkle, anchor: Head, x: 0.55 - 1.1 * (double)j, y: 0.65 + 0.1 * (double)j, z: 0.5,
                          size: 0.4 * (0.5 + fu), rotation: fu * 1.5, alpha: Sin(fu * Pi)));
            }
        }
        p.Sprites = Keep(s, 0.002);
        return p.ToPose();
    }
}
