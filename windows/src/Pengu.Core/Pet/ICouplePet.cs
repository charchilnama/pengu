namespace Pengu.Core;

// The surface of the Mac PetController that CoupleDirector steers, so the director can live (and be tested) in Core.
// Lengths are points in the Mac-like space (y up), as in Pengu.Pet's Screens.

/// <summary>A monitor: id (Windows: HMONITOR), whole frame and work area.</summary>
public sealed record CoupleDisplay(nint Id, RectD Frame, RectD VisibleFrame);

/// <summary>Swift PetController.CoupleSnapshot.</summary>
/// <param name="Display">The display the pet is on now.</param>
/// <param name="Home">The display it lives on.</param>
/// <param name="Range">Walk range (window origin x) on the current display.</param>
/// <param name="Ready">Awake, on the floor doing its own thing (or already directed), nothing in the way: a visit may start.
/// (Swift: standing, sitting, hopping, walking, leaping, directed*; false while card open, hidden, suspended, or the brain
/// wants to stay still and the pet is not couple-controlled.)</param>
/// <param name="Interrupted">Dragged / falling / thrown / asleep / hidden / suspended / card open: a running visit must stop.</param>
public sealed record CoupleSnapshot(double X, nint? Display, nint? Home, RangeD Range, double PanelWidth,
                                    bool Ready, bool Interrupted, bool Walking, bool Traveling, bool Flying = false);

/// <summary>One of the two penguins, as the director sees it.</summary>
public interface ICouplePet
{
    /// <summary>This pet's role while it is half of a couple (null = single penguin).</summary>
    CoupleRole? CoupleRole { get; }
    /// <summary>Settings (the director reads them from the primary pet).</summary>
    CoupleSettings CoupleSettings { get; }
    /// <summary>True while the agent / chat card is open (primary only; hammer and chase scenes and "throw him" are skipped).</summary>
    bool CoupleCardOpen { get; }
    /// <summary>Null when the pet has no window / screen.</summary>
    CoupleSnapshot? CoupleSnapshot { get; }
    /// <summary>48 pt/s times the window scale.</summary>
    double CoupleWalkSpeed { get; }
    double CoupleCurrentX { get; }
    /// <summary>The playing clip's window-order request (brain FrontRequest; null when not couple-controlled).</summary>
    bool? CoupleFrontRequest { get; }

    /// <summary>The director takes over (the pet stops where it stands, unless dragged / flying / asleep / traveling / leaping).</summary>
    void CoupleBegin();
    /// <summary>The director lets go: normal behaviour again, position saved.</summary>
    void CoupleEnd();
    /// <summary>Walk to x (clamped to the range). speedFactor 1 = the couple stroll, clamped 0.2...8; bounce adds small hops.</summary>
    void CoupleWalk(double toX, double speedFactor = 1, bool bounce = false);
    void CoupleSit();
    void CoupleStop();
    /// <summary>Plays the first of names that is a known clip: a quiet solo reaction, skipped while busy, asleep or directed.</summary>
    void CoupleReact(IReadOnlyList<string> names);
    /// <summary>Walk off this screen onto <paramref name="dest"/> (locked to it from now on), arriving at x.</summary>
    void CoupleTravel(CoupleDisplay dest, double x);
    /// <summary>She threw this one: a real throw, velocity in design points per second (the pet multiplies by its scale).</summary>
    void CoupleLaunch(double vx, double vy);
    /// <summary>Put this pet's window directly above the other's.</summary>
    void CoupleOrder(ICouplePet above);
    /// <summary>Face right (dir &gt;= 0) or left.</summary>
    void CoupleFace(double dir);
    /// <summary>Play the clip by name now (brain react event).</summary>
    void CouplePlay(string clip);
    /// <summary>Back on its home screen right now.</summary>
    void CoupleSnapHome();
    void WakeUp();
}

/// <summary>What the director needs from the host besides the two pets (NSScreen and ScreenRotator on the Mac).</summary>
public interface ICoupleScreens
{
    CoupleDisplay? Display(nint id);
    /// <summary>Rotation in degrees (0, 90, 180, 270).</summary>
    int Angle(nint id);
    /// <summary>Rotate the display; does nothing when it cannot.</summary>
    void Rotate(nint id, int degrees);
}
