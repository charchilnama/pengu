using Pengu.Core;
using Pengu.Core.Music;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/MusicTests.swift (music logic, dance cycle, any-audio decision). Players are names on Windows.</summary>
public class MusicTests
{
    static MusicLogic L(bool enabled = true, bool any = false) => new(new MusicLogic.Config { Enabled = enabled, AnyAudio = any });

    [Fact]
    public void PrefsDefaults()
    {
        var p = new MusicPrefs();
        Assert.True(p.Dance && !p.AnyAudio && p.Beat && p.Groove);
    }

    [Fact]
    public void PlayersAreImmediate()
    {
        var l = L();
        Assert.Equal(MusicSource.None, l.Evaluate(0));
        l.SetPlayer("Spotify", true, 1);
        Assert.Equal(MusicSource.FromPlayer("Spotify"), l.Evaluate(1));
        l.SetPlayer("Media Player", true, 2);
        Assert.Equal(MusicSource.FromPlayer("Media Player"), l.Evaluate(2));
        l.SetPlayer("Media Player", false, 3);
        Assert.Equal(MusicSource.FromPlayer("Spotify"), l.Evaluate(3));
        l.SetPlayer("Spotify", false, 4);
        Assert.Equal(MusicSource.None, l.Evaluate(4));
        l.SetAudio(true, 10);
        Assert.Equal(MusicSource.None, l.Evaluate(30));
    }

    [Fact]
    public void AudioDebounce()
    {
        var a = L(any: true);
        a.SetAudio(true, 0);
        Assert.True(a.Evaluate(0.5) == MusicSource.None && a.Evaluate(1.4) == MusicSource.None);
        Assert.Equal(MusicSource.Audio, a.Evaluate(1.5));
        a.SetAudio(false, 10);
        Assert.Equal(MusicSource.Audio, a.Evaluate(11));
        Assert.Equal(MusicSource.None, a.Evaluate(12.1));

        var b = L(any: true);
        b.SetAudio(true, 0); b.SetAudio(false, 1.2);
        Assert.True(b.Evaluate(1.2) == MusicSource.None && b.Evaluate(5) == MusicSource.None);
        b.SetAudio(true, 6); b.SetAudio(false, 8);
        Assert.Equal(MusicSource.None, b.Evaluate(9));

        var p = L(any: true);
        p.SetAudio(true, 0);
        p.Evaluate(4);
        p.SetPlayer("Spotify", true, 4);
        Assert.Equal(MusicSource.FromPlayer("Spotify"), p.Evaluate(5));
        p.SetPlayer("Spotify", false, 20);
        Assert.Equal(MusicSource.None, p.Evaluate(20.1));
        Assert.Equal(MusicSource.None, p.Evaluate(23.9));
        Assert.Equal(MusicSource.None, p.Evaluate(25.4));
        Assert.Equal(MusicSource.Audio, p.Evaluate(27.1));

        var e = L(enabled: false, any: true);
        e.SetPlayer("Media Player", true, 0);
        Assert.Equal(MusicSource.None, e.Evaluate(1));
        Assert.True(MusicSource.None.StatusText == "No music" && MusicSource.FromPlayer("Spotify").StatusText == "Playing: Spotify");
    }

    [Fact]
    public void DanceCycle()
    {
        var seq = new Queue<double>([0.0, 1.0, 0.5, 0.25]);
        var c = new MusicDanceCycle(4.0, () => seq.Count > 0 ? seq.Dequeue() : 0.5);
        const double dt = 0.1;
        List<MusicDanceCycle.Action> Run(double secs, bool on = true, bool eligible = true)
        {
            var o = new List<MusicDanceCycle.Action>();
            for (int i = 0; i < (int)Math.Round(secs / dt); i++) { var x = c.Tick(dt, on, eligible); if (x != MusicDanceCycle.Action.None) o.Add(x); }
            return o;
        }
        var start = new[] { MusicDanceCycle.Action.Start };
        var stop = new[] { MusicDanceCycle.Action.Stop };
        Assert.Empty(Run(5, on: false));
        Assert.Empty(Run(0.5));
        Assert.Equal(start, Run(0.4));
        Run(3.9);
        Assert.Equal(start, Run(3.2));
        Run(3.4);
        Assert.Empty(Run(5.5));
        Assert.Equal(start, Run(1.0));
        Assert.Equal(stop, Run(1.0, on: false));
        Assert.Empty(Run(10, on: false));
        Assert.True(Run(0.8).Count == 0 && Run(0.3).SequenceEqual(start));
        Assert.Equal(stop, Run(0.5, eligible: false));
        Assert.Empty(Run(30, eligible: false));
        Assert.Empty(Run(0.5));
        Assert.Equal(start, Run(6.0));
    }

    [Fact]
    public void AnyAudioDecisions()
    {
        const int me = 500;
        static AudioProcessInfo P(int pid, bool run, bool sys = false) => new(pid, run, null, sys);
        Assert.False(AnyAudioDecision.OthersRunningOutput([], me));
        Assert.False(AnyAudioDecision.OthersRunningOutput([P(me, true)], me));
        Assert.True(AnyAudioDecision.OthersRunningOutput([P(me, true), P(900, true)], me));
        Assert.False(AnyAudioDecision.OthersRunningOutput([P(900, false), P(901, false)], me));
        Assert.False(AnyAudioDecision.OthersRunningOutput([P(70, true, sys: true)], me));   // Windows: the system sounds session
        Assert.False(AnyAudioDecision.OthersRunningOutput([P(0, true)], me));
        var q = L(any: true);
        for (double t = 0; t <= 10; t += 2) q.SetAudio(AnyAudioDecision.OthersRunningOutput([P(me, true)], me), t);
        Assert.Equal(MusicSource.None, q.Evaluate(10));
    }

    [Fact]
    public void MusicAppsAllowList()
    {
        Assert.Equal("Spotify", MusicApps.PlayerName("Spotify.exe"));
        Assert.Equal("Spotify", MusicApps.PlayerName("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify"));
        Assert.Equal("Media Player", MusicApps.PlayerName("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic"));
        Assert.Equal("Apple Music", MusicApps.PlayerName("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App"));
        Assert.Null(MusicApps.PlayerName("chrome"));
        Assert.Null(MusicApps.PlayerName("MSEdge"));
        Assert.Null(MusicApps.PlayerName(null));
    }

    [Fact]
    public void BeatStatusText()
    {
        var locked = new BeatState { Bpm = 121.6, Confidence = 0.8, Stamp = 10 };
        Assert.Equal("Listening for the beat: 122 BPM", BeatListenerStatus.FromCapture(0.1, 5, locked, 10.5).Text);
        Assert.Equal(BeatListenerStatus.Kind.Finding, BeatListenerStatus.FromCapture(0.1, 5, locked, 11.5).What);   // stale
        Assert.Equal(BeatListenerStatus.Kind.Waiting, BeatListenerStatus.FromCapture(double.PositiveInfinity, 2, default, 3).What);
        Assert.Equal(BeatListenerStatus.Kind.NoSound, BeatListenerStatus.FromCapture(double.PositiveInfinity, 7, default, 8).What);
    }
}
