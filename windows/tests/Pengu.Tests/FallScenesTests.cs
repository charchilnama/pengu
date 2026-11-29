using Pengu.Core;
using Pengu.Core.Effects;
using Xunit;

namespace Pengu.Tests;

/// <summary>PHASE 8. Port of the fall-scene parts of Tests/EffectsTests.swift (Verlet rope and cloth, every scene's
/// timeline, live landing, fitted falls and the plane carry, FallDirector.pick / named, anchors), plus headless draw
/// checks of every scene into a <see cref="RecordingSink"/> (the Swift drew into a bitmap CGContext).</summary>
public class FallScenesTests
{
    static readonly string[] AllIds = ["cool", "plane", "hat", "cape", "small"];

    static IEnumerable<Func<FallScene>> AllWithSmall => FallDirector.All.Append(FallDirector.Small);

    static double[] PoseValues(ReactionPose p) =>
        [p.RootX, p.RootY, p.RootRoll, p.Squash, p.RootScale, p.RootWidth, p.EyeOpen, p.HappyEyes, p.GazeX, p.GazeY,
         p.FlipperRaiseL, p.FlipperRaiseR, p.FlipperSwingL, p.FlipperSwingR, p.HeadYaw, p.HeadPitch, p.HeadRoll,
         p.BeakOpen, p.BodyLean, p.FeetRotL, p.FeetRotR, p.FeetLiftL, p.FeetLiftR];

    // ---- Swift testRope ----

    [Fact]
    public void RopeKeepsItsSegmentLengthAndPins()
    {
        var r = new Rope(12, length: 110);
        r.Place(new PointD(100, 0), new PointD(100, 110));
        double worst = 0;
        for (int i = 0; i < 600; i++)
        {
            r.Step(1.0 / 60, a: new PointD(100, 0), b: null, gravity: 700, damping: 0.985, wind: i < 300 ? 600 : 0);
            for (int k = 0; k < r.N - 1; k++)
                worst = Math.Max(worst, Math.Abs(double.Hypot(r.P[k + 1].X - r.P[k].X, r.P[k + 1].Y - r.P[k].Y) - r.Seg) / r.Seg);
            foreach (var q in r.P) Assert.True(double.IsFinite(q.X) && double.IsFinite(q.Y), "rope NaN");
        }
        Assert.True(worst < 0.08, $"rope segment length error {worst}");
        Assert.True(Math.Abs(r.PolylineLength - r.Seg * 11) / (r.Seg * 11) < 0.05, "rope total length");
        Assert.True(r.P[0].X == 100 && r.P[0].Y == 0, "rope pin moved");
        // both ends pinned stays taut and between the pins
        var r2 = new Rope(8, length: 100);
        PointD a = new(0, 0), b = new(60, 80);
        r2.Place(a, b);
        for (int i = 0; i < 300; i++) r2.Step(1.0 / 60, a: a, b: b, gravity: 500);
        Assert.True(Math.Abs(r2.P[7].X - 60) < 1e-6 && Math.Abs(r2.P[7].Y - 80) < 1e-6, "rope end pin");
    }

    [Fact]
    public void RopeFloorAndDraw()
    {
        var r = new Rope(6, length: 100);
        r.Place(new PointD(0, 0), new PointD(100, 0));
        for (int i = 0; i < 120; i++) r.Step(1.0 / 60, a: new PointD(0, 0), b: null, gravity: 900, floor: 40);
        foreach (var q in r.P) Assert.True(q.Y <= 40 + 1e-9, $"rope below its floor ({q.Y})");
        var sink = new RecordingSink();
        r.Draw(new CgContext(sink), width: 3, color: new FXColor(0xa8793au), alpha: 0.5);
        Assert.Equal(1, sink.Strokes);
        Assert.False(sink.SawNonFinite);
    }

    // ---- Swift testCloth ----

    [Fact]
    public void ClothStaysPinnedInsideItsLimitsAndBarelyStretches()
    {
        var c = new Cloth(cols: 11, rows: 15, w0: 110, w1: 200, height: 175);
        var pins = Enumerable.Range(0, 11).Select(i => new PointD(140 + i * 12.0, 150)).ToArray();
        c.Initialise(pins);
        for (int i = 0; i < 900; i++)
        {
            double t = i / 60.0;
            c.Step(1.0 / 120, pins, wind: (-1400, Math.Sin(t * 3) * 500), gravity: 260, turbulence: 1.1, time: t, limits: (12, 10, 388, 436));
            foreach (var q in c.P) Assert.True(double.IsFinite(q.X) && double.IsFinite(q.Y) && double.IsFinite(q.Z), "cloth NaN");
        }
        for (int i = 0; i < 11; i++)
            Assert.True(Math.Abs(c.At(i, 0).X - pins[i].X) < 1e-9 && Math.Abs(c.At(i, 0).Y - pins[i].Y) < 1e-9, $"cloth pin {i}");
        foreach (var q in c.P) Assert.True(q.X >= 12 && q.X <= 388 && q.Y >= 10 && q.Y <= 436, "cloth inside limits");
        // row lengths stay close to their rest length (inextensible-ish)
        const int j = 7;
        double rowLen = 0;
        for (int i = 0; i < 10; i++) rowLen += double.Hypot(c.At(i + 1, j).X - c.At(i, j).X, c.At(i + 1, j).Y - c.At(i, j).Y);
        double rest = c.DxRow(j) * 10;
        Assert.True(Math.Abs(rowLen - rest) / rest < 0.5, $"cloth row stretch {rowLen} vs {rest}");
        // drawing does not crash (Swift: a bitmap CGContext)
        var sink = new RecordingSink();
        c.Draw(new CgContext(sink), new FXColor(0xe8365du));
        Assert.False(sink.SawNonFinite);
        Assert.Equal(0, sink.ClipDepth);
        Assert.True(sink.Fills >= 10 * 14, $"cloth fills {sink.Fills}");
    }

    // ---- Swift testScenes ----

    [Fact]
    public void EveryScenePlaysItsTimelineWithTheBodyInsideTheWindow()
    {
        var anchors = new PenguinAnchors();
        foreach (var make in AllWithSmall)
        {
            var s = make();
            s.Live = false;
            double t = 0; int steps = 0;
            while (!s.IsFinished && t < s.Duration + 2)
            {
                s.Update(1.0 / 30, anchors);
                t += 1.0 / 30; steps++;
                var p = s.Pose;
                Assert.True(PoseValues(p).All(double.IsFinite), $"{s.Id}: NaN in pose at t={t}");
                // body centre (prototype px): pivot point plus the scene's offset must stay well inside the 400x480 canvas
                var d = s.Drive;
                double bx = FX.Cx + d.Dx, by = FX.Base - d.PivotUp + d.Dy;
                Assert.True(bx > 70 && bx < 330 && by > 120 && by < 420, $"{s.Id}: body centre leaves the window ({bx}, {by}) at t={t}");
                Assert.True(Math.Abs(p.RootX * 47) < 100 && p.RootY * 47 > -45 && p.RootY * 47 < 100, $"{s.Id}: root offset runaway");
                Assert.True(p.RootScale > 0.5 && p.RootScale <= 1.01, $"{s.Id}: scale");
                Assert.True(p.Squash > -0.4 && p.Squash < 0.4, $"{s.Id}: squash {p.Squash}");
                if (steps % 5 == 0)
                {
                    var sink = new RecordingSink(); var ctx = new CgContext(sink);
                    s.Draw(ctx, new SizeD(400, 480), anchors, OverlayLayer.Behind);
                    s.Draw(ctx, new SizeD(400, 480), anchors, OverlayLayer.Front);
                    Assert.False(sink.SawNonFinite, $"{s.Id}: non-finite drawing at t={t}");
                }
            }
            Assert.True(s.IsFinished, $"{s.Id}: timeline did not finish");
            Assert.True(Math.Abs(t - s.Duration) < 0.2, $"{s.Id}: finished at {t}, expected {s.Duration}");
        }
    }

    // ---- Swift testLiveLanding ----

    [Fact]
    public void LiveSceneWaitsInTheAirUntilTheWindowLands()
    {
        foreach (var make in FallDirector.All)
        {
            var s = make();
            s.Live = true;
            for (int i = 0; i < 30 * 20; i++) s.Update(1.0 / 30, new PenguinAnchors());   // 20 s in the air
            Assert.False(s.IsFinished, $"{s.Id}: live scene must wait for the landing");
            Assert.True(s.T < s.LandTime, $"{s.Id}: live scene passed its landing time ({s.T})");
            s.WindowLanded();
            int n = 0;
            while (!s.IsFinished && n < 30 * 8) { s.Update(1.0 / 30, new PenguinAnchors()); n++; }
            Assert.True(s.IsFinished, $"{s.Id}: did not finish after landing");
        }
    }

    // ---- Swift testFittedFall ----

    [Fact]
    public void FittedFallReachesTheLandingTogetherWithTheWindow()
    {
        // The real window (gravity 2400, scene-set speed limit) and a live scene run together. Short falls must not skip
        // the scene: when the window lands the timeline must be near its landing time (compressed intro, plane carry).
        foreach (var make in FallDirector.All)
        {
            foreach (double h in new[] { 55.0, 75, 100, 150, 250, 400, 700 })
            {
                var s = make();   // a FallScene reference, like the effects host
                if (!(h >= s.MinHeight)) continue;
                s.Live = true;
                s.ConfigureLive(h);
                double y = h, v = 0, time = 0;
                const double dt = 1.0 / 60;
                while (y > 0 && time < 30)
                {
                    double lim = s.WindowFallLimit();
                    v = Math.Min(v + 2400 * dt, lim);
                    y -= v * dt;
                    s.Update(dt, new PenguinAnchors());
                    time += dt;
                    Assert.False(double.IsNaN(s.Pose.RootX), "NaN");
                }
                double tAtLanding = s.T;
                double jump = s.LandTime - tAtLanding;
                Assert.True(time < 30, $"{s.Id} h={h}: window never landed");
                // jumps under ~1.2 s are cosmetic; the old behaviour jumped ~2.7 s for a 55-100 pt drop
                Assert.True(jump < 1.3, $"{s.Id} h={h}: jump to the landing is {jump} s (window landed after {time:0.00} s, scale {s.TimeScale:0.00})");
                Assert.True(tAtLanding <= s.LandTime + 1e-6, $"{s.Id} h={h}: timeline passed its landing before the window");
                s.WindowLanded();
                int n = 0;
                while (!s.IsFinished && n < 60 * 8) { s.Update(dt, new PenguinAnchors()); n++; }
                Assert.True(s.IsFinished, $"{s.Id} h={h}: did not finish after landing");
            }
        }
        // plane carry: the limit moves (it is not a constant hover) and stays finite and non-negative
        var pl = new RescuePlaneScene(); pl.Live = true; pl.ConfigureLive(200);
        double lo = double.PositiveInfinity, hi = 0;
        for (int i = 0; i < 60 * 4; i++)
        {
            pl.Update(1.0 / 60, new PenguinAnchors());
            double l = pl.WindowFallLimit(); lo = Math.Min(lo, l); hi = Math.Max(hi, l);
            Assert.True(double.IsFinite(l) && l >= 0, "carry limit");
        }
        Assert.True(hi > 3 * lo, $"plane carry should vary ({lo}...{hi})");
    }

    [Fact]
    public void PlaneConfigureLiveOverrideAppliesThroughEitherReference()
    {
        // Swift RescuePlaneScene overrides configureLive: no timeline speed-up, carry = min(420, 0.9 h) at once.
        var direct = new RescuePlaneScene(); direct.Live = true; direct.ConfigureLive(120);
        Assert.Equal(1, direct.TimeScale);
        Assert.Equal(108, direct.WindowFallLimit(), 9);
        FallScene viaBase = new RescuePlaneScene(); viaBase.Live = true; viaBase.ConfigureLive(120);
        Assert.Equal(108, viaBase.WindowFallLimit(), 9);
        viaBase.Update(1.0 / 60, new PenguinAnchors());
        Assert.Equal(1, viaBase.TimeScale);
        // a short fall of another scene is sped up (compressed intro)
        var cool = FallDirector.Create("cool")!; cool.Live = true; cool.ConfigureLive(55);
        Assert.Equal(FallScene.Tuning.MaxTimeScale, cool.TimeScale, 9);
        Assert.Equal(55 / (3.3 / 2), cool.WindowFallLimit(), 9);
    }

    // ---- Swift testPick ----

    [Fact]
    public void PickFollowsTheHeightAndRepeatRules()
    {
        Assert.Null(FallDirector.Pick(40, null, 0.5));     // small drop picks no scene
        Assert.Null(FallDirector.Pick(54.9, null, 0.1));   // below 55 pt
        for (double h = 55; h < 74; h += 3)
            for (double r = 0; r < 1; r += 0.02)
                Assert.NotSame(FallDirector.Plane, FallDirector.Pick(h, null, r));   // plane below 75 pt
        bool sawPlane = false;
        for (double r = 0; r < 1; r += 0.01)
        {
            if (ReferenceEquals(FallDirector.Pick(200, null, r), FallDirector.Plane)) sawPlane = true;
            Assert.NotSame(FallDirector.Plane, FallDirector.Pick(200, RescuePlaneScene.SceneId, r));   // plane twice in a row
        }
        Assert.True(sawPlane, "plane reachable from 75 pt");
        Assert.Same(FallDirector.Cool, FallDirector.Named("fall.cool"));
        Assert.Same(FallDirector.Plane, FallDirector.Named("fall.plane"));
        Assert.Same(FallDirector.Hat, FallDirector.Named("fall.hat"));
        Assert.Same(FallDirector.Cape, FallDirector.Named("fall.cape"));
        Assert.Null(FallDirector.Named("fall.nope"));
    }

    [Fact]
    public void PickWeightsMatchTheSwiftPool()
    {
        // Swift pool: cool 3, hat 2.5, cape 2.5 (+ plane 2 from 75 pt unless it was the last scene), in that order.
        static Dictionary<string, int> Sweep(double h, string? last)
        {
            var counts = new Dictionary<string, int>();
            const int n = 10000;
            for (int i = 0; i < n; i++)
            {
                var f = FallDirector.Pick(h, last, (i + 0.5) / n) ?? throw new Exception("no scene");
                string id = FallDirector.IdOf(f);
                counts[id] = counts.GetValueOrDefault(id) + 1;
            }
            return counts;
        }
        var high = Sweep(200, null);
        Assert.Equal(3000, high["cool"]); Assert.Equal(2500, high["hat"]); Assert.Equal(2500, high["cape"]); Assert.Equal(2000, high["plane"]);
        var low = Sweep(60, null);
        Assert.False(low.ContainsKey("plane"));
        Assert.Equal(3750, low["cool"]); Assert.Equal(3125, low["hat"]); Assert.Equal(3125, low["cape"]);
        var afterPlane = Sweep(200, "plane");
        Assert.False(afterPlane.ContainsKey("plane"));
        Assert.Equal(3750, afterPlane["cool"]);
        // order of the pool: low rolls are cool, then hat, then cape, then plane
        Assert.Same(FallDirector.Cool, FallDirector.Pick(200, null, 0));
        Assert.Same(FallDirector.Hat, FallDirector.Pick(200, null, 0.31));
        Assert.Same(FallDirector.Cape, FallDirector.Pick(200, null, 0.56));
        Assert.Same(FallDirector.Plane, FallDirector.Pick(200, null, 0.81));
        Assert.Same(FallDirector.Plane, FallDirector.Pick(200, null, 1.0));   // roll 1 falls through to the last entry
        Assert.Same(FallDirector.Cape, FallDirector.Pick(60, null, 1.0));
        Assert.Same(FallDirector.Cool, FallDirector.Pick(FallDirector.SceneHeight, null, 0.1));
        Assert.Null(FallDirector.Pick(double.NaN, null, 0.1));
    }

    [Fact]
    public void DirectorNamesAndCreatesEveryScene()
    {
        Assert.Equal(["cool", "plane", "hat", "cape"], FallDirector.All.Select(FallDirector.IdOf));
        Assert.Equal(["cool", "plane", "hat", "cape"], FallDirector.All.Select(f => f().Id));
        foreach (var id in AllIds)
        {
            Assert.Equal(id, FallDirector.Create(id)!.Id);
            Assert.Equal(id, FallDirector.Create("fall." + id)!.Id);
            Assert.NotSame(FallDirector.Create(id), FallDirector.Create(id));   // a fresh scene each time
        }
        Assert.Null(FallDirector.Create("nope"));
        Assert.Null(FallDirector.Create("fall."));
        Assert.Equal(["Cool drop", "Rescue plane", "Propeller hat", "Hero cape", "Boing"], AllWithSmall.Select(f => f().Title));
        Assert.Equal(75, FallDirector.Create("plane")!.MinHeight);
        Assert.Equal(55, FallDirector.Create("cool")!.MinHeight);
        Assert.Equal(55.0, FallDirector.SceneHeight); Assert.Equal(75.0, FallDirector.PlaneHeight);
    }

    [Fact]
    public void SmallDropSetupEmitsItsDustAndBoing()
    {
        var s = new SmallDropScene();
        Assert.Equal(8, s.Particles.Count);
        Assert.Single(s.Texts);
        Assert.Equal("boing!", s.Texts[0].Text);
        Assert.True(s.Body.HopOn);
        Assert.Equal(0, s.LandTime);
    }

    // ---- Swift testAnchors ----

    [Fact]
    public void AnchorsLocalFrameFollowsTheTilt()
    {
        var a = new PenguinAnchors();
        var p = a.Local(0, 0);
        Assert.True(Math.Abs(p.X - a.Feet.X) < 1e-9, "local origin = feet");
        var b = a; b.Tilt = Math.PI / 2;
        var q = b.Local(0, -100);   // straight up in the penguin frame, rotated 90 degrees clockwise -> points screen right
        Assert.True(q.X > b.Feet.X + 50, "local follows tilt");
    }

    // ---- headless draw checks of every scene (preview and live) ----

    public static TheoryData<string> SceneIds => new(AllIds);

    [Theory]
    [MemberData(nameof(SceneIds))]
    public void PreviewRunsToTheEndAndDrawsBalanced(string id)
    {
        var s = FallDirector.Create(id)!;
        s.PreviewMode();
        var anchors = new PenguinAnchors();
        int frames = (int)Math.Ceiling((s.Duration + 2) * 60);
        bool finished = false;
        int painted = 0;
        var texts = new HashSet<string>();
        for (int f = 0; f < frames; f++)
        {
            s.Update(1.0 / 60, anchors);
            Assert.True(PoseValues(s.Pose).All(double.IsFinite), $"{id}: non-finite pose at frame {f}");
            if (f % 10 == 0)
            {
                foreach (var layer in new[] { OverlayLayer.Behind, OverlayLayer.Front })
                {
                    var sink = new RecordingSink();
                    s.Draw(new CgContext(sink), new SizeD(FX.W, FX.H), anchors, layer);
                    Assert.False(sink.SawNonFinite, $"{id}: non-finite drawing at frame {f} ({layer})");
                    Assert.Equal(0, sink.ClipDepth);
                    Assert.Equal(sink.Pushes, sink.Pops);
                    painted += sink.Fills + sink.Strokes + sink.Gradients;
                    texts.UnionWith(sink.TextsDrawn);
                }
            }
            finished |= s.IsFinished;
        }
        Assert.True(finished, $"{id}: preview did not finish");
        Assert.True(painted > (id == "small" ? 20 : 200), $"{id}: drew almost nothing ({painted})");   // small: dust + text only
        Assert.NotEmpty(texts);   // every scene says something ("whoosh!", "boing!", ...)
    }

    [Theory]
    [MemberData(nameof(SceneIds))]
    public void LiveWaitsNearItsLandingThenFinishesAfterTheWindowLands(string id)
    {
        var s = FallDirector.Create(id)!;
        s.ConfigureLive(120);
        s.Live = true;
        var anchors = new PenguinAnchors();
        double lastT = -1; int still = 0;
        for (int f = 0; f < 60 * 20 && still < 60; f++)
        {
            s.Update(1.0 / 60, anchors);
            if (s.T == lastT) still++; else still = 0;
            lastT = s.T;
            Assert.True(double.IsFinite(s.WindowFallLimit()) && s.WindowFallLimit() >= 0, $"{id}: fall limit");
        }
        Assert.True(still >= 60, $"{id}: timeline never stopped (T={s.T})");
        Assert.True(s.T <= s.LandTime && s.T >= s.LandTime - 0.02 - 2 * FallScene.Dt, $"{id}: waits at T={s.T}, land time {s.LandTime}");
        Assert.False(s.IsFinished, $"{id}: finished in the air");
        s.WindowLanded();
        Assert.True(s.Landed);
        double time = 0;
        while (!s.IsFinished && time < s.Duration + 1)
        {
            s.Update(1.0 / 60, anchors);
            time += 1.0 / 60;
            if ((int)Math.Round(time * 60) % 10 == 0)
            {
                var sink = new RecordingSink();
                s.Draw(new CgContext(sink), new SizeD(FX.W, FX.H), anchors, OverlayLayer.Behind);
                s.Draw(new CgContext(sink), new SizeD(FX.W, FX.H), anchors, OverlayLayer.Front);
                Assert.False(sink.SawNonFinite);
                Assert.Equal(0, sink.ClipDepth);
            }
        }
        Assert.True(s.IsFinished, $"{id}: did not finish within Duration + 1 s of the landing");
    }
}
