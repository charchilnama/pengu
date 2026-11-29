using Pengu.Core;
using Pengu.Core.Music;
using Xunit;

namespace Pengu.Tests;

/// <summary>Phase 6 brain integration: the beat dance and the groove layer driven through IMusicSignal.</summary>
public class BrainMusicTests
{
    const double Dt = 1.0 / 30;

    sealed class FakeMusic(bool playing, bool beat, bool groove) : IMusicSignal
    {
        public double T;
        public bool IsPlaying => playing;
        public bool BeatEnabled => beat;
        public bool GrooveEnabled => groove;
        public bool BeatIsLive => beat;
        public BeatState BeatSnapshot() => new()
        {
            Bpm = 120, Confidence = 0.9, Stamp = T, Energy = 0.7, Bass = 0.7, LastBeatTime = T - T % 0.5,
        };
        public double Now => T;
    }

    static (double Motion, bool StayStill) Run(IMusicSignal? music, FakeMusic? clock, PetMotion m, int frames = 300)
    {
        var s = new PenguinScene(Glb.Load(Path.Combine(Repo.Assets, "blockout.glb")), FurParams.Load(Path.Combine(Repo.Assets, "params.json")));
        var p = new PetPrefs();
        var b = new PenguinBrain(s, () => p, null, null, music, null, BrainMath.MakeBrainRng(7)) { WallClock = () => 1000, LocalHour = () => 12 };
        double motion = 0; bool still = false;
        Dictionary<string, System.Numerics.Vector3>? last = null;
        for (int i = 0; i < frames; i++)
        {
            if (clock != null) clock.T += Dt;
            b.Update(m, Dt);
            if (i < frames / 2) continue;
            still |= b.WantsToStayStill;
            var now = s.Pose.ToDictionary(kv => kv.Key, kv => kv.Value.Position);
            if (last != null) foreach (var (k, v) in now) motion += (v - last[k]).Length();
            last = now;
        }
        return (motion, still);
    }

    [Fact]
    public void LockedBeatMakesPenguDanceInPlace()
    {
        var standing = new PetMotion();
        var quiet = Run(null, null, standing);
        var fm = new FakeMusic(true, true, true);
        var dancing = Run(fm, fm, standing);
        Assert.False(quiet.StayStill);
        Assert.True(dancing.StayStill, "the beat dance holds Pengu in place");
        Assert.True(dancing.Motion > 3 * quiet.Motion + 1e-4, $"beat dance moves the body ({dancing.Motion:E2} vs idle {quiet.Motion:E2})");
    }

    [Fact]
    public void GrooveWithoutBeatIsAGentleSway()
    {
        var standing = new PetMotion();
        var quiet = Run(null, null, standing);
        var fm = new FakeMusic(true, false, true);
        var sway = Run(fm, fm, standing);
        Assert.False(sway.StayStill, "no beat lock: no beat dance");
        Assert.True(sway.Motion > quiet.Motion, $"free groove sway adds motion ({sway.Motion:E2} vs {quiet.Motion:E2})");
        var off = new FakeMusic(true, false, false);
        var none = Run(off, off, standing);
        Assert.Equal(quiet.Motion, none.Motion, 9);
    }
}
