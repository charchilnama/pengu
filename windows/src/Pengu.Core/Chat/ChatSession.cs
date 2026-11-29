namespace Pengu.Core;

// Port of Sources/Pengu/Chat/ChatModel.swift without the UI: the chat with Claude for this app session (messages, input,
// attached paths, the running turn). The Mac model is @MainActor; here every public member is called on one UI thread,
// and the runner's events come back to that thread through the `post` callback (FIFO, so events arrive before the end).

public enum ChatOutcomeKind { Finished, Cancelled, CliMissing, Failed }

public sealed record ChatOutcome(ChatOutcomeKind Kind, string? Message = null)
{
    public static readonly ChatOutcome Finished = new(ChatOutcomeKind.Finished);
    public static readonly ChatOutcome Cancelled = new(ChatOutcomeKind.Cancelled);
    public static readonly ChatOutcome CliMissing = new(ChatOutcomeKind.CliMissing);
    public static ChatOutcome Failed(string message) => new(ChatOutcomeKind.Failed, message);
}

/// <summary>Where the claude CLI is: the executable plus arguments that go before the chat arguments (none for a real
/// claude.exe).</summary>
public sealed record ClaudeCli(string Executable, IReadOnlyList<string> PrefixArguments)
{
    public ClaudeCli(string executable) : this(executable, []) { }
}

/// <summary>Runs one <c>claude -p</c> turn (Mac: ClaudeRunner). <see cref="Run"/> may call <c>onEvent</c> on any thread.</summary>
public interface IChatRunner
{
    Task<ChatOutcome> Run(ClaudeCli cli, IReadOnlyList<string> arguments, Action<ChatStreamEvent> onEvent);
    void Cancel();
}

public sealed class ChatSession
{
    readonly Func<IChatRunner> makeRunner;
    readonly Func<ClaudeCli?> locateCli;
    readonly Action<Action> post;
    readonly Func<string, bool> isDirectory;

    List<ChatMessage> messages = [];
    List<string> attachments = [];
    string sessionId = NewSessionId();
    int turns;
    int generation;            // bumps on New chat: events of a cancelled turn must not touch the new session
    IChatRunner? runner;
    ClaudeCli? cli;
    bool typingStarted;
    string? failedResult;

    /// <summary>Something visible changed (messages, attachments, sending state, activity).</summary>
    public event Action? Changed;
    /// <summary>A reaction clip to play (thinking / typing / love / surprised).</summary>
    public event Action<string>? React;
    /// <summary>Diagnostics for the console log (never message text).</summary>
    public Action<string>? Log;

    public ChatSession(Func<IChatRunner> makeRunner, Func<ClaudeCli?> locateCli, Action<Action> post, Func<string, bool> isDirectory)
    {
        this.makeRunner = makeRunner;
        this.locateCli = locateCli;
        this.post = post;
        this.isDirectory = isDirectory;
    }

    static string NewSessionId() => Guid.NewGuid().ToString().ToLowerInvariant();

    public IReadOnlyList<ChatMessage> Messages => messages;
    public IReadOnlyList<string> Attachments => attachments;
    public string Input { get; set; } = "";
    public bool IsSending { get; private set; }
    /// <summary>What Claude is doing right now ("Using Read", "Thinking"), shown while waiting.</summary>
    public string Activity { get; private set; } = "";
    public string SessionId => sessionId;

    public bool CanSend => !IsSending && !(Input.Trim().Length == 0 && attachments.Count == 0);

    public void AddAttachments(IEnumerable<string> paths) { attachments = ChatLogic.Adding(paths, attachments); Changed?.Invoke(); }
    public void RemoveAttachment(string path) { attachments.RemoveAll(p => p == path); Changed?.Invoke(); }

    /// <summary>Starts over: new Claude session, empty list.</summary>
    public void NewChat()
    {
        Cancel();
        generation++;
        messages = [];
        attachments = [];
        Input = "";
        sessionId = NewSessionId();
        turns = 0;
        Changed?.Invoke();
    }

    public void Cancel() => runner?.Cancel();

    public void Send()
    {
        if (!CanSend) return;
        string text = Input;
        var paths = attachments.ToList();
        Input = "";
        attachments = [];
        Append(new ChatMessage(ChatRole.User, text.Trim(), paths));
        string prompt = ChatLogic.BuildPrompt(text, paths);
        var dirs = ChatLogic.ReadDirectories(paths, isDirectory);
        IsSending = true;
        Activity = "Thinking";
        typingStarted = false;
        failedResult = null;
        DoReact(ChatPhase.Sent);
        var reply = new ChatMessage(ChatRole.Assistant, "");
        Append(reply);
        Guid replyId = reply.Id;
        bool first = turns == 0;
        string sid = sessionId;
        int gen = generation;
        var r = makeRunner();
        runner = r;
        var cached = cli;
        Log?.Invoke($"turn started ({(first ? "new session" : "resume")}, {paths.Count} attachment(s), {dirs.Count} read folder(s))");
        Changed?.Invoke();
        Task.Run(async () =>
        {
            ChatOutcome outcome;
            try
            {
                var found = cached ?? locateCli();
                if (found == null) outcome = ChatOutcome.CliMissing;
                else
                {
                    post(() => cli = found);
                    if (cached == null) post(() => Log?.Invoke("claude: " + found.Executable));
                    var args = ChatLogic.Arguments(prompt, sid, first, dirs);
                    outcome = await r.Run(found, args, ev => post(() => Handle(ev, replyId, gen))).ConfigureAwait(false);
                }
            }
            catch (Exception e) { outcome = ChatOutcome.Failed("Could not start Claude: " + e.Message); }
            post(() => Finish(replyId, outcome, gen));
        });
    }

    // ---- stream ----

    void Handle(ChatStreamEvent ev, Guid replyId, int gen)
    {
        if (gen != generation) return;   // a turn cancelled by New chat
        switch (ev)
        {
            case ChatStreamEvent.Session:
                turns = Math.Max(turns, 1);   // the session exists now: later turns resume it
                break;
            case ChatStreamEvent.TextDelta d:
                UpdateReply(replyId, m => m.Text += d.Text);
                Activity = "";
                if (!typingStarted) { typingStarted = true; DoReact(ChatPhase.Streaming); }
                break;
            case ChatStreamEvent.AssistantText a:
                UpdateReply(replyId, m => { if (m.Text.Length == 0) m.Text = a.Text; });   // only when no deltas arrived
                break;
            case ChatStreamEvent.ToolStart t:
                Activity = "Using " + t.Name;
                break;
            case ChatStreamEvent.ThinkingStart:
                Activity = "Thinking";
                break;
            case ChatStreamEvent.Result res:
                if (res.IsError)
                {
                    failedResult = ChatLogic.FriendlyResultError(res.Text);
                    // Windows addition: claude also sends the error text as an assistant message (for example
                    // "Not logged in · Please run /login"); it is not Pengu's reply, so the bubble goes.
                    UpdateReply(replyId, m => { if (m.Text.Trim() == res.Text.Trim()) m.Text = ""; });
                }
                else UpdateReply(replyId, m => { if (m.Text.Length == 0) m.Text = res.Text; });
                break;
        }
        Changed?.Invoke();
    }

    void Finish(Guid replyId, ChatOutcome outcome, int gen)
    {
        IsSending = false;
        Activity = "";
        runner = null;
        string? err = outcome.Kind switch
        {
            ChatOutcomeKind.CliMissing => ChatLogic.CliMissingMessage,
            ChatOutcomeKind.Failed => outcome.Message,
            _ => null,
        } ?? failedResult;
        failedResult = null;
        int idx = messages.FindIndex(m => m.Id == replyId);
        if (idx >= 0 && messages[idx].Text.Length == 0) messages.RemoveAt(idx);   // nothing was said: drop the empty bubble
        Log?.Invoke($"turn ended: {outcome.Kind}{(err != null ? " (error shown)" : "")}");
        if (outcome.Kind == ChatOutcomeKind.Cancelled || gen != generation) { Changed?.Invoke(); return; }
        if (err != null)
        {
            Append(new ChatMessage(ChatRole.Error, err));
            DoReact(ChatPhase.Failed);
        }
        else DoReact(ChatPhase.Finished);
        Changed?.Invoke();
    }

    void Append(ChatMessage m) => messages = ChatLogic.Trimmed([.. messages, m]);

    void UpdateReply(Guid id, Action<ChatMessage> change)
    {
        var m = messages.Find(x => x.Id == id);
        if (m != null) change(m);
    }

    void DoReact(ChatPhase phase) => React?.Invoke(ChatLogic.Reaction(phase));
}
