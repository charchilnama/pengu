namespace Pengu.Core.Reactions;

/// <summary>
/// Port of ContactKit.swift: contact pose fragments for couple scenes, combined with <see cref="ReactionPose.Adding"/>
/// (or <c>PoseBuilder.Add</c>). Written for a partner on the screen RIGHT; the mirrored twin flips them. a = 0...1.
/// Signs: rootX / rootYaw / headYaw / gazeX + = toward the partner; rootRoll / headRoll - = top toward the partner;
/// flipperRaiseL = partner-side arm; flipperSwing negative = forward.
/// </summary>
public static class ContactKit
{
    static double Min(double a, double b) => BrainMath.SwiftMin(a, b);
    static double Max(double a, double b) => BrainMath.SwiftMax(a, b);

    public static ReactionPose TurnToward(double a, double yaw = 0.8) => new()
    {
        RootYaw = Min(1.2, Max(0.5, yaw)) * a,
        HeadYaw = 0.12 * a, GazeX = 0.5 * a,
    };

    public static ReactionPose LeanToward(double a) => new()
    {
        RootRoll = -0.20 * a, RootX = 0.14 * a,
        HeadRoll = -0.14 * a, HeadYaw = 0.18 * a, GazeX = 0.4 * a,
        RootYaw = 0.25 * a,
    };

    public static ReactionPose ReachHead(double partnerHeight = 0, double a = 1) => new()
    {
        RootX = 0.34 * a, RootYaw = 0.5 * a, RootRoll = -0.08 * a,
        FlipperRaiseL = (1.0 + 0.5 * Min(1, Max(0, partnerHeight))) * a,
        FlipperSwingL = -0.5 * a,
        HeadYaw = 0.25 * a, GazeX = 0.5 * a, GazeY = 0.2 * a,
    };

    public static ReactionPose HugWrap(double a) => new()
    {
        RootX = 0.46 * a, RootYaw = 0.45 * a, RootRoll = -0.12 * a,
        FlipperRaiseL = 1.35 * a, FlipperRaiseR = 1.0 * a,
        FlipperSwingL = -0.7 * a, FlipperSwingR = -0.7 * a,
        HeadRoll = -0.2 * a, HeadYaw = 0.2 * a, BodyLean = 0.1 * a,
        Squash = -0.03 * a,
    };

    public static ReactionPose HoldFlippers(double phase, double a = 1) => new()
    {
        RootX = 0.3 * a, RootYaw = 0.35 * a,
        FlipperRaiseL = (0.75 + 0.08 * Math.Sin(phase)) * a,
        FlipperSwingL = (-0.45 + 0.12 * Math.Cos(phase)) * a,
        RootRoll = (-0.05 + 0.03 * Math.Sin(phase)) * a,
        HeadYaw = 0.2 * a, GazeX = 0.4 * a,
    };

    public static ReactionPose PatHead(double phase, double a = 1) => new()
    {
        RootX = 0.32 * a, RootYaw = 0.5 * a, RootRoll = -0.06 * a,
        FlipperRaiseL = (1.5 + 0.12 * Math.Sin(phase)) * a,
        FlipperSwingL = (-0.4 + 0.25 * Math.Sin(phase)) * a,
        HeadYaw = 0.2 * a, GazeX = 0.4 * a,
    };

    public static ReactionPose PokeSide(double a) => new()
    {
        RootX = 0.26 * a, RootYaw = 0.55 * a, RootRoll = -0.06 * a,
        FlipperRaiseL = 0.55 * a, FlipperSwingL = -0.9 * a,
        HeadYaw = 0.2 * a, GazeX = 0.4 * a,
    };

    public static ReactionPose Slap(double a) => new()
    {
        RootX = 0.32 * a, RootYaw = 0.65 * a, RootRoll = -0.14 * a,
        FlipperRaiseL = 1.6 * a, FlipperSwingL = -0.9 * a,
        BodyLean = 0.1 * a, HeadYaw = 0.3 * a, GazeX = 0.5 * a,
    };

    public static ReactionPose Bump(double a) => new()
    {
        RootX = 0.5 * a, RootYaw = 0.35 * a, RootRoll = -0.18 * a,
        HeadRoll = -0.3 * a, HeadYaw = 0.25 * a, BodyLean = 0.08 * a,
    };
}
