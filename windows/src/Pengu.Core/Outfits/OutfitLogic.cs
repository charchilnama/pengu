using System.Numerics;

namespace Pengu.Core.Outfits;

// Port of Sources/Pengu/Effects/Outfit/OutfitLogic.swift (slots, catalog, state, scene rules, fades) and of the logic half
// of OutfitOverlayEffect.swift (per-slot fades, secondary-motion springs, headphone glow, the renderer's wear list).
// Pure: no Windows APIs. The meshes are in OutfitMeshes.cs, the GPU pass in Pengu.Render/OutfitPass.cs.

public enum OutfitSlot { Head, Face, Neck, Back }

/// <summary>Overlay layers the item's 2D art draws into (Mac: thumbnails only; kept for parity).</summary>
public enum OutfitLayer { Behind, Front }

public sealed record OutfitItem(string Id, string Name, OutfitSlot Slot, IReadOnlySet<OutfitLayer> Layers);

public static class OutfitLogic
{
    static readonly HashSet<OutfitLayer> F = [OutfitLayer.Front], BF = [OutfitLayer.Behind, OutfitLayer.Front];

    /// <summary>The catalog (10 items). Headphones and the hair bow share the head slot with the hats.</summary>
    public static readonly IReadOnlyList<OutfitItem> Catalog =
    [
        new("beanie", "Beanie", OutfitSlot.Head, F),
        new("partyhat", "Party hat", OutfitSlot.Head, F),
        new("tophat", "Top hat", OutfitSlot.Head, F),
        new("headphones", "Headphones", OutfitSlot.Head, F),
        new("hairbow", "Hair bow", OutfitSlot.Head, F),
        new("sunglasses", "Sunglasses", OutfitSlot.Face, F),
        new("roundglasses", "Round glasses", OutfitSlot.Face, F),
        new("scarf", "Scarf", OutfitSlot.Neck, BF),
        new("bowtie", "Bow tie", OutfitSlot.Neck, F),
        new("backpack", "Backpack", OutfitSlot.Back, BF),
    ];

    public static readonly OutfitSlot[] Slots = [OutfitSlot.Head, OutfitSlot.Face, OutfitSlot.Neck, OutfitSlot.Back];

    public static string Title(this OutfitSlot s) => s.ToString();

    public static OutfitItem? Item(string id) => Catalog.FirstOrDefault(i => i.Id == id);
    public static IReadOnlyList<OutfitItem> Items(OutfitSlot slot) => Catalog.Where(i => i.Slot == slot).ToList();

    /// <summary>Scene id (FallScene.id) -> the slot whose item the scene's own prop replaces.</summary>
    public static readonly IReadOnlyDictionary<string, OutfitSlot> SceneSlots = new Dictionary<string, OutfitSlot>
    {
        ["hat"] = OutfitSlot.Head, ["cool"] = OutfitSlot.Face, ["cape"] = OutfitSlot.Neck,
    };

    /// <summary>Slots to hide while <paramref name="sceneId"/> plays (empty when nothing plays or hiding is off).</summary>
    public static IReadOnlySet<OutfitSlot> SuppressedSlots(string? sceneId, bool hideInScenes)
    {
        if (!hideInScenes || sceneId is null || !SceneSlots.TryGetValue(sceneId, out var s)) return new HashSet<OutfitSlot>();
        return new HashSet<OutfitSlot> { s };
    }

    /// <summary>Fade time of a slot hiding / returning (s).</summary>
    public const double FadeTime = 0.2;

    /// <summary>Moves <paramref name="alpha"/> toward <paramref name="target"/> (0 or 1) at 1 / FadeTime per second.</summary>
    public static double Fade(double alpha, double target, double dt)
    {
        var step = dt / FadeTime;
        return alpha < target ? BrainMath.SwiftMin(target, alpha + step) : BrainMath.SwiftMax(target, alpha - step);
    }

    /// <summary>Headphone cup glow from the beat phase (0 = on the beat, 0..&lt;1).</summary>
    public static double BeatPulse(double phase) => Math.Exp(-BrainMath.SwiftMax(0, BrainMath.SwiftMin(1, phase)) * 5);
}

/// <summary>What is worn: at most one item per slot. A value type in Swift; here copy with <see cref="Clone"/>.</summary>
public sealed class OutfitState : IEquatable<OutfitState>
{
    readonly Dictionary<OutfitSlot, string> worn = [];
    /// <summary>Hide the slot a fall scene replaces while it plays.</summary>
    public bool HideInScenes { get; set; } = true;

    public IReadOnlyDictionary<OutfitSlot, string> Worn => worn;
    public bool HasItems => worn.Count > 0;
    public string? ItemId(OutfitSlot slot) => worn.TryGetValue(slot, out var id) ? id : null;
    /// <summary>Worn items in slot order (head, face, neck, back).</summary>
    public IReadOnlyList<OutfitItem> WornItems =>
        OutfitLogic.Slots.Select(s => ItemId(s) is { } id ? OutfitLogic.Item(id) : null).OfType<OutfitItem>().ToList();
    public bool IsWearing(string id) => worn.ContainsValue(id);

    /// <summary>Puts <paramref name="id"/> on, replacing its slot. Unknown ids are ignored (false).</summary>
    public bool Equip(string id)
    {
        if (OutfitLogic.Item(id) is not { } it) return false;
        worn[it.Slot] = id;
        return true;
    }
    public void Clear(OutfitSlot slot) => worn.Remove(slot);
    /// <summary>Takes everything off (the hide switch stays).</summary>
    public void Reset() => worn.Clear();

    public OutfitState Clone()
    {
        var s = new OutfitState { HideInScenes = HideInScenes };
        foreach (var (k, v) in worn) s.worn[k] = v;
        return s;
    }

    /// <summary>What a penguin of this couple role wears over the saved outfit (Mac PetStack.refreshOutfit): him a bow tie
    /// (replaces the neck item), her a hair bow (replaces the head item), so the two always look different.</summary>
    public OutfitState ForRole(CoupleRole? role)
    {
        var s = Clone();
        if (role == CoupleRole.Him) s.Equip("bowtie");
        else if (role == CoupleRole.Her) s.Equip("hairbow");
        return s;
    }

    /// <summary>A random outfit: each slot filled with probability <paramref name="fill"/>; never empty. rng returns 0..&lt;1.</summary>
    public static OutfitState Random(Func<double> rng, double fill = 0.65, bool hideInScenes = true)
    {
        var s = new OutfitState { HideInScenes = hideInScenes };
        foreach (var slot in OutfitLogic.Slots)
        {
            if (!(rng() < fill)) continue;
            var list = OutfitLogic.Items(slot);
            s.worn[slot] = list[Math.Min(list.Count - 1, (int)(rng() * list.Count))].Id;
        }
        if (s.worn.Count == 0)
        {
            var slot = OutfitLogic.Slots[Math.Min(3, (int)(rng() * 4))];
            var list = OutfitLogic.Items(slot);
            s.worn[slot] = list[Math.Min(list.Count - 1, (int)(rng() * list.Count))].Id;
        }
        return s;
    }

    /// <summary>Stored form (Mac keys pengu.pref.outfit.head/face/neck/back + hideInScenes): "" = empty slot.</summary>
    public Dictionary<string, string> ToStored()
    {
        var d = new Dictionary<string, string>();
        foreach (var slot in OutfitLogic.Slots) d[slot.ToString().ToLowerInvariant()] = ItemId(slot) ?? "";
        return d;
    }

    /// <summary>Reads a stored outfit: unknown ids and ids under the wrong slot are dropped.</summary>
    public static OutfitState FromStored(IReadOnlyDictionary<string, string>? slots, bool? hideInScenes)
    {
        var s = new OutfitState { HideInScenes = hideInScenes ?? true };
        if (slots is null) return s;
        foreach (var slot in OutfitLogic.Slots)
            if (slots.TryGetValue(slot.ToString().ToLowerInvariant(), out var id) && OutfitLogic.Item(id) is { } it && it.Slot == slot)
                s.worn[slot] = id;
        return s;
    }

    public bool Equals(OutfitState? o) =>
        o is not null && HideInScenes == o.HideInScenes && worn.Count == o.worn.Count &&
        worn.All(kv => o.worn.TryGetValue(kv.Key, out var v) && v == kv.Value);
    public override bool Equals(object? obj) => Equals(obj as OutfitState);
    public override int GetHashCode() => HashCode.Combine(HideInScenes, worn.Count);
}

/// <summary>One worn item as the renderer sees it: 1 = fully worn, 0 = hidden (shrinks toward its anchor and dithers out).</summary>
public readonly record struct OutfitWear(string Id, float Fade = 1);

/// <summary>Live secondary motion (radians) and the beat glow, handed to the renderer every frame.</summary>
public struct OutfitSwayState
{
    public Vector2 Pom;        // z, x sway of pom-poms (beanie, party hat ball)
    public Vector2 Streamer;   // party hat streamers
    public float Tail;         // scarf tail A, about its knot
    public float Tail2;        // scarf tail B
    public float Tie;          // bow tie wobble
    public float Glow;         // headphone cup glow 0...1
    public float Time;
    public static OutfitSwayState Default => new() { Glow = 0.3f };
}

/// <summary>Port of FXMath.swift Spring (semi-implicit Euler).</summary>
public struct Spring(double k, double c, double x = 0)
{
    public double K = k, C = c, X = x, V = 0;
    public double Step(double dt, double target = 0, double force = 0)
    {
        var a = K * (target - X) - C * V + force;
        V += a * dt; X += V * dt;
        return X;
    }
}

/// <summary>
/// Port of the logic in OutfitOverlayEffect.swift: per-slot scene fades, the pom / streamer / tie springs driven by the
/// accelerations of the crown and chest landmarks (overlay canvas px = 2 x design points, y down), the idle sway and the
/// headphone glow. Mac order per frame: <see cref="Update"/> (with the previous frame's anchors) before the brain poses
/// the scene, then <see cref="WearList"/> / <see cref="Motion"/> to the renderer and <see cref="OutfitAnchors.Measure"/>.
/// </summary>
public sealed class OutfitMotionDriver
{
    /// <summary>Beat pulse source (0...1 on the beat, decaying; null = no live beat). Music is phase 6.</summary>
    public Func<double?>? BeatPulseProvider { get; set; }
    public OutfitState State { get; private set; } = new();
    /// <summary>Id of the playing fall scene (null = none); drives per-scene slot suppression.</summary>
    public string? SceneId { get; set; }
    public bool IsWorn => State.HasItems;

    readonly Dictionary<OutfitSlot, double> alpha = [];
    OutfitSwayState motion = OutfitSwayState.Default;
    public OutfitSwayState Motion => motion;
    double time;
    Spring pomX = new(160, 5), pomY = new(160, 5), tie = new(220, 6), streamer = new(110, 3.2);
    (Vector2D hc, Vector2D bc, Vector2D vh, Vector2D vb)? prev;

    public const double SwayGain = 4.0;
    public const double TailLo = -0.32, TailHi = 0.12;

    /// <summary>Returns true when the worn set changed.</summary>
    public bool Apply(OutfitState s)
    {
        if (s.Equals(State)) return false;
        bool had = State.HasItems;
        State = s.Clone();
        foreach (var slot in OutfitLogic.Slots) if (State.ItemId(slot) is null) alpha.Remove(slot);
        if (!had || !State.HasItems) prev = null;
        return true;
    }

    public IReadOnlySet<OutfitSlot> Suppressed => OutfitLogic.SuppressedSlots(SceneId, State.HideInScenes);
    public double SlotAlpha(OutfitSlot slot) => alpha.TryGetValue(slot, out var a) ? a : 1;

    public void Update(double dt, OutfitAnchors a)
    {
        if (!State.HasItems || !(dt > 0)) return;
        time += dt;
        var hide = Suppressed;
        foreach (var slot in State.Worn.Keys)
        {
            double cur = SlotAlpha(slot), target = hide.Contains(slot) ? 0.0 : 1.0;
            alpha[slot] = OutfitLogic.Fade(cur, target, dt);
        }
        Vector2D hc = a.Crown, bc = a.Chest;
        Vector2D ah = default, ab = default;
        if (prev is { } p)
        {
            var vh = new Vector2D((hc.X - p.hc.X) / dt, (hc.Y - p.hc.Y) / dt);
            var vb = new Vector2D((bc.X - p.bc.X) / dt, (bc.Y - p.bc.Y) / dt);
            ah = new((vh.X - p.vh.X) / dt, (vh.Y - p.vh.Y) / dt);
            ab = new((vb.X - p.vb.X) / dt, (vb.Y - p.vb.Y) / dt);
            prev = (hc, bc, vh, vb);
        }
        else prev = (hc, bc, default, default);
        static double Cl(double v) => BrainMath.SwiftMax(-9000, BrainMath.SwiftMin(9000, v));
        double ahx = Cl(ah.X), ahy = Cl(ah.Y), abx = Cl(ab.X), aby = Cl(ab.Y);
        int steps = Math.Max(1, Math.Min(8, (int)Math.Round(dt * 120, MidpointRounding.AwayFromZero)));
        double h = dt / steps;
        for (int i = 0; i < steps; i++)
        {
            pomX.Step(h, force: -ahx * 0.0016); pomY.Step(h, force: -ahy * 0.0016);
            streamer.Step(h, force: -ahx * 0.0014);
            tie.Step(h, force: -abx * 0.0012 - aby * 0.0003);
        }
        double g = SwayGain, t = time;
        static double Lim(double v, double r) => BrainMath.SwiftMin(r, BrainMath.SwiftMax(-r, v));
        motion.Pom = new((float)(Lim(-pomX.X * g, 0.45) + 0.025 * Math.Sin(t * 1.7)), (float)(Lim(-pomY.X * g * 0.6, 0.3) + 0.015 * Math.Sin(t * 1.3 + 1)));
        motion.Streamer = new((float)(Lim(-streamer.X * g * 1.2, 0.6) + 0.05 * Math.Sin(t * 2.3)), (float)(0.04 * Math.Sin(t * 1.9 + 0.5)));
        motion.Tail = (float)BrainMath.SwiftMin(TailHi, BrainMath.SwiftMax(TailLo, tie.X * g * 1.0 + 0.03 * Math.Sin(t * 1.9)));
        motion.Tail2 = (float)BrainMath.SwiftMin(TailHi, BrainMath.SwiftMax(TailLo, tie.X * g * 1.2 + 0.04 * Math.Sin(t * 1.9 + 1.1)));
        motion.Tie = (float)Lim(tie.X * g * 0.3, 0.25);
        motion.Glow = (float)(BeatPulseProvider?.Invoke() ?? 0.4);
        motion.Time = (float)t;
    }

    /// <summary>Worn items in slot order with their fades (hidden slots left out).</summary>
    public List<OutfitWear> WearList()
    {
        var wear = new List<OutfitWear>();
        foreach (var slot in OutfitLogic.Slots)
        {
            if (State.ItemId(slot) is not { } id) continue;
            var a = (float)SlotAlpha(slot);
            if (a > 0.004f) wear.Add(new OutfitWear(id, a));
        }
        return wear;
    }
}

public readonly record struct Vector2D(double X, double Y);

/// <summary>The two landmarks the outfit springs follow (Mac PenguinAnchors.crown / chest), in overlay canvas px
/// (400 x 480 = 2 x design points, top-left origin, y down).</summary>
public readonly record struct OutfitAnchors(Vector2D Crown, Vector2D Chest)
{
    public static readonly OutfitAnchors Rest = new(new(199, 160), new(200, 330));

    /// <summary>PenguinAnchors.measure for crown and chest from the scene's current pose.</summary>
    public static OutfitAnchors Measure(PenguinScene s)
    {
        Vector2D? Px(string node, Vector3 local)
        {
            if (s.NodeIndex(node) is not int i) return null;
            var p = PetGeometry.Project(s.WorldMatrix(i).TransformPoint(local));
            return new Vector2D(p.X * 2, p.Y * 2);
        }
        return new(Px("head", new(0, 1.45f, 0.1f)) ?? Rest.Crown, Px("body", new(0, 1.0f, 0.5f)) ?? Rest.Chest);
    }
}
