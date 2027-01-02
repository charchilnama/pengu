using Pengu.Core.Reactions;

namespace Pengu.Core;

// Port of CoupleEpisode.swift: couple scenes as data. The director runs the steps; scene authors only describe what happens.
// Clip naming: a Play(base) step plays, on each pet, "<base>-him" / "<base>-her" when it exists, otherwise "<base>",
// as the "-l" (mirrored) variant on the pet whose partner stands on its left.

public enum CoupleRole { Him, Her }

public static class CoupleRoleExtensions
{
    public static CoupleRole Other(this CoupleRole r) => r == CoupleRole.Him ? CoupleRole.Her : CoupleRole.Him;
    /// <summary>Swift rawValue ("him" / "her").</summary>
    public static string Id(this CoupleRole r) => r == CoupleRole.Him ? "him" : "her";
}

/// <summary>Swift CoupleStepKind.</summary>
public abstract record CoupleStepKind
{
    CoupleStepKind() { }

    /// <summary>Both play their clip for Seconds (the step waits that long, plus a short settle).</summary>
    public sealed record Play(string Base, double Seconds) : CoupleStepKind;
    /// <summary>She throws something: like PlayAt, but with an explicit clip for each of them.</summary>
    public sealed record Toss(string Her, string Him, double Gap) : CoupleStepKind;
    /// <summary>She grabs him and throws him across the floor (real flight physics).</summary>
    public sealed record Launch(double Gap) : CoupleStepKind;
    /// <summary>Both walk the same way at the same speed (design pt).</summary>
    public sealed record WalkTogether(double Distance) : CoupleStepKind;
    /// <summary>Like Play, but first walks both to Gap design pt between the window origins (at most ~4 s).</summary>
    public sealed record PlayAt(string Base, double Seconds, double Gap) : CoupleStepKind;
    /// <summary>Chaser runs behind the other pet (~2x speed, hops); the other runs away along the floor.</summary>
    public sealed record Chase(CoupleRole Chaser, double Seconds) : CoupleStepKind;
    /// <summary>The follower trails Leader at a distance while the leader walks on.</summary>
    public sealed record Follow(CoupleRole Leader, double Seconds) : CoupleStepKind;
    /// <summary>Who walks off alone; the other stays.</summary>
    public sealed record LeaveAlone(CoupleRole Who, double Distance) : CoupleStepKind;
    /// <summary>Both stand side by side again.</summary>
    public sealed record Regroup : CoupleStepKind;
    public sealed record Sit(double Seconds) : CoupleStepKind;
    public sealed record Wait(double Seconds) : CoupleStepKind;
    /// <summary>Changes her anger by Delta (clamped 0...1).</summary>
    public sealed record Anger(double Delta) : CoupleStepKind;
}

/// <summary>Which family a scene belongs to.</summary>
public enum CoupleSceneKind { Greeting, Fun, Tease, Fight, MakeUp, Cozy, Reaction }

public sealed record CoupleEpisode(string Id, string Title, CoupleSceneKind Kind, IReadOnlyList<CoupleStepKind> Steps)
{
    public double Weight { get; init; } = 1;
    /// <summary>Only offered while her anger is in this (closed) range.</summary>
    public RangeD AngerRange { get; init; } = new(0, 1);
    /// <summary>Needs the "Hammer scenes" setting on.</summary>
    public bool UsesHammer { get; init; }
    /// <summary>Needs both pets on one screen.</summary>
    public bool SameScreen { get; init; } = true;

    public bool Equals(CoupleEpisode? o) =>
        o is not null && Id == o.Id && Title == o.Title && Kind == o.Kind && Steps.SequenceEqual(o.Steps) &&
        Weight == o.Weight && AngerRange == o.AngerRange && UsesHammer == o.UsesHammer && SameScreen == o.SameScreen;

    public override int GetHashCode() => Id.GetHashCode();
}

/// <summary>All scenes (Swift CoupleEpisodes). Each group is registered in its package file under Brain/Reactions/Couple/Packages.</summary>
public static class CoupleEpisodes
{
    public static IReadOnlyList<CoupleEpisode> All =>
    [
        .. StoryPackage.Episodes, .. MishapsPackage.Episodes, .. GamesPackage.Episodes,
        .. CosyPackage.Episodes, .. DuduPackage.Episodes,
    ];

    public static CoupleEpisode? Named(string id) => All.FirstOrDefault(e => e.Id == id);
}
