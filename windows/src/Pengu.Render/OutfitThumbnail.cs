using System.Numerics;
using Pengu.Core;
using Pengu.Core.Outfits;

namespace Pengu.Render;

/// <summary>
/// Wardrobe tile pictures (Windows; user-approved 2026-11-29). The Mac paints flat 2D art (OutfitArt.drawThumbnail);
/// Windows renders the real 3D item on the penguin with a close camera framed on the item's slot. Uses the given
/// renderer's scene and restores everything it touches, so a live renderer (the panel stage) can lend itself.
/// </summary>
public static class OutfitThumbnail
{
    public const int Width = 148, Height = 144;   // 2x the 74 x 72 tile

    /// <summary>Camera per slot: look-at target, view direction (degrees around y, 0 = front), distance, vertical fov.</summary>
    static (Vector3 Target, float Degrees, float Distance, float Fov) Framing(OutfitSlot slot) => slot switch
    {
        OutfitSlot.Head => (new(0, 2.75f, 0.1f), -20, 5.6f, 34),
        OutfitSlot.Face => (new(0, 1.9f, 0.4f), -20, 6.0f, 22),
        OutfitSlot.Neck => (new(0, 1.15f, 0.4f), -20, 5.2f, 24),
        _ => (new(0, 0.85f, -0.8f), 160, 6.4f, 28),
    };

    /// <summary>Renders one tile picture; returns premultiplied BGRA (Width x Height, top row first).</summary>
    public static byte[] Render(PenguinRenderer r, OffscreenTarget target, string id)
    {
        var item = OutfitLogic.Item(id) ?? throw new ArgumentException($"unknown outfit {id}");
        var s = r.Scene;
        // save what we change
        var pose = new Dictionary<string, NodePose>(s.Pose);
        var sprites = s.Sprites.ToList();
        var outfit = s.Outfit.ToList();
        var motion = s.OutfitMotion;
        float eye = s.EyeOpen, happy = s.HappyEyes, yaw = s.RootYawOffset, shells = s.ShellScale;
        var gaze = s.Gaze;
        var face = s.Face;
        float pink = s.FurPink;
        try
        {
            s.Pose.Clear(); s.Sprites.Clear(); s.Outfit.Clear();
            s.EyeOpen = 1; s.HappyEyes = 0; s.Gaze = Vector2.Zero; s.RootYawOffset = 0;
            s.Face = default; s.FurPink = 0;
            var p = PenguinPoses.Pose(PenguinAnimationState.Idle, 0.6);
            s.ApplyRig(PenguinRigTransforms.Make(p, 1, s.MakeRest()), p);
            s.Outfit.Add(new OutfitWear(id, 1));
            s.OutfitMotion = OutfitSwayState.Default;
            s.ShellScale = PenguinScene.RecommendedShellScale(target.Height * 2);
            var (t, deg, dist, fov) = Framing(item.Slot);
            float a = deg * MathF.PI / 180;
            var eyePos = t + new Vector3(MathF.Sin(a) * dist, dist * 0.12f, MathF.Cos(a) * dist);
            var vp = Mat4.Perspective(fov, (float)target.Width / target.Height, 0.1f, 100) * Mat4.LookAt(eyePos, t);
            target.Clear();
            r.Encode(target.Rtv, target.Dsv, target.Width, target.Height, vp, eyePos);
            return target.ReadBgra();
        }
        finally
        {
            s.Pose.Clear(); foreach (var (k, v) in pose) s.Pose[k] = v;
            s.Sprites.Clear(); s.Sprites.AddRange(sprites);
            s.Outfit.Clear(); s.Outfit.AddRange(outfit);
            s.OutfitMotion = motion;
            s.EyeOpen = eye; s.HappyEyes = happy; s.RootYawOffset = yaw; s.ShellScale = shells; s.Gaze = gaze; s.Face = face; s.FurPink = pink;
        }
    }
}
