using static Pengu.Core.Reactions.ClipKit;
using static Pengu.Core.SpriteAnchor;
using static Pengu.Core.SpriteKind;

namespace Pengu.Core.Reactions;

/// <summary>Port of CelebrateReaction.swift: a party-popper "Pop!" with a hop, flash, POP! text, 38 shapes and sparkles.</summary>
public sealed class CelebrateReaction : IPetReaction
{
    public static string Name => "celebrate";
    public static string Title => "Celebrate";
    public static double Duration => 2.3;

    const double PopT = 0.3;
    const double Unit = 125.0;
    static readonly SpriteTint[] Palette =
    [
        Rgb(1.0, 0.353, 0.478), Rgb(1.0, 0.690, 0.180), Rgb(1.0, 0.851, 0.239), Rgb(0.298, 0.765, 0.541),
        Rgb(0.302, 0.639, 1.0), Rgb(0.651, 0.471, 0.910), Rgb(1.0, 0.561, 0.780),
    ];
    const double Px = 0.97, Py = 1.0, Psize = 1.4, Prot = 0.95;
    static double MouthX => Px - 0.04;
    static double MouthY => Py + 0.12;

    public static ReactionPose Pose(double t)
    {
        var p = new PoseBuilder();
        var s = t - PopT;
        var anti = t < PopT ? Sin(Ease.Clamp01(t / PopT) * Pi) : 0;
        var hopA = Ease.Clamp01(s / 0.5);
        var air = (s > 0 && s < 0.5) ? Sin(Pi * hopA) : 0;
        p.RootY = 0.12 * air;
        var land = Ease.Bump(s, 0.5, 0.56, 0.6, 0.78);
        var kick = Ease.Bump(s, 0, 0.03, 0.05, 0.25);
        p.Squash = -0.08 * anti + 0.1 * air - 0.12 * land - 0.04 * kick;
        p.BodyLean = 0.04 * anti - 0.05 * kick;
        p.HeadPitch = 0.04 * anti - 0.05 * kick;
        p.FeetLiftL = 0.03 * air; p.FeetLiftR = p.FeetLiftL;
        var happy = Ease.Bump(t, PopT, PopT + 0.06, 1.3, 1.45);
        p.HappyEyes = happy;
        p.EyeOpen = 1 - happy;
        p.BeakOpen = 0.25 * Ease.Bump(t, PopT - 0.02, PopT + 0.04, PopT + 0.25, PopT + 0.45);
        var up = Ease.Bump(t, PopT, PopT + 0.14, 1.0, 1.35);
        p.FlipperRaiseL = 0.85 * up + 0.12 * Ease.Wave(t, hz: 3) * up;
        p.FlipperRaiseR = 0.85 * up - 0.12 * Ease.Wave(t, hz: 3) * up;
        p.Sprites = Sprites(t);
        return p.ToPose();
    }

    static readonly SpriteKind[] Kinds = [Star, Star, Heart, ConfettiCircle, ConfettiTriangle, ConfettiRect, Streamer, ConfettiCircle];

    static List<ReactionSprite> Sprites(double t)
    {
        var o = new List<ReactionSprite>();
        var s = t - PopT;

        var appear = Ease.Smooth(t, 0, 0.22);
        var gone = 1 - Ease.Smooth(t, 1.3, 1.6);
        if (appear > 0 && gone > 0)
        {
            var shake = t < PopT ? Sin(2 * Pi * t / 0.09) * 0.035 * Ease.Smooth(t, 0.12, 0.25) : 0;
            var rec = s > 0 ? Max(0, 1 - s * 5) : 0;
            o.Add(Spr(PartyPopper, anchor: Root,
                      x: Px + 0.45 * (1 - appear) + 0.1 * rec + shake,
                      y: Py - 0.3 * (1 - appear) - 0.08 * rec, z: 1.05,
                      size: Psize * (0.9 + 0.1 * appear) * (1 - 0.05 * rec),
                      rotation: Prot + 0.2 * (1 - appear) - 0.12 * rec + shake * 0.8,
                      alpha: appear * gone));
        }

        if (s > 0 && s < 0.15)
        {
            var k = s / 0.15;
            o.Add(Spr(Glow, anchor: Root, x: MouthX, y: MouthY, z: 1.1,
                      size: 1.4 + 0.5 * k, alpha: 0.9 * (1 - k * k), tint: Rgb(1.0, 0.95, 0.8)));
        }
        if (s > 0 && s < 0.3)
        {
            var k = s / 0.3;
            o.Add(Spr(Impact, anchor: Root, x: MouthX, y: MouthY, z: 1.15,
                      size: 0.55 + 0.4 * Ease.Smooth(k, 0, 0.6), rotation: 0.3 * k, alpha: 1 - Ease.Smooth(k, 0.4, 1)));
        }
        if (s > 0 && s < 0.45)
        {
            var k = s / 0.45;
            o.Add(Spr(PopText, anchor: Root, x: MouthX - 0.05, y: MouthY + 1.55, z: 1.2,
                      size: 0.75 * (1 + 0.25 * Sin(k * Pi) - 0.2 * k) * Ease.Smooth(k, 0, 0.12),
                      rotation: 0.2, alpha: 1 - k * k * k));
        }

        if (s > 0)
        {
            for (int i = 0; i < 38; i++)
            {
                var a = s;
                var life = 1.2 + 0.7 * Hash.Unit(i + 500);
                if (!(a < life)) continue;
                var kind = Kinds[(int)(Hash.Unit(i + 510) * 8) % 8];
                var ang = Pi / 2 + (-0.25 + 1.0 * Hash.Unit(i + 520));
                var v0 = (260 + 360 * Hash.Unit(i + 530)) / Unit * 1.5;
                var k = 1.7 + 1.3 * Hash.Unit(i + 540);
                var g = (260 + 160 * Hash.Unit(i + 550)) / Unit;
                var vt = g / k;
                double sw = (10 + 16 * Hash.Unit(i + 560)) / Unit, ph = 6 * Hash.Unit(i + 570);
                double vx = Cos(ang) * v0, vy = Sin(ang) * v0;
                var x = MouthX + vx * (1 - Exp(-k * a)) / k + sw / 5 * (Cos(ph) - Cos(5 * a + ph));
                var y = MouthY - vt * a + (vy + vt) / k * (1 - Exp(-k * a));
                x = SoftClamp(x, lo: -1.55, hi: 1.55); y = Min(y, 4.0);
                var z = 0.9 + 0.2 * Hash.Unit(i + 580);
                var isStreamer = kind == Streamer;
                var bse = isStreamer ? 0.45 : 0.16 + 0.14 * Hash.Unit(i + 590);
                var size = bse * Ease.Smooth(a, 0, 0.08);
                var rotation = (-0.3 + 6 * Hash.Unit(i + 600)) + 8 * Hash.Signed(i + 610) * a * (isStreamer ? 0.15 : 0.5);
                var isShape = kind == Star || kind == Heart;
                var col = Palette[(int)(Hash.Unit(i + 620) * 7) % 7];
                var tint = isShape ? (kind == Heart ? Rgb(1, 0.85 + 0.15 * Hash.Unit(i + 630), 0.95) : Mix(col, 0.5)) : col;
                var fd = Hypot((x - RootHeadX(a)) / 0.62, (y - 1.7) / 0.55);
                var alpha = Ease.Smooth(fd, 0.95, 1.35) * Ease.Smooth(y, 0.15, 0.6) * Ease.Clamp01((life - a) / 0.45) * Ease.Clamp01(a / 0.05 + 0.3);
                if (kind == ConfettiRect || kind == ConfettiTriangle) size *= 0.55 + 0.45 * Abs(Cos(9 * a + ph));
                o.Add(Spr(kind, anchor: Root, x: x, y: y, z: z, size: size, rotation: rotation, alpha: alpha, tint: tint));
            }
        }

        for (int i = 0; i < 7; i++)
        {
            var born = 0.3 + 0.55 * Hash.Unit(i + 700);
            var life = 0.5 + 0.4 * Hash.Unit(i + 710);
            var a = t - born;
            if (!(a > 0 && a < life && t < 1.4)) continue;
            var ang = 2 * Pi * ((double)i + 0.4 * Hash.Signed(i + 720)) / 7 + 0.5;
            var rad = 0.95 + 0.35 * Hash.Unit(i + 730);
            var tw = Sin(Pi * a / life);
            o.Add(Spr(Sparkle, anchor: Head, x: Cos(ang) * rad * 1.1, y: 0.05 + Sin(ang) * rad * 0.8, z: 0.7,
                      size: (0.22 + 0.14 * Hash.Unit(i + 740)) * (0.6 + 0.4 * Sin(a * 14)) * tw,
                      rotation: 0.8 * a, alpha: tw));
        }
        return o;
    }

    static double RootHeadX(double a) => 0;
    static SpriteTint Mix(SpriteTint c, double w) => Rgb(c.R + (1 - c.R) * w, c.G + (1 - c.G) * w, c.B + (1 - c.B) * w);
    static double SoftClamp(double x, double lo, double hi)
    {
        if (x > hi) return hi - (1 - Exp(-(x - hi))) * 0.15;
        if (x < lo) return lo + (1 - Exp(-(lo - x))) * 0.15;
        return x;
    }
}
