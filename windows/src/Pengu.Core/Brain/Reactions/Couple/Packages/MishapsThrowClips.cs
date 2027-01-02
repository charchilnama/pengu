using static Pengu.Core.Reactions.ClipKit;

namespace Pengu.Core.Reactions;

// Port of ThrowClips.swift. She throws things at him: every throw is style x item x how he takes it. Both clips share one
// timeline and one flight path: her window draws the item for the first half of the way, his window for the second half.
// Written for a partner on the SCREEN RIGHT.

/// <summary>Mass = how hard it hits him, Bounce = restitution, Drag = how fast it stops on the floor, Rolls = round enough to roll.</summary>
public sealed record ThrowItem(string Id, SpriteKind Kind, double Size, double Spin, double Mass, double Bounce, double Drag, bool Rolls = false);

/// <summary>The thrown thing at one instant, in her frame: X measured from HER toward him, Y above the floor.</summary>
public record struct ThrownBody(double X, double Y, double Vx, double Vy, double Rot, double Spin);

public static class ThrowKit
{
    /// <summary>Units/s^2 (the same pull as a dragged-and-thrown pet).</summary>
    public const double Gravity = 18.0;
    const double Distance = CoupleTiming.ThrowDistance, Release = CoupleTiming.ThrowRelease;

    /// <summary>Same order as <see cref="ThrowTable.Items"/>.</summary>
    public static readonly IReadOnlyList<ThrowItem> Items =
    [
        new("snowball", SpriteKind.Snowball, 0.7, 7.0, 0.45, 0.2, 6.0),
        new("pie", SpriteKind.Pie, 0.75, 0.0, 0.5, 0.25, 7.0),
        new("fish", SpriteKind.Fish, 0.8, 11.0, 0.5, 0.45, 3.0),
        new("pan", SpriteKind.FryingPan, 0.9, 13.0, 0.95, 0.3, 6.0),
        new("ball", SpriteKind.Ball, 0.6, 9.0, 0.35, 0.78, 0.7, Rolls: true),
        new("bouquet", SpriteKind.Bouquet, 0.85, 3.0, 0.2, 0.15, 8.0),
        new("anvil", SpriteKind.Anvil, 0.9, 1.0, 1.4, 0.12, 12.0),
    ];

    public static double FlightTime(string style) => style switch { "over" => 0.45, "lob" => 0.72, _ => 0.32 };
    public static double Arrive(string style) => Release + FlightTime(style);

    /// <summary>Steps a loose body under gravity: floor bounces, friction, rolling, and the two window edges as walls.</summary>
    public static void Fall(ref ThrownBody b, double seconds, double rest, double bounce, double drag, bool rolls)
    {
        double left = seconds;
        while (left > 0)
        {
            double dt = Min(left, 1.0 / 120);
            left -= dt;
            b.Vy -= Gravity * dt;
            b.X += b.Vx * dt; b.Y += b.Vy * dt; b.Rot += b.Spin * dt;
            if (b.Y <= rest)
            {
                b.Y = rest;
                if (b.Vy < -1.4) { b.Vy = -b.Vy * bounce; b.Vx *= 0.75; b.Spin *= 0.6; }
                else
                {
                    b.Vy = 0;
                    double slow = Exp(-drag * dt);
                    b.Vx *= slow;
                    b.Spin = rolls ? -b.Vx / rest : b.Spin * Exp(-10 * dt);
                    // flat things lie flat
                    if (!rolls) b.Rot += (Math.Round(b.Rot / (2 * Pi), MidpointRounding.AwayFromZero) * 2 * Pi - b.Rot) * (1 - Exp(-14 * dt));
                }
            }
            const double low = -1.5, high = Distance + 1.6;
            if (b.X < low || b.X > high) { b.X = Min(Max(b.X, low), high); b.Vx = -0.5 * b.Vx; }
        }
    }

    /// <summary>Where the item is at time t; null before the release, after a catch, and once a snowball has burst.
    /// Both windows compute the same path and each draws its own half.</summary>
    public static ThrownBody? Item(double t, string style, ThrowItem item, ThrowOutcome outcome)
    {
        if (!(t >= Release)) return null;
        double T = FlightTime(style), x0 = 0.6, y0 = 1.35;
        double x1 = Distance - 0.45, y1 = outcome == ThrowOutcome.CatchIt ? 1.15 : 1.75;
        double vx = (x1 - x0) / T, vy0 = (y1 - y0 + Gravity * T * T / 2) / T, w = -item.Spin;
        double u = t - Release;
        // A ducked throw never meets him: it stays on its own path.
        double flown = outcome == ThrowOutcome.Duck ? u : Min(u, T);
        var b = new ThrownBody(x0 + vx * flown, y0 + vy0 * flown - Gravity * flown * flown / 2, vx, vy0 - Gravity * flown, w * flown, w);
        double rest = 0.38 * item.Size;
        if (outcome == ThrowOutcome.Duck)
        {
            if (u <= T * 1.25) return b;
            double from = T * 1.25;
            b = new ThrownBody(x0 + vx * from, y0 + vy0 * from - Gravity * from * from / 2, vx, vy0 - Gravity * from, w * from, w);
            Fall(ref b, u - from, rest, item.Bounce, item.Drag, item.Rolls);
            return b;
        }
        if (!(u > T)) return b;
        if (outcome == ThrowOutcome.CatchIt) return null;
        if (item.Id == "snowball" && outcome == ThrowOutcome.Splat) return null;
        // Rebound off him: springy things fly back, heavy ones just drop at his feet.
        b.Vx = -vx * (item.Id == "anvil" ? 0.05 : 0.12 + 0.35 * item.Bounce);
        b.Vy = item.Id == "anvil" ? 0 : 1.5 + 4.5 * item.Bounce;
        b.Spin = -0.7 * w;
        Fall(ref b, u - T, rest, item.Bounce, item.Drag, item.Rolls);
        return b;
    }

    /// <summary>The pieces of a burst snowball, <paramref name="age"/> seconds after it hit.</summary>
    public static ThrownBody[] Shards(double age)
    {
        var pieces = new ThrownBody[7];
        for (int i = 0; i < 7; i++)
        {
            double a = (double)i / 7 * 2 * Pi + Hash.Signed(i * 13);
            double speed = 3.0 + 1.5 * Hash.Signed(i * 31 + 5);
            var b = new ThrownBody(Distance - 0.45, 1.75, speed * Cos(a) * 0.8, speed * Sin(a) + 2, 0, 8 * Hash.Signed(i * 17));
            Fall(ref b, age, rest: 0.07, bounce: 0.2, drag: 9, rolls: false);
            pieces[i] = b;
        }
        return pieces;
    }

    /// <summary>Damped wobble after a blow: starts at 1, rings down.</summary>
    public static double Ring(double age, double decay, double hz) => age < 0 ? 0 : Exp(-decay * age) * Cos(2 * Pi * hz * age);
}

/// <summary>Swift ThrowClips: the toss / got matrix, throwhim-*, leap-0...3.</summary>
internal static class ThrowClipsPort
{
    const double Duration = CoupleTiming.ThrowDuration, Release = CoupleTiming.ThrowRelease, Distance = CoupleTiming.ThrowDistance;
    const double LaunchAt = CoupleTiming.ThrowHimLaunchAt;

    public static IReadOnlyList<ReactionClip> Build()
    {
        var clips = new List<ReactionClip>();
        foreach (var (id, outcomes) in ThrowTable.Items)
        {
            var item = ThrowKit.Items.First(i => i.Id == id);
            foreach (var o in outcomes)
                foreach (var style in ThrowTable.Styles)
                {
                    var tail = $"{style}-{id}-{ThrowTable.Id(o)}";
                    clips.AddRange(CoupleClips.WithMirrored(new ReactionClip("toss-" + tail, "Throw: " + id, Duration, true,
                                                                             t => Toss(t, style, item, o))));
                    clips.AddRange(CoupleClips.WithMirrored(new ReactionClip("got-" + tail, "Gets thrown at: " + id, Duration, true,
                                                                             t => Got(t, style, item, o))));
                }
        }
        clips.AddRange(CoupleClips.WithMirrored(new ReactionClip(CoupleTiming.ThrowHimHerClip, "Throw him: her",
                                                                 CoupleTiming.ThrowHimHerDuration, true, ThrowHimHer)));
        clips.AddRange(CoupleClips.WithMirrored(new ReactionClip(CoupleTiming.ThrowHimHimClip, "Throw him: him",
                                                                 CoupleTiming.ThrowHimHimDuration, true, ThrowHimHim)));
        for (int i = 0; i < 4; i++)
        {
            int effect = i;
            clips.Add(new ReactionClip($"leap-{effect}", $"Leap {effect}", 1.05, false, t => Leap(t, effect)));
        }
        return clips;
    }

    /// <summary>Her: winds up (overhand, underarm lob or a spin), lets go, then laughs, sulks or blushes.</summary>
    static ReactionPose Toss(double t, string style, ThrowItem item, ThrowOutcome outcome)
    {
        var p = new PoseBuilder();
        double r = Release;
        double on = Ease.Bump(t, 0.0, 0.2, 2.7, 3.0);
        double wind = Ease.Bump(t, 0.1, 0.55, r - 0.12, r);
        double follow = Ease.Bump(t, r - 0.08, r + 0.06, r + 0.3, r + 0.55);
        double recoil = t < r ? 0 : Sin(2 * Pi * 2.6 * (t - r)) * Exp(-5 * (t - r));
        p.RootYaw = 0.45 * on; p.HeadYaw = 0.25 * on; p.GazeX = 0.8 * on;
        p.BrowL = 0.6 * wind; p.BrowR = p.BrowL;
        switch (style)
        {
            case "over":
                p.FlipperRaiseL = 1.5 * wind + 0.4 * follow; p.FlipperSwingL = 0.6 * wind - 1.2 * follow;
                p.BodyLean = -0.16 * wind + 0.24 * follow; p.Squash = 0.06 * wind - 0.06 * follow;
                break;
            case "lob":
                p.FlipperRaiseL = 0.3 * wind + 1.3 * follow; p.FlipperSwingL = 0.9 * wind - 1.3 * follow;
                p.FlipperRaiseR = p.FlipperRaiseL; p.FlipperSwingR = p.FlipperSwingL;
                p.Squash = -0.12 * wind + 0.1 * follow; p.RootY = 0.12 * follow;
                break;
            default:   // spin
                p.RootYaw += 2 * Pi * Ease.Smooth(t, 0.15, r);
                p.FlipperRaiseL = 1.3 * Ease.Bump(t, 0.15, 0.35, r, r + 0.3); p.FlipperRaiseR = p.FlipperRaiseL;
                p.RootY = 0.15 * Ease.Bump(t, 0.2, 0.45, 0.55, r);
                break;
        }
        p.RootX = 0.1 * follow - 0.08 * wind;
        p.BodyLean += 0.1 * recoil; p.Squash += 0.05 * recoil;
        // Aftermath.
        double after = Ease.Bump(t, 1.5, 1.7, 2.6, 2.9);
        switch (outcome)
        {
            case ThrowOutcome.Hit or ThrowOutcome.Splat:
                p.HappyEyes = after; p.BeakOpen = 0.14 * after * Abs(Ease.Wave(t, 3));
                p.RootY += 0.1 * after * Abs(Ease.Wave(t, 2.5));
                break;
            case ThrowOutcome.Duck:
                p.BrowL = Max(p.BrowL, after); p.BrowR = p.BrowL; p.RootY -= 0.04 * after * Abs(Ease.Wave(t, 5));
                p.FlipperRaiseL += 0.9 * after; p.FlipperRaiseR += 0.9 * after;
                break;
            case ThrowOutcome.CatchIt:
                p.Blush = after; p.HappyEyes = 0.8 * after; p.HeadRoll = -0.16 * after;
                break;
        }
        if (t < r)   // held, then raised with the flipper
        {
            double pop = Ease.Smooth(t, 0.05, 0.25);
            double turn = style == "spin" ? Cos(2 * Pi * Ease.Smooth(t, 0.15, r)) : 1;   // held item goes round with her
            p.Sprites.Add(Spr(item.Kind, SpriteAnchor.Root, x: (0.75 - 0.2 * wind) * turn, y: 1.25 + (style == "over" ? 0.75 : -0.15) * wind,
                              z: turn > 0 ? 1.0 : -0.6, size: item.Size * pop, alpha: pop));
        }
        else if (ThrowKit.Item(t, style, item, outcome) is { } b && b.X <= Distance / 2)
        {
            p.Sprites.Add(Spr(item.Kind, SpriteAnchor.Root, x: b.X, y: b.Y, z: 1.0, size: item.Size,
                              rotation: b.Rot, alpha: 1 - Ease.Smooth(t, 2.75, 3.0)));
        }
        return p.ToPose();
    }

    /// <summary>Him: sees it coming, then gets bonked, splattered, ducks or catches it.</summary>
    static ReactionPose Got(double t, string style, ThrowItem item, ThrowOutcome outcome)
    {
        var p = new PoseBuilder();
        double a = ThrowKit.Arrive(style), m = item.Mass;
        double on = Ease.Bump(t, 0.0, 0.3, 2.7, 3.0);
        p.RootYaw = 0.4 * on; p.HeadYaw = 0.3 * on; p.GazeX = 0.8 * on;
        p.EyeOpen = 1 + 0.18 * Ease.Bump(t, Release, Release + 0.1, a - 0.1, a);
        // His eyes and head follow the thing through the air.
        if (t < a && ThrowKit.Item(t, style, item, outcome) is { } seen) p.HeadPitch = -0.12 * (seen.Y - 1.75) * on;
        switch (outcome)
        {
            case ThrowOutcome.Hit or ThrowOutcome.Splat:
            {
                double age = t - a;
                double hit = Ease.Smooth(t, a, a + 0.05), settle = 1 - Ease.Smooth(t, 2.4, 2.9);
                // Knocked back by its weight, then wobbles like a spring; an anvil keeps him flat for a moment.
                double push = age > 0 ? (1 - Exp(-10 * age)) : 0;
                p.RootX = -0.38 * m * push * settle;
                p.Squash = -0.24 * m * ThrowKit.Ring(age, item.Id == "anvil" ? 2.2 : 6, item.Id == "anvil" ? 1.4 : 3.2) * hit;
                p.BodyLean = -0.3 * m * ThrowKit.Ring(age, 3.5, 1.8) * hit;
                p.HeadRoll = 0.3 * m * ThrowKit.Ring(age - 0.08, 2.5, 2.1) * settle;
                p.RootY = 0.22 * m * Max(0, Sin(Pi * Min(1, Max(0, age) / 0.25)));
                p.Squeeze = Ease.Bump(t, a - 0.02, a + 0.04, a + 0.5, a + 0.8);
                p.FlipperRaiseL = 1.1 * hit * Exp(-3 * Max(0, age)) * Min(1.2, m + 0.4); p.FlipperRaiseR = p.FlipperRaiseL;
                double flash = Ease.Bump(t, a - 0.02, a + 0.04, a + 0.14, a + 0.3);
                if (flash > 0.01) p.Sprites.Add(Spr(SpriteKind.Impact, SpriteAnchor.Root, x: 0.4, y: 1.8, z: 1.1, size: 0.5 + 0.4 * m, alpha: flash));
                double dazed = Ease.Bump(t, a + 0.15, a + 0.35, 2.4, 2.8);
                if (outcome == ThrowOutcome.Splat)
                {
                    double goo = Ease.Bump(t, a, a + 0.05, 2.4, 2.9);
                    if (goo > 0.01)   // sticks, then slides down his face
                    {
                        double slide = Ease.Smooth(t, a + 0.3, 2.9);
                        p.Sprites.Add(Spr(item.Id == "pie" ? SpriteKind.CreamDab : SpriteKind.Puff, SpriteAnchor.Head,
                                          x: 0.12, y: -0.05 - 0.45 * slide * slide, z: 1.25, size: 0.95 - 0.2 * slide, alpha: goo));
                    }
                }
                else if (m > 0.4 && dazed > 0.01)
                {
                    p.Sprites.Add(Spr(SpriteKind.DizzyStars, SpriteAnchor.Head, x: 0, y: 0.75, z: 0.5, size: 1.0, rotation: t * 3, alpha: dazed));
                }
                break;
            }
            case ThrowOutcome.Duck:
            {
                double low = Ease.Bump(t, a - 0.22, a - 0.06, a + 0.3, a + 0.55);
                p.Squash = -0.3 * low + 0.08 * ThrowKit.Ring(t - a - 0.55, 7, 3) * Ease.Smooth(t, a + 0.5, a + 0.6);
                p.BodyLean = 0.12 * low; p.HeadPitch += 0.2 * low;
                p.HappyEyes = Ease.Bump(t, a + 0.6, a + 0.8, 2.5, 2.8);
                p.Tongue = p.HappyEyes; p.BeakOpen = 0.12 * p.HappyEyes;
                break;
            }
            case ThrowOutcome.CatchIt:
            {
                double hold = Ease.Bump(t, a - 0.22, a - 0.04, 2.7, 3.0);
                double give = ThrowKit.Ring(t - a, 7, 2.6) * Ease.Smooth(t, a, a + 0.04);   // absorbs the catch
                p.FlipperSwingL = -1.1 * hold; p.FlipperSwingR = p.FlipperSwingL;
                p.FlipperRaiseL = 0.6 * hold; p.FlipperRaiseR = p.FlipperRaiseL;
                p.RootX = -0.16 * m * give; p.Squash = -0.16 * give; p.BodyLean = -0.14 * give;
                p.HappyEyes = Ease.Bump(t, a + 0.3, a + 0.5, 2.6, 2.9); p.Blush = 0.7 * p.HappyEyes;
                p.RootY = 0.14 * Abs(Ease.Wave(t, 2.5)) * Ease.Bump(t, 1.9, 2.1, 2.4, 2.6);
                if (t >= a)
                    p.Sprites.Add(Spr(item.Kind, SpriteAnchor.Root, x: 0.45 + p.RootX, y: 1.15 + p.RootY - 0.2 * give, z: 1.15,
                                      size: item.Size, alpha: 1 - Ease.Smooth(t, 2.6, 2.9), flipX: true));
                break;
            }
        }
        if (ThrowKit.Item(t, style, item, outcome) is { } b && b.X > Distance / 2)
            p.Sprites.Add(Spr(item.Kind, SpriteAnchor.Root, x: Distance - b.X, y: b.Y, z: 1.0, size: item.Size,
                              rotation: -b.Rot, alpha: 1 - Ease.Smooth(t, 2.75, 3.0), flipX: true));
        if (item.Id == "snowball" && outcome == ThrowOutcome.Splat && t > a)
        {
            double fade = 1 - Ease.Smooth(t, a + 0.8, a + 1.3);
            if (fade > 0.01)
                foreach (var s in ThrowKit.Shards(t - a))
                    p.Sprites.Add(Spr(SpriteKind.Snowball, SpriteAnchor.Root, x: Distance - s.X, y: s.Y, z: 1.2, size: 0.22,
                                      rotation: -s.Rot, alpha: fade));
        }
        return p.ToPose();
    }

    /// <summary>She grabs him and heaves (the director launches him into a real throw at ThrowHimLaunchAt).</summary>
    static ReactionPose ThrowHimHer(double t)
    {
        var p = new PoseBuilder();
        double on = Ease.Bump(t, 0.0, 0.2, 2.7, 3.0);
        double grab = Ease.Bump(t, 0.15, 0.45, LaunchAt - 0.15, LaunchAt);
        double heave = Ease.Bump(t, LaunchAt - 0.12, LaunchAt, LaunchAt + 0.25, LaunchAt + 0.6);
        p.RootYaw = 0.6 * on; p.HeadYaw = 0.25 * on;
        p.FlipperSwingL = -1.2 * grab - 0.4 * heave; p.FlipperSwingR = p.FlipperSwingL;
        p.FlipperRaiseL = 0.5 * grab + 1.6 * heave; p.FlipperRaiseR = p.FlipperRaiseL;
        p.Squash = -0.2 * grab + 0.14 * heave; p.RootX = 0.25 * grab; p.BodyLean = 0.18 * grab - 0.2 * heave;
        p.BrowL = grab; p.BrowR = grab;
        double laugh = Ease.Bump(t, 1.5, 1.8, 2.6, 2.9);
        p.HappyEyes = laugh; p.BeakOpen = 0.14 * laugh * Abs(Ease.Wave(t, 3)); p.RootY = 0.12 * laugh * Abs(Ease.Wave(t, 2.5));
        return p.ToPose();
    }

    static ReactionPose ThrowHimHim(double t)
    {
        var p = new PoseBuilder();
        double up = Ease.Smooth(t, 0.35, 0.9);
        p.RootYaw = 0.4 * Ease.Smooth(t, 0, 0.2);
        p.EyeOpen = 1 + 0.2 * up; p.BeakOpen = 0.12 * up;
        p.RootY = 0.3 * up; p.RootRoll = 0.2 * up * Ease.Wave(t, 4);
        p.FlipperRaiseL = 1.1 * up; p.FlipperRaiseR = p.FlipperRaiseL;
        return p.ToPose();
    }

    /// <summary>Extras while hopping over the other penguin (the hop itself is the window moving; it lands at about 0.65 s).
    /// Effect 0 dust, 1 spin, 2 hearts, 3 stars.</summary>
    static ReactionPose Leap(double t, int effect)
    {
        var p = new PoseBuilder();
        double air = Ease.Bump(t, 0.0, 0.12, 0.5, 0.65);
        double land = Ease.Bump(t, 0.6, 0.68, 0.74, 0.92);
        p.Squash = 0.14 * air - 0.24 * ThrowKit.Ring(t - 0.65, 9, 3.5) * Ease.Smooth(t, 0.62, 0.67);
        p.FlipperRaiseL = 1.4 * air; p.FlipperRaiseR = p.FlipperRaiseL;
        p.HappyEyes = air;
        foreach (var side in (ReadOnlySpan<double>)[-1.0, 1.0])
            if (land > 0.01)
                p.Sprites.Add(Spr(SpriteKind.DustPuff, SpriteAnchor.Root, x: side * (0.65 + 0.35 * Ease.Smooth(t, 0.6, 1.0)), y: 0.2, z: 0.8,
                                  size: 0.55, alpha: land, flipX: side < 0));
        switch (effect)
        {
            case 1:
                p.RootYaw = 2 * Pi * Ease.Smooth(t, 0.04, 0.6);
                break;
            case 2 or 3:
                for (int i = 0; i < 4; i++)
                {
                    double u = (t - 0.08 - i * 0.1) / 0.55;
                    if (!(u > 0 && u < 1)) continue;
                    p.Sprites.Add(Spr(effect == 2 ? SpriteKind.HeartSmall : SpriteKind.Star, SpriteAnchor.Root,
                                      x: (i % 2 == 0 ? 1.0 : -1.0) * (0.85 + 0.25 * (double)(i / 2)), y: 0.5 - 0.35 * u,
                                      z: 0.4, size: 0.3, rotation: 2 * u, alpha: 1 - u));
                }
                break;
            default:
                if (air > 0.01) p.Sprites.Add(Spr(SpriteKind.SpeedLines, SpriteAnchor.Root, x: 0, y: 0.1, z: -0.2, size: 0.9, rotation: Pi / 2, alpha: air));
                break;
        }
        return p.ToPose();
    }
}
