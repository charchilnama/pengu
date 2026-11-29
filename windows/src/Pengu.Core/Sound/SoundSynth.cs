namespace Pengu.Core.Sound;

/// <summary>
/// Port of Sources/Pengu/Sound/SoundSynth.swift: Pengu's original sound effects, synthesized from maths (no samples).
/// Pure and deterministic: <see cref="Samples"/> returns mono float samples at <see cref="SampleRate"/>, peak &lt;= <see cref="PeakLevel"/>.
/// Same operation order and the same Double/Float split as the Swift code (the oscillators run in double, the buffers are
/// float), so the result matches the Mac within the README's synthesis tolerances.
/// </summary>
public static class SoundSynth
{
    public const double SampleRate = 44_100.0;
    public const float PeakLevel = 0.85f;

    public static float[] Samples(SoundId id)
    {
        float[] o = id switch
        {
            SoundId.Chirp => Mix([(ChirpNote(1500, 2300, 0.085), 0), (ChirpNote(1800, 2800, 0.1), 0.095)]),
            SoundId.Chime => Mix([(Bell(1046.5, 0.9), 0), (Bell(1568.0, 0.95), 0.13)]),
            SoundId.Attention => Mix([(Soft(880, 0.16), 0), (Soft(1174.7, 0.22), 0.14)]),
            SoundId.Blip => Blip(),
            SoundId.Whoosh => Whoosh(),
            SoundId.Thud => Thud(),
            SoundId.Pop => Pop(),
            _ => Step(),
        };
        return Finish(o);
    }

    static int Count(double dur) => (int)(dur * SampleRate);

    /// <summary>Rising sine chirp with a faint octave and a smooth envelope.</summary>
    static float[] ChirpNote(double f0, double f1, double dur)
    {
        int n = Count(dur); double phase = 0;
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = (double)i / n;
            phase += 2 * Math.PI * (f0 + (f1 - f0) * t) / SampleRate;
            double env = Math.Sin(Math.PI * Math.Min(t, 1)) * (1 - 0.3 * t);
            o[i] = (float)((Math.Sin(phase) + 0.18 * Math.Sin(2 * phase)) * env * 0.7);
        }
        return o;
    }

    /// <summary>Soft bell: fundamental + inharmonic partials, fast attack, exponential decay.</summary>
    static float[] Bell(double freq, double dur)
    {
        int n = Count(dur);
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = i / SampleRate;
            double a = Math.Min(t / 0.006, 1);
            double s = Math.Sin(2 * Math.PI * freq * t) * Math.Exp(-t * 4.2)
                     + 0.28 * Math.Sin(2 * Math.PI * freq * 2.76 * t) * Math.Exp(-t * 7.5)
                     + 0.1 * Math.Sin(2 * Math.PI * freq * 5.4 * t) * Math.Exp(-t * 12);
            o[i] = (float)(s * a * 0.6);
        }
        return o;
    }

    /// <summary>Gentle tone with slow attack and release (no click, no sting).</summary>
    static float[] Soft(double freq, double dur)
    {
        int n = Count(dur);
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = (double)i / n;
            double env = Math.Pow(Math.Sin(Math.PI * t), 1.4);
            double ph = 2 * Math.PI * freq * i / SampleRate;
            o[i] = (float)((Math.Sin(ph) + 0.12 * Math.Sin(2 * ph)) * env * 0.6);
        }
        return o;
    }

    /// <summary>Surprised blip: quick rise then a slightly longer fall.</summary>
    static float[] Blip()
    {
        int up = Count(0.06), down = Count(0.11); double phase = 0;
        var o = new float[up + down];
        for (int i = 0; i < up + down; i++)
        {
            double f, env;
            if (i < up) { double t = (double)i / up; f = 600 + 700 * t; env = Math.Min(t * 6, 1); }
            else { double t = (double)(i - up) / down; f = 1300 - 800 * t; env = 1 - t; }
            phase += 2 * Math.PI * f / SampleRate;
            o[i] = (float)((Math.Sin(phase) + 0.2 * Math.Sin(3 * phase)) * env * env * 0.6);
        }
        return o;
    }

    /// <summary>Air whoosh: deterministic noise through a sweeping one-pole low-pass, swelling then fading.</summary>
    static float[] Whoosh()
    {
        int n = Count(0.5); var rng = new Lcg(0x9E37); double lp = 0, lp2 = 0;
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = (double)i / n;
            double cutoff = 350 + 2600 * Math.Sin(Math.PI * t);
            double a = 1 - Math.Exp(-2 * Math.PI * cutoff / SampleRate);
            lp += a * (rng.Next() * 2 - 1 - lp); lp2 += a * (lp - lp2);
            double env = Math.Pow(Math.Sin(Math.PI * t), 1.6);
            o[i] = (float)(lp2 * env * 2.2);
        }
        return o;
    }

    /// <summary>Soft landing thud: low sine dropping in pitch plus a very short muffled click.</summary>
    static float[] Thud()
    {
        int n = Count(0.26); double phase = 0; var rng = new Lcg(0xB10C); double lp = 0;
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = i / SampleRate;
            phase += 2 * Math.PI * (48 + 80 * Math.Exp(-t * 26)) / SampleRate;
            double a = Math.Min(t / 0.003, 1);
            lp += 0.08 * (rng.Next() * 2 - 1 - lp);
            double click = lp * Math.Exp(-t * 90) * 1.4;
            o[i] = (float)((Math.Sin(phase) * Math.Exp(-t * 15) + click) * a * 0.9);
        }
        return o;
    }

    /// <summary>Pop: very short upward sweep, snappy decay, a tiny sparkle on top.</summary>
    static float[] Pop()
    {
        int n = Count(0.2); double phase = 0;
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = i / SampleRate;
            phase += 2 * Math.PI * (260 + 900 * (1 - Math.Exp(-t * 55))) / SampleRate;
            double body = Math.Sin(phase) * Math.Exp(-t * 38);
            double sparkle = Math.Sin(2 * Math.PI * 2600 * t) * Math.Exp(-t * 60) * 0.18;
            o[i] = (float)((body + sparkle) * Math.Min(t / 0.002, 1) * 0.85);
        }
        return o;
    }

    /// <summary>Tiny footstep tap.</summary>
    static float[] Step()
    {
        int n = Count(0.05); double phase = 0;
        var o = new float[n];
        for (int i = 0; i < n; i++)
        {
            double t = i / SampleRate;
            phase += 2 * Math.PI * (150 + 130 * Math.Exp(-t * 70)) / SampleRate;
            o[i] = (float)(Math.Sin(phase) * Math.Exp(-t * 75) * Math.Min(t / 0.001, 1) * 0.8);
        }
        return o;
    }

    static float[] Mix((float[] Buf, double Offset)[] parts)
    {
        int total = parts.Length == 0 ? 0 : parts.Max(p => Count(p.Offset) + p.Buf.Length);
        var o = new float[total];
        foreach (var (buf, offset) in parts)
        {
            int off = Count(offset);
            for (int i = 0; i < buf.Length; i++) o[off + i] += buf[i];
        }
        return o;
    }

    /// <summary>Fade the first and last 3 ms (never a click), then scale so the peak is <see cref="PeakLevel"/>.</summary>
    static float[] Finish(float[] s)
    {
        int fade = Math.Min(Count(0.003), s.Length / 2);
        for (int i = 0; i < fade; i++)
        {
            float g = (float)i / Math.Max(fade, 1);
            s[i] *= g; s[s.Length - 1 - i] *= g;
        }
        float peak = 0;
        foreach (float v in s) peak = Math.Max(peak, Math.Abs(v));
        if (!(peak > 0)) return s;
        float k = PeakLevel / peak;
        for (int i = 0; i < s.Length; i++) s[i] *= k;
        return s;
    }

    struct Lcg(ulong seed)
    {
        ulong state = seed;
        public double Next()
        {
            unchecked { state = state * 6364136223846793005UL + 1442695040888963407UL; }
            return (state >> 11) / (double)(1UL << 53);
        }
    }
}
