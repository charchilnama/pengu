using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of DanceReaction.swift: waddle-dance on 2 beats/s with notes, hearts, sparkles and a disco glow.</summary>
public sealed class DanceReaction : IPetReaction
{
    public static string Name => "dance";
    public static string Title => "Dance";
    public static double Duration => 4.0;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var env = Ease.Bump(t, 0.1, 0.55, 3.15, 3.55);
        var sway = Ease.Wave(t, hz: 1.0);
        var beat = Ease.Wave(t, hz: 2.0);
        var tau = 2 * Math.PI * t;

        p.RootRoll = 0.11 * sway * env;
        p.RootX = 0.035 * sway * env;
        p.RootY = 0.03 * Abs(Sin(tau)) * env;
        p.Squash = 0.05 * Ease.Wave(t, hz: 2.0, phase: Pi / 2) * env;

        p.FeetLiftL = 0.045 * Max(0, Sin(tau)) * env;
        p.FeetLiftR = 0.045 * Max(0, -Sin(tau)) * env;
        p.FeetRotL = -0.25 * Max(0, Sin(tau)) * env;
        p.FeetRotR = -0.25 * Max(0, -Sin(tau)) * env;

        var fl = Ease.Wave(t, hz: 1.0, phase: Pi);
        p.FlipperRaiseL = (0.5 + 0.3 * fl) * env;
        p.FlipperRaiseR = (0.5 - 0.3 * fl) * env;
        p.FlipperSwingL = 0.35 * Ease.Wave(t, hz: 1.0, phase: Pi / 2) * env;
        p.FlipperSwingR = -0.35 * Ease.Wave(t, hz: 1.0, phase: Pi / 2) * env;

        p.HeadRoll = -0.14 * sway * env;
        p.HeadPitch = 0.10 * beat * env;
        p.HappyEyes = Ease.Bump(t, 0.1, 0.4, 3.3, 3.7);

        var w = Ease.Clamp01((t - 1.3) / 1.4);
        p.RootYaw = 0.6 * Sin(2 * Pi * w) * Ease.Bump(w, 0, 0.15, 0.85, 1);

        var bow = Ease.Bump(t, 3.2, 3.5, 3.55, 3.9);
        p.BodyLean += 0.22 * bow;
        p.HeadPitch += 0.2 * bow;
        p.FlipperRaiseL += 0.15 * bow; p.FlipperRaiseR += 0.15 * bow;
        p.Sprites = Sprites(t);
        return p.ToPose();
    }

    static SpriteTint Hue(double h)
    {
        var x = h - Floor(h);
        return Rgb(0.55 + 0.45 * Sin(2 * Pi * x), 0.55 + 0.45 * Sin(2 * Pi * (x + 1.0 / 3)), 0.55 + 0.45 * Sin(2 * Pi * (x + 2.0 / 3)));
    }

    static List<ReactionSprite> Sprites(double t)
    {
        var o = new List<ReactionSprite>();
        var g = Ease.Bump(t, 0.2, 0.7, 3.1, 3.6);
        if (g > 0.01)
        {
            o.Add(Spr(Glow, anchor: Root, y: 1.4, z: -0.3, size: 2.8 + 0.2 * Ease.Wave(t, hz: 2.0),
                      alpha: (0.5 + 0.15 * Abs(Sin(Pi * 2 * t))) * g, tint: Hue(t * 0.35), front: false));
        }
        var life = 1.4;
        for (int i = 0; i < 7; i++)
        {
            var born = 0.3 + (double)i * 0.34 + 0.08 * Hash.Unit(i + 40);
            var a = (t - born) / life;
            if (!(a > 0 && a < 1)) continue;
            double side = i % 2 == 0 ? 1 : -1;
            var x = side * (0.8 + 0.2 * Hash.Unit(i + 50)) + 0.12 * Sin(2 * Pi * (a * 1.2 + Hash.Unit(i)));
            o.Add(Spr(Note, x: x, y: 0.2 + 1.1 * a + 0.1 * Hash.Unit(i + 60), z: 0.3,
                      size: 0.55 + 0.1 * Hash.Unit(i + 70) + 0.05 * Ease.Wave(t, hz: 2.0),
                      rotation: 0.25 * Sin(2 * Pi * (a + Hash.Unit(i + 80))) * -side,
                      alpha: Ease.Smooth(a, 0, 0.12) * (1 - Ease.Smooth(a, 0.7, 1))));
        }
        for (int b = 0; b < 6; b++)
        {
            var born = 0.6 + (double)b * 0.5;
            var a = (t - born) / 0.7;
            if (!(a > 0 && a < 1)) continue;
            for (int k = 0; k < 4; k++)
            {
                var seed = b * 10 + k;
                var ang = ((double)k / 4) * 2 * Pi + 1.2 * Hash.Signed(seed + 200) + (b % 2 == 0 ? 0 : 0.7);
                var r = 0.45 + 0.7 * (1 - (1 - a) * (1 - a));
                o.Add(Spr((b + k) % 2 == 0 ? Heart : Sparkle, anchor: Head,
                          x: Cos(ang) * r * 1.2, y: 0.4 + Sin(ang) * r * 0.9, z: 0.45,
                          size: (0.2 + 0.1 * Hash.Unit(seed + 300)) * (1 - 0.4 * a),
                          rotation: a * 1.5 * Hash.Signed(seed + 400),
                          alpha: Ease.Smooth(a, 0, 0.1) * (1 - Ease.Smooth(a, 0.55, 1))));
            }
        }
        return o;
    }
}
