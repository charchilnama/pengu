using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Pengu.Core;

// Port of Sources/Pengu/Agents/DiffEngine.swift (adapted from Coucou, MIT): LCS line diff, hunks with 3 lines of context.

public enum DiffLineKind { Context, Added, Removed }

public sealed record DiffLine(DiffLineKind Kind, string Text,
    /// <summary>1-based; -1 for pure adds.</summary>
    int OrigLine,
    /// <summary>1-based; -1 for pure removes.</summary>
    int NewLine);

public sealed record DiffHunk(int OrigStart, int NewStart, IReadOnlyList<DiffLine> Lines);

public sealed record FileDiff(string Path, int Added, int Removed, IReadOnlyList<DiffHunk> Hunks, bool TooLarge,
    /// <summary>True when produced by DiffEngine.FromNew (Write tool).</summary>
    bool IsNewFile)
{
    /// <summary>Stable identifier assigned by the app when it stores the diff.</summary>
    public int Id { get; init; }

    public string Name => AgentJson.LastPathComponent(Path);

    public const int MaxBytes = 200 * 1024;
    public const int MaxLines = 4000;
}

public static class DiffEngine
{
    // ---- Public API

    public static FileDiff FromEdit(string old, string @new, string path)
    {
        // Size guard
        if (Encoding.UTF8.GetByteCount(old) + Encoding.UTF8.GetByteCount(@new) > FileDiff.MaxBytes)
            return CountFallback(old, @new, path, tooLarge: true);
        var oldLines = SplitLines(old);
        var newLines = SplitLines(@new);
        if (oldLines.Count + newLines.Count > FileDiff.MaxLines)
            return CountFallback(old, @new, path, tooLarge: true);
        // LCS is O(m*n): bail out before quadratic blowup
        if ((long)oldLines.Count * newLines.Count > 1_000_000)
            return CountFallback(old, @new, path, tooLarge: true);
        var flat = BuildDiffLines(oldLines, newLines);
        var hunks = BuildHunks(flat, context: 3);
        int added = flat.Count(l => l.Kind == DiffLineKind.Added);
        int removed = flat.Count(l => l.Kind == DiffLineKind.Removed);
        return new FileDiff(path, added, removed, hunks, false, false);
    }

    public static FileDiff FromNew(string content, string path)
    {
        // Size guard (same limits as FromEdit)
        if (Encoding.UTF8.GetByteCount(content) > FileDiff.MaxBytes)
        {
            int lineCount = content.Split('\n').Length;
            return new FileDiff(path, lineCount, 0, [], true, true);
        }
        var lines = SplitLines(content);
        if (lines.Count > FileDiff.MaxLines)
            return new FileDiff(path, lines.Count, 0, [], true, true);
        var diffLines = lines.Select((text, i) => new DiffLine(DiffLineKind.Added, text, -1, i + 1)).ToList();
        IReadOnlyList<DiffHunk> hunks = diffLines.Count == 0 ? [] : [new DiffHunk(0, 1, diffLines)];
        return new FileDiff(path, diffLines.Count, 0, hunks, false, true);
    }

    // ---- Line splitting

    static List<string> SplitLines(string text)
    {
        // Normalize CRLF -> LF
        var parts = text.Replace("\r\n", "\n").Split('\n').ToList();
        // Drop trailing empty element that results from a trailing newline
        if (parts[^1] == "") parts.RemoveAt(parts.Count - 1);
        return parts;
    }

    // ---- LCS-based diff

    static List<DiffLine> BuildDiffLines(List<string> oldLines, List<string> newLines)
    {
        int m = oldLines.Count, n = newLines.Count;

        // dp[i][j] = LCS length of oldLines[0..<i] and newLines[0..<j]
        var dp = new int[m + 1][];
        for (int k = 0; k <= m; k++) dp[k] = new int[n + 1];
        for (int i = 1; i <= m; i++)
            for (int j = 1; j <= n; j++)
                dp[i][j] = oldLines[i - 1] == newLines[j - 1] ? dp[i - 1][j - 1] + 1 : Math.Max(dp[i - 1][j], dp[i][j - 1]);

        // Backtrack to get matching pairs
        var matches = new List<(int, int)>();   // (oldIdx 0-based, newIdx 0-based)
        int bi = m, bj = n;
        while (bi > 0 && bj > 0)
        {
            if (oldLines[bi - 1] == newLines[bj - 1]) { matches.Add((bi - 1, bj - 1)); bi--; bj--; }
            else if (dp[bi - 1][bj] >= dp[bi][bj - 1]) bi--;
            else bj--;
        }
        matches.Reverse();

        // Build flat diff from LCS pairs
        var result = new List<DiffLine>();
        int prevOld = -1, prevNew = -1;
        foreach (var (oi, ni) in matches)
        {
            for (int k = prevOld + 1; k < oi; k++) result.Add(new DiffLine(DiffLineKind.Removed, oldLines[k], k + 1, -1));
            for (int k = prevNew + 1; k < ni; k++) result.Add(new DiffLine(DiffLineKind.Added, newLines[k], -1, k + 1));
            result.Add(new DiffLine(DiffLineKind.Context, oldLines[oi], oi + 1, ni + 1));
            prevOld = oi;
            prevNew = ni;
        }
        for (int k = prevOld + 1; k < m; k++) result.Add(new DiffLine(DiffLineKind.Removed, oldLines[k], k + 1, -1));
        for (int k = prevNew + 1; k < n; k++) result.Add(new DiffLine(DiffLineKind.Added, newLines[k], -1, k + 1));
        return result;
    }

    // ---- Hunk building

    static List<DiffHunk> BuildHunks(List<DiffLine> lines, int context)
    {
        if (lines.Count == 0) return [];
        var changed = new List<int>();
        for (int i = 0; i < lines.Count; i++) if (lines[i].Kind != DiffLineKind.Context) changed.Add(i);
        if (changed.Count == 0) return [];

        // Expand +-context around each changed line, merging overlapping ranges
        var merged = new List<(int Start, int End)>();
        foreach (var c in changed)
        {
            var r = (Start: Math.Max(0, c - context), End: Math.Min(lines.Count - 1, c + context));
            if (merged.Count > 0 && r.Start <= merged[^1].End + 1)
                merged[^1] = (merged[^1].Start, Math.Max(merged[^1].End, r.End));
            else
                merged.Add(r);
        }

        var hunks = new List<DiffHunk>();
        foreach (var (start, end) in merged)
        {
            var hunkLines = lines.GetRange(start, end - start + 1);
            int origStart = hunkLines.FirstOrDefault(l => l.OrigLine > 0)?.OrigLine ?? 1;
            int newStart = hunkLines.FirstOrDefault(l => l.NewLine > 0)?.NewLine ?? 1;
            hunks.Add(new DiffHunk(origStart, newStart, hunkLines));
        }
        return hunks;
    }

    // ---- Count fallback (tooLarge)

    static FileDiff CountFallback(string old, string @new, string path, bool tooLarge)
    {
        var oldLines = old.Split('\n');
        var newLines = @new.Split('\n');
        var oldSet = new HashSet<string>(oldLines);
        var newSet = new HashSet<string>(newLines);
        int added = newLines.Count(l => l.Length > 0 && !oldSet.Contains(l));
        int removed = oldLines.Count(l => l.Length > 0 && !newSet.Contains(l));
        return new FileDiff(path, added, removed, [], tooLarge, false);
    }

    // ---- toOneLine

    /// <summary>Swift CharacterSet.whitespaces: tab + Unicode Zs (no newlines).</summary>
    static bool IsWs(char c) => c == '\t' || char.GetUnicodeCategory(c) == UnicodeCategory.SpaceSeparator;
    static string TrimWs(string s)
    {
        int a = 0, b = s.Length;
        while (a < b && IsWs(s[a])) a++;
        while (b > a && IsWs(s[b - 1])) b--;
        return s[a..b];
    }

    static readonly Regex OrderedBullet = new(@"^\d+\.\s+", RegexOptions.CultureInvariant);

    /// <summary>Converts a possibly multi-line, markdown-formatted string to a single line of plain text.
    /// Uses only the first non-empty paragraph (stops at blank line, horizontal rule, or table row).
    /// Strips `**`, `__`, backticks, leading `#`, and leading bullet markers.</summary>
    public static string ToOneLine(string text, int maxChars = 200)
    {
        var lines = text.Split('\n');

        // Split into paragraphs. Separators: blank line, HR (3+ repeated -/*/_ chars), table row (starts with |).
        var paragraphs = new List<List<string>>();
        var current = new List<string>();
        foreach (var line in lines)
        {
            var trimmed = TrimWs(line);
            bool isHR = trimmed.Length >= 3 && (trimmed.All(c => c == '-') || trimmed.All(c => c == '*') || trimmed.All(c => c == '_'));
            bool isSep = trimmed.Length == 0 || isHR || trimmed.StartsWith('|');
            if (isSep)
            {
                if (current.Count > 0) { paragraphs.Add(current); current = []; }
            }
            else current.Add(line);
        }
        if (current.Count > 0) paragraphs.Add(current);

        // First paragraph that yields non-empty text after cleaning.
        foreach (var para in paragraphs)
        {
            var s = string.Join("\n", para).Replace("**", "").Replace("__", "").Replace("`", "");
            var processed = new List<string>();
            foreach (var line in s.Split('\n'))
            {
                var l = line.TrimStart('#');
                l = TrimWs(l);
                // Strip leading bullet markers: -, *, bullet, or N. (ordered list)
                if (l.StartsWith("- ", StringComparison.Ordinal) || l.StartsWith("* ", StringComparison.Ordinal) || l.StartsWith("• ", StringComparison.Ordinal))
                    l = l[2..];
                else if (OrderedBullet.Match(l) is { Success: true } m)
                    l = l[m.Length..];
                var t = TrimWs(l);
                if (t.Length > 0) processed.Add(t);
            }
            var joined = string.Join(" ", processed);
            var collapsed = string.Join(" ", SplitWs(joined).Where(x => x.Length > 0));
            if (collapsed.Length > 0) return AgentJson.PrefixChars(collapsed, maxChars, out _);
        }
        return "";
    }

    static List<string> SplitWs(string s)
    {
        var parts = new List<string>();
        var sb = new StringBuilder();
        foreach (var c in s)
        {
            if (IsWs(c)) { parts.Add(sb.ToString()); sb.Clear(); }
            else sb.Append(c);
        }
        parts.Add(sb.ToString());
        return parts;
    }
}

/// <summary>String diff step encoding (Swift String extension): `"&lt;filename&gt;\t&lt;added&gt;:&lt;removed&gt;:&lt;diffId&gt;"`.</summary>
public static class DiffStep
{
    /// <summary>Private-use character used as the diff step marker prefix.</summary>
    public const string Marker = "";

    public static bool IsDiffStep(string s) => s.StartsWith(Marker, StringComparison.Ordinal);

    public static (string Filename, int Added, int Removed, int DiffId)? Parse(string s)
    {
        if (!IsDiffStep(s)) return null;
        var body = s[1..];
        int tab = body.IndexOf('\t');
        if (tab < 0) return null;
        var filename = body[..tab];
        var parts = body[(tab + 1)..].Split(':', 3);
        if (parts.Length != 3) return null;
        const NumberStyles st = NumberStyles.AllowLeadingSign;
        if (!int.TryParse(parts[0], st, CultureInfo.InvariantCulture, out var a)
            || !int.TryParse(parts[1], st, CultureInfo.InvariantCulture, out var r)
            || !int.TryParse(parts[2], st, CultureInfo.InvariantCulture, out var id)) return null;
        return (filename, a, r, id);
    }

    public static string Make(string filename, int added, int removed, int diffId) =>
        $"{Marker}{filename}\t{added}:{removed}:{diffId}";
}
