namespace Pengu.Core.Sound;

// Port of Sources/Pengu/Sound/SoundLogic.swift + SoundEvents.swift: which sound a moment maps to, per-sound cooldowns,
// and every gating rule (master switch, category switches, volume, output muted, sleeping, music playing, quiet hours),
// the footstep detector, the warm-engine policy and the player-voice picker. Pure: no audio, no clocks (time is passed in).
// Golden tests: windows/spec/golden/sounds.json (tests/Pengu.Tests/Golden/SoundsGoldenTests.cs).

public enum SoundCategory { Agent, Pet, Effects }

public enum SoundId { Chirp, Chime, Attention, Blip, Whoosh, Thud, Pop, Step }

public static class SoundIds
{
    public static readonly SoundId[] All = [SoundId.Chirp, SoundId.Chime, SoundId.Attention, SoundId.Blip, SoundId.Whoosh, SoundId.Thud, SoundId.Pop, SoundId.Step];

    /// <summary>Swift raw value ("chirp", ...).</summary>
    public static string RawName(this SoundId id) => id.ToString().ToLowerInvariant();

    public static SoundId? FromRaw(string s) => All.Cast<SoundId?>().FirstOrDefault(i => i!.Value.RawName() == s);

    public static string Title(this SoundCategory c) => c switch { SoundCategory.Agent => "Agent", SoundCategory.Pet => "Pet", _ => "Effects" };

    public static SoundCategory Category(this SoundId id) => id switch
    {
        SoundId.Chime or SoundId.Attention or SoundId.Blip => SoundCategory.Agent,
        SoundId.Chirp or SoundId.Pop or SoundId.Step => SoundCategory.Pet,
        _ => SoundCategory.Effects,
    };

    /// <summary>Minimum seconds between two plays of this sound.</summary>
    public static double Cooldown(this SoundId id) => id switch
    {
        SoundId.Chirp => 1.2,
        SoundId.Chime => 3.0,
        SoundId.Attention => 3.0,
        SoundId.Blip => 2.0,
        SoundId.Whoosh => 0.8,
        SoundId.Thud => 0.22,
        SoundId.Pop => 1.5,
        _ => 0.18,   // step: at most ~5 taps a second
    };

    /// <summary>Relative loudness before the master volume (everything is meant to be quiet; steps are tiny).</summary>
    public static double BaseGain(this SoundId id) => id switch
    {
        SoundId.Chirp => 0.8,
        SoundId.Chime => 0.75,
        SoundId.Attention => 0.7,
        SoundId.Blip => 0.7,
        SoundId.Whoosh => 0.6,
        SoundId.Thud => 0.9,
        SoundId.Pop => 0.75,
        _ => 0.35,
    };

    /// <summary>After the key sound played, these sounds are suppressed for the given seconds (Swift suppressedAfter).
    /// Note the Swift lookup is by the REQUESTED sound: requesting <c>pop</c> is suppressed while a chime played in the last 2.5 s.</summary>
    public static readonly IReadOnlyDictionary<SoundId, (SoundId Other, double Seconds)[]> SuppressedAfter = new Dictionary<SoundId, (SoundId, double)[]>
    {
        [SoundId.Pop] = [(SoundId.Chime, 2.5)],
        [SoundId.Blip] = [(SoundId.Attention, 2.0), (SoundId.Blip, 2.0)],
        [SoundId.Attention] = [(SoundId.Blip, 1.5)],
    };
}

/// <summary>A moment that may deserve a sound (Swift enum SoundCue).</summary>
public abstract record SoundCue
{
    SoundCue() { }
    public sealed record Poke : SoundCue;
    public sealed record Thrown(double Speed) : SoundCue;
    public sealed record Landed(double Speed) : SoundCue;
    public sealed record Bounced(double Speed) : SoundCue;
    public sealed record WallHit : SoundCue;
    public sealed record CeilingHit : SoundCue;
    public sealed record AgentNeedsYou : SoundCue;
    public sealed record AgentFinished : SoundCue;
    public sealed record AgentError : SoundCue;
    public sealed record Clip(string Name) : SoundCue;
    public sealed record Footstep : SoundCue;
}

public static class SoundMap
{
    public const double LandingMinSpeed = 150.0;
    public const double BounceMinSpeed = 120.0;

    /// <summary>The sound for a cue and a loudness multiplier (0...1), or null for silence.</summary>
    public static (SoundId Id, double Gain)? Sound(SoundCue cue) => cue switch
    {
        SoundCue.Poke => (SoundId.Chirp, 1),
        SoundCue.Thrown t => (SoundId.Whoosh, Clamp01(0.45 + t.Speed / 2400)),
        SoundCue.Landed l => l.Speed >= LandingMinSpeed ? (SoundId.Thud, Clamp01(0.35 + l.Speed / 1200)) : null,
        SoundCue.Bounced b => b.Speed >= BounceMinSpeed ? (SoundId.Thud, Clamp01(0.3 + b.Speed / 1200)) : null,
        SoundCue.WallHit or SoundCue.CeilingHit => (SoundId.Thud, 1),
        SoundCue.AgentNeedsYou => (SoundId.Attention, 1),
        SoundCue.AgentFinished => (SoundId.Chime, 1),
        SoundCue.AgentError => (SoundId.Blip, 1),
        SoundCue.Footstep => (SoundId.Step, 1),
        SoundCue.Clip c => c.Name switch
        {
            "love" => (SoundId.Chirp, 1),
            "celebrate" => (SoundId.Pop, 1),
            "surprised" => (SoundId.Blip, 0.8),
            _ => null,
        },
        _ => null,
    };

    public static double Clamp01(double v) => Math.Min(Math.Max(v, 0), 1);
}

/// <summary>Port of SoundEvents.swift: maps pet events onto sound cues.</summary>
public static class SoundEvents
{
    public static SoundCue? Cue(PetEvent e) => e switch
    {
        PetEvent.Poke => new SoundCue.Poke(),
        PetEvent.Thrown t => new SoundCue.Thrown(Math.Sqrt(t.Velocity.Dx * t.Velocity.Dx + t.Velocity.Dy * t.Velocity.Dy)),
        PetEvent.Bounced b => new SoundCue.Bounced(b.Speed),
        PetEvent.WallSplat => new SoundCue.WallHit(),
        PetEvent.CeilingBonk => new SoundCue.CeilingHit(),
        PetEvent.Landed l => new SoundCue.Landed(l.Speed),
        PetEvent.Agent a => a.Mood switch
        {
            AgentMood.NeedsYou => new SoundCue.AgentNeedsYou(),
            AgentMood.Finished => new SoundCue.AgentFinished(),
            AgentMood.Error => new SoundCue.AgentError(),
            _ => null,
        },
        // drag./throw./fall. previews have their own sounds from the events they replay.
        PetEvent.React r => new SoundCue.Clip(r.Name),
        _ => null,
    };
}

/// <summary>Quiet hours: a daily window in minutes since midnight; may wrap past midnight. start == end = never.</summary>
public readonly record struct QuietHours(bool Enabled = false, int StartMinute = 22 * 60, int EndMinute = 7 * 60)
{
    public QuietHours() : this(false, 22 * 60, 7 * 60) { }

    public bool Contains(int minuteOfDay)
    {
        int m = minuteOfDay;
        if (!Enabled || StartMinute == EndMinute) return false;
        return StartMinute < EndMinute ? (m >= StartMinute && m < EndMinute) : (m >= StartMinute || m < EndMinute);
    }
}

/// <summary>Sound preferences (Swift SoundPrefs; the Mac keeps them in UserDefaults pengu.pref.sound*).</summary>
public sealed record SoundPrefs
{
    public const double DefaultVolume = 0.35;
    public bool Enabled { get; init; } = true;
    public double Volume { get; init; } = DefaultVolume;
    public bool Agent { get; init; } = true;
    public bool Pet { get; init; } = true;
    public bool Effects { get; init; } = true;
    /// <summary>Footstep taps: off by default.</summary>
    public bool Steps { get; init; }
    public QuietHours Quiet { get; init; } = new();

    public bool CategoryOn(SoundCategory c) => c switch { SoundCategory.Agent => Agent, SoundCategory.Pet => Pet, _ => Effects };

    /// <summary>Swift SoundPrefs.load clamps: volume 0...1, quiet hours 0...23 (stored as hours, used as minutes).</summary>
    public static SoundPrefs FromStored(bool enabled, double volume, bool agent, bool pet, bool effects, bool steps,
                                        bool quiet, int quietStartHour, int quietEndHour) => new()
    {
        Enabled = enabled,
        Volume = Math.Min(Math.Max(double.IsFinite(volume) ? volume : DefaultVolume, 0), 1),
        Agent = agent, Pet = pet, Effects = effects, Steps = steps,
        Quiet = new QuietHours(quiet, Math.Min(Math.Max(quietStartHour, 0), 23) * 60, Math.Min(Math.Max(quietEndHour, 0), 23) * 60),
    };
}

/// <summary>What is going on around the sound (Swift SoundEnv; "macMuted" = the default output is muted or at zero).</summary>
public readonly record struct SoundEnv(bool OutputMuted = false, bool Sleeping = false, bool MusicPlaying = false, int MinuteOfDay = 12 * 60)
{
    public SoundEnv() : this(false, false, false, 12 * 60) { }
}

public enum SoundSkip { Off, Category, Steps, Muted, Sleeping, Music, QuietHours, Cooldown, Suppressed, SilentVolume }

/// <summary>Swift SoundDecision: play(gain) or skip(reason).</summary>
public readonly record struct SoundDecision(bool Play, double Gain, SoundSkip? Reason)
{
    public static SoundDecision Played(double gain) => new(true, gain, null);
    public static SoundDecision Skip(SoundSkip r) => new(false, 0, r);
}

/// <summary>Cooldown memory and the full gate. Time in seconds on any monotonic clock.</summary>
public sealed class SoundGate
{
    readonly Dictionary<SoundId, double> last = [];

    /// <summary>Decides and, when it says play, records the play time.</summary>
    public SoundDecision Request(SoundId id, double gain, double now, SoundPrefs prefs, SoundEnv env)
    {
        if (!prefs.Enabled) return SoundDecision.Skip(SoundSkip.Off);
        if (!prefs.CategoryOn(id.Category())) return SoundDecision.Skip(SoundSkip.Category);
        if (id == SoundId.Step && !prefs.Steps) return SoundDecision.Skip(SoundSkip.Steps);
        if (!(prefs.Volume > 0.001)) return SoundDecision.Skip(SoundSkip.SilentVolume);
        if (env.OutputMuted) return SoundDecision.Skip(SoundSkip.Muted);
        if (env.Sleeping) return SoundDecision.Skip(SoundSkip.Sleeping);
        if (env.MusicPlaying) return SoundDecision.Skip(SoundSkip.Music);
        if (prefs.Quiet.Contains(env.MinuteOfDay)) return SoundDecision.Skip(SoundSkip.QuietHours);
        if (last.TryGetValue(id, out double t) && now - t < id.Cooldown()) return SoundDecision.Skip(SoundSkip.Cooldown);
        if (SoundIds.SuppressedAfter.TryGetValue(id, out var list))
            foreach (var (other, secs) in list)
                if (last.TryGetValue(other, out double to) && now - to < secs) return SoundDecision.Skip(SoundSkip.Suppressed);
        last[id] = now;
        return SoundDecision.Played(SoundMap.Clamp01(prefs.Volume * id.BaseGain() * gain));
    }

    public void Reset() => last.Clear();
}

/// <summary>Detects foot landings from the walk step phase (an integer value is a landing).</summary>
public sealed class StepDetector
{
    int? lastIndex;

    /// <summary>True when a foot landed since the previous call while walking. Resets when not walking.</summary>
    public bool Update(double phase, bool walking)
    {
        if (!walking) { lastIndex = null; return false; }
        int i = (int)Math.Floor(phase);
        int? l = lastIndex;
        lastIndex = i;
        return l != null && i != l.Value;
    }
}

/// <summary>What decides whether the audio engine should be kept running (Swift WarmInputs).</summary>
public readonly record struct WarmInputs(bool SoundsOn = true, bool VolumeOn = true, bool OutputMuted = false, bool Sleeping = false,
                                         bool QuietHours = false, bool MusicPlaying = false)
{
    public WarmInputs() : this(true, true, false, false, false, false) { }
}

/// <summary>
/// The warm-engine state machine (pure; time passed in). The engine is kept running while Pengu is awake, sounds are usable
/// and something happened in the last <see cref="IdleTimeout"/> seconds; a failed start backs off <see cref="RetryBackoff"/> seconds.
/// </summary>
public sealed class SoundWarmPolicy
{
    public const double IdleTimeout = 90.0;
    public const double RetryBackoff = 5.0;
    /// <summary>Lead (seconds) for a sound scheduled right after an engine (re)start, so the attack is never clipped.</summary>
    public const double StartLead = 0.025;
    /// <summary>An engine younger than this counts as "just started" for the lead.</summary>
    public const double FreshWindow = 1.0;
    /// <summary>A panel Preview keeps the engine up this long regardless of the switches.</summary>
    public const double PreviewHold = 4.0;

    public double LastActivity { get; private set; } = double.NegativeInfinity;
    public double RetryAfter { get; private set; } = double.NegativeInfinity;
    public double ForcedUntil { get; private set; } = double.NegativeInfinity;

    public void NoteActivity(double now) => LastActivity = now;
    public void Force(double now) { LastActivity = now; ForcedUntil = now + PreviewHold; }
    public void StartFailed(double now) => RetryAfter = now + RetryBackoff;
    public void StartSucceeded() => RetryAfter = double.NegativeInfinity;
    public void Reset() { LastActivity = RetryAfter = ForcedUntil = double.NegativeInfinity; }

    public bool MayAttemptStart(double now) => now >= RetryAfter;

    public bool ShouldRun(double now, WarmInputs i)
    {
        if (now < ForcedUntil) return true;
        if (!i.SoundsOn || !i.VolumeOn || i.OutputMuted || i.Sleeping || i.QuietHours || i.MusicPlaying) return false;
        return now - LastActivity < IdleTimeout;
    }

    /// <summary>Seconds to delay a sound: a small lead while the engine is brand new, none once it has been running a while.</summary>
    public static double Lead(double? engineAge) => engineAge is not { } a ? StartLead : a < FreshWindow ? StartLead : 0;
}

/// <summary>
/// Which voice plays the next sound. A voice still playing would queue the new sound behind its own (late), so prefer a free
/// voice; with none free a footstep is dropped and anything else takes over the voice that ends first. Footsteps also leave
/// one free voice in reserve for real sounds.
/// </summary>
public static class NodePicker
{
    public readonly record struct Pick(int Index, bool Steal);

    public static Pick? Choose(IReadOnlyList<double> busyUntil, double now, bool isStep)
    {
        if (busyUntil.Count == 0) return null;
        var free = Enumerable.Range(0, busyUntil.Count).Where(i => busyUntil[i] <= now).ToList();
        if (isStep) return free.Count >= 2 ? new Pick(MinBy(free, busyUntil), false) : null;
        if (free.Count > 0) return new Pick(MinBy(free, busyUntil), false);
        return new Pick(MinBy(Enumerable.Range(0, busyUntil.Count).ToList(), busyUntil), true);
    }

    // Swift min(by:) returns the first minimal element.
    static int MinBy(List<int> idx, IReadOnlyList<double> v)
    {
        int best = idx[0];
        foreach (int i in idx) if (v[i] < v[best]) best = i;
        return best;
    }
}
