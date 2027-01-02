using System.Numerics;

namespace Pengu.Core;

/// <summary>
/// Port of Sources/Pengu/Pet/PetGeometry.swift: pet window size, camera landmarks and the body hit area.
/// Mac coordinates are bottom-left origin; here everything is in DESIGN DIPs with a TOP-LEFT origin (Windows).
/// The real window is <c>Scale</c> (size setting) x DPI scale bigger.
/// </summary>
public static class PetGeometry
{
    public const float Width = 200, Height = 240;
    /// <summary>The original 140x180 window: the penguin keeps its size; the extra room is for props and particles.</summary>
    public const float ReferenceHeight = 180;

    /// <summary>Projects a model-space point (penguin at rest, root at the origin) to design DIPs, top-left origin.</summary>
    public static Vector2 Project(Vector3 p)
    {
        var c = PenguinCamera.Pet().ViewProj * new Vector4(p, 1);
        float nx = c.X / c.W, ny = c.Y / c.W;
        return new((nx + 1) / 2 * Width, (1 - ny) / 2 * Height);
    }

    /// <summary>Where the feet touch the ground.</summary>
    public static readonly Vector2 FeetPoint = Project(new(0, 0, 0.25f));
    /// <summary>Head centre (between the eyes).</summary>
    public static readonly Vector2 HeadPoint = Project(new(0, 1.75f, 0.6f));
    /// <summary>Top of the head (for cards and bubbles above the pet).</summary>
    public static readonly Vector2 HeadTop = Project(new(0, 2.62f, 0));

    /// <summary>Body hit ellipse bounds (x0, y0, x1, y1) in design DIPs, top-left origin.</summary>
    public static readonly (float X0, float Y0, float X1, float Y1) BodyRect = ComputeBody();

    static (float, float, float, float) ComputeBody()
    {
        float left = Project(new(-1.0f, 1.2f, 0)).X;
        float right = Project(new(1.0f, 1.2f, 0)).X;
        float bottom = Project(new(0, 0.05f, 0.4f)).Y;
        float top = HeadTop.Y;
        return (left, top, right, bottom);
    }

    // ---- Mac convention (bottom-left origin, y up): the golden data and the Swift code use this. ----

    /// <summary>Rect in design points, bottom-left origin (CGRect semantics: min inclusive, max exclusive).</summary>
    public readonly record struct MacRect(float X, float Y, float W, float H)
    {
        public float MinX => X; public float MinY => Y; public float MaxX => X + W; public float MaxY => Y + H;
        public float MidX => X + W / 2; public float MidY => Y + H / 2;
        public bool Contains(float px, float py) => px >= X && px < X + W && py >= Y && py < Y + H;
    }

    /// <summary>Converts between top-left and bottom-left y (the same formula both ways).</summary>
    public static float FlipY(float y) => Height - y;

    /// <summary>PetGeometry.project: model-space point to window points, origin bottom-left, y up (Float math like Swift).</summary>
    public static Vector2 ProjectMac(Vector3 p)
    {
        var c = PenguinCamera.Pet().ViewProj * new Vector4(p, 1);
        float nx = c.X / c.W, ny = c.Y / c.W;
        return new((nx + 1) / 2 * Width, (ny + 1) / 2 * Height);
    }

    public static readonly Vector2 FeetPointMac = ProjectMac(new(0, 0, 0.25f));
    public static readonly Vector2 HeadPointMac = ProjectMac(new(0, 1.75f, 0.6f));
    public static readonly Vector2 HeadTopMac = ProjectMac(new(0, 2.62f, 0));

    /// <summary>PetGeometry.bodyRect (bottom-left origin): the hit area is the ellipse inscribed in it.</summary>
    public static readonly MacRect BodyRectMac = ComputeBodyMac();

    static MacRect ComputeBodyMac()
    {
        float left = ProjectMac(new(-1.0f, 1.2f, 0)).X;
        float right = ProjectMac(new(1.0f, 1.2f, 0)).X;
        float bottom = ProjectMac(new(0, 0.05f, 0.4f)).Y;
        float top = HeadTopMac.Y;
        return new(left, bottom, right - left, top - bottom);
    }

    // ---- Head items ----

    /// <summary>Model-space boxes (x min, x max, y min, y max) that cover each head item, generous on purpose (same table as Swift).</summary>
    public static readonly IReadOnlyDictionary<string, (float, float, float, float)[]> HeadgearBoxes =
        new Dictionary<string, (float, float, float, float)[]>
        {
            ["beanie"] =
            [
                (-1.26f, 1.26f, 1.80f, 2.16f),
                (-1.21f, 1.21f, 2.11f, 2.46f),
                (-1.07f, 1.07f, 2.42f, 2.77f),
                (-0.76f, 0.76f, 2.73f, 3.08f),
                (-0.60f, 0.60f, 3.04f, 3.38f),
                (-0.43f, 0.43f, 3.34f, 3.52f),
            ],
            ["partyhat"] =
            [
                (-0.70f, 0.69f, 2.55f, 2.90f),
                (-0.55f, 0.69f, 2.86f, 3.21f),
                (-0.39f, 0.69f, 3.17f, 3.52f),
                (-0.24f, 0.74f, 3.47f, 3.82f),
                (-0.09f, 0.75f, 3.78f, 4.04f),
            ],
            ["tophat"] =
            [
                (-1.28f, 1.29f, 2.51f, 2.86f),
                (-1.03f, 1.11f, 2.82f, 3.17f),
                (-0.86f, 0.80f, 3.12f, 3.47f),
                (-0.85f, 0.79f, 3.43f, 3.73f),
            ],
            ["headphones"] =
            [
                (-1.46f, -0.69f, 1.23f, 1.58f),
                (0.90f, 1.46f, 1.23f, 1.58f),
                (-1.46f, -0.66f, 1.54f, 1.89f),
                (0.93f, 1.46f, 1.54f, 1.89f),
                (-1.45f, -0.65f, 1.85f, 2.20f),
                (0.90f, 1.45f, 1.85f, 2.20f),
                (-1.28f, -0.72f, 2.16f, 2.51f),
                (0.76f, 1.28f, 2.16f, 2.51f),
                (-1.06f, -0.24f, 2.46f, 2.82f),
                (0.29f, 1.06f, 2.46f, 2.82f),
                (-0.70f, 0.68f, 2.77f, 3.12f),
            ],
            // the hair bow sits low on the top-right of the head (screen right), so two small boxes are enough
            ["hairbow"] =
            [
                (0.30f, 1.55f, 1.95f, 2.30f),
                (0.05f, 1.50f, 2.25f, 2.70f),
                (-0.50f, 1.30f, 2.65f, 3.20f),
            ],
        };

    /// <summary>The hit rects (bottom-left design points) for a head item id; empty for null or an unknown id.</summary>
    public static MacRect[] HeadgearRectsFor(string? id)
    {
        if (id is null || !HeadgearBoxes.TryGetValue(id, out var boxes)) return [];
        return boxes.Select(b =>
        {
            var a = ProjectMac(new(b.Item1, b.Item3, 0));
            var c = ProjectMac(new(b.Item2, b.Item4, 0));
            return new MacRect(MathF.Min(a.X, c.X), MathF.Min(a.Y, c.Y), MathF.Abs(c.X - a.X), MathF.Abs(c.Y - a.Y));
        }).ToArray();
    }

    static volatile MacRect[] headgearRects = [];

    /// <summary>Extra hit areas (design points, bottom-left origin) for the worn head item. Set by <see cref="SetHeadgear"/>.</summary>
    public static IReadOnlyList<MacRect> HeadgearRects => headgearRects;

    /// <summary>Call when the worn head item changes (null = none).</summary>
    public static void SetHeadgear(string? id) => headgearRects = HeadgearRectsFor(id);

    /// <summary>Port of isOverBody: x, y in design points, BOTTOM-LEFT origin; uses the head item set by SetHeadgear.</summary>
    public static bool IsOverBodyMac(float x, float y) => IsOverBodyMac(x, y, headgearRects);

    /// <summary>Same with explicit head item rects (pure; no global state).</summary>
    public static bool IsOverBodyMac(float x, float y, IReadOnlyList<MacRect> extra)
    {
        var r = BodyRectMac;
        float dx = (x - r.MidX) / (r.W / 2), dy = (y - r.MidY) / (r.H / 2);
        if (dx * dx + dy * dy <= 1) return true;
        for (int i = 0; i < extra.Count; i++) if (extra[i].Contains(x, y)) return true;
        return false;
    }

    /// <summary>True when a point in design DIPs (top-left origin) is on the penguin (body ellipse or the worn head item).</summary>
    public static bool IsOverBody(float x, float y) => IsOverBodyMac(x, FlipY(y));

    // ---- Window scale (pet size setting). Everything above is in DESIGN points. ----

    /// <summary>Pet size factor (1 = 100 %). Set by the controller.</summary>
    public static volatile float Scale = 1;

    public static Vector2 WindowSizeAt(float scale) => new(Width * scale, Height * scale);
    public static Vector2 WindowFeetAt(float scale) => FeetPointMac * scale;
    public static Vector2 WindowHeadAt(float scale) => HeadPointMac * scale;
    public static Vector2 WindowHeadTopAt(float scale) => HeadTopMac * scale;
    public static MacRect WindowBodyRectAt(float scale) => new(BodyRectMac.X * scale, BodyRectMac.Y * scale, BodyRectMac.W * scale, BodyRectMac.H * scale);
    /// <summary>Hit test for a point in real window coordinates (bottom-left origin) at the given scale.</summary>
    public static bool IsOverWindowBodyAt(float scale, float x, float y, IReadOnlyList<MacRect>? extra = null) =>
        IsOverBodyMac(x / scale, y / scale, extra ?? headgearRects);

    // Bottom-left (Mac) values at the current Scale, as in Swift.
    public static Vector2 WindowSize => WindowSizeAt(Scale);
    public static Vector2 WindowFeet => WindowFeetAt(Scale);
    public static Vector2 WindowHead => WindowHeadAt(Scale);
    public static Vector2 WindowHeadTop => WindowHeadTopAt(Scale);
    public static MacRect WindowBodyRect => WindowBodyRectAt(Scale);
    public static bool IsOverWindowBody(float x, float y) => IsOverWindowBodyAt(Scale, x, y);
}
