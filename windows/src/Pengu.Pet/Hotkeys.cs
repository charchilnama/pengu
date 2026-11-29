using System.Runtime.InteropServices;
using Pengu.Core.Shortcuts;

namespace Pengu.Pet;

/// <summary>
/// Port of Sources/Pengu/Shortcuts/ShortcutManager.swift for Windows (pet thread): global hotkeys with RegisterHotKey on the
/// pet window (no permission needed; WM_HOTKEY arrives in the pet's message loop). Owns the bindings, re-registers live
/// whenever they change, and records new keys for the panel (all hotkeys are unregistered while recording, so pressing an
/// existing combo records it instead of firing it). Pure rules: Pengu.Core/Shortcuts.
/// </summary>
internal sealed class Hotkeys
{
    const uint ModNoRepeat = 0x4000;
    const int ErrorHotkeyAlreadyRegistered = 1409;
    public const uint WmHotkey = 0x0312;

    [DllImport("user32.dll", SetLastError = true)] static extern bool RegisterHotKey(nint hwnd, int id, uint mods, uint vk);
    [DllImport("user32.dll", SetLastError = true)] static extern bool UnregisterHotKey(nint hwnd, int id);

    readonly nint hwnd;
    readonly Settings settings;
    readonly HashSet<ShortcutAction> registered = [];
    readonly Dictionary<ShortcutAction, string> notes = [];
    readonly Action<ShortcutAction> run;
    readonly Action changed;

    public ShortcutBindings Bindings { get; private set; }
    /// <summary>The action whose key is being recorded in the panel (null = none).</summary>
    public ShortcutAction? Recording { get; private set; }
    public IReadOnlyDictionary<ShortcutAction, string> Notes => notes;

    public Hotkeys(nint hwnd, Settings settings, Action<ShortcutAction> run, Action changed)
    {
        this.hwnd = hwnd; this.settings = settings; this.run = run; this.changed = changed;
        Bindings = ShortcutBindings.Load(settings.Shortcuts);
    }

    public void Start() => Reregister();

    /// <summary>WM_HOTKEY.</summary>
    public void Fire(nint id)
    {
        if (ShortcutActions.FromHotKeyId((uint)id) is { } a) run(a);
    }

    // ---- editing (live) ----

    public ShortcutProblem? Set(ShortcutCombo combo, ShortcutAction action)
    {
        var b = Copy();
        if (b.Assign(combo, action) is { } p) { notes[action] = p.Message; changed(); return p; }
        notes.Remove(action);
        Commit(b);
        return null;
    }

    public void Clear(ShortcutAction action)
    {
        var b = Copy();
        b.Clear(action);
        notes.Remove(action);
        Commit(b);
    }

    public void ResetAll()
    {
        EndRecording();
        settings.Shortcuts.Clear();
        notes.Clear();
        Commit(ShortcutBindings.Defaults());
    }

    ShortcutBindings Copy()
    {
        var d = new Dictionary<string, string>();
        Bindings.Save(d);
        return ShortcutBindings.Load(d);
    }

    void Commit(ShortcutBindings b)
    {
        Bindings = b;
        settings.Shortcuts.Clear();
        b.Save(settings.Shortcuts);
        settings.Save();
        Reregister();
        changed();
    }

    // ---- recording (the panel sends the key presses it sees) ----

    public void BeginRecording(ShortcutAction action)
    {
        Recording = action;
        notes.Remove(action);
        Reregister();
        changed();
    }

    public void EndRecording()
    {
        if (Recording == null) return;
        Recording = null;
        Reregister();
        changed();
    }

    /// <summary>A key press seen by the panel's recorder: Esc cancels, Backspace / Delete clears, a valid combo is saved.</summary>
    public void Recorded(uint vk, uint mods)
    {
        if (Recording is not { } action) return;
        switch (ShortcutRecorder.Classify(vk, mods))
        {
            case RecorderKey.Ignore: return;
            case RecorderKey.Cancel: EndRecording(); return;
            case RecorderKey.Clear: Clear(action); EndRecording(); return;
            default:
                if (Set(new ShortcutCombo(vk, mods), action) == null) EndRecording();   // on a rejection stay recording, note shown
                return;
        }
    }

    // ---- registration ----

    void Reregister()
    {
        foreach (var a in registered) UnregisterHotKey(hwnd, (int)a.HotKeyId());
        registered.Clear();
        if (Recording != null) return;
        foreach (var a in ShortcutActions.All)
        {
            if (Bindings[a] is not { } c) continue;
            if (RegisterHotKey(hwnd, (int)a.HotKeyId(), c.Modifiers | ModNoRepeat, c.Vk))
            {
                registered.Add(a);
                if (notes.TryGetValue(a, out var n) && n == InUse) notes.Remove(a);
            }
            else
            {
                int err = Marshal.GetLastWin32Error();
                Console.WriteLine($"\nshortcuts: register {a.RawValue()} {c.Display} failed ({err})");
                notes[a] = err == ErrorHotkeyAlreadyRegistered ? InUse : $"Could not register this shortcut ({err}).";
            }
        }
    }

    const string InUse = "Another app already uses this combination.";

    public void Dispose()
    {
        foreach (var a in registered) UnregisterHotKey(hwnd, (int)a.HotKeyId());
        registered.Clear();
    }
}
