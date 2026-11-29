// Ports Sources/Pengu/Shortcuts/ShortcutLogic.swift (pure logic, no Win32 calls).
// Windows adaptations: keys are Win32 virtual-key codes, modifiers are RegisterHotKey bits (Alt 1, Ctrl 2, Shift 4, Win 8);
// the stored format is names ("ctrl+alt+shift+p") instead of codes; Win combos, bare F12 and a list of Windows/app combos
// are reserved; a non-function key needs Ctrl or Alt; defaults are Ctrl+Alt+Shift+P / +C only (decision D8);
// ShortcutRecorder.Classify is the pure part of ShortcutManager.handleRecorded.
namespace Pengu.Core.Shortcuts;

/// <summary>Modifier bits in RegisterHotKey format.</summary>
public static class ShortcutMods
{
    public const uint Alt = 0x1;
    public const uint Ctrl = 0x2;
    public const uint Shift = 0x4;
    public const uint Win = 0x8;
    public const uint All = Alt | Ctrl | Shift | Win;
}

public enum ShortcutProblemKind { UnsupportedKey, NeedsModifier, Reserved, Conflict }

/// <summary>Why a combo cannot be used; <see cref="Conflict"/> is set only for the Conflict kind.</summary>
public readonly record struct ShortcutProblem(ShortcutProblemKind Kind, ShortcutAction? Conflict = null)
{
    public static ShortcutProblem UnsupportedKey => new(ShortcutProblemKind.UnsupportedKey);
    public static ShortcutProblem NeedsModifier => new(ShortcutProblemKind.NeedsModifier);
    public static ShortcutProblem Reserved => new(ShortcutProblemKind.Reserved);
    public static ShortcutProblem ConflictWith(ShortcutAction a) => new(ShortcutProblemKind.Conflict, a);

    public string Message => Kind switch
    {
        ShortcutProblemKind.UnsupportedKey => "That key can't be used.",
        ShortcutProblemKind.NeedsModifier => "Hold Ctrl or Alt with the key.",
        ShortcutProblemKind.Reserved => "Windows already uses that combination.",
        _ => $"Already used for \"{Conflict!.Value.Title()}\".",
    };
}

/// <summary>One key combination: a virtual-key code plus RegisterHotKey modifier bits.</summary>
public readonly record struct ShortcutCombo
{
    public uint Vk { get; }
    public uint Modifiers { get; }

    public ShortcutCombo(uint vk, uint modifiers)
    {
        Vk = vk;
        Modifiers = modifiers & ShortcutMods.All;
    }

    /// <summary>"ctrl+alt+shift+p": modifiers in the order ctrl, alt, shift, win, then the key name.</summary>
    public string Encoded
    {
        get
        {
            var parts = new List<string>();
            if ((Modifiers & ShortcutMods.Ctrl) != 0) parts.Add("ctrl");
            if ((Modifiers & ShortcutMods.Alt) != 0) parts.Add("alt");
            if ((Modifiers & ShortcutMods.Shift) != 0) parts.Add("shift");
            if ((Modifiers & ShortcutMods.Win) != 0) parts.Add("win");
            parts.Add(ShortcutKeys.Name(Vk) ?? "?");
            return string.Join('+', parts);
        }
    }

    /// <summary>Null for anything that is not modifiers (each at most once) followed by exactly one known key name.</summary>
    public static ShortcutCombo? Decode(string? s)
    {
        if (string.IsNullOrWhiteSpace(s)) return null;
        var parts = s.Split('+');
        uint mods = 0;
        for (int i = 0; i < parts.Length - 1; i++)
        {
            uint bit = parts[i].Trim().ToLowerInvariant() switch
            {
                "ctrl" => ShortcutMods.Ctrl,
                "alt" => ShortcutMods.Alt,
                "shift" => ShortcutMods.Shift,
                "win" => ShortcutMods.Win,
                _ => 0,
            };
            if (bit == 0 || (mods & bit) != 0) return null;
            mods |= bit;
        }
        var vk = ShortcutKeys.VkForName(parts[^1].Trim().ToLowerInvariant());
        return vk is { } k ? new ShortcutCombo(k, mods) : null;
    }

    /// <summary>"Ctrl+Alt+Shift+Win+P".</summary>
    public string Display
    {
        get
        {
            var s = "";
            if ((Modifiers & ShortcutMods.Ctrl) != 0) s += "Ctrl+";
            if ((Modifiers & ShortcutMods.Alt) != 0) s += "Alt+";
            if ((Modifiers & ShortcutMods.Shift) != 0) s += "Shift+";
            if ((Modifiers & ShortcutMods.Win) != 0) s += "Win+";
            return s + (ShortcutKeys.DisplayName(Vk) ?? "?");
        }
    }

    public bool HasCtrlOrAlt => (Modifiers & (ShortcutMods.Ctrl | ShortcutMods.Alt)) != 0;

    /// <summary>First problem with this combo, or null when it can be used.</summary>
    public ShortcutProblem? Problem
    {
        get
        {
            if (!ShortcutKeys.IsAllowed(Vk)) return ShortcutProblem.UnsupportedKey;
            // Function keys may be used bare; everything else needs Ctrl or Alt (Shift alone just types characters).
            if (!ShortcutKeys.IsFunctionKey(Vk) && !HasCtrlOrAlt) return ShortcutProblem.NeedsModifier;
            if (ShortcutReserved.IsReserved(this)) return ShortcutProblem.Reserved;
            return null;
        }
    }
}

/// <summary>Virtual-key table (names for storage, display names for the UI).</summary>
public static class ShortcutKeys
{
    public const uint Backspace = 0x08, Tab = 0x09, Enter = 0x0D, Esc = 0x1B, Space = 0x20, Left = 0x25, Up = 0x26,
        Right = 0x27, Down = 0x28, Delete = 0x2E, F1 = 0x70, F4 = 0x73, F12 = 0x7B, F24 = 0x87;

    // vk -> (stored name, display name)
    static readonly Dictionary<uint, (string Name, string Display)> Table = Build();
    static readonly Dictionary<string, uint> ByName = Table.ToDictionary(kv => kv.Value.Name, kv => kv.Key);

    static Dictionary<uint, (string Name, string Display)> Build()
    {
        var t = new Dictionary<uint, (string Name, string Display)>();
        for (uint c = 0x41; c <= 0x5A; c++) t[c] = (((char)c).ToString().ToLowerInvariant(), ((char)c).ToString());
        for (uint c = 0x30; c <= 0x39; c++) t[c] = (((char)c).ToString(), ((char)c).ToString());
        for (uint f = 1; f <= 24; f++) t[0x6F + f] = ($"f{f}", $"F{f}");
        t[Enter] = ("enter", "Enter"); t[Tab] = ("tab", "Tab"); t[Space] = ("space", "Space");
        t[Left] = ("left", "Left"); t[Up] = ("up", "Up"); t[Right] = ("right", "Right"); t[Down] = ("down", "Down");
        t[0xBA] = ("semicolon", ";"); t[0xBB] = ("equals", "="); t[0xBC] = ("comma", ","); t[0xBD] = ("minus", "-");
        t[0xBE] = ("period", "."); t[0xBF] = ("slash", "/"); t[0xC0] = ("backquote", "`"); t[0xDB] = ("bracketleft", "[");
        t[0xDC] = ("backslash", "\\"); t[0xDD] = ("bracketright", "]"); t[0xDE] = ("quote", "'");
        t[Esc] = ("esc", "Esc"); t[Backspace] = ("backspace", "Backspace"); t[Delete] = ("delete", "Delete");
        return t;
    }

    /// <summary>Esc, Backspace and Delete are the recorder's cancel / clear keys, so they cannot be shortcuts.</summary>
    static readonly HashSet<uint> Disallowed = [Esc, Backspace, Delete];

    public static string? Name(uint vk) => Table.TryGetValue(vk, out var e) ? e.Name : null;
    public static string? DisplayName(uint vk) => Table.TryGetValue(vk, out var e) ? e.Display : null;
    public static uint? VkForName(string name) => ByName.TryGetValue(name, out var vk) ? vk : null;
    public static bool IsFunctionKey(uint vk) => vk >= F1 && vk <= F24;
    public static bool IsAllowed(uint vk) => Table.ContainsKey(vk) && !Disallowed.Contains(vk);
}

/// <summary>Combos Windows (or every app) already owns. Matched on the exact modifier set, except Win and bare F12.</summary>
public static class ShortcutReserved
{
    const uint A = ShortcutMods.Alt, C = ShortcutMods.Ctrl, S = ShortcutMods.Shift;

    static ShortcutCombo K(char key, uint mods) => new(key, mods);

    static readonly HashSet<ShortcutCombo> List =
    [
        K('C', C), K('V', C), K('X', C), K('Z', C), K('A', C), K('S', C), K('Y', C), K('F', C),
        K('P', C), K('W', C), K('N', C), K('T', C),
        new(ShortcutKeys.Tab, A), new(ShortcutKeys.F4, A), new(ShortcutKeys.Esc, A),
        new(ShortcutKeys.Esc, C), new(ShortcutKeys.Esc, C | S), new(ShortcutKeys.Delete, C | A),
    ];

    public static bool IsReserved(ShortcutCombo combo) =>
        (combo.Modifiers & ShortcutMods.Win) != 0
        || (combo.Vk == ShortcutKeys.F12 && combo.Modifiers == 0)
        || List.Contains(combo);
}

// MARK: Actions

public enum ShortcutAction { ToggleVisible, OpenChat, OpenPanel, Approve, Deny, OpenTerminal }

public static class ShortcutActions
{
    public static readonly IReadOnlyList<ShortcutAction> All = Enum.GetValues<ShortcutAction>();

    /// <summary>The Swift raw value ("toggleVisible"), used as the stored key.</summary>
    public static string RawValue(this ShortcutAction a) => char.ToLowerInvariant(a.ToString()[0]) + a.ToString()[1..];

    public static string Title(this ShortcutAction a) => a switch
    {
        ShortcutAction.ToggleVisible => "Show / hide Pengu",
        ShortcutAction.OpenChat => "Chat with Pengu",
        ShortcutAction.OpenPanel => "Open the Pengu panel",
        ShortcutAction.Approve => "Approve the waiting permission",
        ShortcutAction.Deny => "Deny the waiting permission",
        _ => "Open terminal for the waiting session",
    };

    /// <summary>Ctrl+Alt+Shift+P / +C only; every other action stays unset until the user records a key.</summary>
    public static ShortcutCombo? DefaultCombo(this ShortcutAction a) => a switch
    {
        ShortcutAction.ToggleVisible => new ShortcutCombo('P', ShortcutMods.Ctrl | ShortcutMods.Alt | ShortcutMods.Shift),
        ShortcutAction.OpenChat => new ShortcutCombo('C', ShortcutMods.Ctrl | ShortcutMods.Alt | ShortcutMods.Shift),
        _ => null,
    };

    /// <summary>Stable RegisterHotKey id (1...6).</summary>
    public static uint HotKeyId(this ShortcutAction a) => (uint)a + 1;

    public static ShortcutAction? FromHotKeyId(uint id) =>
        id >= 1 && id <= All.Count ? (ShortcutAction)(id - 1) : null;
}

// MARK: Bindings

/// <summary>The assignment of combos to actions. No two actions share a combo; every stored combo passes validation.</summary>
public sealed class ShortcutBindings : IEquatable<ShortcutBindings>
{
    public const string NoneMarker = "none";

    readonly Dictionary<ShortcutAction, ShortcutCombo> combos = new();

    public static ShortcutBindings Defaults()
    {
        var b = new ShortcutBindings();
        foreach (var a in ShortcutActions.All) if (a.DefaultCombo() is { } c) b.combos[a] = c;
        return b;
    }

    public ShortcutCombo? this[ShortcutAction a] => combos.TryGetValue(a, out var c) ? c : null;

    /// <summary>The action that already holds <paramref name="combo"/> (other than <paramref name="action"/>).</summary>
    public ShortcutAction? Conflict(ShortcutCombo combo, ShortcutAction action)
    {
        foreach (var a in ShortcutActions.All)
            if (a != action && combos.TryGetValue(a, out var c) && c == combo) return a;
        return null;
    }

    /// <summary>First reason <paramref name="combo"/> cannot be given to <paramref name="action"/> (validity first, then a duplicate).</summary>
    public ShortcutProblem? ProblemFor(ShortcutCombo combo, ShortcutAction action)
    {
        if (combo.Problem is { } p) return p;
        if (Conflict(combo, action) is { } other) return ShortcutProblem.ConflictWith(other);
        return null;
    }

    /// <summary>Assigns; returns the problem (and changes nothing) when the combo is not usable.</summary>
    public ShortcutProblem? Assign(ShortcutCombo combo, ShortcutAction action)
    {
        if (ProblemFor(combo, action) is { } p) return p;
        combos[action] = combo;
        return null;
    }

    public void Clear(ShortcutAction action) => combos.Remove(action);

    public void Reset()
    {
        combos.Clear();
        foreach (var kv in Defaults().combos) combos[kv.Key] = kv.Value;
    }

    /// <summary>Writes every action under its raw value: the encoded combo, or "none".</summary>
    public void Save(IDictionary<string, string> store)
    {
        foreach (var a in ShortcutActions.All)
            store[a.RawValue()] = combos.TryGetValue(a, out var c) ? c.Encoded : NoneMarker;
    }

    /// <summary>Absent = default, "none" = unset; a damaged, invalid or duplicate entry is unset (never a clashing default).</summary>
    public static ShortcutBindings Load(IReadOnlyDictionary<string, string>? store)
    {
        var b = new ShortcutBindings();
        foreach (var a in ShortcutActions.All)
        {
            ShortcutCombo? combo;
            if (store is null || !store.TryGetValue(a.RawValue(), out var s)) combo = a.DefaultCombo();
            else if (s == NoneMarker) combo = null;
            else combo = ShortcutCombo.Decode(s);
            if (combo is { } c) b.Assign(c, a);
        }
        return b;
    }

    public bool Equals(ShortcutBindings? o) =>
        o is not null && ShortcutActions.All.All(a => this[a] == o[a]);
    public override bool Equals(object? o) => Equals(o as ShortcutBindings);
    public override int GetHashCode() => ShortcutActions.All.Aggregate(0, (h, a) => HashCode.Combine(h, this[a]));
}

// MARK: Gating

/// <summary>What the app looks like right now, as far as shortcuts care.</summary>
public sealed record ShortcutContext
{
    /// <summary>Id of the permission request the card shows first (null = no permission waiting).</summary>
    public string? FirstPermissionId { get; init; }
    /// <summary>Session ids of waiting permissions / questions, oldest first.</summary>
    public IReadOnlyList<string> PermissionSessionIds { get; init; } = [];
    public IReadOnlyList<string> QuestionSessionIds { get; init; } = [];
    public bool ChatEnabled { get; init; } = true;
}

public readonly record struct ShortcutDecision(bool Run, string? Reason = null)
{
    public static ShortcutDecision RunIt => new(true);
    public static ShortcutDecision Ignore(string reason) => new(false, reason);
}

public static class ShortcutGate
{
    /// <summary>The session a "waiting" card belongs to: the first waiting permission's, else the first question's.</summary>
    public static string? WaitingSessionId(ShortcutContext c) =>
        c.PermissionSessionIds.Count > 0 ? c.PermissionSessionIds[0] : c.QuestionSessionIds.Count > 0 ? c.QuestionSessionIds[0] : null;

    /// <summary>Approve and deny act only while a permission is waiting; chat only when enabled; terminal only when something waits.</summary>
    public static ShortcutDecision Decide(ShortcutAction action, ShortcutContext c) => action switch
    {
        ShortcutAction.ToggleVisible or ShortcutAction.OpenPanel => ShortcutDecision.RunIt,
        ShortcutAction.OpenChat => c.ChatEnabled ? ShortcutDecision.RunIt : ShortcutDecision.Ignore("chat is off"),
        ShortcutAction.Approve or ShortcutAction.Deny =>
            c.FirstPermissionId != null ? ShortcutDecision.RunIt : ShortcutDecision.Ignore("no permission is waiting"),
        _ => WaitingSessionId(c) != null ? ShortcutDecision.RunIt : ShortcutDecision.Ignore("nothing is waiting"),
    };
}

// MARK: Recorder

public enum RecorderKey { Ignore, Cancel, Clear, Record }

/// <summary>Pure part of ShortcutManager.handleRecorded: what a key press means while recording.</summary>
public static class ShortcutRecorder
{
    public static RecorderKey Classify(uint vk, uint mods)
    {
        // Windows sends WM_KEYDOWN for a lone modifier (Shift, Ctrl, Alt, L/R variants, Win); the Mac does not.
        if (vk is 0x10 or 0x11 or 0x12 or (>= 0xA0 and <= 0xA5) or 0x5B or 0x5C) return RecorderKey.Ignore;
        bool bare = (mods & ShortcutMods.All) == 0;
        if (vk == ShortcutKeys.Esc && bare) return RecorderKey.Cancel;
        if ((vk == ShortcutKeys.Backspace || vk == ShortcutKeys.Delete) && bare) return RecorderKey.Clear;
        return RecorderKey.Record;
    }
}
