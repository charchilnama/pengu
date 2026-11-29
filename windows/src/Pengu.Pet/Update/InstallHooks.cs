using Pengu.Platform.Agents;
using Pengu.Platform.Agents.Antigravity;
using Pengu.Platform.Agents.Codex;
using Velopack;

namespace Pengu.Pet;

/// <summary>
/// PHASE 7. Velopack's install / update / uninstall hooks. Main's first line is <c>InstallHooks.Builder(args).Run()</c>
/// (vpk pack checks that Run() is called in the entry point): for a hook run, Velopack calls the callback and then
/// exits the process (the pet never starts). The fast callbacks may not
/// show UI and are killed after 15-30 s, so they only touch files.
/// - First run after install: the panel opens on the Agents page (design 8.4: "first run opens the setup window").
/// - After an update: the hook helper copy in %LOCALAPPDATA%\Pengu\bin is refreshed if agents use it.
/// - Before uninstall: Pengu's hook entries are removed from the agent config files (dated backups, the installers'
///   normal "remove only Pengu's entries" path), the helper copy is deleted when nothing uses it, and launch at login
///   is switched off. Without this, Claude Code would report a missing helper on every hook event.
/// Downloaded updates are never applied automatically at startup (SetAutoApplyOnStartup(false)): only the Updater
/// applies a package, and only after the signed manifest and the file's SHA-256 have been checked.
/// </summary>
internal static class InstallHooks
{
    /// <summary>True when this launch is the first one after install.</summary>
    public static bool FirstRun { get; private set; }

    public static VelopackApp Builder(string[] args) =>
        VelopackApp.Build()
            .SetArgs(args)
            .SetAutoApplyOnStartup(false)
            .OnFirstRun(_ => FirstRun = true)
            .OnAfterUpdateFastCallback(v => Guard("after update", () => RefreshHelperCopy()))
            .OnBeforeUninstallFastCallback(v => Guard("before uninstall", UninstallCleanup));

    static void Guard(string what, Action a)
    {
        AppLog.Start();
        try { a(); AppLog.Write($"install hook ({what}): done"); }
        catch (Exception e) { AppLog.Write($"install hook ({what}) failed: {e.Message}"); }
    }

    /// <summary>Refreshes %LOCALAPPDATA%\Pengu\bin\pengu-hook.exe from this version's bundled helper when a copy exists
    /// and differs. Never writes agent settings. Also called at every launch (Mac: the same on launch).</summary>
    public static bool RefreshHelperCopy()
    {
        bool done = ClaudeHookInstaller.Standard(Program.BundledHelperPath()).RefreshHelperCopyIfInstalled();
        if (done) AppLog.Write("hook helper copy refreshed from this version");
        return done;
    }

    /// <summary>Uninstall: stop a running Pengu from this install, remove Pengu's entries from every agent that has them,
    /// then the helper copy and the login item.</summary>
    internal static void UninstallCleanup()
    {
        StopOtherInstances();
        string helper = Program.BundledHelperPath();
        Disconnect("Claude Code", () =>
        {
            var i = ClaudeHookInstaller.Standard(helper);
            if (i.GetReport().Status == ClaudeHookInstaller.Status.NotConnected) return null;
            return i.Apply(i.MakePreview(ClaudeHookInstaller.Action.Uninstall)).Backup;
        });
        Disconnect("Codex", () =>
        {
            var i = CodexInstaller.Standard(helper);
            if (i.GetReport().Status == ClaudeHookInstaller.Status.NotConnected) return null;
            return i.Apply(i.MakePreview(ClaudeHookInstaller.Action.Uninstall)).Backup;
        });
        Disconnect("Antigravity", () =>
        {
            var i = AntigravityInstaller.Standard(helper);
            if (i.GetReport().Status == ClaudeHookInstaller.Status.NotConnected) return null;
            return i.Apply(i.MakePreview(ClaudeHookInstaller.Action.Uninstall)).Backup;
        });
        try
        {
            var r = ClaudeHookInstaller.Standard(helper).CleanupHelper();
            AppLog.Write($"uninstall: helper copy {r}");
        }
        catch (Exception e) { AppLog.Write($"uninstall: helper copy not removed ({e.Message})"); }
        try { if (LaunchAtLogin.IsEnabled) { LaunchAtLogin.Set(false); AppLog.Write("uninstall: launch at login switched off"); } }
        catch (Exception e) { AppLog.Write($"uninstall: launch at login not changed ({e.Message})"); }
    }

    /// <summary>Found in the first live uninstall (2026-11-29): Velopack's own running-process check missed the running
    /// Pengu ("0 matched directory"), so its files stayed locked and the install folder was left behind. Pengu instances
    /// started from this install's folder are asked to quit (WM_CLOSE to the pet window: the normal shutdown that saves
    /// settings), then stopped if still running after 5 s. Never touches a Pengu started from anywhere else.</summary>
    static void StopOtherInstances()
    {
        string dir = Path.GetFullPath(AppContext.BaseDirectory);
        var mine = System.Diagnostics.Process.GetProcessesByName("Pengu.Pet")
            .Where(p => p.Id != Environment.ProcessId)
            .Where(p =>
            {
                try { return p.MainModule?.FileName is { } f && Path.GetFullPath(f).StartsWith(dir, StringComparison.OrdinalIgnoreCase); }
                catch { return false; }
            })
            .ToList();
        if (mine.Count == 0) return;
        foreach (var p in mine) PostCloseToPetWindows((uint)p.Id);
        var deadline = DateTime.UtcNow.AddSeconds(5);
        foreach (var p in mine)
        {
            int left = (int)Math.Max(0, (deadline - DateTime.UtcNow).TotalMilliseconds);
            if (!p.WaitForExit(left))
            {
                try { p.Kill(); p.WaitForExit(3000); AppLog.Write($"uninstall: running Pengu (pid {p.Id}) stopped"); }
                catch (Exception e) { AppLog.Write($"uninstall: running Pengu (pid {p.Id}) could not be stopped ({e.Message})"); }
            }
            else AppLog.Write($"uninstall: running Pengu (pid {p.Id}) quit");
        }
    }

    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    static extern nint FindWindowExW(nint parent, nint after, string? cls, string? title);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(nint hwnd, out uint pid);
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern bool PostMessageW(nint hwnd, uint msg, nint w, nint l);

    static void PostCloseToPetWindows(uint pid)
    {
        // Program.ClassName: the pet window and the tray window share the class; closing the pet window ends the loop.
        for (nint h = FindWindowExW(0, 0, "PenguPetWindow", null); h != 0; h = FindWindowExW(0, h, "PenguPetWindow", null))
        {
            GetWindowThreadProcessId(h, out uint owner);
            if (owner == pid) PostMessageW(h, 0x0010 /* WM_CLOSE */, 0, 0);
        }
    }

    static void Disconnect(string name, Func<string?> remove)
    {
        try
        {
            string? backup = remove();
            AppLog.Write(backup == null ? $"uninstall: {name} had no Pengu hooks (or nothing to change)" : $"uninstall: {name} hooks removed, backup {backup}");
        }
        catch (Exception e) { AppLog.Write($"uninstall: {name} hooks NOT removed ({e.Message}); remove them by hand"); }
    }
}
