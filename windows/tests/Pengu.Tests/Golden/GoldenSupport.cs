using System.Text.Json;
using Xunit;

namespace Pengu.Tests.Golden;

/// <summary>
/// Access to windows/spec (golden data exported from the Mac by tools/specexport) and the tolerance rule from
/// windows/spec/README.md: |actual - expected| &lt;= abs + rel * |expected|. Never relax a tolerance silently.
/// </summary>
public static class Spec
{
    public static string Dir => Path.Combine(Repo.Root, "windows", "spec");

    static readonly Dictionary<string, JsonDocument> cache = [];
    static readonly object gate = new();

    /// <summary>Parsed golden file, e.g. Spec.Golden("pet_logic.json"). Cached per test run.</summary>
    public static JsonElement Golden(string file) => Load(Path.Combine(Dir, "golden", file));

    /// <summary>windows/spec/params.json.</summary>
    public static JsonElement Params => Load(Path.Combine(Dir, "params.json"));

    static JsonElement Load(string path)
    {
        lock (gate)
        {
            if (!cache.TryGetValue(path, out var doc))
            {
                doc = JsonDocument.Parse(File.ReadAllBytes(path));
                cache[path] = doc;
            }
            return doc.RootElement;
        }
    }

    public static bool IsNear(double actual, double expected, double abs, double rel = 0) =>
        double.IsFinite(actual) && Math.Abs(actual - expected) <= abs + rel * Math.Abs(expected);

    /// <summary>Asserts the tolerance rule with a message naming what was compared.</summary>
    public static void Near(double actual, double expected, double abs, double rel, string what)
    {
        if (!IsNear(actual, expected, abs, rel))
            Assert.Fail($"{what}: expected {expected:R}, got {actual:R} (diff {Math.Abs(actual - expected):E3}, tol abs {abs:E1} rel {rel:E1})");
    }

    public static double[] Doubles(JsonElement arr) => arr.EnumerateArray().Select(e => e.GetDouble()).ToArray();
}

/// <summary>Collects mismatches so a test reports the first few failures with context instead of only the first.</summary>
public sealed class Mismatches
{
    readonly List<string> items = [];
    public int Checked { get; private set; }
    public int Count => items.Count;

    public void Near(double actual, double expected, double abs, double rel, string what)
    {
        Checked++;
        if (!Spec.IsNear(actual, expected, abs, rel))
            items.Add($"{what}: expected {expected:R}, got {actual:R} (diff {Math.Abs(actual - expected):E3})");
    }

    public void Equal<T>(T actual, T expected, string what)
    {
        Checked++;
        if (!EqualityComparer<T>.Default.Equals(actual, expected)) items.Add($"{what}: expected {expected}, got {actual}");
    }

    /// <summary>Fails with the first 15 mismatches and the total, or passes.</summary>
    public void AssertNone(string context)
    {
        if (items.Count > 0)
            Assert.Fail($"{context}: {items.Count} of {Checked} checks failed. First ones:\n  " + string.Join("\n  ", items.Take(15)));
    }
}
