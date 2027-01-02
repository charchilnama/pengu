using Pengu.Core;

namespace Pengu.Pet;

/// <summary>What the controller needs from the window host (Program): move, click-through, show/hide.</summary>
public interface IPetHost
{
    /// <summary>Pixels per point for the controller's space (the pet window's DPI / 96).</summary>
    double DpiScale { get; }
    /// <summary>Moves the window: origin = bottom-left corner in the controller's space (points, y up).</summary>
    void SetOrigin(double x, double y);
    void SetIgnoreMouse(bool ignore);
    void SetVisible(bool visible);
    /// <summary>Cursor position in the controller's space.</summary>
    PointD Mouse { get; }
    /// <summary>Couple mode: puts this pet's window directly above the other one's.</summary>
    void OrderAbove(IPetHost other);
}

/// <summary>
/// Port of Sources/Pengu/Pet/PetController.swift: owns the pet's position and moves it (roaming, hops, naps, drag,
/// throw, fall, multi-screen, persistence). Pure decisions live in PetLogic / PetFlight; the look is the brain's job.
/// Coordinates: the Mac-like space of <see cref="Screens"/> (points, y up). Not ported yet (later phases): agent card,
/// chat, recap, file drop, music groove pause factor (1 = no music), effects stack.
/// </summary>
public sealed partial class PetController
{
    abstract record Mode;
    sealed record Standing(double Until, bool Looking) : Mode;
    sealed record Sitting(double Until) : Mode;
    sealed record Walking(double Target, double Speed) : Mode;
    sealed record Hopping(double Start) : Mode;
    sealed record Traveling(double Start, PointD From, PointD To, Screen Dest) : Mode;
    sealed record Dragging : Mode;
    sealed record Falling(double V) : Mode;
    sealed record Flying(FlightState Fs) : Mode;
    sealed record SleepingMode : Mode;
    // Couple mode (PetController.Couple.cs)
    sealed record Leaping(double Start, double From, double To, double Target, double Speed, bool Directed) : Mode;
    /// <summary>Held in place by the CoupleDirector (no planning, no napping).</summary>
    sealed record Directed : Mode;
    sealed record DirectedWalk(double Target, double Speed) : Mode;
    sealed record DirectedSit : Mode;

    readonly IPetHost host;
    readonly PenguinBrain brain;
    readonly Settings settings;
    readonly Func<double> clock;
    readonly Func<double> random = Random.Shared.NextDouble;

    Mode mode = new Standing(0, false);
    PetMotion motion = new();
    double x, y;
    Screen? screen;
    double lastTick, lastInteraction, sleepDelay = 240;
    PointD lastMouse;
    bool pressing;
    PointD pressPoint;
    VectorD grab;
    readonly List<PetLogic.PointerSample> dragSamples = [];
    bool screenOff, locked, fullscreen;
    double appliedScale = 1;

    public bool IsVisible { get; private set; } = true;
    public bool IsSleeping => mode is SleepingMode;
    public bool IsRunning => IsVisible && !Suspended;
    bool Suspended => screenOff || locked || fullscreen;
    PetPrefs Prefs => PetPrefs.Current;
    double Sc => PetGeometry.Scale;
    SizeD PanelSize { get { var v = PetGeometry.WindowSize; return new(v.X, v.Y); } }
    PointD Feet { get { var v = PetGeometry.WindowFeet; return new(v.X, v.Y); } }
    public PetMotion Motion => motion;

    public bool RoamingEnabled
    {
        get => settings.Roaming;
        set { settings.Roaming = value; settings.Save(); }
    }

    public PetController(IPetHost host, PenguinBrain brain, Settings settings, Func<double> clock, bool isPrimary = true)
    {
        this.isPrimary = isPrimary;
        this.host = host;
        this.brain = brain;
        this.settings = settings;
        this.clock = clock;
    }

    // MARK: Public API

    public void Start()
    {
        PetPrefs.Current = settings.Prefs;
        PetGeometry.Scale = (float)PetPrefs.Current.Scale;
        appliedScale = PetGeometry.Scale;
        IsVisible = settings.Visible;
        lastTick = lastInteraction = lastCursorActive = clock();
        PlaceInitially();
        sleepDelay = PetLogic.SleepDelay(settings.SleepMinutes, random(), Prefs.Activity);
        ApplyRunState();
    }

    public void SetVisible(bool visible)
    {
        Companion?.SetVisible(visible);
        IsVisible = visible;
        settings.Visible = visible;
        settings.Save();
        if (visible) lastInteraction = clock();
        ApplyRunState();
    }

    public void PlayReaction(string name)
    {
        Companion?.PlayReaction(name);
        if (IsSleeping) Wake(); else Touch();
        brain.Handle(new PetEvent.React(name));
    }

    public void SleepNow()
    {
        Companion?.SleepNow();
        if (mode is SleepingMode or Dragging or Falling or Flying) return;
        if (screen != null) y = FloorY(screen);
        FallAsleep();
    }

    public void WakeUp() { Companion?.WakeUp(); if (IsSleeping) Wake(); }

    /// <summary>After a setting changed: size, idle reactions, sleep delay (Mac: prefsChanged).</summary>
    public void PrefsChanged(PetPrefs p)
    {
        PetPrefs.Current = p;
        settings.Prefs = p;
        settings.Save();
        brain.IdleReactions.SetFrequency(p.IdleReactions);
        if (Math.Abs(p.Scale - appliedScale) > 0.0005) Resize(p.Scale);
        sleepDelay = PetLogic.SleepDelay(settings.SleepMinutes, random(), p.Activity);
        Companion?.PrefsChanged(p);
    }

    void Resize(double newScale)
    {
        // Both pets share PetGeometry.Scale, so the old size is each controller's own record of it.
        double oldScale = appliedScale;
        var f0 = PetGeometry.WindowFeetAt((float)oldScale);
        var oldFeet = new PointD(f0.X, f0.Y);
        PetGeometry.Scale = (float)newScale;
        appliedScale = PetGeometry.Scale;
        var size = PanelSize;
        var s = screen ?? NearestScreen(new PointD(x, y));
        bool grounded = mode is not (Falling or Flying or Dragging or Hopping or Traveling or Leaping);
        if (s != null)
        {
            screen = s;
            var o = PetLogic.ResizedOrigin(new PointD(x, y), oldFeet, Feet, size, s.Visible, FloorY(s), grounded);
            x = o.X; y = o.Y;
        }
        double now = clock(), k = newScale / oldScale;
        switch (mode)
        {
            case Walking or Traveling or Hopping or Leaping or DirectedWalk:
                if (s != null) y = FloorY(s);
                mode = coupleControlled ? new Directed() : new Standing(now + 0.4, false);
                break;
            case Dragging:
                grab = new VectorD(grab.Dx * k, grab.Dy * k);
                break;
            case Flying f:
                var fs = f.Fs;
                fs.X = x; fs.Y = y; fs.Vx *= k; fs.Vy *= k; fs.Scale = newScale;
                mode = new Flying(fs);
                break;
            case Falling fa:
                mode = new Falling(fa.V * k);
                break;
        }
        host.SetOrigin(x, y);
        Save();
    }

    // MARK: Run state

    void ApplyRunState()
    {
        host.SetVisible(IsVisible && !fullscreen);
        if (IsVisible) host.SetOrigin(x, y);
        if (!IsRunning)
        {
            pressing = false;
            if (mode is Dragging) EndDrag();
        }
        else lastTick = clock();
    }

    public void SetScreenOff(bool off) { Companion?.SetScreenOff(off); screenOff = off; if (!off) Resumed(); else ApplyRunState(); }
    public void SetLocked(bool l) { Companion?.SetLocked(l); locked = l; if (!l) Resumed(); else ApplyRunState(); }
    /// <summary>D11: hide while a fullscreen app / presentation runs.</summary>
    public void SetFullscreen(bool f) { Companion?.SetFullscreen(f); if (f == fullscreen) return; fullscreen = f; if (!f) Resumed(); else ApplyRunState(); }
    void Resumed() { lastInteraction = clock(); ApplyRunState(); }

    // MARK: Agents -> pet mood (Mac: attention / refreshSteadyMood)

    AgentMood steadyMood = AgentMood.Quiet;
    double lastOneShot = double.NegativeInfinity;

    /// <summary>One-shot reactions from the store's attention signal: needs you / finished / error.</summary>
    public void AgentAttention(SessionPhase phase)
    {
        Companion?.DelayAttention(phase);   // the second pet reacts a beat later, so the two don't move in lockstep
        switch (phase)
        {
            case SessionPhase.WaitingPermission:
            case SessionPhase.WaitingAnswer:
                WakeForAgents();
                steadyMood = AgentMood.NeedsYou;
                brain.Handle(new PetEvent.Agent(AgentMood.NeedsYou));
                break;
            case SessionPhase.Finished:
                WakeForAgents();
                lastOneShot = clock();
                brain.Handle(new PetEvent.Agent(AgentMood.Finished));
                if (isPrimary) CoupleEvents?.Invoke(CoupleTrigger.TaskFinished);
                break;
            case SessionPhase.Error:
                WakeForAgents();
                lastOneShot = clock();
                brain.Handle(new PetEvent.Agent(AgentMood.Error));
                if (isPrimary) CoupleEvents?.Invoke(CoupleTrigger.Error);
                break;
        }
    }

    void WakeForAgents() { if (IsSleeping) Wake(); else Touch(); }

    /// <summary>The steady mood (needs you / working / quiet) after the session store changed (debounced by the host).</summary>
    public void RefreshSteadyMood(AgentMood mood)
    {
        Companion?.RefreshSteadyMood(mood);
        if (mood == steadyMood) return;
        var previous = steadyMood;
        steadyMood = mood;
        // Leaving "needs you" or "working" for quiet right after a celebration / error must not cut it short.
        if (mood == AgentMood.Quiet && clock() - lastOneShot < 3) return;
        if (mood == AgentMood.NeedsYou && previous != AgentMood.NeedsYou) return;   // the attention signal already reacted
        brain.Handle(new PetEvent.Agent(mood));
    }

    // MARK: Placement and screens

    double FloorY(Screen s) => PetLogic.FloorY(s.Visible.MinY, Feet.Y);

    FlightBounds Bounds(Screen s)
    {
        var b = PetGeometry.WindowBodyRect;
        return FlightBounds.Make(s.Visible, new RectD(b.X, b.Y, b.W, b.H), FloorY(s));
    }

    void RecordSample(PointD m)
    {
        double now = clock();
        dragSamples.Add(new PetLogic.PointerSample(now, m));
        dragSamples.RemoveAll(p => now - p.T > 0.35);
    }

    RangeD Range(Screen s) => PetLogic.WalkRange(s.Visible, PanelSize.Width);

    List<Screen> AllScreens() => Screens.All(host.DpiScale);

    Screen? ScreenContaining(PointD p) => AllScreens().FirstOrDefault(s => Screens.Contains(s.Frame, p));

    Screen? NearestScreen(PointD p)
    {
        var all = AllScreens();
        if (all.FirstOrDefault(s => s.Handle == lockedDisplay) is { } mine) return mine;
        var hit = all.FirstOrDefault(s => Screens.Contains(s.Frame, p));
        if (hit != null) return hit;
        return all.MinBy(s => Math.Sqrt(Math.Pow(s.Frame.X + s.Frame.Width / 2 - p.X, 2) + Math.Pow(s.Frame.Y + s.Frame.Height / 2 - p.Y, 2)));
    }

    void PlaceInitially()
    {
        var all = AllScreens();
        var target = all.FirstOrDefault(s => s.Primary) ?? all.FirstOrDefault();
        // First run: bottom right like the phase-1 window (the Mac starts in the middle of the main screen).
        var home = all.FirstOrDefault(s => s.Handle == lockedDisplay);
        if (home != null) target = home;
        double px = target != null ? target.Visible.MaxX - PanelSize.Width - 24 : 400;
        if ((isPrimary ? settings.PosX : settings.PartnerPosX) is double sx && (isPrimary ? settings.PosY : settings.PartnerPosY) is double sy)
        {
            var s = ScreenContaining(new PointD(sx + PanelSize.Width / 2, sy + Feet.Y));
            if (s != null && (home == null || s.Handle == home.Handle)) { target = s; px = sx; }
        }
        screen = target;
        if (target == null) return;
        x = PetLogic.Clamp(px, Range(target));
        y = FloorY(target);
        mode = new Standing(clock() + 1, false);
    }

    void Save()
    {
        if (screen == null || coupleControlled || lockedDisplay != homeDisplay) return;   // never save a visit's position
        if (isPrimary) { settings.PosX = x; settings.PosY = FloorY(screen); }
        else { settings.PartnerPosX = x; settings.PartnerPosY = FloorY(screen); }
        settings.Save();
    }

    /// <summary>Monitors, work area (taskbar) or DPI changed.</summary>
    public void ScreensChanged()
    {
        if (mode is Dragging or Traveling) return;
        var mid = new PointD(x + PanelSize.Width / 2, y + Feet.Y);
        var s = NearestScreen(mid);
        if (s == null) return;
        screen = s;
        x = PetLogic.Clamp(x, Range(s));
        if (mode is not (Falling or Flying)) y = FloorY(s);
        if (mode is Walking) mode = new Standing(clock() + 0.5, false);
        if (mode is Leaping) mode = coupleControlled ? new Directed() : new Standing(clock() + 0.5, false);
        host.SetOrigin(x, y);
    }

    // MARK: Sleep / wake

    void FallAsleep()
    {
        mode = new SleepingMode();
        brain.Handle(new PetEvent.FellAsleep());
        Save();
        if (!syncSleeping) partner?.PartnerFellAsleep();
    }

    void Wake()
    {
        lastInteraction = clock();
        sleepDelay = PetLogic.SleepDelay(settings.SleepMinutes, random(), Prefs.Activity);
        mode = new Standing(lastInteraction + 0.8, false);
        brain.Handle(new PetEvent.WokeUp());
    }

    void Touch() => lastInteraction = clock();

    // MARK: Loop

    // PHASE 6 (GROOVE): a little more eager to move on while music plays (pauses 20 % shorter; off with the groove pref or Reduce motion).
    Mode Pause(double now) => coupleControlled ? new Directed() : new Standing(now + PetLogic.PauseDuration(random(), Prefs.Activity) * GrooveRoam.PauseFactor(Phase6.Grooving, Prefs.ReduceMotion), false);

    /// <summary>Loop rate: 60 Hz dragged / falling / flying, 10 Hz asleep, 30 Hz otherwise.</summary>
    public double WantedInterval => mode switch
    {
        Dragging or Falling or Flying => 1.0 / 60,
        SleepingMode => 1.0 / 10,
        _ => 1.0 / 30,
    };

    /// <summary>One frame of the pet loop. Returns dt (seconds) for the brain.</summary>
    public double Tick()
    {
        double now = clock();
        double dt = Math.Min(0.05, now - lastTick);
        lastTick = now;
        var mouse = host.Mouse;
        screen ??= NearestScreen(new PointD(x, y));
        if (screen is not Screen scr) return dt;
        RunDeferred(now);

        UpdateClickThrough(mouse);

        // Cursor: distance to the body, offset from the head, activity near the pet.
        var br = PetGeometry.WindowBodyRect;
        double bcx = x + br.MidX, bcy = y + br.MidY;
        double dist = Math.Sqrt((mouse.X - bcx) * (mouse.X - bcx) + (mouse.Y - bcy) * (mouse.Y - bcy));
        double moved = Math.Sqrt((mouse.X - lastMouse.X) * (mouse.X - lastMouse.X) + (mouse.Y - lastMouse.Y) * (mouse.Y - lastMouse.Y));
        lastMouse = mouse;
        if (PetLogic.IsCursorActive(dist, moved, Sc))
        {
            lastInteraction = now;
            if (isPrimary)
            {
                if (now - lastCursorActive > 900 && !coupleControlled) CoupleEvents?.Invoke(CoupleTrigger.UserReturned);
                lastCursorActive = now;
            }
        }
        bool near = PetLogic.NoticesCursor(dist, Sc);
        var head = PetGeometry.WindowHead;

        var m = new PetMotion { Direction = motion.Direction };
        m.CursorOffset = new VectorD((mouse.X - (x + head.X)) / Sc, (mouse.Y - (y + head.Y)) / Sc);
        // Stand still while the agent card or the chat card is open (a card that walks away can't be clicked).
        bool cardOpen = CoupleCardOpen;   // PHASE 4: chat card (the cards belong to the primary pet)
        bool still = brain.WantsToStayStill || cardOpen;
        brain.IdleReactionsBlocked = cardOpen;
        double floor = FloorY(scr);

        switch (mode)
        {
            case SleepingMode:
                m.Sleeping = true;
                break;

            case Directed:
                y = floor;
                m.Direction = faceDir;
                break;

            case DirectedSit:
                y = floor;
                m.Sitting = true;
                m.Direction = faceDir;
                break;

            case DirectedWalk dw:
            {
                y = floor + (coupleBounce ? Math.Abs(Math.Sin(now * 9)) * 7 * Sc : 0);
                double dir = PetLogic.Direction(x, dw.Target, m.Direction);
                var r = PetLogic.StepToward(x, dw.Target, dw.Speed, dt);
                x = r.X;
                m.Walking = true;
                m.Direction = faceDir = dir;
                m.Speed = dw.Speed / Sc;
                if (r.Arrived)
                {
                    m.Walking = false; m.Speed = 0;
                    y = floor;
                    coupleBounce = false;
                    mode = new Directed();
                }
                break;
            }

            case Leaping l:
            {
                double p = Math.Min(1, (now - l.Start) / CouplePassing.LeapDuration);
                x = l.From + (l.To - l.From) * p;
                y = floor + PetGeometry.WindowBodyRect.H * 1.15 * 4 * p * (1 - p);
                m.Airborne = true;
                m.Hop = p;
                m.Direction = l.To >= l.From ? 1 : -1;
                if (p >= 1)
                {
                    y = floor; m.Airborne = false; m.Hop = null;
                    mode = l.Directed && coupleControlled ? new DirectedWalk(l.Target, l.Speed)
                         : coupleControlled ? new Directed()
                         : l.Directed ? Pause(now) : new Walking(l.Target, l.Speed);
                }
                break;
            }

            case Dragging:
                m.Dragging = true;
                RecordSample(mouse);
                MoveDragged(mouse);
                var dv = PetLogic.ReleaseVelocity(dragSamples, now);
                m.DragVelocity = new VectorD(dv.Dx / Sc, dv.Dy / Sc);
                m.HeightAboveFloor = Math.Max(0, y - floor) / Sc;
                break;

            case Falling fa:
            {
                var r = PetLogic.FallStep(y, fa.V, floor, dt, brain.FallSpeedLimit is double lim ? lim * Sc : null, Sc);
                y = r.Y;
                m.Airborne = true;
                if (r.LandedSpeed is double speed)
                {
                    m.Airborne = false;
                    mode = Pause(now);
                    brain.Handle(new PetEvent.Landed(speed / Sc));
                    Save();
                }
                else mode = new Falling(r.V);
                break;
            }

            case Flying fl:
            {
                var fs = fl.Fs;
                var events = PetFlight.Step(ref fs, Bounds(scr), dt);
                x = fs.X; y = fs.Y;
                m.Airborne = fs.CurrentPhase.Kind != FlightState.PhaseKind.Settled;
                m.FlightVelocity = new VectorD(fs.Vx / Sc, fs.Vy / Sc);
                m.Spin = fs.Spin;
                m.HeightAboveFloor = Math.Max(0, y - floor) / Sc;
                if (fs.CurrentPhase.Kind is FlightState.PhaseKind.StuckWall or FlightState.PhaseKind.StuckCeiling) m.Stuck = true;
                foreach (var e in events)
                {
                    switch (e.Kind)
                    {
                        case FlightEventKind.Bounce: brain.Handle(new PetEvent.Bounced(e.Speed, e.Normal)); break;
                        case FlightEventKind.WallSplat: brain.Handle(new PetEvent.WallSplat(e.Side)); break;
                        case FlightEventKind.CeilingBonk: brain.Handle(new PetEvent.CeilingBonk()); break;
                        case FlightEventKind.Settled:
                            m.Airborne = false; m.FlightVelocity = VectorD.Zero; m.Spin = 0;
                            brain.Handle(new PetEvent.Settled());
                            break;
                    }
                }
                if (fs.CurrentPhase.Kind == FlightState.PhaseKind.Settled) { mode = Pause(now); Save(); }
                else mode = new Flying(fs);
                break;
            }

            case Standing st:
                y = floor;
                m.LookingAround = st.Looking || near;
                if (PetLogic.ShouldSleep(now - lastInteraction, sleepDelay, dist, Sc))
                {
                    FallAsleep();
                    m.Sleeping = true;
                    m.LookingAround = false;
                }
                else if (now >= st.Until && !near && !still) StartNext(now, scr);
                break;

            case Sitting si:
            {
                y = floor;
                bool wakeUp = near || still;
                m.Sitting = !wakeUp;
                m.LookingAround = near;
                if (PetLogic.ShouldSleep(now - lastInteraction, sleepDelay, dist, Sc))
                {
                    FallAsleep();
                    m.Sleeping = true; m.Sitting = false; m.LookingAround = false;
                }
                else if (now >= si.Until && !near && !still) StartNext(now, scr);
                break;
            }

            case Walking w:
                y = floor;
                if (near || still)
                {
                    mode = Pause(now);
                    m.LookingAround = near;
                    Save();
                }
                else
                {
                    double dir = PetLogic.Direction(x, w.Target, m.Direction);
                    var r = PetLogic.StepToward(x, w.Target, w.Speed, dt);
                    x = r.X;
                    m.Walking = true;
                    m.Direction = dir;
                    m.Speed = w.Speed / Sc;
                    if (r.Arrived)
                    {
                        m.Walking = false; m.Speed = 0;
                        mode = Pause(now);
                        Save();
                    }
                }
                break;

            case Hopping h:
            {
                double p = (now - h.Start) / PetLogic.HopDuration;
                m.Airborne = true;
                m.Hop = Math.Min(p, 1);
                y = floor + PetLogic.HopOffset(p, Sc);
                if (p >= 1)
                {
                    y = floor; m.Airborne = false; m.Hop = null;
                    mode = Pause(now);
                }
                break;
            }

            case Traveling tr:
            {
                double t = (now - tr.Start) / PetLogic.TravelDuration;
                double e = PetLogic.EaseInOut(t);
                double vx = tr.To.X - tr.From.X;
                x = tr.From.X + vx * e;
                y = tr.From.Y + (tr.To.Y - tr.From.Y) * e;
                m.Walking = true;
                if (vx != 0) m.Direction = vx > 0 ? 1 : -1;
                m.Speed = Math.Abs(vx) / PetLogic.TravelDuration / Sc;
                if (t >= 1)
                {
                    x = tr.To.X; y = tr.To.Y; screen = tr.Dest;
                    m.Walking = false; m.Speed = 0;
                    mode = Pause(now);
                    Save();
                }
                break;
            }
        }

        PassPartner(now);
        host.SetOrigin(x, y);
        motion = m;
        return dt;
    }

    void StartNext(double now, Screen scr)
    {
        var all = AllScreens();
        var plan = PetLogic.Plan(x, Range(scr), RoamingEnabled, lockedDisplay == null && all.Count > 1, Prefs.Activity, Prefs.WalkFactor, Sc, random);
        switch (plan.Activity)
        {
            case PetActivity.Walk: mode = new Walking(plan.TargetX, plan.Speed * Sc); break;
            case PetActivity.LookAround: mode = new Standing(now + plan.Duration, true); break;
            case PetActivity.Rest: mode = new Sitting(now + plan.Duration); break;
            case PetActivity.Hop:
                mode = new Hopping(now);
                brain.Handle(new PetEvent.HopStart());
                break;
            case PetActivity.Travel:
            {
                var others = all.Where(s => s.Handle != scr.Handle).ToList();
                if (others.Count == 0) { mode = new Standing(now + 2, true); return; }
                var dest = others[Random.Shared.Next(others.Count)];
                var r = Range(dest);
                double tx = r.LowerBound + (0.15 + random() * 0.7) * (r.UpperBound - r.LowerBound);
                mode = new Traveling(now, new PointD(x, y), new PointD(tx, FloorY(dest)), dest);
                break;
            }
        }
    }

    /// <summary>Click-through except over the body (Mac: PetController.tick). Also called by the host on every mouse
    /// move over the window and at a high rate while the window catches clicks, so a click right after the cursor
    /// leaves the body still reaches the window behind.</summary>
    public void UpdateClickThrough(PointD? at = null)
    {
        var mouse = at ?? host.Mouse;
        bool over = IsOnBody(mouse);
        bool dropping = isPrimary && FileDrop.Armed && InDropArea(mouse);   // PHASE 4: a file drag over Pengu keeps the drop area live
        host.SetIgnoreMouse(!(over || mode is Dragging || pressing || dropping));
    }

    // PHASE 4 (file drop, FileDrop.cs). Mac: FileDropController arms within the pet window frame + 12 pt.
    /// <summary>True when the cursor is over the pet's own rectangle grown by <see cref="FileDrop.ArmMargin"/> points.</summary>
    public bool InDropArea(PointD? at = null)
    {
        if (!IsRunning) return false;
        var m = at ?? host.Mouse;
        var size = PetGeometry.WindowSize;
        double lx = m.X - x, ly = m.Y - y, g = FileDrop.ArmMargin;
        return lx >= -g && lx <= size.X + g && ly >= -g && ly <= size.Y + g;
    }

    /// <summary>The pet's own rectangle on screen in pixels (left, top, width, height), for the drop outline.</summary>
    public (int Left, int Top, int Width, int Height) PixelRect()
    {
        double s = host.DpiScale;
        var size = PetGeometry.WindowSize;
        return ((int)Math.Round(x * s), (int)Math.Round(-(y + size.Y) * s), (int)Math.Round(size.X * s), (int)Math.Round(size.Y * s));
    }

    // MARK: Mouse (drag / poke). The host forwards window mouse messages; positions come from host.Mouse.

    public void LeftDown()
    {
        if (!IsRunning) return;
        var m = host.Mouse;
        if (IsOnBody(m))
        {
            pressing = true;
            pressPoint = m;
        }
    }

    public void MouseMoved()
    {
        if (!pressing || !IsRunning) return;
        var m = host.Mouse;
        if (mode is Dragging) { RecordSample(m); MoveDragged(m); }
        else if (Math.Sqrt((m.X - pressPoint.X) * (m.X - pressPoint.X) + (m.Y - pressPoint.Y) * (m.Y - pressPoint.Y)) >= PetLogic.DragThreshold)
            BeginDrag(m);
    }

    public void LeftUp()
    {
        if (mode is Dragging) EndDrag();
        else if (pressing) Poke();
        pressing = false;
    }

    /// <summary>Right-click on the body. Mac: toggles the agent card (phase 3). Returns true when it was on the body.</summary>
    public bool RightDown()
    {
        var m = host.Mouse;
        if (!IsOnBody(m)) return false;
        Touch();
        return isPrimary;   // the agent card belongs to the primary pet
    }

    void Poke()
    {
        bool wasAsleep = IsSleeping;
        Touch();
        if (wasAsleep) Wake();
        brain.Handle(new PetEvent.Poke());
        // Like Coucou / the Mac: a click on the pet opens / closes the agent card (the poke reaction still plays).
        PokeCouple();
        if (isPrimary) PanelHost.Run(AgentCard.Toggle);
        // PHASE 5+: RecapCardController.petInteracted()
    }

    void BeginDrag(PointD m)
    {
        bool wasAsleep = IsSleeping;
        Touch();
        if (wasAsleep) Wake();
        grab = new VectorD(pressPoint.X - x, pressPoint.Y - y);
        mode = new Dragging();
        dragSamples.Clear();
        RecordSample(pressPoint);
        brain.Handle(new PetEvent.PickedUp());
        MoveDragged(m);
    }

    void MoveDragged(PointD m)
    {
        var s = NearestScreen(m);
        if (s == null) return;
        screen = s;
        var o = PetLogic.ClampDragOrigin(new PointD(m.X - grab.Dx, m.Y - grab.Dy), PanelSize, s.Visible, PetLogic.DragMargin, FloorY(s));
        x = o.X; y = o.Y;
        host.SetOrigin(x, y);
    }

    void EndDrag()
    {
        Touch();
        RecordSample(host.Mouse);
        double now = clock();
        var vel = PetLogic.ReleaseVelocity(dragSamples, now);
        dragSamples.Clear();
        double speed = Math.Sqrt(vel.Dx * vel.Dx + vel.Dy * vel.Dy) / Sc;
        if (screen is not Screen s) { brain.Handle(new PetEvent.Dropped(0, 0)); mode = Pause(now); return; }
        double height = Math.Max(0, y - FloorY(s)) / Sc;
        if (PetLogic.ClassifyRelease(speed) != PetLogic.ReleaseKind.Drop)
        {
            brain.Handle(new PetEvent.Thrown(new VectorD(vel.Dx / Sc, vel.Dy / Sc)));
            mode = new Flying(new FlightState(x, y, vel, Bounds(s), Sc));
        }
        else
        {
            brain.Handle(new PetEvent.Dropped(height, speed));
            if (y > FloorY(s) + 1) mode = new Falling(0);
            else { y = FloorY(s); mode = Pause(now); }
        }
        Save();
    }
}
