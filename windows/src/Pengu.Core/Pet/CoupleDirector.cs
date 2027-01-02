using System.Diagnostics;
using Pengu.Core.Reactions;

namespace Pengu.Core;

/// <summary>What the director takes from the outside world, so tests can replace all of it.</summary>
public sealed class CoupleDirectorDeps
{
    /// <summary>Monotonic seconds (CACurrentMediaTime).</summary>
    public Func<double> Now { get; init; } = () => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;
    /// <summary>Epoch seconds (mood decay).</summary>
    public Func<double> Wall { get; init; } = () => DateTimeOffset.UtcNow.ToUnixTimeMilliseconds() / 1000.0;
    /// <summary>Local hour of the day.</summary>
    public Func<int> Hour { get; init; } = () => DateTime.Now.Hour;
    /// <summary>Uniform in [0, 1).</summary>
    public Func<double> Random { get; init; } = System.Random.Shared.NextDouble;
    public Func<string, bool> ClipExists { get; init; } = n => ReactionCatalog.Shared.Named(n) != null;
    public Func<IReadOnlyList<CoupleEpisode>> Episodes { get; init; } = () => CoupleEpisodes.All;
}

/// <summary>
/// Port of CoupleDirector.swift. Runs the couple's visits: every few minutes one pet walks over to the other's screen,
/// they play a greeting, 1-3 story scenes or plain cuddles, a goodbye, then the visitor walks home. It only steers the
/// pets (<see cref="ICouplePet"/>). Any interruption (drag, throw, sleep, card open, display change, couple off) ends the
/// visit, calms her down and sends the visitor home. Single-threaded: the host calls <see cref="Tick"/> every 0.1 s on
/// its UI thread.
/// </summary>
public sealed class CoupleDirector
{
    enum Phase
    {
        Idle,
        ToEdge, Crossing, Approach,
        /// One screen: the visitor just strolls away again.
        Parting,
        /// Side by side on the host's screen: the step queue runs.
        Running,
        /// Screen turn: walking to the far wall, then shoving it.
        ToWall, Turning,
        BackToEdge, CrossingHome,
        Recover,
    }

    enum Stage { Greeting, Slots, Goodbye }

    /// One running step (a CoupleStepKind plus its bookkeeping).
    sealed class StepRun(CoupleStepKind kind, double start)
    {
        public readonly CoupleStepKind Kind = kind;
        public readonly double Start = start;
        public double End = start, RunDir = 1, LastIssue;
        public CoupleRole? Mover;
        public bool Playing;
    }

    sealed class Plan
    {
        public List<CoupleSlot> Slots = [];
        public CoupleEpisode? Forced;
        public bool Comfort, Brief;
        public CoupleRole? Visitor;
        /// Just one throw, no greeting.
        public bool TossOnly;
        /// Rotate the host's screen to this angle instead of playing scenes.
        public (nint Display, int Degrees)? Turn;
    }

    readonly ICoupleScreens screens;
    readonly CoupleSettings store;
    readonly Action save;
    readonly CoupleDirectorDeps deps;

    ICouplePet? primary, partner;
    bool running;
    Phase phase = Phase.Idle;
    double phaseStart, nextVisit, visitStart;

    ICouplePet? visitor, host;
    /// +1 = the host's screen is to the right of the visitor's home screen.
    double outDir = 1;
    /// Screen turn: which wall gets shoved.
    double wallDir = 1;

    Plan plan = new();
    Stage stage = Stage.Greeting;
    List<CoupleSlot> slots = [];
    readonly List<CoupleStepKind> queue = [];
    StepRun? cur;
    bool goodbyeQueued;
    string? lastSceneId;
    CoupleSceneKind? lastSceneKind;
    CoupleRole? lastLeaver;
    (double At, double Until)? pendingComfort;
    double lastMoodSave = double.NegativeInfinity;
    double lastRunToHer = double.NegativeInfinity;
    readonly List<(double At, Action Run)> delayed = [];

    string? lastThrown;
    /// True from the moment she launches him until the step ends: his flight is not an interruption.
    bool launched;
    /// A throw asked for by hand that has not happened yet; dropped after this time.
    double throwWantedUntil;
    double screenTurnedAt = double.NegativeInfinity;

    /// <param name="store">Where the mood is kept (the same instance as the primary pet's CoupleSettings).</param>
    /// <param name="save">Writes <paramref name="store"/> to disk.</param>
    public CoupleDirector(ICoupleScreens screens, CoupleSettings store, Action save, CoupleDirectorDeps? deps = null)
    {
        this.screens = screens;
        this.store = store;
        this.save = save;
        this.deps = deps ?? new CoupleDirectorDeps();
        Mood = new CoupleMood { Anger = store.Anger, Affinity = store.Affinity, Stamp = store.MoodStamp, Day = store.AffinityDay };
        Mood.Advance(this.deps.Wall());
    }

    /// <summary>Her anger and the couple's affinity (persisted).</summary>
    public CoupleMood Mood { get; }
    /// <summary>True while a visit runs (the pets are steered).</summary>
    public bool IsBusy => phase != Phase.Idle;
    /// <summary>The id of the scene being played (panel / debugging).</summary>
    public string? CurrentSceneId { get; private set; }
    public string? LastScenePlayed => lastSceneId;
    /// <summary>0 = not scheduled / visiting.</summary>
    public double SecondsToNextVisit => phase == Phase.Idle ? Math.Max(0, nextVisit - deps.Now()) : 0;
    /// <summary>True right after the routine rotated a screen: that display change must not abort the visit.</summary>
    public bool IsTurningScreen => deps.Now() - screenTurnedAt < 5;

    double Roll() => deps.Random();

    void SaveMood()
    {
        store.Anger = Mood.Anger;
        store.Affinity = Mood.Affinity;
        store.MoodStamp = Mood.Stamp;
        store.AffinityDay = Mood.Day;
        save();
        lastMoodSave = deps.Now();
    }

    public void Note(CoupleEvent e) { Mood.Add(e); SaveMood(); }

    // Wiring

    public void Attach(ICouplePet? newPrimary, ICouplePet? newPartner)
    {
        primary = newPrimary;
        partner = newPartner;
        if (newPrimary == null || newPartner == null) { Stop(); return; }
        if (!running) { RescheduleNext(); running = true; }
    }

    void Stop()
    {
        AbortVisit();
        pendingComfort = null;
        running = false;
    }

    public void RescheduleNext()
    {
        var f = primary?.CoupleSettings.Frequency ?? CoupleFrequency.Normal;
        nextVisit = deps.Now() + CoupleLogic.NextVisitDelay(f, Roll()) * Mood.VisitDelayFactor;
    }

    /// <summary>Ends a running visit at once: the visitor is put back on its home screen, both pets are free again.</summary>
    public void AbortVisit()
    {
        if (!IsBusy) return;
        Mood.CalmAfterAbort(); SaveMood();
        visitor?.CoupleSnapHome();
        Finish();
    }

    public bool StartVisitNow() => Begin(new Plan { Slots = MakeSlots() });

    /// <summary>Plays one catalogue scene now (greeting, the scene, goodbye). Raises her anger to the scene's minimum.</summary>
    public bool PlayNow(string id)
    {
        if (IsBusy || deps.Episodes().FirstOrDefault(e => e.Id == id) is not { } ep) return false;
        return Begin(new Plan { Slots = [CoupleSlot.Scene], Forced = ep });
    }

    /// <summary>The partner comforts after an error: a visit starts within delay seconds (when nothing is in the way).</summary>
    public void StartComfortVisit(double delay = 7)
    {
        if (primary?.CoupleSettings.Enabled != true || IsBusy) return;
        double now = deps.Now();
        pendingComfort = (now + delay, now + delay + 20);
    }

    // Throwing

    /// Her next throw: usually an object, now and then him.
    CoupleStepKind ThrowStep(bool himAllowed = true)
    {
        if (himAllowed && Roll() < 0.22) return new CoupleStepKind.Launch(60);
        var t = ThrowTable.Random(lastThrown, deps.Random);
        lastThrown = t.Item;
        return new CoupleStepKind.Toss(t.Her, t.Him, CoupleTiming.ThrowGap);
    }

    /// <summary>"Throw now" (tray menu, Couple page). If they are busy it happens as soon as they can (within 30 s).</summary>
    public void ThrowNow()
    {
        throwWantedUntil = deps.Now() + 30;
        if (!IsBusy) StartThrowVisit();
    }

    /// A short visit with one throw.
    void StartThrowVisit()
    {
        if (Begin(new Plan { TossOnly = true, Visitor = CoupleRole.Her })) throwWantedUntil = 0;
    }

    // Screen turn

    /// <summary>The penguin from the other screen walks over and turns the display. When no visit can start the screen is
    /// turned straight away.</summary>
    public void TurnScreen(nint display, int degrees)
    {
        if (screens.Angle(display) == degrees) return;
        AbortVisit();
        primary?.WakeUp();
        if (!Begin(new Plan { Turn = (display, degrees) })) screens.Rotate(display, degrees);
    }

    void DoTurn()
    {
        if (plan.Turn is not { } t) return;
        plan.Turn = null;
        screenTurnedAt = deps.Now();
        screens.Rotate(t.Display, t.Degrees);
    }

    /// The push clip is playing: rotate at its third heave, then go home.
    void TurnTick(ICouplePet v, ICouplePet h, double elapsed)
    {
        if (elapsed >= CoupleTiming.TurnAt) DoTurn();
        if (elapsed >= CoupleTiming.TurnPushDuration + 0.2) Leave(v, h);
    }

    // Triggers (reactions to the user)

    /// <summary>The couple's reaction to something the user (or the agents) did.</summary>
    public void Trigger(CoupleTrigger t)
    {
        if (primary?.CoupleSettings.Enabled != true || partner is not { } b) return;
        var a = primary;
        bool together = phase == Phase.Running;
        var p = CoupleReactionLogic.Plan(t, together, Roll());
        if (p.AngerDelta != 0) Mood.BumpAnger(p.AngerDelta);
        if (p.Event is { } e) Mood.Add(e);
        SaveMood();
        if (together) { queue.InsertRange(0, p.TogetherSteps); return; }
        if (IsBusy) return;
        ICouplePet? PetFor(CoupleRole r) => a.CoupleRole == r ? a : b.CoupleRole == r ? b : null;
        if (p.HimClips.Count > 0 || p.HerClips.Count > 0)
        {
            // She reacts first, he a beat later.
            ICouplePet? first = PetFor(CoupleRole.Her), second = PetFor(CoupleRole.Him);
            double now = deps.Now();
            delayed.Add((now + 0.1, () => first?.CoupleReact(p.HerClips)));
            delayed.Add((now + 0.1 + Math.Max(0.3, p.ClipDelay), () => second?.CoupleReact(p.HimClips)));
        }
        if (p.ComfortDelay is { } d) StartComfortVisit(d);
        if (p.RunToHer && deps.Now() - lastRunToHer > 60)
        {
            lastRunToHer = deps.Now();
            Begin(new Plan { Slots = [CoupleSlot.Classic], Brief = true, Visitor = CoupleRole.Him });
        }
        if (p.JealousScene is { } id) PlayNow(id);
    }

    // Loop

    public void Tick()
    {
        double now = deps.Now();
        for (int i = 0; i < delayed.Count;)
        {
            if (delayed[i].At > now) { i++; continue; }
            var run = delayed[i].Run;
            delayed.RemoveAt(i);
            run();
        }
        if (!running || primary == null || partner == null) return;
        if (!primary.CoupleSettings.Enabled) { AbortVisit(); return; }
        double before = Mood.Anger;
        Mood.Advance(deps.Wall());
        if (Mood.Anger != before && now - lastMoodSave > 20) SaveMood();

        if (phase == Phase.Idle)
        {
            if (now < throwWantedUntil) { StartThrowVisit(); return; }
            if (pendingComfort is { } c)
            {
                if (now > c.Until) pendingComfort = null;
                else if (now >= c.At && Begin(new Plan { Slots = [CoupleSlot.Scene], Comfort = true, Visitor = CoupleRole.Him })) pendingComfort = null;
                return;
            }
            if (now >= nextVisit && !Begin(new Plan { Slots = MakeSlots() }))
                nextVisit = now + 8;   // not a good moment: look again soon
            return;
        }
        if (visitor is not { } v || host is not { } h || v.CoupleSnapshot is not { } vs || h.CoupleSnapshot is not { } hs) { AbortVisit(); return; }

        if (phase == Phase.Recover) { Recover(v, vs); return; }
        if ((vs.Interrupted && !(launched && vs.Flying)) || (hs.Interrupted && !(launched && hs.Flying))) { StartRecover(); return; }
        if (now - visitStart > 600) { StartRecover(); return; }

        double elapsed = now - phaseStart;
        switch (phase)
        {
            case Phase.ToEdge:
                if (elapsed > 40) { StartRecover(); return; }
                if (!vs.Walking && elapsed > 0.3) Cross(v, hs);
                break;
            case Phase.Crossing:
                if (elapsed > 40) { StartRecover(); return; }
                if (!vs.Traveling && elapsed > 0.3) Arrive(v, h, hs);
                break;
            case Phase.Parting:
                if (elapsed > 40 || (!vs.Walking && elapsed > 0.3)) CompleteVisit();
                break;
            case Phase.ToWall:
                if (elapsed > 60) { StartRecover(); return; }
                if (!vs.Walking && elapsed > 0.15)
                {
                    v.CoupleFace(wallDir);
                    v.CouplePlay(CoupleLogic.ClipName(CoupleTiming.TurnPushClip, wallDir > 0));
                    h.CouplePlay(CoupleLogic.ClipName(CoupleTiming.TurnWatchClip, wallDir > 0));
                    Go(Phase.Turning);
                }
                break;
            case Phase.Turning:
                TurnTick(v, h, elapsed);
                break;
            case Phase.Approach:
                if (elapsed > 40) { StartRecover(); return; }
                if (!vs.Walking && elapsed > 0.3) { FaceEachOther(v, h); Go(Phase.Running); }
                break;
            case Phase.Running:
                if (vs.Display != hs.Display) { StartRecover(); return; }
                Run(v, h, vs, hs, now);
                break;
            case Phase.BackToEdge:
                if (elapsed > 40) { StartRecover(); return; }
                if (!vs.Walking && elapsed > 0.3) CrossHome(v, vs);
                break;
            case Phase.CrossingHome:
                if (elapsed > 40) { StartRecover(); return; }
                if (!vs.Traveling && elapsed > 0.3) CompleteVisit();
                break;
        }
    }

    // Visit start

    void Go(Phase p) { phase = p; phaseStart = deps.Now(); }

    List<CoupleSlot> MakeSlots()
    {
        var f = primary?.CoupleSettings.Scenes ?? CoupleSceneFrequency.Sometimes;
        var len = primary?.CoupleSettings.VisitLength ?? CoupleVisitLength.Normal;
        var rolls = Enumerable.Range(0, 5).Select(_ => Roll()).ToArray();
        var s = CoupleLogic.PlanSlots(f, len, rolls).ToList();
        // With no scenes in the catalogue yet, every slot is a plain cuddle.
        if (deps.Episodes().Count == 0) s = [.. s.Select(_ => CoupleSlot.Classic)];
        return s;
    }

    bool Begin(Plan p)
    {
        if (IsBusy || primary is not { } a || partner is not { } b || !a.CoupleSettings.Enabled) return false;
        if (a.CoupleSnapshot is not { Ready: true } sa || b.CoupleSnapshot is not { Ready: true } sb) return false;
        if (sa.Display is not { } da || sb.Display is not { } db || sa.Home != da || sb.Home != db) return false;
        if (p.Turn is { } turn && turn.Display != da && turn.Display != db) return false;
        if (da == db && !a.CoupleSettings.SingleScreen) return false;
        if (a.CoupleRole == null || b.CoupleRole == null) return false;
        if (screens.Display(da) is not { } scrA || screens.Display(db) is not { } scrB) return false;

        var v = Roll() < 0.5 ? a : b;
        if (p.Visitor is { } r) v = a.CoupleRole == r ? a : b.CoupleRole == r ? b : v;
        if (p.Turn is { } t) v = da == t.Display ? b : a;   // the one from the other screen does the pushing
        bool isA = ReferenceEquals(v, a);
        var h = isA ? b : a;
        CoupleDisplay vScr = isA ? scrA : scrB, hScr = isA ? scrB : scrA;
        bool sameScreen = da == db;
        double vx = (isA ? sa : sb).X, hx = (isA ? sb : sa).X;
        outDir = (sameScreen ? hx >= vx : MidX(hScr) >= MidX(vScr)) ? 1 : -1;
        visitor = v; host = h;
        plan = p;
        slots = p.Slots;
        queue.Clear();
        cur = null;
        stage = Stage.Greeting;
        CurrentSceneId = null;
        lastLeaver = null;
        visitStart = deps.Now();
        if (p.Forced is { } f) { Mood.Anger = Math.Max(Mood.Anger, f.AngerRange.LowerBound); SaveMood(); }
        v.CoupleBegin(); h.CoupleBegin();
        h.CoupleFace(-outDir);
        if (v.CoupleSnapshot is not { } vs) { Finish(); return false; }
        v.CoupleFace(outDir);
        if (sameScreen)
        {   // nothing to cross
            if (h.CoupleSnapshot is not { } hs) { Finish(); return false; }
            Arrive(v, h, hs);
        }
        else
        {
            v.CoupleWalk(outDir > 0 ? vs.Range.UpperBound : vs.Range.LowerBound, p.Turn == null ? 1 : 7);
            Go(Phase.ToEdge);
        }
        return true;
    }

    static double MidX(CoupleDisplay d) => d.Frame.X + d.Frame.Width / 2;

    CoupleDisplay? Screen(nint? id) => id is { } i ? screens.Display(i) : null;

    void Cross(ICouplePet v, CoupleSnapshot hs)
    {
        if (Screen(hs.Display) is not { } hScr) { StartRecover(); return; }
        v.CoupleTravel(hScr, outDir > 0 ? hs.Range.LowerBound : hs.Range.UpperBound);
        Go(Phase.Crossing);
    }

    /// The visitor is on the host's screen: go to it, or (screen turn) to the far wall.
    void Arrive(ICouplePet v, ICouplePet h, CoupleSnapshot hs)
    {
        if (plan.Turn == null) { Approach(v, h, hs); return; }
        // Shove the nearest wall: after crossing screens the visitor is already standing at one.
        double x = v.CoupleCurrentX;
        wallDir = x > (hs.Range.LowerBound + hs.Range.UpperBound) / 2 ? 1 : -1;
        h.CoupleFace(wallDir);
        v.CoupleFace(wallDir);
        v.CoupleWalk(wallDir > 0 ? hs.Range.UpperBound : hs.Range.LowerBound, 7);
        Go(Phase.ToWall);
    }

    void Approach(ICouplePet v, ICouplePet h, CoupleSnapshot hs)
    {
        double gap = CoupleLogic.SideGap(hs.PanelWidth);
        // The visitor arrives from -outDir side of the host screen, so it prefers the host's side facing there.
        var spot = CoupleLogic.MeetSpot(hs.X, hs.Range, gap, outDir < 0);
        h.CoupleFace(spot.VisitorOnRight ? 1 : -1);
        v.CoupleFace(spot.VisitorOnRight ? -1 : 1);
        v.CoupleWalk(spot.X);
        Go(Phase.Approach);
    }

    // Episode runner

    static void FaceEachOther(ICouplePet v, ICouplePet h)
    {
        bool vOnRight = v.CoupleCurrentX >= h.CoupleCurrentX;
        h.CoupleFace(vOnRight ? 1 : -1);
        v.CoupleFace(vOnRight ? -1 : 1);
    }

    static ICouplePet Pet(CoupleRole r, ICouplePet v, ICouplePet h) => v.CoupleRole == r ? v : h;

    /// Steps of the next slot / greeting / goodbye.
    void Refill()
    {
        switch (stage)
        {
            case Stage.Greeting:
                stage = Stage.Slots;
                if (plan.TossOnly) { Enqueue([ThrowStep()]); return; }
                var g = CoupleLogic.PickGreeting(deps.Episodes(), Roll());
                if (plan.Comfort) Enqueue([new CoupleStepKind.Play("couple-worried", 2.0)]);
                else Enqueue(g?.Steps ?? [new CoupleStepKind.Play(CoupleLogic.MeetClip, 2.6)]);
                if (primary?.CoupleSettings.Throws == true && !plan.Comfort && !plan.Brief && plan.Forced == null)
                    queue.Add(ThrowStep(primary?.CoupleCardOpen != true));
                CurrentSceneId = g?.Id;
                break;
            case Stage.Slots:
                if (slots.Count == 0) { stage = Stage.Goodbye; Refill(); return; }
                var slot = slots[0];
                slots.RemoveAt(0);
                Enqueue(Steps(slot));
                break;
            case Stage.Goodbye:
                if (plan.Comfort) { Mood.BumpAnger(-0.3); SaveMood(); }
                if (plan.Brief) Mood.BumpAnger(-0.1);
                Enqueue([new CoupleStepKind.Play(CoupleLogic.WaveClip, 2.4)]);
                goodbyeQueued = true;
                break;
        }
    }

    void Enqueue(IReadOnlyList<CoupleStepKind> steps) { queue.Clear(); queue.AddRange(steps); }

    IReadOnlyList<CoupleStepKind> Steps(CoupleSlot slot)
    {
        IReadOnlyList<CoupleStepKind> Classic()
        {
            CurrentSceneId = null;
            double r1 = Roll(), r2 = Roll();
            return CoupleLogic.ClassicSteps(r1, r2);
        }
        if (slot == CoupleSlot.Classic) return Classic();
        CoupleEpisode? ep;
        if (plan.Forced is { } forced) { ep = forced; plan.Forced = null; }
        else
        {
            var settings = primary?.CoupleSettings ?? store;
            bool hammerOk = settings.Hammer && primary?.CoupleCardOpen != true;
            CoupleSceneKind? force = plan.Comfort || lastSceneKind == CoupleSceneKind.Fight ? CoupleSceneKind.MakeUp : null;
            double familyRoll = Roll(), sceneRoll = Roll();
            ep = CoupleLogic.PickEpisode(settings.Pool(deps.Episodes()), Mood.Anger, hammerOk, lastSceneId, lastSceneKind,
                                         familyRoll, sceneRoll, force, plan.Comfort, deps.Hour());
        }
        if (ep == null) return Classic();
        lastSceneId = ep.Id;
        lastSceneKind = ep.Kind;
        CurrentSceneId = ep.Id;
        Mood.Add(CoupleEvent.Hug); SaveMood();
        // A fight always gets its make-up, even in a short visit.
        if (ep.Kind == CoupleSceneKind.Fight && slots.Count == 0) slots.Add(CoupleSlot.Scene);
        return ep.Steps;
    }

    void Run(ICouplePet v, ICouplePet h, CoupleSnapshot vs, CoupleSnapshot hs, double now)
    {
        ApplyOrder(v, h);
        if (cur == null)
        {
            if (now < throwWantedUntil) { queue.Insert(0, ThrowStep()); throwWantedUntil = 0; }
            int tries = 0;
            while (queue.Count == 0)
            {
                tries++;
                if (goodbyeQueued || tries > 6) { goodbyeQueued = false; Leave(v, h); return; }
                Refill();
            }
            var kind = queue[0];
            queue.RemoveAt(0);
            cur = new StepRun(kind, now);
            StartStep(cur, v, h, vs, hs, now);
        }
        var s = cur;
        double limit = Math.Max(s.End - s.Start, 15) + 15;
        bool done = now - s.Start > limit;
        bool settled = !s.Playing && now - s.Start > 0.4 && !vs.Walking && (!hs.Walking || now - s.Start > 4);
        switch (s.Kind)
        {
            case CoupleStepKind.Play or CoupleStepKind.Wait or CoupleStepKind.Sit:
                done = done || now >= s.End;
                break;
            case CoupleStepKind.PlayAt at:
                if (settled)
                {
                    s.Playing = true;
                    FaceEachOther(v, h);
                    s.End = now + (StartPlay(at.Base, v, h) ? at.Seconds + 0.25 : 0.4);
                }
                done = done || (s.Playing && now >= s.End);
                break;
            case CoupleStepKind.Toss toss:
                if (settled)
                {
                    s.Playing = true;
                    FaceEachOther(v, h);
                    PlayPair(toss.Her, toss.Him, v, h);
                    s.End = now + CoupleTiming.ThrowDuration + 0.25;
                }
                done = done || (s.Playing && now >= s.End);
                break;
            case CoupleStepKind.Launch:
                if (settled)
                {
                    s.Playing = true;
                    FaceEachOther(v, h);
                    PlayPair(CoupleTiming.ThrowHimHerClip, CoupleTiming.ThrowHimHimClip, v, h);
                    s.LastIssue = now;
                    s.End = now + CoupleTiming.ThrowHimHerDuration;
                }
                if (s.Playing && s.Mover == null && now - s.LastIssue >= CoupleTiming.ThrowHimLaunchAt)
                {
                    ICouplePet him = Pet(CoupleRole.Him, v, h), her = Pet(CoupleRole.Her, v, h);
                    double away = him.CoupleCurrentX >= her.CoupleCurrentX ? 1 : -1;
                    launched = true;
                    s.Mover = CoupleRole.Him;
                    double vx = away * (380 + Roll() * (680 - 380)), vy = 480 + Roll() * (760 - 480);
                    him.CoupleLaunch(vx, vy);
                }
                done = done || (s.Mover != null && now >= s.End && !(Pet(CoupleRole.Him, v, h).CoupleSnapshot?.Flying ?? false));
                break;
            case CoupleStepKind.WalkTogether:
                done = done || (now - s.Start > 0.3 && !vs.Walking && !hs.Walking);
                break;
            case CoupleStepKind.Chase chase:
                if (now >= s.End) done = true;
                else if (now - s.LastIssue > 0.2) ChaseTick(s, chase.Chaser, v, h, hs, now);
                break;
            case CoupleStepKind.Follow follow:
                if (now >= s.End) done = true;
                else if (now - s.LastIssue > 0.2) FollowTick(s, follow.Leader, v, h, hs, now);
                break;
            case CoupleStepKind.LeaveAlone or CoupleStepKind.Regroup:
                bool moving = s.Mover is { } m && (Pet(m, v, h).CoupleSnapshot?.Walking ?? false);
                done = done || (now - s.Start > 0.3 && !moving);
                break;
            case CoupleStepKind.Anger:
                done = true;
                break;
        }
        if (done) EndStep(s.Kind, v, h);
    }

    /// Starts the clip on both pets (each its own -him / -her / plain variant, mirrored for the left side).
    bool StartPlay(string clip, ICouplePet v, ICouplePet h)
    {
        bool played = false;
        foreach (var p in new[] { v, h })
        {
            if (p.CoupleRole is not { } r) continue;
            var other = ReferenceEquals(p, v) ? h : v;
            if (CoupleLogic.ResolveClip(clip, r, deps.ClipExists) is { } n)
            {
                var name = CoupleLogic.ClipName(n, other.CoupleCurrentX > p.CoupleCurrentX);
                p.CouplePlay(deps.ClipExists(name) ? name : n);
                played = true;
            }
        }
        if (clip.Contains("hug", StringComparison.Ordinal)) { Mood.Add(CoupleEvent.Hug); SaveMood(); }
        return played;
    }

    /// Each one plays their own named clip, mirrored when the partner stands on the left.
    void PlayPair(string herClip, string himClip, ICouplePet v, ICouplePet h)
    {
        foreach (var p in new[] { v, h })
        {
            var other = ReferenceEquals(p, v) ? h : v;
            var clip = p.CoupleRole == CoupleRole.Her ? herClip : himClip;
            var name = CoupleLogic.ClipName(clip, other.CoupleCurrentX > p.CoupleCurrentX);
            p.CouplePlay(deps.ClipExists(name) ? name : clip);
        }
    }

    /// A clip's front request puts its penguin's window above the partner's.
    static void ApplyOrder(ICouplePet v, ICouplePet h)
    {
        var him = v.CoupleRole == CoupleRole.Him ? v : h.CoupleRole == CoupleRole.Him ? h : null;
        if (him == null) return;
        var her = ReferenceEquals(him, v) ? h : v;
        bool? hf = him.CoupleFrontRequest, rf = her.CoupleFrontRequest;
        if (hf == null && rf == null) return;
        if (hf == true || rf == false) him.CoupleOrder(her); else her.CoupleOrder(him);
    }

    void EndStep(CoupleStepKind kind, ICouplePet v, ICouplePet h)
    {
        launched = false;
        if (kind is CoupleStepKind.Chase or CoupleStepKind.Follow) { v.CoupleStop(); h.CoupleStop(); }
        FaceEachOther(v, h);
        cur = null;
    }

    void StartStep(StepRun s, ICouplePet v, ICouplePet h, CoupleSnapshot vs, CoupleSnapshot hs, double now)
    {
        var range = hs.Range;
        double pw = hs.PanelWidth;
        double X(CoupleRole r) => Pet(r, v, h).CoupleCurrentX;

        // Walks both to gap between the window origins, then faces them.
        void Gather(double gap)
        {
            var (a, b) = v.CoupleCurrentX <= h.CoupleCurrentX ? (v, h) : (h, v);
            double mid = (a.CoupleCurrentX + b.CoupleCurrentX) / 2;
            double l = mid - gap / 2, r = mid + gap / 2;
            if (l < range.LowerBound) { r += range.LowerBound - l; l = range.LowerBound; }
            if (r > range.UpperBound) { l -= r - range.UpperBound; r = range.UpperBound; }
            if (Math.Abs(b.CoupleCurrentX - a.CoupleCurrentX - gap) > 4) { a.CoupleWalk(l); b.CoupleWalk(r); }
            FaceEachOther(v, h);
            s.End = now + 8;
        }

        switch (s.Kind)
        {
            case CoupleStepKind.Play play:
                FaceEachOther(v, h);
                s.End = now + (StartPlay(play.Base, v, h) ? play.Seconds + 0.25 : 0.4);
                break;
            case CoupleStepKind.PlayAt at: Gather(at.Gap); break;
            case CoupleStepKind.Toss toss: Gather(toss.Gap); break;
            case CoupleStepKind.Launch launch: Gather(launch.Gap); break;
            case CoupleStepKind.WalkTogether walk:
            {
                bool vRight = vs.X >= hs.X;
                double leftX = vRight ? hs.X : vs.X, rightX = vRight ? vs.X : hs.X;
                var t = CoupleLogic.WalkTargets(leftX, rightX, range, walk.Distance * v.CoupleWalkSpeed / 48);
                h.CoupleWalk(vRight ? t.Left : t.Right);
                v.CoupleWalk(vRight ? t.Right : t.Left);
                s.End = now + 12;
                break;
            }
            case CoupleStepKind.Chase chase:
                s.RunDir = X(chase.Chaser.Other()) >= X(chase.Chaser) ? 1 : -1;
                s.End = now + chase.Seconds;
                s.LastIssue = 0;
                break;
            case CoupleStepKind.Follow follow:
            {
                var leader = follow.Leader;
                double away = X(leader) >= X(leader.Other()) ? 1 : -1;
                double Room(double d) => d > 0 ? range.UpperBound - X(leader) : X(leader) - range.LowerBound;
                s.RunDir = Room(away) >= pw * 1.5 ? away : Room(-away) > Room(away) ? -away : away;
                s.End = now + follow.Seconds;
                s.LastIssue = 0;
                break;
            }
            case CoupleStepKind.LeaveAlone leave:
            {
                ICouplePet me = Pet(leave.Who, v, h), you = Pet(leave.Who.Other(), v, h);
                double away = me.CoupleCurrentX >= you.CoupleCurrentX ? 1 : -1;
                double Room(double d) => d > 0 ? range.UpperBound - me.CoupleCurrentX : me.CoupleCurrentX - range.LowerBound;
                double dir = Room(away) >= leave.Distance * 0.5 ? away : -away;
                double dist = Math.Min(leave.Distance, Math.Max(0, Room(dir)));
                me.CoupleFace(dir);
                me.CoupleWalk(me.CoupleCurrentX + dir * dist, 1.4);
                you.CoupleFace(-dir);
                s.Mover = leave.Who;
                lastLeaver = leave.Who;
                s.End = now + 12;
                break;
            }
            case CoupleStepKind.Regroup:
            {
                var mover = lastLeaver ?? v.CoupleRole ?? CoupleRole.Him;
                ICouplePet me = Pet(mover, v, h), you = Pet(mover.Other(), v, h);
                double gap = CoupleLogic.SideGap(pw);
                if (Math.Abs(me.CoupleCurrentX - you.CoupleCurrentX) <= gap * 1.2) s.Mover = null;
                else
                {
                    var spot = CoupleLogic.MeetSpot(you.CoupleCurrentX, range, gap, me.CoupleCurrentX > you.CoupleCurrentX);
                    me.CoupleFace(spot.VisitorOnRight ? -1 : 1);
                    me.CoupleWalk(spot.X, 1.3);
                    you.CoupleFace(spot.VisitorOnRight ? 1 : -1);
                    s.Mover = mover;
                }
                lastLeaver = null;
                s.End = now + 12;
                break;
            }
            case CoupleStepKind.Sit sit:
                v.CoupleSit(); h.CoupleSit();
                FaceEachOther(v, h);
                s.End = now + sit.Seconds;
                break;
            case CoupleStepKind.Wait wait:
                FaceEachOther(v, h);
                s.End = now + wait.Seconds;
                break;
            case CoupleStepKind.Anger anger:
                Mood.BumpAnger(anger.Delta); SaveMood();
                s.End = now;
                break;
        }
    }

    /// Chase: the runner flees along the floor (bounces back at the screen edge), the chaser follows at ~2x walk speed.
    static void ChaseTick(StepRun s, CoupleRole chaser, ICouplePet v, ICouplePet h, CoupleSnapshot hs, double now)
    {
        s.LastIssue = now;
        var range = hs.Range;
        double pw = hs.PanelWidth;
        ICouplePet runner = Pet(chaser.Other(), v, h), chase = Pet(chaser, v, h);
        double rx = runner.CoupleCurrentX, cx = chase.CoupleCurrentX;
        if (s.RunDir > 0 && rx >= range.UpperBound - 6) s.RunDir = -1;
        else if (s.RunDir < 0 && rx <= range.LowerBound + 6) s.RunDir = 1;
        runner.CoupleFace(s.RunDir);
        runner.CoupleWalk(s.RunDir > 0 ? range.UpperBound : range.LowerBound, 1.8, true);
        double gap = Math.Abs(rx - cx);
        double factor = gap > 0.6 * pw ? 2.4 : gap < 0.35 * pw ? 1.5 : 2.0;
        double target = Math.Min(Math.Max(rx - s.RunDir * 0.45 * pw, range.LowerBound), range.UpperBound);
        chase.CoupleFace(cx <= rx ? 1 : -1);
        chase.CoupleWalk(target, factor, true);
    }

    /// Follow: the leader strolls on, the follower trails about 1.2 panel widths behind.
    static void FollowTick(StepRun s, CoupleRole leader, ICouplePet v, ICouplePet h, CoupleSnapshot hs, double now)
    {
        s.LastIssue = now;
        var range = hs.Range;
        double pw = hs.PanelWidth;
        ICouplePet lead = Pet(leader, v, h), fol = Pet(leader.Other(), v, h);
        double lx = lead.CoupleCurrentX;
        double edge = s.RunDir > 0 ? range.UpperBound - 20 : range.LowerBound + 20;
        if (Math.Abs(lx - edge) > 10)
        {
            lead.CoupleFace(s.RunDir);
            lead.CoupleWalk(edge, 0.9);
        }
        else lead.CoupleStop();
        double target = Math.Min(Math.Max(lx - s.RunDir * 1.2 * pw, range.LowerBound), range.UpperBound);
        if (Math.Abs(fol.CoupleCurrentX - target) > 14)
        {
            fol.CoupleFace(target >= fol.CoupleCurrentX ? 1 : -1);
            fol.CoupleWalk(target, 1.15);
        }
        else
        {
            fol.CoupleStop();
            fol.CoupleFace(s.RunDir);
        }
    }

    // Leaving

    void Leave(ICouplePet v, ICouplePet h)
    {
        v.CoupleStop();
        h.CoupleEnd();   // the host goes back to its day
        if (v.CoupleSnapshot is not { Home: { } home } vs || Screen(home) is not { } homeScr || Screen(vs.Display) is not { } hostScr)
        { CompleteVisit(); return; }
        if (home == vs.Display)
        {   // one screen: walk a little way off
            double away = vs.X >= h.CoupleCurrentX ? 1 : -1;
            double room = away > 0 ? vs.Range.UpperBound - vs.X : vs.X - vs.Range.LowerBound;
            double d = room >= vs.PanelWidth ? away : -away;
            v.CoupleFace(d);
            v.CoupleWalk(Math.Min(Math.Max(vs.X + d * vs.PanelWidth * 2, vs.Range.LowerBound), vs.Range.UpperBound));
            Go(Phase.Parting);
            return;
        }
        double dir = MidX(homeScr) >= MidX(hostScr) ? 1 : -1;
        v.CoupleFace(dir);
        v.CoupleWalk(dir > 0 ? vs.Range.UpperBound : vs.Range.LowerBound);
        Go(Phase.BackToEdge);
    }

    void CrossHome(ICouplePet v, CoupleSnapshot vs)
    {
        if (Screen(vs.Home) is not { } homeScr || Screen(vs.Display) is not { } hostScr) { StartRecover(); return; }
        double dir = MidX(homeScr) >= MidX(hostScr) ? 1 : -1;
        var hr = PetLogic.WalkRange(homeScr.VisibleFrame, vs.PanelWidth);
        // Arrives at the near edge of home, then ends (the pet roams from there).
        v.CoupleTravel(homeScr, dir > 0 ? hr.LowerBound : hr.UpperBound);
        Go(Phase.CrossingHome);
    }

    // Interruption and end

    void StartRecover()
    {
        DoTurn();   // interrupted before the push: still do what was asked
        Mood.CalmAfterAbort(); SaveMood();
        queue.Clear(); cur = null; slots = [];
        host?.CoupleEnd();
        Go(Phase.Recover);
    }

    void Recover(ICouplePet v, CoupleSnapshot vs)
    {
        if (vs.Interrupted) return;   // still held / thrown / asleep: wait
        if (vs.Home == vs.Display)
        {
            Finish();
            RescheduleNext();
        }
        else if (!vs.Traveling && Screen(vs.Home) is { } scr)
        {
            v.CoupleBegin();
            var r = PetLogic.WalkRange(scr.VisibleFrame, vs.PanelWidth);
            v.CoupleTravel(scr, (r.LowerBound + r.UpperBound) / 2);
            phaseStart = deps.Now();
        }
        if (deps.Now() - phaseStart > 60) { v.CoupleSnapHome(); Finish(); RescheduleNext(); }
    }

    void CompleteVisit()
    {
        Mood.Add(CoupleEvent.Visit); SaveMood();
        Finish();
        RescheduleNext();
    }

    void Finish()
    {
        visitor?.CoupleEnd();
        host?.CoupleEnd();
        visitor = null; host = null;
        launched = false;
        queue.Clear(); cur = null; slots = [];
        goodbyeQueued = false;
        CurrentSceneId = null;
        phase = Phase.Idle;
        SaveMood();
    }
}
