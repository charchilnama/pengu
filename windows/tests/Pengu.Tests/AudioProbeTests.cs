using Pengu.Platform.Audio;
using Xunit;

namespace Pengu.Tests;

/// <summary>
/// Real-hardware probes of the WASAPI layer, only with PENGU_AUDIO_PROBE=1 (the normal suite never opens audio).
/// They play SILENCE only and never capture: the output stream is opened, kept running for a moment and closed.
/// </summary>
public class AudioProbeTests(ITestOutputHelper output)
{
    /// <summary>Also appends to PENGU_AUDIO_PROBE_LOG when set (the runner hides the output of passing tests).</summary>
    void Log(string s)
    {
        output.WriteLine(s);
        if (Environment.GetEnvironmentVariable("PENGU_AUDIO_PROBE_LOG") is { Length: > 0 } f) File.AppendAllText(f, s + Environment.NewLine);
    }

    static bool On => Environment.GetEnvironmentVariable("PENGU_AUDIO_PROBE") == "1";

    [Fact]
    public void DeviceQueriesWork()
    {
        Assert.SkipUnless(On, "set PENGU_AUDIO_PROBE=1 to run against the real audio device");
        string? id = OutputDevice.DefaultId();
        bool muted = OutputDevice.IsMuted();
        var sessions = OutputDevice.Sessions();
        Log($"default output present: {id != null}; muted or zero volume: {muted}; sessions: {sessions?.Count.ToString() ?? "unreadable"}; " +
                      $"active: {sessions?.Count(s => s.RunningOutput)}; system sounds sessions: {sessions?.Count(s => s.SystemSounds)}");
        Assert.NotNull(id);
        Assert.NotNull(sessions);
    }

    [Fact]
    public void SilentOutputStreamStartsAndStops()
    {
        Assert.SkipUnless(On, "set PENGU_AUDIO_PROBE=1 to run against the real audio device");
        using var o = new SoundOutput();
        var t0 = System.Diagnostics.Stopwatch.StartNew();
        bool ok = o.Start(out string? err);
        double startMs = t0.Elapsed.TotalMilliseconds;
        Thread.Sleep(500);
        bool running = o.IsRunning;
        o.Stop();
        Log($"start ok {ok} in {startMs:F1} ms, still running after 0.5 s: {running}, error: {err ?? "none"}, device changed: {o.DeviceChanged}");
        Assert.True(ok, err);
        Assert.True(running);
        Assert.False(o.IsRunning);
        var t1 = System.Diagnostics.Stopwatch.StartNew();
        bool ok2 = o.Start(out _);
        Log($"second start ok {ok2} in {t1.Elapsed.TotalMilliseconds:F1} ms");
        o.Stop();
    }
}
