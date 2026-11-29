using Pengu.Core;
using Pengu.Core.Music;
using Pengu.Core.Recap;
using Pengu.Core.Shortcuts;
using Pengu.Core.Sound;
using Pengu.Platform.Audio;

namespace Pengu.Pet;

/// <summary>What the panel shows for phase 6 (published by the pet thread, immutable).</summary>
internal sealed record Phase6Snapshot(
    SoundPrefs Sound, bool SoundEngineRunning, MusicPrefs Music, string MusicStatus, string BeatStatus,
    IReadOnlyDictionary<ShortcutAction, ShortcutCombo?> Shortcuts, IReadOnlyDictionary<ShortcutAction, string> ShortcutNotes,
    ShortcutAction? Recording, RecapPrefs Recap, RecapStats Today, RecapStats Week, int RecapEvents);

/// <summary>
/// Phase 6 wiring on the pet thread (sound, music + beat, groove roam, global shortcuts, recap). Program.cs calls
/// <see cref="Create"/> before the brain, <see cref="Start"/> after the agents, <see cref="Tick"/> every loop turn and
/// <see cref="OnHotkey"/> for WM_HOTKEY; the panel posts the setters below through the PetBridge.
/// </summary>
internal static class Phase6
{
    static Settings settings = new();
    static volatile SoundPrefs soundPrefs = new();
    static volatile MusicPrefs musicPrefs = new();
    static volatile RecapPrefs recapPrefs = new();
    static SoundCenter? sound;
    static MusicWatcher? music;
    static BeatListener? beat;
    static Hotkeys? hotkeys;
    static RecapRecorder? recap;
    static PetController? pet;
    static AgentHost? agents;
    static Action? openPanel;
    static readonly System.Diagnostics.Stopwatch clock = System.Diagnostics.Stopwatch.StartNew();
    static double recapCheckAt = double.PositiveInfinity, lastPublish, lastStatsAt = double.NegativeInfinity;
    static int statsRevision = -1;
    static RecapStats today = new() { Range = RecapRange.Today }, week = new() { Range = RecapRange.Week };

    /// <summary>The brain's sound port (SoundCenter + the recap card's pet-interaction hook).</summary>
    public static IBrainSound BrainSound { get; private set; } = NullBrainSound.Instance;
    /// <summary>The brain's music port (music flag, beat prefs, beat analysis).</summary>
    public static IMusicSignal BrainMusic { get; private set; } = NoMusic.Instance;

    /// <summary>Phase 4 hook: the chat card's toggle (ChatCard.Toggle on the phase 4 branch). Null = no chat yet: the
    /// "Chat with Pengu" shortcut then does nothing but log.</summary>
    public static Action? ChatToggle;
    /// <summary>Phase 4 hook: is the chat card shown (the recap card waits while it is).</summary>
    public static Func<bool> ChatShown = () => false;
    /// <summary>Phase 4 hook: the "chat enabled" pref (Mac ChatPrefs.chatEnabled).</summary>
    public static Func<bool> ChatEnabled = () => true;

    public static volatile Phase6Snapshot? Snapshot;

    /// <summary>GrooveRoam: music playing and the groove pref on (read by PetController.Pause).</summary>
    public static bool Grooving => music?.Source.IsPlaying == true && musicPrefs.Groove;

    static double Now => clock.Elapsed.TotalSeconds;

    public static void Create(Settings s)
    {
        settings = s;
        settings.NormalizePhase6();
        soundPrefs = settings.Sound.ToPrefs();
        musicPrefs = settings.Music.ToPrefs();
        recapPrefs = settings.Recap.ToPrefs();
        beat = new BeatListener(() => musicPrefs, () => music?.Source.IsPlaying == true);
        music = new MusicWatcher(() => musicPrefs, () => beat.Refresh());
        sound = new SoundCenter(() => soundPrefs, () => pet?.IsSleeping == true, () => music.Source.IsPlaying);
        BrainSound = new Hooks(sound);
        BrainMusic = new BrainMusicSignal(music, beat, () => musicPrefs);
    }

    public static void Start(nint hwnd, PetController p, AgentHost a, Action openPanelAction)
    {
        pet = p; agents = a; openPanel = openPanelAction;
        recap = new RecapRecorder(() => recapPrefs, id => a.Store.Session(id)?.Project, () => Now);
        a.Router.HookObserved += (name, payload, at) => recap.NoteHook(name, payload, at);
        a.Store.PermissionNoted += (d, sid) => recap.NotePermission(d, sid);
        hotkeys = new Hotkeys(hwnd, settings, Run, Publish);
        hotkeys.Start();
        music!.ApplyPrefs();
        beat!.Refresh();
        Publish();
    }

    /// <summary>Pet thread, every loop turn.</summary>
    public static void Tick()
    {
        sound?.Tick();
        music?.Tick();
        beat?.Tick();
        recap?.Tick();
        double now = Now;
        if (now >= recapCheckAt) { recapCheckAt = double.PositiveInfinity; RecapPetInteracted(); }
        if (now - lastPublish >= 0.5) Publish();
    }

    public static void OnHotkey(nint id) => hotkeys?.Fire(id);

    public static void Shutdown()
    {
        recap?.SaveNow();
        hotkeys?.Dispose();
        beat?.Dispose();
        music?.Dispose();
        sound?.Dispose();
    }

    /// <summary>Menu text suffix with the action's shortcut ("\tCtrl+Alt+Shift+P"), or "".</summary>
    public static string MenuKey(ShortcutAction a) => hotkeys?.Bindings[a] is { } c ? "\t" + c.Display : "";

    // ---- the panel's setters (posted to the pet thread) ----

    public static void SetSound(SoundPrefs p)
    {
        soundPrefs = p;
        settings.Sound = SoundData.From(p);
        settings.Save();
        Publish();
    }
    public static void SetSound(Func<SoundPrefs, SoundPrefs> change) => SetSound(change(soundPrefs));
    public static void Preview(SoundCategory c) => sound?.Preview(c);

    public static void SetMusic(Func<MusicPrefs, MusicPrefs> change)
    {
        musicPrefs = change(musicPrefs);
        settings.Music = MusicData.From(musicPrefs);
        settings.Save();
        music?.ApplyPrefs();
        beat?.Refresh();
        Publish();
    }

    public static void SetRecap(bool? enabled = null, bool? dailyCard = null)
    {
        if (enabled is { } e) settings.Recap.Enabled = e;
        if (dailyCard is { } d) settings.Recap.DailyCard = d;
        recapPrefs = settings.Recap.ToPrefs();
        settings.Save();
        Publish();
    }
    public static void ResetRecapPrefs() => SetRecap(true, true);
    public static void ClearRecap() { recap?.Clear(); Publish(); }

    public static void ShortcutBegin(ShortcutAction a) => hotkeys?.BeginRecording(a);
    public static void ShortcutEnd() => hotkeys?.EndRecording();
    public static void ShortcutKey(uint vk, uint mods) => hotkeys?.Recorded(vk, mods);
    public static void ShortcutClear(ShortcutAction a) => hotkeys?.Clear(a);
    public static void ShortcutsReset() => hotkeys?.ResetAll();

    // ---- shortcuts: running actions (Mac ShortcutManager.run) ----

    static void Run(ShortcutAction action)
    {
        var store = agents?.Store;
        var ctx = new ShortcutContext
        {
            FirstPermissionId = store?.PendingPermissions.FirstOrDefault()?.Id.ToString(),
            PermissionSessionIds = store?.PendingPermissions.Select(p => p.SessionId).ToList() ?? [],
            QuestionSessionIds = store?.PendingQuestions.Select(q => q.SessionId).ToList() ?? [],
            ChatEnabled = ChatEnabled(),
        };
        var d = ShortcutGate.Decide(action, ctx);
        if (!d.Run) { Console.WriteLine($"\nshortcut {action.RawValue()} ignored: {d.Reason}"); return; }
        Console.WriteLine($"\nshortcut {action.RawValue()}");
        switch (action)
        {
            case ShortcutAction.ToggleVisible:
                pet?.SetVisible(!pet.IsVisible);
                break;
            case ShortcutAction.OpenChat:
                if (pet is { IsVisible: false }) pet.SetVisible(true);   // the chat card follows the pet window
                if (ChatToggle is { } chat) chat();
                else Console.WriteLine("\nshortcut openChat: the chat card comes with phase 4 (not merged into this build)");
                break;
            case ShortcutAction.OpenPanel:
                openPanel?.Invoke();
                break;
            case ShortcutAction.Approve:
            case ShortcutAction.Deny:
                if (store?.PendingPermissions.FirstOrDefault() is { } p)
                {
                    Console.WriteLine($"\nshortcut {action.RawValue()} -> permission {p.Id.ToString()[..8]}");
                    store.Decide(p.Id, action == ShortcutAction.Approve ? PermissionDecision.Allow : PermissionDecision.Deny);
                }
                break;
            case ShortcutAction.OpenTerminal:
                if (ShortcutGate.WaitingSessionId(ctx) is { } sid) store?.JumpToTerminal(sid);
                break;
        }
        Publish();
    }

    // ---- recap card ----

    /// <summary>Poke / pick-up: check the once-a-day card shortly after (so the agent card's own toggle settled first;
    /// the Mac checks right after toggling it).</summary>
    static void NotePetInteracted() => recapCheckAt = Math.Min(recapCheckAt, Now + 0.3);

    static void RecapPetInteracted()
    {
        if (recap == null) return;
        var cal = RecapRecorder.Calendar;
        var now = DateTimeOffset.Now;
        var s = recap.Stats(RecapRange.Today);
        if (RecapCard.IsShown || AgentCard.IsShown || ChatShown()) return;
        if (!RecapCardPolicy.ShouldShow(now, cal, recapPrefs.Enabled, recapPrefs.DailyCard, settings.Recap.LastCardDay, s.Tasks)) return;
        settings.Recap.LastCardDay = RecapCardPolicy.DayKey(now, cal);
        settings.Save();
        Present(s, celebrate: true);
    }

    /// <summary>Tray "Today's Recap": always shows (also when there is nothing yet).</summary>
    public static void ShowRecapFromMenu()
    {
        if (!recapPrefs.Enabled || recap == null) return;
        Present(recap.Stats(RecapRange.Today), celebrate: true);
    }

    static void Present(RecapStats s, bool celebrate)
    {
        if (celebrate && RecapCardPolicy.ReactionClip(s) is { } clip) pet?.PlayReaction(clip);
        PanelHost.Run(() => RecapCard.Present(s));
    }

    // ---- snapshot ----

    static void Publish()
    {
        double now = Now;
        lastPublish = now;
        if (recap != null && (recap.Revision != statsRevision || now - lastStatsAt >= 60))
        {
            statsRevision = recap.Revision; lastStatsAt = now;
            today = recap.Stats(RecapRange.Today);
            week = recap.Stats(RecapRange.Week);
        }
        var combos = ShortcutActions.All.ToDictionary(a => a, a => hotkeys?.Bindings[a]);
        Snapshot = new Phase6Snapshot(soundPrefs, sound?.EngineRunning == true, musicPrefs, music?.StatusText ?? "Off",
            beat?.Status.Text ?? "Off", combos, hotkeys?.Notes.ToDictionary(k => k.Key, k => k.Value) ?? [], hotkeys?.Recording,
            recapPrefs, today, week, recap?.EventCount ?? 0);
    }

    /// <summary>SoundCenter as the brain's sound port, plus the recap card's "pet interacted" hook (poke, pick-up).</summary>
    sealed class Hooks(SoundCenter s) : IBrainSound
    {
        public void Observe(PetEvent e)
        {
            s.Observe(e);
            if (e is PetEvent.Poke or PetEvent.PickedUp) NotePetInteracted();
        }
        public void ClipStarted(string name) => s.ClipStarted(name);
        public void WalkFrame(double stepPhase, bool walking) => s.WalkFrame(stepPhase, walking);
    }
}
