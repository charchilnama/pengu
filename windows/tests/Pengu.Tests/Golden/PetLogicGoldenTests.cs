using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>Replays windows/spec/golden/pet_logic.json against PetLogic (abs 1e-6, rel 1e-7; enums exact) and checks params.json constants.</summary>
public class PetLogicGoldenTests
{
    const double Abs = 1e-6, Rel = 1e-7;

    static JsonElement G => Spec.Golden("pet_logic.json");

    static double D(JsonElement e, string name) => e.GetProperty(name).GetDouble();
    static bool B(JsonElement e, string name) => e.GetProperty(name).GetBoolean();
    static string S(JsonElement e, string name) => e.GetProperty(name).GetString()!;
    static ActivityLevel Level(JsonElement e) => (ActivityLevel)e.GetProperty("level").GetInt32();
    static double[] Arr(JsonElement e, string name) => Spec.Doubles(e.GetProperty(name));
    static RectD Rect(JsonElement e, string name) { var a = Arr(e, name); return new RectD(a[0], a[1], a[2], a[3]); }
    static RangeD Range(JsonElement e, string name) { var a = Arr(e, name); return new RangeD(a[0], a[1]); }
    static PointD Pt(JsonElement e, string name) { var a = Arr(e, name); return new PointD(a[0], a[1]); }
    static string Name(PetActivity a) { var s = a.ToString(); return char.ToLowerInvariant(s[0]) + s[1..]; }
    static string Name(PetLogic.ReleaseKind k) => k.ToString().ToLowerInvariant();

    [Fact]
    public void ClassifyRelease()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("classifyRelease").EnumerateArray())
            m.Equal(Name(PetLogic.ClassifyRelease(D(c, "speed"))), S(c, "kind"), $"classifyRelease({D(c, "speed")})");
        m.AssertNone("classifyRelease");
    }

    [Fact]
    public void ReleaseVelocity()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("releaseVelocity").EnumerateArray())
        {
            var name = S(c, "name");
            var samples = c.GetProperty("samples").EnumerateArray().Select(r => Spec.Doubles(r))
                .Select(a => new PetLogic.PointerSample(a[0], new PointD(a[1], a[2]))).ToList();
            var v = PetLogic.ReleaseVelocity(samples, D(c, "now"));
            m.Near(v.Dx, D(c, "vx"), Abs, Rel, $"releaseVelocity[{name}].vx");
            m.Near(v.Dy, D(c, "vy"), Abs, Rel, $"releaseVelocity[{name}].vy");
        }
        m.AssertNone("releaseVelocity");
    }

    [Fact]
    public void FallStep()
    {
        var m = new Mismatches();
        int ci = 0;
        foreach (var c in G.GetProperty("fallStep").EnumerateArray())
        {
            double dt = D(c, "dt"), scale = D(c, "scale");
            double? limit = c.GetProperty("speedLimit").ValueKind == JsonValueKind.Null ? null : D(c, "speedLimit");
            double y = D(c, "y0"), v = D(c, "v0");
            const double floorY = 0; // not stored in the golden file: the last row lands at y = 0
            foreach (var row in c.GetProperty("rows").EnumerateArray())
            {
                var r = Spec.Doubles(row);
                var res = PetLogic.FallStep(y, v, floorY, dt, limit, scale);
                string w = $"fallStep[{ci}] step {r[0]}";
                m.Near(res.Y, r[1], Abs, Rel, w + " y");
                m.Near(res.V, r[2], Abs, Rel, w + " v");
                m.Near(res.LandedSpeed ?? -1, r[3], Abs, Rel, w + " landedSpeed");
                y = res.Y; v = res.V;
            }
            ci++;
        }
        m.AssertNone("fallStep");
    }

    [Fact]
    public void HopAndEase()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("hopAndEase").EnumerateArray())
        {
            double p = D(c, "progress");
            m.Near(PetLogic.HopOffset(p), D(c, "hopOffset"), Abs, Rel, $"hopOffset({p})");
            m.Near(PetLogic.HopOffset(p, 1.6), D(c, "hopOffset_scale1.6"), Abs, Rel, $"hopOffset({p}, 1.6)");
            m.Near(PetLogic.EaseInOut(p), D(c, "easeInOut"), Abs, Rel, $"easeInOut({p})");
        }
        m.AssertNone("hopAndEase");
    }

    [Fact]
    public void StepToward()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("stepToward").EnumerateArray())
        {
            var r = PetLogic.StepToward(D(c, "x"), D(c, "target"), D(c, "speed"), D(c, "dt"));
            string w = $"stepToward({D(c, "x")}, {D(c, "target")})";
            m.Near(r.X, D(c, "x_out"), Abs, Rel, w + " x");
            m.Equal(r.Arrived, B(c, "arrived"), w + " arrived");
        }
        m.AssertNone("stepToward");
    }

    [Fact]
    public void WalkRange()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("walkRange").EnumerateArray())
        {
            var r = PetLogic.WalkRange(Rect(c, "visibleFrame"), D(c, "panelWidth"));
            m.Near(r.LowerBound, D(c, "lo"), Abs, Rel, "walkRange lo");
            m.Near(r.UpperBound, D(c, "hi"), Abs, Rel, "walkRange hi");
        }
        m.AssertNone("walkRange");
    }

    [Fact]
    public void ClampDragOrigin()
    {
        var m = new Mismatches();
        int i = 0;
        foreach (var c in G.GetProperty("clampDragOrigin").EnumerateArray())
        {
            var ps = Arr(c, "panelSize");
            var r = PetLogic.ClampDragOrigin(Pt(c, "origin"), new SizeD(ps[0], ps[1]), Rect(c, "visibleFrame"), D(c, "margin"), D(c, "floorY"));
            var e = Arr(c, "result");
            m.Near(r.X, e[0], Abs, Rel, $"clampDragOrigin[{i}].x");
            m.Near(r.Y, e[1], Abs, Rel, $"clampDragOrigin[{i}].y");
            i++;
        }
        m.AssertNone("clampDragOrigin");
    }

    [Fact]
    public void FloorY()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("floorY").EnumerateArray())
            m.Near(PetLogic.FloorY(D(c, "visibleMinY"), D(c, "feetY")), D(c, "floorY"), Abs, Rel, $"floorY({D(c, "visibleMinY")}, {D(c, "feetY")})");
        m.AssertNone("floorY");
    }

    [Fact]
    public void NextActivity()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("nextActivity").EnumerateArray())
        {
            var level = Level(c);
            bool roaming = B(c, "roaming");
            double step = D(c, "rollStep");
            int i = 0;
            foreach (var a in c.GetProperty("activities").EnumerateArray())
            {
                double roll = i * step;
                m.Equal(Name(PetLogic.NextActivity(roll, roaming, level)), a.GetString()!, $"nextActivity(level {level}, roaming {roaming}, roll {roll:R})");
                i++;
            }
        }
        m.AssertNone("nextActivity");
    }

    [Fact]
    public void WalkTarget()
    {
        var m = new Mismatches();
        int i = 0;
        foreach (var c in G.GetProperty("walkTarget").EnumerateArray())
        {
            var r = PetLogic.WalkTarget(D(c, "x"), Range(c, "range"), D(c, "side"), D(c, "pos"));
            string w = $"walkTarget[{i}] x={D(c, "x")} side={D(c, "side")} pos={D(c, "pos")}";
            var t = c.GetProperty("target");
            if (t.ValueKind == JsonValueKind.Null) m.Equal(r.HasValue, false, w + " (expected no room)");
            else if (r is { } v) m.Near(v, t.GetDouble(), Abs, Rel, w);
            else m.Equal<double?>(null, t.GetDouble(), w);
            i++;
        }
        m.AssertNone("walkTarget");
    }

    [Fact]
    public void SleepDelay()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("sleepDelayMinutes").EnumerateArray())
        {
            double r = PetLogic.SleepDelay(c.GetProperty("minutes").GetInt32(), D(c, "roll"), Level(c));
            string w = $"sleepDelay(minutes {c.GetProperty("minutes")}, roll {D(c, "roll")}, level {Level(c)})";
            var e = c.GetProperty("delay");
            if (e.ValueKind == JsonValueKind.String) m.Equal(double.IsPositiveInfinity(r), e.GetString() == "infinity", w + " infinity");
            else m.Near(r, e.GetDouble(), Abs, Rel, w);
        }
        foreach (var c in G.GetProperty("sleepDelayRoll").EnumerateArray())
            m.Near(PetLogic.SleepDelay(D(c, "roll")), D(c, "delay"), Abs, Rel, $"sleepDelay(roll {D(c, "roll")})");
        m.AssertNone("sleepDelay");
    }

    [Fact]
    public void SleepAndCursorRules()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("shouldSleep").EnumerateArray())
            m.Equal(PetLogic.ShouldSleep(D(c, "idleFor"), D(c, "delay"), D(c, "cursorDistance"), D(c, "scale")), B(c, "shouldSleep"), $"shouldSleep({c})");
        foreach (var c in G.GetProperty("noticesCursor").EnumerateArray())
            m.Equal(PetLogic.NoticesCursor(D(c, "distance"), D(c, "scale")), B(c, "noticesCursor"), $"noticesCursor({c})");
        foreach (var c in G.GetProperty("isCursorActive").EnumerateArray())
            m.Equal(PetLogic.IsCursorActive(D(c, "distance"), D(c, "moved")), B(c, "isCursorActive"), $"isCursorActive({c})");
        m.AssertNone("sleep/cursor rules");
    }

    [Fact]
    public void PauseDuration()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("pauseDuration").EnumerateArray())
            m.Near(PetLogic.PauseDuration(D(c, "roll"), Level(c)), D(c, "pause"), Abs, Rel, $"pauseDuration(level {Level(c)}, roll {D(c, "roll")})");
        m.AssertNone("pauseDuration");
    }

    [Fact]
    public void ResizedOrigin()
    {
        var m = new Mismatches();
        int i = 0;
        foreach (var c in G.GetProperty("resizedOrigin").EnumerateArray())
        {
            var ns = Arr(c, "newSize");
            var r = PetLogic.ResizedOrigin(Pt(c, "origin"), Pt(c, "oldFeet"), Pt(c, "newFeet"), new SizeD(ns[0], ns[1]),
                Rect(c, "visibleFrame"), D(c, "floorY"), B(c, "grounded"));
            var e = Arr(c, "result");
            m.Near(r.X, e[0], Abs, Rel, $"resizedOrigin[{i}].x");
            m.Near(r.Y, e[1], Abs, Rel, $"resizedOrigin[{i}].y");
            i++;
        }
        m.AssertNone("resizedOrigin");
    }

    [Fact]
    public void PlanWithScriptedRolls()
    {
        var m = new Mismatches();
        int i = 0;
        foreach (var c in G.GetProperty("plan").GetProperty("cases").EnumerateArray())
        {
            var rolls = Arr(c, "rolls");
            int used = 0;
            double Roll() { double r = used < rolls.Length ? rolls[used] : 0.5; used++; return r; }
            var p = PetLogic.Plan(D(c, "x"), Range(c, "range"), B(c, "roaming"), B(c, "multiScreen"), Level(c),
                D(c, "speedFactor"), D(c, "scale"), Roll);
            string w = $"plan[{i}] rolls=[{string.Join(",", rolls)}] level={Level(c)} roaming={B(c, "roaming")} multi={B(c, "multiScreen")}";
            m.Equal(used, c.GetProperty("rollsConsumed").GetInt32(), w + " rollsConsumed");
            m.Equal(Name(p.Activity), S(c, "activity"), w + " activity");
            m.Near(p.Duration, D(c, "duration"), Abs, Rel, w + " duration");
            m.Near(p.TargetX, D(c, "targetX"), Abs, Rel, w + " targetX");
            m.Near(p.Speed, D(c, "speed"), Abs, Rel, w + " speed");
            i++;
        }
        m.AssertNone("plan");
    }

    // ---- params.json (constants, 1e-9)

    static void Const(Mismatches m, JsonElement section, string key, double actual)
    {
        var e = section.GetProperty(key).GetProperty("value");
        m.Near(actual, e.GetDouble(), 1e-9, 1e-9, key);
    }

    static void ConstRange(Mismatches m, JsonElement section, string key, RangeD actual)
    {
        var a = Spec.Doubles(section.GetProperty(key).GetProperty("value"));
        m.Near(actual.LowerBound, a[0], 1e-9, 1e-9, key + " lower");
        m.Near(actual.UpperBound, a[1], 1e-9, 1e-9, key + " upper");
    }

    [Fact]
    public void ParamsPetLogicConstants()
    {
        var p = Spec.Params.GetProperty("petLogic");
        var m = new Mismatches();
        ConstRange(m, p, "walkSpeedRange", PetLogic.WalkSpeedRange);
        Const(m, p, "minWalkDistance", PetLogic.MinWalkDistance);
        Const(m, p, "hopDuration", PetLogic.HopDuration);
        Const(m, p, "hopHeight", PetLogic.HopHeight);
        Const(m, p, "travelDuration", PetLogic.TravelDuration);
        Const(m, p, "travelChance", PetLogic.TravelChance);
        Const(m, p, "noticeDistance", PetLogic.NoticeDistance);
        Const(m, p, "sleepCursorDistance", PetLogic.SleepCursorDistance);
        ConstRange(m, p, "sleepDelayRange", PetLogic.SleepDelayRange);
        ConstRange(m, p, "lookDuration", PetLogic.LookDuration);
        ConstRange(m, p, "restDuration", PetLogic.RestDuration);
        ConstRange(m, p, "pauseBetween", PetLogic.PauseBetween);
        Const(m, p, "dragMargin", PetLogic.DragMargin);
        Const(m, p, "dragThreshold", PetLogic.DragThreshold);
        Const(m, p, "gravity", PetLogic.Gravity);
        Const(m, p, "maxFallSpeed", PetLogic.MaxFallSpeed);
        Const(m, p, "floorLift", PetLogic.FloorLift);
        Const(m, p, "throwSpeed", PetLogic.ThrowSpeed);
        Const(m, p, "rocketSpeed", PetLogic.RocketSpeed);
        Const(m, p, "maxReleaseSpeed", PetLogic.MaxReleaseSpeed);
        Const(m, p, "velocityWindow", PetLogic.VelocityWindow);

        // walkRangeEdgeFactor (0.2 x panel width): observable through WalkRange.
        var wr = PetLogic.WalkRange(new RectD(0, 0, 1000, 500), 100);
        Const(m, p, "walkRangeEdgeFactor", -wr.LowerBound / 100);

        foreach (var lvl in p.GetProperty("activityLevels").GetProperty("value").EnumerateArray())
        {
            var l = (ActivityLevel)lvl.GetProperty("rawValue").GetInt32();
            string n = S(lvl, "name");
            m.Equal(l.Label().ToLowerInvariant(), n, "activityLevel name " + n);
            m.Near(l.PauseFactor(), D(lvl, "pauseFactor"), 1e-9, 1e-9, n + " pauseFactor");
            m.Near(l.SleepFactor(), D(lvl, "sleepFactor"), 1e-9, 1e-9, n + " sleepFactor");
            var rc = Arr(lvl, "roamingCuts");
            var sc = Arr(lvl, "stationaryCuts");
            var r = l.RoamingCuts(); var s = l.StationaryCuts();
            m.Near(r.Walk, rc[0], 1e-9, 1e-9, n + " roaming walk");
            m.Near(r.Look, rc[1], 1e-9, 1e-9, n + " roaming look");
            m.Near(r.Hop, rc[2], 1e-9, 1e-9, n + " roaming hop");
            m.Near(s.Look, sc[0], 1e-9, 1e-9, n + " stationary look");
            m.Near(s.RestCut, sc[1], 1e-9, 1e-9, n + " stationary rest");
        }

        foreach (var f in p.GetProperty("idleFrequencies").GetProperty("value").EnumerateArray())
        {
            var freq = (IdleFrequency)f.GetProperty("rawValue").GetInt32();
            string n = S(f, "name");
            m.Equal(freq.Label().ToLowerInvariant(), n, "idleFrequency name " + n);
            var iv = f.GetProperty("interval");
            var actual = freq.Interval();
            if (iv.ValueKind == JsonValueKind.Null) m.Equal(actual.HasValue, false, n + " interval null");
            else
            {
                var parts = Spec.Doubles(iv);
                m.Near(actual?.LowerBound ?? double.NaN, parts[0], 1e-9, 1e-9, n + " interval min");
                m.Near(actual?.UpperBound ?? double.NaN, parts[1], 1e-9, 1e-9, n + " interval max");
            }
        }
        m.AssertNone("params.petLogic");
    }

    // ---- hand-written checks of the ported types that the golden file does not cover

    [Fact]
    public void IdleReactionSchedulerBehaves()
    {
        var rolls = new Queue<double>([0.5, 0.0, 0.99]);
        var sched = new IdleReactionScheduler(IdleFrequency.Normal, () => rolls.Count > 0 ? rolls.Dequeue() : 0.5);
        Assert.Equal(65, sched.Remaining, 9); // 40 + 0.5 * 50
        Assert.Null(sched.Tick(10, eligible: false));
        Assert.Equal(65, sched.Remaining, 9);
        Assert.Null(sched.Tick(64, eligible: true));
        Assert.Equal("wink", sched.Tick(1, eligible: true)); // new delay roll 0.0 -> 40, reaction roll 0.99 -> index 3
        Assert.Equal(40, sched.Remaining, 9);
    }

    [Fact]
    public void FurQualityShellScale()
    {
        Assert.Equal(0.8f, FurQuality.Auto.ShellScale(0.8f));
        Assert.Equal(0.5f, FurQuality.Low.ShellScale(0.8f));
        Assert.Equal(0.3f, FurQuality.Low.ShellScale(0.3f));
        Assert.Equal(1f, FurQuality.High.ShellScale(0.6f));
    }

    [Fact]
    public void PetPrefsDefaultsAndClamp()
    {
        var d = new PetPrefs();
        Assert.Equal(1.0, d.Scale);
        Assert.Equal(1.0, d.WalkFactor);
        Assert.True(d.AllowsFallScenes);
        var p = (d with { SizePercent = 500, WalkSpeedPercent = 1, ReduceMotion = true, Activity = ActivityLevel.Lively }).Clamped;
        Assert.Equal(160, p.SizePercent);
        Assert.Equal(50, p.WalkSpeedPercent);
        Assert.False(p.AllowsFallScenes);
        Assert.Equal(d with { }, p.Reset(PetPrefs.Section.Behaviour).Reset(PetPrefs.Section.Effects).Reset(PetPrefs.Section.Size));
    }
}


