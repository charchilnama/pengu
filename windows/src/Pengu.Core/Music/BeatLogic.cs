namespace Pengu.Core.Music;

// Port of Sources/Pengu/Music/BeatLogic.swift: beat analysis for "Dance to the beat". Pure: no audio APIs, no clocks.
// Mono float samples go in (any chunk size, with the time of the end of the chunk on whatever clock the caller uses);
// a small BeatState comes out. Hop based (512 samples, FFT 2048) and allocation free after construction, so it can run
// on the capture thread.
//
// Pipeline per hop: FFT magnitudes -> log-compressed half-wave spectral flux (low band 30-150 Hz weighted most, the rest
// adds a little) = onset function (ODF). Every ~0.25 s: autocorrelation of the last 6 s of ODF -> tempo in 60-180 BPM
// (score = a(t) + 0.5 a(2t), a broad prior around 130 BPM settles half/double ambiguity, parabolic refinement), then a
// comb filter over recent beats finds the phase; the beat grid is nudged, not jumped.
//
// Windows differences: Accelerate (vDSP) is replaced by a hand-written radix-2 FFT and plain loops. The FFT reproduces
// vDSP_fft_zrip's scaling (forward real FFT = 2 x the DFT), and the window is vDSP_hann_window(vDSP_HANN_NORM)
// = sqrt(2/3) * (1 - cos(2 pi n / N)), so the ODF levels and every threshold mean the same as on the Mac.

/// <summary>What the dance needs to know, 30 times a second (Swift BeatState).</summary>
public readonly record struct BeatState
{
    /// <summary>Estimated tempo (60...180), 0 until the first estimate.</summary>
    public double Bpm { get; init; }
    /// <summary>0...1: how periodic the music is right now (0 for silence / noise). ~0.5+ is a usable lock.</summary>
    public double Confidence { get; init; }
    /// <summary>Time (analyzer clock, seconds) of the most recent grid beat at <see cref="Stamp"/>.</summary>
    public double LastBeatTime { get; init; }
    /// <summary>Time this snapshot was made (analyzer clock).</summary>
    public double Stamp { get; init; }
    /// <summary>Smoothed overall loudness 0...1 (self-normalising, 0 for silence).</summary>
    public double Energy { get; init; }
    /// <summary>Smoothed bass level 0...1 (self-normalising).</summary>
    public double Bass { get; init; }
    /// <summary>Strong bass onsets so far (monotonic) with the time and strength 0...1 of the latest.</summary>
    public int HitCount { get; init; }
    public double HitStrength { get; init; }
    public double HitTime { get; init; }

    public static readonly BeatState None = new();

    /// <summary>Beats elapsed since <see cref="LastBeatTime"/> at <paramref name="now"/>, fractional.</summary>
    public double BeatsSince(double now) => Bpm > 0 ? (now - LastBeatTime) * Bpm / 60 : 0;

    /// <summary>Beat phase 0..&lt;1 at <paramref name="now"/> (0 = on the beat).</summary>
    public double Phase(double now)
    {
        if (!(Bpm > 0)) return 0;
        double b = BeatsSince(now);
        return b - Math.Floor(b);
    }
}

/// <summary>Thread-safe latest snapshot: written by the capture thread, polled by the brain (Swift BeatSignal).</summary>
public sealed class BeatSignal
{
    readonly object gate = new();
    BeatState state = BeatState.None;
    bool live;

    public void Publish(BeatState s) { lock (gate) { state = s; live = true; } }
    public BeatState Snapshot() { lock (gate) return state; }
    /// <summary>True once a capture delivered analysis since the last <see cref="Clear"/>.</summary>
    public bool IsLive { get { lock (gate) return live; } }
    public void Clear() { lock (gate) { state = BeatState.None; live = false; } }
}

/// <summary>Port of Swift BeatAnalyzer. Call <see cref="Process"/> from one thread at a time.</summary>
public sealed class BeatAnalyzer
{
    public const int FftSize = 2048;
    public const int HopSize = 512;
    /// <summary>Frame time offset: the flux peak for a transient shows up this many seconds after the transient.</summary>
    public double OnsetDelay = -0.008;

    public double SampleRate { get; }
    public double OdfRate { get; }

    const int n = FftSize;
    const int hop = HopSize;
    readonly float[] ring = new float[n];
    readonly float[] lin = new float[n];
    readonly float[] window = new float[n];
    readonly float[] mag = new float[n / 2];
    readonly float[] prevLog = new float[n / 2];
    readonly Fft fft = new(n);
    int ringPos, pending, total;

    readonly int kLow0, kLow1, kHi1;
    readonly int cap;
    readonly float[] odf, odfLin, acf;
    int odfHead, frames;
    double lastFrameTime;

    float low1, low2, lowMean, lowVar, lowPeak;
    int hitCount; double hitStrength, hitTime = -1e9;
    double eSmooth, bSmooth, ePeak, bPeak;
    int silentFrames;
    double bpm, conf, cand; int candRuns;
    double anchor; bool haveAnchor;
    int sinceEstimate;
    readonly int estimateEvery, acfWindow, lagMin, lagMax;
    BeatState latest;

    public BeatState State => latest;

    public BeatAnalyzer(double sampleRate)
    {
        SampleRate = sampleRate;
        OdfRate = sampleRate / hop;
        double a = Math.Sqrt(2.0 / 3.0);
        for (int i = 0; i < n; i++) window[i] = (float)(a * (1 - Math.Cos(2 * Math.PI * i / n)));
        double binHz = sampleRate / n;
        kLow0 = Math.Max(1, (int)Math.Round(30 / binHz, MidpointRounding.AwayFromZero));
        kLow1 = Math.Max(kLow0 + 2, (int)Math.Round(150 / binHz, MidpointRounding.AwayFromZero));
        kHi1 = Math.Min(n / 2 - 1, (int)Math.Round(9000 / binHz, MidpointRounding.AwayFromZero));
        cap = (int)(OdfRate * 8) + 8;
        odf = new float[cap]; odfLin = new float[cap];
        lagMin = (int)Math.Floor(OdfRate * 60 / 180) - 1;
        lagMax = (int)Math.Ceiling(OdfRate * 60 / 60) + 1;
        acf = new float[2 * lagMax + 4];
        acfWindow = (int)(OdfRate * 6);
        estimateEvery = Math.Max(1, (int)(OdfRate * 0.25));
    }

    public void Reset()
    {
        Array.Clear(ring); Array.Clear(prevLog); Array.Clear(odf);
        ringPos = pending = total = odfHead = frames = 0; lastFrameTime = 0;
        low1 = low2 = lowMean = lowVar = lowPeak = 0;
        hitCount = 0; hitStrength = 0; hitTime = -1e9;
        eSmooth = bSmooth = ePeak = bPeak = 0; silentFrames = 0;
        bpm = conf = cand = 0; candRuns = 0; anchor = 0; haveAnchor = false; sinceEstimate = 0;
        latest = new BeatState();
    }

    /// <summary>Feed mono samples. <paramref name="endTime"/> is the time of the end of this chunk (any clock).</summary>
    public void Process(ReadOnlySpan<float> p, double endTime)
    {
        int count = p.Length;
        if (count <= 0) return;
        int finalTotal = total + count;
        int i = 0;
        while (i < count)
        {
            int take = Math.Min(count - i, hop - pending);
            for (int j = 0; j < take; j++)
            {
                ring[ringPos] = p[i + j];
                ringPos++; if (ringPos == n) ringPos = 0;
            }
            i += take; pending += take;
            if (pending == hop)
            {
                pending = 0;
                int consumed = total + i;
                int centre = consumed - n / 2;   // time of the window centre
                double t = endTime - (double)(finalTotal - centre) / SampleRate - OnsetDelay;
                Frame(t);
            }
        }
        total = finalTotal;
        latest = MakeState(endTime);
    }

    // MARK: per frame

    void Frame(double t)
    {
        int first = n - ringPos;
        Array.Copy(ring, ringPos, lin, 0, first);
        Array.Copy(ring, 0, lin, first, ringPos);
        float rms;
        {
            float s = 0;
            for (int k = n - hop; k < n; k++) s += lin[k] * lin[k];
            rms = MathF.Sqrt(s / hop);
        }
        for (int k = 0; k < n; k++) lin[k] *= window[k];
        fft.RealMagnitudes(lin, mag);   // |X[k]| * 2, k = 0..n/2-1 (vDSP_fft_zrip + vDSP_zvabs scaling)

        bool silent = rms < 1e-3f;
        silentFrames = silent ? silentFrames + 1 : 0;
        float norm = 1.0f / n;
        float lowFlux = 0, hiFlux = 0, bassSq = 0;
        for (int k = 1; k <= kHi1; k++)
        {
            float m = mag[k] * norm;
            float l = MathF.Log(1 + 400 * m);
            float d = l - prevLog[k];
            prevLog[k] = l;
            if (d > 0)
            {
                if (k >= kLow0 && k < kLow1) lowFlux += d; else if (k >= kLow1) hiFlux += d;
            }
            if (k >= kLow0 && k < kLow1) bassSq += m * m;
        }
        float nLow = kLow1 - kLow0, nHi = Math.Max(1, kHi1 - kLow1);
        float lowV = silent ? 0 : lowFlux / nLow;
        float v = silent ? 0 : lowV + 0.2f * hiFlux / nHi * 4;
        odf[odfHead] = v;
        odfHead++; if (odfHead == cap) odfHead = 0;
        frames++;
        lastFrameTime = t;

        UpdateHits(lowV, t);
        UpdateLevels(rms, MathF.Sqrt(bassSq));

        sinceEstimate++;
        if (sinceEstimate >= estimateEvery)
        {
            sinceEstimate = 0;
            Estimate();
        }
    }

    void UpdateHits(float v, double t)
    {
        float dt = (float)(1 / OdfRate);
        float a = 1 - MathF.Exp(-dt / 1.5f);
        lowMean += a * (v - lowMean);
        float d = v - lowMean;
        lowVar += a * (d * d - lowVar);
        lowPeak = Math.Max(v, lowPeak * MathF.Exp(-dt * 0.693f / 6));
        float thr = lowMean + 2.0f * MathF.Sqrt(lowVar);
        // low1 was the previous frame: a peak if it beats both neighbours
        if (low1 > low2 && low1 >= v && low1 > thr && low1 > 0.2f * lowPeak && low1 > 0.01f)
        {
            double ht = t - 1 / OdfRate;
            if (ht - hitTime > 0.2)
            {
                hitCount++;
                hitTime = ht;
                hitStrength = Math.Min(1, low1 / Math.Max(lowPeak, 1e-6f));
            }
        }
        low2 = low1; low1 = v;
    }

    void UpdateLevels(double rms, double bass)
    {
        double dt = 1 / OdfRate;
        static void Follow(ref double s, double x, double dt)
        {
            double tc = x > s ? 0.04 : 0.35;
            s += (1 - Math.Exp(-dt / tc)) * (x - s);
        }
        Follow(ref eSmooth, rms, dt); Follow(ref bSmooth, bass, dt);
        double decay = Math.Exp(-dt * 0.693 / 12);
        ePeak = Math.Max(eSmooth, ePeak * decay); bPeak = Math.Max(bSmooth, bPeak * decay);
    }

    // MARK: tempo and phase (every ~0.25 s)

    void Estimate()
    {
        int nFrames = Math.Min(frames, acfWindow);
        if (nFrames < (int)(OdfRate * 2.5)) return;
        int start = odfHead - nFrames;
        if (start < 0) start += cap;
        int firstPart = Math.Min(nFrames, cap - start);
        Array.Copy(odf, start, odfLin, 0, firstPart);
        if (firstPart < nFrames) Array.Copy(odf, 0, odfLin, firstPart, nFrames - firstPart);
        float mean = 0;
        for (int k = 0; k < nFrames; k++) mean += odfLin[k];
        mean /= nFrames;
        float zero = 0;
        for (int k = 0; k < nFrames; k++) { odfLin[k] -= mean; zero += odfLin[k] * odfLin[k]; }
        float var0 = zero / nFrames;
        if (!(var0 > 1e-8f) || silentFrames >= (int)(OdfRate * 0.5) || !(eSmooth > 0.02 * ePeak))
        {
            conf *= 0.5;
            if (conf < 0.02) conf = 0;
            PublishGrid(null);
            return;
        }
        int maxLag = Math.Min(2 * lagMax + 2, nFrames - (int)(OdfRate * 1.0));
        for (int l = lagMin - 1; l <= maxLag; l++)
        {
            float d = 0;
            int len = nFrames - l;
            for (int k = 0; k < len; k++) d += odfLin[k] * odfLin[k + l];
            acf[l] = d / len / var0;
        }
        // score and pick
        float bestScore = -1; int bestLag = 0;
        for (int lag = lagMin; lag <= lagMax; lag++)
        {
            if (!(2 * lag + 2 <= maxLag)) continue;
            double tempo = 60 * OdfRate / lag;
            if (tempo < 58 || tempo > 182) continue;
            float s = Score(lag);
            if (!(acf[lag] >= acf[lag - 1] && acf[lag] >= acf[lag + 1])) continue;   // local peak of a(t)
            double o = Math.Log2(tempo / 130) / 0.75;
            float prior = (float)Math.Exp(-0.5 * o * o);
            float ws = s * prior;
            if (ws > bestScore) { bestScore = ws; bestLag = lag; }
        }
        if (bestLag <= 0) { conf *= 0.7; PublishGrid(null); return; }
        // parabolic refinement of the combined score
        float y0 = Score(bestLag - 1), y1 = Score(bestLag), y2 = Score(bestLag + 1);
        float den = y0 - 2 * y1 + y2;
        double delta = 0;
        if (den < -1e-9f) { delta = 0.5f * (y0 - y2) / den; delta = Math.Max(-1, Math.Min(1, delta)); }
        double tempoR = 60 * OdfRate / (bestLag + delta);
        double a1 = acf[bestLag];
        double raw = Math.Max(0, Math.Min(1, (a1 - 0.08) / 0.4));
        conf += 0.5 * (raw - conf);

        // tempo tracking with hysteresis: small differences are followed, big jumps need 3 agreeing estimates
        if (bpm == 0)
        {
            bpm = tempoR; cand = 0; candRuns = 0;
        }
        else if (Math.Abs(tempoR / bpm - 1) < 0.06)
        {
            bpm += 0.35 * (tempoR - bpm); cand = 0; candRuns = 0;
        }
        else
        {
            if (cand > 0 && Math.Abs(tempoR / cand - 1) < 0.05) { candRuns++; cand = tempoR; } else { cand = tempoR; candRuns = 1; }
            if (candRuns >= 3) { bpm = cand; cand = 0; candRuns = 0; haveAnchor = haveAnchor && conf > 0.5; }
        }
        // phase: comb over the newest beats
        double P = OdfRate * 60 / bpm;
        int bestPhi = 0; float best = float.NegativeInfinity;
        int nPhi = (int)Math.Ceiling(P);
        for (int phi = 0; phi < nPhi; phi++)
        {
            float s = Comb(phi, P, nFrames);
            if (s > best) { best = s; bestPhi = phi; }
        }
        float c0 = Comb(bestPhi - 1, P, nFrames);
        float c2 = Comb(bestPhi + 1, P, nFrames);
        float dn = c0 - 2 * best + c2;
        double dphi = 0;
        if (dn < -1e-9f) dphi = Math.Max(-1, Math.Min(1, (double)(0.5f * (c0 - c2) / dn)));
        double measured = lastFrameTime - (bestPhi + dphi) / OdfRate;
        PublishGrid(measured);
    }

    float Score(int lag) => acf[lag] + 0.5f * acf[2 * lag];

    /// <summary>Weighted sum of the ODF at phi, phi+P, phi+2P ... frames before the newest frame.</summary>
    float Comb(double phi, double period, int nFrames)
    {
        float s = 0, w = 1;
        for (int k = 0; k < 8; k++)
        {
            double pos = (nFrames - 1) - phi - k * period;
            if (pos < 1) break;
            int i0 = (int)pos;
            float f = (float)(pos - i0);
            s += w * (odfLin[i0] * (1 - f) + odfLin[Math.Min(i0 + 1, nFrames - 1)] * f);
            w *= 0.85f;
        }
        return s;
    }

    void PublishGrid(double? newMeasure)
    {
        if (!(bpm > 0)) return;
        double period = 60 / bpm;
        if (newMeasure is { } m)
        {
            if (!haveAnchor || conf < 0.15)
            {
                anchor = m; haveAnchor = true;
            }
            else
            {
                double g = anchor + Math.Round((m - anchor) / period, MidpointRounding.AwayFromZero) * period;
                double err = m - g;
                anchor = g + (conf > 0.4 ? 0.3 : 0.1) * err;
            }
        }
    }

    BeatState MakeState(double now)
    {
        double lastBeat = 0;
        if (haveAnchor && bpm > 0)
        {
            double period = 60 / bpm;
            double k = Math.Floor((now - anchor) / period);
            lastBeat = anchor + k * period;
        }
        const double floorRms = 0.02;
        return new BeatState
        {
            Bpm = bpm,
            Confidence = conf,
            Stamp = now,
            LastBeatTime = lastBeat,
            Energy = silentFrames > 8 ? 0 : Math.Max(0, Math.Min(1, eSmooth / Math.Max(ePeak, floorRms))),
            Bass = silentFrames > 8 ? 0 : Math.Max(0, Math.Min(1, bSmooth / Math.Max(bPeak, floorRms * 0.5))),
            HitCount = hitCount, HitStrength = hitStrength, HitTime = hitTime,
        };
    }

    /// <summary>In-place iterative radix-2 complex FFT used for a real input of length N (zero imaginary part).</summary>
    sealed class Fft
    {
        readonly int size;
        readonly double[] re, im, cos, sin;
        readonly int[] rev;

        public Fft(int size)
        {
            this.size = size;
            re = new double[size]; im = new double[size];
            cos = new double[size / 2]; sin = new double[size / 2];
            for (int i = 0; i < size / 2; i++) { cos[i] = Math.Cos(2 * Math.PI * i / size); sin[i] = -Math.Sin(2 * Math.PI * i / size); }
            rev = new int[size];
            int bits = (int)Math.Log2(size);
            for (int i = 0; i < size; i++)
            {
                int r = 0;
                for (int b = 0; b < bits; b++) if ((i & (1 << b)) != 0) r |= 1 << (bits - 1 - b);
                rev[i] = r;
            }
        }

        /// <summary>mag[k] = 2 |DFT(x)[k]| for k in 0..N/2-1 (vDSP's real forward transform is scaled by 2).</summary>
        public void RealMagnitudes(float[] x, float[] mag)
        {
            for (int i = 0; i < size; i++) { re[rev[i]] = x[i]; im[rev[i]] = 0; }
            for (int len = 2; len <= size; len <<= 1)
            {
                int half = len >> 1, step = size / len;
                for (int s = 0; s < size; s += len)
                {
                    for (int j = 0; j < half; j++)
                    {
                        double wr = cos[j * step], wi = sin[j * step];
                        int a = s + j, b = a + half;
                        double tr = re[b] * wr - im[b] * wi, ti = re[b] * wi + im[b] * wr;
                        re[b] = re[a] - tr; im[b] = im[a] - ti;
                        re[a] += tr; im[a] += ti;
                    }
                }
            }
            for (int k = 0; k < size / 2; k++) mag[k] = (float)(2 * Math.Sqrt(re[k] * re[k] + im[k] * im[k]));
        }
    }
}
