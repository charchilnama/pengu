using System.Runtime.InteropServices;
using System.Text;

namespace Pengu.Pet;

/// <summary>
/// PHASE 7. The installed Pengu is a windowed exe with no console, so Console output would be lost. When there is no
/// console, stdout and stderr go to %LOCALAPPDATA%\Pengu\logs\pengu.log (Mac: PenguLog, ~/Library/Logs/Pengu). The file
/// is rotated at 1 MB (one old copy, pengu.1.log). Development runs from a terminal keep printing to the console.
/// </summary>
internal static class AppLog
{
    public static string Folder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Pengu", "logs");
    public static string FilePath => Path.Combine(Folder, "pengu.log");
    const long MaxBytes = 1 << 20;

    /// <summary>True when output goes to the log file (no console attached).</summary>
    public static bool ToFile { get; private set; }

    [DllImport("kernel32.dll")] static extern nint GetConsoleWindow();

    public static void Start()
    {
        if (GetConsoleWindow() != 0) return;
        try
        {
            Directory.CreateDirectory(Folder);
            var fi = new FileInfo(FilePath);
            if (fi.Exists && fi.Length > MaxBytes) File.Move(FilePath, Path.Combine(Folder, "pengu.1.log"), overwrite: true);
            var stream = new FileStream(FilePath, FileMode.Append, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete);
            var w = TextWriter.Synchronized(new StreamWriter(stream, new UTF8Encoding(false)) { AutoFlush = true });
            Console.SetOut(w);
            Console.SetError(w);
            ToFile = true;
            w.WriteLine($"\n---- Pengu {AppInfo.VersionLine} started {DateTimeOffset.Now:yyyy-MM-dd HH:mm:ss zzz} ----");
        }
        catch { /* no log: never stop Pengu from starting */ }
    }

    /// <summary>One line with a timestamp (used by the updater and the install hooks).</summary>
    public static void Write(string line)
    {
        try { Console.WriteLine($"\n{DateTimeOffset.Now:HH:mm:ss} {line}"); } catch { }
    }
}
