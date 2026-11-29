using System.Text;
using System.Text.Json.Nodes;

namespace Pengu.Core;

// Port of Sources/Pengu/Chat/ChatLogic.swift: pure chat logic (prompt building, claude CLI arguments, stream-json
// parsing, path quoting, history trimming, dictation text merging). Windows differences are marked "Windows:".
// Tested by tests/Pengu.Tests/ChatTests.cs (port of Tests/ChatTests.swift plus Windows path / argument tests).

/// <summary>Chat settings (Mac: ChatPrefs, `pengu.pref.chatEnabled` / `pengu.pref.dictationEnabled` in UserDefaults;
/// Windows: the "Chat" object in %APPDATA%\Pengu\settings.json). Both default on.</summary>
public sealed class ChatPrefs
{
    public bool ChatEnabled { get; set; } = true;
    public bool DictationEnabled { get; set; } = true;
}

public enum ChatRole { User, Assistant, Error }

public sealed class ChatMessage
{
    public Guid Id { get; }
    public ChatRole Role { get; }
    public string Text { get; set; }
    /// <summary>Paths attached to a user message (shown as chips).</summary>
    public IReadOnlyList<string> Attachments { get; }

    public ChatMessage(ChatRole role, string text, IReadOnlyList<string>? attachments = null, Guid? id = null)
    {
        Id = id ?? Guid.NewGuid();
        Role = role;
        Text = text;
        Attachments = attachments ?? [];
    }
}

/// <summary>One parsed line of `claude -p --output-format stream-json`.</summary>
public abstract record ChatStreamEvent
{
    public sealed record Session(string Id) : ChatStreamEvent;
    public sealed record TextDelta(string Text) : ChatStreamEvent;
    /// <summary>A tool started (claude is reading something).</summary>
    public sealed record ToolStart(string Name) : ChatStreamEvent;
    public sealed record ThinkingStart : ChatStreamEvent;
    /// <summary>Complete assistant text of one message (used when no deltas arrived).</summary>
    public sealed record AssistantText(string Text) : ChatStreamEvent;
    public sealed record Result(string Text, bool IsError, string? SessionId) : ChatStreamEvent;
}

public enum ChatPhase { Sent, Streaming, Finished, Failed }

public static class ChatLogic
{
    public const int MaxMessages = 40;
    public const int MaxPromptCharacters = 8000;
    public const string SystemPrompt = "You are Pengu, a small friendly penguin desktop pet chatting with the user. Keep answers short and warm. You may read files the user attaches by path, but you cannot change anything.";

    // ---- History ----

    /// <summary>Keeps the newest <paramref name="limit"/> messages.</summary>
    public static List<ChatMessage> Trimmed(IReadOnlyList<ChatMessage> messages, int limit = MaxMessages) =>
        messages.Count > limit ? messages.Skip(messages.Count - limit).ToList() : messages.ToList();

    // ---- Paths ----

    const string SafePathChars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+@%:,~\\";

    /// <summary>A path as text for the prompt. Unchanged when it only has safe characters, otherwise in double quotes.
    /// Windows: the Mac uses POSIX single quotes; Windows paths are written in double quotes (a file name can never
    /// contain <c>"</c>), and the backslash is a safe character.</summary>
    public static string QuotePath(string path)
    {
        if (path.Length > 0 && path.All(c => SafePathChars.Contains(c))) return path;
        return "\"" + path + "\"";
    }

    /// <summary>Adds paths to an attachment list: no duplicates, order kept, empty strings ignored.
    /// Windows: paths compare without case (C:\A and c:\a are the same file).</summary>
    public static List<string> Adding(IEnumerable<string> paths, IEnumerable<string> existing)
    {
        var output = existing.ToList();
        foreach (var p in paths)
            if (p.Length > 0 && !output.Contains(p, StringComparer.OrdinalIgnoreCase)) output.Add(p);
        return output;
    }

    /// <summary>The folder that holds <paramref name="path"/>, with Windows rules: both separators, a drive root keeps
    /// its backslash (<c>C:\a.txt</c> -> <c>C:\</c>, never <c>C:</c>, which would mean the current folder of drive C).
    /// Empty when there is no folder part.</summary>
    public static string ParentFolder(string path)
    {
        string p = path.TrimEnd('\\', '/');
        if (p.Length == 0) return "";
        int i = p.LastIndexOfAny(['\\', '/']);
        if (i < 0) return "";
        string parent = p[..i];
        if (parent.Length == 0) return p[..1];                                    // "\a.txt" -> "\"
        if (parent.Length == 2 && parent[1] == ':') return parent + "\\";        // "C:\a.txt" -> "C:\"
        if (parent is "\\" or "//") return "";                                    // "\\server" (no share): no folder
        return parent;
    }

    /// <summary>Directories claude should be allowed to read: the folder itself, or the parent of a file.</summary>
    public static List<string> ReadDirectories(IEnumerable<string> paths, Func<string, bool> isDirectory)
    {
        var output = new List<string>();
        foreach (var p in paths)
        {
            string d = isDirectory(p) ? p : ParentFolder(p);
            if (d.Length > 0 && !output.Contains(d, StringComparer.OrdinalIgnoreCase)) output.Add(d);
        }
        return output;
    }

    /// <summary>The last part of a path (file or folder name), for attachment chips.</summary>
    public static string DisplayName(string path)
    {
        string p = path.TrimEnd('\\', '/');
        int i = p.LastIndexOfAny(['\\', '/']);
        return i < 0 ? path : p[(i + 1)..];   // "C:\" stays "C:\"
    }

    // ---- Prompt and arguments ----

    /// <summary>What is sent to claude: the typed text plus the attached paths as plain text (contents are never read by Pengu).</summary>
    public static string BuildPrompt(string text, IReadOnlyList<string> attachments)
    {
        string t = text.Trim();
        if (t.Length > MaxPromptCharacters) t = t[..MaxPromptCharacters];
        if (attachments.Count == 0) return t;
        string list = string.Join("\n", attachments.Select(a => "- " + QuotePath(a)));
        string head = t.Length == 0 ? "Please look at this:" : t;
        return head + "\n\nAttached paths:\n" + list;
    }

    /// <summary>Arguments for one chat turn. The first turn creates the session id, later turns resume it. Only read-only
    /// tools are allowed; user/project settings (and with them the hooks) are not loaded, so the chat does not show up as
    /// an agent session. The prompt goes after <c>--</c> so a prompt starting with "-" is never taken as a flag.
    /// Windows: pass these with ProcessStartInfo.ArgumentList (each element is quoted for the child's parser).</summary>
    public static List<string> Arguments(string prompt, string sessionId, bool isFirstTurn, IEnumerable<string> addDirs)
    {
        var a = new List<string> { "-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                                   "--setting-sources", "", "--allowedTools", "Read,Glob,Grep",
                                   "--append-system-prompt", SystemPrompt };
        a.AddRange(isFirstTurn ? ["--session-id", sessionId] : ["--resume", sessionId]);
        foreach (var d in addDirs) { a.Add("--add-dir"); a.Add(d); }
        a.Add("--");
        a.Add(prompt);
        return a;
    }

    /// <summary>Where the claude CLI usually lives on Windows, in search order (Mac: cliCandidates). The folders on PATH
    /// and the Claude desktop app's bundled copy are searched by the caller after these (see
    /// <see cref="VersionFoldersNewestFirst"/>). Windows: only real <c>.exe</c> files; an npm <c>claude.cmd</c> shim cannot
    /// be started without cmd.exe, whose quoting rules would mangle the prompt.</summary>
    public static List<string> CliCandidates(string home) =>
    [
        Path.Combine(home, ".local", "bin", "claude.exe"),     // native installer (claude.ai/install.ps1)
        Path.Combine(home, ".claude", "local", "claude.exe"),
        Path.Combine(home, ".bun", "bin", "claude.exe"),
    ];

    /// <summary>Version folder names, newest first ("2.1.330" before "2.1.99"); names that are not versions are dropped.</summary>
    public static List<string> VersionFoldersNewestFirst(IEnumerable<string> names) =>
        names.Select(n => (n, v: Version.TryParse(n, out var v) ? v : null)).Where(x => x.v != null)
             .OrderByDescending(x => x.v).Select(x => x.n).ToList();

    /// <summary>Windows: the child gets the user's environment without the variables a Claude Code session sets for its
    /// own tools (a Pengu started from inside a Claude session must not make the chat look like a nested session or use
    /// that session's connection). Mac: the environment is passed through with PATH replaced.</summary>
    public static bool IsInheritedSessionVariable(string name) =>
        name.Equals("CLAUDECODE", StringComparison.OrdinalIgnoreCase)
        || name.StartsWith("CLAUDE_CODE_", StringComparison.OrdinalIgnoreCase)
        || name.StartsWith("CLAUDE_AGENT_SDK_", StringComparison.OrdinalIgnoreCase)
        || name.Equals("CLAUDE_PID", StringComparison.OrdinalIgnoreCase);

    // ---- Stream parsing ----

    /// <summary>Parses one line of <c>--output-format stream-json</c>; null for lines we do not care about (hooks, status, usage).</summary>
    public static ChatStreamEvent? ParseStreamLine(string line)
    {
        string s = line.Trim();
        if (!s.StartsWith('{')) return null;
        JsonObject? o;
        try { o = JsonNode.Parse(s) as JsonObject; } catch { return null; }
        if (o == null || AgentJson.Str(o["type"]) is not string type) return null;
        switch (type)
        {
            case "system":
                if (AgentJson.Str(o["subtype"]) == "init" && AgentJson.Str(o["session_id"]) is string id) return new ChatStreamEvent.Session(id);
                return null;
            case "stream_event":
                if (o["event"] is not JsonObject e || AgentJson.Str(e["type"]) is not string et) return null;
                if (et == "content_block_delta" && e["delta"] is JsonObject d && AgentJson.Str(d["type"]) == "text_delta"
                    && AgentJson.Str(d["text"]) is string t && t.Length > 0) return new ChatStreamEvent.TextDelta(t);
                if (et == "content_block_start" && e["content_block"] is JsonObject b)
                {
                    if (AgentJson.Str(b["type"]) == "tool_use") return new ChatStreamEvent.ToolStart(AgentJson.Str(b["name"]) ?? "tool");
                    if (AgentJson.Str(b["type"]) == "thinking") return new ChatStreamEvent.ThinkingStart();
                }
                return null;
            case "assistant":
                if (o["message"] is not JsonObject m || m["content"] is not JsonArray c) return null;
                var sb = new StringBuilder();
                foreach (var part in c)
                    if (part is JsonObject po && AgentJson.Str(po["type"]) == "text" && AgentJson.Str(po["text"]) is string pt) sb.Append(pt);
                return sb.Length == 0 ? null : new ChatStreamEvent.AssistantText(sb.ToString());
            case "result":
                bool isError = AgentJson.Bool(o["is_error"]) ?? (AgentJson.Str(o["subtype"]) is string st ? st != "success" : false);
                return new ChatStreamEvent.Result(AgentJson.Str(o["result"]) ?? "", isError, AgentJson.Str(o["session_id"]));
            default:
                return null;
        }
    }

    public const string NotLoggedInMessage = "Claude Code is not logged in. Open Terminal, run `claude`, and sign in, then try again.";

    static bool LooksLikeLogin(string low) =>
        low.Contains("login") || low.Contains("authenticat") || low.Contains("401") || low.Contains("not logged");

    /// <summary>Short plain-English version of a CLI failure (stderr), for the error line in the card.</summary>
    public static string FriendlyError(string stderr, int exitCode)
    {
        string e = stderr.Trim();
        if (LooksLikeLogin(e.ToLowerInvariant())) return NotLoggedInMessage;
        if (e.Length == 0) return $"Claude stopped unexpectedly (exit code {exitCode}).";
        return e.Length > 400 ? e[^400..] : e;
    }

    /// <summary>The error text of a failed <c>result</c> line. Windows addition: claude reports "Not logged in · Please run
    /// /login" on stdout (not stderr) for <c>-p</c>, so the same login check applies here.</summary>
    public static string FriendlyResultError(string resultText)
    {
        string t = resultText.Trim();
        if (t.Length == 0) return "Claude reported an error.";
        return t.ToLowerInvariant().Contains("not logged in") || t.Contains("/login") ? NotLoggedInMessage : t;
    }

    public const string CliMissingMessage = "I can't find the Claude Code command (`claude`). Install Claude Code and sign in once in Terminal, then try again.";

    // ---- Reactions ----

    /// <summary>The existing reaction clip (Brain/Reactions) Pengu plays for each phase of a chat turn.</summary>
    public static string Reaction(ChatPhase phase) => phase switch
    {
        ChatPhase.Sent => "thinking",
        ChatPhase.Streaming => "typing",
        ChatPhase.Finished => "love",
        _ => "surprised",
    };

    // ---- Dictation ----

    /// <summary>The text to show while dictating: what was typed before plus the spoken text so far.</summary>
    public static string MergeDictation(string @base, string spoken)
    {
        string s = spoken.Trim();
        if (s.Length == 0) return @base;
        if (@base.Length == 0 || @base.EndsWith(' ') || @base.EndsWith('\n')) return @base + s;
        return @base + " " + s;
    }
}

/// <summary>Splits a byte stream into UTF-8 lines (a chunk can end mid-line or mid-character).</summary>
public sealed class LineBuffer
{
    readonly List<byte> pending = [];

    public List<string> Feed(ReadOnlySpan<byte> chunk)
    {
        var lines = new List<string>();
        int start = pending.Count;
        foreach (var b in chunk) pending.Add(b);
        int from = 0;
        for (int i = start; i < pending.Count; i++)
        {
            if (pending[i] != 0x0A) continue;
            int end = i;
            if (end > from && pending[end - 1] == 0x0D) end--;   // Windows: tolerate CRLF
            if (end > from) lines.Add(Encoding.UTF8.GetString(pending.GetRange(from, end - from).ToArray()));
            from = i + 1;
        }
        if (from > 0) pending.RemoveRange(0, from);
        return lines;
    }

    /// <summary>The unterminated tail, once; null when nothing is pending.</summary>
    public string? Flush()
    {
        if (pending.Count == 0) return null;
        var s = Encoding.UTF8.GetString(pending.ToArray());
        pending.Clear();
        return s;
    }
}
