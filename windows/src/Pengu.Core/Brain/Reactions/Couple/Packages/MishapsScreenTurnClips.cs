using static Pengu.Core.Reactions.ClipKit;

namespace Pengu.Core.Reactions;

/// <summary>Port of ScreenTurnClips.swift: the "turn this screen" routine. Written for the wall / partner on the SCREEN RIGHT.
/// Both are written on a 3.8 s timeline and played at double speed.</summary>
internal static class ScreenTurnClipsPort
{
    public static IReadOnlyList<ReactionClip> Build() =>
    [
        .. CoupleClips.WithMirrored(new ReactionClip(CoupleTiming.TurnPushClip, "Couple: turn the screen", CoupleTiming.TurnPushDuration, true, Push)),
        .. CoupleClips.WithMirrored(new ReactionClip(CoupleTiming.TurnWatchClip, "Couple: watch the screen turn", 1.9, true, Watch)),
    ];

    static readonly (double Start, double Power)[] Heaves = [(0.35, 0.6), (1.1, 0.8), (1.9, 1.0)];

    /// <summary>The visitor shoves the screen edge: three quick heaves, each bigger; the screen turns on the third, then a proud hop.</summary>
    static ReactionPose Push(double time)
    {
        double t = time * 2;
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.3, 2.6, 2.9);
        // Wind up back, then slam forward and hold.
        double heave = 0.0, windUp = 0.0;
        foreach (var (start, power) in Heaves)
        {
            windUp += power * Ease.Bump(t, start - 0.1, start, start + 0.05, start + 0.15);
            heave += power * Ease.Bump(t, start + 0.1, start + 0.22, start + 0.52, start + 0.68);
        }
        p.RootYaw = 0.5 * on;
        p.HeadYaw = 0.1 * on;
        p.GazeX = 0.7 * on;
        p.RootX = on * (0.08 + 0.22 * heave - 0.08 * windUp);
        p.BodyLean = on * (0.28 * heave - 0.1 * windUp);
        p.Squash = on * (-0.08 * heave + 0.05 * windUp);
        p.FlipperSwingL = on * (-0.9 - 0.5 * heave);
        p.FlipperSwingR = p.FlipperSwingL;
        p.FlipperRaiseL = 0.35 * on;
        p.FlipperRaiseR = 0.35 * on;
        p.BrowL = 0.7 * on; p.BrowR = 0.7 * on;
        p.Squeeze = Ease.Clamp01(heave) * on;
        p.Blush = 0.6 * Ease.Smooth(t, 1.0, 2.4) * on;
        p.FeetRotL = 0.25 * heave * on * Ease.Wave(t, 5);
        p.FeetRotR = -p.FeetRotL;
        // Done: happy hop and a wave.
        double done = Ease.Bump(t, 2.85, 3.05, 3.5, 3.75);
        p.HappyEyes = done;
        p.RootY = 0.22 * Ease.Bump(t, 2.9, 3.1, 3.12, 3.32);
        p.FlipperRaiseL += 1.0 * done;
        p.FlipperRaiseR += 1.0 * done;
        if (heave > 0.25)
            p.Sprites = [Spr(SpriteKind.SweatDrop, SpriteAnchor.Head, x: -0.75, y: 0.25 - 0.3 * Ease.Clamp01(heave), z: 0.5,
                             size: 0.26, alpha: Ease.Clamp01(heave))];
        return p.ToPose();
    }

    /// <summary>The one who lives on that screen watches, wobbles when it turns, then laughs.</summary>
    static ReactionPose Watch(double time)
    {
        double t = time * 2;
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.4, 3.4, 3.8);
        p.RootYaw = 0.5 * on;
        p.HeadYaw = 0.35 * on;
        p.GazeX = 0.9 * on;
        double wobble = Ease.Bump(t, 2.45, 2.55, 2.85, 3.1);
        p.EyeOpen = 1 + 0.15 * wobble;
        p.BeakOpen = 0.12 * wobble;
        p.RootRoll = 0.16 * wobble * Ease.Wave(t, 3);
        p.FlipperRaiseL = 0.8 * wobble;
        p.FlipperRaiseR = 0.8 * wobble;
        p.HappyEyes = Ease.Bump(t, 3.0, 3.15, 3.5, 3.75);
        p.Squash = 0.04 * p.HappyEyes * Ease.Wave(t, 5);
        return p.ToPose();
    }
}
