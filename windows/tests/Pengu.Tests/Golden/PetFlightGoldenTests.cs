using System.Text.Json;
using Pengu.Core;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>Replays the 200 throws of windows/spec/golden/pet_flight.json (abs 1e-5, rel 1e-6; events and phases exact).</summary>
public class PetFlightGoldenTests
{
    const double Abs = 1e-5, Rel = 1e-6;

    static JsonElement G => Spec.Golden("pet_flight.json");

    static string PhaseName(FlightState.Phase p) => p.Kind switch
    {
        FlightState.PhaseKind.Flying => "flying",
        FlightState.PhaseKind.StuckWall => $"stuckWall:{p.Side}",
        FlightState.PhaseKind.StuckCeiling => "stuckCeiling",
        _ => "settled",
    };

    static string EventText(FlightEvent e) => e.Kind switch
    {
        FlightEventKind.Bounce => $"bounce(speed {e.Speed:R}, normal ({e.Normal.Dx}, {e.Normal.Dy}))",
        FlightEventKind.WallSplat => $"wallSplat(side {e.Side})",
        FlightEventKind.CeilingBonk => "ceilingBonk",
        _ => "settled",
    };

    [Fact]
    public void LaunchSpin()
    {
        var m = new Mismatches();
        foreach (var c in G.GetProperty("launchSpin").EnumerateArray())
        {
            double vx = c.GetProperty("vx").GetDouble();
            m.Near(PetFlight.LaunchSpin(vx), c.GetProperty("spin").GetDouble(), Abs, Rel, $"launchSpin({vx})");
            m.Near(PetFlight.LaunchSpin(vx, 1.6), c.GetProperty("spin_scale1.6").GetDouble(), Abs, Rel, $"launchSpin({vx}, 1.6)");
        }
        m.AssertNone("launchSpin");
    }

    [Fact]
    public void AllFlightsReplay()
    {
        var flights = G.GetProperty("flights");
        Assert.Equal(200, flights.GetArrayLength());
        var m = new Mismatches();
        int failedFlights = 0;
        var firstBad = new List<string>();

        foreach (var f in flights.EnumerateArray())
        {
            int id = f.GetProperty("id").GetInt32();
            int before = m.Count;
            string tag = $"flight {id}";
            double scale = f.GetProperty("scale").GetDouble();
            // The file prints dt with 9-10 digits (0.0166666667); the exporter ran with the exact 1/60 or 1/30.
            double dt = 1.0 / Math.Round(1.0 / f.GetProperty("dt").GetDouble());
            var bb = Spec.Doubles(f.GetProperty("bounds"));
            var bounds = new FlightBounds(bb[0], bb[1], bb[2], bb[3]);
            var st = Spec.Doubles(f.GetProperty("start"));
            var s = new FlightState(st[0], st[1], new VectorD(st[2], st[3]), bounds, scale);

            var sc = Spec.Doubles(f.GetProperty("startAfterClamp"));
            m.Near(s.X, sc[0], Abs, Rel, tag + " startAfterClamp.x");
            m.Near(s.Y, sc[1], Abs, Rel, tag + " startAfterClamp.y");
            m.Near(s.Vx, sc[2], Abs, Rel, tag + " startAfterClamp.vx");
            m.Near(s.Vy, sc[3], Abs, Rel, tag + " startAfterClamp.vy");
            m.Near(s.Spin, sc[4], Abs, Rel, tag + " startAfterClamp.spin");

            int expectedFrames = f.GetProperty("frames").GetInt32();
            var rows = new Dictionary<int, (double X, double Y, double Vx, double Vy, double Spin, string Phase)>();
            var events = new List<(int Frame, FlightEvent E)>();
            rows[0] = (s.X, s.Y, s.Vx, s.Vy, s.Spin, PhaseName(s.CurrentPhase));
            int frame = 0;
            while (s.CurrentPhase.Kind != FlightState.PhaseKind.Settled && frame < expectedFrames + 600)
            {
                frame++;
                foreach (var e in PetFlight.Step(ref s, bounds, dt)) events.Add((frame, e));
                if (frame % 4 == 0 || s.CurrentPhase.Kind == FlightState.PhaseKind.Settled)
                    rows[frame] = (s.X, s.Y, s.Vx, s.Vy, s.Spin, PhaseName(s.CurrentPhase));
            }
            m.Equal(frame, expectedFrames, tag + " frames");

            // state rows: report only the first diverging row of a flight
            bool rowFailed = false;
            foreach (var row in f.GetProperty("rows").EnumerateArray())
            {
                int fr = row[0].GetInt32();
                if (!rows.TryGetValue(fr, out var r)) { m.Equal(false, true, $"{tag} row for frame {fr} missing"); continue; }
                var local = new Mismatches();
                string w = $"{tag} frame {fr}";
                local.Equal(r.Phase, row[6].GetString()!, w + " phase");
                local.Near(r.X, row[1].GetDouble(), Abs, Rel, w + " x");
                local.Near(r.Y, row[2].GetDouble(), Abs, Rel, w + " y");
                local.Near(r.Vx, row[3].GetDouble(), Abs, Rel, w + " vx");
                local.Near(r.Vy, row[4].GetDouble(), Abs, Rel, w + " vy");
                local.Near(r.Spin, row[5].GetDouble(), Abs, Rel, w + " spin");
                try { local.AssertNone("row"); }
                catch (Exception ex)
                {
                    if (!rowFailed) m.Equal("ok", $"first bad row of {tag}: {ex.Message.Replace("\n", " | ")}", tag + " rows");
                    rowFailed = true;
                }
            }

            // events (exact kind and frame, numbers within tolerance)
            var expEvents = f.GetProperty("events").EnumerateArray().ToList();
            m.Equal(events.Count, expEvents.Count, tag + " event count");
            for (int i = 0; i < Math.Min(events.Count, expEvents.Count); i++)
            {
                var ee = expEvents[i];
                var (efr, ev) = events[i];
                string w = $"{tag} event {i} ({EventText(ev)} at frame {efr})";
                m.Equal(efr, ee.GetProperty("frame").GetInt32(), w + " frame");
                string type = ee.GetProperty("type").GetString()!;
                string actualType = ev.Kind switch
                {
                    FlightEventKind.Bounce => "bounce",
                    FlightEventKind.WallSplat => "wallSplat",
                    FlightEventKind.CeilingBonk => "ceilingBonk",
                    _ => "settled",
                };
                m.Equal(actualType, type, w + " type");
                if (type == "bounce" && ev.Kind == FlightEventKind.Bounce)
                {
                    m.Near(ev.Speed, ee.GetProperty("speed").GetDouble(), Abs, Rel, w + " speed");
                    var n = Spec.Doubles(ee.GetProperty("normal"));
                    m.Near(ev.Normal.Dx, n[0], Abs, Rel, w + " normal.x");
                    m.Near(ev.Normal.Dy, n[1], Abs, Rel, w + " normal.y");
                }
                else if (type == "wallSplat" && ev.Kind == FlightEventKind.WallSplat)
                    m.Equal(ev.Side, ee.GetProperty("side").GetInt32(), w + " side");
            }

            m.Equal(s.Bounces, f.GetProperty("bouncesCounted").GetInt32(), tag + " bouncesCounted");
            m.Near(s.MaxImpact, f.GetProperty("maxImpact").GetDouble(), Abs, Rel, tag + " maxImpact");
            m.Near(s.T, f.GetProperty("finalTime").GetDouble(), Abs, Rel, tag + " finalTime");

            if (m.Count > before) failedFlights++;
        }
        m.AssertNone($"{failedFlights} of 200 flights diverged");
    }

    // ---- params.json (constants, 1e-9)

    [Fact]
    public void ParamsPetFlightTuning()
    {
        var p = Spec.Params.GetProperty("petFlightTuning");
        var m = new Mismatches();
        void C(string key, double actual) => m.Near(actual, p.GetProperty(key).GetProperty("value").GetDouble(), 1e-9, 1e-9, key);
        C("gravity", PetFlight.Tuning.Gravity);
        C("airDrag", PetFlight.Tuning.AirDrag);
        C("spinDrag", PetFlight.Tuning.SpinDrag);
        C("restitution", PetFlight.Tuning.Restitution);
        C("minBounceSpeed", PetFlight.Tuning.MinBounceSpeed);
        C("eventSpeed", PetFlight.Tuning.EventSpeed);
        C("floorDecel", PetFlight.Tuning.FloorDecel);
        C("floorExp", PetFlight.Tuning.FloorExp);
        C("stickSpeed", PetFlight.Tuning.StickSpeed);
        C("wallStickHold", PetFlight.Tuning.WallStickHold);
        C("wallStickMax", PetFlight.Tuning.WallStickMax);
        C("wallSlideGravity", PetFlight.Tuning.WallSlideGravity);
        C("ceilingStick", PetFlight.Tuning.CeilingStick);
        C("bodyRadius", PetFlight.Tuning.BodyRadius);
        C("restVy", PetFlight.Tuning.RestVy);
        C("restVx", PetFlight.Tuning.RestVx);
        C("restSurface", PetFlight.Tuning.RestSurface);
        C("hardTimeCap", PetFlight.Tuning.HardTimeCap);
        // maxStep is exported with 9 significant digits (0.00833333333), so compare with the exporter's precision.
        m.Near(PetFlight.Tuning.MaxStep, p.GetProperty("maxStep").GetProperty("value").GetDouble(), 1e-9, 1e-9, "maxStep");
        // copied literals of launchSpin: observable through the function
        C("launchSpinDivisor", 130 * PetFlight.LaunchSpin(130));
        C("launchSpinLimit", PetFlight.LaunchSpin(1e9));
        m.AssertNone("params.petFlightTuning");
    }
}
