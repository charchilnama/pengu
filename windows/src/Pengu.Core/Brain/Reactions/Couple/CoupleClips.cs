namespace Pengu.Core.Reactions;

/// <summary>
/// Port of the CoupleClips catalogue (CoupleReactions.swift): every couple, screen-turn and throw clip, both versions.
/// Separate from <see cref="ReactionCatalog.All"/> (the 12 menu clips); reachable by name through
/// <see cref="ReactionCatalog.Named"/>. Each porting package registers its clips in its own file under Packages/.
///
/// Clips are written for a partner standing on the SCREEN RIGHT; the pet whose partner is on its left plays the
/// mirrored "-l" version. A package list must hold each clip TOGETHER with its twin (use <see cref="Pair{T}"/>,
/// <see cref="CosyKit.Duo{S}"/> or <see cref="WithMirrored"/>).
/// </summary>
public static class CoupleClips
{
    /// <summary>The "-l" twin of a clip (Swift <c>Mirrored&lt;R&gt;</c>).</summary>
    public static ReactionClip Mirrored(ReactionClip c) =>
        new(c.Name + "-l", c.Title + " (partner left)", c.Duration, c.StaysStill, t => c.Pose(t).Mirrored());

    /// <summary>[clip, mirrored twin] (Swift <c>pair(R.self)</c>).</summary>
    public static IReadOnlyList<ReactionClip> WithMirrored(ReactionClip c) => [c, Mirrored(c)];

    public static IReadOnlyList<ReactionClip> Pair<T>() where T : IPetReaction => WithMirrored(ReactionClip.Of<T>());

    // Same order as Swift CoupleClips.all.
    static readonly Lazy<IReadOnlyList<ReactionClip>> all = new(() =>
    [
        .. CosyPackage.BasicClips, .. StoryPackage.Clips, .. MishapsPackage.MishapClips, .. GamesPackage.Clips,
        .. CosyPackage.CosyClips, .. DuduPackage.Clips, .. LabPackage.Clips,
        .. MishapsPackage.ScreenTurnClips, .. MishapsPackage.ThrowClips,
    ]);

    static readonly Lazy<IReadOnlyDictionary<string, ReactionClip>> byName = new(() =>
    {
        var d = new Dictionary<string, ReactionClip>(StringComparer.Ordinal);
        foreach (var c in All) d.TryAdd(c.Name, c);   // first one wins, like Swift first(where:)
        return d;
    });

    public static IReadOnlyList<ReactionClip> All => all.Value;

    public static ReactionClip? Named(string name) => byName.Value.GetValueOrDefault(name);
}
