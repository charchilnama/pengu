using System.Text;
using System.Text.Json;

// fake-claude: behaves like `claude -p --output-format stream-json` for the runner tests.
// FAKE_CLAUDE_OUT=<file>: writes {"args":[...],"env":[names of CLAUDE* variables it got]} there first.
// FAKE_CLAUDE_MODE: stream (default) | stderr-fail | crash | hang | not-logged-in.
var outFile = Environment.GetEnvironmentVariable("FAKE_CLAUDE_OUT");
if (!string.IsNullOrEmpty(outFile))
{
    var env = Environment.GetEnvironmentVariables().Keys.Cast<string>().Where(k => k.StartsWith("CLAUDE", StringComparison.OrdinalIgnoreCase)).OrderBy(k => k).ToArray();
    File.WriteAllText(outFile, JsonSerializer.Serialize(new { args = args, env, cwd = Environment.CurrentDirectory, stdinClosed = Console.In.Peek() == -1 }));
}
var stdout = Console.OpenStandardOutput();
void Write(string s) { var b = Encoding.UTF8.GetBytes(s); stdout.Write(b); stdout.Flush(); }
void WriteBytes(byte[] b) { stdout.Write(b); stdout.Flush(); }
string sid = "fake-session";
for (int i = 0; i < args.Length - 1; i++) if (args[i] is "--session-id" or "--resume") sid = args[i + 1];

switch (Environment.GetEnvironmentVariable("FAKE_CLAUDE_MODE") ?? "stream")
{
    case "stderr-fail":
        Console.Error.Write("Error: not logged in");
        return 1;
    case "crash":
        return 3;
    case "hang":
        Write("{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"" + sid + "\"}\n");
        Thread.Sleep(60_000);
        return 0;
    case "not-logged-in":
        Write("{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"" + sid + "\"}\n");
        Write("{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Not logged in · Please run /login\"}]},\"error\":\"authentication_failed\"}\n");
        Write("{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":true,\"result\":\"Not logged in · Please run /login\",\"session_id\":\"" + sid + "\"}\n");
        return 1;
    default:
        Write("{\"type\":\"system\",\"subtype\":\"hook_started\"}\r\n");
        Write("{\"type\":\"system\",\"subtype\":\"init\",\"session_id\":\"" + sid + "\",\"tools\":[]}\n");
        Write("{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_start\",\"index\":0,\"content_block\":{\"type\":\"tool_use\",\"name\":\"Read\"}}}\n");
        // "Héllo" split inside the two-byte é, and a line split across writes.
        var delta = Encoding.UTF8.GetBytes("{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"Héllo \"}}}\n");
        int cut = Array.IndexOf(delta, (byte)0xC3) + 1;
        WriteBytes(delta[..cut]); Thread.Sleep(30); WriteBytes(delta[cut..]);
        Write("{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"from 🐧\"}}}\n");
        Write("{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Héllo from 🐧\"}]}}\n");
        Write("{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Héllo from 🐧\",\"session_id\":\"" + sid + "\"}");   // no final newline
        return 0;
}
