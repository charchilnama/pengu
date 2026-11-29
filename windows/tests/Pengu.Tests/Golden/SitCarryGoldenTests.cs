using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>Replays windows/spec/golden/sit_carry.json and checks the constants in params.json (sitCarryAndAnimator).</summary>
public class SitCarryGoldenTests
{
    const double Abs = 1e-8;
    static JsonElement G => Spec.Golden("sit_carry.json");

    // The file stores dt with 9-10 significant digits; the exporter used the exact value (1/60, 1/30).
    static double Dt(double printed)
    {
        foreach (var exact in new[] { 1.0 / 60, 1.0 / 30 })
            if (Math.Abs(printed - exact) < 1e-9) return exact;
        return printed;
    }

    static double Vel(JsonElement e) => e.ValueKind == JsonValueKind.String
        ? e.GetString() switch { "nan" => double.NaN, "inf" => double.PositiveInfinity, "-inf" => double.NegativeInfinity, var s => throw new InvalidOperationException(s) }
        : e.GetDouble();

    [Fact]
    public void SitMotion_Scenarios()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("sit").EnumerateArray())
        {
            string name = c.GetProperty("name").GetString()!;
            var rows = c.GetProperty("rows").EnumerateArray().ToArray();
            var sit = new SitMotion();
            double t = 0;
            int row = 0;
            foreach (var seg in c.GetProperty("segments").EnumerateArray())
            {
                double dt = Dt(seg.GetProperty("dt").GetDouble());
                bool sitting = seg.GetProperty("sitting").GetBoolean();
                bool busy = seg.GetProperty("busy").GetBoolean();
                bool rm = seg.GetProperty("reduceMotion").GetBoolean();
                int frames = seg.GetProperty("frames").GetInt32();
                for (int f = 0; f < frames; f++, row++)
                {
                    var pose = sit.Update(dt, sitting, busy, rm);
                    t += Math.Clamp(dt, 0, 0.1);
                    var r = rows[row];
                    double[] exp = r.EnumerateArray().Select(e => e.GetDouble()).ToArray();
                    double[] act =
                    [
                        t, sit.Progress, sit.Depth, sit.IsMoving ? 1 : 0,
                        pose.Drop, pose.Lean, pose.FeetRot, pose.FlipperSettle, pose.Squash,
                        pose.HeadPitch, pose.EyeOpen, pose.Breath, pose.Depth,
                    ];
                    string[] cols = ["t", "progress", "depth", "isMoving", "drop", "lean", "feetRot", "flipperSettle", "squash", "headPitch", "eyeOpen", "breath", "poseDepth"];
                    for (int k = 0; k < exp.Length; k++)
                        m.Near(act[k], exp[k], Abs, 0, $"sit[{name}] frame {row} {cols[k]}");
                }
            }
            m.Equal(row, rows.Length, $"sit[{name}] row count");
        }
        m.AssertNone("sit");
    }

    [Fact]
    public void SitMotion_Reset_And_NonFiniteDt()
    {
        var sit = new SitMotion();
        sit.Reset(true);
        Assert.Equal(G.GetProperty("sitResetToSeatedProgress").GetDouble(), sit.Progress);
        var s2 = new SitMotion();
        s2.Update(double.NaN, true);
        Assert.Equal(G.GetProperty("sitNonFiniteDtProgress").GetDouble(), s2.Progress);
    }

    [Fact]
    public void CarryPendulum_Scenarios()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("carry").EnumerateArray())
        {
            string name = c.GetProperty("name").GetString()!;
            var rows = c.GetProperty("rows").EnumerateArray().ToArray();
            var carry = new CarryPendulum();
            double t = 0;
            int row = 0;
            foreach (var seg in c.GetProperty("segments").EnumerateArray())
            {
                double dt = Dt(seg.GetProperty("dt").GetDouble());
                double vel = Vel(seg.GetProperty("velX"));
                bool active = seg.GetProperty("active").GetBoolean();
                bool rm = seg.GetProperty("reduceMotion").GetBoolean();
                int frames = seg.GetProperty("frames").GetInt32();
                for (int f = 0; f < frames; f++, row++)
                {
                    double roll = carry.Update(dt, vel, active, rm);
                    t += Math.Clamp(dt, 0, 0.1);
                    var exp = rows[row].EnumerateArray().Select(e => e.GetDouble()).ToArray();
                    m.Near(t, exp[0], Abs, 0, $"carry[{name}] frame {row} t");
                    m.Near(roll, exp[1], Abs, 0, $"carry[{name}] frame {row} roll");
                    m.Near(carry.Angle, exp[2], Abs, 0, $"carry[{name}] frame {row} angle");
                }
            }
            m.Equal(row, rows.Length, $"carry[{name}] row count");
        }
        m.AssertNone("carry");
    }

    [Fact]
    public void Constants_Match_Params()
    {
        var p = Spec.Params.GetProperty("sitCarryAndAnimator");
        var m = new Mismatches();
        void C(string key, double actual) => m.Near(actual, p.GetProperty(key).GetProperty("value").GetDouble(), 1e-9, 1e-9, key);
        C("sitDownDuration", SitMotion.DownDuration);
        C("sitUpDuration", SitMotion.UpDuration);
        C("sitBusyDepth", SitMotion.BusyDepth);
        C("carryOmega", CarryPendulum.Omega);
        C("carryZeta", CarryPendulum.Zeta);
        C("carryVelScale", CarryPendulum.VelScale);
        C("carryMaxTilt", CarryPendulum.MaxTilt);
        C("carryIdleSway", CarryPendulum.IdleSway);
        C("blinkDuration", BlinkScheduler.Duration);
        C("animatorSeed", 20261012);
        m.AssertNone("params.sitCarryAndAnimator");
    }
}
