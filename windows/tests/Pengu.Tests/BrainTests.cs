using System.Numerics;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests;

public class BrainTests
{
    const double Dt = 1.0 / 30;

    static PenguinScene NewScene() =>
        new(Glb.Load(Path.Combine(Repo.Assets, "blockout.glb")), FurParams.Load(Path.Combine(Repo.Assets, "params.json")));

    static PenguinBrain NewBrain(PenguinScene scene, PetPrefs? prefs = null, IBrainEffects? effects = null,
                                 IReactionCatalog? catalog = null, IBrainSound? sound = null, IMusicSignal? music = null)
    {
        var p = prefs ?? new PetPrefs();
        var b = new PenguinBrain(scene, () => p, sound, effects, music, catalog, BrainMath.MakeBrainRng(12345));
        b.WallClock = () => 1000;   // fixed: no "welcome back", deterministic policy
        b.LocalHour = () => 12;
        return b;
    }

    static void AssertFinite(PenguinScene s)
    {
        Assert.True(float.IsFinite(s.EyeOpen) && float.IsFinite(s.HappyEyes), "eye values");
        Assert.True(float.IsFinite(s.Gaze.X) && float.IsFinite(s.Gaze.Y), "gaze");
        Assert.NotEmpty(s.Pose);
        foreach (var (name, p) in s.Pose)
            foreach (var v in new[] { p.Position, p.Rotation, p.Scale })
                Assert.True(float.IsFinite(v.X) && float.IsFinite(v.Y) && float.IsFinite(v.Z), $"{name}: {v}");
        foreach (var sp in s.Sprites) Assert.True(double.IsFinite(sp.X + sp.Y + sp.Z + sp.Size + sp.Alpha));
    }

    sealed class FakeEffects : IBrainEffects
    {
        public Action? OnSceneEnded { get; set; }
        public bool IsActive { get; set; }
        public bool HasScene { get; set; }
        public bool SceneIsLive { get; set; }
        public double? Limit;
        public double? WindowFallLimit() => Limit;
        public int Landed, Stopped, Thrown, Bounced, Splat, Bonk, Settled, SmallDrop, Feeds, Finished;
        public void WindowLanded() => Landed++;
        public void Stop() { Stopped++; IsActive = false; }
        public ReactionPose? Advance(double dt) => null;
        public void FinishFrame(PenguinScene scene) => Finished++;
        public bool HasDragScene { get; set; }
        public bool DragDizzyActive => false;
        public bool StartDrag() { HasDragScene = true; return true; }
        public void FeedDrag(PetMotion motion, double dt) => Feeds++;
        public void DragThrown(VectorD velocity) => Thrown++;
        public void DragBounced(double speed, VectorD normal) => Bounced++;
        public void DragWallSplat(int side) => Splat++;
        public void DragCeilingBonk() => Bonk++;
        public void DragSettled() => Settled++;
        public bool HasDragPreview(string name) => name == "drag.hold";
        public void PlayDragPreview(string name) { }
        public string? FallId = "parachute";
        public string? PlayFall(double height, string? lastSceneId, double roll) { IsActive = FallId != null; return FallId; }
        public bool PlayFallPreview(string name) => false;
        public void PlaySmallDrop() => SmallDrop++;
    }

    [Fact]
    public void TenSecondsOfIdleStaysFinite()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var m = new PetMotion { CursorOffset = new VectorD(120, -40) };
        for (int i = 0; i < 300; i++) { b.Update(m, Dt); AssertFinite(s); }
    }

    [Fact]
    public void AllMotionStatesStayFinite()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var states = new Action<PetMotion>[]
        {
            m => m.Walking = true, m => { m.Walking = false; m.Sleeping = true; }, m => { m.Sleeping = false; m.Sitting = true; },
            m => { m.Sitting = false; m.Hop = 0.5; }, m => { m.Hop = null; m.Dragging = true; m.DragVelocity = new VectorD(900, -200); },
            m => { m.Dragging = false; m.Airborne = true; }, m => { m.Airborne = false; m.LookingAround = true; },
        };
        var motion = new PetMotion();
        foreach (var set in states)
        {
            set(motion);
            for (int i = 0; i < 60; i++) { b.Update(motion, Dt); AssertFinite(s); }
        }
        foreach (var mood in Enum.GetValues<AgentMood>())
        {
            b.Handle(new PetEvent.Agent(mood));
            for (int i = 0; i < 120; i++) { b.Update(new PetMotion(), Dt); AssertFinite(s); }
        }
    }

    [Fact]
    public void FirstIdleFrameMatchesTheAnimatorPose()
    {
        var s = NewScene();
        var b = NewBrain(s);
        b.Update(new PetMotion(), Dt);

        var a = new PenguinAnimator(s.MakeRest());
        a.SetState(PenguinAnimationState.Idle);
        a.WalkRate = 1;
        a.Update(Dt);
        var tr = a.Transforms;
        Assert.Equal(tr.Root.Position.Y, s.Pose["root"].Position.Y, 6);
        Assert.Equal(tr.Body.Scale.Y, s.Pose["body"].Scale.Y, 6);
        Assert.Equal(tr.Body.Scale.X, s.Pose["body"].Scale.X, 6);
        Assert.Equal(tr.Head.Rotation.Z, s.Pose["head"].Rotation.Z, 6);
        Assert.Equal(tr.FlipperL.Rotation.Z, s.Pose["flipper_L"].Rotation.Z, 6);
        Assert.Equal(-tr.FlipperR.Rotation.Z, -s.Pose["flipper_R"].Rotation.Z, 6);
        Assert.Equal(0f, s.Pose["root"].Rotation.Y, 6);
        Assert.Equal(0f, s.Gaze.X, 6);
    }

    [Fact]
    public void WalkingTurnsTheBodyAndMovesTheFeet()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var m = new PetMotion { Walking = true, Direction = 1, Speed = 60 };
        float minZ = float.MaxValue, maxZ = float.MinValue;
        for (int i = 0; i < 120; i++)
        {
            b.Update(m, Dt);
            if (i >= 30) { var z = s.Pose["foot_L"].Position.Z; minZ = Math.Min(minZ, z); maxZ = Math.Max(maxZ, z); }
        }
        Assert.True(maxZ - minZ > 0.1f, $"foot stride range {maxZ - minZ}");          // 0.16 * sin amplitude
        Assert.Equal(0.75f, s.Pose["root"].Rotation.Y, 2);                             // K.walkYaw toward screen right
        Assert.InRange(s.Gaze.X, 0.8f, 0.86f);                                         // dir * 0.85

        m.Direction = -1;
        for (int i = 0; i < 90; i++) b.Update(m, Dt);
        Assert.Equal(-0.75f, s.Pose["root"].Rotation.Y, 2);
    }

    [Fact]
    public void PhysicsEventsDoNotThrowWithoutEffects()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var m = new PetMotion();
        PetEvent[] events =
        [
            new PetEvent.Poke(), new PetEvent.PickedUp(), new PetEvent.Thrown(new VectorD(1500, 300)),
            new PetEvent.Bounced(200, new VectorD(0, 1)), new PetEvent.WallSplat(-1), new PetEvent.CeilingBonk(), new PetEvent.Settled(),
            new PetEvent.Dropped(300, 100), new PetEvent.Landed(500), new PetEvent.Landed(100), new PetEvent.HopStart(),
            new PetEvent.FellAsleep(), new PetEvent.WokeUp(), new PetEvent.Agent(AgentMood.NeedsYou), new PetEvent.React("fall.x"),
            new PetEvent.React("drag.x"), new PetEvent.React("love"),
        ];
        foreach (var e in events)
        {
            b.Handle(e);
            for (int i = 0; i < 10; i++) { b.Update(m, Dt); AssertFinite(s); }
        }
    }

    [Fact]
    public void HardLandingSquashesAndWobbles()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var m = new PetMotion();
        for (int i = 0; i < 30; i++) b.Update(m, Dt);
        float before = s.Pose["body"].Scale.Y;
        b.Handle(new PetEvent.Landed(900));
        Assert.False(b.WantsToStayStill);
        b.Update(m, Dt);
        b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);                         // wobble (speed > 400 pt/s) counts as a reaction
        Assert.True(Math.Abs(s.Pose["body"].Scale.Y - before) > 1e-3f);
        for (int i = 0; i < 60; i++) b.Update(m, Dt);
        Assert.False(b.WantsToStayStill);                        // wobble lasts 1.0 s
    }

    [Fact]
    public void ThrowEventsReachTheDragSceneAndDefaultsAreSafe()
    {
        var fx = new FakeEffects();
        var s = NewScene();
        var b = NewBrain(s, effects: fx);
        b.Handle(new PetEvent.Thrown(new VectorD(2000, 0)));     // no scene yet: start one, then forward
        Assert.Equal(1, fx.Thrown);
        b.Handle(new PetEvent.Bounced(300, new VectorD(0, 1)));
        b.Handle(new PetEvent.WallSplat(1));
        b.Handle(new PetEvent.CeilingBonk());
        b.Handle(new PetEvent.Settled());
        Assert.Equal((1, 1, 1, 1), (fx.Bounced, fx.Splat, fx.Bonk, fx.Settled));
        b.Update(new PetMotion(), Dt);
        Assert.Equal(1, fx.Feeds);
        Assert.Equal(1, fx.Finished);
    }

    [Fact]
    public void ThrowEffectsOffSkipsTheDragScene()
    {
        var fx = new FakeEffects();
        var b = NewBrain(NewScene(), new PetPrefs { ThrowEffects = false }, fx);
        b.Handle(new PetEvent.Thrown(new VectorD(2000, 0)));
        Assert.Equal(0, fx.Thrown);
    }

    [Fact]
    public void FellAsleepClosesTheEyes()
    {
        var s = NewScene();
        var b = NewBrain(s);
        var m = new PetMotion();
        for (int i = 0; i < 10; i++) b.Update(m, Dt);
        float awake = s.EyeOpen;
        b.Handle(new PetEvent.FellAsleep());
        m.Sleeping = true;
        float prev = awake;
        b.Update(m, Dt);
        Assert.True(s.EyeOpen < prev);
        for (int i = 0; i < 60; i++) b.Update(m, Dt);
        Assert.True(s.EyeOpen < 0.08f, $"eye {s.EyeOpen}");      // tEye = 0.04, no blink while asleep
    }

    [Fact]
    public void ReactWithUnknownNameIsANoOp()
    {
        var s = NewScene();
        var b = NewBrain(s);
        b.Handle(new PetEvent.React("unknown"));
        b.Handle(new PetEvent.React("love"));                    // empty catalog
        b.Handle(new PetEvent.React(""));
        for (int i = 0; i < 30; i++) b.Update(new PetMotion(), Dt);
        Assert.False(b.WantsToStayStill);
        AssertFinite(s);
    }

    [Fact]
    public void ReactPlaysACatalogClipAndKeepsThePetStill()
    {
        var clip = new ReactionClip("test", "Test", 1.0, true, t => new ReactionPose { HeadYaw = 0.4, Squash = 0.1 });
        var s = NewScene();
        var b = NewBrain(s, catalog: new ListReactionCatalog([clip]));
        b.Handle(new PetEvent.React("test"));
        b.Update(new PetMotion(), 0.5);
        Assert.True(b.WantsToStayStill);
        Assert.True(s.Pose["head"].Rotation.Y > 0.1f);
        for (int i = 0; i < 40; i++) b.Update(new PetMotion(), Dt);
        Assert.False(b.WantsToStayStill);
    }

    [Fact]
    public void PokeAnnoysThenThirdPokeMakesItDizzy()
    {
        var b = NewBrain(NewScene());
        var m = new PetMotion();
        Assert.False(b.WantsToStayStill);
        b.Handle(new PetEvent.Poke());
        b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);                          // annoyed 0.9 s
        for (int i = 0; i < 36; i++) b.Update(m, Dt);
        Assert.False(b.WantsToStayStill);
        b.Handle(new PetEvent.Poke()); b.Handle(new PetEvent.Poke()); b.Handle(new PetEvent.Poke());   // 3 within 2 s of brain time
        b.Update(m, Dt);
        for (int i = 0; i < 40; i++) b.Update(m, Dt);             // > 0.9 s: annoyed would be over, dizzy (2.5 s) is not
        Assert.True(b.WantsToStayStill);
        for (int i = 0; i < 60; i++) b.Update(m, Dt);
        Assert.False(b.WantsToStayStill);
    }

    [Fact]
    public void WakingUpYawnsForTwoSeconds()
    {
        var b = NewBrain(NewScene());
        var m = new PetMotion();
        b.Handle(new PetEvent.WokeUp());
        b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);
        for (int i = 0; i < 50; i++) b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);                          // 1.7 s
        for (int i = 0; i < 20; i++) b.Update(m, Dt);
        Assert.False(b.WantsToStayStill);                         // 2.4 s > yawnDuration
    }

    [Fact]
    public void NeedsYouKeepsStillFor1_5Seconds()
    {
        var b = NewBrain(NewScene());
        var m = new PetMotion();
        b.Handle(new PetEvent.Agent(AgentMood.NeedsYou));
        b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);
        for (int i = 0; i < 60; i++) b.Update(m, Dt);             // 2 s: alertT >= alertStill
        Assert.False(b.WantsToStayStill);
    }

    [Fact]
    public void FallSpeedLimitFollowsTheLiveScene()
    {
        var fx = new FakeEffects { Limit = 90, SceneIsLive = true, HasScene = true };
        var b = NewBrain(NewScene(), effects: fx);
        Assert.Null(b.FallSpeedLimit);
        b.Handle(new PetEvent.Dropped(400, 50));
        Assert.Equal(90.0, b.FallSpeedLimit);
        fx.Limit = 110;
        b.Update(new PetMotion(), Dt);
        Assert.Equal(110.0, b.FallSpeedLimit);                    // refreshed every frame while the scene is live
        b.Handle(new PetEvent.Landed(300));
        Assert.Null(b.FallSpeedLimit);
        Assert.Equal(1, fx.Landed);                               // the scene plays its own landing
        // scene end clears it too
        b.Handle(new PetEvent.Dropped(400, 50));
        Assert.NotNull(b.FallSpeedLimit);
        fx.OnSceneEnded!();
        Assert.Null(b.FallSpeedLimit);
    }

    [Fact]
    public void FallSpeedLimitIsNullWithoutEffectsOrWhenScenesAreOff()
    {
        var b = NewBrain(NewScene());
        b.Handle(new PetEvent.Dropped(400, 50));
        Assert.Null(b.FallSpeedLimit);
        var fx = new FakeEffects { Limit = 90 };
        var b2 = NewBrain(NewScene(), new PetPrefs { FallScenes = false }, fx);
        b2.Handle(new PetEvent.Dropped(400, 50));
        Assert.Null(b2.FallSpeedLimit);
        b2.Handle(new PetEvent.Landed(100));                      // small drop pending: plays the boing instead
        Assert.Equal(1, fx.SmallDrop);
    }

    [Fact]
    public void IdleReactionSchedulerIsExposed()
    {
        var b = NewBrain(NewScene());
        Assert.Equal(IdleFrequency.Normal, b.IdleReactions.Frequency);
        b.IdleReactions.SetFrequency(IdleFrequency.Off);
        Assert.Equal(IdleFrequency.Off, b.IdleReactions.Frequency);
        b.IdleReactionsBlocked = true;
        Assert.True(b.IdleReactionsBlocked);
    }

    [Fact]
    public void IdleReactionStartsAClipFromTheCatalog()
    {
        var clips = IdleReactionScheduler.Reactions.Select(n => new ReactionClip(n, n, 2.0, true, _ => ReactionPose.Neutral)).ToList();
        var sound = new CountingSound();
        var s = NewScene();
        var b = NewBrain(s, new PetPrefs { IdleReactions = IdleFrequency.Often }, catalog: new ListReactionCatalog(clips), sound: sound);
        var m = new PetMotion();
        for (int i = 0; i < 30 * 60 && sound.Clips.Count == 0; i++) b.Update(m, Dt);
        Assert.NotEmpty(sound.Clips);
        Assert.Contains(sound.Clips[0], IdleReactionScheduler.Reactions);
    }

    [Fact]
    public void SoundSeesEventsAndFootsteps()
    {
        var sound = new CountingSound();
        var b = NewBrain(NewScene(), sound: sound);
        b.Handle(new PetEvent.Poke());
        b.Update(new PetMotion { Walking = true }, Dt);
        Assert.Single(sound.Events);
        Assert.Equal(1, sound.Walks);
    }

    [Fact]
    public void MusicDanceCyclePlaysTheDanceClipWhenMusicIsOn()
    {
        var dance = new ReactionClip("dance", "Dance", 4.0, true, _ => ReactionPose.Neutral);
        var b = NewBrain(NewScene(), catalog: new ListReactionCatalog([dance]), music: new Music(true));
        var m = new PetMotion();
        for (int i = 0; i < 60; i++) b.Update(m, Dt);
        Assert.True(b.WantsToStayStill);                          // dance started after the 0.7 s first delay
    }

    sealed class Music(bool on) : IMusicSignal { public bool IsPlaying => on; }

    sealed class CountingSound : IBrainSound
    {
        public List<PetEvent> Events = [];
        public List<string> Clips = [];
        public int Walks;
        public void Observe(PetEvent e) => Events.Add(e);
        public void ClipStarted(string name) => Clips.Add(name);
        public void WalkFrame(double stepPhase, bool walking) { if (walking) Walks++; }
    }

    [Fact]
    public void PolicyPicksWaitingForANeedsYouTrigger()
    {
        var p = new ReactionPolicy();
        p.Submit(new ReactionTrigger.NeedsYou(), 0);
        var ctx = new ReactionContext { CardWaiting = true };
        Assert.Null(p.Tick(1.0, ctx));                            // waitingDelay 1.3 s
        Assert.Equal(new ReactionPlay("waiting", ReactionPolicy.AttentionPriority), p.Tick(1.4, ctx));
        Assert.Null(p.Tick(1.5, ctx));
    }

    [Fact]
    public void PolicyTaskFinishedPicksCelebrateOrLoveWink()
    {
        var p = new ReactionPolicy();
        p.Submit(new ReactionTrigger.TaskFinished(200), 0);
        Assert.Equal("celebrate", p.Tick(1, new ReactionContext())!.Value.Clip);
        var q = new ReactionPolicy();
        q.Submit(new ReactionTrigger.TaskFinished(30), 0);
        Assert.Equal("love", q.Tick(1, new ReactionContext())!.Value.Clip);          // love <= wink (both never played)
        q.Submit(new ReactionTrigger.TaskFinished(5), 100);
        Assert.Null(q.Tick(101, new ReactionContext()));                              // too short
    }

    [Fact]
    public void PolicyBlocksWhileSleepingAndGatesLateNightTired()
    {
        var p = new ReactionPolicy();
        p.Submit(new ReactionTrigger.TaskFailed(), 0);
        Assert.Null(p.Tick(1, new ReactionContext { Sleeping = true }));
        Assert.Equal("surprised", p.Tick(2, new ReactionContext())!.Value.Clip);
        var late = new ReactionContext { IdleCalm = true, Hour = 2, Roll = 0.1 };
        Assert.Equal("tired", new ReactionPolicy().Tick(100, late)!.Value.Clip);
        Assert.True(ReactionPolicy.ShouldStopBusyLoop("typing", new ReactionContext { Busy = false }));
        Assert.False(ReactionPolicy.ShouldStopBusyLoop("wink", new ReactionContext { Busy = false }));
    }
}
