using Pengu.Core;
using Pengu.Core.Effects;
using Xunit;

namespace Pengu.Tests;

/// <summary>PHASE 8. Port of Tests/DragThrowTests.swift: shake detection, held mood, dizzy rule, comic text rules, and the
/// scene (scripted previews and randomised real flights from PetFlight): finishes, no NaN, stays inside the window. Drawing
/// goes into a RecordingSink (no pixels), which also checks for non-finite coordinates and balanced clips.</summary>
public class DragThrowTests
{
    /// <summary>Collects failures like the Swift <c>check</c> (one report with every failure instead of stopping at the first).</summary>
    sealed class Checks
    {
        readonly List<string> fails = [];
        int count;
        public void Check(bool ok, string msg) { if (ok) return; count++; if (fails.Count < 25) fails.Add(msg); }
        public void AssertNone() => Assert.True(count == 0, $"{count} failures:\n" + string.Join("\n", fails));
    }

    /// <summary>The Swift test's LCG and <c>Double.random(in: a...b, using:)</c> (stdlib algorithm: Lemire's
    /// next(upperBound: 2^53 + 1) scaled by 2^-53).</summary>
    sealed class Lcg(ulong seed)
    {
        ulong s = seed;
        public ulong Next() { unchecked { s = s * 6364136223846793005UL + 1442695040888963407UL; } return s; }
        ulong Next(ulong upperBound)
        {
            ulong random = Next();
            ulong high = Math.BigMul(random, upperBound, out ulong low);
            if (low < upperBound)
            {
                ulong t = unchecked(0UL - upperBound) % upperBound;
                while (low < t) { random = Next(); high = Math.BigMul(random, upperBound, out low); }
            }
            return high;
        }
        public double In(double a, double b)
        {
            const ulong max = 1UL << 53;
            ulong rand = Next(max + 1);
            if (rand == max) return b;
            return (b - a) * (rand * Math.ScaleB(1.0, -53)) + a;   // ulpOfOne / 2
        }
    }

    static readonly PenguinAnchors Anchors0 = new();

    // ---- testShake ----

    static bool RunShake(double hz, double amp, double seconds, bool axisY = false)
    {
        var d = new ShakeDetector(); bool any = false; double t = 0.0;
        while (t < seconds)
        {
            double v = Math.Sin(t * 2 * Math.PI * hz) * amp;
            if (d.Feed(t, axisY ? 0 : v, axisY ? v : 0)) any = true;
            t += 1.0 / 60;
        }
        return any;
    }

    [Fact]
    public void ShakeDetection()
    {
        Assert.True(RunShake(3.5, 500, 1.5), "fast shake detected");
        Assert.True(RunShake(3.5, 500, 1.5, axisY: true), "vertical shake detected");
        Assert.False(RunShake(0.75, 420, 6), "slow swing is not a shake");
        Assert.False(RunShake(4, 120, 3), "tiny jitter is not a shake");
        Assert.False(RunShake(1, 800, 3), "1 Hz swing (2 reversals/s) is not a shake");
        var d = new ShakeDetector();
        Assert.False(d.Feed(0, 500, 0), "first sample");
        _ = d.Feed(0.1, -500, 0); _ = d.Feed(0.2, 500, 0);
        Assert.True(!d.Feed(0.3, -500, 0) == false || d.Reversals.Count == 3, "3 reversals so far");
        Assert.True(d.Feed(0.4, 500, 0), "4 reversals within 1 s");
        Assert.False(d.Feed(2.0, 0, 0), "old reversals expire");
    }

    // ---- testRules ----

    [Fact]
    public void MoodDizzyAndTextRules()
    {
        Assert.Equal(DragLogic.HeldMood.Surprised, DragLogic.HeldMoodFor(10, 0));
        Assert.Equal(DragLogic.HeldMood.Calm, DragLogic.HeldMoodFor(50, 100));
        Assert.Equal(DragLogic.HeldMood.Worried, DragLogic.HeldMoodFor(100, 0));
        Assert.Equal(DragLogic.HeldMood.Worried, DragLogic.HeldMoodFor(10, 450));
        Assert.True(DragLogic.DizzyAfter(325) && !DragLogic.DizzyAfter(324), "dizzy threshold 325 pt/s");
        Assert.Null(DragLogic.LaunchText(200, rocket: false));
        Assert.Equal("WHEE!", DragLogic.LaunchText(400, rocket: false)?.Text);
        Assert.Equal("ZOOM!", DragLogic.LaunchText(1300, rocket: true)?.Text);
        Assert.Null(DragLogic.ImpactText(100, DragLogic.Surface.Floor, sticks: false, firstRocketBounce: false));
        Assert.Equal("BOING!", DragLogic.ImpactText(300, DragLogic.Surface.Floor, sticks: false, firstRocketBounce: false)?.Text);
        Assert.Equal("BONK!", DragLogic.ImpactText(600, DragLogic.Surface.Floor, sticks: false, firstRocketBounce: false)?.Text);
        Assert.Equal("BONK!", DragLogic.ImpactText(200, DragLogic.Surface.Floor, sticks: false, firstRocketBounce: true)?.Text);
        Assert.Equal("SPLAT!", DragLogic.ImpactText(400, DragLogic.Surface.Wall, sticks: true, firstRocketBounce: false)?.Text);
        Assert.Equal("BONK!", DragLogic.ImpactText(400, DragLogic.Surface.Ceiling, sticks: true, firstRocketBounce: false)?.Text);
    }

    [Fact]
    public void DragInputCopiesTheMotion()
    {
        var m = new PetMotion
        {
            Dragging = true, Airborne = true, Stuck = true, DragVelocity = new VectorD(3, -4), HeightAboveFloor = 42,
            FlightVelocity = new VectorD(-5, 6), Spin = 1.5,
        };
        var i = DragInput.From(m);
        Assert.Equal(new DragInput { Dragging = true, Airborne = true, Stuck = true, CursorVel = new VectorD(3, -4), Height = 42, FlightVel = new VectorD(-5, 6), Spin = 1.5 }, i);
        Assert.Equal(i, new DragInput(m));
        Assert.Equal(new DragInput { CursorVel = VectorD.Zero, FlightVel = VectorD.Zero }, new DragInput());
    }

    // ---- frame checks ----

    /// <summary>Checks one frame of a scene: finite pose, body centre and squash inside limits, texts inside the canvas.</summary>
    static void CheckFrame(Checks c, DragThrowScene s, string label)
    {
        var p = s.Pose;
        double[] vals = [p.RootX, p.RootY, p.RootRoll, p.Squash, p.RootScale, p.RootWidth, p.EyeOpen, p.HappyEyes, p.FeetRotL, p.FeetRotR];
        c.Check(vals.All(double.IsFinite), $"{label}: NaN in pose");
        // belly (the rotation pivot) stays near its rest place: only the scene offset moves it
        c.Check(p.Squash >= -0.4 && p.Squash <= 0.4 && p.RootWidth >= 0.5 && p.RootWidth <= 1.25, $"{label}: squash {p.Squash} width {p.RootWidth}");
        foreach (var t in s.Texts) c.Check(t.X > 40 && t.X < 360 && t.Y > 30 && t.Y < 210, $"{label}: text '{t.Text}' at {t.X},{t.Y}");
        c.Check(double.IsFinite(s.Drive.Rot) && Math.Abs(s.Drive.Dx) < 60 && Math.Abs(s.Drive.Dy) < 80, $"{label}: drive {s.Drive.Dx}, {s.Drive.Dy}");
    }

    /// <summary>Draws both layers into a fresh context; checks finite coordinates and that every clip was popped.</summary>
    static void DrawBoth(Checks c, DragThrowScene s, string label)
    {
        var sink = new RecordingSink();
        var ctx = new CgContext(sink);
        s.Draw(ctx, new SizeD(400, 480), Anchors0, OverlayLayer.Behind);
        c.Check(sink.ClipDepth == 0, $"{label}: clip depth {sink.ClipDepth} after the behind layer");
        s.Draw(ctx, new SizeD(400, 480), Anchors0, OverlayLayer.Front);
        c.Check(sink.ClipDepth == 0, $"{label}: clip depth {sink.ClipDepth} after the front layer");
        c.Check(!sink.SawNonFinite, $"{label}: non-finite coordinates drawn");
    }

    // ---- testPreviews ----

    [Fact]
    public void PreviewsFinishAndShowDizzyAsScripted()
    {
        var c = new Checks();
        foreach (var name in new[] { "drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling" })
        {
            foreach (var dt in new[] { 1.0 / 30, 1.0 / 60 })
            {
                var s = DragThrowScene.Preview(name);
                if (s == null) { c.Check(false, $"preview {name} missing"); continue; }
                double t = 0.0; int steps = 0; bool sawDizzy = false;
                while (!s.IsFinished && t < 12)
                {
                    s.Update(dt, Anchors0);
                    t += dt; steps++;
                    CheckFrame(c, s, name);
                    sawDizzy = sawDizzy || s.DizzyActive;
                    if (steps % 6 == 0) DrawBoth(c, s, name);
                }
                c.Check(s.IsFinished, $"{name}: did not finish (t={t})");
                c.Check(t > 2 && t < 9, $"{name}: length {t}");
                if (name != "drag.held") c.Check(sawDizzy, $"{name}: dizzy never shown");
                else c.Check(sawDizzy == false, $"drag.held: must not turn dizzy by itself ({sawDizzy})");
            }
        }
        c.Check(DragThrowScene.Preview("throw.nothing") == null, "unknown preview");
        c.AssertNone();
    }

    [Fact]
    public void PreviewNamesAreKnown()
    {
        Assert.Equal(6, DragThrowScene.PreviewNames.Count);
        foreach (var n in DragThrowScene.PreviewNames) Assert.True(DragThrowScene.HasPreview(n), n);
        Assert.False(DragThrowScene.HasPreview("throw.nothing"));
        Assert.False(DragThrowScene.HasPreview("fall.parachute"));
        Assert.Equal(DragThrowScene.DragPhase.Held, DragThrowScene.Preview("drag.held")!.Phase);
        Assert.Equal(DragThrowScene.DragPhase.Flying, DragThrowScene.Preview("throw.fly")!.Phase);
    }

    [Theory]
    [InlineData("drag.held")]
    [InlineData("drag.dizzy")]
    [InlineData("throw.fly")]
    [InlineData("throw.rocket")]
    [InlineData("throw.wall")]
    [InlineData("throw.ceiling")]
    public void PreviewRunsAndDrawsCleanly(string name)
    {
        var c = new Checks();
        var s = DragThrowScene.Preview(name) ?? throw new Exception($"preview {name} missing");
        IOverlayEffect fx = s;
        double t = 0; int frame = 0;
        while (!fx.IsFinished && t < 20)
        {
            fx.Update(1.0 / 60, Anchors0);
            t += 1.0 / 60; frame++;
            var p = s.Pose;
            c.Check(new[] { p.RootX, p.RootY, p.RootRoll, p.Squash, p.RootScale, p.RootWidth, p.EyeOpen, p.HappyEyes, p.FeetRotL, p.FeetRotR }.All(double.IsFinite), $"{name}: pose not finite at {t:0.00}");
            if (frame % 10 == 0) DrawBoth(c, s, $"{name} t={t:0.00}");
        }
        c.Check(fx.IsFinished && s.IsFinished, $"{name}: did not finish in 20 s");
        c.AssertNone();
    }

    // ---- testHeld ----

    [Fact]
    public void HeldPendulumMoodAndShakeDizzy()
    {
        var c = new Checks();
        var s = new DragThrowScene();
        s.StartHeld();
        double maxRot = 0.0;
        // swing: pointer moves right fast then stops
        for (int i = 0; i < 240; i++)
        {
            var m = new DragInput { Dragging = true };
            double t = i / 60.0;
            m.CursorVel = new VectorD(t < 0.5 ? 900 : 0, 0); m.Height = 120;
            s.Feed(m, 1.0 / 60);
            s.Update(1.0 / 60, Anchors0);
            maxRot = Math.Max(maxRot, Math.Abs(s.Drive.Rot));
            CheckFrame(c, s, "held");
        }
        c.Check(maxRot > 0.1 && maxRot <= DragThrowScene.PendLimit + 0.1, $"pendulum swings but stays bounded: {maxRot}");
        c.Check(Math.Abs(s.Drive.Rot) < 0.12, $"pendulum settles: {s.Drive.Rot}");
        c.Check(s.GetEyeKind() == DragThrowScene.EyeKind.Worried, "held high = worried eyes");
        // shaking -> dizzy, then calm again
        double dizzyAt = -1.0, dizzyEnd = -1.0;
        for (int i = 0; i < 420; i++)
        {
            double t = i / 60.0;
            var m = new DragInput { Dragging = true, Height = 40 };
            m.CursorVel = new VectorD(t < 1.5 ? Math.Sin(t * 2 * Math.PI * 3.5) * 500 : 0, 0);
            s.Feed(m, 1.0 / 60);
            s.Update(1.0 / 60, Anchors0);
            if (s.DizzyActive && dizzyAt < 0) dizzyAt = t;
            if (dizzyAt >= 0 && !s.DizzyActive && dizzyEnd < 0) dizzyEnd = t;
        }
        c.Check(dizzyAt >= 0 && dizzyAt < 1.2, $"shake turns dizzy within 1.2 s ({dizzyAt})");
        c.Check(dizzyEnd > 1.5 && dizzyEnd < 4.2, $"dizzy ends 1.5 s after the reversals leave the 1 s window ({dizzyEnd})");
        c.AssertNone();
    }

    [Fact]
    public void HeldSceneOutlivesTheBaseDurationThroughTheOverlayInterface()
    {
        var s = new DragThrowScene();
        s.StartHeld();
        IOverlayEffect fx = s;
        for (int i = 0; i < 60 * 6; i++)
        {
            s.Feed(new DragInput { Dragging = true, Height = 50 }, 1.0 / 60);
            fx.Update(1.0 / 60, Anchors0);
        }
        Assert.True(s.T > s.Duration);
        Assert.False(fx.IsFinished);
        Assert.False(s.IsFinished);
        // let go without any hand-over event: ends after 0.6 s idle
        for (int i = 0; i < 60; i++)
        {
            s.Feed(new DragInput(), 1.0 / 60);
            fx.Update(1.0 / 60, Anchors0);
        }
        Assert.True(fx.IsFinished);
        s.End();
        Assert.True(s.IsFinished);
    }

    // ---- live sequence ----

    [Fact]
    public void LiveHeldShakeThrowBounceSplatSettle()
    {
        var c = new Checks();
        var s = new DragThrowScene();
        s.StartHeld();
        IOverlayEffect fx = s;
        const double dt = 1.0 / 60;
        int frame = 0;
        void Step(DragInput m, string label)
        {
            s.Feed(m, dt);
            fx.Update(dt, Anchors0);
            frame++;
            CheckFrame(c, s, label);
            if (frame % 10 == 0) DrawBoth(c, s, label);
        }

        // held calm, then a held-low pause (surprised), then a 3.5 Hz shake
        for (int i = 0; i < 60; i++) Step(new DragInput { Dragging = true, Height = 50, CursorVel = new VectorD(120, 40) }, "held calm");
        c.Check(s.Phase == DragThrowScene.DragPhase.Held && s.GetEyeKind() == DragThrowScene.EyeKind.Normal, $"calm held: {s.Phase} {s.GetEyeKind()}");
        for (int i = 0; i < 30; i++) Step(new DragInput { Dragging = true, Height = 20 }, "held low");
        c.Check(s.GetEyeKind() == DragThrowScene.EyeKind.Surprised, $"held low = surprised ({s.GetEyeKind()})");
        bool sawDizzy = false;
        for (int i = 0; i < 120; i++)
        {
            double t = i * dt;
            Step(new DragInput { Dragging = true, Height = 60, CursorVel = new VectorD(Math.Sin(t * 2 * Math.PI * 3.5) * 600, Math.Cos(t * 2 * Math.PI * 3.5) * 150) }, "shake");
            sawDizzy |= s.DizzyActive;
        }
        c.Check(sawDizzy, "shaking makes it dizzy");
        c.Check(s.Phase == DragThrowScene.DragPhase.Held, $"still held after the shake ({s.Phase})");
        c.Check(s.CursorSpeed > 0, "cursor speed tracked");

        // throw
        var v = new VectorD(700, 420);
        s.OnThrown(v);
        c.Check(s.Phase == DragThrowScene.DragPhase.Flying, $"thrown -> flying ({s.Phase})");
        c.Check(s.Texts.Any(t => t.Text == "WHEE!"), "launch text WHEE!");
        for (int i = 0; i < 30; i++)
        {
            double k = i / 30.0;
            Step(new DragInput { Airborne = true, FlightVel = new VectorD(700 - 100 * k, 420 - 900 * k), Spin = 5 }, "flying");
        }
        c.Check(s.Phase == DragThrowScene.DragPhase.Flying, $"flying ({s.Phase})");
        c.Check(s.GetEyeKind() == DragThrowScene.EyeKind.Happy, $"first flight = happy eyes ({s.GetEyeKind()})");

        // floor bounce
        s.OnBounced(400, new VectorD(0, 1));
        c.Check(s.Phase == DragThrowScene.DragPhase.Flying, $"bounce keeps flying ({s.Phase})");
        c.Check(s.Texts.Any(t => t.Text == "BOING!"), "bounce text BOING!");
        c.Check(s.GetEyeKind() == DragThrowScene.EyeKind.Bonk, $"a hard bounce (800 px/s) = bonk eyes for 0.4 s ({s.GetEyeKind()})");
        for (int i = 0; i < 30; i++) Step(new DragInput { Airborne = true, FlightVel = new VectorD(560, 160 - 10 * i), Spin = 3 }, "after bounce");
        c.Check(s.GetEyeKind() == DragThrowScene.EyeKind.Surprised, $"after a bounce = surprised ({s.GetEyeKind()})");

        // wall splat (right wall), stuck, then peels off
        s.OnWallSplat(1);
        c.Check(s.Phase == DragThrowScene.DragPhase.StuckWall, $"wall splat -> stuck ({s.Phase})");
        c.Check(s.Texts.Any(t => t.Text == "SPLAT!"), "SPLAT! text");
        c.Check(s.Drive.Dx >= -60 && s.Drive.Dx <= 60, "drive inside limits");
        bool stuckDizzy = false;
        for (int i = 0; i < 50; i++)
        {
            Step(new DragInput { Airborne = true, Stuck = true, FlightVel = new VectorD(0, -40) }, "stuck");
            c.Check(s.Phase == DragThrowScene.DragPhase.StuckWall, $"stays stuck while the window is stuck ({s.Phase})");
            stuckDizzy |= s.DizzyActive;
        }
        c.Check(stuckDizzy, "stuck to the wall turns dizzy after the bonk look");
        Step(new DragInput { Airborne = true, FlightVel = new VectorD(-60, -150), Spin = 1.5 }, "peel off");
        c.Check(s.Phase == DragThrowScene.DragPhase.Flying, $"peeled off -> flying ({s.Phase})");
        for (int i = 0; i < 20; i++) Step(new DragInput { Airborne = true, FlightVel = new VectorD(-60, -150 - 10 * i), Spin = 1.2 }, "falling");
        s.OnBounced(300, new VectorD(0, 1));

        // settle: dizzy get-up (the splat was a hard hit), then the scene ends by itself
        s.OnSettled();
        c.Check(s.Phase == DragThrowScene.DragPhase.Recover, $"settled -> recover ({s.Phase})");
        double tr = 0; bool recoverDizzy = false;
        while (!fx.IsFinished && tr < 6)
        {
            Step(new DragInput(), "recover");
            recoverDizzy |= s.DizzyActive;
            tr += dt;
        }
        c.Check(recoverDizzy, "hard impact = dizzy get-up");
        c.Check(fx.IsFinished && s.IsFinished, $"finishes after settling (t={tr})");
        c.Check(tr > 1.4 && tr < 3.1, $"get-up length {tr}");
        // a settle while held is ignored
        var h = new DragThrowScene(); h.StartHeld(); h.OnSettled();
        c.Check(h.Phase == DragThrowScene.DragPhase.Held, "settle while held is ignored");
        c.AssertNone();
    }

    // ---- testRandomFlights ----

    [Fact]
    public void RandomFlightsFinishAndSometimesTurnDizzy()
    {
        var c = new Checks();
        var rng = new Lcg(2026);
        double R(double a, double b) => rng.In(a, b);
        var vf = new RectD(0, 0, 1440, 860);
        const double floorY = 40;
        var br = PetGeometry.BodyRectMac;
        var bounds = FlightBounds.Make(vf, new RectD(br.X, br.Y, br.W, br.H), floorY);
        int finishedAll = 0, hard = 0, dizzyRuns = 0;
        for (int trial = 0; trial < 300; trial++)
        {
            double ang = R(0, 2 * Math.PI), sp = R(230, 1650);
            var v = new VectorD(Math.Cos(ang) * sp, Math.Sin(ang) * sp);
            double x0 = R(100, 1300), y0 = R(40, 700);
            var fs = new FlightState(x0, y0, v, bounds);
            var s = new DragThrowScene();
            s.StartHeld();
            s.OnThrown(v);
            double t = 0.0, settledAt = -1.0; bool sawDizzy = false;
            while (!s.IsFinished && t < 25)
            {
                const double dt = 1.0 / 60;
                var events = PetFlight.Step(ref fs, bounds, dt);
                var m = new DragInput
                {
                    Airborne = fs.CurrentPhase.Kind != FlightState.PhaseKind.Settled,
                    FlightVel = new VectorD(fs.Vx, fs.Vy),
                    Spin = fs.Spin,
                };
                if (fs.CurrentPhase.Kind is FlightState.PhaseKind.StuckWall or FlightState.PhaseKind.StuckCeiling) m.Stuck = true;
                foreach (var e in events)
                {
                    switch (e.Kind)
                    {
                        case FlightEventKind.Bounce: s.OnBounced(e.Speed, e.Normal); break;
                        case FlightEventKind.WallSplat: s.OnWallSplat(e.Side); break;
                        case FlightEventKind.CeilingBonk: s.OnCeilingBonk(); break;
                        case FlightEventKind.Settled:
                            m.Airborne = false; m.FlightVel = VectorD.Zero; m.Spin = 0; s.OnSettled();
                            if (settledAt < 0) settledAt = t;
                            break;
                    }
                }
                s.Feed(m, dt);
                s.Update(dt, Anchors0);
                sawDizzy = sawDizzy || s.DizzyActive;
                CheckFrame(c, s, $"flight {trial}");
                if ((int)(t * 60) % 9 == 0) DrawBoth(c, s, $"flight {trial}");
                t += dt;
            }
            if (s.IsFinished) finishedAll++;
            else c.Check(false, $"flight {trial} did not finish; v={v}");
            if (settledAt >= 0) c.Check(t - settledAt < 3.5, $"flight {trial}: effect outlives the settle by {t - settledAt} s");
            if (sawDizzy) dizzyRuns++;
            if (sp > 1000) hard++;
        }
        c.Check(finishedAll == 300, $"all random flights finish ({finishedAll}/300)");
        c.Check(dizzyRuns > 30, $"hard impacts make it dizzy sometimes ({dizzyRuns} runs)");
        c.AssertNone();
    }
}
