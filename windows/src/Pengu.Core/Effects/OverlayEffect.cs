namespace Pengu.Core.Effects;

// PHASE 8. Port of the pure parts of Sources/Pengu/Effects/OverlayEffect.swift. Effects are written in PROTOTYPE PIXELS
// (a 400x480 canvas, y down, = 2x the 200x240 pt window); the host scales to the window. PenguinAnchors gives the
// penguin's current landmarks in the same space so props stick to the 3D model. (EffectsHost is in EffectsHost.cs.)

/// <summary>Landmarks of the penguin in prototype pixels (y down), measured from the renderer's current pose each frame.
/// "Left"/"Right" are SCREEN sides (the penguin's own left is screen right).</summary>
public record struct PenguinAnchors()
{
    public PointD EyeLeft = new(161, 267), EyeRight = new(240, 266);
    public PointD Crown = new(199, 160);
    public PointD ShoulderLeft = new(137, 336), ShoulderRight = new(263, 336);
    public PointD HandLeft = new(134, 420), HandRight = new(266, 420);
    public PointD Chest = new(200, 330);
    public PointD Feet = new(200, 433);
    /// <summary>Screen-plane angle of the eye line (rad, + = clockwise on screen).</summary>
    public double Tilt = 0.0;
    /// <summary>Px per prototype px (1 = 81 px eye spacing).</summary>
    public double Scale = 0.96;

    /// <summary>Midpoint between the eyes.</summary>
    public readonly PointD Head => new((EyeLeft.X + EyeRight.X) / 2, (EyeLeft.Y + EyeRight.Y) / 2);

    /// <summary>Maps a point in the penguin-local frame (x right, y negative = up, origin = feet centre) to overlay px,
    /// following the penguin's tilt and squash.</summary>
    public readonly PointD Local(double lx, double ly)
    {
        double c = Math.Cos(Tilt), s = Math.Sin(Tilt);
        double upx = s, upy = -c;
        double sv = Scale * 0.9;
        return new PointD(Feet.X + (c * lx * Scale + upx * (-ly) * sv), Feet.Y + (s * lx * Scale + upy * (-ly) * sv));
    }

    /// <summary>Swift PenguinAnchors.measure after the projection: fills in tilt and scale from the eye points.</summary>
    public PenguinAnchors WithDerivedTilt()
    {
        double dx = EyeRight.X - EyeLeft.X, dy = EyeRight.Y - EyeLeft.Y;
        var a = this;
        a.Tilt = Math.Atan2(dy, dx);
        a.Scale = Math.Sqrt(dx * dx + dy * dy) / 81;
        return a;
    }
}

public enum OverlayLayer { Behind, Front }

/// <summary>An effect drawn by the overlay. <see cref="Update"/> runs once per rendered frame (the effect sub-steps its
/// physics at 60 Hz).</summary>
public interface IOverlayEffect
{
    bool IsFinished { get; }
    /// <summary>Advance by dt seconds. <paramref name="anchors"/> = the penguin's landmarks from the previous frame.</summary>
    void Update(double dt, PenguinAnchors anchors);
    /// <summary>Draw one layer into <paramref name="ctx"/>: y-down, the 400x480 prototype canvas mapped to the window;
    /// <paramref name="size"/> is that canvas. Behind = under the 3D penguin (cape cloth, far clouds), Front = above it.</summary>
    void Draw(CgContext ctx, SizeD size, PenguinAnchors anchors, OverlayLayer layer);
}
