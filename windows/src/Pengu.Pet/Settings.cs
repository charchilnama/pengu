using System.Text.Json;
using System.Text.Json.Serialization;
using Pengu.Core;

namespace Pengu.Pet;

/// <summary>
/// Settings store: %APPDATA%\Pengu\settings.json (the Mac keeps the same values in UserDefaults: PetPrefs keys plus
/// pengu.posX / posY / visible / roaming). Written atomically (temp file + replace). Unknown or bad values fall back to
/// the defaults, so a damaged file never stops the pet from starting.
/// </summary>
public sealed partial class Settings   // PHASE 6: partial (sound, music, shortcut and recap prefs live in Settings.Phase6.cs)
{
    /// <summary>Stored fields of PetPrefs (PetPrefs itself has computed properties, e.g. Clamped, that must not be serialized).</summary>
    public sealed class PrefsData
    {
        public double SizePercent { get; set; } = 100;
        public double WalkSpeedPercent { get; set; } = 100;
        public ActivityLevel Activity { get; set; } = ActivityLevel.Normal;
        public IdleFrequency IdleReactions { get; set; } = IdleFrequency.Normal;
        public bool ReactToAgents { get; set; } = true;
        public bool FallScenes { get; set; } = true;
        public bool ThrowEffects { get; set; } = true;
        public bool ReduceMotion { get; set; }
        public bool AlwaysOnTop { get; set; } = true;
        public bool AllSpaces { get; set; } = true;
        public FurQuality FurQuality { get; set; } = FurQuality.Auto;

        public PetPrefs ToPrefs() => new PetPrefs
        {
            SizePercent = SizePercent, WalkSpeedPercent = WalkSpeedPercent, Activity = Activity, IdleReactions = IdleReactions,
            ReactToAgents = ReactToAgents, FallScenes = FallScenes, ThrowEffects = ThrowEffects, ReduceMotion = ReduceMotion,
            AlwaysOnTop = AlwaysOnTop, AllSpaces = AllSpaces, FurQuality = FurQuality,
        }.Clamped;

        public static PrefsData From(PetPrefs p) => new()
        {
            SizePercent = p.SizePercent, WalkSpeedPercent = p.WalkSpeedPercent, Activity = p.Activity, IdleReactions = p.IdleReactions,
            ReactToAgents = p.ReactToAgents, FallScenes = p.FallScenes, ThrowEffects = p.ThrowEffects, ReduceMotion = p.ReduceMotion,
            AlwaysOnTop = p.AlwaysOnTop, AllSpaces = p.AllSpaces, FurQuality = p.FurQuality,
        };
    }

    public PrefsData PrefsStored { get; set; } = new();

    [JsonIgnore]
    public PetPrefs Prefs { get => PrefsStored.ToPrefs(); set => PrefsStored = PrefsData.From(value); }
    public double? PosX { get; set; }
    public double? PosY { get; set; }
    public bool Visible { get; set; } = true;
    public bool Roaming { get; set; } = true;
    /// <summary>D11 (Windows only): hide the pet while a fullscreen app, game or presentation runs.</summary>
    public bool HideOverFullscreen { get; set; } = true;
    /// <summary>Open the settings panel when Pengu starts (Mac: pengu.openPanelAtLaunch, default off).</summary>
    public bool OpenPanelAtLaunch { get; set; }
    /// <summary>Minutes of idleness before sleeping (Mac: PenguSettings.currentSleepMinutes, default 5).</summary>
    public int SleepMinutes { get; set; } = 5;
    /// <summary>Chat and dictation switches (Mac: ChatPrefs, pengu.pref.chatEnabled / dictationEnabled). PHASE 4</summary>
    public ChatPrefs Chat { get; set; } = new();
    /// <summary>Couple mode (two penguins): off until switched on in the tray menu.</summary>
    public CoupleSettings Couple { get; set; } = new() { Enabled = false };
    /// <summary>The second penguin's place (the first keeps PosX / PosY).</summary>
    public double? PartnerPosX { get; set; }
    public double? PartnerPosY { get; set; }

    /// <summary>--smoke-couple only: a temporary folder instead of the user's settings.</summary>
    internal static string? FolderOverride;
    public static string Folder => FolderOverride ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Pengu");
    public static string FilePath => Path.Combine(Folder, "settings.json");

    static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
        DefaultIgnoreCondition = JsonIgnoreCondition.Never,
    };

    public static Settings Load()
    {
        try
        {
            if (File.Exists(FilePath))
            {
                var s = JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json);
                if (s != null) { s.PrefsStored ??= new PrefsData(); s.Couple ??= new CoupleSettings { Enabled = false }; return s; }
            }
        }
        catch (Exception e) { Console.Error.WriteLine($"settings: could not read {FilePath} ({e.Message}); using defaults"); }
        return new Settings();
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(Folder);
            string tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(this, Json));
            File.Move(tmp, FilePath, overwrite: true);
        }
        catch (Exception e) { Console.Error.WriteLine($"settings: could not save ({e.Message})"); }
    }
}

/// <summary>Launch at login: HKCU\...\Run value "Pengu" (per user, no admin). Only changed when the user ticks it.</summary>
public static class LaunchAtLogin
{
    const string Key = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Name = "Pengu";

    static string Command => $"\"{Environment.ProcessPath}\"";

    public static bool IsEnabled
    {
        get
        {
            using var k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(Key);
            return k?.GetValue(Name) is string v && v.Equals(Command, StringComparison.OrdinalIgnoreCase);
        }
    }

    public static void Set(bool on)
    {
        using var k = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(Key);
        if (on) k.SetValue(Name, Command);
        else if (k.GetValue(Name) != null) k.DeleteValue(Name);
    }
}
