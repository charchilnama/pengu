// pengu-hook: agent hook relay for Pengu on Windows. Port of Sources/PenguHook/main.swift (Mac).
// Portions adapted from Coucou (MIT, (c) Louis Raille): the relay's reply-to-hook-output conversion.
//
// Usage: pengu-hook [--ask] [--statusline] [--agent <name>] [--approve] [<EventName>]
//
// Reads the hook JSON on stdin as raw UTF-8 bytes (cap 1 MB), adds `pengu_env`, and sends ONE line to Pengu over the
// named pipe \\.\pipe\pengu-hook-<user SID> (PENGU_PIPE overrides, tests only):
//   {"pengu_kind":"event|permission|question|statusLine","payload":{...}}\n
// Replies (Pengu -> helper), one line, or plain close = "no decision":
//   event/statusLine : {"ok":true}
//   permission       : {"decision":"allow"|"deny"|"always"}
//   question         : {"answers":{"<question>":"<label(s)>"}}
// `--agent antigravity` (agy): event name = payload.hookEventName, else <EventName>; agy needs a JSON decision on
// stdout even when Pengu is away: PreToolUse prints {"decision":"ask"}, other events print {}. With --approve,
// PreToolUse of the gated tools waits for Allow/Deny from the Pengu card.
// The helper NEVER blocks or breaks the agent: on any failure it exits 0 with no output (agy: the neutral reply).
// Output is UTF-8 without BOM.

using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

const int MaxInput = 1_048_576;
const double EventWait = 0.3;
// Must equal HookTimeouts.HelperPermission / HelperQuestion in Pengu.Core (checked by a test).
// Each stays below the agent's own hook timeout (120 / 130) and above the server's (114 / 120).
double permissionWait = WaitSeconds("PENGU_PERMISSION_WAIT", 115);
double questionWait = WaitSeconds("PENGU_QUESTION_WAIT", 125);

string? fallbackOutput = null;   // what a silent exit prints: null = nothing (Claude Code, Codex); agy only
// Must match AntigravityAdapter.GatedTools in Pengu.Core.
string[] AgyGatedTools = ["run_command", "write_to_file", "replace_file_content", "multi_replace_file_content", "edit_file", "write_file"];

try { Run(); } catch { }
QuietExit();
return 0;

void Run()
{
    var args = Environment.GetCommandLineArgs().Skip(1).ToArray();
    bool isAsk = args.Contains("--ask");
    bool isStatus = args.Contains("--statusline");
    bool isApprove = args.Contains("--approve");
    string agentName = AgentName(args);
    bool isAgy = agentName == "antigravity";
    string positionalEvent = PositionalEvent(args);
    if (isAgy) fallbackOutput = AgyFallback(positionalEvent);

    var raw = ReadStdin();
    if (raw == null) return;   // read failure or > 1 MB
    JsonObject payload;
    if (raw.Length == 0)
    {
        if (!isStatus) return;
        payload = new JsonObject();
    }
    else
    {
        try { payload = JsonNode.Parse(raw) as JsonObject ?? throw new FormatException(); }
        catch { return; }
    }

    if (isAsk && Str(payload["tool_name"]) != "AskUserQuestion") return;

    string agyEvent = "", agyTool = "";
    if (isAgy)
    {
        agyEvent = Str(payload["hookEventName"]) ?? positionalEvent;
        if (payload["hookEventName"] == null && agyEvent.Length > 0) payload["hookEventName"] = agyEvent;
        agyTool = Str(payload["toolCall"]?["name"]) ?? "";
        fallbackOutput = AgyFallback(agyEvent);
    }

    string cwd = Str(payload["cwd"]) ?? "";
    if (cwd.Length == 0) cwd = Environment.CurrentDirectory;
    var env = new JsonObject
    {
        ["term_program"] = Environment.GetEnvironmentVariable("TERM_PROGRAM") ?? "",
        ["term_session_id"] = Environment.GetEnvironmentVariable("TERM_SESSION_ID") ?? "",
        ["wt_session"] = Environment.GetEnvironmentVariable("WT_SESSION") ?? "",
        ["cwd"] = cwd,
        ["agent"] = agentName,
        ["platform"] = "windows",
    };
    AddWindowOwner(env);
    payload["pengu_env"] = env;

    string kind;
    if (isStatus) kind = "statusLine";
    else if (isAgy) kind = isApprove && agyEvent == "PreToolUse" && AgyGatedTools.Contains(agyTool) ? "permission" : "event";
    else if (isAsk) kind = "question";
    else if (Str(payload["hook_event_name"]) == "PermissionRequest") kind = "permission";
    else kind = "event";

    var message = new JsonObject { ["pengu_kind"] = kind, ["payload"] = payload };
    var line = Utf8(message);
    if (line.Length > MaxInput) return;

    // Pengu not running: the pipe does not exist. Check first, because Connect(timeout) would keep retrying for the whole
    // timeout instead of failing at once (the Mac socket connect fails immediately), adding a second to every hook.
    // WaitNamedPipe, not File.Exists: opening the path to test it would use up the server's waiting instance.
    string pipeName = PipeName();
    if (!Native.WaitNamedPipeW(@"\\.\pipe\" + pipeName, 1) && Marshal.GetLastWin32Error() == 2 /* ERROR_FILE_NOT_FOUND */) return;
    using var pipe = new NamedPipeClientStream(".", pipeName, PipeDirection.InOut, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
    try { pipe.Connect(1000); } catch { return; }   // Pengu not running: say nothing
    pipe.Write(line);
    pipe.WriteByte((byte)'\n');
    pipe.Flush();

    switch (kind)
    {
        case "permission":
        {
            var reply = ReadReplyLine(pipe, permissionWait);
            string? decision = Str(reply?["decision"]);
            if (decision == null) return;
            if (isAgy)
            {
                if (decision is "allow" or "always") Emit(new JsonObject { ["decision"] = "allow" });
                else if (decision == "deny") Emit(new JsonObject { ["decision"] = "deny", ["reason"] = "Denied from Pengu" });
                return;   // anything else: the fallback {"decision":"ask"}
            }
            switch (decision)
            {
                case "allow":
                    Emit(HookOutput("PermissionRequest", new JsonObject { ["behavior"] = "allow" }));
                    break;
                case "always":
                {
                    var d = new JsonObject { ["behavior"] = "allow" };
                    // Codex rejects updatedPermissions (fails closed), so "always" is a plain allow there.
                    if (agentName != "codex" && payload["permission_suggestions"] is JsonArray s && s.Count > 0)
                        d["updatedPermissions"] = s.DeepClone();
                    Emit(HookOutput("PermissionRequest", d));
                    break;
                }
                case "deny":
                    Emit(HookOutput("PermissionRequest", new JsonObject { ["behavior"] = "deny", ["message"] = "Denied from Pengu" }));
                    break;
            }
            return;
        }
        case "question":
        {
            var reply = ReadReplyLine(pipe, questionWait);
            if (reply?["answers"] is not JsonObject answers) return;
            var questions = payload["tool_input"]?["questions"]?.DeepClone() ?? new JsonArray();
            Emit(new JsonObject
            {
                ["hookSpecificOutput"] = new JsonObject
                {
                    ["hookEventName"] = "PreToolUse",
                    ["permissionDecision"] = "allow",
                    ["updatedInput"] = new JsonObject { ["questions"] = questions, ["answers"] = answers.DeepClone() },
                },
            });
            return;
        }
        default:
            ReadReplyLine(pipe, EventWait);   // brief ack wait; output nothing
            return;
    }
}

static JsonObject HookOutput(string eventName, JsonObject decision) => new()
{
    ["hookSpecificOutput"] = new JsonObject { ["hookEventName"] = eventName, ["decision"] = decision },
};

void Emit(JsonObject obj)
{
    WriteStdout(Utf8(obj));
    WriteStdout("\n"u8.ToArray());
    fallbackOutput = null;
    Environment.Exit(0);
}

void QuietExit()
{
    if (fallbackOutput != null) WriteStdout(Encoding.UTF8.GetBytes(fallbackOutput + "\n"));
    Environment.Exit(0);
}

static void WriteStdout(byte[] bytes)
{
    try { using var o = Console.OpenStandardOutput(); o.Write(bytes); o.Flush(); } catch { }
}

static byte[] Utf8(JsonNode node)
{
    using var ms = new MemoryStream();
    using (var w = new Utf8JsonWriter(ms, new JsonWriterOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping }))
        node.WriteTo(w);
    return ms.ToArray();
}

static string? Str(JsonNode? n)
{
    try { return n is JsonValue v && v.TryGetValue<string>(out var s) ? s : null; } catch { return null; }
}

static byte[]? ReadStdin()
{
    try
    {
        using var input = Console.OpenStandardInput();
        using var ms = new MemoryStream();
        var buf = new byte[65536];
        int n;
        while ((n = input.Read(buf, 0, buf.Length)) > 0)
        {
            ms.Write(buf, 0, n);
            if (ms.Length > MaxInput) return null;
        }
        var bytes = ms.ToArray();
        // Tolerate a UTF-8 BOM (some Windows shells add one).
        return bytes.Length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF ? bytes[3..] : bytes;
    }
    catch { return null; }
}

/// <summary>Reads one newline-terminated line, giving up after `seconds`. null = nothing usable.</summary>
static JsonObject? ReadReplyLine(Stream s, double seconds)
{
    using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(seconds));
    var data = new MemoryStream();
    var buf = new byte[4096];
    try
    {
        while (true)
        {
            int n = s.ReadAsync(buf, 0, buf.Length, cts.Token).GetAwaiter().GetResult();
            if (n == 0) break;
            data.Write(buf, 0, n);
            if (Array.IndexOf(buf, (byte)10, 0, n) >= 0 || data.Length > MaxInput) break;
        }
    }
    catch { return null; }   // timeout or broken pipe
    var bytes = data.ToArray();
    int nl = Array.IndexOf(bytes, (byte)10);
    if (nl >= 0) bytes = bytes[..nl];
    if (bytes.Length == 0) return null;
    try { return JsonNode.Parse(bytes) as JsonObject; } catch { return null; }
}

static string PipeName()
{
    var p = Environment.GetEnvironmentVariable("PENGU_PIPE");
    if (!string.IsNullOrEmpty(p)) return p;
    return "pengu-hook-" + (WindowsIdentity.GetCurrent().User?.Value ?? "user");
}

static double WaitSeconds(string key, double value) =>
    double.TryParse(Environment.GetEnvironmentVariable(key), System.Globalization.NumberStyles.Float,
                    System.Globalization.CultureInfo.InvariantCulture, out var v) && v > 0 ? v : value;

/// <summary>`--agent <name>` tags pengu_env.agent. Default "claude"; odd values fall back to "claude".</summary>
static string AgentName(string[] args)
{
    int i = Array.IndexOf(args, "--agent");
    if (i < 0 || i + 1 >= args.Length) return "claude";
    var v = args[i + 1];
    bool ok = v.Length > 0 && v.Length <= 24 && v.All(c => char.IsLetterOrDigit(c) || c == '-' || c == '_');
    return ok ? v.ToLowerInvariant() : "claude";
}

static string PositionalEvent(string[] args)
{
    for (int i = 0; i < args.Length; i++)
    {
        if (args[i] == "--agent") { i++; continue; }
        if (!args[i].StartsWith("--")) return args[i];
    }
    return "";
}

static string AgyFallback(string ev) => ev == "PreToolUse" ? "{\"decision\":\"ask\"}" : "{}";

/// <summary>Terminal jump on Windows: the nearest ancestor process that owns a visible top-level window
/// (e.g. Windows Terminal, VS Code, the console host). Recorded as pid, process name and window handle.</summary>
static void AddWindowOwner(JsonObject env)
{
    try
    {
        var parents = ParentMap();
        int pid = Environment.ProcessId;
        var chain = new JsonArray();
        for (int depth = 0; depth < 12 && parents.TryGetValue(pid, out var parent); depth++)
        {
            pid = parent.Ppid;
            if (pid <= 4) break;
            chain.Add((JsonNode?)JsonValue.Create(parent.ParentName));   // the JsonNode overload: AOT-safe
            nint hwnd = Native.FindTopWindow((uint)pid);
            if (hwnd != 0)
            {
                env["window_pid"] = pid;
                env["window_process"] = parent.ParentName;
                env["window_handle"] = (long)hwnd;
                break;
            }
        }
        env["parent_chain"] = chain;
    }
    catch { }
}

/// <summary>pid -> (parent pid, parent exe name) from one toolhelp snapshot.</summary>
static Dictionary<int, (int Ppid, string ParentName)> ParentMap()
{
    var ppid = new Dictionary<int, int>();
    var names = new Dictionary<int, string>();
    nint snap = Native.CreateToolhelp32Snapshot(0x2 /* TH32CS_SNAPPROCESS */, 0);
    if (snap == -1) return [];
    try
    {
        var e = new Native.PROCESSENTRY32W { dwSize = (uint)Marshal.SizeOf<Native.PROCESSENTRY32W>() };
        if (Native.Process32FirstW(snap, ref e))
            do { ppid[(int)e.th32ProcessID] = (int)e.th32ParentProcessID; names[(int)e.th32ProcessID] = e.szExeFile; }
            while (Native.Process32NextW(snap, ref e));
    }
    finally { Native.CloseHandle(snap); }
    var map = new Dictionary<int, (int, string)>();
    foreach (var (child, parent) in ppid) map[child] = (parent, names.TryGetValue(parent, out var n) ? n : "");
    return map;
}

static class Native
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct PROCESSENTRY32W
    {
        public uint dwSize, cntUsage, th32ProcessID;
        public nint th32DefaultHeapID;
        public uint th32ModuleID, cntThreads, th32ParentProcessID;
        public int pcPriClassBase;
        public uint dwFlags;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string szExeFile;
    }

    [DllImport("kernel32.dll", SetLastError = true)] public static extern nint CreateToolhelp32Snapshot(uint flags, uint pid);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern bool Process32FirstW(nint snap, ref PROCESSENTRY32W e);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern bool Process32NextW(nint snap, ref PROCESSENTRY32W e);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(nint h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool WaitNamedPipeW(string name, uint timeoutMs);

    delegate bool EnumWindowsProc(nint hwnd, nint lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumWindowsProc cb, nint lParam);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint hwnd, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(nint hwnd);
    [DllImport("user32.dll")] static extern nint GetWindow(nint hwnd, uint cmd);

    /// <summary>First visible, unowned top-level window of a process, or 0.</summary>
    public static nint FindTopWindow(uint pid)
    {
        nint found = 0;
        EnumWindows((h, _) =>
        {
            GetWindowThreadProcessId(h, out uint p);
            if (p == pid && IsWindowVisible(h) && GetWindow(h, 4 /* GW_OWNER */) == 0) { found = h; return false; }
            return true;
        }, 0);
        return found;
    }
}
