namespace Pengu.Core.Reactions;

/// <summary>Package C: CoupleClipsMishaps*.swift, CoupleEpisodesMishaps.swift, ThrowClips.swift, ScreenTurnClips.swift.
/// Only the owner of this package edits this file.</summary>
public static class MishapsPackage
{
    /// <summary>CoupleClipsMishaps.all (MxH1...MxH13, then the tricks), with twins.</summary>
    public static IReadOnlyList<ReactionClip> MishapClips => [];

    /// <summary>couple-turn-push, -l, couple-turn-watch, -l (constants in <see cref="CoupleTiming"/>).</summary>
    public static IReadOnlyList<ReactionClip> ScreenTurnClips => ScreenTurnClipsPort.Build();

    /// <summary>ThrowClips.all in Swift order: the toss / got matrix, throwhim-*, leap-0...3 (leaps have no twins).</summary>
    public static IReadOnlyList<ReactionClip> ThrowClips => ThrowClipsPort.Build();

    public static IReadOnlyList<CoupleEpisode> Episodes => [];
}
