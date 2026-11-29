using System.Diagnostics;
using System.Runtime.InteropServices;

namespace Pengu.Platform.Audio;

/// <summary>
/// The Windows counterpart of the Mac BeatTap: WASAPI loopback capture of the default output (what the speakers play),
/// downmixed to mono and handed to a callback on the capture thread, in place: nothing is stored, written or sent.
/// No permission is involved (loopback needs none). Loopback delivers no packets while nothing plays, so after 100 ms
/// without a packet the gap is fed as silence (the Mac tap delivers zeros), which keeps the analyzer's clock running.
/// Times are seconds on the QueryPerformanceCounter clock, i.e. <c>Stopwatch.GetTimestamp() / Stopwatch.Frequency</c>.
/// </summary>
public sealed class LoopbackCapture : IDisposable
{
    /// <summary>(mono samples, end time of the chunk in seconds, sample rate).</summary>
    public delegate void ChunkHandler(ReadOnlySpan<float> mono, double endTime, double sampleRate);

    readonly ChunkHandler onChunk;
    Thread? thread;
    volatile bool stopRequested, running;
    long startedTicks, lastHeardTicks;   // Stopwatch ticks; 0 = never

    public LoopbackCapture(ChunkHandler onChunk) { this.onChunk = onChunk; }

    public bool IsRunning => running;
    public string? DeviceId { get; private set; }
    public double SampleRate { get; private set; }
    public Action<string>? Log { get; set; }

    public static double Now => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;

    /// <summary>Seconds since a chunk with audible sound last arrived (infinity if never), and since the capture started.</summary>
    public (double SinceSound, double SinceStart) HeardSilenceFor(double now)
    {
        long h = Interlocked.Read(ref lastHeardTicks), s = Interlocked.Read(ref startedTicks);
        return (h > 0 ? now - h / (double)Stopwatch.Frequency : double.PositiveInfinity, now - s / (double)Stopwatch.Frequency);
    }

    public bool Start(out string? error)
    {
        error = null;
        if (running) return true;
        Stop();
        stopRequested = false;
        using var ready = new ManualResetEventSlim();
        string? err = null;
        thread = new Thread(() => Run(ready, e => err = e)) { IsBackground = true, Name = "Pengu beat capture", Priority = ThreadPriority.AboveNormal };
        thread.SetApartmentState(ApartmentState.MTA);
        thread.Start();
        if (!ready.Wait(2000)) { error = "the capture did not start in time"; Stop(); return false; }
        error = err;
        return running;
    }

    public void Stop()
    {
        stopRequested = true;
        thread?.Join(1000);
        thread = null;
        running = false;
    }

    public void Dispose() => Stop();

    void Run(ManualResetEventSlim ready, Action<string> fail)
    {
        IMMDeviceEnumerator? en = null; IMMDevice? dev = null; IAudioClient? client = null; IAudioCaptureClient? cap = null;
        nint mixFmt = 0;
        try
        {
            en = CoreAudio.Enumerator();
            dev = CoreAudio.DefaultRender(en);
            if (dev == null) { fail("no audio output device"); return; }
            dev.GetId(out string id); DeviceId = id;
            client = CoreAudio.Activate<IAudioClient>(dev, CoreAudio.IidAudioClient);
            if (client == null) { fail("could not open the audio output"); return; }
            if (client.GetMixFormat(out mixFmt) != 0) { fail("no mix format"); return; }
            var wf = Marshal.PtrToStructure<WaveFormatExtensible>(mixFmt);
            bool isFloat = wf.FormatTag == CoreAudio.WaveFormatIeeeFloat
                           || (wf.FormatTag == CoreAudio.WaveFormatExtensible && wf.SubFormat == CoreAudio.SubtypeIeeeFloat);
            bool isPcm16 = wf.BitsPerSample == 16 && (wf.FormatTag == CoreAudio.WaveFormatPcm
                           || (wf.FormatTag == CoreAudio.WaveFormatExtensible && wf.SubFormat == CoreAudio.SubtypePcm));
            if (!(isFloat && wf.BitsPerSample == 32) && !isPcm16 || wf.SamplesPerSec < 8000) { fail("unsupported mix format"); return; }
            int ch = Math.Max(1, (int)wf.Channels);
            double sr = wf.SamplesPerSec;
            SampleRate = sr;
            int hr = client.Initialize(CoreAudio.ShareModeShared, CoreAudio.StreamFlagsLoopback, 2_000_000 /* 200 ms */, 0, mixFmt, 0);
            if (hr != 0) { fail($"loopback initialize failed 0x{hr:X8}"); return; }
            var g = CoreAudio.IidAudioCaptureClient;
            if (client.GetService(ref g, out object cc) != 0 || cc is not IAudioCaptureClient c) { fail("no capture client"); return; }
            cap = c;
            if ((hr = client.Start()) != 0) { fail($"loopback start failed 0x{hr:X8}"); return; }
            Interlocked.Exchange(ref startedTicks, Stopwatch.GetTimestamp());
            Interlocked.Exchange(ref lastHeardTicks, 0);
            running = true;
            ready.Set();

            var raw = new float[8192 * ch];
            var raw16 = new short[8192 * ch];
            var mono = new float[8192];
            double fedUntil = Now;   // end time of the last chunk handed on
            while (!stopRequested)
            {
                Thread.Sleep(10);
                bool any = false;
                while (!stopRequested && cap.GetNextPacketSize(out uint next) == 0 && next > 0)
                {
                    if ((hr = cap.GetBuffer(out nint data, out uint frames, out int flags, out _, out ulong qpc)) != 0) break;
                    try
                    {
                        int n = (int)Math.Min(frames, 8192);
                        if (n == 0) continue;
                        if ((flags & CoreAudio.BufferFlagsSilent) != 0 || data == 0) Array.Clear(mono, 0, n);
                        else if (isFloat)
                        {
                            Marshal.Copy(data, raw, 0, n * ch);
                            Downmix(raw, n, ch, mono);
                        }
                        else
                        {
                            Marshal.Copy(data, raw16, 0, n * ch);
                            for (int f = 0; f < n; f++) { float s = 0; for (int k = 0; k < ch; k++) s += raw16[f * ch + k] / 32768f; mono[f] = s / ch; }
                        }
                        double end = (qpc > 0 ? qpc * 1e-7 : Now - n / sr) + n / sr;
                        float peak = 0;
                        for (int f = 0; f < n; f++) peak = Math.Max(peak, Math.Abs(mono[f]));
                        if (peak > 1e-5f) Interlocked.Exchange(ref lastHeardTicks, Stopwatch.GetTimestamp());
                        onChunk(mono.AsSpan(0, n), end, sr);
                        fedUntil = Math.Max(fedUntil, end);
                        any = true;
                    }
                    finally { cap.ReleaseBuffer(frames); }
                }
                if (hr == CoreAudio.DeviceInvalidated) { Log?.Invoke("beat: output device lost"); break; }
                if (!any)
                {
                    // nothing playing: no packets. Feed the gap as silence so the analyzer sees what the Mac tap would.
                    double now = Now;
                    if (now - fedUntil >= 0.1)
                    {
                        int n = (int)Math.Min(8192, (now - fedUntil) * sr);
                        Array.Clear(mono, 0, n);
                        double end = fedUntil + n / sr;
                        onChunk(mono.AsSpan(0, n), end, sr);
                        fedUntil = end;
                    }
                }
            }
            client.Stop();
        }
        catch (Exception e) { fail("loopback error: " + e.Message); }
        finally
        {
            running = false;
            if (mixFmt != 0) CoreAudio.CoTaskMemFree(mixFmt);
            CoreAudio.Release(cap); CoreAudio.Release(client); CoreAudio.Release(dev); CoreAudio.Release(en);
            ready.Set();
        }
    }

    static void Downmix(float[] raw, int frames, int ch, float[] mono)
    {
        if (ch == 1) { Array.Copy(raw, mono, frames); return; }
        float k = 1f / ch;
        for (int f = 0; f < frames; f++)
        {
            float s = 0;
            for (int c = 0; c < ch; c++) s += raw[f * ch + c];
            mono[f] = s * k;
        }
    }
}
