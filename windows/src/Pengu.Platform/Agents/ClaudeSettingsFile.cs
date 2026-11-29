// Portions adapted from Coucou (MIT, (c) Louis Raille)
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Pengu.Platform.Agents;

/// <summary>
/// Reads and rewrites a settings file Pengu does not own (%USERPROFILE%\.claude\settings.json). Port of
/// Sources/Pengu/Agents/ClaudeSettingsFile.swift. The rules: never start from an empty object when the file is there but
/// unusable, always take a backup, and only ever write over the exact bytes the user was shown.
/// Windows: key order is kept as in the file (System.Text.Json preserves it), UTF-8 without BOM.
/// </summary>
public static class ClaudeSettingsFile
{
    public sealed class Failure(string message) : Exception(message)
    {
        public static Failure Unreadable(string n) => new($"{n} cannot be read — Pengu has not touched it.");
        public static Failure Invalid(string n) => new($"{n} is not valid JSON — Pengu has not touched it.");
        public static Failure Changed(string n) => new($"{n} changed since the preview. Nothing was written — review it again.");
        public static Failure BackupFailed(string n) => new($"Could not back up {n}. Nothing was written.");
        public static Failure WriteFailed(string n) => new($"Could not write {n}. The original is untouched.");
        public static Failure UnexpectedHooks(string n) => new($"{n}: \"hooks\" has an unexpected type — Pengu has not touched it.");
    }

    /// <summary>The "hooks" object. Absent: a new empty one. Present but not an object: throws (never replaced).</summary>
    public static JsonObject Hooks(JsonObject settings, string name)
    {
        if (!settings.TryGetPropertyValue("hooks", out var v) || v == null) return [];
        return v as JsonObject ?? throw Failure.UnexpectedHooks(name);
    }

    /// <summary>The hook groups of one event. Absent: empty. Present but not a list of objects: throws.</summary>
    public static JsonArray HookGroups(JsonObject hooks, string ev, string name)
    {
        if (!hooks.TryGetPropertyValue(ev, out var v) || v == null) return [];
        if (v is not JsonArray a || a.Any(x => x is not JsonObject)) throw Failure.UnexpectedHooks(name);
        return a;
    }

    /// <summary>The settings object and the bytes it was parsed from. Absent file: empty object and null bytes.
    /// An empty / whitespace-only file is an empty object. Anything else that is not a JSON object throws.</summary>
    public static (JsonObject Object, byte[]? Bytes) Read(string path)
    {
        if (!File.Exists(path)) return ([], null);
        string name = Path.GetFileName(path);
        byte[] bytes;
        try { bytes = File.ReadAllBytes(path); } catch { throw Failure.Unreadable(name); }
        var span = bytes.AsSpan();
        if (span.StartsWith(new byte[] { 0xEF, 0xBB, 0xBF })) span = span[3..];
        if (span.ToArray().All(b => b is 0x20 or 0x09 or 0x0A or 0x0D)) return ([], bytes);
        try
        {
            var node = JsonNode.Parse(span, documentOptions: new JsonDocumentOptions { AllowTrailingCommas = false, CommentHandling = JsonCommentHandling.Disallow });
            return (node as JsonObject ?? throw Failure.Invalid(name), bytes);
        }
        catch (Failure) { throw; }
        catch { throw Failure.Invalid(name); }
    }

    static readonly JsonSerializerOptions Pretty = new() { WriteIndented = true, Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>Pretty, key order kept, slashes not escaped, '\n' line ends, trailing newline, UTF-8 without BOM.</summary>
    public static byte[] Serialize(JsonObject o) =>
        new UTF8Encoding(false).GetBytes(o.ToJsonString(Pretty).Replace("\r\n", "\n") + "\n");

    /// <summary>Replaces the file with <paramref name="data"/> after a dated backup. Refuses when the file no longer holds
    /// <paramref name="original"/> (another tool or the user's editor changed it). Returns the backup path or null.</summary>
    public static string? Write(byte[] data, string path, byte[]? original, Func<DateTime>? now = null)
    {
        string name = Path.GetFileName(path);
        bool exists = File.Exists(path);
        byte[]? current = null;
        if (exists)
        {
            try { current = File.ReadAllBytes(path); } catch { throw Failure.Unreadable(name); }
        }
        bool same = current == null ? original == null : original != null && current.AsSpan().SequenceEqual(original);
        if (!same) throw Failure.Changed(name);

        // A dotfiles setup may make settings.json a symlink: write to the file it points at, so the link survives.
        string target = path;
        try { if (new FileInfo(path).ResolveLinkTarget(true) is FileSystemInfo t) target = t.FullName; } catch { }

        string? backup = null;
        if (exists)
        {
            backup = FreeBackupPath(path, (now ?? (() => DateTime.Now))());
            try { File.Copy(target, backup); } catch { throw Failure.BackupFailed(name); }
        }
        else Directory.CreateDirectory(Path.GetDirectoryName(target)!);

        // Written beside the target and moved over it: a crash or a full disk leaves the original intact.
        string temp = Path.Combine(Path.GetDirectoryName(target)!, $"{Path.GetFileName(target)}.pengu-{Environment.ProcessId}");
        try
        {
            File.WriteAllBytes(temp, data);
            for (int attempt = 0; ; attempt++)
            {
                try { File.Move(temp, target, overwrite: true); break; }
                catch (IOException) when (attempt < 5) { Thread.Sleep(100); }   // the agent may hold the file briefly
            }
        }
        catch
        {
            try { File.Delete(temp); } catch { }
            throw Failure.WriteFailed(name);
        }
        return backup;
    }

    /// <summary>Down to the second, and never an existing name: install then uninstall in one second keeps both backups.</summary>
    static string FreeBackupPath(string path, DateTime now)
    {
        string b = $"{path}.bak-{now:yyyyMMdd-HHmmss}";
        string candidate = b;
        for (int n = 2; File.Exists(candidate); n++) candidate = $"{b}-{n}";
        return candidate;
    }
}
