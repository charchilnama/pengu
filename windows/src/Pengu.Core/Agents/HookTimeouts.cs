using System.Globalization;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/HookTimeouts.swift: the one place the hook timeouts live (seconds). Ordering that must hold,
// per request kind:  server gives up < helper gives up < the agent's own hook timeout.
public static class HookTimeouts
{
    public const double ServerPermission = 114;
    public const double HelperPermission = 115;
    /// <summary>Claude + Codex PermissionRequest `timeout`.</summary>
    public const int AgentPermission = 120;

    public const double ServerQuestion = 120;
    public const double HelperQuestion = 125;
    /// <summary>Claude `--ask` PreToolUse `timeout`.</summary>
    public const int AgentQuestion = 130;

    /// <summary>Antigravity PreToolUse with --approve (waits like a permission).</summary>
    public const int AgyApprovalAgent = 125;
    /// <summary>Ordinary events.</summary>
    public const int EventAgent = 10;

    /// <summary>Test-only overrides: PENGU_PERMISSION_TIMEOUT / PENGU_QUESTION_TIMEOUT (seconds, &gt; 0) shorten the server's wait.
    /// `env` reads an environment variable (default: the process environment).</summary>
    public static double Override(string key, double defaultValue, Func<string, string?>? env = null)
    {
        var s = (env ?? Environment.GetEnvironmentVariable)(key);
        if (s != null && double.TryParse(s, NumberStyles.Float, CultureInfo.InvariantCulture, out var v) && v > 0) return v;
        return defaultValue;
    }
}
