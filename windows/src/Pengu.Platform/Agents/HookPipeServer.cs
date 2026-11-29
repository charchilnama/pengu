using System.Collections.Concurrent;
using System.IO.Pipes;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.Json.Nodes;

namespace Pengu.Platform.Agents;

/// <summary>One message from pengu-hook. RequestId is set for held kinds (permission, question).</summary>
public sealed record HookPipeMessage(string Kind, JsonObject Payload, Guid? RequestId, DateTimeOffset ReceivedAt);

/// <summary>
/// Windows transport for the hook protocol (Mac: Agents/HookServer.swift, AF_UNIX socket). Same wire format, one JSON
/// line each way, '\n' terminated:
///   helper -> server : {"pengu_kind":"event|permission|question|statusLine","payload":{...}}
///   server -> helper : event/statusLine {"ok":true}; permission {"decision":"allow|deny|always"};
///                      question {"answers":{...}}; release / timeout: closed with no data ("no decision").
/// Named pipe \\.\pipe\pengu-hook-&lt;user SID&gt; (PENGU_PIPE overrides, tests only), DACL: current user only, network
/// denied. Caps as on the Mac: 32 connections, 1 MB message, 5 s read; held permission 114 s / question 120 s
/// (PENGU_PERMISSION_TIMEOUT / PENGU_QUESTION_TIMEOUT shorten them). A held connection's pending read returning 0
/// means the helper went away (Mac: requestAbandoned).
/// Callbacks run on thread-pool threads: the owner must marshal them to its own thread.
/// </summary>
public sealed class HookPipeServer : IDisposable
{
    public const int MaxMessageBytes = 1_048_576;
    public const int MaxConnections = 32;
    public static readonly TimeSpan ReadTimeout = TimeSpan.FromSeconds(5);

    public static double PermissionTimeout => Override("PENGU_PERMISSION_TIMEOUT", 114);
    public static double QuestionTimeout => Override("PENGU_QUESTION_TIMEOUT", 120);

    static double Override(string key, double value) =>
        double.TryParse(Environment.GetEnvironmentVariable(key), System.Globalization.NumberStyles.Float,
                        System.Globalization.CultureInfo.InvariantCulture, out var v) && v > 0 ? v : value;

    public static string PipeName
    {
        get
        {
            var p = Environment.GetEnvironmentVariable("PENGU_PIPE");
            if (!string.IsNullOrEmpty(p)) return p;
            return "pengu-hook-" + (WindowsIdentity.GetCurrent().User?.Value ?? "user");
        }
    }

    readonly Action<HookPipeMessage> deliver;
    readonly Action<Guid> abandoned;
    readonly CancellationTokenSource stop = new();
    readonly ConcurrentDictionary<Guid, Held> held = new();
    int connections;

    sealed class Held(NamedPipeServerStream stream, CancellationTokenSource cancel)
    {
        public NamedPipeServerStream Stream { get; } = stream;
        public CancellationTokenSource Cancel { get; } = cancel;
    }

    /// <summary>The pipe name this server listens on (fixed at construction: PENGU_PIPE or the per-user default).</summary>
    public string Name { get; }

    public HookPipeServer(Action<HookPipeMessage> deliver, Action<Guid> abandoned, string? name = null)
    {
        this.deliver = deliver;
        this.abandoned = abandoned;
        Name = name ?? PipeName;
    }

    public void Start() => _ = Task.Run(AcceptLoop);

    NamedPipeServerStream Create()
    {
        var sec = new PipeSecurity();
        var me = WindowsIdentity.GetCurrent().User!;
        sec.SetOwner(me);
        sec.AddAccessRule(new PipeAccessRule(me, PipeAccessRights.FullControl, AccessControlType.Allow));
        sec.AddAccessRule(new PipeAccessRule(new SecurityIdentifier(WellKnownSidType.NetworkSid, null), PipeAccessRights.FullControl, AccessControlType.Deny));
        return NamedPipeServerStreamAcl.Create(Name, PipeDirection.InOut, NamedPipeServerStream.MaxAllowedServerInstances,
            PipeTransmissionMode.Byte, PipeOptions.Asynchronous, 0, 0, sec);
    }

    async Task AcceptLoop()
    {
        while (!stop.IsCancellationRequested)
        {
            NamedPipeServerStream s;
            try { s = Create(); }
            catch (Exception e)
            {
                Console.Error.WriteLine($"\nhook pipe: cannot create {Name}: {e.Message}");
                try { await Task.Delay(2000, stop.Token); } catch { return; }
                continue;
            }
            try { await s.WaitForConnectionAsync(stop.Token); }
            catch { s.Dispose(); return; }
            if (Interlocked.Increment(ref connections) > MaxConnections)
            {
                Interlocked.Decrement(ref connections);
                s.Dispose();
                continue;
            }
            _ = Task.Run(() => Handle(s));
        }
    }

    async Task Handle(NamedPipeServerStream s)
    {
        bool keep = false;
        try
        {
            var line = await ReadLine(s);
            if (line == null) return;
            JsonObject obj;
            try { obj = JsonNode.Parse(line) as JsonObject ?? throw new FormatException(); } catch { return; }
            var kind = obj["pengu_kind"] is JsonValue kv && kv.TryGetValue<string>(out var k) ? k : null;
            if (obj["payload"] is not JsonObject payload) return;
            payload = (JsonObject)payload.DeepClone();
            switch (kind)
            {
                case "event":
                case "statusLine":
                    await WriteLine(s, "{\"ok\":true}");
                    deliver(new HookPipeMessage(kind, payload, null, DateTimeOffset.Now));
                    return;
                case "permission":
                case "question":
                {
                    var id = Guid.NewGuid();
                    var cancel = CancellationTokenSource.CreateLinkedTokenSource(stop.Token);
                    held[id] = new Held(s, cancel);
                    keep = true;
                    // Deliver before arming, so the owner knows the id before any abandon fires.
                    deliver(new HookPipeMessage(kind, payload, id, DateTimeOffset.Now));
                    double timeout = kind == "permission" ? PermissionTimeout : QuestionTimeout;
                    _ = WatchHeld(id, s, cancel.Token, TimeSpan.FromSeconds(timeout));
                    return;
                }
                default:
                    return;
            }
        }
        catch { }
        finally
        {
            if (!keep) { try { s.Dispose(); } catch { } Interlocked.Decrement(ref connections); }
        }
    }

    /// <summary>Ends a held request when the helper goes away (read returns 0 / fails) or the timeout passes.</summary>
    async Task WatchHeld(Guid id, NamedPipeServerStream s, CancellationToken ct, TimeSpan timeout)
    {
        var buf = new byte[256];
        var deadline = Task.Delay(timeout, ct);
        while (true)
        {
            var readTask = s.ReadAsync(buf, 0, buf.Length, ct);
            Task done;
            try { done = await Task.WhenAny(readTask, deadline); } catch { return; }
            if (ct.IsCancellationRequested) return;   // replied / released / stopped
            // Stray bytes from the helper: ignore and keep watching (Mac: only EOF or an error means "gone").
            if (done == readTask && readTask.IsCompletedSuccessfully && readTask.Result > 0) continue;
            break;   // EOF / error (helper gone) or timeout
        }
        if (Take(id) is Held h) { Close(h); abandoned(id); }
    }

    Held? Take(Guid id) => held.TryRemove(id, out var h) ? h : null;

    void Close(Held h)
    {
        try { h.Cancel.Cancel(); } catch { }
        try { h.Stream.Dispose(); } catch { }
        Interlocked.Decrement(ref connections);
    }

    public bool IsWaiting(Guid id) => held.ContainsKey(id);

    public void RespondPermission(Guid id, string decision) => Reply(id, $"{{\"decision\":\"{decision}\"}}");

    public void RespondQuestion(Guid id, IReadOnlyDictionary<string, string> answers)
    {
        var a = new JsonObject();
        foreach (var (q, label) in answers) a[q] = label;
        Reply(id, new JsonObject { ["answers"] = a }.ToJsonString());
    }

    /// <summary>Closes the connection with no data: "no decision" (the agent shows its own prompt).</summary>
    public void Release(Guid id) => Reply(id, null);

    /// <summary>Replies exactly once (the entry is removed atomically), then closes. null = close only.</summary>
    void Reply(Guid id, string? line)
    {
        if (Take(id) is not Held h) return;
        try { h.Cancel.Cancel(); } catch { }
        if (line != null)
        {
            try
            {
                var bytes = Encoding.UTF8.GetBytes(line + "\n");
                h.Stream.Write(bytes, 0, bytes.Length);
                h.Stream.Flush();
                h.Stream.WaitForPipeDrain();
            }
            catch { }
        }
        try { h.Stream.Dispose(); } catch { }
        Interlocked.Decrement(ref connections);
    }

    static async Task<byte[]?> ReadLine(Stream s)
    {
        using var cts = new CancellationTokenSource(ReadTimeout);
        var data = new MemoryStream();
        var buf = new byte[8192];
        try
        {
            while (true)
            {
                int n = await s.ReadAsync(buf, 0, buf.Length, cts.Token);
                if (n == 0) break;
                int nl = Array.IndexOf(buf, (byte)10, 0, n);
                data.Write(buf, 0, nl >= 0 ? nl : n);
                if (nl >= 0) return data.ToArray();
                if (data.Length > MaxMessageBytes + 1) return null;
            }
        }
        catch { return null; }   // incl. timeout
        return data.Length == 0 ? null : data.ToArray();
    }

    static async Task WriteLine(Stream s, string line)
    {
        var bytes = Encoding.UTF8.GetBytes(line + "\n");
        await s.WriteAsync(bytes);
        await s.FlushAsync();
        if (s is PipeStream p) { try { p.WaitForPipeDrain(); } catch { } }
    }

    public void Dispose()
    {
        stop.Cancel();
        foreach (var id in held.Keys.ToArray()) if (Take(id) is Held h) Close(h);
    }
}
