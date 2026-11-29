using Pengu.Core;
using Pengu.Platform.Agents;

namespace Pengu.Pet;

/// <summary>
/// Wires the agent side together on the pet thread (Mac: HookServer.shared + AgentEventRouter + SessionStore.shared +
/// PetController.observeAgents): pipe messages are posted to the pet thread and handed to the router; the store's
/// replies go back through the pipe server; attention and steady moods go to the pet; reaction triggers to the brain.
/// </summary>
internal sealed class AgentHost : IHookResponder, IDisposable
{
    public SessionStore Store { get; } = new();
    public AgentEventRouter Router { get; }
    readonly HookPipeServer server;
    readonly PetController pet;
    readonly PenguinBrain brain;
    readonly Func<double> clock;
    double changedAt = -1, lastPrune, cardDirtyAt = -1;
    SessionPhase? lastAttention;
    int attentionSeq;

    public AgentHost(PetBridge bridge, PetController pet, PenguinBrain brain, Func<double> clock)
    {
        this.pet = pet;
        this.brain = brain;
        this.clock = clock;
        Router = new AgentEventRouter(Store);
        Store.Responder = this;
        server = new HookPipeServer(
            m => bridge.Post(() => Router.Handle(new HookMessage(Kind(m.Kind), m.Payload, m.RequestId, m.ReceivedAt))),
            id => bridge.Post(() => Router.RequestAbandoned(id)));
        Router.ReactionPosted += brain.AgentTrigger;
        Store.ReactionPosted += brain.AgentTrigger;
        Store.Attention += pet.AgentAttention;
        Store.Attention += phase => { lastAttention = phase; attentionSeq++; cardDirtyAt = clock(); };
        Store.Changed += () => { changedAt = clock(); if (cardDirtyAt < 0) cardDirtyAt = clock(); };
        Store.JumpToTerminalHandler = host =>
            Console.WriteLine($"\nagents: open terminal ({host.WindowProcess ?? "?"}): {Pengu.Platform.Agents.TerminalJump.Jump(host)}");
        AgentCard.Init(bridge, action => bridge.Post(() => action(Store)));
        Store.Log = s => Console.WriteLine($"\nagents: {s}");
    }

    static HookMessageKind Kind(string k) => k switch
    {
        "permission" => HookMessageKind.Permission,
        "question" => HookMessageKind.Question,
        "statusLine" => HookMessageKind.StatusLine,
        _ => HookMessageKind.Event,
    };

    public void Start()
    {
        server.Start();
        Console.WriteLine($"\nagents: listening on \\\\.\\pipe\\{server.Name}");
    }

    /// <summary>Pet thread, every loop turn: debounced steady mood (Mac: 80 ms) and the 30 s prune.</summary>
    public void Tick()
    {
        double now = clock();
        if (changedAt >= 0 && now - changedAt >= 0.08)
        {
            changedAt = -1;
            pet.RefreshSteadyMood(Store.SteadyMood);
        }
        // The card gets an immutable snapshot (it lives on the WinUI thread), at most every 50 ms.
        if (cardDirtyAt >= 0 && now - cardDirtyAt >= 0.05)
        {
            cardDirtyAt = -1;
            var snap = CardSnapshot.From(Store, lastAttention, attentionSeq);
            PanelHost.Run(() => AgentCard.Update(snap));
        }
        if (now - lastPrune >= SessionStore.PruneInterval.TotalSeconds)
        {
            lastPrune = now;
            Store.Prune();
        }
    }

    // ---- IHookResponder: the store answers held requests through the pipe ----
    public void RespondPermission(Guid id, PermissionDecision decision) => server.RespondPermission(id, decision.RawValue());
    public void RespondQuestion(Guid id, IReadOnlyDictionary<string, string> answers) => server.RespondQuestion(id, answers);
    public void Release(Guid id) => server.Release(id);
    public bool IsWaiting(Guid id) => server.IsWaiting(id);

    public void Dispose() => server.Dispose();
}
