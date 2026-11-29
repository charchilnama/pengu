using System.Numerics;
using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

public class BasePosesGoldenTests
{
    static JsonElement G => Spec.Golden("base_poses.json");

    static double[] Channels(PenguinPose p) =>
    [
        p.RootY, p.RootRotX, p.RootRotZ, p.BodyScaleY, p.BodyScaleXZ, p.HeadRotX, p.HeadRotY, p.HeadRotZ, p.FlipperOut,
        p.FlipperSwingL, p.FlipperSwingR, p.FootLiftL, p.FootLiftR, p.FootStrideL, p.FootStrideR, p.FootPitchL, p.FootPitchR,
        p.HappyEyes, p.BeakOpen,
    ];

    static PenguinAnimationState State(string s) => s switch
    {
        "idle" => PenguinAnimationState.Idle, "walk" => PenguinAnimationState.Walk, "happy" => PenguinAnimationState.Happy,
        _ => throw new ArgumentException(s),
    };

    [Fact]
    public void ChannelOrderIsAsExported()
    {
        Assert.Equal(19, G.GetProperty("poseChannels").GetArrayLength());
        Assert.Equal("rootY", G.GetProperty("poseChannels")[0].GetString());
        Assert.Equal("beakOpen", G.GetProperty("poseChannels")[18].GetString());
    }

    [Fact]
    public void BasePosesMatchAt60HzFor4Seconds()
    {
        var names = G.GetProperty("poseChannels").EnumerateArray().Select(e => e.GetString()!).ToArray();
        var m = new Mismatches();
        int states = 0;
        foreach (var bp in G.GetProperty("basePoses").EnumerateArray())
        {
            states++;
            var st = State(bp.GetProperty("state").GetString()!);
            int i = 0;
            foreach (var row in bp.GetProperty("rows").EnumerateArray())
            {
                var r = Spec.Doubles(row);
                // Sample at the exact time i/60: the printed t is rounded to 9 digits, and feeding the rounded value back
                // would add ~1e-8 of error through the walk's fast sines (not a porting difference).
                double t = i++ / 60.0;
                m.Near(t, r[0], 1e-8, 0, $"{st} row {i - 1} t");
                var got = Channels(PenguinPoses.Pose(st, t));
                for (int c = 0; c < names.Length; c++)
                    m.Near(got[c], r[c + 1], 1e-8, 0, $"{st} t={r[0]:R} {names[c]}");
            }
        }
        Assert.Equal(3, states);
        m.AssertNone("base poses");
    }

    [Fact]
    public void ScriptedAnimatorRunMatchesFor30Seconds()
    {
        var cols = G.GetProperty("animatorColumns").EnumerateArray().Select(e => e.GetString()!).ToArray();
        var frames = G.GetProperty("animatorFrameIndex").EnumerateArray().Select(e => e.GetInt32()).ToArray();
        var rows = G.GetProperty("animatorRows").EnumerateArray().ToArray();
        Assert.Equal(frames.Length, rows.Length);

        var anim = new PenguinAnimator();
        var m = new Mismatches();
        int next = 0;
        for (int f = 1; f <= 1800; f++)
        {
            // State changes happen BEFORE update of that frame.
            if (f == 1) anim.SetState(PenguinAnimationState.Walk);
            if (f == 300) anim.WalkRate = 1.4;
            if (f == 600) anim.SetState(PenguinAnimationState.Happy);
            if (f == 900) { anim.SetState(PenguinAnimationState.Idle); anim.WalkRate = 1; }
            if (f == 1200) anim.SetState(PenguinAnimationState.Walk);
            if (f == 1500) anim.SetState(PenguinAnimationState.Idle);
            anim.Update(1.0 / 60);
            if (next < frames.Length && frames[next] == f)
            {
                var r = Spec.Doubles(rows[next++]);
                m.Near(f / 60.0, r[0], 1e-8, 0, $"frame {f} t");
                m.Near(anim.EyeOpen, r[1], 1e-8, 0, $"frame {f} eyeOpen");
                var got = Channels(anim.Pose);
                for (int c = 0; c < got.Length; c++)
                    m.Near(got[c], r[c + 2], 1e-8, 0, $"frame {f} {cols[c + 2]}");
            }
        }
        Assert.Equal(frames.Length, next);
        m.AssertNone("animator run");
    }

    [Fact]
    public void FinalRigTransformsMatchWithDefaultRest()
    {
        // The exporter uses PenguinAnimator() with PenguinRest() defaults, 120 frames of 1/60 after setState.
        var m = new Mismatches();
        int n = 0;
        foreach (var rig in G.GetProperty("rigTransforms").EnumerateArray())
        {
            n++;
            var st = State(rig.GetProperty("state").GetString()!);
            var a = new PenguinAnimator(new PenguinRest());
            a.SetState(st);
            for (int i = 0; i < 120; i++) a.Update(1.0 / 60);
            var tr = a.Transforms;
            m.Near(a.EyeOpen, rig.GetProperty("eyeOpen").GetDouble(), 1e-5, 0, $"{st} eyeOpen");

            void Node(string name, NodeTransform t)
            {
                var w = Spec.Doubles(rig.GetProperty(name));
                float[] got = [t.Position.X, t.Position.Y, t.Position.Z, t.Rotation.X, t.Rotation.Y, t.Rotation.Z, t.Scale.X, t.Scale.Y, t.Scale.Z];
                for (int i = 0; i < 9; i++) m.Near(got[i], w[i], 1e-5, 0, $"{st} {name}[{i}]");
            }
            Node("root", tr.Root); Node("body", tr.Body); Node("head", tr.Head);
            Node("flipperL", tr.FlipperL); Node("flipperR", tr.FlipperR);
            Node("footL", tr.FootL); Node("footR", tr.FootR); Node("beakLower", tr.BeakLower);
            m.Near(tr.EyesOpen.Scale.Y, rig.GetProperty("eyesOpenScaleY").GetDouble(), 1e-5, 0, $"{st} eyesOpenScaleY");
            m.Equal(tr.EyesOpen.Visible, rig.GetProperty("eyesOpenVisible").GetBoolean(), $"{st} eyesOpenVisible");
            m.Near(tr.EyesHappy.Scale.X, rig.GetProperty("eyesHappyScale").GetDouble(), 1e-5, 0, $"{st} eyesHappyScale");
            m.Equal(tr.EyesHappy.Visible, rig.GetProperty("eyesHappyVisible").GetBoolean(), $"{st} eyesHappyVisible");
        }
        Assert.Equal(3, n);
        m.AssertNone("rig transforms");
    }
}
