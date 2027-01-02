using Pengu.Core;
using Pengu.Core.Reactions;

namespace Pengu.Pet;

/// <summary>
/// Couple mode (Swift PetController: the couple / companion parts). The primary pet forwards what happens to both
/// (visibility, sleep, agents, prefs) to its companion; the CoupleDirector steers each through <see cref="ICouplePet"/>.
/// With couple mode off there is no partner, no role and no locked display: nothing here does anything.
/// </summary>
public sealed partial class PetController : ICouplePet
{
    readonly bool isPrimary;
    PetController? partner;
    nint? lockedDisplay, homeDisplay;
    bool coupleControlled, coupleBounce, syncSleeping;
    double faceDir = 1;
    double lastCursorActive;
    double attentionAt = double.PositiveInfinity, winkAt = double.PositiveInfinity, followSleepAt = double.PositiveInfinity;
    SessionPhase attentionPhase;
    readonly PokeTracker pokes = new();

    PetController? Companion => isPrimary ? partner : null;

    /// <summary>Reactions to the user for the couple director (set by the host).</summary>
    public Action<CoupleTrigger>? CoupleEvents { get; set; }
    /// <summary>Hit rects of this pet's worn head item; null = the wardrobe's (PetGeometry.SetHeadgear).</summary>
    public IReadOnlyList<PetGeometry.MacRect>? Headgear { get; set; }

    public CoupleRole? CoupleRole { get; private set; }
    public CoupleSettings CoupleSettings => settings.Couple;
    public bool CoupleCardOpen => isPrimary && (AgentCard.IsShown || ChatCard.IsShown);
    public double CoupleWalkSpeed => 48 * Sc;
    public double CoupleCurrentX => x;
    public bool? CoupleFrontRequest => coupleControlled ? brain.FrontRequest : null;
    /// <summary>The display this pet is on, and the one it lives on while coupled.</summary>
    internal nint? CurrentDisplay => screen?.Handle;
    internal nint? HomeDisplay => homeDisplay;
    internal bool IsFlying => mode is Flying;

    bool IsOnBody(PointD mouse) =>
        PetGeometry.IsOverWindowBodyAt(PetGeometry.Scale, (float)(mouse.X - x), (float)(mouse.Y - y), Headgear);

    // ---- pairing (host) ----

    internal void Pair(PetController? other, CoupleRole? role)
    {
        partner = other;
        CoupleRole = role;
        if (other == null) { followSleepAt = winkAt = attentionAt = double.PositiveInfinity; }
    }

    /// <summary>Couple mode off: free to roam all displays again.</summary>
    internal void Unpair()
    {
        Pair(null, null);
        if (coupleControlled) CoupleEnd();
        lockedDisplay = homeDisplay = null;
    }

    /// <summary>Locks the pet to its home display (before <see cref="Start"/>, or moving it there at once).</summary>
    internal void LiveOn(nint display, bool started)
    {
        homeDisplay = lockedDisplay = display;
        if (started && (screen?.Handle != display || mode is Traveling)) CoupleSnapHome();
    }

    /// <summary>A new companion starts hidden / suspended when the primary is.</summary>
    internal void CopyRunState(PetController from) { screenOff = from.screenOff; locked = from.locked; fullscreen = from.fullscreen; }

    /// <summary>Moves aside when it would start on top of the other penguin (one display).</summary>
    internal void StandApart(PetController other)
    {
        if (screen is not Screen s || Math.Abs(x - other.x) >= PanelSize.Width) return;
        var r = Range(s);
        double right = other.x + PanelSize.Width * 1.5;
        x = right <= r.UpperBound ? right : PetLogic.Clamp(other.x - PanelSize.Width * 1.5, r);
        host.SetOrigin(x, y);
    }

    // ---- what the two notice about each other ----

    void DelayAttention(SessionPhase phase)
    {
        if (!IsRunning) return;   // hidden pets are not ticked: it would react late, when shown again
        attentionPhase = phase;
        attentionAt = clock() + 0.35 + random() * 0.45;
    }

    void PokeCouple()
    {
        if (partner == null) return;
        partner.PartnerPoked();
        if (CoupleRole is not { } role || coupleControlled) return;
        int count = pokes.Record(clock());
        if (role == Pengu.Core.CoupleRole.Her) CoupleEvents?.Invoke(CoupleTrigger.PokeHer);
        else if (PokeTracker.IsMany(count)) { pokes.Reset(); CoupleEvents?.Invoke(CoupleTrigger.ManyPokesHim); }
        else CoupleEvents?.Invoke(CoupleTrigger.PokeHim);
    }

    /// <summary>The partner was poked: sometimes glances over with a wink.</summary>
    void PartnerPoked()
    {
        if (!coupleControlled && random() < 0.4 && mode is Standing or Sitting or Walking) winkAt = clock() + 0.4;
    }

    /// <summary>The partner went to sleep: yawn, and nod off a few seconds later if nothing is going on.</summary>
    void PartnerFellAsleep()
    {
        if (coupleControlled || IsSleeping) return;
        var plan = CoupleReactionLogic.Plan(CoupleTrigger.PartnerFellAsleep, together: false, random());
        CoupleReact(plan.HimClips);
        followSleepAt = clock() + (plan.SleepFollowDelay ?? 6);
    }

    void RunDeferred(double now)
    {
        if (now >= attentionAt) { attentionAt = double.PositiveInfinity; AgentAttention(attentionPhase); }
        if (now >= winkAt) { winkAt = double.PositiveInfinity; brain.Handle(new PetEvent.React("wink")); }
        if (now >= followSleepAt)
        {
            followSleepAt = double.PositiveInfinity;
            if (!coupleControlled && now - lastInteraction > 20 && mode is Standing or Sitting && screen is Screen s)
            {
                syncSleeping = true;
                y = FloorY(s);
                FallAsleep();
                syncSleeping = false;
            }
        }
    }

    /// <summary>Both on one display: a walker whose path leads past the other penguin jumps over it.</summary>
    void PassPartner(double now)
    {
        double target, speed;
        bool directed;
        switch (mode)
        {
            case Walking w: target = w.Target; speed = w.Speed; directed = false; break;
            case DirectedWalk d: target = d.Target; speed = d.Speed; directed = true; break;
            default: return;
        }
        if (partner is not { IsVisible: true } other || screen is not Screen scr || other.screen is not Screen theirs
            || scr.Handle != theirs.Handle || Math.Abs(other.y - y) >= PanelSize.Height * 0.25 || other.mode is Leaping) return;
        var (kind, landing) = CouplePassing.Decide(x, target, other.x, PanelSize.Width, Range(scr), directed);
        if (kind == PassKind.Leap)
        {
            mode = new Leaping(now, x, landing, target, speed, directed);
            CoupleOrder(other);
            brain.Handle(new PetEvent.React($"leap-{Random.Shared.Next(4)}"));
        }
        else if (kind == PassKind.Stop) mode = Pause(now);
    }

    // ---- ICouplePet: the director's hands ----

    public CoupleSnapshot? CoupleSnapshot
    {
        get
        {
            if (screen is not Screen s) return null;
            bool ready = false, interrupted = false, walking = false, traveling = false;
            switch (mode)
            {
                case Standing or Sitting or Hopping or Directed or DirectedSit: ready = true; break;
                case Walking or Leaping or DirectedWalk: ready = true; walking = true; break;
                case Traveling: traveling = true; break;
                default: interrupted = true; break;   // dragged, falling, flying, asleep
            }
            if (CoupleCardOpen || !IsRunning) { interrupted = true; ready = false; }
            if (brain.WantsToStayStill && !coupleControlled) ready = false;
            return new CoupleSnapshot(x, s.Handle, homeDisplay, Range(s), PanelSize.Width,
                                      ready, interrupted, walking, traveling, mode is Flying);
        }
    }

    /// <summary>The modes the director never overrides.</summary>
    bool Busy => mode is Dragging or Falling or Flying or SleepingMode or Traveling or Leaping;

    public void CoupleBegin()
    {
        coupleControlled = true;
        if (!Busy) mode = new Directed();
    }

    public void CoupleEnd()
    {
        if (!coupleControlled) return;
        coupleControlled = false;
        coupleBounce = false;
        double now = clock();
        if (mode is Directed or DirectedWalk or DirectedSit) mode = Pause(now);
        lastInteraction = now;
        Save();
    }

    public void CoupleWalk(double toX, double speedFactor = 1, bool bounce = false)
    {
        if (screen is not Screen s || Busy) return;
        coupleBounce = bounce;
        mode = new DirectedWalk(PetLogic.Clamp(toX, Range(s)), CoupleWalkSpeed * Math.Max(0.2, Math.Min(8, speedFactor)));
    }

    public void CoupleSit()
    {
        if (!Busy) mode = new DirectedSit();
        coupleBounce = false;
    }

    public void CoupleStop()
    {
        if (mode is DirectedWalk or DirectedSit) mode = new Directed();
        coupleBounce = false;
    }

    public void CoupleReact(IReadOnlyList<string> names)
    {
        if (coupleControlled || names.FirstOrDefault(n => ReactionCatalog.Shared.Named(n) != null) is not { } name) return;
        if (mode is Standing or Sitting or Walking) { Touch(); brain.Handle(new PetEvent.React(name)); }
    }

    public void CoupleTravel(CoupleDisplay dest, double toX)
    {
        // Held or thrown: the director sees "interrupted" on its next tick.
        if (mode is Dragging || AllScreens().FirstOrDefault(s => s.Handle == dest.Id) is not { } to) return;
        lockedDisplay = to.Handle;
        mode = new Traveling(clock(), new PointD(x, y), new PointD(PetLogic.Clamp(toX, Range(to)), FloorY(to)), to);
    }

    public void CoupleLaunch(double vx, double vy)
    {
        if (screen is not Screen s || mode is Dragging) return;
        mode = new Flying(new FlightState(x, y, new VectorD(vx * Sc, vy * Sc), Bounds(s), Sc));
    }

    public void CoupleOrder(ICouplePet above)
    {
        // "Put this pet's window directly above the other's" (the argument is the one underneath).
        if (above is PetController other && IsRunning && other.IsRunning) host.OrderAbove(other.host);
    }

    public void CoupleFace(double dir) { faceDir = dir >= 0 ? 1 : -1; Touch(); }

    public void CouplePlay(string clip) { Touch(); brain.Handle(new PetEvent.React(clip)); }

    public void CoupleSnapHome()
    {
        if (homeDisplay is not { } id || AllScreens().FirstOrDefault(s => s.Handle == id) is not { } s) return;
        lockedDisplay = id;
        screen = s;
        x = PetLogic.Clamp(x, Range(s));
        y = FloorY(s);
        if (mode is Traveling) mode = coupleControlled ? new Directed() : new Standing(clock() + 1, false);
        host.SetOrigin(x, y);
    }
}
