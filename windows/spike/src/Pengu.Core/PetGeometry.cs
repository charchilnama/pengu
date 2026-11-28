namespace Pengu.Core;

/// <summary>
/// Pure pet-window geometry in DESIGN DIPs (the 200x240 window), origin TOP-LEFT, y down.
/// Mirrors Sources/Pengu/Pet/PetGeometry.swift (which is bottom-left, y up). The body ellipse here was
/// computed by hand from the Swift camera constants (target y 2.09, distance 9.867, elevation 0.45, fov 30):
/// bodyRect = x 54.8..145.2, y(up) 23.8..144.1 in a 240 high window. NOT exported from Swift yet:
/// replace with spec/pet_geometry.json once the golden export exists (see windows/spec-proposal).
/// </summary>
public static class PetGeometry
{
    public const double WindowWidth = 200;
    public const double WindowHeight = 240;

    public const double BodyCx = 100.0;
    public const double BodyCy = 240.0 - 83.95;   // 156.05 (top-left origin)
    public const double BodyRx = 45.16;
    public const double BodyRy = 60.14;

    /// <summary>True when (x, y) in design DIPs (top-left origin) is on the body ellipse.</summary>
    public static bool IsOverBody(double x, double y)
    {
        double dx = (x - BodyCx) / BodyRx;
        double dy = (y - BodyCy) / BodyRy;
        return dx * dx + dy * dy <= 1.0;
    }
}
