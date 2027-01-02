namespace Pengu.Core.Reactions;

/// <summary>Package B, games: CoupleClipsGames*.swift and CoupleEpisodesGames.swift. Only the owner of this package edits this file.</summary>
public static class GamesPackage
{
    /// <summary>Clips in Swift order, each followed by its "-l" twin.</summary>
    public static IReadOnlyList<ReactionClip> Clips => [];

    /// <summary>Scenes in Swift order.</summary>
    public static IReadOnlyList<CoupleEpisode> Episodes => [];
}
