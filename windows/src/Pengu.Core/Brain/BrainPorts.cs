namespace Pengu.Core;

// Seams between the penguin brain and the parts that are ported in later phases (sound, effects overlay, music, reaction clips).
// Each has a no-op default so the brain compiles and runs without them.

/// <summary>Swift SoundCenter.shared, as far as the brain calls it.</summary>
public interface IBrainSound
{
    /// <summary>Called first thing in every Handle (SoundCenter.observe).</summary>
    void Observe(PetEvent e);
    /// <summary>A clip started on its own (idle scheduler / policy; SoundCenter.clipStarted).</summary>
    void ClipStarted(string name);
    /// <summary>Called every frame (SoundCenter.walkFrame): footsteps.</summary>
    void WalkFrame(double stepPhase, bool walking);
}

public sealed class NullBrainSound : IBrainSound
{
    public static readonly NullBrainSound Instance = new();
    public void Observe(PetEvent e) { }
    public void ClipStarted(string name) { }
    public void WalkFrame(double stepPhase, bool walking) { }
}

/// <summary>Swift MusicSignal.shared (+ the MusicPrefs / BeatSignal flags, which are phase 6).</summary>
public interface IMusicSignal
{
    bool IsPlaying { get; }
    // PHASE 6: the beat / groove inputs (Swift MusicPrefs.beatEnabled / grooveEnabled, BeatSignal.shared, systemUptime).
    // Default members keep other implementations (tests, NoMusic) compiling: no beat, no groove.
    /// <summary>"Dance to the beat" pref.</summary>
    bool BeatEnabled => false;
    /// <summary>"Groove while walking and resting" pref.</summary>
    bool GrooveEnabled => false;
    /// <summary>A capture delivered analysis since it started (BeatSignal.isLive).</summary>
    bool BeatIsLive => false;
    /// <summary>Latest beat analysis (BeatSignal.snapshot()).</summary>
    Music.BeatState BeatSnapshot() => Music.BeatState.None;
    /// <summary>Now on the analyzer's clock (seconds).</summary>
    double Now => 0;
}

public sealed class NoMusic : IMusicSignal
{
    public static readonly NoMusic Instance = new();
    public bool IsPlaying => false;
}

/// <summary>Swift ReactionCatalog: the reaction clips by name, in menu order.</summary>
public interface IReactionCatalog
{
    ReactionClip? Named(string name);
    IReadOnlyList<ReactionClip> All { get; }
}

/// <summary>The default catalog: no clips (reactions are a no-op until phase 5 supplies them).</summary>
public sealed class EmptyReactionCatalog : IReactionCatalog
{
    public static readonly EmptyReactionCatalog Instance = new();
    public ReactionClip? Named(string name) => null;
    public IReadOnlyList<ReactionClip> All => [];
}

/// <summary>A catalog backed by a list of clips.</summary>
public sealed class ListReactionCatalog(IEnumerable<ReactionClip> clips) : IReactionCatalog
{
    readonly List<ReactionClip> list = [.. clips];
    public IReadOnlyList<ReactionClip> All => list;
    public ReactionClip? Named(string name) => list.FirstOrDefault(c => c.Name == name);
}

/// <summary>
/// Swift EffectsHost + the fall / drag-throw scenes the brain drives (phase: effects overlay). The brain never sees the
/// scene classes, only these calls. All members mirror what PenguinBrain.swift does with <c>effects</c> / <c>effects.scene</c>.
/// </summary>
public interface IBrainEffects
{
    /// <summary>Set by the brain: invoked when a scene ends (the brain clears its fall speed limit).</summary>
    Action? OnSceneEnded { get; set; }
    /// <summary>effects.isActive.</summary>
    bool IsActive { get; }
    /// <summary>effects.scene != nil.</summary>
    bool HasScene { get; }
    /// <summary>effects.scene.live (false when there is no scene).</summary>
    bool SceneIsLive { get; }
    /// <summary>scene.windowFallLimit() (pt/s) of the running scene; null = no limit.</summary>
    double? WindowFallLimit();
    /// <summary>scene.windowLanded(): the scene plays its own landing.</summary>
    void WindowLanded();
    /// <summary>effects.stop().</summary>
    void Stop();
    /// <summary>effects.advance(dt): the running scene's pose, or null when no scene runs.</summary>
    ReactionPose? Advance(double dt);
    /// <summary>effects.finishFrame(renderer:).</summary>
    void FinishFrame(PenguinScene scene);

    // drag / throw scene (Swift DragThrowScene)
    /// <summary>effects.scene is a DragThrowScene.</summary>
    bool HasDragScene { get; }
    /// <summary>dragScene.dizzyActive.</summary>
    bool DragDizzyActive { get; }
    /// <summary>Creates and plays a DragThrowScene in its held phase; false when it could not start.</summary>
    bool StartDrag();
    /// <summary>dragScene.feed(DragInput(m), dt:).</summary>
    void FeedDrag(PetMotion motion, double dt);
    void DragThrown(VectorD velocity);
    void DragBounced(double speed, VectorD normal);
    void DragWallSplat(int side);
    void DragCeilingBonk();
    void DragSettled();
    /// <summary>DragThrowScene.preview(name) != nil ("drag.*" / "throw.*" menu previews).</summary>
    bool HasDragPreview(string name);
    void PlayDragPreview(string name);

    // fall scenes (Swift FallDirector / FallScene / SmallDropScene)
    /// <summary>
    /// FallDirector.pick(height:last:roll:) and, when a scene is picked, plays it live (configureLive(height)).
    /// Returns the scene id (to pass back as <paramref name="lastSceneId"/> next time), or null when none was picked.
    /// </summary>
    string? PlayFall(double height, string? lastSceneId, double roll);
    /// <summary>FallDirector.named(name): plays that scene as a (non-live) preview; false if unknown.</summary>
    bool PlayFallPreview(string name);
    /// <summary>effects.play(SmallDropScene()).</summary>
    void PlaySmallDrop();
}

/// <summary>An effects host that does nothing (no overlay). Note the brain treats a null host the same way.</summary>
public sealed class NullBrainEffects : IBrainEffects
{
    public static readonly NullBrainEffects Instance = new();
    public Action? OnSceneEnded { get; set; }
    public bool IsActive => false;
    public bool HasScene => false;
    public bool SceneIsLive => false;
    public double? WindowFallLimit() => null;
    public void WindowLanded() { }
    public void Stop() { }
    public ReactionPose? Advance(double dt) => null;
    public void FinishFrame(PenguinScene scene) { }
    public bool HasDragScene => false;
    public bool DragDizzyActive => false;
    public bool StartDrag() => false;
    public void FeedDrag(PetMotion motion, double dt) { }
    public void DragThrown(VectorD velocity) { }
    public void DragBounced(double speed, VectorD normal) { }
    public void DragWallSplat(int side) { }
    public void DragCeilingBonk() { }
    public void DragSettled() { }
    public bool HasDragPreview(string name) => false;
    public void PlayDragPreview(string name) { }
    public string? PlayFall(double height, string? lastSceneId, double roll) => null;
    public bool PlayFallPreview(string name) => false;
    public void PlaySmallDrop() { }
}

/// <summary>Port of MusicDanceCycle (Sources/Pengu/Music/MusicLogic.swift): repeats the dance clip with pauses while music plays.</summary>
public sealed class MusicDanceCycle(double danceDuration, Func<double> random)
{
    public enum Action { None, Start, Stop }
    enum Kind { Idle, Waiting, Dancing, Resting }

    public double DanceDuration { get; set; } = danceDuration;
    public double FirstDelay = 0.7;
    public double PauseLower = 2.5, PauseUpper = 6.0;

    Kind kind = Kind.Idle;
    double value;   // seconds left (waiting / resting) or elapsed (dancing)

    public bool IsDancing => kind == Kind.Dancing;

    /// <summary>The fixed clip was started by the brain while the beat dance faded out: continue from "dancing".</summary>
    public void ResumeDancing() { kind = Kind.Dancing; value = 0; }
    /// <summary>Beat dance took over: forget the fixed-dance cycle state.</summary>
    public void ResetIdle() { kind = Kind.Idle; value = 0; }

    void Pause() { kind = Kind.Resting; value = PauseLower + random() * (PauseUpper - PauseLower); }

    public Action Tick(double dt, bool musicOn, bool eligible)
    {
        if (!musicOn)
        {
            bool was = IsDancing;
            kind = Kind.Idle;
            return was ? Action.Stop : Action.None;
        }
        if (!eligible)
        {
            if (IsDancing) { Pause(); return Action.Stop; }
            if (kind == Kind.Waiting) kind = Kind.Idle;
            return Action.None;
        }
        switch (kind)
        {
            case Kind.Idle:
                kind = Kind.Waiting; value = FirstDelay;
                break;
            case Kind.Waiting:
                if (value - dt <= 0) { kind = Kind.Dancing; value = 0; return Action.Start; }
                value -= dt;
                break;
            case Kind.Dancing:
                if (value + dt >= DanceDuration) Pause(); else value += dt;
                break;
            case Kind.Resting:
                if (value - dt <= 0) { kind = Kind.Dancing; value = 0; return Action.Start; }
                value -= dt;
                break;
        }
        return Action.None;
    }
}
