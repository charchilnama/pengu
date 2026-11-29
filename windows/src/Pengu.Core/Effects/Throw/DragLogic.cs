namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Throw/DragLogic.swift: pure decisions for the drag / throw visuals.

/// <summary>Pure decisions for the drag / throw visuals (no drawing, no windowing): what mood the held pet has, when
/// shaking makes it dizzy, which comic text an impact gets. Units: points and pt/s (the prototype's px/s are 2x).</summary>
public static class DragLogic
{
    // shake
    /// <summary>pt/s: below this the pointer counts as still on that axis.</summary>
    public const double ShakeSpeed = 190.0;
    /// <summary>Direction reversals ...</summary>
    public const int ShakeReversals = 4;
    /// <summary>... within this many seconds.</summary>
    public const double ShakeWindow = 1.0;
    /// <summary>s the dizzy look lasts after the last qualifying reversal.</summary>
    public const double ShakeDizzyHold = 1.5;
    // held mood
    /// <summary>pt above the floor.</summary>
    public const double WorriedHeight = 75.0;
    /// <summary>pt/s.</summary>
    public const double WorriedSpeed = 400.0;
    public const double SurprisedHeight = 35.0;
    // throws and impacts
    public const double RocketSpeed = 1150.0;
    public const double LaunchTextSpeed = 275.0;
    /// <summary>pt/s into a surface: stars, dizzy get-up, stick.</summary>
    public const double HardImpact = 325.0;
    public const double StarburstSpeed = 325.0;
    public const double DustSpeed = 60.0;
    /// <summary>s of dizzy get-up after a hard impact.</summary>
    public const double GetUpDizzy = 1.5;

    public enum HeldMood { Calm, Surprised, Worried }

    /// <summary>Swift <c>heldMood(height:speed:)</c>.</summary>
    public static HeldMood HeldMoodFor(double height, double speed)
    {
        if (height > WorriedHeight || speed > WorriedSpeed) return HeldMood.Worried;
        if (height < SurprisedHeight) return HeldMood.Surprised;
        return HeldMood.Calm;
    }

    /// <summary>A hard hit (&gt;= 325 pt/s into a surface) leaves the pet dizzy while it gets up.</summary>
    public static bool DizzyAfter(double impact) => impact >= HardImpact;

    public enum Surface { Floor, Wall, Ceiling }

    public readonly record struct Say(string Text, double Size);

    /// <summary>Comic text for the launch of a throw (null = none). Sizes are the prototype's scale x 18.</summary>
    public static Say? LaunchText(double speed, bool rocket)
    {
        if (!(speed >= LaunchTextSpeed)) return null;
        return rocket ? new Say("ZOOM!", 19) : new Say("WHEE!", 17);
    }

    /// <summary>Comic text for an impact. <paramref name="sticks"/> = it will stick (splat / bonk),
    /// <paramref name="firstRocketBounce"/> = first floor hit of a rocket.</summary>
    public static Say? ImpactText(double speed, Surface surface, bool sticks, bool firstRocketBounce)
    {
        switch (surface)
        {
            case Surface.Floor:
                if (firstRocketBounce || speed >= 550) return new Say("BONK!", firstRocketBounce ? 23 : 20);
                if (speed >= 225) return new Say("BOING!", 17);
                if (speed >= 165) return new Say("boing", 11);
                return null;
            case Surface.Wall:
                return sticks ? new Say("SPLAT!", 21) : new Say("BOING!", 15);
            default:
                return sticks ? new Say("BONK!", 22) : new Say("BOING!", 15);
        }
    }
}

/// <summary>Counts pointer direction reversals: 4 within a second = shaking. (A class here; Swift: a struct the scene owns.)</summary>
public sealed class ShakeDetector
{
    readonly List<double> reversals = [];
    double lastX, lastY;

    public IReadOnlyList<double> Reversals => reversals;

    /// <summary>Feed the pointer velocity (pt/s) with a time stamp (s). Returns true while the pointer is shaking.</summary>
    public bool Feed(double t, double vx, double vy)
    {
        double sx = Math.Abs(vx) > DragLogic.ShakeSpeed ? (vx > 0 ? 1 : -1) : 0;
        double sy = Math.Abs(vy) > DragLogic.ShakeSpeed ? (vy > 0 ? 1 : -1) : 0;
        if (sx != 0 && sx != lastX) { if (lastX != 0) reversals.Add(t); lastX = sx; }
        if (sy != 0 && sy != lastY) { if (lastY != 0) reversals.Add(t); lastY = sy; }
        reversals.RemoveAll(r => t - r >= DragLogic.ShakeWindow);
        return reversals.Count >= DragLogic.ShakeReversals;
    }

    public void Reset() { reversals.Clear(); lastX = 0; lastY = 0; }
}

/// <summary>The per-frame motion the scene reads (a copy of the relevant <see cref="PetMotion"/> fields, so scripts can
/// drive it too). A value type with value equality, like the Swift struct.</summary>
public record struct DragInput
{
    public bool Dragging;
    public bool Airborne;
    public bool Stuck;
    /// <summary>pt/s, y up.</summary>
    public VectorD CursorVel;
    /// <summary>pt above the floor.</summary>
    public double Height;
    /// <summary>pt/s, y up.</summary>
    public VectorD FlightVel;
    /// <summary>rad/s, + = clockwise.</summary>
    public double Spin;

    public DragInput() { CursorVel = VectorD.Zero; FlightVel = VectorD.Zero; }

    /// <summary>Swift <c>DragInput(_ m: PetMotion)</c>.</summary>
    public DragInput(PetMotion m)
    {
        Dragging = m.Dragging; Airborne = m.Airborne; Stuck = m.Stuck;
        CursorVel = m.DragVelocity; Height = m.HeightAboveFloor;
        FlightVel = m.FlightVelocity; Spin = m.Spin;
    }

    public static DragInput From(PetMotion m) => new(m);
}
