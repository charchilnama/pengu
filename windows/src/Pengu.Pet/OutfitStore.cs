using System.Text.Json;
using Pengu.Core;
using Pengu.Core.Outfits;

namespace Pengu.Pet;

/// <summary>
/// Port of OutfitStore.swift: the saved outfit, shared by the wardrobe panel (WinUI thread) and the pet (pet thread).
/// Kept in %APPDATA%\Pengu\outfit.json (Mac: the pengu.pref.outfit.* UserDefaults keys), written atomically. Every change
/// updates the worn head item's hit area (PetGeometry.SetHeadgear) and bumps <see cref="Version"/>; readers poll it.
/// </summary>
public static class OutfitStore
{
    sealed class Stored
    {
        public Dictionary<string, string>? Slots { get; set; }
        public bool? HideInScenes { get; set; }
    }

    static readonly object gate = new();
    static OutfitState state = Load();
    static int version;

    public static string FilePath => Path.Combine(Settings.Folder, "outfit.json");

    /// <summary>A copy of the current outfit.</summary>
    public static OutfitState State { get { lock (gate) return state.Clone(); } }
    /// <summary>Bumped on every change (pet and panel compare it each frame / refresh).</summary>
    public static int Version => Volatile.Read(ref version);

    static OutfitStore() => PetGeometry.SetHeadgear(state.ItemId(OutfitSlot.Head));

    public static void Equip(string id) => Update(s => s.Equip(id));
    public static void Clear(OutfitSlot slot) => Update(s => s.Clear(slot));
    public static void SetHideInScenes(bool on) => Update(s => s.HideInScenes = on);
    public static void Reset() => Update(s => s.Reset());

    /// <summary>Wears the item, or takes it off when it is already worn.</summary>
    public static void Toggle(string id)
    {
        if (OutfitLogic.Item(id) is not { } it) return;
        Update(s => { if (s.ItemId(it.Slot) == id) s.Clear(it.Slot); else s.Equip(id); });
    }

    /// <summary>A random outfit, different from the current one when possible.</summary>
    public static void Randomise()
    {
        var cur = State;
        var next = OutfitState.Random(Random.Shared.NextDouble, hideInScenes: cur.HideInScenes);
        for (int i = 0; i < 5 && next.Equals(cur); i++) next = OutfitState.Random(Random.Shared.NextDouble, hideInScenes: cur.HideInScenes);
        Update(s => { s.Reset(); foreach (var (_, id) in next.Worn) s.Equip(id); });
    }

    static void Update(Action<OutfitState> change)
    {
        OutfitState s;
        lock (gate)
        {
            s = state.Clone();
            change(s);
            if (s.Equals(state)) return;
            state = s;
            Interlocked.Increment(ref version);
        }
        PetGeometry.SetHeadgear(s.ItemId(OutfitSlot.Head));
        Save(s);
    }

    static OutfitState Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var d = JsonSerializer.Deserialize<Stored>(File.ReadAllText(FilePath));
                return OutfitState.FromStored(d?.Slots, d?.HideInScenes);
            }
        }
        catch (Exception e) { Console.Error.WriteLine($"\noutfit: could not read {FilePath} ({e.Message}); nothing worn"); }
        return new OutfitState();
    }

    static void Save(OutfitState s)
    {
        try
        {
            Directory.CreateDirectory(Settings.Folder);
            var tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(new Stored { Slots = s.ToStored(), HideInScenes = s.HideInScenes },
                new JsonSerializerOptions { WriteIndented = true }));
            File.Move(tmp, FilePath, overwrite: true);
        }
        catch (Exception e) { Console.Error.WriteLine($"\noutfit: could not save ({e.Message})"); }
    }
}

/// <summary>
/// Mac EffectsHost.outfit for one penguin (the desktop pet or the panel stage): follows the store, steps the fades and
/// springs, hands the scene its wear list and motion, and measures the anchors for the next frame. Nothing runs while
/// nothing is worn. Call <see cref="Frame"/> once per frame after the brain posed the scene.
/// </summary>
public sealed class PetOutfit
{
    readonly OutfitMotionDriver driver = new();
    OutfitAnchors anchors = OutfitAnchors.Rest;
    int seen = -1;

    public OutfitMotionDriver Driver => driver;

    CoupleRole? role;
    /// <summary>Couple mode (Mac PetStack.setRole): her = pink fur + hair bow, him = bow tie; null = the single penguin.
    /// Set it per pet; takes effect on the next <see cref="Frame"/>.</summary>
    public CoupleRole? Role
    {
        get => role;
        set { if (role != value) { role = value; seen = -1; } }
    }

    public void Frame(PenguinScene scene, double dt)
    {
        int v = OutfitStore.Version;
        scene.FurPink = role == CoupleRole.Her ? 1 : 0;
        if (v != seen) { seen = v; driver.Apply(OutfitStore.State.ForRole(role)); }
        if (!driver.IsWorn && scene.Outfit.Count == 0) return;
        driver.Update(dt, anchors);
        scene.Outfit.Clear();
        scene.Outfit.AddRange(driver.WearList());
        scene.OutfitMotion = driver.Motion;
        if (driver.IsWorn) anchors = OutfitAnchors.Measure(scene);
    }
}
