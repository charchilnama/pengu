namespace Pengu.Core.Reactions;

/// <summary>Port of ReactionCatalog.swift: every reaction clip, in menu order.</summary>
public sealed class ReactionCatalog : IReactionCatalog
{
    public static readonly ReactionCatalog Shared = new();

    public IReadOnlyList<ReactionClip> All { get; } =
    [
        ReactionClip.Of<LoveReaction>(),
        ReactionClip.Of<WinkReaction>(),
        ReactionClip.Of<StretchReaction>(),
        ReactionClip.Of<DanceReaction>(),
        ReactionClip.Of<ShiverReaction>(),
        ReactionClip.Of<HeadScratchReaction>(),
        ReactionClip.Of<ThinkingReaction>(),
        ReactionClip.Of<TypingReaction>(),
        ReactionClip.Of<WaitingReaction>(),
        ReactionClip.Of<TiredReaction>(),
        ReactionClip.Of<CelebrateReaction>(),
        ReactionClip.Of<SurprisedReaction>(),
    ];

    /// <summary>The menu clips first, then the couple clips (which are not in <see cref="All"/>).</summary>
    public ReactionClip? Named(string name) => All.FirstOrDefault(c => c.Name == name) ?? CoupleClips.Named(name);
}
