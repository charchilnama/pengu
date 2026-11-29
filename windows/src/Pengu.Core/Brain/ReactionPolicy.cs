namespace Pengu.Core;

// Port of Sources/Pengu/Brain/ReactionPolicy.swift: which clip (if any) Pengu plays for an agent / app moment.
// Pure logic: triggers + time + a snapshot of the pet's state in, an optional clip out.
// (The Swift NotificationCenter plumbing, `Notification.Name.penguReactionTrigger` / `post()`, is not ported.)

/// <summary>What kind of tool an agent started (only edits and shell runs make Pengu type).</summary>
public enum ToolKind { Edit, Run, Other }

/// <summary>An agent / app moment that may deserve a reaction.</summary>
public abstract record ReactionTrigger
{
    private ReactionTrigger() { }

    /// <summary>The user sent a prompt: the agent starts working.</summary>
    public sealed record TurnStarted : ReactionTrigger;
    /// <summary>The agent started a tool.</summary>
    public sealed record ToolStarted(ToolKind Kind) : ReactionTrigger;
    /// <summary>A permission or question is waiting for the user.</summary>
    public sealed record NeedsYou : ReactionTrigger;
    /// <summary>A turn finished successfully; Duration in seconds (null = unknown, treated as short).</summary>
    public sealed record TaskFinished(double? Duration) : ReactionTrigger;
    /// <summary>One tool call failed (not an interrupt).</summary>
    public sealed record ToolFailed : ReactionTrigger;
    /// <summary>The whole turn failed.</summary>
    public sealed record TaskFailed : ReactionTrigger;
    /// <summary>The user denied a permission.</summary>
    public sealed record Denied : ReactionTrigger;
    /// <summary>First interaction after Absence seconds without one (FromSleep: the pet just woke up).</summary>
    public sealed record Returned(double Absence, bool FromSleep) : ReactionTrigger;
}

/// <summary>A snapshot of the pet's state when the policy is asked (all plain values).</summary>
public sealed class ReactionContext
{
    public bool Busy;
    public bool CardWaiting;
    public bool Dragging;
    /// <summary>In the air (thrown, falling, hopping).</summary>
    public bool Flying;
    public bool Sleeping;
    public bool Walking;
    /// <summary>A fall / drag / throw scene owns the pet.</summary>
    public bool ScenePlaying;
    /// <summary>Any clip or built-in reaction is playing right now.</summary>
    public bool ReactionPlaying;
    /// <summary>Priority of what is playing (ReactionPolicy.ForeignPriority for clips the policy did not start).</summary>
    public int PlayingPriority;
    public bool ReduceMotion;
    public bool ReactToAgents = true;
    public bool IdleReactions = true;
    public bool IdleCalm;
    /// <summary>Local hour 0...23.</summary>
    public int Hour = 12;
    /// <summary>A random number 0..&lt;1.</summary>
    public double Roll = 0.5;
}

/// <summary>A clip to play now.</summary>
public readonly record struct ReactionPlay(string Clip, int Priority);

public sealed class ReactionPolicy
{
    // ---- tuning
    public static class Tuning
    {
        /// <summary>Minimum seconds between two automatic clips (attention is exempt).</summary>
        public const double GlobalGap = 6.0;
        /// <summary>Seconds without a tool before the pet looks like it is thinking.</summary>
        public const double ThinkingGap = 12.0;
        /// <summary>A silent agent for longer than this is probably stuck or gone: no more busy loops.</summary>
        public const double BusyStale = 600.0;
        public const double MinTask = 10.0, LongTask = 150.0;
        public const double FailureWindow = 120.0;
        public const int RepeatedFailures = 3;
        /// <summary>Absence that makes the next interaction a "welcome back".</summary>
        public const double LongAbsence = 30.0 * 60;
        public const int LateStart = 23, LateEnd = 5;
        public const double LateCheckEvery = 600.0, LateChance = 0.35;
        /// <summary>How long the waiting card keeps asking for attention again.</summary>
        public const double WaitingRepeat = 45.0;
        /// <summary>The waiting clip starts after the brain's own alert look (PenguinBrain.K.alertLook).</summary>
        public const double WaitingDelay = 1.3;
    }

    public const int AttentionPriority = 4, FinishPriority = 3, BusyPriority = 2, AmbientPriority = 1;
    public const int ForeignPriority = 99;

    /// <summary>Seconds before the same clip may be started again by the policy.</summary>
    public static readonly IReadOnlyDictionary<string, double> Cooldowns = new Dictionary<string, double>
    {
        ["waiting"] = 40, ["celebrate"] = 20, ["love"] = 60, ["wink"] = 60, ["surprised"] = 25, ["shiver"] = 60,
        ["typing"] = 25, ["thinking"] = 45, ["tired"] = 20 * 60, ["stretch"] = 10 * 60,
    };

    sealed record Pending(ReactionTrigger Trigger, double NotBefore, double Expires);

    List<Pending> pending = [];
    readonly Dictionary<string, double> lastPlayed = [];
    readonly List<double> failures = [];
    double nextLateCheck = double.NegativeInfinity;
    double nextWaitingRepeat = double.NegativeInfinity;

    public IReadOnlyDictionary<string, double> LastPlayed => lastPlayed;
    public double LastAny { get; private set; } = double.NegativeInfinity;
    /// <summary>Last tool / prompt time (anchor for the thinking gap); null = nothing yet.</summary>
    public double? LastActivity { get; private set; }

    // ---- input

    /// <summary>Records a trigger. Cheap and safe to call from anywhere; the clip is chosen later by <see cref="Tick"/>.</summary>
    public void Submit(ReactionTrigger trigger, double now)
    {
        switch (trigger)
        {
            case ReactionTrigger.TurnStarted:
                LastActivity = now;
                break;
            case ReactionTrigger.ToolStarted ts:
                LastActivity = now;
                if (ts.Kind != ToolKind.Other) pending.Add(new Pending(trigger, now, now + 4));
                break;
            case ReactionTrigger.NeedsYou:
                nextWaitingRepeat = now + Tuning.WaitingRepeat;
                pending.Add(new Pending(trigger, now + Tuning.WaitingDelay, now + 12));
                break;
            case ReactionTrigger.TaskFinished:
                pending.Add(new Pending(trigger, now + 0.4, now + 15));
                break;
            case ReactionTrigger.ToolFailed:
                NoteFailure(now);
                pending.Add(new Pending(trigger, now, now + 4));
                break;
            case ReactionTrigger.TaskFailed:
            case ReactionTrigger.Denied:
                NoteFailure(now);
                pending.Add(new Pending(trigger, now, now + 15));
                break;
            case ReactionTrigger.Returned:
                pending.Add(new Pending(trigger, now + 0.5, now + 8));
                break;
        }
    }

    /// <summary>The brain started a clip that the policy did not choose (idle scheduler): counts for the global gap.</summary>
    public void NotePlayed(string clip, double now)
    {
        lastPlayed[clip] = now;
        LastAny = now;
    }

    /// <summary>True when an idle (random) clip may start: respects the global gap.</summary>
    public bool GlobalGapOK(double now) => now - LastAny >= Tuning.GlobalGap;

    // ---- decision

    /// <summary>Call every frame (cheap). Returns the clip to start now, or null.</summary>
    public ReactionPlay? Tick(double now, ReactionContext ctx)
    {
        pending.RemoveAll(p => p.Expires <= now);
        failures.RemoveAll(f => now - f > Tuning.FailureWindow);

        // Hard blocks: never interrupt a scene, a drag, a flight or sleep. Triggers wait (they expire).
        if (ctx.ScenePlaying || ctx.Dragging || ctx.Flying || ctx.Sleeping) return null;

        // Pending triggers, highest priority first, oldest first (stable by index).
        var ordered = pending.Select((item, offset) => (offset, item))
            .OrderByDescending(e => PriorityOf(e.item.Trigger)).ThenBy(e => e.offset).ToList();
        var drop = new HashSet<int>();
        ReactionPlay? chosen = null;
        foreach (var (index, item) in ordered)
        {
            if (item.NotBefore > now) continue;
            if (Resolve(item.Trigger, ctx) is not { } want) { drop.Add(index); continue; }
            if (!CooledDown(want.Clip, now, lastPlayed)) { drop.Add(index); continue; }
            // Something is playing: only a higher priority may cut it, and busy loops never cut anything. Else keep waiting.
            if (ctx.ReactionPlaying && (want.Priority <= ctx.PlayingPriority || want.Priority <= BusyPriority)) continue;
            if (want.Priority < AttentionPriority && now - LastAny < Tuning.GlobalGap) continue;
            if (want.Priority <= BusyPriority && ctx.Walking) continue;
            chosen = want;
            drop.Add(index);
            break;
        }
        if (drop.Count > 0)
            pending = pending.Where((_, i) => !drop.Contains(i)).ToList();
        if (chosen is { } c) return Start(c, now);

        // Rules driven by state rather than by a trigger.
        if (ctx.ReactionPlaying) return null;
        bool gapOK = GlobalGapOK(now);

        // The card has been waiting for a long time: a gentle reminder.
        if (ctx.CardWaiting && ctx.ReactToAgents && now >= nextWaitingRepeat)
        {
            nextWaitingRepeat = now + Tuning.WaitingRepeat;
            if (CooledDown("waiting", now, lastPlayed)) return Start(new ReactionPlay("waiting", AttentionPriority), now);
        }
        // Busy but the agent has been quiet for a while: thinking.
        if (ctx.Busy && ctx.ReactToAgents && !ctx.ReduceMotion && !ctx.Walking && gapOK && LastActivity is { } a
            && now - a >= Tuning.ThinkingGap && now - a < Tuning.BusyStale && CooledDown("thinking", now, lastPlayed))
            return Start(new ReactionPlay("thinking", BusyPriority), now);
        // Late night, nothing going on: now and then a tired look.
        if (ctx.IdleCalm && ctx.IdleReactions && !ctx.ReduceMotion && !ctx.Busy && !ctx.CardWaiting && gapOK
            && IsLateNight(ctx.Hour) && now >= nextLateCheck)
        {
            nextLateCheck = now + Tuning.LateCheckEvery;
            if (ctx.Roll < Tuning.LateChance && CooledDown("tired", now, lastPlayed))
                return Start(new ReactionPlay("tired", AmbientPriority), now);
        }
        return null;
    }

    /// <summary>True when a busy loop (typing / thinking) is playing but the agent stopped being busy: the brain stops it.</summary>
    public static bool ShouldStopBusyLoop(string? playing, ReactionContext ctx)
    {
        if (playing is not ("typing" or "thinking")) return false;
        return !ctx.Busy;
    }

    // ---- helpers

    ReactionPlay Start(ReactionPlay p, double now)
    {
        lastPlayed[p.Clip] = now;
        LastAny = now;
        return p;
    }

    void NoteFailure(double now) => failures.Add(now);

    public static int PriorityOf(ReactionTrigger t) => t switch
    {
        ReactionTrigger.NeedsYou => AttentionPriority,
        ReactionTrigger.TaskFinished or ReactionTrigger.TaskFailed or ReactionTrigger.Denied or ReactionTrigger.ToolFailed => FinishPriority,
        ReactionTrigger.ToolStarted => BusyPriority,
        _ => AmbientPriority,   // turnStarted, returned
    };

    public static bool CooledDown(string clip, double now, IReadOnlyDictionary<string, double> last)
    {
        if (!last.TryGetValue(clip, out var t)) return true;
        return now - t >= (Cooldowns.TryGetValue(clip, out var cd) ? cd : 0);
    }

    public static bool IsLateNight(int hour) => hour >= Tuning.LateStart || hour < Tuning.LateEnd;

    /// <summary>Which clip a trigger wants right now (null = drop the trigger: gated off, or not worth a reaction).</summary>
    ReactionPlay? Resolve(ReactionTrigger t, ReactionContext ctx)
    {
        bool agents = ctx.ReactToAgents;
        switch (t)
        {
            case ReactionTrigger.TurnStarted:
                return null;
            case ReactionTrigger.ToolStarted:
                if (!(agents && !ctx.ReduceMotion && ctx.Busy)) return null;
                return new ReactionPlay("typing", BusyPriority);
            case ReactionTrigger.NeedsYou:
                // A functional alert: stays on with Reduce motion (the clip is small), off with the agent toggle.
                if (!(agents && ctx.CardWaiting)) return null;
                return new ReactionPlay("waiting", AttentionPriority);
            case ReactionTrigger.TaskFinished tf:
                if (!agents || ctx.ReduceMotion || tf.Duration is not { } d || d < Tuning.MinTask) return null;
                if (d >= Tuning.LongTask) return new ReactionPlay("celebrate", FinishPriority);
                // Small thanks: whichever of love / wink was played less recently.
                double love = lastPlayed.TryGetValue("love", out var l) ? l : double.NegativeInfinity;
                double wink = lastPlayed.TryGetValue("wink", out var w) ? w : double.NegativeInfinity;
                return new ReactionPlay(love <= wink ? "love" : "wink", FinishPriority);
            case ReactionTrigger.ToolFailed:
            case ReactionTrigger.TaskFailed:
            case ReactionTrigger.Denied:
                if (!(agents && !ctx.ReduceMotion)) return null;
                bool repeated = failures.Count >= Tuning.RepeatedFailures;
                return new ReactionPlay(repeated ? "shiver" : "surprised", FinishPriority);
            case ReactionTrigger.Returned r:
                if (!(ctx.IdleReactions && !ctx.ReduceMotion && r.Absence >= Tuning.LongAbsence)) return null;
                return new ReactionPlay(r.FromSleep ? "stretch" : "wink", AmbientPriority);
        }
        return null;
    }
}
