using Pengu.Core;
using Pengu.Core.Sound;
using Pengu.Platform.Audio;

namespace Pengu.Pet;

/// <summary>
/// Port of Sources/Pengu/Sound/SoundCenter.swift (pet thread only). The one place Pengu's sound effects are played from:
/// the brain calls <see cref="Observe"/>, <see cref="ClipStarted"/> and <see cref="WalkFrame"/>; the panel calls
/// <see cref="Preview"/>. The rules are in Pengu.Core/Sound (gate, warm policy, voice picker). Playback goes through
/// <see cref="SoundOutput"/> (WASAPI), kept warm like the Mac's AVAudioEngine: started on the first pet event (or a
/// Preview), running while Pengu is awake, sounds are on and the output is not muted, stopped after 90 s without activity,
/// rebuilt on an output-device change. A sound right after a (re)start gets a 25 ms lead.
/// </summary>
internal sealed class SoundCenter : IBrainSound
{
    readonly SoundGate gate = new();
    readonly StepDetector steps = new();
    readonly SoundWarmPolicy policy = new();
    readonly Dictionary<SoundId, float[]> buffers = [];
    readonly double[] busy = new double[SoundOutput.VoiceCount];
    readonly List<(double At, SoundId Id, double Gain)> scheduled = [];
    readonly Func<SoundPrefs> prefs;
    readonly Func<bool> sleeping, musicPlaying;
    SoundOutput? output;
    double? engineStartedAt;
    double lastWarmCheck = double.NegativeInfinity, nextTick;
    bool ticking;

    static double Clock() => LoopbackCapture.Now;

    public SoundCenter(Func<SoundPrefs> prefs, Func<bool> sleeping, Func<bool> musicPlaying)
    {
        this.prefs = prefs; this.sleeping = sleeping; this.musicPlaying = musicPlaying;
    }

    /// <summary>For the panel's diagnostics line.</summary>
    public bool EngineRunning => output?.IsRunning == true;

    // ---- hooks ----

    public void Observe(PetEvent e)
    {
        policy.NoteActivity(Clock());
        WarmUpIfNeeded();
        if (SoundEvents.Cue(e) is { } cue) Play(cue);
    }

    public void ClipStarted(string name) => Play(new SoundCue.Clip(name));

    public void WalkFrame(double stepPhase, bool walking)
    {
        if (walking) policy.NoteActivity(Clock());   // walking is activity (keeps a running engine warm; never starts one)
        bool landed = steps.Update(stepPhase, walking);
        if (landed && prefs().Steps) Play(new SoundCue.Footstep());
    }

    public void Play(SoundCue cue)
    {
        if (SoundMap.Sound(cue) is not { } s) return;
        var d = gate.Request(s.Id, s.Gain, Clock(), prefs(), Environment());
        if (d.Play) Start(s.Id, d.Gain);
    }

    /// <summary>Panel "Preview": plays regardless of switches, cooldowns, sleep, music and quiet hours (volume still applies).</summary>
    public void Preview(SoundCategory category)
    {
        (SoundId, double)[] seq = category switch
        {
            SoundCategory.Agent => [(SoundId.Chime, 0), (SoundId.Attention, 1.1), (SoundId.Blip, 1.9)],
            SoundCategory.Pet => [(SoundId.Chirp, 0), (SoundId.Pop, 0.7)],
            _ => [(SoundId.Whoosh, 0), (SoundId.Thud, 0.55)],
        };
        double vol = prefs().Volume, now = Clock();
        policy.Force(now);
        EnsureEngine();
        foreach (var (id, delay) in seq)
        {
            double g = SoundMap.Clamp01(vol * id.BaseGain());
            if (delay == 0) Start(id, g); else scheduled.Add((now + delay, id, g));
        }
    }

    /// <summary>Pet thread, every loop turn: delayed preview sounds, and every 2 s the warm-engine maintenance.</summary>
    public void Tick()
    {
        double now = Clock();
        for (int i = scheduled.Count - 1; i >= 0; i--)
        {
            if (scheduled[i].At > now) continue;
            var (_, id, g) = scheduled[i];
            scheduled.RemoveAt(i);
            policy.Force(now);
            Start(id, g);
        }
        if (output?.DeviceChanged == true) { ConfigurationChanged(); return; }
        if (output is { IsRunning: false, IsStarting: false } dead)
        {
            // the asynchronous start failed, or the stream stopped: back off like the Mac's failed engine.start()
            Console.WriteLine($"\nsound engine failed (retry in {(int)SoundWarmPolicy.RetryBackoff} s): {dead.LastError ?? "the stream stopped"}");
            policy.StartFailed(now);
            StopEngine();
        }
        if (!ticking || now < nextTick) return;
        nextTick = now + 2;
        if (!policy.ShouldRun(now, WarmInputsNow())) { Shutdown(); return; }
        if (!Up) EnsureEngine();
    }

    /// <summary>The engine is running or starting (sounds played while it starts wait on their voice).</summary>
    bool Up => output is { } o && (o.IsRunning || o.IsStarting);

    // ---- environment ----

    SoundEnv Environment()
    {
        var t = DateTime.Now;
        return new SoundEnv(OutputDevice.IsMuted(), sleeping(), musicPlaying(), t.Hour * 60 + t.Minute);
    }

    WarmInputs WarmInputsNow()
    {
        var p = prefs(); var e = Environment();
        return new WarmInputs
        {
            SoundsOn = p.Enabled && (p.Agent || p.Pet || p.Effects),
            VolumeOn = p.Volume > 0.001,
            OutputMuted = e.OutputMuted, Sleeping = e.Sleeping, MusicPlaying = e.MusicPlaying,
            QuietHours = p.Quiet.Contains(e.MinuteOfDay),
        };
    }

    // ---- playback ----

    float[] Buffer(SoundId id)
    {
        if (!buffers.TryGetValue(id, out var b)) buffers[id] = b = SoundSynth.Samples(id);
        return b;
    }

    /// <summary>Pre-warm on pet activity (throttled to once a second while the engine is down).</summary>
    void WarmUpIfNeeded()
    {
        if (Up) return;
        double now = Clock();
        if (now - lastWarmCheck < 1 || !policy.MayAttemptStart(now)) return;
        lastWarmCheck = now;
        if (policy.ShouldRun(now, WarmInputsNow())) EnsureEngine();
    }

    bool EnsureEngine()
    {
        if (Up) return true;
        double now = Clock();
        if (!policy.MayAttemptStart(now)) return false;
        StopEngine();
        ticking = true;
        var o = new SoundOutput { Log = s => Console.WriteLine("\n" + s) };
        o.BeginStart();   // asynchronous (cold start ~0.5 s on the dev laptop): a failure shows up in Tick
        policy.StartSucceeded();
        output = o;
        Array.Clear(busy);
        engineStartedAt = now;
        return true;
    }

    /// <summary>Output device changed (or the stream lost its device): rebuild now when warm, else on the next need.</summary>
    void ConfigurationChanged()
    {
        Console.WriteLine("\nsound: output device changed, rebuilding");
        StopEngine();
        if (policy.ShouldRun(Clock(), WarmInputsNow())) EnsureEngine(); else Shutdown();
    }

    void StopEngine()
    {
        output?.Dispose();
        output = null;
        engineStartedAt = null;
    }

    void Shutdown()
    {
        ticking = false;
        StopEngine();
    }

    void Start(SoundId id, double gain)
    {
        var buf = Buffer(id);
        policy.NoteActivity(Clock());
        if (!EnsureEngine() || output == null) { Console.WriteLine($"\nsound {id.RawName()} dropped: engine not running"); return; }
        double now = Clock();
        if (NodePicker.Choose(busy, now, id == SoundId.Step) is not { } pick) return;
        double lead = pick.Steal ? 0 : SoundWarmPolicy.Lead(engineStartedAt is { } t ? now - t : null);
        output.Play(pick.Index, buf, gain, lead);
        busy[pick.Index] = now + lead + buf.Length / SoundSynth.SampleRate;
    }

    public void Dispose() => Shutdown();
}
