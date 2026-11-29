using System.Diagnostics;
using Pengu.Core;
using Pengu.Core.Music;
using Xunit;

namespace Pengu.Tests;

/// <summary>
/// Port of Tests/BeatTests.swift: the beat analyzer on synthetic music (tempo, phase, silence, noise, 44.1 kHz, tempo
/// sweep, cost) and the BeatDancer pose. The Mac has no golden file for this (vDSP FFT); the thresholds are the Mac test's.
/// Part B (blend with the fixed dance clip) needs the "dance" clip from phase 5; until then it blends with a neutral pose.
/// </summary>
[Collection("timing")]
public class BeatTests(ITestOutputHelper log)
{
    /// <summary>
    /// The Mac's cost check (mean &lt; 5 % of real time, worst buffer &lt; 50 % of its duration), same thresholds. Runs alone
    /// (no parallel tests stealing the core) after a warm-up pass: the Swift analyzer is compiled ahead of time, the C# one
    /// is JIT-compiled and tiered up during its first calls, which is not what the capture thread sees once running.
    /// </summary>
    [Fact]
    public void AnalyzerCostIsRealTimeSafe()
    {
        lock (TimingGate.Lock)
        {
            const double sr = 48000;
            const int chunk = 1024;
            var rng = new Rng();
            var r = Track(120, 40, 0, sr, rng);
            var warm = new BeatAnalyzer(sr);
            for (int i = 0; i + chunk <= r.Samples.Length / 2; i += chunk) warm.Process(r.Samples.AsSpan(i, chunk), (double)(i + chunk) / sr);
            var an = new BeatAnalyzer(sr);
            var cost = new List<double>();
            for (int i = 0; i + chunk <= r.Samples.Length; i += chunk)
            {
                long a = Stopwatch.GetTimestamp();
                an.Process(r.Samples.AsSpan(i, chunk), (double)(i + chunk) / sr);
                cost.Add(Stopwatch.GetElapsedTime(a).TotalMicroseconds);
            }
            var sorted = cost.OrderBy(c => c).ToList();
            double mean = cost.Average(), budget = chunk / sr * 1e6;
            log.WriteLine($"timing: {cost.Count} buffers: mean {mean:F1} us, p99 {sorted[(int)(sorted.Count * 0.99)]:F1} us, max {sorted[^1]:F1} us ({mean / budget * 100:F2}% of real time)");
            Assert.True(mean < 0.05 * budget, $"mean analysis cost < 5% of real time ({mean:F1} us)");
            Assert.True(sorted[^1] < 0.5 * budget, $"worst buffer < 50% of the buffer duration ({sorted[^1]:F1} us)");
        }
    }

    sealed class Rng
    {
        ulong s = 0x1234_5678_9ABC_DEF1;
        public float Next()
        {
            unchecked { s = s * 6364136223846793005UL + 1442695040888963407UL; }
            return (float)((long)(s >> 11) % 2_000_001) / 1_000_000 - 1;
        }
    }

    static (float[] Samples, List<double> Beats) Track(double bpm, double seconds, double startAt, double sr, Rng rng, bool snare = true, float noise = 0.02f)
    {
        int n = (int)(seconds * sr);
        var o = new float[n];
        double period = 60 / bpm;
        var beats = new List<double>();
        for (int k = 0; ; k++)
        {
            double tb = k * period;
            if (tb >= seconds - 0.2) break;
            beats.Add(startAt + tb);
            int i0 = (int)(tb * sr);
            int kl = (int)(0.18 * sr);
            double phase = 0;
            for (int j = 0; j < kl; j++)
            {
                if (i0 + j >= n) continue;
                double t = j / sr;
                double f = 50 + 100 * Math.Exp(-t * 30);
                phase += 2 * Math.PI * f / sr;
                o[i0 + j] += (float)(0.8 * Math.Exp(-t * 22) * Math.Sin(phase));
            }
            if (snare && k % 2 == 1)
            {
                int sl = (int)(0.12 * sr);
                for (int j = 0; j < sl; j++) { if (i0 + j >= n) continue; o[i0 + j] += 0.25f * (float)Math.Exp(-j / sr * 30) * rng.Next(); }
            }
            for (int h = 0; h < 2; h++)
            {
                int ih = i0 + (int)(h * period / 2 * sr);
                int hl = (int)(0.025 * sr);
                float prev = 0;
                for (int j = 0; j < hl; j++)
                {
                    if (ih + j >= n) continue;
                    float x = rng.Next(); o[ih + j] += 0.12f * (x - prev) * (float)Math.Exp(-j / sr * 120); prev = x;
                }
            }
        }
        for (int i = 0; i < n; i++) o[i] += noise * rng.Next();
        return (o, beats);
    }

    static double Nearest(double t, List<double> beats) => beats.Count == 0 ? double.NaN : beats.MinBy(b => Math.Abs(b - t));

    [Fact]
    public void AnalyzerFindsTempoAndPhase()
    {
        const double sr = 48000;
        var rng = new Rng();
        var an = new BeatAnalyzer(sr);
        var segs = new (string Label, double Bpm, double Seconds)[] { ("90", 90, 22), ("120", 120, 22), ("140", 140, 22), ("silence", 0, 8), ("tempo change to 105", 105, 22) };
        var all = new List<float>();
        var segStart = new List<double>();
        var trueBeats = new List<List<double>>();
        double t0 = 0;
        foreach (var s in segs)
        {
            segStart.Add(t0);
            if (s.Bpm == 0)
            {
                var x = new float[(int)(s.Seconds * sr)];
                for (int i = 0; i < x.Length; i++) x[i] = 0.002f * rng.Next();
                all.AddRange(x); trueBeats.Add([]);
            }
            else
            {
                var r = Track(s.Bpm, s.Seconds, t0, sr, rng);
                all.AddRange(r.Samples); trueBeats.Add(r.Beats);
            }
            t0 += s.Seconds;
        }
        var samples = all.ToArray();
        var states = new List<(double T, BeatState S)>();
        const int chunk = 1024;
        double nextPoll = 0;
        bool nan = false;
        for (int i = 0; i + chunk <= samples.Length; i += chunk)
        {
            double end = (double)(i + chunk) / sr;
            an.Process(samples.AsSpan(i, chunk), end);
            if (end >= nextPoll) { states.Add((end, an.State)); nextPoll = end + 1.0 / 30; }
            var st = an.State;
            foreach (double v in new[] { st.Bpm, st.Confidence, st.Energy, st.Bass, st.LastBeatTime, st.Stamp, st.HitStrength })
                if (!double.IsFinite(v)) nan = true;
        }
        Assert.False(nan, "no NaN/inf in any BeatState field");

        var fails = new List<string>();
        for (int si = 0; si < segs.Length; si++)
        {
            var s = segs[si];
            if (s.Bpm <= 0) continue;
            double a = segStart[si], b = a + s.Seconds;
            var lk = states.FirstOrDefault(x => x.T >= a && x.T < b && Math.Abs(x.S.Bpm / s.Bpm - 1) < 0.03 && x.S.Confidence >= 0.4);
            double lockT = lk.T > 0 ? lk.T - a : double.PositiveInfinity;
            var win = states.Where(x => x.T >= b - 6 && x.T < b - 0.3).ToList();
            double maxDev = win.Max(x => Math.Abs(x.S.Bpm / s.Bpm - 1));
            var errs = win.Select(w => w.S.LastBeatTime - Nearest(w.S.LastBeatTime, trueBeats[si])).ToList();
            double maxAbs = errs.Max(Math.Abs);
            log.WriteLine($"[{s.Label} BPM] lock-in after {lockT:F1} s, worst BPM error {maxDev * 100:F2}%, conf min {win.Min(x => x.S.Confidence):F2}, phase mean abs {errs.Average(Math.Abs) * 1000:F1} ms, bias {errs.Average() * 1000:+0.0;-0.0} ms, max {maxAbs * 1000:F1} ms");
            if (!(maxDev < 0.03)) fails.Add($"{s.Label}: BPM within 3% (worst {maxDev * 100:F2}%)");
            if (!win.All(x => x.S.Confidence >= 0.4)) fails.Add($"{s.Label}: confidence >= 0.4");
            if (!(lockT < 12)) fails.Add($"{s.Label}: lock-in under 12 s ({lockT:F1})");
            if (!(maxAbs < 0.06)) fails.Add($"{s.Label}: beat phase within 60 ms ({maxAbs * 1000:F1} ms)");
        }
        {
            double a = segStart[3], b = a + segs[3].Seconds;
            var sil = states.Where(x => x.T >= a + 3 && x.T < b).ToList();
            if (sil.Count == 0 || !sil.All(x => x.S.Confidence < 0.1)) fails.Add("silence: confidence low after 3 s");
            if (!sil.All(x => x.S.Energy < 0.05)) fails.Add("silence: energy ~ 0");
            var live = states.Where(x => x.T >= segStart[2] + 10 && x.T < segStart[3]).ToList();
            if (!(live.Max(x => x.S.Energy) > 0.4)) fails.Add("music: energy reaches > 0.4");
            if (!(live[^1].S.HitCount > 10)) fails.Add("music: bass hits counted");
        }
        Assert.True(fails.Count == 0, string.Join("\n", fails));
    }

    [Fact]
    public void NoiseDoesNotLockAnd441Works()
    {
        const double sr = 48000;
        var rng = new Rng();
        // skip the same random draws as the Mac test would not matter: each part is self-contained
        var an2 = new BeatAnalyzer(sr);
        var noise = new float[(int)(15 * sr)];
        for (int k = 0; k < noise.Length; k++) noise[k] = 0.1f * rng.Next();
        double maxConf = 0;
        for (int j = 0; j + 1024 <= noise.Length; j += 1024)
        {
            an2.Process(noise.AsSpan(j, 1024), (double)(j + 1024) / sr);
            if (j > (int)(6 * sr)) maxConf = Math.Max(maxConf, an2.State.Confidence);
        }
        Assert.True(maxConf < 0.3, $"steady white noise: confidence stays low (max {maxConf:F2})");

        const double sr2 = 44100;
        var an3 = new BeatAnalyzer(sr2);
        var r3 = Track(128, 16, 0, sr2, rng);
        var s3 = new BeatState();
        for (int k3 = 0; k3 + 512 <= r3.Samples.Length;)
        {
            an3.Process(r3.Samples.AsSpan(k3, 512), (double)(k3 + 512) / sr2);
            k3 += 512;
            if (k3 / sr2 < 14.0) s3 = an3.State;
        }
        double e3 = Math.Abs(s3.LastBeatTime - Nearest(s3.LastBeatTime, r3.Beats));
        Assert.True(Math.Abs(s3.Bpm / 128 - 1) < 0.03 && s3.Confidence > 0.4, $"44.1 kHz, 512-sample chunks: 128 BPM -> {s3.Bpm:F1} (conf {s3.Confidence:F2})");
        Assert.True(e3 < 0.06, $"44.1 kHz phase error {e3 * 1000:F1} ms");
    }

    [Fact]
    public void TempoSweepFromColdStart()
    {
        const double sr = 48000;
        var rng = new Rng();
        var bad = new List<string>();
        foreach (double bpm in new[] { 65.0, 75, 85, 100, 110, 128, 150, 160, 175 })
        {
            var a = new BeatAnalyzer(sr);
            var r = Track(bpm, 20, 0, sr, rng);
            double worst = 0, worstPh = 0;
            for (int q = 0; q + 1024 <= r.Samples.Length;)
            {
                a.Process(r.Samples.AsSpan(q, 1024), (double)(q + 1024) / sr);
                q += 1024;
                double t = q / sr;
                if (t > 12 && t < 18)
                {
                    worst = Math.Max(worst, Math.Abs(a.State.Bpm / bpm - 1));
                    worstPh = Math.Max(worstPh, Math.Abs(a.State.LastBeatTime - Nearest(a.State.LastBeatTime, r.Beats)));
                }
            }
            log.WriteLine($"sweep {bpm:F0} BPM: worst BPM error {worst * 100:F2}%, worst phase error {worstPh * 1000:F1} ms");
            if (worst >= 0.03 || worstPh >= 0.06) bad.Add($"{bpm:F0}");
        }
        Assert.True(bad.Count == 0, "tempo sweep 65-175 BPM all within 3% and 60 ms (bad: " + string.Join(", ", bad) + ")");
    }

    // MARK: dance pose

    static double[] Channels(ReactionPose p) =>
    [
        p.HeadYaw, p.HeadPitch, p.HeadRoll, p.HappyEyes, p.FlipperRaiseL, p.FlipperRaiseR, p.FlipperSwingL, p.FlipperSwingR,
        p.Squash, p.BodyLean, p.RootX, p.RootY, p.RootRoll, p.RootYaw, p.FeetRotL, p.FeetRotR, p.FeetLiftL, p.FeetLiftR,
    ];

    static BeatState Beat(double now, double bpm, double conf, double anchor, double energy = 0.7, int hits = 0, double hitTime = 0)
    {
        double per = 60 / bpm;
        return new BeatState
        {
            Bpm = bpm, Confidence = conf, Stamp = now, Energy = energy, Bass = energy,
            LastBeatTime = anchor + Math.Floor((now - anchor) / per) * per,
            HitCount = hits, HitStrength = hits > 0 ? 0.9 : 0, HitTime = hitTime,
        };
    }

    [Fact]
    public void DancePoseSteadyLock()
    {
        const double dt = 1.0 / 30;
        var d = new BeatDancer();
        var prev = Channels(ReactionPose.Neutral);
        double maxStep = 0, minY = 1, hopSeen = 0, lockT = -1;
        bool bad = false;
        var maxAbs = new double[18];
        for (int f = 0; f < 30 * 40; f++)
        {
            double t = f * dt;
            int hits = (int)(t / 2);
            var p = d.Update(dt, t, Beat(t, 120, 0.9, 0.123, hits: hits, hitTime: hits * 2), true);
            var c = Channels(p);
            if (c.Any(v => !double.IsFinite(v))) bad = true;
            if (d.Lock >= 0.999 && lockT < 0) lockT = t;
            if (t > 5)
            {
                for (int i = 0; i < c.Length; i++) { maxAbs[i] = Math.Max(maxAbs[i], Math.Abs(c[i])); maxStep = Math.Max(maxStep, Math.Abs(c[i] - prev[i])); }
                minY = Math.Min(minY, p.RootY); hopSeen = Math.Max(hopSeen, p.RootY);
            }
            prev = c;
        }
        Assert.False(bad);
        Assert.True(lockT > 0 && lockT < 3, $"lock reaches 1 after {lockT:F1} s");
        Assert.True(maxAbs[10] < 0.05 && maxAbs[11] < 0.12 && maxAbs[12] < 0.15 && maxAbs[8] < 0.12 && maxAbs[1] < 0.15 && maxAbs[2] < 0.15 && maxAbs[0] < 0.15, "body channels bounded");
        Assert.True(maxAbs[4] < 1.2 && maxAbs[5] < 1.2 && maxAbs[6] < 0.5 && maxAbs[14] < 0.3 && maxAbs[16] < 0.06, "flippers and feet bounded");
        Assert.True(minY > -0.001, $"never sinks below rest (min rootY {minY:F4}, max {hopSeen:F3})");
        Assert.True(maxStep < 0.12, $"no jumps at 30 fps, largest single-frame change {maxStep:F3}");

        // timing: the crouch (most negative squash within each beat) lands lead plus a little before the true beat
        var dd = new BeatDancer();
        var offs = new List<double>();
        const double h = 1.0 / 240;
        (double Y, double T) best = (1.0, 0.0);
        static int Cyc(double tt) => (int)Math.Floor((tt - 0.123 + 0.25) / 0.5);
        for (int f = 0; f < 240 * 20; f++)
        {
            double tt = f * h;
            double y = dd.Update(h, tt, Beat(tt, 120, 0.9, 0.123), true).Squash;
            if (tt > 8)
            {
                int cyc = Cyc(tt);
                if (y < best.Y && cyc == Cyc(best.T)) best = (y, tt);
                else if (cyc != Cyc(best.T))
                {
                    if (best.Y < 0) offs.Add(best.T - (0.123 + 0.5 * (cyc - 1)));
                    best = (y, tt);
                }
            }
        }
        double mo = offs.Count == 0 ? 9 : offs.Average();
        Assert.True(offs.Count > 10 && mo < 0.0 && mo > -0.1, $"crouch lands {mo * 1000:F0} ms before the true beat");
    }

    [Fact]
    public void DancePoseBlendDriftAndGate()
    {
        const double dt = 1.0 / 30;
        // B: blend continuity (with a neutral stand-in for the phase 5 dance clip)
        var d = new BeatDancer();
        var prevMix = Channels(ReactionPose.Neutral);
        double mixStep = 0, lockWhenOff = 1;
        bool sawBlend = false;
        for (int f = 0; f < 30 * 24; f++)
        {
            double t = f * dt;
            double conf = t >= 4 && t < 14 ? 0.85 : 0.1;
            var bp = d.Update(dt, t, Beat(t, 124, conf, 0.3), true);
            var mix = ReactionPoseMix.Mixed(ReactionPose.Neutral, bp, d.Lock);
            var cm = Channels(mix);
            if (d.Lock > 0.05 && d.Lock < 0.95) sawBlend = true;
            if (f > 0) for (int i = 0; i < cm.Length; i++) mixStep = Math.Max(mixStep, Math.Abs(cm[i] - prevMix[i]));
            prevMix = cm;
            if (t > 22) lockWhenOff = d.Lock;
        }
        Assert.True(sawBlend, "lock ramps through intermediate values");
        Assert.True(mixStep <= 1.6 * 0.05 + 0.04, $"blend: no channel jumps (largest single-frame change {mixStep:F3})");
        Assert.True(lockWhenOff < 0.01, "falls back after confidence drops");

        // C: tempo drift and a 0.3-beat phase slip stay smooth
        d = new BeatDancer();
        var prev = Channels(ReactionPose.Neutral);
        double anchor = 0.3, driftStep = 0;
        for (int f = 0; f < 30 * 30; f++)
        {
            double t = f * dt;
            double bpm = 124 + 7 * Math.Min(1, Math.Max(0, (t - 10) / 10));
            if (f == 30 * 20) anchor += 0.3 * 60 / bpm;
            var c = Channels(d.Update(dt, t, Beat(t, bpm, 0.8, anchor), true));
            if (t > 5) for (int i = 0; i < c.Length; i++) driftStep = Math.Max(driftStep, Math.Abs(c[i] - prev[i]));
            prev = c;
        }
        Assert.True(driftStep < 0.12, $"drift stays smooth (largest step {driftStep:F3})");

        // D: gating
        d = new BeatDancer();
        for (int f = 0; f < 30 * 6; f++) { double t = f * dt; d.Update(dt, t, Beat(t, 120, 0.9, 0), true); }
        double before = d.Lock;
        for (int f = 0; f < 15; f++) { double t = 6 + f * dt; d.Update(dt, t, Beat(t, 120, 0.05, 0), true); }
        Assert.True(before > 0.99 && d.Lock > 0.99, "a 0.5 s confidence dip keeps the beat dance");
        for (int f = 0; f < 20; f++) { double t = 6.5 + f * dt; d.Update(dt, t, Beat(t, 120, 0.9, 0), false); }
        Assert.True(d.Lock < 0.05, "inactive drops it within ~0.6 s");
    }
}

/// <summary>Timing tests run in their own non-parallel collection.</summary>
[CollectionDefinition("timing", DisableParallelization = true)]
public sealed class TimingCollection { }

static class TimingGate { public static readonly object Lock = new(); }
