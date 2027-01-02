namespace Pengu.Core.Reactions;

/// <summary>Package A, story: CoupleClipsStory*.swift and CoupleEpisodesStory.swift. Only the owner of this package edits this file.</summary>
public static class StoryPackage
{
    /// <summary>Clips in Swift order, each followed by its "-l" twin.</summary>
    public static IReadOnlyList<ReactionClip> Clips => [];

    /// <summary>Scenes in Swift order.</summary>
    public static IReadOnlyList<CoupleEpisode> Episodes => [];
}
