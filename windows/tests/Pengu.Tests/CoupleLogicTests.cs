using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

// Port of Tests/CoupleLogicTests.swift.
public class CoupleLogicTests
{
    static readonly RangeD R = new(0, 1000);

    static CoupleEpisode Ep(string id, CoupleSceneKind kind, double w = 1, double lo = 0, double hi = 1, bool hammer = false) =>
        new(id, id, kind, [new CoupleStepKind.Wait(1)]) { Weight = w, AngerRange = new(lo, hi), UsesHammer = hammer };

    static readonly CoupleEpisode[] Cat =
    [
        Ep("F1", CoupleSceneKind.Fun), Ep("F2", CoupleSceneKind.Fun, w: 3), Ep("T1", CoupleSceneKind.Tease),
        Ep("X1", CoupleSceneKind.Fight, lo: 0.5, hammer: true), Ep("M1", CoupleSceneKind.MakeUp, lo: 0.2),
        Ep("W1", CoupleSceneKind.Cozy, hi: 0.3), Ep("G1", CoupleSceneKind.Greeting), Ep("R1", CoupleSceneKind.Reaction),
    ];

    static CoupleEpisode? Pick(IEnumerable<CoupleEpisode> all, double anger, double q, string? last = null,
                               CoupleSceneKind? lastKind = null, bool hammer = true, CoupleSceneKind? force = null) =>
        CoupleLogic.PickEpisode(all, anger, hammer, last, lastKind, q, q, force);

    [Fact]
    public void Delays()
    {
        foreach (var f in Enum.GetValues<CoupleFrequency>())
        {
            Assert.Equal(f.DelayRange().LowerBound, CoupleLogic.NextVisitDelay(f, 0));
            Assert.Equal(f.DelayRange().UpperBound, CoupleLogic.NextVisitDelay(f, 1));
        }
        Assert.True(CoupleFrequency.Often.DelayRange().UpperBound < CoupleFrequency.Rare.DelayRange().LowerBound);
    }

    [Fact]
    public void MeetSpot()
    {
        var gap = CoupleLogic.SideGap(200);
        Assert.Equal((500 + gap, true), CoupleLogic.MeetSpot(500, R, gap, true));
        Assert.Equal((500 - gap, false), CoupleLogic.MeetSpot(500, R, gap, false));
        Assert.Equal((990 - gap, false), CoupleLogic.MeetSpot(990, R, gap, true));
        Assert.Equal((5 + gap, true), CoupleLogic.MeetSpot(5, R, gap, false));
        Assert.InRange(CoupleLogic.MeetSpot(500, new(480, 520), gap, true).X, 480, 520);
    }

    [Fact]
    public void ScriptAndWalk()
    {
        for (int i = 0; i < 20; i++)
        {
            var s = CoupleLogic.Script([i / 20.0, i * 7 % 20 / 20.0, i * 3 % 20 / 20.0, 0.5]);
            Assert.Equal(new CoupleAct.Clip(CoupleLogic.MeetClip, 2.6), s[0]);
            Assert.Equal(CoupleLogic.WaveClip, Assert.IsType<CoupleAct.Clip>(s[^1]).Name);
        }
        Assert.True(CoupleLogic.Script([]).Count >= 3);
        var w = CoupleLogic.WalkTargets(300, 400, R, 200);
        Assert.Equal((500.0, 600.0, 1.0), w);
        Assert.Equal((100.0, 200.0, -1.0), CoupleLogic.WalkTargets(600, 700, R, 500));
        var none = CoupleLogic.WalkTargets(0, 1000, R, 300);
        Assert.Equal((0.0, 1000.0), (none.Left, none.Right));
        Assert.Equal("couple-hold", CoupleLogic.ClipName("couple-hold", true));
        Assert.Equal("couple-hold-l", CoupleLogic.ClipName("couple-hold", false));
        Assert.Equal(CoupleRole.Her, CoupleRole.Him.Other());
        Assert.Equal(CoupleRole.Him, CoupleRole.Her.Other());
    }

    [Fact]
    public void SceneSelection()
    {
        for (int i = 0; i < 30; i++)
        {
            double q = i / 30.0;
            var calm = Pick(Cat, 0, q)!;
            Assert.True(calm.AngerRange.LowerBound <= 0 && calm.Kind is not (CoupleSceneKind.Greeting or CoupleSceneKind.Reaction));
            var mad = Pick(Cat, 0.9, q)!;
            Assert.InRange(0.9, mad.AngerRange.LowerBound, mad.AngerRange.UpperBound);
            Assert.False(Pick(Cat, 0.9, q, hammer: false)!.UsesHammer);
        }
        Assert.Null(Pick(Cat, 0, 0, force: CoupleSceneKind.Fight));
        for (int i = 0; i < 20; i++) Assert.Equal("F1", Pick(Cat, 0, i / 20.0, "F2", CoupleSceneKind.Fun, force: CoupleSceneKind.Fun)?.Id);
        Assert.Null(Pick([Ep("A", CoupleSceneKind.Fun)], 0, 0, "A", CoupleSceneKind.Fun));
        Assert.Equal(CoupleSceneKind.MakeUp, Pick(Cat, 0.8, 0.5, "X1", CoupleSceneKind.Fight)?.Kind);
        int f2 = 0;
        for (int i = 0; i < 100; i++)
            if (CoupleLogic.PickEpisode(Cat, 0, true, null, null, 0, (i + 0.5) / 100, CoupleSceneKind.Fun)?.Id == "F2") f2++;
        Assert.Equal(75, f2);
        Assert.Equal("G1", CoupleLogic.PickGreeting(Cat, 0.3)?.Id);
        Assert.Null(CoupleLogic.PickGreeting([], 0));
    }

    [Fact]
    public void Slots()
    {
        Assert.All(CoupleLogic.PlanSlots(CoupleSceneFrequency.Off, CoupleVisitLength.Long, [0.9, 0, 0, 0]), s => Assert.Equal(CoupleSlot.Classic, s));
        Assert.Equal([CoupleSlot.Scene], CoupleLogic.PlanSlots(CoupleSceneFrequency.Often, CoupleVisitLength.Short, [0.9, 0.1]));
        foreach (var len in Enum.GetValues<CoupleVisitLength>())
            for (int i = 0; i < 10; i++)
                Assert.InRange(CoupleLogic.PlanSlots(CoupleSceneFrequency.Sometimes, len, [i / 10.0, 0.5, 0.5, 0.5]).Count, len.Slots().Lo, len.Slots().Hi);
        Assert.Equal([new CoupleStepKind.Play("couple-nuzzle", 3.8)], CoupleLogic.ClassicSteps(0.1));
        Assert.Equal(0, CoupleSceneFrequency.Off.SceneChance());
        Assert.True(CoupleSceneFrequency.Often.SceneChance() > CoupleSceneFrequency.Sometimes.SceneChance());
    }

    [Fact]
    public void ClipResolution()
    {
        HashSet<string> have = ["a", "a-l", "b-him", "b-her", "b-him-l", "b-her-l", "c", "d-him", "d-him-l", "d-her"];
        Assert.Equal("a", CoupleLogic.ResolveClip("a", CoupleRole.Him, have.Contains));
        Assert.Equal("b-her", CoupleLogic.ResolveClip("b", CoupleRole.Her, have.Contains));
        Assert.Null(CoupleLogic.ResolveClip("zz", CoupleRole.Her, have.Contains));
        var gaps = CoupleLogic.ClipGaps(new[] { "a", "b", "c", "d", "zz" }.Select(n => new CoupleStepKind.Play(n, 1)), have.Contains);
        Assert.Equal(4, gaps.Count);
        Assert.Contains(gaps, g => g.Contains("c-l"));
        Assert.Contains(gaps, g => g.Contains("d-her-l"));
        Assert.Contains(gaps, g => g.StartsWith("zz"));
    }

    [Fact]
    public void Mood()
    {
        var m = new CoupleMood();
        m.Advance(1_000_000);
        m.BumpAnger(1);
        m.Advance(1_000_100);
        Assert.InRange(m.Anger, 0.4, 0.6);
        m.Advance(1_000_000 + CoupleMood.AngerSecondsToCalm + 1);
        Assert.Equal(0, m.Anger);
        Assert.True(CoupleMood.AngerSecondsToCalm <= 240);
        m.BumpAnger(5); Assert.Equal(1, m.Anger);
        m.BumpAnger(-5); Assert.Equal(0, m.Anger);
        m.BumpAnger(0.9); m.CalmAfterAbort(); Assert.True(m.Anger <= 0.35);

        var am = new CoupleMood();
        am.Advance(86400 * 100);
        var a0 = am.Affinity;
        am.Add(CoupleEvent.TaskFinished); am.Add(CoupleEvent.Visit); am.Add(CoupleEvent.Poke); am.Add(CoupleEvent.Hug);
        Assert.True(am.Affinity > a0 && am.Affinity <= 1);
        var before = am.Affinity;
        am.Advance(86400 * 101 + 5);
        Assert.True(am.Affinity < before);
        am.Advance(86400 * 101 + 3600);
        var same = am.Affinity;
        am.Advance(86400 * 101 + 7200);
        Assert.Equal(same, am.Affinity);
        for (int i = 0; i < 100; i++) am.Add(CoupleEvent.TaskFinished);
        Assert.Equal(1, am.Affinity);
        Assert.Equal(0.6, am.VisitDelayFactor, 12);
        Assert.Equal(1, new CoupleMood { Affinity = 0 }.VisitDelayFactor);
    }

    [Fact]
    public void Reactions()
    {
        static CoupleReactionPlan P(CoupleTrigger t, bool together = false, double roll = 0.5) => CoupleReactionLogic.Plan(t, together, roll);
        var fin = P(CoupleTrigger.TaskFinished, true);
        Assert.True(fin.AngerDelta < 0 && fin.Event == CoupleEvent.TaskFinished && fin.TogetherSteps.Count == 2);
        var apart = P(CoupleTrigger.TaskFinished);
        Assert.True(apart.TogetherSteps.Count == 0 && apart.HerClips.Count > 0 && apart.ClipDelay > 0);
        var err = P(CoupleTrigger.Error, roll: 1);
        Assert.True(err.AngerDelta > 0);
        Assert.InRange(err.ComfortDelay!.Value, 6, 8.01);
        Assert.Null(P(CoupleTrigger.Error, true).ComfortDelay);
        Assert.True(P(CoupleTrigger.PokeHer).AngerDelta < 0);
        Assert.True(P(CoupleTrigger.PokeHim, roll: 0.1).RunToHer);
        Assert.False(P(CoupleTrigger.PokeHim, roll: 0.9).RunToHer);
        Assert.Equal("B8", P(CoupleTrigger.ManyPokesHim).JealousScene);
        Assert.True(P(CoupleTrigger.PartnerFellAsleep, roll: 0).SleepFollowDelay >= 4);
        Assert.True(P(CoupleTrigger.PartnerFellAsleep, roll: 1).SleepFollowDelay <= 9.01);
        Assert.Equal("y", CoupleReactionLogic.FirstExisting(["x", "y", "z"], n => n is "y" or "z"));
        var pt = new PokeTracker();
        int last = 0;
        for (int i = 0; i < 5; i++) last = pt.Record(i);
        Assert.True(PokeTracker.IsMany(last));
        Assert.Equal(1, pt.Record(100));
    }

    [Fact]
    public void ShippedCatalogue()
    {
        var ids = new HashSet<string>();
        foreach (var e in CoupleEpisodes.All)
        {
            Assert.True(ids.Add(e.Id), e.Id);
            Assert.True(e.Steps.Count > 0 && e.Weight > 0, e.Id);
        }
    }
}
