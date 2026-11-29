using Pengu.Core.Music;
using Pengu.Core.Recap;
using Pengu.Core.Sound;

namespace Pengu.Pet;

// Phase 6 sections of %APPDATA%\Pengu\settings.json (the Mac keeps these in UserDefaults: pengu.pref.sound*,
// pengu.pref.music*, pengu.pref.shortcut.*, pengu.pref.recap*, pengu.recap.lastCardDay). Approved 2026-11-29 16:23.
public sealed partial class Settings
{
    public SoundData Sound { get; set; } = new();
    public MusicData Music { get; set; } = new();
    /// <summary>Action raw value -> "ctrl+alt+shift+p" or "none"; absent = the default (ShortcutBindings.Load).</summary>
    public Dictionary<string, string> Shortcuts { get; set; } = [];
    public RecapData Recap { get; set; } = new();

    /// <summary>A file written by an older build has no phase 6 sections, or explicit nulls: fill in defaults.</summary>
    public void NormalizePhase6()
    {
        Sound ??= new SoundData();
        Music ??= new MusicData();
        Shortcuts ??= [];
        Recap ??= new RecapData();
    }
}

public sealed class SoundData
{
    public bool Enabled { get; set; } = true;
    public double Volume { get; set; } = SoundPrefs.DefaultVolume;
    public bool Agent { get; set; } = true;
    public bool Pet { get; set; } = true;
    public bool Effects { get; set; } = true;
    public bool Steps { get; set; }
    public bool Quiet { get; set; }
    /// <summary>Quiet hours as whole hours 0...23 (Mac: pengu.pref.soundQuietStart / End).</summary>
    public int QuietStart { get; set; } = 22;
    public int QuietEnd { get; set; } = 7;

    public SoundPrefs ToPrefs() => SoundPrefs.FromStored(Enabled, Volume, Agent, Pet, Effects, Steps, Quiet, QuietStart, QuietEnd);

    public static SoundData From(SoundPrefs p) => new()
    {
        Enabled = p.Enabled, Volume = p.Volume, Agent = p.Agent, Pet = p.Pet, Effects = p.Effects, Steps = p.Steps,
        Quiet = p.Quiet.Enabled, QuietStart = p.Quiet.StartMinute / 60, QuietEnd = p.Quiet.EndMinute / 60,
    };
}

public sealed class MusicData
{
    public bool Dance { get; set; } = true;
    public bool AnyAudio { get; set; }
    public bool Beat { get; set; } = true;
    public bool Groove { get; set; } = true;

    public MusicPrefs ToPrefs() => new() { Dance = Dance, AnyAudio = AnyAudio, Beat = Beat, Groove = Groove };
    public static MusicData From(MusicPrefs p) => new() { Dance = p.Dance, AnyAudio = p.AnyAudio, Beat = p.Beat, Groove = p.Groove };
}

public sealed class RecapData
{
    public bool Enabled { get; set; } = true;
    public bool DailyCard { get; set; } = true;
    /// <summary>Not a preference: the local day (yyyy-MM-dd) the card was last shown automatically.</summary>
    public string? LastCardDay { get; set; }

    public RecapPrefs ToPrefs() => new() { Enabled = Enabled, DailyCard = DailyCard };
}
