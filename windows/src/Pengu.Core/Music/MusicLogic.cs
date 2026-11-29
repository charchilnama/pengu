namespace Pengu.Core.Music;

// Port of Sources/Pengu/Music/MusicLogic.swift (MusicDanceCycle itself was ported earlier into Brain/BrainPorts.cs).
// Pure: the watcher feeds player states and the "other audio is running" flag with timestamps.
//
// Windows adaptation (approved by the user, 2026-11-29 16:23): the Mac's two players (Music.app, Spotify notifications)
// become the system media sessions (SMTC) of known MUSIC apps (MusicApps below), keyed by a display name. Media sessions
// of other apps (browsers, video) and per-process audio sessions only count through "any audio", debounced as on the Mac.

/// <summary>Music preferences (Swift MusicPrefs; the Mac keeps them in UserDefaults pengu.pref.music*).</summary>
public sealed record MusicPrefs
{
    /// <summary>"Dance to music": default on.</summary>
    public bool Dance { get; init; } = true;
    /// <summary>"Also dance to any audio": default OFF (cannot tell music from a call or a video).</summary>
    public bool AnyAudio { get; init; }
    /// <summary>"Dance to the beat": default on (needs Dance). Captures the system output only while music plays.</summary>
    public bool Beat { get; init; } = true;
    /// <summary>"Groove while walking and resting": default on (needs Dance).</summary>
    public bool Groove { get; init; } = true;
}

/// <summary>Swift MusicSource: none, a player (by name), or generic audio.</summary>
public readonly record struct MusicSource(MusicSource.Kind What, string? Player = null)
{
    public enum Kind { None, Player, Audio }
    public static readonly MusicSource None = new(Kind.None);
    public static readonly MusicSource Audio = new(Kind.Audio);
    public static MusicSource FromPlayer(string name) => new(Kind.Player, name);

    public bool IsPlaying => What != Kind.None;

    /// <summary>Text for the panel status line (Mac: "audio from this Mac").</summary>
    public string StatusText => What switch
    {
        Kind.None => "No music",
        Kind.Player => $"Playing: {Player}",
        _ => "Playing: audio from this PC",
    };
}

/// <summary>Which media-session apps count as music players (Windows only; see the header).</summary>
public static class MusicApps
{
    // (needle in the session's app id, display name), matched case-insensitively, first match wins.
    static readonly (string Needle, string Name)[] Known =
    [
        ("spotify", "Spotify"),
        ("applemusic", "Apple Music"),
        ("itunes", "iTunes"),
        ("microsoft.zunemusic", "Media Player"),
        ("wmplayer", "Windows Media Player"),
        ("foobar2000", "foobar2000"),
        ("musicbee", "MusicBee"),
        ("aimp", "AIMP"),
        ("vlc", "VLC"),
    ];

    /// <summary>The music player a media session belongs to (by its SourceAppUserModelId), or null for other apps.</summary>
    public static string? PlayerName(string? appId)
    {
        if (string.IsNullOrEmpty(appId)) return null;
        foreach (var (needle, name) in Known)
            if (appId.Contains(needle, StringComparison.OrdinalIgnoreCase)) return name;
        return null;
    }
}

/// <summary>What the watcher currently believes about music, with debounce (Swift MusicLogic). Time is passed in.</summary>
public sealed class MusicLogic
{
    public sealed record Config
    {
        public bool Enabled { get; init; } = true;
        /// <summary>Also use the generic "other audio is running" signal.</summary>
        public bool AnyAudio { get; init; }
        /// <summary>Seconds of sustained audio before the generic signal counts.</summary>
        public double AudioOnDelay { get; init; } = 1.5;
        /// <summary>Seconds without audio before the generic signal stops counting.</summary>
        public double AudioOffDelay { get; init; } = 2.0;
        /// <summary>After a player stops or pauses, the generic signal is ignored for this long.</summary>
        public double PlayerStopTail { get; init; } = 4.0;
    }

    public Config Cfg { get; set; }
    // Players in first-seen order (the Swift code iterates MusicPlayer.allCases in a fixed order).
    readonly List<string> order = [];
    readonly Dictionary<string, bool> playing = [];
    string? lastStarted;
    bool audioRunning;
    double? audioSince, silentSince;
    bool audioActive;
    double tailUntil = double.NegativeInfinity;

    public MusicLogic(Config? config = null) { Cfg = config ?? new Config(); }

    /// <summary>The players seen so far (so the watcher can mark vanished ones as stopped).</summary>
    public IReadOnlyList<string> KnownPlayers => order;

    /// <summary>A player reported its state (or its session vanished = false).</summary>
    public void SetPlayer(string p, bool isPlaying, double now)
    {
        if (!playing.TryGetValue(p, out bool was)) { was = false; order.Add(p); }
        playing[p] = isPlaying;
        if (isPlaying && !was) lastStarted = p;
        if (was && !isPlaying)
        {
            tailUntil = now + Cfg.PlayerStopTail;
            audioActive = false;
            audioSince = null;
        }
    }

    /// <summary>The generic "other audio" signal.</summary>
    public void SetAudio(bool running, double now)
    {
        if (running == audioRunning) return;
        audioRunning = running;
        if (running) { audioSince ??= now; silentSince = null; }
        else silentSince ??= now;
    }

    /// <summary>Current verdict. Player state always wins; the generic signal only counts with AnyAudio, after the
    /// on-debounce, and outside a player's stop tail.</summary>
    public MusicSource Evaluate(double now)
    {
        if (!Cfg.Enabled) { Reset(); return MusicSource.None; }
        var active = order.Where(p => playing[p]).ToList();
        if (active.Count > 0)
            return MusicSource.FromPlayer(lastStarted != null && active.Contains(lastStarted) ? lastStarted : active[0]);
        if (!Cfg.AnyAudio) { audioActive = false; return MusicSource.None; }
        if (now < tailUntil) { audioActive = false; audioSince = audioRunning ? tailUntil : null; return MusicSource.None; }
        if (audioRunning)
        {
            if (audioSince is { } s && now - s >= Cfg.AudioOnDelay) audioActive = true;
        }
        else if (silentSince is { } s && now - s >= Cfg.AudioOffDelay)
        {
            audioActive = false; audioSince = null;
        }
        return audioActive ? MusicSource.Audio : MusicSource.None;
    }

    public void Reset()
    {
        playing.Clear(); order.Clear(); lastStarted = null;
        audioSince = null; silentSince = null; audioActive = false; tailUntil = double.NegativeInfinity;
        audioRunning = false;
    }
}

/// <summary>One process with an audio session on the default output: who is it and is the session active.</summary>
public readonly record struct AudioProcessInfo(int Pid, bool RunningOutput, string? Name = null, bool SystemSounds = false);

/// <summary>Swift AnyAudioDecision: audio counts only when a process other than Pengu (and other than system sounds) plays.</summary>
public static class AnyAudioDecision
{
    public static bool IsIgnored(AudioProcessInfo p, int ownPid) => p.Pid == ownPid || p.Pid <= 0 || p.SystemSounds;

    public static bool OthersRunningOutput(IEnumerable<AudioProcessInfo> procs, int ownPid) =>
        procs.Any(p => p.RunningOutput && !IsIgnored(p, ownPid));
}

/// <summary>Port of Swift BeatListener.Status (the panel's "Dance to the beat" status line).</summary>
public readonly record struct BeatListenerStatus(BeatListenerStatus.Kind What, int Bpm = 0)
{
    public enum Kind { Off, Idle, Waiting, NoSound, Finding, Locked, Unavailable }

    /// <summary>Windows wording: loopback capture needs no permission, so "waiting for permission" becomes "waiting for sound".</summary>
    public string Text => What switch
    {
        Kind.Off => "Off",
        Kind.Idle => "Starts when music plays",
        Kind.Waiting => "Waiting for sound",
        Kind.NoSound => "Hearing only silence (is the sound off?)",
        Kind.Finding => "Listening for the beat...",
        Kind.Locked => $"Listening for the beat: {Bpm} BPM",
        _ => "Not available, using the simple dance",
    };

    /// <summary>Swift BeatListener.tick: the status from the capture's silence clock and the latest analysis.</summary>
    public static BeatListenerStatus FromCapture(double sinceSound, double sinceStart, BeatState s, double now)
    {
        if (double.IsInfinity(sinceSound)) return new(sinceStart > 6 ? Kind.NoSound : Kind.Waiting);
        if (s.Confidence >= 0.5 && s.Bpm > 0 && now - s.Stamp < 1)
            return new(Kind.Locked, (int)Math.Round(s.Bpm, MidpointRounding.AwayFromZero));
        return new(Kind.Finding);
    }
}
