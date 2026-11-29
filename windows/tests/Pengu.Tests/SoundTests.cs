using Pengu.Core;
using Pengu.Core.Sound;
using Xunit;

namespace Pengu.Tests;

/// <summary>Port of Tests/SoundTests.swift (behaviour checks beyond the golden file).</summary>
public class SoundTests
{
    static readonly SoundEnv Env = new();
    static readonly SoundPrefs On = new();

    static SoundDecision Decide(SoundId id, SoundPrefs p, SoundEnv e) => new SoundGate().Request(id, 1, 100, p, e);

    [Fact]
    public void CategoriesAndMapping()
    {
        Assert.True(SoundId.Chime.Category() == SoundCategory.Agent && SoundId.Attention.Category() == SoundCategory.Agent && SoundId.Blip.Category() == SoundCategory.Agent);
        Assert.True(SoundId.Chirp.Category() == SoundCategory.Pet && SoundId.Pop.Category() == SoundCategory.Pet && SoundId.Step.Category() == SoundCategory.Pet);
        Assert.True(SoundId.Whoosh.Category() == SoundCategory.Effects && SoundId.Thud.Category() == SoundCategory.Effects);
        Assert.Equal(SoundId.Chirp, SoundMap.Sound(new SoundCue.Poke())?.Id);
        Assert.Null(SoundMap.Sound(new SoundCue.Landed(50)));
        Assert.Equal(SoundId.Thud, SoundMap.Sound(new SoundCue.Landed(600))?.Id);
        Assert.True(SoundMap.Sound(new SoundCue.Bounced(60)) == null && SoundMap.Sound(new SoundCue.Bounced(400))?.Id == SoundId.Thud);
        double soft = SoundMap.Sound(new SoundCue.Landed(200))!.Value.Gain, hard = SoundMap.Sound(new SoundCue.Landed(900))!.Value.Gain;
        Assert.True(soft < hard && hard <= 1);
        Assert.True(SoundMap.Sound(new SoundCue.Clip("dance")) == null && SoundMap.Sound(new SoundCue.Clip("fall.cape")) == null);
    }

    [Fact]
    public void PetEventsToCues()
    {
        Assert.Equal(new SoundCue.Poke(), SoundEvents.Cue(new PetEvent.Poke()));
        Assert.Equal(new SoundCue.AgentFinished(), SoundEvents.Cue(new PetEvent.Agent(AgentMood.Finished)));
        Assert.True(SoundEvents.Cue(new PetEvent.Agent(AgentMood.Working)) == null && SoundEvents.Cue(new PetEvent.Agent(AgentMood.Quiet)) == null);
        Assert.Equal(new SoundCue.Thrown(500), SoundEvents.Cue(new PetEvent.Thrown(new VectorD(300, 400))));
        Assert.Equal(new SoundCue.WallHit(), SoundEvents.Cue(new PetEvent.WallSplat(-1)));
        Assert.Equal(new SoundCue.CeilingHit(), SoundEvents.Cue(new PetEvent.CeilingBonk()));
        Assert.Equal(new SoundCue.Clip("love"), SoundEvents.Cue(new PetEvent.React("love")));
        Assert.True(SoundEvents.Cue(new PetEvent.PickedUp()) == null && SoundEvents.Cue(new PetEvent.Settled()) == null && SoundEvents.Cue(new PetEvent.FellAsleep()) == null);
    }

    [Fact]
    public void PrefsDefaultsAndClamp()
    {
        Assert.True(On.Enabled && On.Volume == 0.35 && On.Agent && On.Pet && On.Effects && !On.Steps && !On.Quiet.Enabled);
        var l = SoundPrefs.FromStored(false, 5.0, true, true, true, true, true, 23, 99);
        Assert.True(!l.Enabled && l.Volume == 1 && l.Steps && l.Quiet.Enabled && l.Quiet.StartMinute == 23 * 60 && l.Quiet.EndMinute == 23 * 60);
    }

    [Fact]
    public void GateCooldownsSuppressionAndSwitches()
    {
        var g = new SoundGate();
        var d = g.Request(SoundId.Chime, 1, 0, On, Env);
        Assert.True(d.Play && Math.Abs(d.Gain - 0.35 * 0.75) < 1e-9);
        Assert.Equal(SoundSkip.Cooldown, g.Request(SoundId.Chime, 1, 1, On, Env).Reason);
        Assert.NotEqual(SoundSkip.Cooldown, g.Request(SoundId.Chime, 1, 3.1, On, Env).Reason);
        Assert.NotEqual(SoundSkip.Cooldown, g.Request(SoundId.Thud, 1, 3.1, On, Env).Reason);

        var s = new SoundGate();
        s.Request(SoundId.Chime, 1, 0, On, Env);
        Assert.Equal(SoundSkip.Suppressed, s.Request(SoundId.Pop, 1, 0.5, On, Env).Reason);
        Assert.NotEqual(SoundSkip.Suppressed, s.Request(SoundId.Pop, 1, 3, On, Env).Reason);
        s.Request(SoundId.Attention, 1, 10, On, Env);
        Assert.Equal(SoundSkip.Suppressed, s.Request(SoundId.Blip, 1, 10.5, On, Env).Reason);

        Assert.Equal(SoundSkip.Off, Decide(SoundId.Chirp, On with { Enabled = false }, Env).Reason);
        Assert.Equal(SoundSkip.Category, Decide(SoundId.Chime, On with { Agent = false }, Env).Reason);
        Assert.NotEqual(SoundSkip.Category, Decide(SoundId.Chirp, On with { Agent = false }, Env).Reason);
        Assert.Equal(SoundSkip.Category, Decide(SoundId.Chirp, On with { Pet = false }, Env).Reason);
        Assert.Equal(SoundSkip.Category, Decide(SoundId.Whoosh, On with { Effects = false }, Env).Reason);
        Assert.Equal(SoundSkip.Steps, Decide(SoundId.Step, On, Env).Reason);
        Assert.NotEqual(SoundSkip.Steps, Decide(SoundId.Step, On with { Steps = true }, Env).Reason);
        Assert.Equal(SoundSkip.SilentVolume, Decide(SoundId.Chirp, On with { Volume = 0 }, Env).Reason);
        Assert.Equal(SoundSkip.Muted, Decide(SoundId.Chime, On, Env with { OutputMuted = true }).Reason);
        Assert.Equal(SoundSkip.Sleeping, Decide(SoundId.Chime, On, Env with { Sleeping = true }).Reason);
        Assert.Equal(SoundSkip.Music, Decide(SoundId.Chime, On, Env with { MusicPlaying = true }).Reason);
        var q = On with { Quiet = new QuietHours(true, 22 * 60, 7 * 60) };
        Assert.Equal(SoundSkip.QuietHours, Decide(SoundId.Chime, q, Env with { MinuteOfDay = 23 * 60 }).Reason);
        Assert.Equal(SoundSkip.QuietHours, Decide(SoundId.Chime, q, Env with { MinuteOfDay = 3 * 60 }).Reason);
        Assert.NotEqual(SoundSkip.QuietHours, Decide(SoundId.Chime, q, Env with { MinuteOfDay = 12 * 60 }).Reason);

        // a skipped sound does not start a cooldown
        var m = new SoundGate();
        m.Request(SoundId.Chime, 1, 0, On, Env with { OutputMuted = true });
        Assert.NotEqual(SoundSkip.Cooldown, m.Request(SoundId.Chime, 1, 0.1, On, Env).Reason);
    }

    [Fact]
    public void StepDetector()
    {
        var sd = new StepDetector();
        Assert.False(sd.Update(0.2, true));
        Assert.False(sd.Update(0.9, true));
        Assert.True(sd.Update(1.05, true));
        Assert.False(sd.Update(1.5, false));
        Assert.False(sd.Update(2.2, true));
    }

    [Fact]
    public void SynthesisSanity()
    {
        foreach (var id in SoundIds.All)
        {
            var x = SoundSynth.Samples(id);
            double dur = x.Length / SoundSynth.SampleRate;
            float peak = x.Max(v => Math.Abs(v));
            Assert.InRange(dur, 0.04, 1.5);
            Assert.All(x, v => Assert.True(float.IsFinite(v)));
            Assert.True(peak > 0.5 && peak <= SoundSynth.PeakLevel + 1e-4, $"{id} peak {peak}");
            Assert.True(Math.Abs(x[0]) < 0.02 && Math.Abs(x[^1]) < 0.02, $"{id} silent edges");
            Assert.Equal(x, SoundSynth.Samples(id));
        }
    }

    [Fact]
    public void WarmPolicy()
    {
        var w = new SoundWarmPolicy();
        var ok = new WarmInputs();
        Assert.False(w.ShouldRun(1000, ok));
        w.NoteActivity(1000);
        Assert.True(w.ShouldRun(1000, ok) && w.ShouldRun(1089, ok));
        Assert.False(w.ShouldRun(1090.1, ok));
        w.NoteActivity(1080);
        Assert.True(w.ShouldRun(1150, ok));
        foreach (var i in new[] { ok with { SoundsOn = false }, ok with { VolumeOn = false }, ok with { OutputMuted = true },
                                  ok with { Sleeping = true }, ok with { QuietHours = true }, ok with { MusicPlaying = true } })
            Assert.False(w.ShouldRun(1150, i));
        var f = new SoundWarmPolicy();
        f.NoteActivity(10);
        Assert.True(f.MayAttemptStart(10));
        f.StartFailed(10);
        Assert.True(!f.MayAttemptStart(14.9) && f.MayAttemptStart(15.0));
        f.StartSucceeded();
        Assert.True(f.MayAttemptStart(11));
        var pv = new SoundWarmPolicy();
        pv.Force(50);
        var off = new WarmInputs { SoundsOn = false, Sleeping = true };
        Assert.True(pv.ShouldRun(53, off) && !pv.ShouldRun(54.5, off));
        Assert.True(SoundWarmPolicy.Lead(null) == 0.025 && SoundWarmPolicy.Lead(0.2) == 0.025 && SoundWarmPolicy.Lead(5) == 0);
    }

    [Fact]
    public void NodePicking()
    {
        Assert.Null(NodePicker.Choose([], 0, false));
        Assert.Equal(new NodePicker.Pick(0, false), NodePicker.Choose([0, 0, 0, 0], 5, false));
        Assert.Equal(new NodePicker.Pick(1, false), NodePicker.Choose([9, 3, 9, 9], 5, false));
        Assert.Equal(new NodePicker.Pick(2, true), NodePicker.Choose([9, 8, 7, 9], 5, false));
        Assert.Null(NodePicker.Choose([9, 8, 7, 9], 5, true));
        Assert.Null(NodePicker.Choose([9, 9, 9, 3], 5, true));
        Assert.Equal(new NodePicker.Pick(3, false), NodePicker.Choose([9, 9, 3, 2], 5, true));
    }
}
