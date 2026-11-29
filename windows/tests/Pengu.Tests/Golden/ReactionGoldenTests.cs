using System.Text.Json;
using Pengu.Core;
using Pengu.Core.Reactions;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>
/// Replays windows/spec/golden/reaction_clips.json (every clip, every sample, sprites in draw order) and
/// reaction_player.json (fade envelope). Tolerance from windows/spec/README.md: abs 1e-8, enums / flags / counts exact.
/// </summary>
public class ReactionGoldenTests
{
    const double Abs = 1e-8;
    static JsonElement Clips => Spec.Golden("reaction_clips.json");
    static JsonElement Player => Spec.Golden("reaction_player.json");

    static double Channel(ReactionPose p, string name) => name switch
    {
        "headYaw" => p.HeadYaw, "headPitch" => p.HeadPitch, "headRoll" => p.HeadRoll,
        "gazeX" => p.GazeX, "gazeY" => p.GazeY, "eyeOpen" => p.EyeOpen, "happyEyes" => p.HappyEyes, "beakOpen" => p.BeakOpen,
        "flipperRaiseL" => p.FlipperRaiseL, "flipperRaiseR" => p.FlipperRaiseR,
        "flipperSwingL" => p.FlipperSwingL, "flipperSwingR" => p.FlipperSwingR,
        "squash" => p.Squash, "bodyLean" => p.BodyLean, "rootX" => p.RootX, "rootY" => p.RootY,
        "rootRoll" => p.RootRoll, "rootYaw" => p.RootYaw, "rootScale" => p.RootScale, "rootWidth" => p.RootWidth,
        "feetRotL" => p.FeetRotL, "feetRotR" => p.FeetRotR, "feetLiftL" => p.FeetLiftL, "feetLiftR" => p.FeetLiftR,
        _ => throw new ArgumentException(name),
    };

    static string[] Strings(JsonElement a) => a.EnumerateArray().Select(e => e.GetString()!).ToArray();

    // The file prints dt with 9 significant digits; the exporter used the exact value.
    static double Dt(double printed)
    {
        foreach (var exact in new[] { 1.0 / 60, 1.0 / 30 })
            if (Math.Abs(printed - exact) < 1e-9) return exact;
        return printed;
    }

    [Fact]
    public void Catalog_MatchesTheMacMenuOrder()
    {
        var names = Clips.GetProperty("clips").EnumerateArray().Select(c => c.GetProperty("name").GetString()).ToArray();
        Assert.Equal(names, ReactionCatalog.Shared.All.Select(c => c.Name).ToArray());
        foreach (var c in Clips.GetProperty("clips").EnumerateArray())
        {
            var clip = ReactionCatalog.Shared.Named(c.GetProperty("name").GetString()!)!;
            Assert.Equal(c.GetProperty("title").GetString(), clip.Title);
            Assert.Equal(c.GetProperty("duration").GetDouble(), clip.Duration);
            Assert.Equal(c.GetProperty("staysStill").GetBoolean(), clip.StaysStill);
        }
    }

    [Fact]
    public void SpriteKinds_MatchTheSwiftEnumOrder()
    {
        var kinds = Strings(Clips.GetProperty("spriteKinds"));
        var ours = Enum.GetNames<SpriteKind>().Select(n => char.ToLowerInvariant(n[0]) + n[1..]).ToArray();
        Assert.Equal(kinds, ours);
        var anchors = Strings(Clips.GetProperty("anchors"));
        Assert.Equal(anchors, Enum.GetNames<SpriteAnchor>().Select(n => n.ToLowerInvariant()).ToArray());
    }

    public static TheoryData<string> ClipNames()
    {
        var d = new TheoryData<string>();
        foreach (var c in ReactionCatalog.Shared.All) d.Add(c.Name);
        return d;
    }

    [Theory]
    [MemberData(nameof(ClipNames))]
    public void Clip_EverySampleAndSprite(string name)
    {
        var channels = Strings(Clips.GetProperty("channels"));
        var c = Clips.GetProperty("clips").EnumerateArray().Single(x => x.GetProperty("name").GetString() == name);
        var clip = ReactionCatalog.Shared.Named(name)!;
        var rows = c.GetProperty("rows").EnumerateArray().ToArray();
        var sprites = c.GetProperty("sprites").EnumerateArray().ToArray();
        int n = c.GetProperty("sampleCount").GetInt32();
        Assert.Equal(n, rows.Length);
        Assert.Equal(n, sprites.Length);
        var m = new Mismatches();
        int spriteRows = 0;
        for (int i = 0; i < n; i++)
        {
            double t = i == n - 1 ? clip.Duration : i / 60.0;
            var row = Spec.Doubles(rows[i]);
            m.Near(t, row[0], Abs, 0, $"{name}[{i}].t");
            var p = clip.Pose(t);
            for (int k = 1; k < channels.Length; k++) m.Near(Channel(p, channels[k]), row[k], Abs, 0, $"{name}[{i}] t={t:R} {channels[k]}");
            var exp = sprites[i].EnumerateArray().Select(Spec.Doubles).ToArray();
            m.Equal(p.Sprites.Count, exp.Length, $"{name}[{i}] t={t:R} sprite count");
            for (int s = 0; s < Math.Min(exp.Length, p.Sprites.Count); s++)
            {
                var a = p.Sprites[s];
                var e = exp[s];
                string w = $"{name}[{i}] t={t:R} sprite {s}";
                m.Equal((int)a.Kind, (int)e[0], $"{w} kind");
                m.Equal((int)a.Anchor, (int)e[1], $"{w} anchor");
                double[] got = [a.X, a.Y, a.Z, a.Size, a.Rotation, a.Alpha, a.Tint.R, a.Tint.G, a.Tint.B];
                string[] nm = ["x", "y", "z", "size", "rotation", "alpha", "tintR", "tintG", "tintB"];
                for (int k = 0; k < got.Length; k++) m.Near(got[k], e[2 + k], Abs, 0, $"{w} {nm[k]}");
                m.Equal(a.FlipX ? 1 : 0, (int)e[11], $"{w} flipX");
                m.Equal(a.Front ? 1 : 0, (int)e[12], $"{w} front");
                spriteRows++;
            }
        }
        m.AssertNone($"clip {name} ({n} samples, {spriteRows} sprites)");
    }

    [Fact]
    public void Player_FadeEnvelope()
    {
        var channels = Strings(Player.GetProperty("channels"));
        var m = new Mismatches();
        int cases = 0;
        foreach (var c in Player.GetProperty("cases").EnumerateArray())
        {
            string name = c.GetProperty("clip").GetString()!;
            double dt = Dt(c.GetProperty("dt").GetDouble());
            int frames = c.GetProperty("frames").GetInt32();
            var idx = c.GetProperty("frameIndex").EnumerateArray().Select(e => e.GetInt32()).ToArray();
            var rows = c.GetProperty("rows").EnumerateArray().Select(Spec.Doubles).ToArray();
            var alphaSum = Spec.Doubles(c.GetProperty("spriteAlphaSum"));
            var count = c.GetProperty("spriteCount").EnumerateArray().Select(e => e.GetInt32()).ToArray();
            var player = new ReactionPlayer();
            player.Play(ReactionCatalog.Shared.Named(name)!);
            int next = 0, f = 0;
            while (player.IsPlaying)
            {
                f++;
                var p = player.Update(dt);
                if (next < idx.Length && idx[next] == f)
                {
                    string w = $"player {name} dt={dt:R} frame {f}";
                    m.Near(f * dt, rows[next][0], Abs, 0, $"{w} t");
                    for (int k = 1; k < channels.Length; k++) m.Near(Channel(p, channels[k]), rows[next][k], Abs, 0, $"{w} {channels[k]}");
                    // Sums reach 10-15, where the file's 9 significant digits are coarser than 1e-8 (the README's 1e-8
                    // assumes values under 10). Values >= 10 must print identically with %.9g ("G9"); this is no looser
                    // than the file's own precision. Values under 10 use the normal 1e-8.
                    double sum = p.Sprites.Sum(s => s.Alpha);
                    if (Math.Abs(alphaSum[next]) >= 10)
                        m.Equal(sum.ToString("G9", System.Globalization.CultureInfo.InvariantCulture),
                                alphaSum[next].ToString("G9", System.Globalization.CultureInfo.InvariantCulture), $"{w} sprite alpha sum (G9)");
                    else
                        m.Near(sum, alphaSum[next], Abs, 0, $"{w} sprite alpha sum");
                    m.Equal(p.Sprites.Count, count[next], $"{w} sprite count");
                    next++;
                }
                if (f > 100000) break;
            }
            m.Equal(f, frames, $"player {name} dt={dt:R} frames");
            m.Equal(next, idx.Length, $"player {name} dt={dt:R} rows reached");
            cases++;
        }
        Assert.Equal(24, cases);
        m.AssertNone($"reaction player ({cases} cases)");
    }
}
