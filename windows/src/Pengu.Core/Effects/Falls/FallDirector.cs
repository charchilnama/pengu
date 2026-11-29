namespace Pengu.Core.Effects;

// PHASE 8. Port of Sources/Pengu/Effects/Falls/FallDirector.swift (includes SmallDropScene). Swift passes scene TYPES
// (FallScene.Type); here a scene "type" is a factory (Func<FallScene>). The factories are static singletons, so Pick's
// result can be compared by reference with Cool / Plane / Hat / Cape.

/// <summary>Which scenes exist, how they are named for <c>PetEvent.react("fall.cool")</c>, and the drop -> scene choice (pure, tested).</summary>
public static class FallDirector
{
    public static readonly Func<FallScene> Cool = () => new CoolDropScene();
    public static readonly Func<FallScene> Plane = () => new RescuePlaneScene();
    public static readonly Func<FallScene> Hat = () => new PropellerHatScene();
    public static readonly Func<FallScene> Cape = () => new HeroCapeScene();
    public static readonly Func<FallScene> Small = () => new SmallDropScene();

    /// <summary>Swift <c>all</c>: the four big scenes, in order.</summary>
    public static IReadOnlyList<Func<FallScene>> All { get; } = [Cool, Plane, Hat, Cape];

    /// <summary>Drops from at least this height (pt) play a scene; smaller ones play the squash hop.</summary>
    public const double SceneHeight = 55;
    public const double PlaneHeight = 75;

    static readonly (Func<FallScene> F, string Id)[] Ids =
        [(Cool, CoolDropScene.SceneId), (Plane, RescuePlaneScene.SceneId), (Hat, PropellerHatScene.SceneId), (Cape, HeroCapeScene.SceneId), (Small, SmallDropScene.SceneId)];

    /// <summary>The scene id a factory makes ("cool", "plane", "hat", "cape", "small"; other factories are asked).</summary>
    public static string IdOf(Func<FallScene> f)
    {
        foreach (var (g, id) in Ids) if (ReferenceEquals(g, f)) return id;
        return f().Id;
    }

    /// <summary>Swift <c>named</c>: the factory for "fall.cool" or "cool" (also "small"), null if unknown.</summary>
    public static Func<FallScene>? Named(string name)
    {
        string key = name.StartsWith("fall.", StringComparison.Ordinal) ? name[5..] : name;
        foreach (var (f, id) in Ids) if (id == key) return f;
        return null;
    }

    /// <summary>A new scene for "fall.cool" or "cool" (also "small"), null if unknown.</summary>
    public static FallScene? Create(string name) => Named(name)?.Invoke();

    /// <summary>Weighted random choice. Rescue plane only from >= 75 pt and never twice in a row. null = no scene (small drop).</summary>
    public static Func<FallScene>? Pick(double height, string? last, double roll)
    {
        if (!(height >= SceneHeight)) return null;
        var pool = new List<(Func<FallScene> F, double W)> { (Cool, 3), (Hat, 2.5), (Cape, 2.5) };
        if (height >= PlaneHeight && last != RescuePlaneScene.SceneId) pool.Add((Plane, 2));
        double total = pool.Sum(p => p.W);
        double r = roll * total;
        foreach (var (t, w) in pool) { if (r < w) return t; r -= w; }
        return pool[^1].F;
    }
}

/// <summary>Small drop (&lt; 55 pt): a cute squash hop, dust puffs and "boing!".</summary>
public sealed class SmallDropScene : FallScene
{
    public const string SceneId = "small";
    public override string Id => SceneId;
    public override string Title => "Boing";
    public override double Duration => 1.0;
    public override double LandTime => 0;

    protected override void Setup()
    {
        Body.St.X = -0.14; Body.St.V = -2;
        Body.HopV = -330; Body.HopOn = true;
        Particles.Dust(FX.Cx - 52, FX.Base + 3, -1, n: 4); Particles.Dust(FX.Cx + 52, FX.Base + 3, 1, n: 4);
        Say(0.05, "boing!", 296, 118, rot: 0.1, size: 20, dur: 0.7);
    }

    public override void FixedStep(double dt)
    {
        double t = T;
        Body.St.Step(dt, target: 0);
        if (Body.HopStep(dt))
        {
            Particles.Dust(FX.Cx - 52, FX.Base + 3, -1, n: 2, scale: 0.7); Particles.Dust(FX.Cx + 52, FX.Base + 3, 1, n: 2, scale: 0.7);
            Body.St.V -= 1.2;
        }
        Drive = new BodyDrive { Dy = Body.HopY, Squash = Body.St.X };
        double happy = FX.Seg(t, 0.05, 0.2) * (1 - FX.Seg(t, 0.7, 0.95));
        Extras = new ReactionPose { HappyEyes = happy, FlipperRaiseL = 0.5 * happy, FlipperRaiseR = 0.5 * happy };
    }
}
