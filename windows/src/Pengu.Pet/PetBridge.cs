using System.Collections.Concurrent;
using Pengu.Core;

namespace Pengu.Pet;

/// <summary>What the panel shows, published by the pet thread (immutable, swapped atomically).</summary>
public sealed record PetSnapshot(bool Visible, bool Sleeping, bool Roaming, PetPrefs Prefs, int SleepMinutes,
                                 bool HideOverFullscreen, bool OpenPanelAtLaunch);

/// <summary>
/// Thread bridge between the settings panel (WinUI thread) and the pet (main thread, own message loop).
/// The panel posts actions; the pet thread runs them between frames and republishes the snapshot.
/// </summary>
public sealed class PetBridge
{
    public const uint WakeMessage = 0x8000 + 2;   // WM_APP + 2: wakes the pet loop to run posted actions
    readonly ConcurrentQueue<Action> queue = new();
    readonly nint petHwnd;
    volatile PetSnapshot snapshot;

    public PetBridge(nint petHwnd, PetSnapshot initial) { this.petHwnd = petHwnd; snapshot = initial; }

    public PetSnapshot Snapshot => snapshot;

    /// <summary>Panel thread: run this on the pet thread soon.</summary>
    public void Post(Action action)
    {
        queue.Enqueue(action);
        NativeShell.PostMessageW(petHwnd, WakeMessage, 0, 0);
    }

    /// <summary>Pet thread: run what the panel posted. Returns true when anything ran.</summary>
    public bool Drain()
    {
        bool any = false;
        while (queue.TryDequeue(out var a))
        {
            any = true;
            try { a(); } catch (Exception e) { Console.Error.WriteLine($"\npanel action failed: {e.Message}"); }
        }
        return any;
    }

    /// <summary>Pet thread: publish the current state for the panel.</summary>
    public void Publish(PetSnapshot s) => snapshot = s;
}
