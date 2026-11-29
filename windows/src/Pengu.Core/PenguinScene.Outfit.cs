using System.Numerics;
using Pengu.Core.Outfits;

namespace Pengu.Core;

// Phase 5 half of PenguinScene: what the outfit and sprite passes need (Mac PenguinRenderer: `outfit`, `outfitMotion`,
// anchorPoint(_:), the headM / body_mesh matrices handed to OutfitRenderer.encode).
public sealed partial class PenguinScene
{
    /// <summary>Worn 3D accessories this frame (set by the outfit logic: id + fade).</summary>
    public List<OutfitWear> Outfit { get; } = [];
    /// <summary>Their live secondary motion and the headphone glow.</summary>
    public OutfitSwayState OutfitMotion { get; set; } = OutfitSwayState.Default;

    /// <summary>Body-space head bend (Mac headM = localMatrix(head) * translation(-neckPivot)), as the fur body uses it.</summary>
    public Mat4 HeadBendMatrix() => headIndex is int hi ? LocalMatrix(hi) * Mat4.Translation(-NeckPivot) : Mat4.Identity;

    /// <summary>World matrix of body_mesh (outfit items are skinned to it), or null when the node is missing.</summary>
    public Mat4? BodyMeshMatrix() => NodeIndex("body_mesh") is int bi ? WorldMatrix(bi) : null;

    /// <summary>World position of a sprite anchor with the current pose applied (Mac anchorPoint(_:)).</summary>
    public Vector3 SpriteAnchorPoint(SpriteAnchor a)
    {
        switch (a)
        {
            case SpriteAnchor.World: return Vector3.Zero;
            case SpriteAnchor.Root:
                if (NodeIndex("root") is not int ri) return Vector3.Zero;
                var c = WorldMatrix(ri).C3; return new(c.X, c.Y, c.Z);
            default:
                if (headIndex is not int hi) return new(0, 1.75f, 0.35f);
                return WorldMatrix(hi).TransformPoint(new(0, 0.4f, 0.35f));   // head-local (0, .4, .35): (0, 1.75, 0.35) at rest
        }
    }
}
