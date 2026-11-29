using System.Numerics;
using Pengu.Core.Effects;

namespace Pengu.Core;

// PHASE 8: landmarks for the effects overlay (Mac PenguinRenderer.worldPoint / eyeWorldPoint and
// PenguinAnchors.measure, Sources/Pengu/Effects/OverlayEffect.swift).
public sealed partial class PenguinScene
{
    /// <summary>World position of a point in a node's local frame with the current pose applied (null if no such node).</summary>
    public Vector3? WorldPoint(string node, Vector3 local)
    {
        if (NodeIndex(node) is not int i) return null;
        var p = WorldMatrix(i) * new Vector4(local, 1);
        return new Vector3(p.X, p.Y, p.Z);
    }

    /// <summary>Model-space centre of an eye (0 = the penguin's left eye (+x), 1 = right) with the current pose applied.</summary>
    public Vector3? EyeWorldPoint(int side)
    {
        if (headIndex is not int head || side < 0 || side >= eyeSides.Count) return null;
        var c = eyeSides[side].Centre;
        var p = WorldMatrix(head) * new Vector4(c, 1);
        return new Vector3(p.X, p.Y, p.Z);
    }

    /// <summary>Measures the current pose as effects anchors (prototype px: 2x design DIPs, y down).</summary>
    public PenguinAnchors MeasureAnchors()
    {
        static PointD? Px(Vector3? v)
        {
            if (v is not { } w) return null;
            var p = PetGeometry.Project(w);
            return new PointD(p.X * 2, p.Y * 2);
        }
        var a = new PenguinAnchors();
        if (Px(EyeWorldPoint(1)) is { } el) a.EyeLeft = el;
        if (Px(EyeWorldPoint(0)) is { } er) a.EyeRight = er;
        if (Px(WorldPoint("head", new(0, 1.45f, 0.1f))) is { } cr) a.Crown = cr;
        if (Px(WorldPoint("flipper_R", Vector3.Zero)) is { } sl) a.ShoulderLeft = sl;
        if (Px(WorldPoint("flipper_L", Vector3.Zero)) is { } sr) a.ShoulderRight = sr;
        if (Px(WorldPoint("flipper_R", new(0, -0.9f, 0))) is { } hl) a.HandLeft = hl;
        if (Px(WorldPoint("flipper_L", new(0, -0.9f, 0))) is { } hr) a.HandRight = hr;
        if (Px(WorldPoint("body", new(0, 1.0f, 0.5f))) is { } ch) a.Chest = ch;
        if (Px(WorldPoint("root", new(0, 0, 0.25f))) is { } ft) a.Feet = ft;
        return a.WithDerivedTilt();
    }
}
