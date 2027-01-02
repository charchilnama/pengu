using System.Numerics;

namespace Pengu.Core;

/// <summary>
/// Port of Sources/Pengu/Brain/PenguinBrain.swift: Pengu's character brain. Turns <see cref="PetMotion"/> + <see cref="PetEvent"/>
/// into the penguin's body animation, eyes and gaze, written to a <see cref="PenguinScene"/> (the Swift PenguinRenderer).
/// The window moves (pet controller); the brain only animates in place. Everything is smoothed with dt.
///
/// Sign conventions: root yaw &gt; 0 turns the face toward screen right; head yaw &gt; 0 looks to screen right; head pitch &gt; 0 looks down.
/// Single-threaded: call from the render / UI thread only.
/// </summary>
public sealed class PenguinBrain : IPetBrain
{
    // ---- tuning (Swift enum K)
    const double WalkYaw = 0.75;            // rad, body turn toward travel direction
    const double HeadYawMax = 0.35;         // rad, cursor follow
    const double HeadPitchMax = 0.2;
    const double CursorReach = 250.0;       // pt for ~full gaze deflection
    const double HardLanding = 400.0;       // pt/s
    const double AnnoyedDuration = 0.9, DizzyDuration = 2.5, WobbleDuration = 1.0, YawnDuration = 2.0;
    const double SleepPitch = 0.25, SleepTilt = 0.12;
    const double BreathHz = 0.25, BreathAmp = 0.015;
    const double MicroIntervalLo = 6.0, MicroIntervalHi = 15.0;
    // agent reactions
    public const double AlertLook = 1.2;    // s head turns to the user
    const double AlertStill = 1.5;          // s pet kept still
    const double FinishedDuration = 2.5, ErrorDuration = 2.0, GlanceDuration = 1.0;
    const double GlanceIntervalLo = 8.0, GlanceIntervalHi = 15.0;

    const string DanceName = "dance";

    readonly PenguinScene scene;
    readonly Func<PetPrefs> prefs;
    readonly IBrainSound sound;
    readonly IMusicSignal music;
    readonly IReactionCatalog catalog;
    readonly Func<double> random;
    readonly PenguinAnimator animator;
    readonly BlinkScheduler blink;
    readonly PokeCounter pokes = new();

    IBrainEffects? effects;

    public bool WantsToStayStill { get; private set; }
    /// <summary>While non-null the controller clamps the downward fall speed (pt/s): set by a running fall scene, cleared on landing.</summary>
    public double? FallSpeedLimit { get; private set; }
    /// <summary>The playing clip's per-beat window order request (ReactionPose.InFront), read by the couple director.</summary>
    public bool? FrontRequest { get; private set; }

    /// <summary>The vector effects overlay this brain drives (fall scenes). Null (the default) = no overlay.</summary>
    public IBrainEffects? Effects
    {
        get => effects;
        set
        {
            effects = value;
            if (effects != null) effects.OnSceneEnded = () => FallSpeedLimit = null;
        }
    }

    string? lastSceneId;
    bool smallDropPending;

    // time
    double t;
    // reaction timers (seconds since start; negative = inactive)
    double annoyedT = -1, dizzyT = -1, wobbleT = -1, yawnT = -1;
    double landT = -1, landAmp;
    double hopHappyT = -1;
    double microT = -1, microSign = 1, microDur = 1;
    int microKind;
    double nextMicro = 9.0;
    bool wasSleeping;

    // smoothed channels
    double yaw, headYaw, headPitch, headRoll;
    double gx, gy;
    double flipRaise, flapAmp, dangle, swayAmp;
    double eyeScale = 1, happy, beak;
    double animHeadK = 1, animBodyK = 1, sleepW;
    double squashBase;
    // agent mood
    AgentMood mood = AgentMood.Quiet;
    double alertT = -1, finishedT = -1, errorT = -1, glanceT = -1, glanceSign = 1;
    double flutterT = -1;
    double nextFlutter = 1.5;
    readonly IntervalTimer glanceTimer;

    /// <summary>Random idle reactions (stretch, head scratch, love, wink); frequency comes from the panel setting.
    /// Swift: <c>idleReactions</c> (an IdleReactionScheduler); use <c>IdleReactions.SetFrequency(...)</c>.</summary>
    public IdleReactionScheduler IdleReactions { get; }
    /// <summary>Set by the controller while the agent card is open (no random reactions then).</summary>
    public bool IdleReactionsBlocked { get; set; }

    readonly SitMotion sitMotion = new();
    SitPose sitPose = new();
    readonly CarryPendulum carryPend = new();
    double carrySway;
    double agentFlapHz;
    double flapPhaseBoost;
    // reaction clips: additive pose
    readonly ReactionPlayer reactions = new();
    /// <summary>False for preview brains (the panel stage), which must not react to the real agents or the clock.</summary>
    public bool AutomaticReactions { get; set; } = true;
    readonly ReactionPolicy policy = new();
    /// <summary>The clip the brain started on its own (policy or idle scheduler) and its priority; foreign clips are not tracked.</summary>
    (string Name, int Priority)? autoClip;
    /// <summary>Wall-clock seconds (Swift Date().timeIntervalSinceReferenceDate). Settable for tests.</summary>
    public Func<double> WallClock { get; set; } = () => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
    /// <summary>Local hour 0...23 (Swift Calendar.current hour). Settable for tests.</summary>
    public Func<int> LocalHour { get; set; } = () => DateTime.Now.Hour;
    double lastTouch;
    int hourCache = 12;
    double nextHourCheck;
    // MUSIC DANCE: repeats the dance clip with pauses while the music signal says music plays.
    readonly MusicDanceCycle musicCycle;
    // PHASE 6: BEAT DANCE (beat-driven pose blended with the fixed dance clip, BeatDance.swift) and GROOVE LAYER (additive
    // groove on walking / sitting / the gaps between dances + walk cadence nudge, BeatDanceGroove.swift). The beat and the
    // prefs come through IMusicSignal (default members: no beat, no groove, so the brain then acts as before).
    readonly BeatDancer beatDancer = new();
    readonly GrooveLayer groove = new();
    readonly WalkCadence cadence = new();
    double grooveBpm, grooveBeatPos;

    public PenguinBrain(PenguinScene scene, Func<PetPrefs> prefs, IBrainSound? sound = null, IBrainEffects? effects = null,
                        IMusicSignal? music = null, IReactionCatalog? catalog = null, Func<double>? random = null)
    {
        this.scene = scene;
        this.prefs = prefs;
        this.sound = sound ?? NullBrainSound.Instance;
        this.music = music ?? NoMusic.Instance;
        this.catalog = catalog ?? EmptyReactionCatalog.Instance;
        Func<double> rnd = random ?? Random.Shared.NextDouble;
        this.random = rnd;
        // Swift: each part gets its own seeded RNG; here they share the injected one (same order as the Swift init).
        blink = new BlinkScheduler(rnd);
        glanceTimer = new IntervalTimer(GlanceIntervalLo, GlanceIntervalHi, rnd);
        IdleReactions = new IdleReactionScheduler(prefs().IdleReactions, rnd);
        musicCycle = new MusicDanceCycle(this.catalog.Named(DanceName)?.Duration ?? 4.0, rnd);
        lastTouch = WallClock();
        animator = new PenguinAnimator(scene.MakeRest());
        scene.Shadow = true;
        nextMicro = 6 + this.random() * 9;
        Effects = effects;
    }

    // MARK: events

    public void Handle(PetEvent e)
    {
        sound.Observe(e);   // SOUNDS: one tiny hook
        switch (e)
        {
            case PetEvent.Poke:
                NoteInteraction(fromSleep: false);
                if (pokes.Poke(t))
                {
                    dizzyT = 0; annoyedT = -1; microT = -1;
                }
                else if (dizzyT < 0)
                {
                    annoyedT = 0; microT = -1;
                }
                break;
            case PetEvent.PickedUp:
                NoteInteraction(fromSleep: false);
                microT = -1; landT = -1;
                AbortScene();
                StartDrag();
                break;
            case PetEvent.Dropped d:
                AbortScene();
                StartFall(d.Height);
                break;
            case PetEvent.Thrown th:
                if (effects is { HasDragScene: true } hd) hd.DragThrown(th.Velocity);
                else
                {
                    AbortScene();
                    if (StartDrag()) effects!.DragThrown(th.Velocity);
                }
                break;
            case PetEvent.Bounced b:
                if (effects is { HasDragScene: true } hb) hb.DragBounced(b.Speed, b.Normal);
                break;
            case PetEvent.WallSplat ws:
                if (effects is { HasDragScene: true } hw) hw.DragWallSplat(ws.Side);
                break;
            case PetEvent.CeilingBonk:
                if (effects is { HasDragScene: true } hc) hc.DragCeilingBonk();
                break;
            case PetEvent.Settled:
                if (effects is { HasDragScene: true } hs) hs.DragSettled();
                break;
            case PetEvent.Landed l:
                {
                    double s = l.Speed;
                    FallSpeedLimit = null;
                    if (smallDropPending)
                    {
                        smallDropPending = false;
                        reactions.Stop();
                        effects?.PlaySmallDrop();
                        break;
                    }
                    if (effects is { HasScene: true } fx)
                    {
                        fx.WindowLanded();   // the scene plays its own landing
                        break;
                    }
                    landT = 0;
                    landAmp = BrainMath.LandingAmp(s);
                    if (s > HardLanding) wobbleT = 0;
                    break;
                }
            case PetEvent.HopStart:
                hopHappyT = 0; microT = -1;
                break;
            case PetEvent.FellAsleep:
                AbortScene();
                annoyedT = -1; dizzyT = -1; wobbleT = -1; yawnT = -1; microT = -1;
                break;
            case PetEvent.WokeUp:
                NoteInteraction(fromSleep: true);
                AbortScene();
                yawnT = 0; microT = -1;
                break;
            case PetEvent.React r:
                HandleReact(r.Name);
                break;
            case PetEvent.Agent a:
                HandleAgent(a.Mood);
                break;
        }
    }

    void HandleReact(string name)
    {
        if (name.StartsWith("drag.", StringComparison.Ordinal) || name.StartsWith("throw.", StringComparison.Ordinal))
        {
            if (effects is { } fx && fx.HasDragPreview(name))
            {
                reactions.Stop(); microT = -1;
                AbortScene();
                fx.PlayDragPreview(name);
            }
        }
        else if (name.StartsWith("fall.", StringComparison.Ordinal))
        {
            if (effects is { } fx && fx.PlayFallPreview(name))
            {
                reactions.Stop(); microT = -1;
                FallSpeedLimit = null;
            }
        }
        else if (catalog.Named(name) is { } clip)
        {
            reactions.Play(clip); microT = -1; autoClip = null;   // previews / chat: never auto-interrupted
        }
    }

    void HandleAgent(AgentMood now)
    {
        var old = mood;
        mood = now;
        if (now == old) return;
        alertT = -1; finishedT = -1; errorT = -1; glanceT = -1; flutterT = -1;
        glanceTimer.Reset();
        switch (now)
        {
            case AgentMood.NeedsYou: alertT = 0; nextFlutter = 1.8; microT = -1; break;
            case AgentMood.Finished: finishedT = 0; microT = -1; break;
            case AgentMood.Error: errorT = 0; microT = -1; break;
        }
    }

    // MARK: automatic reactions: inputs

    /// <summary>Called by the controller for each agent trigger. Cheap; the clip is picked in <see cref="Update"/>.</summary>
    public void AgentTrigger(ReactionTrigger trigger)
    {
        if (!AutomaticReactions) return;
        policy.Submit(trigger, WallClock());
    }

    /// <summary>Pokes, drags and wake-ups count as "the user is back": after a long absence that earns a stretch (woken) or a wink.</summary>
    void NoteInteraction(bool fromSleep)
    {
        double now = WallClock();
        double absence = now - lastTouch;
        lastTouch = now;
        if (!AutomaticReactions || absence < ReactionPolicy.Tuning.LongAbsence) return;
        policy.Submit(new ReactionTrigger.Returned(absence, fromSleep), now);
    }

    // MARK: fall scenes

    /// <summary>Starts the drag / throw scene (held phase) for the live pet.</summary>
    bool StartDrag()
    {
        if (effects is not { } fx || !prefs().AllowsThrowEffects) return false;
        reactions.Stop(); microT = -1;
        return fx.StartDrag();
    }

    void AbortScene()
    {
        smallDropPending = false;
        if (effects?.IsActive == true) effects.Stop();
        FallSpeedLimit = null;
    }

    void StartFall(double h)
    {
        if (effects is not { } fx) return;
        var p = prefs();
        string? id = null;
        if (p.AllowsFallScenes) id = fx.PlayFall(h, lastSceneId, random());
        if (id != null)
        {
            // playScene(type, live: true, height: h)
            reactions.Stop(); microT = -1;
            lastSceneId = id;
            FallSpeedLimit = fx.WindowFallLimit();
        }
        else if (h > 1 && p.AllowsSmallDropScene)
        {
            smallDropPending = true;
        }
    }

    // MARK: frame

    static void Adv(ref double v, double dur, double dt) { if (v >= 0) { v += dt; if (v > dur) v = -1; } }
    static void S(ref double v, double target, double rate, double dt) => v = BrainMath.Approach(v, target, rate, dt);

    static bool IsDance(ReactionPlayer r) => r.Clip?.Name == DanceName;

    public void Update(PetMotion m, double rawDt)
    {
        double dt = BrainMath.Clamp(rawDt, 0, 0.1);
        t += dt;
        Adv(ref annoyedT, AnnoyedDuration, dt); Adv(ref dizzyT, DizzyDuration, dt); Adv(ref wobbleT, WobbleDuration, dt);
        Adv(ref yawnT, YawnDuration, dt); Adv(ref landT, 1.5, dt); Adv(ref hopHappyT, 0.55, dt);
        if (alertT >= 0) alertT += dt;          // runs while the mood stays NeedsYou
        Adv(ref finishedT, FinishedDuration, dt); Adv(ref errorT, ErrorDuration, dt); Adv(ref glanceT, GlanceDuration, dt);
        if (microT >= 0) { microT += dt; if (microT > microDur) microT = -1; }

        bool hopping = m.Hop != null;
        bool sleeping = m.Sleeping;
        if (sleeping && !wasSleeping) { annoyedT = -1; dizzyT = -1; wobbleT = -1; microT = -1; }
        wasSleeping = sleeping;

        // A live fall scene may steer the window's descent (short-fall fitting, rescue-plane carry); the controller reads it each tick.
        if (FallSpeedLimit != null && effects is { SceneIsLive: true } live) FallSpeedLimit = live.WindowFallLimit();

        if (effects is { HasDragScene: true } drag) drag.FeedDrag(m, dt);
        var sceneRx = effects?.Advance(dt);
        bool sceneOn = sceneRx != null;
        // The scene's dizzy look (shaking, hard impacts) borrows the head wobble of the poke-dizzy reaction.
        bool sceneDizzy = sceneOn && (effects is { HasDragScene: true, DragDizzyActive: true });
        if (sceneDizzy)
        {
            if (dizzyT < 0) dizzyT = 0; else if (dizzyT > 1.5) dizzyT = 0.6;
        }
        else if (sceneDizzyWas && dizzyT >= 0 && dizzyT < DizzyDuration - 0.5)
        {
            dizzyT = DizzyDuration - 0.5;
        }
        sceneDizzyWas = sceneDizzy;
        bool carried = m.Dragging || (m.Airborne && !hopping && !sceneOn);
        bool walking = m.Walking && !carried && !hopping && !sleeping;
        bool reacting = annoyedT >= 0 || dizzyT >= 0 || wobbleT >= 0;
        bool agentBusy = finishedT >= 0 || errorT >= 0;
        ReactionPose rx = reactions.Update(dt);
        if (sceneRx != null) rx = sceneRx;
        FrontRequest = rx.InFront;
        WantsToStayStill = sceneOn || reacting || yawnT >= 0 || (alertT >= 0 && alertT < AlertStill) || reactions.StaysStill;
        bool sitting = m.Sitting && !sleeping && !carried && !walking && !hopping;

        animator.SetState(walking ? PenguinAnimationState.Walk : PenguinAnimationState.Idle);
        // GROOVE LAYER (2/3, PHASE 6): walk cadence follows the beat (step on the beat), within WalkCadence's limits. Uses last
        // frame's groove clock; the multiplier is smoothed, so the one-frame lag is invisible. 1.0 whenever the layer is off.
        double baseWalkRate = BrainMath.Clamp(prefs().WalkFactor, 0.75, 1.35);
        bool cadenceOn = walking && groove.Weight > 0.05 && groove.Locked && !prefs().ReduceMotion;
        double cadenceMul = cadence.Update(dt, cadenceOn, groove.Locked ? grooveBpm : 0, grooveBeatPos, animator.WalkStepPhase, baseWalkRate);
        animator.WalkRate = baseWalkRate * cadenceMul;
        animator.Update(dt);
        sound.WalkFrame(animator.WalkStepPhase, walking);   // SOUNDS: footsteps

        // ---- idle micro behaviours
        bool calm = !walking && !carried && !hopping && !sleeping && !reacting && yawnT < 0 && !m.LookingAround && alertT < 0 && !agentBusy && !reactions.IsPlaying;
        if (calm && microT < 0)
        {
            nextMicro -= dt;
            if (nextMicro <= 0)
            {
                microKind = (int)(random() * 3) % 3;
                microSign = random() < 0.5 ? -1 : 1;
                microDur = new[] { 0.9, 1.2, 2.2 }[microKind];
                microT = 0;
                nextMicro = MicroIntervalLo + random() * (MicroIntervalHi - MicroIntervalLo);
            }
        }
        // Random idle reactions: only while idle, awake, standing, nothing else going on and the card closed.
        bool idleEligible = calm && microT < 0 && !sitting && mood == AgentMood.Quiet && !IdleReactionsBlocked && !WantsToStayStill && !sceneOn;
        double wallNow = WallClock();
        if (IdleReactions.Tick(dt, idleEligible && (!AutomaticReactions || policy.GlobalGapOK(wallNow))) is { } idleName
            && catalog.Named(idleName) is { } idleClip)
        {
            reactions.Play(idleClip);
            sound.ClipStarted(idleName);   // SOUNDS
            microT = -1;
            autoClip = (idleName, ReactionPolicy.AmbientPriority);
            policy.NotePlayed(idleName, wallNow);   // idle clips share the global minimum gap
        }
        // MUSIC DANCE: same gates as the idle reactions, except a running dance is fine and a working agent is fine
        // (a waiting question / permission request, an open card, sleeping, drag / flight, scenes and other reactions block it).
        bool musicBusy = reactions.IsPlaying && !IsDance(reactions);
        bool musicEligible = !walking && !carried && !hopping && !sleeping && !reacting && yawnT < 0 && !m.LookingAround
            && alertT < 0 && !agentBusy && mood != AgentMood.NeedsYou && !sitting && !IdleReactionsBlocked && !sceneOn && !musicBusy;
        // BEAT DANCE (2/2, PHASE 6): while the beat is locked the beat pose replaces the fixed clip (continuous, no rests);
        // when confidence drops it fades back to the fixed dance. Same gates as above (musicEligible).
        bool beatWanted = music.BeatEnabled && music.IsPlaying && music.BeatIsLive;
        var beatSnap = music.BeatSnapshot();
        double beatNow = music.Now;
        if (beatNow - beatSnap.Stamp > 1.0) beatSnap = beatSnap with { Confidence = 0 };   // stale analysis counts as no beat
        bool beatWasOn = beatDancer.Lock > 0;
        var beatPose = beatDancer.Update(dt, beatNow, beatSnap, beatWanted && musicEligible);
        if (beatDancer.Lock > 0)
        {
            rx = ReactionPoseMix.Mixed(rx, beatPose, beatDancer.Lock);
            WantsToStayStill = true;
        }
        if (beatDancer.Locked)
        {
            // beat dance in charge: no fixed-dance cycle; a fixed clip still fading out is stopped once fully replaced
            if (beatDancer.Lock >= 0.999 && IsDance(reactions)) reactions.Stop();
            musicCycle.ResetIdle();
        }
        else if (beatWasOn && beatDancer.Lock > 0 && music.IsPlaying && musicEligible && !reactions.IsPlaying)
        {
            // beat lost: bring the fixed dance in under the fading beat pose
            if (catalog.Named(DanceName) is { } dance) reactions.Play(dance);
            musicCycle.ResumeDancing();
        }
        else
        {
            switch (musicCycle.Tick(dt, music.IsPlaying, musicEligible))
            {
                case MusicDanceCycle.Action.Start:
                    if (catalog.Named(DanceName) is { } dance) { reactions.Play(dance); microT = -1; }
                    break;
                case MusicDanceCycle.Action.Stop:
                    if (IsDance(reactions)) reactions.Stop();
                    break;
            }
        }
        // GROOVE LAYER (3/3, PHASE 6): additive groove on walking / sitting / the gaps between dances. Standing with the beat
        // locked stays with the full beat dance above (standYield); the fixed dance clip also owns standing while it plays.
        {
            var pg = prefs();
            var gc = new GrooveContext
            {
                PrefOn = music.GrooveEnabled,
                MusicPlaying = music.IsPlaying,
                Sleeping = sleeping, Carried = carried, Hopping = hopping, SceneOn = sceneOn,
                Reacting = reacting, Yawning = yawnT >= 0,
                AgentAttention = alertT >= 0 || agentBusy || mood == AgentMood.NeedsYou,
                CardOpen = IdleReactionsBlocked,
                OtherClip = reactions.IsPlaying && !IsDance(reactions),
            };
            var gb = beatSnap;
            if (!(music.BeatEnabled && music.BeatIsLive)) gb = gb with { Confidence = 0 };   // beat listening off: free sway only
            bool standOwned = reactions.IsPlaying && IsDance(reactions);
            var gi = new GrooveLayer.Input(dt, beatNow, gb, GrooveGate.Allows(gc),
                                           walking ? GrooveMode.Walking : sitting ? GrooveMode.Sitting : GrooveMode.Standing)
            {
                Intensity = GrooveLogic.Intensity((int)pg.Activity),
                ReduceMotion = pg.ReduceMotion,
                StandYield = standOwned ? 0 : 1 - beatDancer.Lock,
            };
            var go = groove.Update(gi);
            grooveBpm = go.Bpm; grooveBeatPos = go.BeatPos;
            if (go.Weight > 0) rx = ReactionPoseMix.Add(rx, go.Pose);
        }

        // AUTOMATIC REACTIONS: ask the policy what (if anything) to play now. It never starts anything during a
        // scene, drag, flight or sleep, never cuts a preview / chat clip, and keeps cooldowns, priorities and the gap.
        if (AutomaticReactions)
        {
            if (!reactions.IsPlaying) autoClip = null;
            bool other = reacting || yawnT >= 0 || hopping;          // poke shake, dizzy, yawn, hop
            var pr = prefs();
            var ctx = new ReactionContext
            {
                Busy = mood == AgentMood.Working,
                CardWaiting = mood == AgentMood.NeedsYou,
                Dragging = m.Dragging,
                Flying = m.Airborne || hopping,
                Sleeping = sleeping,
                Walking = walking,
                ScenePlaying = sceneOn,
                ReactionPlaying = reactions.IsPlaying || other,
            };
            if (other) ctx.PlayingPriority = ReactionPolicy.ForeignPriority;
            else if (reactions.IsPlaying)
            {
                string? name = reactions.Clip?.Name;
                ctx.PlayingPriority = autoClip is { } ac && name == ac.Name ? ac.Priority
                    : name == DanceName ? ReactionPolicy.AmbientPriority      // music dance yields to attention
                    : ReactionPolicy.ForeignPriority;
            }
            ctx.ReduceMotion = pr.ReduceMotion;
            ctx.ReactToAgents = pr.ReactToAgents;
            ctx.IdleReactions = pr.IdleReactions != IdleFrequency.Off;
            ctx.IdleCalm = idleEligible;
            if (t >= nextHourCheck) { hourCache = LocalHour(); nextHourCheck = t + 60; }
            ctx.Hour = hourCache;
            ctx.Roll = random();
            if (autoClip?.Priority == ReactionPolicy.BusyPriority && ReactionPolicy.ShouldStopBusyLoop(reactions.Clip?.Name, ctx))
            {
                reactions.Stop(); autoClip = null;          // the agent stopped working: stop typing / thinking
                ctx.ReactionPlaying = other; ctx.PlayingPriority = other ? ReactionPolicy.ForeignPriority : 0;
            }
            if (policy.Tick(wallNow, ctx) is { } play && catalog.Named(play.Clip) is { } clip)
            {
                reactions.Play(clip);
                sound.ClipStarted(play.Clip);   // SOUNDS
                autoClip = (play.Clip, play.Priority);
                microT = -1;
            }
        }
        double micro = microT >= 0 ? BrainMath.Envelope(microT, microDur, 0.25, 0.3) : 0;

        // ---- targets
        var cursor = BrainMath.Gaze(m.CursorOffset.Dx, m.CursorOffset.Dy, CursorReach);
        double dir = m.Direction >= 0 ? 1 : -1;
        double tYaw = 0, tHeadYaw, tHeadPitch, tHeadRoll = 0;
        double tgx = cursor.X, tgy = cursor.Y;
        double tFlip = 0, tFlap = 0, tDangle = 0, tSway = 0;
        double tEye = 1, tHappy = 0, tBeak = 0, tSquash = 0;
        double tAnimHead = 1, tAnimBody = 1, tSleep = 0;
        double headYawAdd = 0, headPitchAdd = 0, headRollAdd = 0;   // un-smoothed oscillations
        double rollAdd = 0, squashAdd = 0;

        // look at cursor (default for idle / looking around)
        tHeadYaw = HeadYawMax * cursor.X;
        tHeadPitch = -HeadPitchMax * cursor.Y;

        if (m.LookingAround && !walking && !carried && !hopping && !sleeping)
        {
            double sweep = Math.Sin(t * 0.9) * 0.6;
            tHeadYaw = HeadYawMax * BrainMath.Clamp(cursor.X + sweep, -1, 1) * 1.1;
            tgx = BrainMath.Clamp(cursor.X * 0.5 + sweep * 1.2, -1, 1);
            tHeadRoll = 0.04 * Math.Sin(t * 0.9 + 1);
        }

        if (walking)
        {
            tYaw = dir * WalkYaw;
            tHeadYaw = dir * 0.12;
            tHeadPitch = 0;
            tgx = dir * 0.85; tgy = 0.05;
            tAnimHead = 1;
        }

        if (hopping && m.Hop is { } h)
        {
            tSquash = BrainMath.HopSquash(h);
            tFlip = 0.55 * Math.Sin(BrainMath.Clamp(h, 0, 1) * Math.PI);
            tFlap = 0.25 * Math.Sin(BrainMath.Clamp(h, 0, 1) * Math.PI);
            tDangle = 0.35 * Math.Sin(BrainMath.Clamp(h, 0, 1) * Math.PI);
            tHeadPitch = -0.1 * Math.Sin(BrainMath.Clamp(h, 0, 1) * Math.PI);
            tHappy = hopHappyT >= 0 ? BrainMath.Envelope(hopHappyT, 0.55, 0.08, 0.2) : 0;
            tHappy = Math.Max(tHappy, 0.0);
            if (h > 0.1 && h < 0.9) tHappy = Math.Max(tHappy, 0.9);
            tBeak = 0.15;
        }
        else if (hopHappyT >= 0)
        {
            tHappy = BrainMath.Envelope(hopHappyT, 0.55, 0.05, 0.3);
        }

        if (carried)
        {
            double e = Math.Sin(t * 2.6);
            tFlip = 0.75; tFlap = 0.5;
            tDangle = 0.55;
            tSway = 0;                           // sway = carryPend (drag velocity); the drag scene swings the body itself
            tEye = 1.08;
            tBeak = 0.18;
            tHeadPitch = -0.05;
            tHeadYaw = HeadYawMax * 0.4 * cursor.X;
            tHeadRoll = 0.08 * e;
            tYaw = 0.12 * Math.Sin(t * 1.4);
        }

        if (sleeping)
        {
            tSleep = 1;
            tEye = 0.04;
            tHeadPitch = SleepPitch;
            tHeadRoll = SleepTilt;
            tHeadYaw = 0.05;
            tgx = 0; tgy = 0;
            tAnimHead = 0.1; tAnimBody = 0;
            tFlip = -0.12;
        }

        // sitting: SitMotion owns the pose and the sit-down / stand-up transition; the head keeps following the cursor.
        // While a clip / reaction / agent alert plays the pose is only half deep so nothing stacks.
        bool sitBusy = reactions.IsPlaying || reacting || yawnT >= 0 || alertT >= 0 || agentBusy;
        var prefsNow = prefs();
        sitPose = sitMotion.Update(dt, sitting, sitBusy, prefsNow.ReduceMotion);
        // carry sway: damped pendulum on the drag velocity; off while the drag scene swings the body (no double sway)
        carrySway = carryPend.Update(dt, m.DragVelocity.Dx, carried && !sceneOn, prefsNow.ReduceMotion);

        // ---- agent reactions (under poke / dizzy / drag, which override below)
        double rootYAdd = 0;
        agentFlapHz = 0;
        bool agentOK = !carried && !hopping && !reacting && yawnT < 0;
        if (agentOK)
        {
            // While a clip plays (waiting / celebrate / love / surprised ...) the built-in alert, finished and error poses
            // step aside so the two do not stack; they resume if no clip plays.
            bool clipOn = reactions.IsPlaying;
            if (alertT >= 0 && (!sleeping || alertT < AlertStill) && !(clipOn && alertT >= AlertLook))
            {
                double look = alertT < AlertLook ? BrainMath.Envelope(alertT, AlertLook, 0.15, 0.35) : 0;
                tEye = 1.08;
                tHappy = 0;
                tSquash = BrainMath.AlertSquash(alertT);
                rootYAdd += 0.05 * Math.Sin(Math.PI * BrainMath.Clamp(alertT / 0.4, 0, 1));
                tgx = cursor.X; tgy = cursor.Y;
                if (sleeping) { tHeadPitch = -0.05; tHeadRoll = 0; tAnimHead = 1; }
                tHeadYaw = BrainMath.Lerp(tHeadYaw, BrainMath.Clamp(cursor.X * 1.6, -1, 1) * 0.5, look);
                tHeadPitch = BrainMath.Lerp(tHeadPitch, -0.12, look);
                tHeadRoll = 0.13 * (1 - look) * (cursor.X >= 0 ? 1 : -1);
                tFlip = BrainMath.Lerp(0.4, 0.95, look);
                tFlap = 0.2 * look;
                agentFlapHz = 6;
                if (!sleeping)
                {
                    // expectant: occasional small flipper flutter
                    if (alertT > AlertLook)
                    {
                        nextFlutter -= dt;
                        if (flutterT < 0 && nextFlutter <= 0) { flutterT = 0; nextFlutter = 2.5 + random() * 2; }
                    }
                    if (flutterT >= 0)
                    {
                        flutterT += dt;
                        if (flutterT > 0.5) flutterT = -1;
                        else
                        {
                            double e = BrainMath.Envelope(flutterT, 0.5, 0.08, 0.15);
                            tFlip += 0.25 * e; tFlap = 0.3 * e; agentFlapHz = 8;
                        }
                    }
                }
            }
            else if (finishedT >= 0 && !clipOn)
            {
                double d = FinishedDuration;
                double env = BrainMath.Envelope(finishedT, d, 0.15, 0.4);
                tHappy = 1;
                tFlip = 0.55 * env + 0.1;
                tFlap = 0.75 * env;
                agentFlapHz = 4.5;
                rootYAdd += 0.06 * env * Math.Abs(Math.Sin(2 * Math.PI * 1.6 * finishedT));
                tSquash = 0.05 * env * Math.Sin(2 * Math.PI * 3.2 * finishedT - 1.2);
                rollAdd += 0.07 * env * Math.Sin(2 * Math.PI * 2.4 * finishedT);
                headRollAdd += 0.06 * env * Math.Sin(2 * Math.PI * 2.4 * finishedT + 1);
                tHeadPitch = -0.1 * env;
                tBeak = 0.12 * env;
            }
            else if (errorT >= 0 && !clipOn)
            {
                double d = ErrorDuration;
                double env = BrainMath.Envelope(errorT, d, 0.25, 0.45);
                tEye = 1 - 0.38 * env;
                tHappy = 0;
                headYawAdd += 0.28 * BrainMath.Shake(errorT, d, 2, 0.3, 0.5);
                tHeadPitch = 0.14 * env;
                tFlip = -0.28 * env;
                tSquash = -0.05 * env;
                rootYAdd -= 0.02 * env;
                tgx = cursor.X * 0.3; tgy = -0.2 * env;
            }
            else if (mood == AgentMood.Working && CalmForGlance(m, walking, carried, sleeping))
            {
                if (glanceT < 0 && glanceTimer.Update(dt)) { glanceT = 0; glanceSign = random() < 0.5 ? -1 : 1; }
                if (glanceT >= 0)
                {
                    double e = BrainMath.Envelope(glanceT, GlanceDuration, 0.2, 0.3);
                    tHeadRoll = 0.1 * glanceSign * e;
                    tHeadYaw = glanceSign * 0.3 * e;
                    tgx = glanceSign * 0.7 * e; tgy = 0.1 * e;
                }
            }
        }

        // reactions (override)
        if (annoyedT >= 0)
        {
            double p = annoyedT / AnnoyedDuration;
            double env = BrainMath.Envelope(annoyedT, AnnoyedDuration, 0.05, 0.35);
            headYawAdd += 0.32 * env * Math.Sin(annoyedT * 2 * Math.PI * 5.5) * (1 - p * 0.5);
            tEye = 0.6;
            tHappy = 0;
            tSquash = -0.07 * env;
            tFlip = 0.18 * env;
            tHeadPitch = 0.06;
            tgx = 0; tgy = -0.1;
            tBeak = 0;
        }
        if (dizzyT >= 0)
        {
            double env = BrainMath.Envelope(dizzyT, DizzyDuration, 0.2, 0.5);
            double w = dizzyT * 2 * Math.PI * 1.3;
            headYawAdd += 0.3 * env * Math.Cos(w);
            headPitchAdd += 0.15 * env * Math.Sin(w);
            headRollAdd += 0.14 * env * Math.Sin(w + 1);
            rollAdd += 0.10 * env * Math.Sin(w * 0.5);
            tgx = Math.Cos(w) * 0.85; tgy = Math.Sin(w) * 0.85;
            tEye = 0.5;
            tHappy = 0;
            tFlip = 0.3 * env;
            tFlap = 0.18 * env;
            tBeak = 0.1 * env;
        }
        if (wobbleT >= 0)
        {
            double env = BrainMath.Envelope(wobbleT, WobbleDuration, 0.04, 0.5);
            double w = wobbleT * 2 * Math.PI * 2.6;
            rollAdd += 0.17 * env * Math.Sin(w);
            headRollAdd += 0.12 * env * Math.Sin(w + 0.8);
            headPitchAdd += 0.08 * env * Math.Sin(w * 0.5);
            tgx = Math.Cos(w) * 0.7; tgy = Math.Sin(w) * 0.7;
            tEye = BrainMath.SwiftMin(tEye, 0.65);
            tFlip = BrainMath.SwiftMax(tFlip, 0.35 * env);
            tHappy = 0;
        }
        if (yawnT >= 0 && !sleeping)
        {
            double p = yawnT / YawnDuration;
            double env = BrainMath.Envelope(yawnT, YawnDuration, 0.5, 0.45);
            tFlip = 0.95 * env;
            tFlap = 0.06 * env;
            tBeak = 0.55 * env;
            tHeadPitch = -0.28 * env;
            tHeadRoll = 0.04;
            tEye = 0.08 + 0.92 * (1 - env);
            tSquash = 0.07 * env;
            tgx = 0; tgy = 0;
            tHappy = p > 0.82 ? 1 : 0;   // happy blink at the end
        }

        // micro behaviours
        if (micro > 0)
        {
            switch (microKind)
            {
                case 0: // small flipper flap
                    tFlip = Math.Max(tFlip, 0.7 * micro);
                    tFlap = Math.Max(tFlap, 0.3 * micro);
                    flapPhaseBoost = 7;
                    break;
                case 1: // happy wiggle
                    rollAdd += 0.14 * micro * Math.Sin(microT * 2 * Math.PI * 3.2);
                    headRollAdd += 0.1 * micro * Math.Sin(microT * 2 * Math.PI * 3.2 + 1.2);
                    tHappy = Math.Max(tHappy, 0.9 * micro);
                    tFlip = Math.Max(tFlip, 0.25 * micro);
                    break;
                default: // look over the shoulder
                    tHeadYaw = microSign * 0.5 * micro;
                    tYaw = microSign * 0.18 * micro;
                    tgx = microSign * 0.8 * micro;
                    tHeadPitch = 0.04;
                    break;
            }
        }
        if (micro == 0) flapPhaseBoost = 0;

        // ---- smoothing
        S(ref yaw, tYaw, 7, dt);
        S(ref headYaw, tHeadYaw, 9, dt); S(ref headPitch, tHeadPitch, 9, dt); S(ref headRoll, tHeadRoll, 8, dt);
        S(ref gx, tgx, 16, dt); S(ref gy, tgy, 16, dt);
        S(ref flipRaise, tFlip, 10, dt); S(ref flapAmp, tFlap, 8, dt); S(ref dangle, tDangle, 10, dt); S(ref swayAmp, tSway, 6, dt);
        S(ref eyeScale, tEye, 22, dt); S(ref happy, tHappy, 18, dt); S(ref beak, tBeak, 14, dt);
        S(ref animHeadK, tAnimHead, 6, dt); S(ref animBodyK, tAnimBody, 6, dt); S(ref sleepW, tSleep, 3, dt);
        S(ref squashBase, tSquash, 22, dt);

        // landing squash (spring, not smoothed further)
        if (landT >= 0) squashAdd += BrainMath.LandingSquash(landAmp, landT);

        // ---- compose
        var tr = animator.Transforms;
        double breath = BrainMath.SwiftMax(sleepW, sitPose.Breath * 0.8) * BreathAmp * Math.Sin(t * 2 * Math.PI * (sitPose.Depth > 0.5 ? 0.2 : BreathHz));
        double sq = squashBase + squashAdd + rx.Squash + sitPose.Squash;

        static NodePose Np(NodeTransform x) => new(x.Position, x.Rotation, x.Scale);
        static Vector3 V(double x, double y, double z) => new((float)x, (float)y, (float)z);

        // root
        var root = Np(tr.Root);
        double sway = swayAmp * Math.Sin(t * 2.2) + rollAdd + carrySway;
        {
            var rot = root.Rotation; var pos = root.Position; var scl = root.Scale;
            rot.Y = (float)yaw;
            rot.Z += (float)sway;
            pos.Y += (float)(rootYAdd - sitPose.Drop);
            rot.X += (float)(sitPose.Lean + rx.BodyLean);
            rot.Z += (float)rx.RootRoll;
            rot.Y += (float)rx.RootYaw;
            pos.X += (float)rx.RootX;
            pos.Y += (float)rx.RootY;
            scl *= (float)rx.RootScale;
            scl.X *= (float)rx.RootWidth;
            root = new NodePose(pos, rot, scl);
        }
        scene.Pose["root"] = root;

        var body = Np(tr.Body);
        double sy = 1 + ((double)body.Scale.Y - 1) * animBodyK + breath;
        double sxz = 1 + ((double)body.Scale.X - 1) * animBodyK - breath * 0.5;
        body = body with { Scale = V(sxz * (1 - sq * 0.5), sy * (1 + sq), sxz * (1 - sq * 0.5)) };
        scene.Pose["body"] = body;

        var head = Np(tr.Head);
        head = head with
        {
            Rotation = V(
                head.Rotation.X * animHeadK + headPitch + headPitchAdd + rx.HeadPitch + sitPose.HeadPitch,
                head.Rotation.Y * animHeadK + headYaw + headYawAdd + rx.HeadYaw,
                head.Rotation.Z * animHeadK + headRoll + headRollAdd + rx.HeadRoll),
        };
        scene.Pose["head"] = head;

        double flapW = (agentFlapHz > 0 ? agentFlapHz : flapPhaseBoost > 0 ? flapPhaseBoost : (carried ? 13 : (hopping ? 9 : 5))) * 2 * Math.PI;
        double flap = flapAmp * Math.Sin(t * flapW);
        var fl = Np(tr.FlipperL); var fr = Np(tr.FlipperR);
        {
            var flr = fl.Rotation; var frr = fr.Rotation;
            float settle = (float)(flipRaise + flap * 0.6 - 0.35 * (double)PenguinScene.FlipperRest * sitPose.FlipperSettle);
            flr.Z += settle;
            frr.Z -= settle;
            flr.X += (float)(flap * 0.5);
            frr.X += (float)(flap * 0.5);
            flr.Z += (float)rx.FlipperRaiseL; frr.Z -= (float)rx.FlipperRaiseR;
            flr.X += (float)rx.FlipperSwingL; frr.X += (float)rx.FlipperSwingR;
            fl = fl with { Rotation = flr }; fr = fr with { Rotation = frr };
        }
        scene.Pose["flipper_L"] = fl; scene.Pose["flipper_R"] = fr;

        var ftL = Np(tr.FootL); var ftR = Np(tr.FootR);
        {
            double dang = dangle * (1 + 0.25 * Math.Sin(t * 6));
            double dang2 = dangle * (1 + 0.25 * Math.Sin(t * 6 + 1.7));
            var rl = ftL.Rotation; var rr = ftR.Rotation; var pl = ftL.Position; var pr = ftR.Position;
            rl.X += (float)(dang + sitPose.FeetRot); rr.X += (float)(dang2 + sitPose.FeetRot);
            pl.Y += (float)(dangle * 0.06 + rx.FeetLiftL); pr.Y += (float)(dangle * 0.06 + rx.FeetLiftR);
            rl.X += (float)rx.FeetRotL; rr.X += (float)rx.FeetRotR;
            ftL = new NodePose(pl, rl, ftL.Scale); ftR = new NodePose(pr, rr, ftR.Scale);
        }
        scene.Pose["foot_L"] = ftL; scene.Pose["foot_R"] = ftR;

        var bk = Np(tr.BeakLower);
        {
            var r = bk.Rotation;
            r.X = (float)(tr.BeakLower.Rotation.X + beak + rx.BeakOpen);
            bk = bk with { Rotation = r };
        }
        scene.Pose["beak_lower"] = bk;

        // eyes
        double blinkOpen = blink.Update(dt);
        double animHappy = animator.Pose.HappyEyes;
        double happyFinal = BrainMath.Clamp(Math.Max(Math.Max(happy, animHappy), rx.HappyEyes), 0, 1);
        scene.HappyEyes = (float)happyFinal;
        // face (couple scenes); the squeezed / flat closed eyes replace the open ones
        double faceClosed = BrainMath.Clamp(BrainMath.SwiftMax(rx.Squeeze, rx.LineEyes), 0, 1);
        double open = BrainMath.SwiftMin(eyeScale * rx.EyeOpen * sitPose.EyeOpen, 1.15) * (sleeping ? 1 : blinkOpen) * (1 - happyFinal) * (faceClosed > 0.02 ? 0 : 1);
        scene.Face = new FaceState
        {
            BrowL = (float)rx.BrowL, BrowR = (float)rx.BrowR, BrowLift = (float)rx.BrowLift,
            Squeeze = (float)rx.Squeeze, LineEyes = (float)rx.LineEyes, Tongue = (float)rx.Tongue,
            Tear = (float)rx.Tear, Blush = (float)rx.Blush, LidDroop = (float)rx.LidDroop,
        };
        scene.EyeOpen = (float)BrainMath.SwiftMax(0, open);
        scene.Gaze = new Vector2((float)BrainMath.Clamp(gx + rx.GazeX, -1, 1), (float)BrainMath.Clamp(gy + rx.GazeY, -1, 1));
        scene.Shadow = true;
        scene.Sprites.Clear();
        scene.Sprites.AddRange(rx.Sprites);
        effects?.FinishFrame(scene);
    }

    bool sceneDizzyWas;

    /// <summary>Lab / test hook: start one idle micro behaviour now (0 = flipper flap, 1 = happy wiggle, 2 = look over the shoulder).</summary>
    public void DebugStartMicro(int kind, double sign)
    {
        microKind = Math.Min(Math.Max(kind, 0), 2); microSign = sign < 0 ? -1 : 1;
        microDur = new[] { 0.9, 1.2, 2.2 }[microKind]; microT = 0;
    }

    static bool CalmForGlance(PetMotion m, bool walking, bool carried, bool sleeping) =>
        !walking && !carried && !sleeping && !m.LookingAround;
}
