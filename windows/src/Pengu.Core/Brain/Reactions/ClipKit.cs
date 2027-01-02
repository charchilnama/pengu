namespace Pengu.Core.Reactions;

/// <summary>
/// Mutable pose used while a clip computes its frame (Swift clips write <c>var p = ReactionPose()</c> and mutate it).
/// Field names match <see cref="ReactionPose"/>; <see cref="ToPose"/> freezes it.
/// </summary>
internal sealed class PoseBuilder
{
    public PoseBuilder() { }

    /// <summary>Start from a pose (Swift <c>var p = ContactKit.x(a)</c>).</summary>
    public PoseBuilder(ReactionPose from) { Set(from); }

    public double HeadYaw, HeadPitch, HeadRoll;
    public double GazeX, GazeY;
    public double EyeOpen = 1.0;
    public double HappyEyes;
    public double BeakOpen;
    public double FlipperRaiseL, FlipperRaiseR, FlipperSwingL, FlipperSwingR;
    public double Squash, BodyLean, RootX, RootY, RootRoll, RootYaw;
    public double RootScale = 1.0, RootWidth = 1.0;
    public double FeetRotL, FeetRotR, FeetLiftL, FeetLiftR;
    public double BrowL, BrowR, BrowLift;
    public double Squeeze, LineEyes, Tongue, Tear, Blush, LidDroop;
    public bool? InFront;
    public List<ReactionSprite> Sprites = [];

    /// <summary>Swift <c>p = p.adding(fragment)</c> in place.</summary>
    public void Add(ReactionPose o) => Set(ToPose().Adding(o));

    void Set(ReactionPose p)
    {
        HeadYaw = p.HeadYaw; HeadPitch = p.HeadPitch; HeadRoll = p.HeadRoll;
        GazeX = p.GazeX; GazeY = p.GazeY; EyeOpen = p.EyeOpen; HappyEyes = p.HappyEyes; BeakOpen = p.BeakOpen;
        FlipperRaiseL = p.FlipperRaiseL; FlipperRaiseR = p.FlipperRaiseR; FlipperSwingL = p.FlipperSwingL; FlipperSwingR = p.FlipperSwingR;
        Squash = p.Squash; BodyLean = p.BodyLean; RootX = p.RootX; RootY = p.RootY; RootRoll = p.RootRoll; RootYaw = p.RootYaw;
        RootScale = p.RootScale; RootWidth = p.RootWidth;
        FeetRotL = p.FeetRotL; FeetRotR = p.FeetRotR; FeetLiftL = p.FeetLiftL; FeetLiftR = p.FeetLiftR;
        BrowL = p.BrowL; BrowR = p.BrowR; BrowLift = p.BrowLift;
        Squeeze = p.Squeeze; LineEyes = p.LineEyes; Tongue = p.Tongue; Tear = p.Tear; Blush = p.Blush; LidDroop = p.LidDroop;
        InFront = p.InFront;
        Sprites = [.. p.Sprites];
    }

    public ReactionPose ToPose() => new()
    {
        HeadYaw = HeadYaw, HeadPitch = HeadPitch, HeadRoll = HeadRoll,
        GazeX = GazeX, GazeY = GazeY, EyeOpen = EyeOpen, HappyEyes = HappyEyes, BeakOpen = BeakOpen,
        FlipperRaiseL = FlipperRaiseL, FlipperRaiseR = FlipperRaiseR, FlipperSwingL = FlipperSwingL, FlipperSwingR = FlipperSwingR,
        Squash = Squash, BodyLean = BodyLean, RootX = RootX, RootY = RootY, RootRoll = RootRoll, RootYaw = RootYaw,
        FeetRotL = FeetRotL, FeetRotR = FeetRotR, FeetLiftL = FeetLiftL, FeetLiftR = FeetLiftR,
        RootScale = RootScale, RootWidth = RootWidth,
        BrowL = BrowL, BrowR = BrowR, BrowLift = BrowLift,
        Squeeze = Squeeze, LineEyes = LineEyes, Tongue = Tongue, Tear = Tear, Blush = Blush, LidDroop = LidDroop,
        InFront = InFront,
        Sprites = Sprites.ToArray(),
    };
}

/// <summary>
/// Small helpers so the clip ports read line for line like the Swift files (<c>sin</c>, <c>max</c>, the
/// <c>ReactionSprite(kind:anchor:x:...)</c> initialiser with its defaults). <c>Max</c>/<c>Min</c> use Swift's
/// comparison order (<see cref="BrainMath.SwiftMax"/>).
/// </summary>
internal static class ClipKit
{
    public const double Pi = Math.PI;
    public static double Sin(double x) => Math.Sin(x);
    public static double Cos(double x) => Math.Cos(x);
    public static double Exp(double x) => Math.Exp(x);
    public static double Pow(double x, double y) => Math.Pow(x, y);
    public static double Floor(double x) => Math.Floor(x);
    public static double Abs(double x) => Math.Abs(x);
    public static double Hypot(double x, double y) => double.Hypot(x, y);
    public static double Max(double x, double y) => BrainMath.SwiftMax(x, y);
    public static double Min(double x, double y) => BrainMath.SwiftMin(x, y);

    /// <summary>Swift <c>ReactionSprite(kind:anchor:x:y:z:size:rotation:alpha:tint:flipX:front:)</c> with the same defaults.</summary>
    public static ReactionSprite Spr(SpriteKind kind, SpriteAnchor anchor = SpriteAnchor.Head,
                                     double x = 0, double y = 0, double z = 0, double size = 0.4, double rotation = 0,
                                     double alpha = 1, SpriteTint? tint = null, bool flipX = false, bool front = true) =>
        new(kind)
        {
            Anchor = anchor, X = x, Y = y, Z = z, Size = size, Rotation = rotation, Alpha = alpha,
            Tint = tint ?? SpriteTint.White, FlipX = flipX, Front = front,
        };

    public static SpriteTint Rgb(double r, double g, double b) => new(r, g, b);

    /// <summary>Swift <c>s.filter { $0.alpha &gt; a &amp;&amp; $0.size &gt; z }</c>.</summary>
    public static List<ReactionSprite> Keep(List<ReactionSprite> s, double minAlpha, double minSize = double.NegativeInfinity) =>
        s.FindAll(x => x.Alpha > minAlpha && x.Size > minSize);
}
