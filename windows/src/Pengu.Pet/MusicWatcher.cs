using Pengu.Core;
using Pengu.Core.Music;
using Pengu.Platform.Audio;
using Windows.Media.Control;

namespace Pengu.Pet;

/// <summary>
/// Port of Sources/Pengu/Music/MusicWatcher.swift for Windows (pet thread owns the logic). Music players are the system
/// media sessions (SMTC, GlobalSystemMediaTransportControlsSessionManager) of known music apps (MusicApps); with
/// "any audio" also other media sessions (browsers, video) and any other process with an active audio session on the
/// default output (Pengu excluded), debounced in MusicLogic as on the Mac. No permission is needed. While "Dance to
/// music" is off nothing is observed and no timer runs. Polled every 2 s on a pool thread, plus right away on SMTC events.
/// </summary>
internal sealed class MusicWatcher : IDisposable
{
    sealed record Poll(Dictionary<string, bool> Players, bool OtherMedia, bool OtherAudio, int Seq);

    readonly MusicLogic logic = new();
    readonly Func<MusicPrefs> prefs;
    readonly Action onSourceChanged;
    readonly int ownPid = Environment.ProcessId;
    GlobalSystemMediaTransportControlsSessionManager? manager;
    Timer? timer;
    volatile Poll? latest;
    int seq, applied;
    bool enabled, requesting;
    readonly HashSet<GlobalSystemMediaTransportControlsSession> hooked = [];

    public MusicSource Source { get; private set; } = MusicSource.None;
    public string StatusText => prefs().Dance ? Source.StatusText : "Off";

    public MusicWatcher(Func<MusicPrefs> prefs, Action onSourceChanged) { this.prefs = prefs; this.onSourceChanged = onSourceChanged; }

    static double Clock() => LoopbackCapture.Now;

    /// <summary>Starts or stops observing according to the preferences (pet thread).</summary>
    public void ApplyPrefs()
    {
        var p = prefs();
        bool was = enabled;
        logic.Cfg = logic.Cfg with { Enabled = p.Dance, AnyAudio = p.AnyAudio };
        enabled = p.Dance;
        if (enabled)
        {
            if (manager == null && !requesting) RequestManager();
            timer ??= new Timer(_ => PollNow(), null, 0, 2000);
            if (!was) timer.Change(0, 2000);
        }
        else
        {
            timer?.Dispose(); timer = null;
            logic.Reset();
            Publish(MusicSource.None);
        }
    }

    async void RequestManager()
    {
        requesting = true;
        try
        {
            var m = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
            manager = m;
            m.SessionsChanged += (_, _) => Kick();
            Kick();
        }
        catch (Exception e) { Console.WriteLine($"\nmusic: media sessions unavailable ({e.Message}); only \"any audio\" can work"); }
        finally { requesting = false; }
    }

    void Kick() => timer?.Change(0, 2000);

    /// <summary>Pool thread: read the media sessions and the audio sessions, publish a snapshot.</summary>
    void PollNow()
    {
        try
        {
            var players = new Dictionary<string, bool>();
            bool otherMedia = false, otherAudio = false;
            if (manager is { } m)
            {
                foreach (var s in m.GetSessions())
                {
                    lock (hooked) if (hooked.Add(s)) s.PlaybackInfoChanged += (_, _) => Kick();
                    bool playing = s.GetPlaybackInfo()?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;
                    if (MusicApps.PlayerName(s.SourceAppUserModelId) is { } name) players[name] = players.GetValueOrDefault(name) || playing;
                    else if (playing) otherMedia = true;
                }
            }
            if (logic.Cfg.AnyAudio && OutputDevice.Sessions() is { } procs) otherAudio = AnyAudioDecision.OthersRunningOutput(procs, ownPid);
            latest = new Poll(players, otherMedia, otherAudio, Interlocked.Increment(ref seq));
        }
        catch (Exception e) { Console.WriteLine($"\nmusic: poll failed ({e.Message})"); }
    }

    /// <summary>Pet thread, every loop turn: feed a new snapshot into the logic.</summary>
    public void Tick()
    {
        if (!enabled || latest is not { } p || p.Seq == applied) return;
        applied = p.Seq;
        double now = Clock();
        foreach (var known in logic.KnownPlayers.ToList())
            if (!p.Players.ContainsKey(known)) logic.SetPlayer(known, false, now);   // a closed player cannot be playing
        foreach (var (name, playing) in p.Players) logic.SetPlayer(name, playing, now);
        logic.SetAudio(logic.Cfg.AnyAudio && (p.OtherMedia || p.OtherAudio), now);
        Publish(logic.Evaluate(now));
    }

    void Publish(MusicSource s)
    {
        if (s == Source) return;
        Source = s;
        Console.WriteLine($"\nmusic: {s.StatusText}");
        onSourceChanged();
    }

    public void Dispose() { timer?.Dispose(); timer = null; }
}

/// <summary>
/// Port of Sources/Pengu/Music/BeatListener.swift (pet thread). Owns the loopback capture's lifetime: it exists only
/// while "Dance to music" AND "Dance to the beat" are on AND music is detected; torn down at once otherwise. The audio is
/// analysed in place by BeatAnalyzer on the capture thread and never stored or sent. On failure Pengu keeps the simple dance.
/// </summary>
internal sealed class BeatListener : IDisposable
{
    readonly Func<MusicPrefs> prefs;
    readonly Func<bool> musicPlaying;
    LoopbackCapture? capture;
    BeatAnalyzer? analyzer;
    double failedAt = double.NegativeInfinity, nextTick;

    public BeatSignal Signal { get; } = new();
    public BeatListenerStatus Status { get; private set; } = new(BeatListenerStatus.Kind.Idle);

    public BeatListener(Func<MusicPrefs> prefs, Func<bool> musicPlaying) { this.prefs = prefs; this.musicPlaying = musicPlaying; }

    static double Clock() => LoopbackCapture.Now;

    /// <summary>Whenever prefs or the music signal change.</summary>
    public void Refresh()
    {
        var p = prefs();
        bool want = p.Dance && p.Beat && musicPlaying();
        if (want)
        {
            if (capture != null) return;
            if (Clock() - failedAt <= 15) return;   // do not hammer a failing capture
            analyzer = null;
            var c = new LoopbackCapture(OnChunk) { Log = s => Console.WriteLine("\n" + s) };
            if (c.Start(out string? err))
            {
                capture = c;
                Status = new(BeatListenerStatus.Kind.Waiting);
                Console.WriteLine($"\nbeat: listening to the output ({c.SampleRate:0} Hz), analysed in memory only");
            }
            else
            {
                c.Dispose();
                failedAt = Clock();
                Status = new(BeatListenerStatus.Kind.Unavailable);
                Console.WriteLine($"\nbeat: capture unavailable ({err}); using the simple dance");
            }
        }
        else
        {
            StopCapture();
            Status = new(p.Dance && p.Beat ? BeatListenerStatus.Kind.Idle : BeatListenerStatus.Kind.Off);
        }
    }

    /// <summary>Capture thread.</summary>
    void OnChunk(ReadOnlySpan<float> mono, double endTime, double sampleRate)
    {
        var a = analyzer ??= new BeatAnalyzer(sampleRate);
        a.Process(mono, endTime);
        Signal.Publish(a.State);
    }

    void StopCapture()
    {
        if (capture != null) Console.WriteLine("\nbeat: stopped listening");
        capture?.Dispose(); capture = null;
        Signal.Clear();
    }

    /// <summary>Pet thread: once a second, the status and a device change (headphones plugged in ...).</summary>
    public void Tick()
    {
        double now = Clock();
        if (capture == null || now < nextTick) return;
        nextTick = now + 1;
        if (!capture.IsRunning || OutputDevice.DefaultId() is { } id && id != capture.DeviceId)
        {
            StopCapture(); failedAt = double.NegativeInfinity; Refresh(); return;
        }
        var h = capture.HeardSilenceFor(now);
        var next = BeatListenerStatus.FromCapture(h.SinceSound, h.SinceStart, Signal.Snapshot(), now);
        if (next != Status) Status = next;
    }

    public void Dispose() => StopCapture();
}

/// <summary>What the brain reads (IMusicSignal): the music flag, the beat prefs and the latest beat analysis.</summary>
internal sealed class BrainMusicSignal(MusicWatcher watcher, BeatListener beat, Func<MusicPrefs> prefs) : IMusicSignal
{
    public bool IsPlaying => watcher.Source.IsPlaying;
    public bool BeatEnabled => prefs().Beat;
    public bool GrooveEnabled => prefs().Groove;
    public bool BeatIsLive => beat.Signal.IsLive;
    public BeatState BeatSnapshot() => beat.Signal.Snapshot();
    public double Now => LoopbackCapture.Now;
}
