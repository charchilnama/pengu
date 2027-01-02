using static Pengu.Core.Reactions.ClipKit;

namespace Pengu.Core.Reactions;

/// <summary>Lab clips (FaceLabClips.swift, ContactLabClips.swift): ported with the contracts, they exercise the face
/// channels, ContactKit, BeatKit and mirroring against the golden data.</summary>
public static class LabPackage
{
    static IReadOnlyList<ReactionClip> Build() =>
    [
        new ReactionClip("face-angry", "Face: angry", 2.4, true, FaceAngry),
        new ReactionClip("face-squeeze", "Face: squeeze", 2.4, true, FaceSqueeze),
        new ReactionClip("face-sad-tears", "Face: sad tears", 2.4, true, FaceSadTears),
        new ReactionClip("face-tongue", "Face: tongue", 2.4, true, FaceTongue),
        new ReactionClip("face-blush", "Face: blush", 2.4, true, FaceBlush),
        new ReactionClip("face-lineeyes", "Face: line eyes", 2.4, true, FaceLineeyes),
        new ReactionClip("face-surprise", "Face: surprise", 2.4, true, FaceSurprise),
        new ReactionClip("ctl-signs", "Contact lab: sign probe", 4.6, true, CtlSigns),
        new ReactionClip("ctl-signs2", "Contact lab: sign probe 2", 4.6, true, CtlSigns2),
        new ReactionClip("ctl-signs3", "Contact lab: sign probe 3", 4.6, true, CtlSigns3),
        new ReactionClip("ctl-signs4", "Contact lab: sign probe 4", 4.6, true, CtlSigns4),
        new ReactionClip("ctl-signs5", "Contact lab: sign probe 5", 4.6, true, CtlSigns5),
        .. CoupleClips.WithMirrored(new ReactionClip("ctl-kit", "Contact lab: kit tour", 5.8, true, CtlKit)),
    ];

    public static IReadOnlyList<ReactionClip> Clips => Build();

    /// <summary>1 while the face is held over the 2.4 s clip.</summary>
    static double Hold(double t) => Ease.Bump(t, 0.2, 0.5, 1.9, 2.3);

    static void Sway(PoseBuilder p, double t, double k, double amp = 0.06)
    {
        p.HeadYaw = amp * Sin(t * 2.6) * k;
        p.HeadRoll = amp * 0.7 * Sin(t * 2.1 + 1) * k;
    }

    static ReactionPose FaceAngry(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.BrowL = 1 * k;
        p.BrowR = 1 * k;
        p.Blush = 0.5 * k;
        p.HeadPitch = 0.1 * k;
        p.Squash = -0.03 * k;
        Sway(p, t, k, 0.035);
        return p.ToPose();
    }

    static ReactionPose FaceSqueeze(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.Squeeze = k;
        p.BeakOpen = 0.35 * k;
        p.BrowLift = 0.0;
        p.Squash = -0.06 * k;
        Sway(p, t, k);
        return p.ToPose();
    }

    static ReactionPose FaceSadTears(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.BrowL = -1 * k;
        p.BrowR = -1 * k;
        p.Tear = k;
        p.LidDroop = 0.25 * k;
        p.HeadPitch = 0.16 * k;
        p.EyeOpen = 1;
        Sway(p, t, k, 0.025);
        return p.ToPose();
    }

    static ReactionPose FaceTongue(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.BeakOpen = 0.9 * k;
        p.Tongue = k;
        p.HappyEyes = 0.0;
        p.LineEyes = 0.0;
        p.HeadRoll = 0.12 * k + 0.05 * Sin(t * 5) * k;
        Sway(p, t, k * 0.3);
        return p.ToPose();
    }

    static ReactionPose FaceBlush(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.Blush = k;
        p.HeadPitch = 0.12 * k;
        p.GazeX = -0.5 * k;
        p.GazeY = -0.4 * k;
        Sway(p, t, k, 0.04);
        return p.ToPose();
    }

    static ReactionPose FaceLineeyes(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.LineEyes = k;
        p.BrowL = 0.35 * k;
        p.BrowR = 0.35 * k;
        Sway(p, t, k, 0.03);
        return p.ToPose();
    }

    static ReactionPose FaceSurprise(double t)
    {
        var p = new PoseBuilder();
        double k = LabPackage.Hold(t);
        p.BrowLift = 1 * k;
        p.BeakOpen = 0.45 * k;
        p.EyeOpen = 1 + 0.12 * k;
        p.Squash = 0.05 * k;
        Sway(p, t, k, 0.02);
        return p.ToPose();
    }

    static ReactionPose CtlSigns(double t)
    {
        var p = new PoseBuilder();
        switch ((int)((t + 0.01) / 0.5))
        {
            case 1: p.FlipperRaiseL = 1.2; break;
            case 2: p.FlipperRaiseR = 1.2; break;
            case 3: p.FlipperSwingL = 0.9; break;
            case 4: p.FlipperSwingR = 0.9; break;
            case 5: p.RootYaw = 0.8; break;
            case 6: p.RootX = 0.3; break;
            case 7: p.HeadYaw = 0.6; break;
            case 8: p.BodyLean = 0.35; break;
        }
        return p.ToPose();
    }

    static ReactionPose CtlSigns2(double t)
    {
        var p = new PoseBuilder();
        switch ((int)((t + 0.01) / 0.5))
        {
            case 1: p.RootYaw = 0.9; p.FlipperSwingR = 0.9; break;
            case 2: p.RootYaw = 0.9; p.FlipperSwingR = -0.9; break;
            case 3: p.RootYaw = 0.9; p.FlipperRaiseR = 1.0; p.FlipperSwingR = 0.9; break;
            case 4: p.RootYaw = 0.9; p.FlipperRaiseL = 1.0; p.FlipperSwingL = 0.9; break;
            case 5: p.FlipperRaiseL = 1.0; p.FlipperSwingL = 0.9; break;
            case 6: p.FlipperRaiseL = 1.0; p.FlipperSwingL = -0.9; break;
            case 7: p.RootX = 0.9; break;
            case 8: p.RootYaw = 0.9; p.RootX = 0.9; p.BodyLean = 0.3; break;
        }
        return p.ToPose();
    }

    static ReactionPose CtlSigns3(double t)
    {
        var p = new PoseBuilder();
        p.RootYaw = 0.6;
        switch ((int)((t + 0.01) / 0.5))
        {
            case 1: p.FlipperRaiseL = 1.2; break;
            case 2: p.FlipperRaiseR = 1.2; break;
            case 3: p.FlipperRaiseL = 1.2; p.FlipperSwingL = 0.9; break;
            case 4: p.FlipperRaiseL = 1.2; p.FlipperSwingL = -0.9; break;
            case 5: p.FlipperRaiseR = 1.2; p.FlipperSwingR = 0.9; break;
            case 6: p.FlipperRaiseR = 1.2; p.FlipperSwingR = -0.9; break;
            case 7: p.FlipperSwingR = 0.9; break;
            case 8: p.FlipperSwingL = 0.9; break;
        }
        return p.ToPose();
    }

    static ReactionPose CtlSigns4(double t)
    {
        var p = new PoseBuilder();
        p.RootYaw = 1.2;
        switch ((int)((t + 0.01) / 0.5))
        {
            case 1: p.FlipperSwingR = 1.2; break;
            case 2: p.FlipperSwingR = -1.2; break;
            case 3: p.FlipperRaiseR = 0.8; p.FlipperSwingR = 1.2; break;
            case 4: p.FlipperRaiseR = 0.8; p.FlipperSwingR = -1.2; break;
            case 5: p.FlipperRaiseR = 1.2; break;
            case 6: p.FlipperSwingL = 1.2; break;
            case 7: p.FlipperSwingL = -1.2; break;
            case 8: p.FlipperRaiseL = 1.2; break;
        }
        return p.ToPose();
    }

    static ReactionPose CtlSigns5(double t)
    {
        var p = new PoseBuilder();
        p.RootYaw = 0.45;
        switch ((int)((t + 0.01) / 0.5))
        {
            case 1: p.FlipperRaiseL = 1.3; break;
            case 2: p.FlipperRaiseL = 1.3; p.FlipperSwingL = 0.6; break;
            case 3: p.FlipperRaiseL = 1.3; p.FlipperSwingL = -0.6; break;
            case 4: p.FlipperRaiseL = 1.3; p.FlipperRaiseR = 1.3; break;
            case 5: p.RootRoll = 0.25; break;
            case 6: p.HeadRoll = 0.4; break;
            case 7: p.RootRoll = -0.25; break;
            case 8: p.BodyLean = 0.35; break;
        }
        return p.ToPose();
    }

    static ReactionPose CtlKit(double t)
    {
        int seg = (int)(t / 0.6);
        double u = t - seg * 0.6;
        double a = BeatKit.Hold(u, 0.05, 0.4, ramp: 0.15);
        ReactionPose r = seg switch
        {
            0 => ContactKit.ReachHead(partnerHeight: 0.5, a),
            1 => ContactKit.HugWrap(a),
            2 => ContactKit.HoldFlippers(8 * t, a),
            3 => ContactKit.PatHead(14 * t, a),
            4 => ContactKit.PokeSide(a),
            5 => ContactKit.Slap(a),
            6 => ContactKit.Bump(a),
            7 => ContactKit.LeanToward(a),
            8 => ContactKit.TurnToward(a, yaw: 1.0),
            _ => new ReactionPose(),
        };
        return r with { InFront = seg % 3 == 0 ? false : (seg % 3 == 1 ? true : null) };
    }
}
