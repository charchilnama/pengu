using System.Diagnostics;
using System.Text;
using Pengu.Core;

namespace Pengu.Platform.Chat;

/// <summary>
/// Runs one <c>claude -p</c> turn as a child process and reports parsed stream-json events (port of
/// Sources/Pengu/Chat/ClaudeRunner.swift). Uses the user's own Claude Code login; Pengu never sees or stores a key.
/// Windows: arguments go through <see cref="ProcessStartInfo.ArgumentList"/> (each one quoted for the child's
/// command-line parser), stdout is read as raw bytes and split into UTF-8 lines (never the console code page), no
/// console window is created, and Stop kills the whole process tree (there is no SIGTERM).
/// </summary>
public sealed class ClaudeRunner : IChatRunner
{
    readonly object gate = new();
    Process? process;
    bool cancelled;

    public void Cancel()
    {
        Process? p;
        lock (gate) { cancelled = true; p = process; }
        try { if (p != null && !p.HasExited) p.Kill(entireProcessTree: true); } catch { }
    }

    public async Task<ChatOutcome> Run(ClaudeCli cli, IReadOnlyList<string> arguments, Action<ChatStreamEvent> onEvent)
    {
        var psi = new ProcessStartInfo(cli.Executable)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardErrorEncoding = new UTF8Encoding(false),
            WorkingDirectory = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),
        };
        foreach (var a in cli.PrefixArguments) psi.ArgumentList.Add(a);
        foreach (var a in arguments) psi.ArgumentList.Add(a);
        foreach (var name in psi.Environment.Keys.Where(ChatLogic.IsInheritedSessionVariable).ToList()) psi.Environment.Remove(name);

        var p = new Process { StartInfo = psi };
        lock (gate) { cancelled = false; process = p; }
        try
        {
            if (!p.Start()) return ChatOutcome.Failed("Could not start Claude.");
        }
        catch (Exception e)
        {
            lock (gate) process = null;
            return ChatOutcome.Failed("Could not start Claude: " + e.Message);
        }
        using (p)
        {
            try { p.StandardInput.Close(); } catch { }   // Mac: stdin is /dev/null
            var errTask = p.StandardError.ReadToEndAsync();
            var outTask = Task.Run(async () =>
            {
                var buf = new LineBuffer();
                bool sawResult = false;
                var stream = p.StandardOutput.BaseStream;
                var chunk = new byte[16 * 1024];
                void Emit(string line)
                {
                    if (ChatLogic.ParseStreamLine(line) is not ChatStreamEvent ev) return;
                    if (ev is ChatStreamEvent.Result) sawResult = true;
                    onEvent(ev);
                }
                while (true)
                {
                    int n;
                    try { n = await stream.ReadAsync(chunk).ConfigureAwait(false); } catch { break; }
                    if (n <= 0) break;
                    foreach (var line in buf.Feed(chunk.AsSpan(0, n))) Emit(line);
                }
                if (buf.Flush() is string tail) Emit(tail);
                return sawResult;
            });
            bool saw = await outTask.ConfigureAwait(false);
            string stderr = "";
            try { stderr = await errTask.ConfigureAwait(false); } catch { }
            await p.WaitForExitAsync().ConfigureAwait(false);
            int code = p.ExitCode;
            bool wasCancelled;
            lock (gate) { wasCancelled = cancelled; process = null; }
            if (wasCancelled) return ChatOutcome.Cancelled;
            if (code != 0 && !saw) return ChatOutcome.Failed(ChatLogic.FriendlyError(stderr, code));
            return ChatOutcome.Finished;
        }
    }
}

/// <summary>Finds the claude CLI on Windows (Mac: ClaudeRunner.locateCLI). Order: the usual install folders, then the
/// folders on PATH, then the Claude desktop app's own copy (newest version). Only real .exe files are used.</summary>
public static class ClaudeLocator
{
    /// <summary>For tests and diagnostics: set to force a path (or a missing one).</summary>
    public static Func<ClaudeCli?>? Override;

    public static ClaudeCli? Locate()
    {
        if (Override != null) return Override();
        string home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        foreach (var c in ChatLogic.CliCandidates(home))
            if (File.Exists(c)) return new ClaudeCli(c);
        foreach (var dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            try
            {
                string c = Path.Combine(dir.Trim().Trim('"'), "claude.exe");
                if (File.Exists(c)) return new ClaudeCli(c);
            }
            catch { }
        }
        return DesktopAppCopy(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData));
    }

    /// <summary>The Claude desktop app ships Claude Code as
    /// <c>%LOCALAPPDATA%\Claude-Data\claude_&lt;id&gt;\claude-code\&lt;version&gt;\&lt;hash&gt;\claude.exe</c>; the folder
    /// changes when the app updates, so the newest version is taken each time.</summary>
    public static ClaudeCli? DesktopAppCopy(string localAppData)
    {
        try
        {
            string root = Path.Combine(localAppData, "Claude-Data");
            if (!Directory.Exists(root)) return null;
            foreach (var app in Directory.GetDirectories(root, "claude_*"))
            {
                string cc = Path.Combine(app, "claude-code");
                if (!Directory.Exists(cc)) continue;
                var versions = Directory.GetDirectories(cc).Select(Path.GetFileName).OfType<string>().ToList();
                // Newest first, skipping a version folder without an exe (an update in progress).
                foreach (var v in ChatLogic.VersionFoldersNewestFirst(versions))
                {
                    var exe = Directory.GetDirectories(Path.Combine(cc, v))
                        .Select(h => Path.Combine(h, "claude.exe")).Where(File.Exists)
                        .OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault();
                    if (exe != null) return new ClaudeCli(exe);
                }
            }
        }
        catch { }
        return null;
    }
}
