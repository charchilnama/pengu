using System.Globalization;
using System.Text.Json;
using Pengu.Core;
using Pengu.Core.Reactions;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>
/// Replays windows/spec/golden/couple_clips.json against every registered couple clip (all channels, face channels and
/// sprite rows; abs 1e-8). A package with nothing registered is skipped.
/// One package: dotnet test ... -- --filter-method "*CoupleClipsGoldenTests.Story*". Set PENGU_COUPLE=prefix1,prefix2 to
/// narrow to clip names. "-l" twins that the file does not hold are checked against the mirrored rows of their base clip.
/// </summary>
public class CoupleClipsGoldenTests
{
    const double Abs = 1e-8;
    static JsonElement File_ => Spec.Golden("couple_clips.json");

    static Dictionary<string, JsonElement> Golden =>
        File_.GetProperty("clips").EnumerateArray().ToDictionary(c => c.GetProperty("name").GetString()!);

    static string[] PlainNames =>
        [.. File_.GetProperty("clips").EnumerateArray().Select(c => c.GetProperty("name").GetString()!).Where(n => !n.EndsWith("-l"))];

    static string[] Range(string first, string last)
    {
        var n = PlainNames;
        int a = Array.IndexOf(n, first), b = Array.IndexOf(n, last);
        Assert.True(a >= 0 && b >= a, $"golden range {first}..{last}");
        return n[a..(b + 1)];
    }

    // Expected names per package, from the file's order (= Swift CoupleClips.all order).
    static string[] Expected(string package) => package switch
    {
        "Story" => Range("couple-tease-him", "couple-fishback-him"),
        "Games" => Range("x1-shield-him", "b13-clock-her"),
        "Mishaps" => Range("show-flip-him", "paper-plane-her"),
        "ScreenTurn" => Range("couple-turn-push", "couple-turn-watch"),
        "Throw" => Range("toss-over-snowball-splat", "leap-3"),
        "Basic" => Range("couple-meet", "couple-wave"),
        "Cosy" => Range("couple-hug", "cosy-workout-her"),
        "Dudu" => Range("dudu-cheek-kiss-him", "dudu-boxing-spar-her"),
        "Lab" => Range("face-angry", "ctl-kit"),
        _ => throw new ArgumentException(package),
    };

    static IReadOnlyList<ReactionClip> Registered(string package) => package switch
    {
        "Story" => StoryPackage.Clips,
        "Games" => GamesPackage.Clips,
        "Mishaps" => MishapsPackage.MishapClips,
        "ScreenTurn" => MishapsPackage.ScreenTurnClips,
        "Throw" => MishapsPackage.ThrowClips,
        "Basic" => CosyPackage.BasicClips,
        "Cosy" => CosyPackage.CosyClips,
        "Dudu" => DuduPackage.Clips,
        "Lab" => LabPackage.Clips,
        _ => throw new ArgumentException(package),
    };

    [Fact] public void Story() => Check("Story");
    [Fact] public void Games() => Check("Games");
    [Fact] public void Mishaps_Scenes() => Check("Mishaps");
    [Fact] public void Mishaps_ScreenTurn() => Check("ScreenTurn");
    [Fact] public void Mishaps_Throw() => Check("Throw");
    [Fact] public void Cosy_Basic() => Check("Basic");
    [Fact] public void Cosy_Scenes() => Check("Cosy");
    [Fact] public void Dudu() => Check("Dudu");
    [Fact] public void Lab() => Check("Lab");

    static readonly string[] Packages = ["Basic", "Story", "Mishaps", "Games", "Cosy", "Dudu", "Lab", "ScreenTurn", "Throw"];

    /// <summary>Skipped until the package has registered all its names; then asserts their order.</summary>
    [Theory]
    [InlineData("Story"), InlineData("Games"), InlineData("Mishaps"), InlineData("ScreenTurn"), InlineData("Throw")]
    [InlineData("Basic"), InlineData("Cosy"), InlineData("Dudu"), InlineData("Lab")]
    public void Complete(string package)
    {
        var have = Registered(package).Select(c => c.Name).Where(n => !n.EndsWith("-l")).ToArray();
        var missing = Expected(package).Except(have).ToArray();
        if (missing.Length > 0) Assert.Skip($"{package}: {missing.Length} not registered yet: {string.Join(" ", missing.Take(20))}");
        Assert.Equal(Expected(package), have);
    }

    [Fact]
    public void Completeness_AllNamesInSwiftOrder()
    {
        var all = CoupleClips.All.Select(c => c.Name).ToArray();
        var missing = PlainNames.Except(all).ToArray();
        if (missing.Length > 0) Assert.Skip($"{missing.Length} of {PlainNames.Length} couple clips not registered yet");
        Assert.Equal(PlainNames, all.Where(n => !n.EndsWith("-l")).ToArray());
        Assert.Equal(all.Length, all.Distinct().Count());
        // every clip has its twin, except the leaps
        foreach (var n in PlainNames.Where(n => !n.StartsWith("leap-"))) Assert.Contains(n + "-l", all);
        Assert.Equal(Packages.Sum(p => Registered(p).Count), all.Length);
    }

    [Fact]
    public void Header_ChannelsAndSpriteKinds()
    {
        var kinds = File_.GetProperty("spriteKinds").EnumerateArray().Select(e => e.GetString()!).ToArray();
        Assert.Equal(kinds, Enum.GetValues<SpriteKind>().Select(SpriteAtlasLayout.Name).ToArray());
        Assert.Equal(35, File_.GetProperty("channels").GetArrayLength());
    }

    [Fact]
    public void Catalog_FallsBackToCoupleClips()
    {
        Assert.Equal(12, ReactionCatalog.Shared.All.Count);
        foreach (var c in CoupleClips.All) Assert.NotNull(ReactionCatalog.Shared.Named(c.Name));
        Assert.Null(ReactionCatalog.Shared.Named("no-such-clip"));
    }

    static double Channel(ReactionPose p, string name) => name switch
    {
        "headYaw" => p.HeadYaw, "headPitch" => p.HeadPitch, "headRoll" => p.HeadRoll,
        "gazeX" => p.GazeX, "gazeY" => p.GazeY, "eyeOpen" => p.EyeOpen, "happyEyes" => p.HappyEyes, "beakOpen" => p.BeakOpen,
        "flipperRaiseL" => p.FlipperRaiseL, "flipperRaiseR" => p.FlipperRaiseR,
        "flipperSwingL" => p.FlipperSwingL, "flipperSwingR" => p.FlipperSwingR,
        "squash" => p.Squash, "bodyLean" => p.BodyLean, "rootX" => p.RootX, "rootY" => p.RootY,
        "rootRoll" => p.RootRoll, "rootYaw" => p.RootYaw, "rootScale" => p.RootScale, "rootWidth" => p.RootWidth,
        "feetRotL" => p.FeetRotL, "feetRotR" => p.FeetRotR, "feetLiftL" => p.FeetLiftL, "feetLiftR" => p.FeetLiftR,
        "browL" => p.BrowL, "browR" => p.BrowR, "browLift" => p.BrowLift, "squeeze" => p.Squeeze, "lineEyes" => p.LineEyes,
        "tongue" => p.Tongue, "tear" => p.Tear, "blush" => p.Blush, "lidDroop" => p.LidDroop,
        "inFront" => p.InFront is { } f ? (f ? 1 : 0) : -1,
        _ => throw new ArgumentException(name),
    };

    // The file prints 9 significant digits. Below 10 that is finer than 1e-8; at 10 and above it is not, so there the
    // value must print identically (the same rule as the reaction player test; no looser than the file itself).
    static void Near(Mismatches m, double actual, double expected, string what)
    {
        if (Math.Abs(expected) >= 10)
            actual = double.Parse(actual.ToString("G9", CultureInfo.InvariantCulture), CultureInfo.InvariantCulture);
        m.Near(actual, expected, Abs, 0, what);
    }

    static readonly Dictionary<string, string> MirrorSwap = new[] { "flipperRaise", "flipperSwing", "feetRot", "feetLift", "brow" }
        .SelectMany(c => new[] { (c + "L", c + "R"), (c + "R", c + "L") }).ToDictionary(x => x.Item1, x => x.Item2);
    static readonly HashSet<string> MirrorNegate = ["headYaw", "headRoll", "gazeX", "rootX", "rootRoll", "rootYaw"];

    static void Check(string package)
    {
        var clips = Registered(package);
        var only = Environment.GetEnvironmentVariable("PENGU_COUPLE")?.Split(',', StringSplitOptions.RemoveEmptyEntries);
        if (only is not null) clips = [.. clips.Where(c => only.Any(c.Name.StartsWith))];
        if (clips.Count == 0) Assert.Skip($"{package}: no clips registered (or none match PENGU_COUPLE)");

        var channels = File_.GetProperty("channels").EnumerateArray().Select(e => e.GetString()!).ToArray();
        var golden = Golden;
        var expected = Expected(package).ToHashSet();
        var m = new Mismatches();
        foreach (var clip in clips)
        {
            bool mirror = false;
            var baseName = clip.Name.EndsWith("-l") ? clip.Name[..^2] : clip.Name;
            if (!expected.Contains(baseName)) { m.Equal(clip.Name, "(a name of this package)", "unknown clip"); continue; }
            if (!golden.TryGetValue(clip.Name, out var g)) { g = golden[baseName]; mirror = true; }
            CheckClip(m, clip, g, mirror, channels);
        }
        m.AssertNone($"package {package} ({clips.Count} clips)");
    }

    static void CheckClip(Mismatches m, ReactionClip clip, JsonElement g, bool mirror, string[] channels)
    {
        string name = clip.Name;
        double duration = g.GetProperty("duration").GetDouble();
        Near(m, clip.Duration, duration, $"{name} duration");
        m.Equal(clip.StaysStill, g.GetProperty("staysStill").GetBoolean(), $"{name} staysStill");
        var rows = g.GetProperty("rows").EnumerateArray().Select(Spec.Doubles).ToArray();
        var sprites = g.GetProperty("sprites").EnumerateArray().ToArray();
        var times = new List<double>();
        for (int i = 0; i / 10.0 < clip.Duration; i++) times.Add(i / 10.0);
        times.Add(clip.Duration);
        m.Equal(times.Count, rows.Length, $"{name} sample count");

        for (int i = 0; i < Math.Min(times.Count, rows.Length); i++)
        {
            double t = times[i];
            var row = rows[i];
            var p = clip.Pose(t);
            Near(m, t, row[0], $"{name}[{i}].t");
            for (int k = 1; k < channels.Length; k++)
            {
                var ch = channels[k];
                int from = mirror && MirrorSwap.TryGetValue(ch, out var other) ? Array.IndexOf(channels, other) : k;
                double e = mirror && MirrorNegate.Contains(ch) ? -row[from] : row[from];
                Near(m, Channel(p, ch), e, $"{name}[{i}] t={t:R} {ch}");
            }
            var exp = sprites[i].EnumerateArray().Select(Spec.Doubles).ToArray();
            m.Equal(p.Sprites.Count, exp.Length, $"{name}[{i}] t={t:R} sprite count");
            for (int s = 0; s < Math.Min(exp.Length, p.Sprites.Count); s++)
            {
                var a = p.Sprites[s];
                var e = (double[])exp[s].Clone();
                if (mirror) { e[2] = -e[2]; e[6] = -e[6]; e[11] = 1 - e[11]; }
                string w = $"{name}[{i}] t={t:R} sprite {s}";
                m.Equal((int)a.Kind, (int)e[0], $"{w} kind");
                m.Equal((int)a.Anchor, (int)e[1], $"{w} anchor");
                Near(m, a.X, e[2], $"{w} x"); Near(m, a.Y, e[3], $"{w} y"); Near(m, a.Z, e[4], $"{w} z");
                Near(m, a.Size, e[5], $"{w} size"); Near(m, a.Rotation, e[6], $"{w} rotation"); Near(m, a.Alpha, e[7], $"{w} alpha");
                Near(m, a.Tint.R, e[8], $"{w} tintR"); Near(m, a.Tint.G, e[9], $"{w} tintG"); Near(m, a.Tint.B, e[10], $"{w} tintB");
                m.Equal(a.FlipX ? 1 : 0, (int)e[11], $"{w} flipX");
                m.Equal(a.Front ? 1 : 0, (int)e[12], $"{w} front");
            }
        }
    }
}
