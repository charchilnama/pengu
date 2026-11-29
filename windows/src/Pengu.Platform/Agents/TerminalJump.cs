using System.Diagnostics;
using System.Runtime.InteropServices;
using Pengu.Core;

namespace Pengu.Platform.Agents;

/// <summary>
/// "Jump to terminal" on Windows (Mac: Agents/TerminalJump.swift, which activates the app / tab by bundle id and tty).
/// The helper records the nearest ancestor process of the agent that owns a visible top-level window; this brings that
/// window to the front (restoring it when minimised). It only works right after the user clicked Pengu's card, because
/// Windows lets the process that received the last input hand the foreground over. Tabs inside Windows Terminal cannot
/// be selected through a public API, so the whole terminal window comes forward.
/// </summary>
public static class TerminalJump
{
    public enum Result { Jumped, NoWindow, Gone, Refused }

    public static Result Jump(SessionHost host)
    {
        if (!host.CanJump) return Result.NoWindow;
        nint hwnd = (nint)host.WindowHandle!.Value;
        // The handle may be stale (the window closed, the number reused): it must still be a window of the same process.
        if (!IsWindow(hwnd)) return Result.Gone;
        GetWindowThreadProcessId(hwnd, out uint pid);
        if (pid != (uint)host.WindowPid!.Value) return Result.Gone;
        if (host.WindowProcess is { Length: > 0 } name)
        {
            try
            {
                using var p = Process.GetProcessById((int)pid);
                if (!string.Equals(p.ProcessName + ".exe", name, StringComparison.OrdinalIgnoreCase)
                    && !string.Equals(p.ProcessName, name, StringComparison.OrdinalIgnoreCase)) return Result.Gone;
            }
            catch { return Result.Gone; }
        }
        if (IsIconic(hwnd)) ShowWindow(hwnd, 9 /* SW_RESTORE */);
        return SetForegroundWindow(hwnd) ? Result.Jumped : Result.Refused;
    }

    [DllImport("user32.dll")] static extern bool IsWindow(nint h);
    [DllImport("user32.dll")] static extern bool IsIconic(nint h);
    [DllImport("user32.dll")] static extern bool ShowWindow(nint h, int cmd);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(nint h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint h, out uint pid);
}
