namespace Pengu.Core.Reactions;

/// <summary>Package D: CoupleReactions.swift (the four basic clips), CoupleClipsCosy*.swift, CoupleEpisodesCosy.swift.
/// CosyKit, ICosyDuo and Mirrored are already ported (CosyKit.cs, CoupleClips.cs). Only the owner of this package edits this file.</summary>
public static class CosyPackage
{
    /// <summary>couple-meet, couple-nuzzle, couple-hold, couple-wave, each with its twin.</summary>
    public static IReadOnlyList<ReactionClip> BasicClips => CosyBasicClips.Build();

    /// <summary>CoupleClipsCosy.all (including CosyB and CosyC), with twins.</summary>
    public static IReadOnlyList<ReactionClip> CosyClips => [];

    public static IReadOnlyList<CoupleEpisode> Episodes => [];
}
