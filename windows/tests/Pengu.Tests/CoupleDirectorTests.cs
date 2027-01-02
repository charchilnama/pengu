using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

/// <summary>CoupleDirector driven through two fake pets on fake screens, 0.1 s per tick, no real clips.</summary>
public class CoupleDirectorTests
{
    const double PanelWidth = 200;

    sealed class FakeScreens : ICoupleScreens
    {
        public readonly Dictionary<nint, CoupleDisplay> All = new()
        {
            [1] = new(1, new(0, 0, 1000, 800), new(0, 0, 1000, 760)),
            [2] = new(2, new(1000, 0, 1000, 800), new(1000, 0, 1000, 760)),
        };
        public readonly List<(nint, int)> Rotations = [];
        public CoupleDisplay? Display(nint id) => All.GetValueOrDefault(id);
        public int Angle(nint id) => Rotations.LastOrDefault(r => r.Item1 == id).Item2;
        public void Rotate(nint id, int degrees) => Rotations.Add((id, degrees));
    }

    sealed class FakePet(World world, CoupleRole role, nint home, double x) : ICouplePet
    {
        public double X = x;
        public nint Display = home, Home = home;
        public bool Ready = true, Interrupted, Controlled, SnappedHome, CardOpen;
        double? target;
        double speed, travelLeft, flightLeft, travelX;
        nint travelTo;
        public readonly List<string> Log = [];
        public readonly List<string> Played = [];
        public (double Vx, double Vy)? Launched;
        public bool Flying => flightLeft > 0;

        public CoupleRole? CoupleRole => role;
        public CoupleSettings CoupleSettings => world.Settings;
        public bool CoupleCardOpen => CardOpen;
        public CoupleSnapshot? CoupleSnapshot => new(X, Display, Home,
            PetLogic.WalkRange(world.Screens.All[Display].VisibleFrame, PanelWidth), PanelWidth,
            Ready && !Flying, Interrupted || Flying, target != null, travelLeft > 0, Flying);
        public double CoupleWalkSpeed => 200;
        public double CoupleCurrentX => X;
        public bool? CoupleFrontRequest => null;

        public void CoupleBegin() { Controlled = true; Log.Add("begin"); }
        public void CoupleEnd() { Controlled = false; target = null; }
        public void CoupleWalk(double toX, double speedFactor = 1, bool bounce = false)
        {
            if (Flying || travelLeft > 0) return;
            var r = PetLogic.WalkRange(world.Screens.All[Display].VisibleFrame, PanelWidth);
            target = Math.Clamp(toX, r.LowerBound, r.UpperBound);
            speed = 200 * speedFactor;
        }
        public void CoupleSit() => target = null;
        public void CoupleStop() => target = null;
        public void CoupleReact(IReadOnlyList<string> names) => Log.Add("react " + names.FirstOrDefault());
        public void CoupleTravel(CoupleDisplay dest, double x) { travelLeft = 1; travelTo = dest.Id; travelX = x; target = null; Log.Add("travel " + dest.Id); }
        public void CoupleLaunch(double vx, double vy) { Launched = (vx, vy); flightLeft = 5; target = null; }
        public void CoupleOrder(ICouplePet above) { }
        public void CoupleFace(double dir) { }
        public void CouplePlay(string clip) => Played.Add(clip);
        public void CoupleSnapHome() { SnappedHome = true; Display = Home; travelLeft = 0; flightLeft = 0; }
        public void WakeUp() => Log.Add("wake");

        public void Step(double dt)
        {
            if (flightLeft > 0) flightLeft -= dt;
            if (travelLeft > 0 && (travelLeft -= dt) <= 0) { Display = travelTo; X = travelX; }
            if (target is { } t)
            {
                X += Math.Clamp(t - X, -speed * dt, speed * dt);
                if (Math.Abs(t - X) < 0.01) { X = t; target = null; }
            }
        }
    }

    sealed class World
    {
        public double Time = 100;
        public double Rnd = 0.5;
        public int Saves;
        public readonly CoupleSettings Settings = new() { Scenes = CoupleSceneFrequency.Off, Throws = false, VisitLength = CoupleVisitLength.Short };
        public readonly FakeScreens Screens = new();
        public readonly CoupleDirector Director;
        public readonly FakePet Him, Her;

        public World(bool oneScreen = false, IReadOnlyList<CoupleEpisode>? episodes = null, Func<string, bool>? clips = null)
        {
            Him = new FakePet(this, CoupleRole.Him, 1, 300);
            Her = new FakePet(this, CoupleRole.Her, oneScreen ? 1 : 2, oneScreen ? 600 : 1500);
            Director = new CoupleDirector(Screens, Settings, () => Saves++, new CoupleDirectorDeps
            {
                Now = () => Time,
                Wall = () => 1_000_000 + Time,
                Hour = () => 12,
                Random = () => Rnd,
                ClipExists = clips ?? (_ => true),
                Episodes = () => episodes ?? [],
            });
            Director.Attach(Him, Her);
        }

        public void Step(double seconds = 0.1)
        {
            for (int i = 0; i < Math.Round(seconds / 0.1); i++)
            {
                Time += 0.1;
                Him.Step(0.1); Her.Step(0.1);
                Director.Tick();
            }
        }

        /// <summary>Steps until the condition holds; fails after max seconds.</summary>
        public void Until(Func<bool> done, double max = 120)
        {
            for (double t = 0; !done(); t += 0.1)
            {
                Assert.True(t < max, "condition never held");
                Step();
            }
        }
    }

    [Fact]
    public void VisitOnTwoDisplays()
    {
        var w = new World();
        var affinity = w.Director.Mood.Affinity;
        Assert.True(w.Director.StartVisitNow());   // Rnd 0.5: she visits him
        Assert.True(w.Director.IsBusy);
        w.Until(() => w.Her.Display == 1);
        w.Until(() => !w.Director.IsBusy);
        Assert.Equal(["begin", "travel 1", "travel 2"], w.Her.Log);
        Assert.Equal((nint)2, w.Her.Display);
        Assert.Equal(["couple-meet-him", "couple-hold-him", "couple-wave-him"], w.Him.Played.Select(Bare));
        Assert.Equal(["couple-meet-her", "couple-hold-her", "couple-wave-her"], w.Her.Played.Select(Bare));
        // one of the two stands on the left and plays the mirrored version
        Assert.NotEqual(w.Him.Played[0].EndsWith("-l"), w.Her.Played[0].EndsWith("-l"));
        Assert.False(w.Him.Controlled || w.Her.Controlled);
        Assert.True(w.Director.Mood.Affinity > affinity);
        Assert.Equal(w.Director.Mood.Affinity, w.Settings.Affinity);
        Assert.True(w.Saves > 0 && w.Director.SecondsToNextVisit > 0);
    }

    static string Bare(string clip) => clip.EndsWith("-l") ? clip[..^2] : clip;

    [Fact]
    public void VisitOnOneDisplay()
    {
        var w = new World(oneScreen: true);
        Assert.False(w.Director.StartVisitNow());   // opt-in only
        w.Settings.SingleScreen = true;
        Assert.True(w.Director.StartVisitNow());
        w.Until(() => !w.Director.IsBusy);
        Assert.DoesNotContain(w.Her.Log, l => l.StartsWith("travel"));
        Assert.Equal(3, w.Her.Played.Count);
        Assert.True(Math.Abs(w.Her.X - w.Him.X) > PanelWidth);   // strolled off again
    }

    [Fact]
    public void ScheduledVisitStartsByItself()
    {
        var w = new World();
        w.Step(w.Director.SecondsToNextVisit - 1);
        Assert.False(w.Director.IsBusy);
        w.Step(2);
        Assert.True(w.Director.IsBusy);
    }

    [Fact]
    public void ThrowAskedWhileBusyWaitsThirtySeconds()
    {
        var w = new World();
        w.Her.Ready = false;
        w.Director.ThrowNow();
        Assert.False(w.Director.IsBusy);
        w.Step(20);
        w.Her.Ready = true;
        w.Step();
        Assert.True(w.Director.IsBusy);
        w.Until(() => !w.Director.IsBusy);
        Assert.StartsWith("toss-", w.Her.Played[0]);
        Assert.StartsWith("got-", w.Him.Played[0]);
        Assert.Equal(["couple-wave-her"], w.Her.Played.Skip(1).Select(Bare));

        var late = new World();
        late.Her.Ready = false;
        late.Director.ThrowNow();
        late.Step(31);
        late.Her.Ready = true;
        late.Step(1);
        Assert.False(late.Director.IsBusy);
    }

    [Fact]
    public void ThrowAskedMidVisitIsTheNextStep()
    {
        var w = new World();
        w.Director.StartVisitNow();
        w.Until(() => w.Her.Played.Count == 1);
        w.Director.ThrowNow();
        w.Until(() => w.Her.Played.Count == 2);
        Assert.StartsWith("toss-", w.Her.Played[1]);
        w.Until(() => !w.Director.IsBusy);
        Assert.Equal(4, w.Her.Played.Count);
    }

    [Fact]
    public void LaunchFlightIsNotAnInterruption()
    {
        var w = new World { Rnd = 0.1 };
        w.Settings.Throws = true;   // roll 0.1: the greeting throw is "throw him"
        Assert.True(w.Director.StartVisitNow());
        w.Until(() => w.Him.Launched != null);
        Assert.True(w.Him.Flying);
        Assert.Contains(w.Her.Played, c => Bare(c) == "throwhim-her");
        Assert.InRange(Math.Abs(w.Him.Launched!.Value.Vx), 380, 680);
        Assert.InRange(w.Him.Launched.Value.Vy, 480, 760);
        w.Step(2.5);   // past the clip, still flying: the step waits for the landing
        Assert.True(w.Him.Flying && w.Him.Controlled && w.Her.Controlled);
        w.Until(() => !w.Director.IsBusy);
        Assert.False(w.Her.SnappedHome || w.Him.SnappedHome);
        Assert.Contains(w.Her.Played, c => Bare(c) == "couple-wave-her");
    }

    [Fact]
    public void OpenCardMeansNoThrowingHim()
    {
        var w = new World { Rnd = 0.1 };
        w.Settings.Throws = true;
        w.Him.CardOpen = true;   // the primary's card
        w.Director.StartVisitNow();
        w.Until(() => !w.Director.IsBusy);
        Assert.Null(w.Him.Launched);
        Assert.Contains(w.Her.Played, c => c.StartsWith("toss-"));
    }

    [Fact]
    public void InterruptionCalmsHerAndSendsTheVisitorHome()
    {
        var w = new World();
        w.Director.StartVisitNow();
        w.Until(() => w.Her.Played.Count == 1);
        w.Director.Mood.BumpAnger(1);
        w.Him.Interrupted = true;   // dragged
        w.Step();
        Assert.True(w.Director.Mood.Anger <= 0.35);
        Assert.False(w.Him.Controlled);
        w.Step(5);
        Assert.Equal((nint)2, w.Her.Display);
        w.Until(() => !w.Director.IsBusy);
        Assert.Single(w.Her.Played);
        Assert.False(w.Her.Controlled);
    }

    [Fact]
    public void DisplayChangeAbortsAtOnce()
    {
        var w = new World();
        w.Director.StartVisitNow();
        w.Until(() => w.Her.Display == 1);
        w.Director.AbortVisit();
        Assert.False(w.Director.IsBusy);
        Assert.True(w.Her.SnappedHome);
        Assert.Equal((nint)2, w.Her.Display);
        Assert.False(w.Him.Controlled || w.Her.Controlled);

        var off = new World();
        off.Director.StartVisitNow();
        off.Settings.Enabled = false;
        off.Step();
        Assert.False(off.Director.IsBusy);
    }

    [Fact]
    public void ScreenTurn()
    {
        var w = new World();
        w.Director.TurnScreen(1, 180);
        Assert.True(w.Director.IsBusy);
        Assert.False(w.Director.IsTurningScreen);
        w.Until(() => w.Screens.Rotations.Count == 1);
        Assert.True(w.Director.IsTurningScreen);
        Assert.Contains(w.Her.Played, c => Bare(c) == "couple-turn-push");
        Assert.Contains(w.Him.Played, c => Bare(c) == "couple-turn-watch");
        w.Until(() => !w.Director.IsBusy);
        w.Director.TurnScreen(1, 180);   // already there
        Assert.False(w.Director.IsBusy);

        var blocked = new World();
        blocked.Her.Ready = false;
        blocked.Director.TurnScreen(1, 90);
        Assert.Equal([((nint)1, 90)], blocked.Screens.Rotations);
    }

    [Fact]
    public void PlayNowRunsGreetingSceneGoodbyeAndMakesUpAfterAFight()
    {
        CoupleEpisode[] eps =
        [
            new("G", "g", CoupleSceneKind.Greeting, [new CoupleStepKind.Play("hello", 1)]),
            new("X", "x", CoupleSceneKind.Fight, [new CoupleStepKind.Play("fight", 1)]) { AngerRange = new(0.5, 1) },
            new("M", "m", CoupleSceneKind.MakeUp, [new CoupleStepKind.Play("sorry", 1), new CoupleStepKind.Regroup()]),
        ];
        var w = new World(episodes: eps);
        Assert.False(w.Director.PlayNow("nope"));
        Assert.True(w.Director.PlayNow("X"));
        Assert.True(w.Director.Mood.Anger >= 0.5);
        w.Until(() => !w.Director.IsBusy);
        Assert.Equal(["hello-him", "fight-him", "sorry-him", "couple-wave-him"], w.Him.Played.Select(Bare));
        Assert.Equal("M", w.Director.LastScenePlayed);
    }

    [Fact]
    public void ErrorTriggerReactsInOrderThenComforts()
    {
        var w = new World();
        w.Director.Trigger(CoupleTrigger.Error);
        Assert.Empty(w.Her.Log);
        w.Step(0.2);
        Assert.Equal(["react couple-blame"], w.Her.Log);
        Assert.Empty(w.Him.Log);
        w.Step(0.4);
        Assert.Equal(["react couple-worried"], w.Him.Log);
        w.Step(7);   // comfort visit: he walks over to her
        Assert.True(w.Director.IsBusy);
        w.Until(() => !w.Director.IsBusy);
        Assert.Contains("travel 2", w.Him.Log);
        Assert.Contains(w.Him.Played, c => Bare(c) == "couple-worried-him");
    }

    /// <summary>What the Windows app has today: the real catalog (no "couple-worried" yet) and empty scene packs.</summary>
    [Fact]
    public void MissingClipsAndScenesDoNotStopAComfortVisitOrASceneRequest()
    {
        var w = new World(clips: n => Pengu.Core.Reactions.ReactionCatalog.Shared.Named(n) != null);
        w.Settings.Scenes = CoupleSceneFrequency.Often;
        Assert.False(w.Director.PlayNow("B8"));
        w.Director.Trigger(CoupleTrigger.ManyPokesHim);
        Assert.False(w.Director.IsBusy);
        w.Director.Trigger(CoupleTrigger.Error);
        w.Step(10);
        Assert.True(w.Director.IsBusy);
        w.Until(() => !w.Director.IsBusy);
        Assert.Contains("travel 2", w.Him.Log);
        Assert.Equal(w.Him.Home, w.Him.Display);
        Assert.DoesNotContain(w.Him.Played, c => c.StartsWith("couple-worried"));
    }
}
