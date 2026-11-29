namespace Pengu.Core;

/// <summary>Sprite kinds, same order as the Swift enum (the raw value is the index used by the golden data).</summary>
public enum SpriteKind
{
    Heart, HeartBroken, Sparkle, Star, Glow,
    Question, Exclamation, Ellipsis, Hmm, Brrr, Zzz, Note,
    Lightbulb, ThoughtBubble, ThoughtDot,
    SweatDrop, ColdDrop, Puff, DizzyStars, Impact,
    ConfettiRect, ConfettiCircle, ConfettiTriangle, Streamer, PartyPopper, Balloon,
    PartyHat, Firework, GiftBox, Trophy, Bunting,
    Cake, Banner, Spotlight, DiscoBall,
    Keyboard, LaptopBack, KeyPress,
    PopText,
}

public enum SpriteAnchor { Root, Head, World }

/// <summary>Colour multiplier of a sprite (Swift SIMD3&lt;Double&gt;).</summary>
public readonly record struct SpriteTint(double R, double G, double B)
{
    public static readonly SpriteTint White = new(1, 1, 1);
}

/// <summary>A prop or particle drawn around the penguin by a reaction.</summary>
public readonly record struct ReactionSprite
{
    public SpriteKind Kind { get; init; }
    public SpriteAnchor Anchor { get; init; } = SpriteAnchor.Head;
    public double X { get; init; }
    public double Y { get; init; }
    public double Z { get; init; }
    public double Size { get; init; } = 0.4;
    public double Rotation { get; init; }
    public double Alpha { get; init; } = 1.0;
    public SpriteTint Tint { get; init; } = SpriteTint.White;
    public bool FlipX { get; init; }
    public bool Front { get; init; } = true;

    public ReactionSprite(SpriteKind kind) { Kind = kind; }
}

/// <summary>Extra channels a reaction adds this frame. Everything defaults to "no change".</summary>
public sealed record ReactionPose
{
    public double HeadYaw { get; init; }
    public double HeadPitch { get; init; }
    public double HeadRoll { get; init; }
    public double GazeX { get; init; }
    public double GazeY { get; init; }
    public double EyeOpen { get; init; } = 1.0;
    public double HappyEyes { get; init; }
    public double BeakOpen { get; init; }
    public double FlipperRaiseL { get; init; }
    public double FlipperRaiseR { get; init; }
    public double FlipperSwingL { get; init; }
    public double FlipperSwingR { get; init; }
    public double Squash { get; init; }
    public double BodyLean { get; init; }
    public double RootX { get; init; }
    public double RootY { get; init; }
    public double RootRoll { get; init; }
    public double RootYaw { get; init; }
    public double RootScale { get; init; } = 1.0;
    public double RootWidth { get; init; } = 1.0;
    public double FeetRotL { get; init; }
    public double FeetRotR { get; init; }
    public double FeetLiftL { get; init; }
    public double FeetLiftR { get; init; }
    public IReadOnlyList<ReactionSprite> Sprites { get; init; } = [];

    public static readonly ReactionPose Neutral = new();

    /// <summary>Blend toward neutral by weight 0...1 (fade in / out).</summary>
    public ReactionPose Weighted(double w)
    {
        var sprites = new ReactionSprite[Sprites.Count];
        for (int i = 0; i < sprites.Length; i++) sprites[i] = Sprites[i] with { Alpha = Sprites[i].Alpha * w };
        return this with
        {
            HeadYaw = HeadYaw * w, HeadPitch = HeadPitch * w, HeadRoll = HeadRoll * w,
            GazeX = GazeX * w, GazeY = GazeY * w,
            EyeOpen = 1 + (EyeOpen - 1) * w,
            HappyEyes = HappyEyes * w,
            BeakOpen = BeakOpen * w,
            FlipperRaiseL = FlipperRaiseL * w, FlipperRaiseR = FlipperRaiseR * w,
            FlipperSwingL = FlipperSwingL * w, FlipperSwingR = FlipperSwingR * w,
            Squash = Squash * w, BodyLean = BodyLean * w, RootX = RootX * w, RootY = RootY * w,
            RootRoll = RootRoll * w, RootYaw = RootYaw * w,
            RootScale = 1 + (RootScale - 1) * w,
            RootWidth = 1 + (RootWidth - 1) * w,
            FeetRotL = FeetRotL * w, FeetRotR = FeetRotR * w, FeetLiftL = FeetLiftL * w, FeetLiftR = FeetLiftR * w,
            Sprites = sprites,
        };
    }

    public bool Equals(ReactionPose? other) =>
        other is not null &&
        HeadYaw == other.HeadYaw && HeadPitch == other.HeadPitch && HeadRoll == other.HeadRoll &&
        GazeX == other.GazeX && GazeY == other.GazeY && EyeOpen == other.EyeOpen && HappyEyes == other.HappyEyes &&
        BeakOpen == other.BeakOpen &&
        FlipperRaiseL == other.FlipperRaiseL && FlipperRaiseR == other.FlipperRaiseR &&
        FlipperSwingL == other.FlipperSwingL && FlipperSwingR == other.FlipperSwingR &&
        Squash == other.Squash && BodyLean == other.BodyLean && RootX == other.RootX && RootY == other.RootY &&
        RootRoll == other.RootRoll && RootYaw == other.RootYaw && RootScale == other.RootScale && RootWidth == other.RootWidth &&
        FeetRotL == other.FeetRotL && FeetRotR == other.FeetRotR && FeetLiftL == other.FeetLiftL && FeetLiftR == other.FeetLiftR &&
        Sprites.SequenceEqual(other.Sprites);

    public override int GetHashCode() => HashCode.Combine(HeadYaw, HeadPitch, Squash, RootX, RootY, Sprites.Count);
}

/// <summary>
/// One reaction clip (Swift PetReaction protocol). Implement as a static class / struct with static members; the
/// 12 clips come later. <see cref="StaysStill"/> defaults to true.
/// </summary>
public interface IPetReaction
{
    static abstract string Name { get; }
    static abstract string Title { get; }
    static abstract double Duration { get; }
    static virtual bool StaysStill => true;
    static abstract ReactionPose Pose(double t);
}

/// <summary>Type-erased clip (Swift <c>any PetReaction.Type</c>), what <see cref="ReactionPlayer"/> plays.</summary>
public sealed record ReactionClip(string Name, string Title, double Duration, bool StaysStill, Func<double, ReactionPose> Pose)
{
    public static ReactionClip Of<T>() where T : IPetReaction => new(T.Name, T.Title, T.Duration, T.StaysStill, T.Pose);
}

/// <summary>Smooth helpers for writing clips.</summary>
public static class Ease
{
    public static double Clamp01(double x) => BrainMath.SwiftMin(1, BrainMath.SwiftMax(0, x));

    public static double Smooth(double x, double a, double b)
    {
        var t = Clamp01((x - a) / (b - a));
        return t * t * (3 - 2 * t);
    }

    public static double Bump(double x, double a, double b, double c, double d) => Smooth(x, a, b) * (1 - Smooth(x, c, d));

    public static double Wave(double t, double hz, double phase = 0) => Math.Sin(2 * Math.PI * hz * t + phase);
}

/// <summary>Deterministic pseudo-random numbers for particles (SplitMix64 finaliser).</summary>
public static class Hash
{
    /// <summary>The 53-bit integer behind <see cref="Unit"/> (x >> 11).</summary>
    public static ulong Mantissa53(long seed)
    {
        unchecked
        {
            ulong x = (ulong)seed * 0x9E3779B97F4A7C15UL;
            x ^= x >> 30; x *= 0xBF58476D1CE4E5B9UL;
            x ^= x >> 27; x *= 0x94D049BB133111EBUL;
            x ^= x >> 31;
            return x >> 11;
        }
    }

    /// <summary>0...1 from an integer seed.</summary>
    public static double Unit(long seed) => (double)Mantissa53(seed) / 9007199254740992.0;

    /// <summary>-1...1 from an integer seed.</summary>
    public static double Signed(long seed) => Unit(seed) * 2 - 1;
}

/// <summary>Plays one reaction at a time and hands the current pose to the brain.</summary>
public sealed class ReactionPlayer
{
    const double Fade = 0.12;
    public ReactionClip? Clip { get; private set; }
    public double T { get; private set; }

    public bool IsPlaying => Clip is not null;
    public bool StaysStill => Clip?.StaysStill ?? false;

    public void Play(ReactionClip clip) { Clip = clip; T = 0; }
    public void Play<TReaction>() where TReaction : IPetReaction => Play(ReactionClip.Of<TReaction>());
    public void Stop() { Clip = null; T = 0; }

    /// <summary>Advances time and returns the pose to apply (neutral when nothing plays).</summary>
    public ReactionPose Update(double dt)
    {
        var clip = Clip;
        if (clip is null) return ReactionPose.Neutral;
        T += dt;
        if (T >= clip.Duration) { Stop(); return ReactionPose.Neutral; }
        double w = BrainMath.SwiftMin(BrainMath.SwiftMin(1, T / Fade), (clip.Duration - T) / Fade);
        return clip.Pose(T).Weighted(Ease.Clamp01(w));
    }
}
