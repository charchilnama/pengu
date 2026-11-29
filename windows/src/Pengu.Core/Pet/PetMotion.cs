namespace Pengu.Core;

// Port of the contract part of Sources/Pengu/Pet/PetTypes.swift: PetMotion, PetEvent, AgentMood and the PetBrain protocol.
// (ActivityLevel, IdleFrequency, FurQuality, PetPrefs, IdleReactionScheduler live in PetTypes.cs.)

/// <summary>What the pet's body is doing this frame. Written by the pet controller, read by the brain.</summary>
public sealed class PetMotion
{
    /// <summary>Travelling along the floor (the window is moving horizontally).</summary>
    public bool Walking;
    /// <summary>+1 = moving / facing screen right, -1 = left. Kept when the walk stops (last facing).</summary>
    public double Direction = 1;
    /// <summary>Horizontal speed in points per second while walking.</summary>
    public double Speed;
    /// <summary>In the air: falling after a drop, or during a hop.</summary>
    public bool Airborne;
    /// <summary>Held by the mouse.</summary>
    public bool Dragging;
    /// <summary>Hop progress 0...1 while hopping, null otherwise.</summary>
    public double? Hop;
    /// <summary>Standing still and looking around (not sleeping).</summary>
    public bool LookingAround;
    /// <summary>Asleep (decided by the controller from idleness).</summary>
    public bool Sleeping;
    /// <summary>Resting awake: sitting down for a while.</summary>
    public bool Sitting;
    /// <summary>Cursor position relative to the penguin's head, in points (y up, as on the Mac).</summary>
    public VectorD CursorOffset = VectorD.Zero;
    /// <summary>Window velocity while thrown (pt/s, y up); zero otherwise.</summary>
    public VectorD FlightVelocity = VectorD.Zero;
    /// <summary>Body spin while thrown (rad/s, positive = clockwise on screen); 0 otherwise.</summary>
    public double Spin;
    /// <summary>Stuck to a wall or the ceiling after a hard hit, before it slides down or falls.</summary>
    public bool Stuck;
    /// <summary>While dragging: the pointer / window velocity (pt/s, y up).</summary>
    public VectorD DragVelocity = VectorD.Zero;
    /// <summary>Height of the panel above the floor position (pt), kept up to date while dragging and flying.</summary>
    public double HeightAboveFloor;
}

/// <summary>How the agents' state looks to the pet.</summary>
public enum AgentMood
{
    /// <summary>A permission or question is waiting for the user.</summary>
    NeedsYou,
    /// <summary>A session finished successfully.</summary>
    Finished,
    /// <summary>A session failed or hit an error.</summary>
    Error,
    /// <summary>At least one session is working.</summary>
    Working,
    /// <summary>Nothing waiting, nothing working.</summary>
    Quiet,
}

/// <summary>One-off things that happen to the pet (Swift enum PetEvent).</summary>
public abstract record PetEvent
{
    private PetEvent() { }

    /// <summary>Single click on the body.</summary>
    public sealed record Poke : PetEvent;
    /// <summary>Picked up by the mouse.</summary>
    public sealed record PickedUp : PetEvent;
    /// <summary>Let go gently (release speed &lt; 225 pt/s); the pet falls. Height = panel height above the floor (pt), Speed = release speed.</summary>
    public sealed record Dropped(double Height = 0, double Speed = 0) : PetEvent;
    /// <summary>Let go fast (&gt;= 225 pt/s): flung. Velocity in pt/s, y up; length &gt;= 1150 = rocket.</summary>
    public sealed record Thrown(VectorD Velocity) : PetEvent;
    /// <summary>Hit the floor or a wall without sticking. Speed into the surface (pt/s, &gt; 60); Normal points into the screen.</summary>
    public sealed record Bounced(double Speed, VectorD Normal) : PetEvent;
    /// <summary>Hard wall hit (&gt;= 325 pt/s): sticks, then slides down. Side: -1 left wall, +1 right wall.</summary>
    public sealed record WallSplat(int Side) : PetEvent;
    /// <summary>Hard ceiling hit (&gt;= 325 pt/s): sticks briefly, then falls.</summary>
    public sealed record CeilingBonk : PetEvent;
    /// <summary>A throw flight ended: the pet is at rest on the floor.</summary>
    public sealed record Settled : PetEvent;
    /// <summary>Landed on the floor; Speed = fall speed in pt/s (hard landing &gt; 400).</summary>
    public sealed record Landed(double Speed) : PetEvent;
    /// <summary>A hop starts (the controller moves the window along the arc).</summary>
    public sealed record HopStart : PetEvent;
    public sealed record FellAsleep : PetEvent;
    public sealed record WokeUp : PetEvent;
    /// <summary>What the AI agents are doing changed.</summary>
    public sealed record Agent(AgentMood Mood) : PetEvent;
    /// <summary>Play a reaction clip by name (e.g. "love"): menu preview, chat.</summary>
    public sealed record React(string Name) : PetEvent;
}

/// <summary>The brain: turns motion + events into the penguin's animation (Swift protocol PetBrain).</summary>
public interface IPetBrain
{
    /// <summary>Every frame, before the penguin is drawn.</summary>
    void Update(PetMotion motion, double dt);
    void Handle(PetEvent e);
    /// <summary>While true the controller keeps the pet still (dizzy, annoyed, a reaction playing).</summary>
    bool WantsToStayStill { get; }
    /// <summary>While non-null the fall clamps the downward speed (pt/s) to this.</summary>
    double? FallSpeedLimit { get; }
}
