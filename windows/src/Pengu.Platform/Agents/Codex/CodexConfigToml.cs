namespace Pengu.Platform.Agents.Codex;

/// <summary>READ-ONLY helpers for %USERPROFILE%\.codex\config.toml. Pengu never writes this file (the Mac code does not
/// either): hooks are on by default and trust is recorded by Codex itself (/hooks). Line based, no TOML parser.</summary>
public static class CodexConfigToml
{
    static readonly char[] Ws = [' ', '\t', '\r'];

    /// <summary>True when [features] has hooks = false (or the deprecated codex_hooks = false).</summary>
    public static bool HooksDisabled(string text)
    {
        bool inFeatures = false;
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim(Ws);
            if (line.StartsWith('[')) { inFeatures = line.StartsWith("[features]", StringComparison.Ordinal); continue; }
            if (!inFeatures) continue;
            var parts = line.Split('=', 2).Select(p => p.Trim(Ws)).ToArray();
            if (parts.Length != 2 || (parts[0] != "hooks" && parts[0] != "codex_hooks")) continue;
            var value = parts[1].Split('#', 2)[0].Trim(Ws);
            if (value == "false") return true;
        }
        return false;
    }

    /// <summary>Keys of [hooks.state."&lt;key&gt;"] tables that carry a trusted_hash. Presence only.</summary>
    public static HashSet<string> TrustedKeys(string text)
    {
        var keys = new HashSet<string>(StringComparer.Ordinal);
        string? current = null;
        const string open = "[hooks.state.\"";
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim(Ws);
            if (line.StartsWith('['))
            {
                current = null;
                if (line.StartsWith(open, StringComparison.Ordinal) && line.EndsWith("\"]", StringComparison.Ordinal) && line.Length >= open.Length + 2)
                    current = line[open.Length..^2];
            }
            else if (current != null && line.StartsWith("trusted_hash", StringComparison.Ordinal)) keys.Add(current);
        }
        return keys;
    }

    /// <summary>True when config.toml itself defines a hook whose command contains the Pengu helper name. Comments and
    /// [hooks.state...] trust records are ignored.</summary>
    public static bool HasInlinePenguHook(string text)
    {
        foreach (var raw in text.Split('\n'))
        {
            var line = raw.Trim(Ws);
            if (line.StartsWith('#') || line.StartsWith("[hooks.state", StringComparison.Ordinal)) continue;
            var code = line.Split('#', 2)[0];
            if (code.Contains(ClaudeHookInstaller.Marker)) return true;
        }
        return false;
    }
}
