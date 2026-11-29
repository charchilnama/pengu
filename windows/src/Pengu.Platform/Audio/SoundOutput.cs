using System.Runtime.InteropServices;

namespace Pengu.Platform.Audio;

/// <summary>
/// The Windows counterpart of the Mac SoundCenter's AVAudioEngine with four player nodes: one WASAPI shared-mode render
/// stream on the default output, mono float at 44.1 kHz (the audio engine converts to the device format:
/// AUTOCONVERTPCM + SRC_DEFAULT_QUALITY), fed by a mixer of <see cref="VoiceCount"/> voices on its own MTA thread
/// (event driven, "Games" MMCSS class). While it runs it writes silence when no voice plays: that is the "warm engine"
/// (no start-up latency, no clipped attack). The policy deciding when to run it lives in Pengu.Core (SoundWarmPolicy).
/// </summary>
public sealed class SoundOutput : IDisposable
{
    public const int VoiceCount = 4;
    public const int SampleRate = 44_100;

    sealed class Voice { public float[]? Buf; public int Pos; public float Gain; public int Delay; }

    readonly Voice[] voices = [new(), new(), new(), new()];
    readonly object gate = new();
    Thread? thread;
    volatile bool stopRequested;
    volatile bool running;
    volatile string? deviceId;
    DeviceWatcher? watcher;

    volatile bool starting;
    volatile string? lastError;

    /// <summary>True while the stream is running (false after a failure or a device loss).</summary>
    public bool IsRunning => running;
    /// <summary>True between <see cref="BeginStart"/> and the render thread reporting (sounds played meanwhile are queued).</summary>
    public bool IsStarting => starting;
    /// <summary>Why the last start failed (null when it did not).</summary>
    public string? LastError => lastError;
    /// <summary>Set when the default output device changed (or the stream lost its device): rebuild.</summary>
    public bool DeviceChanged => watcher?.Changed == true;
    public string? DeviceId => deviceId;
    public Action<string>? Log { get; set; }

    /// <summary>Opens and starts the stream on the render thread without waiting (a cold start takes ~0.5 s on the dev
    /// laptop, a warm one ~25 ms: too long for the pet thread). Watch <see cref="IsStarting"/> / <see cref="LastError"/>.</summary>
    public void BeginStart()
    {
        if (running || starting) return;
        Stop();
        stopRequested = false;
        lastError = null;
        starting = true;
        var ready = new ManualResetEventSlim();
        thread = new Thread(() => { Run(ready, e => lastError = e); starting = false; ready.Dispose(); })
                 { IsBackground = true, Name = "Pengu sound", Priority = ThreadPriority.Highest };
        thread.SetApartmentState(ApartmentState.MTA);
        thread.Start();
    }

    /// <summary>Opens the stream and starts it; waits for the render thread to report (up to 2 s). False on any failure.</summary>
    public bool Start(out string? error)
    {
        error = null;
        if (running) return true;
        BeginStart();
        var sw = System.Diagnostics.Stopwatch.StartNew();
        while (starting && !running && sw.ElapsedMilliseconds < 2000) Thread.Sleep(2);
        if (!running) { error = lastError ?? "the audio stream did not start in time"; Stop(); return false; }
        return true;
    }

    /// <summary>Plays <paramref name="samples"/> on voice <paramref name="voice"/>, after <paramref name="delaySeconds"/>.
    /// A voice that still plays is replaced (the caller decides with NodePicker whether that is a steal).</summary>
    public void Play(int voice, float[] samples, double gain, double delaySeconds)
    {
        lock (gate)
        {
            var v = voices[voice];
            v.Buf = samples; v.Pos = 0; v.Gain = (float)Math.Clamp(gain, 0, 1);
            v.Delay = (int)Math.Max(0, Math.Round(delaySeconds * SampleRate));
        }
    }

    public void Stop()
    {
        stopRequested = true;
        thread?.Join(1000);
        thread = null;
        running = false;
        lock (gate) foreach (var v in voices) v.Buf = null;
    }

    public void Dispose() => Stop();

    void Run(ManualResetEventSlim ready, Action<string> fail)
    {
        IMMDeviceEnumerator? en = null; IMMDevice? dev = null; IAudioClient? client = null; IAudioRenderClient? render = null;
        nint evt = 0, mmcss = 0, fmt = 0;
        try
        {
            en = CoreAudio.Enumerator();
            dev = CoreAudio.DefaultRender(en);
            if (dev == null) { fail("no audio output device"); return; }
            dev.GetId(out string id); deviceId = id;
            watcher = new DeviceWatcher(en, id);
            client = CoreAudio.Activate<IAudioClient>(dev, CoreAudio.IidAudioClient);
            if (client == null) { fail("could not open the audio output"); return; }
            var wf = new WaveFormatExtensible
            {
                FormatTag = CoreAudio.WaveFormatExtensible, Channels = 1, SamplesPerSec = SampleRate, BitsPerSample = 32,
                BlockAlign = 4, AvgBytesPerSec = SampleRate * 4, Size = 22, ValidBitsPerSample = 32, ChannelMask = 0x4 /* front centre */,
                SubFormat = CoreAudio.SubtypeIeeeFloat,
            };
            fmt = Marshal.AllocHGlobal(Marshal.SizeOf<WaveFormatExtensible>());
            Marshal.StructureToPtr(wf, fmt, false);
            int flags = CoreAudio.StreamFlagsEventCallback | CoreAudio.StreamFlagsAutoConvertPcm | CoreAudio.StreamFlagsSrcDefaultQuality;
            int hr = client.Initialize(CoreAudio.ShareModeShared, flags, 300_000 /* 30 ms */, 0, fmt, 0);
            if (hr != 0) { fail($"audio output initialize failed 0x{hr:X8}"); return; }
            evt = CoreAudio.CreateEventW(0, false, false, null);
            client.SetEventHandle(evt);
            client.GetBufferSize(out uint bufferFrames);
            var g = CoreAudio.IidAudioRenderClient;
            if (client.GetService(ref g, out object rc) != 0 || rc is not IAudioRenderClient r) { fail("no render client"); return; }
            render = r;
            var mix = new float[bufferFrames];
            // Prime the whole buffer with silence before starting (the Mac primes its nodes with a short silent buffer).
            if (render.GetBuffer(bufferFrames, out nint p0) == 0) render.ReleaseBuffer(bufferFrames, CoreAudio.BufferFlagsSilent);
            if ((hr = client.Start()) != 0) { fail($"audio output start failed 0x{hr:X8}"); return; }
            int task = 0;
            mmcss = CoreAudio.AvSetMmThreadCharacteristicsW("Games", ref task);
            running = true;
            starting = false;
            ready.Set();
            while (!stopRequested)
            {
                CoreAudio.WaitForSingleObject(evt, 100);
                if (stopRequested) break;
                hr = client.GetCurrentPadding(out uint padding);
                if (hr != 0) { Log?.Invoke($"sound: output lost (0x{hr:X8})"); watcher.Changed = true; break; }
                uint n = bufferFrames - padding;
                if (n == 0) continue;
                Mix(mix, (int)n);
                if ((hr = render.GetBuffer(n, out nint p)) != 0) { Log?.Invoke($"sound: output lost (0x{hr:X8})"); watcher.Changed = true; break; }
                Marshal.Copy(mix, 0, p, (int)n);
                render.ReleaseBuffer(n, 0);
            }
            client.Stop();
        }
        catch (Exception e) { fail("audio output error: " + e.Message); }
        finally
        {
            running = false;
            if (mmcss != 0) CoreAudio.AvRevertMmThreadCharacteristics(mmcss);
            if (evt != 0) CoreAudio.CloseHandle(evt);
            if (fmt != 0) Marshal.FreeHGlobal(fmt);
            CoreAudio.Release(render); CoreAudio.Release(client); CoreAudio.Release(dev);
            watcher?.Dispose(en);
            CoreAudio.Release(en);
            ready.Set();
        }
    }

    void Mix(float[] o, int n)
    {
        Array.Clear(o, 0, n);
        lock (gate)
        {
            foreach (var v in voices)
            {
                if (v.Buf is not { } b) continue;
                int i = 0;
                if (v.Delay > 0) { int d = Math.Min(v.Delay, n); v.Delay -= d; i = d; }
                for (; i < n && v.Pos < b.Length; i++, v.Pos++) o[i] += b[v.Pos] * v.Gain;
                if (v.Pos >= b.Length) v.Buf = null;
            }
        }
    }

    /// <summary>Watches for a change of the default render device (IMMNotificationClient).</summary>
    sealed class DeviceWatcher : IMMNotificationClient
    {
        readonly string id;
        bool registered;
        public volatile bool Changed;

        public DeviceWatcher(IMMDeviceEnumerator en, string id)
        {
            this.id = id;
            registered = en.RegisterEndpointNotificationCallback(this) == 0;
        }

        public void Dispose(IMMDeviceEnumerator? en)
        {
            if (registered && en != null) { try { en.UnregisterEndpointNotificationCallback(this); } catch { } }
            registered = false;
        }

        public void OnDefaultDeviceChanged(EDataFlow flow, ERole role, string? defaultDeviceId)
        {
            if (flow == EDataFlow.Render && role == ERole.Multimedia && defaultDeviceId != id) Changed = true;
        }
        public void OnDeviceStateChanged(string deviceId, int newState) { if (deviceId == id && newState != 1 /* ACTIVE */) Changed = true; }
        public void OnDeviceRemoved(string deviceId) { if (deviceId == id) Changed = true; }
        public void OnDeviceAdded(string deviceId) { }
        public void OnPropertyValueChanged(string deviceId, PropertyKey key) { }
    }
}

/// <summary>Queries about the default output that need no stream (Mac: SoundCenter.outputMuted, MusicWatcher.audioProcesses).</summary>
public static class OutputDevice
{
    /// <summary>True when the default output is muted or at zero volume. Devices without those controls count as audible.</summary>
    public static bool IsMuted()
    {
        IMMDeviceEnumerator? en = null; IMMDevice? d = null; IAudioEndpointVolume? v = null;
        try
        {
            en = CoreAudio.Enumerator();
            d = CoreAudio.DefaultRender(en);
            if (d == null) return false;
            v = CoreAudio.Activate<IAudioEndpointVolume>(d, CoreAudio.IidAudioEndpointVolume);
            if (v == null) return false;
            if (v.GetMute(out bool m) == 0 && m) return true;
            if (v.GetMasterVolumeLevelScalar(out float lvl) == 0 && lvl <= 0.001f) return true;
            return false;
        }
        catch { return false; }
        finally { CoreAudio.Release(v); CoreAudio.Release(d); CoreAudio.Release(en); }
    }

    /// <summary>Id of the default output device, or null.</summary>
    public static string? DefaultId()
    {
        IMMDeviceEnumerator? en = null; IMMDevice? d = null;
        try
        {
            en = CoreAudio.Enumerator();
            d = CoreAudio.DefaultRender(en);
            return d != null && d.GetId(out string id) == 0 ? id : null;
        }
        catch { return null; }
        finally { CoreAudio.Release(d); CoreAudio.Release(en); }
    }

    /// <summary>The audio sessions on the default output: process id, active (= playing) and the system-sounds flag.
    /// Null when the list cannot be read.</summary>
    public static List<Pengu.Core.Music.AudioProcessInfo>? Sessions()
    {
        IMMDeviceEnumerator? en = null; IMMDevice? d = null; IAudioSessionManager2? m = null; IAudioSessionEnumerator? se = null;
        try
        {
            en = CoreAudio.Enumerator();
            d = CoreAudio.DefaultRender(en);
            if (d == null) return [];
            m = CoreAudio.Activate<IAudioSessionManager2>(d, CoreAudio.IidAudioSessionManager2);
            if (m == null || m.GetSessionEnumerator(out se) != 0) return null;
            se.GetCount(out int n);
            var list = new List<Pengu.Core.Music.AudioProcessInfo>(n);
            for (int i = 0; i < n; i++)
            {
                if (se.GetSession(i, out object o) != 0) continue;
                try
                {
                    if (o is not IAudioSessionControl2 c) continue;
                    c.GetState(out int state);
                    c.GetProcessId(out uint pid);
                    bool sys = c.IsSystemSoundsSession() == 0;
                    list.Add(new((int)pid, state == CoreAudio.AudioSessionStateActive, null, sys));
                }
                finally { CoreAudio.Release(o); }
            }
            return list;
        }
        catch { return null; }
        finally { CoreAudio.Release(se); CoreAudio.Release(m); CoreAudio.Release(d); CoreAudio.Release(en); }
    }
}
