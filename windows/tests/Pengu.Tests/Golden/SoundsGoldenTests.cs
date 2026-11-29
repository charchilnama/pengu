using System.Text.Json;
using Pengu.Core;
using Pengu.Core.Sound;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>
/// windows/spec/golden/sounds.json against the C# port (Pengu.Core/Sound). Tolerances from windows/spec/README.md and the
/// file's own "tolerance" block: synthesis count exact, peak abs 1e-3, meanAbs / rms rel 1e-3, decimated samples abs 2e-3,
/// first / last audible index within 8 samples, no NaN, peak &lt;= peakLevel; map and gate gain abs 1e-9, everything else exact.
/// </summary>
public class SoundsGoldenTests
{
    static JsonElement G => Spec.Golden("sounds.json");

    [Fact]
    public void SynthesisMatchesMacStatistics()
    {
        var mm = new Mismatches();
        foreach (var row in G.GetProperty("synth").EnumerateArray())
        {
            string name = row.GetProperty("id").GetString()!;
            var id = SoundIds.FromRaw(name) ?? throw new Exception("unknown sound " + name);
            float[] s = SoundSynth.Samples(id);
            mm.Equal(s.Length, row.GetProperty("count").GetInt32(), $"{name} count");
            float peak = 0; double sumAbs = 0, sumSq = 0; bool finite = true;
            foreach (float v in s)
            {
                if (!float.IsFinite(v)) finite = false;
                peak = Math.Max(peak, Math.Abs(v)); sumAbs += Math.Abs(v); sumSq += (double)v * v;
            }
            mm.Equal(finite, true, $"{name} all finite");
            mm.Equal(peak <= SoundSynth.PeakLevel, true, $"{name} peak <= peakLevel");
            mm.Near(peak, row.GetProperty("peak").GetDouble(), 1e-3, 0, $"{name} peak");
            mm.Near(sumAbs / Math.Max(1, s.Length), row.GetProperty("meanAbs").GetDouble(), 0, 1e-3, $"{name} meanAbs");
            mm.Near(Math.Sqrt(sumSq / Math.Max(1, s.Length)), row.GetProperty("rms").GetDouble(), 0, 1e-3, $"{name} rms");
            int first = Array.FindIndex(s, v => Math.Abs(v) > 1e-4f), last = Array.FindLastIndex(s, v => Math.Abs(v) > 1e-4f);
            mm.Near(first, row.GetProperty("firstAudibleIndex").GetInt32(), 8, 0, $"{name} firstAudibleIndex");
            mm.Near(last, row.GetProperty("lastAudibleIndex").GetInt32(), 8, 0, $"{name} lastAudibleIndex");
            int every = row.GetProperty("decimationStep").GetInt32();
            var dec = Spec.Doubles(row.GetProperty("decimatedSamples"));
            mm.Equal(dec.Length, (s.Length + every - 1) / every, $"{name} decimated count");
            for (int k = 0; k < dec.Length && k * every < s.Length; k++)
                mm.Near(s[k * every], dec[k], 2e-3, 0, $"{name} sample {k * every}");
        }
        mm.AssertNone("sound synthesis");
    }

    static SoundCue Cue(string name)
    {
        var parts = name.Split('_');
        return parts[0] switch
        {
            "poke" => new SoundCue.Poke(),
            "thrown" => new SoundCue.Thrown(double.Parse(parts[1])),
            "landed" => new SoundCue.Landed(double.Parse(parts[1])),
            "bounced" => new SoundCue.Bounced(double.Parse(parts[1])),
            "wallHit" => new SoundCue.WallHit(),
            "ceilingHit" => new SoundCue.CeilingHit(),
            "agentNeedsYou" => new SoundCue.AgentNeedsYou(),
            "agentFinished" => new SoundCue.AgentFinished(),
            "agentError" => new SoundCue.AgentError(),
            "footstep" => new SoundCue.Footstep(),
            "clip" => new SoundCue.Clip(parts[1]),
            _ => throw new Exception("unknown cue " + name),
        };
    }

    [Fact]
    public void SoundMapMatchesMac()
    {
        var mm = new Mismatches();
        int n = 0;
        foreach (var row in G.GetProperty("soundMap").EnumerateArray())
        {
            string cue = row.GetProperty("cue").GetString()!;
            var got = SoundMap.Sound(Cue(cue));
            var es = row.GetProperty("sound");
            if (es.ValueKind == JsonValueKind.Null) mm.Equal(got.HasValue, false, $"{cue} silent");
            else
            {
                mm.Equal(got?.Id.RawName(), es.GetString(), $"{cue} sound");
                mm.Near(got?.Gain ?? double.NaN, row.GetProperty("gain").GetDouble(), 1e-9, 0, $"{cue} gain");
            }
            n++;
        }
        Assert.Equal(20, n);
        mm.AssertNone("sound map");
    }

    [Fact]
    public void GateScriptMatchesMac()
    {
        var gate = new SoundGate();
        var mm = new Mismatches();
        foreach (var step in G.GetProperty("gateSteps").EnumerateArray())
        {
            double t = step.GetProperty("t").GetDouble();
            string note = step.GetProperty("note").GetString()!;
            var id = SoundIds.FromRaw(step.GetProperty("sound").GetString()!)!.Value;
            var p = step.GetProperty("prefs");
            var prefs = new SoundPrefs
            {
                Enabled = p.GetProperty("enabled").GetBoolean(), Volume = p.GetProperty("volume").GetDouble(),
                Agent = p.GetProperty("agent").GetBoolean(), Pet = p.GetProperty("pet").GetBoolean(),
                Effects = p.GetProperty("effects").GetBoolean(), Steps = p.GetProperty("steps").GetBoolean(),
                Quiet = new QuietHours { Enabled = p.GetProperty("quietEnabled").GetBoolean() },
            };
            var e = step.GetProperty("env");
            var env = new SoundEnv(e.GetProperty("macMuted").GetBoolean(), e.GetProperty("sleeping").GetBoolean(),
                                   e.GetProperty("musicPlaying").GetBoolean(), e.GetProperty("minuteOfDay").GetInt32());
            var d = gate.Request(id, step.GetProperty("gain").GetDouble(), t, prefs, env);
            var want = step.GetProperty("decision");
            bool play = want.GetProperty("play").GetBoolean();
            mm.Equal(d.Play, play, $"t={t} ({note}) play");
            if (play) mm.Near(d.Gain, want.GetProperty("gain").GetDouble(), 1e-9, 0, $"t={t} ({note}) gain");
            else
            {
                string reason = want.GetProperty("reason").GetString()!;
                mm.Equal(d.Reason?.ToString(), char.ToUpperInvariant(reason[0]) + reason[1..], $"t={t} ({note}) reason");
            }
        }
        mm.AssertNone("sound gate");
    }

    [Fact]
    public void QuietHoursMatchMac()
    {
        foreach (var c in G.GetProperty("quietHours").EnumerateArray())
        {
            var q = new QuietHours(c.GetProperty("enabled").GetBoolean(), c.GetProperty("startMinute").GetInt32(), c.GetProperty("endMinute").GetInt32());
            var minutes = c.GetProperty("minutes").EnumerateArray().Select(x => x.GetInt32()).ToArray();
            var contains = c.GetProperty("contains").EnumerateArray().Select(x => x.GetInt32() == 1).ToArray();
            for (int i = 0; i < minutes.Length; i++)
                Assert.True(q.Contains(minutes[i]) == contains[i], $"{c.GetProperty("name").GetString()} minute {minutes[i]}");
        }
    }

    [Fact]
    public void StepDetectorMatchesMac()
    {
        var sd = new StepDetector();
        foreach (var r in G.GetProperty("stepDetector").GetProperty("rows").EnumerateArray())
        {
            double phase = r[0].GetDouble(); bool walking = r[1].GetBoolean(), landed = r[2].GetBoolean();
            Assert.True(sd.Update(phase, walking) == landed, $"phase {phase} walking {walking}");
        }
    }

    [Fact]
    public void WarmPolicyMatchesMac()
    {
        var p = new SoundWarmPolicy();
        p.NoteActivity(100);
        bool forced = false;
        foreach (var r in G.GetProperty("warmPolicy").GetProperty("rows").EnumerateArray())
        {
            double now = r.GetProperty("now").GetDouble();
            if (now >= 500 && !forced) { p.Force(500); forced = true; }
            var i = new WarmInputs { SoundsOn = !r.TryGetProperty("soundsOn", out var so) || so.GetBoolean() };
            Assert.True(p.ShouldRun(now, i) == r.GetProperty("shouldRun").GetBoolean(), $"now {now}");
        }
    }

    [Fact]
    public void ParamsMatchPort()
    {
        var s = Spec.Params.GetProperty("sounds");
        Spec.Near(SoundSynth.SampleRate, s.GetProperty("sampleRate").GetProperty("value").GetDouble(), 1e-9, 1e-9, "sampleRate");
        Spec.Near(SoundSynth.PeakLevel, s.GetProperty("peakLevel").GetProperty("value").GetDouble(), 1e-6, 0, "peakLevel (Float)");
        foreach (var r in s.GetProperty("ids").GetProperty("value").EnumerateArray())
        {
            var id = SoundIds.FromRaw(r.GetProperty("id").GetString()!)!.Value;
            Assert.Equal(r.GetProperty("category").GetString(), id.Category().ToString().ToLowerInvariant());
            Spec.Near(id.Cooldown(), r.GetProperty("cooldown").GetDouble(), 1e-9, 1e-9, $"{id} cooldown");
            Spec.Near(id.BaseGain(), r.GetProperty("baseGain").GetDouble(), 1e-9, 1e-9, $"{id} baseGain");
        }
        int pairs = 0;
        foreach (var kv in s.GetProperty("suppressedAfter").GetProperty("value").EnumerateObject())
        {
            var key = SoundIds.FromRaw(kv.Name)!.Value;
            var mine = SoundIds.SuppressedAfter[key];
            var theirs = kv.Value.EnumerateArray().ToArray();
            Assert.Equal(theirs.Length, mine.Length);
            for (int i = 0; i < mine.Length; i++)
            {
                Assert.Equal(theirs[i].GetProperty("suppresses").GetString(), mine[i].Other.RawName());
                Spec.Near(mine[i].Seconds, theirs[i].GetProperty("seconds").GetDouble(), 1e-9, 1e-9, $"{key} suppress");
                pairs++;
            }
        }
        Assert.Equal(SoundIds.SuppressedAfter.Values.Sum(v => v.Length), pairs);
        Spec.Near(SoundMap.LandingMinSpeed, s.GetProperty("landingMinSpeed").GetProperty("value").GetDouble(), 1e-9, 1e-9, "landingMinSpeed");
        Spec.Near(SoundMap.BounceMinSpeed, s.GetProperty("bounceMinSpeed").GetProperty("value").GetDouble(), 1e-9, 1e-9, "bounceMinSpeed");
        Spec.Near(SoundPrefs.DefaultVolume, s.GetProperty("defaultVolume").GetProperty("value").GetDouble(), 1e-9, 1e-9, "defaultVolume");
        var q = new QuietHours();
        var qd = Spec.Doubles(s.GetProperty("quietHoursDefault").GetProperty("value"));
        Assert.Equal(qd[0], q.StartMinute); Assert.Equal(qd[1], q.EndMinute);
        var w = s.GetProperty("warmPolicy").GetProperty("value");
        Spec.Near(SoundWarmPolicy.IdleTimeout, w.GetProperty("idleTimeout").GetDouble(), 1e-9, 1e-9, "idleTimeout");
        Spec.Near(SoundWarmPolicy.RetryBackoff, w.GetProperty("retryBackoff").GetDouble(), 1e-9, 1e-9, "retryBackoff");
        Spec.Near(SoundWarmPolicy.StartLead, w.GetProperty("startLead").GetDouble(), 1e-9, 1e-9, "startLead");
        Spec.Near(SoundWarmPolicy.FreshWindow, w.GetProperty("freshWindow").GetDouble(), 1e-9, 1e-9, "freshWindow");
        Spec.Near(SoundWarmPolicy.PreviewHold, w.GetProperty("previewHold").GetDouble(), 1e-9, 1e-9, "previewHold");
    }
}
