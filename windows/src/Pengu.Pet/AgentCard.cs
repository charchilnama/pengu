using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Pengu.Core;
using Windows.Graphics;

namespace Pengu.Pet;

/// <summary>Immutable view of the session store for the card (built on the pet thread).</summary>
public sealed record CardSession(string Id, AgentKind Agent, string Project, SessionPhase Phase, string? LastStep,
                                 DateTimeOffset UpdatedAt, string? FinalMessage, bool CanJump);

public sealed record CardSnapshot(IReadOnlyList<CardSession> Sessions, IReadOnlyList<PermissionRequest> Permissions,
                                  IReadOnlyList<QuestionRequest> Questions, SessionPhase? Attention, int AttentionSeq)
{
    public static CardSnapshot From(SessionStore s, SessionPhase? attention, int seq) => new(
        s.Sessions.Select(x => new CardSession(x.Id, x.Agent, x.Project, x.Phase, x.Steps.Count > 0 ? x.Steps[^1].Title : null,
                                               x.UpdatedAt, x.FinalMessage, x.Host.CanJump)).ToList(),
        s.PendingPermissions.ToList(), s.PendingQuestions.ToList(), attention, seq);

    public int PendingCount => Permissions.Count + Questions.Count;
}

/// <summary>Where the pet's head top is on screen (physical pixels), written by the pet thread every frame.</summary>
public static class PetAnchor
{
    static long packed;
    public static void Set(int x, int y) => Interlocked.Exchange(ref packed, ((long)x << 32) | (uint)y);
    public static (int X, int Y) Get() { long p = Interlocked.Read(ref packed); return ((int)(p >> 32), (int)(uint)p); }
}

/// <summary>
/// The agent card above the pet (Mac: AgentCardController + AgentCardViews), WinUI on the panel thread.
/// Opens by itself for permissions / questions and closes by itself once they are answered; a finished session shows
/// for 6 s; otherwise it closes 60 s after the last activity; a click on Pengu toggles it; the pin keeps it open.
/// Differences from the Mac: a rounded Windows card without the speech-bubble tail; no keyboard shortcut for Allow
/// (same as the Mac: a permission is only granted by a click).
/// </summary>
internal static class AgentCard
{
    enum Reason { Manual, Permission, Question, Finished, Error }

    const double IdleClose = 60, FinishedClose = 6, WidthDip = 420, Margin = 8;
    static Window? win;
    static Grid? root;
    static CardSnapshot snap = new([], [], [], null, 0);
    static PetBridge? bridge;
    static Action<Action<SessionStore>>? onStore;   // runs a store action on the pet thread
    static bool shown, autoOpened, pinned;
    static string? finishedSessionId;
    static DateTimeOffset closeAt = DateTimeOffset.MaxValue, autoCloseAt = DateTimeOffset.MaxValue;
    static int lastAttentionSeq, lastPending;
    static DispatcherQueueTimer? timer;
    static string viewKey = "";
    static readonly Dictionary<int, HashSet<string>> picks = [];
    static readonly Dictionary<int, string> otherText = [];
    static readonly HashSet<int> otherOn = [];
    static Guid answeringId;

    /// <summary>Read by the pet thread: the pet stands still while the card is open (Mac).</summary>
    public static volatile bool IsShown;

    /// <summary>The latest store snapshot (WinUI thread), for the panel's Agents page.</summary>
    public static CardSnapshot Current => snap;

    /// <summary>Runs a session-store action on the pet thread (WinUI thread callers).</summary>
    public static void StoreAction(Action<SessionStore> a) => onStore?.Invoke(a);

    public static void Init(PetBridge b, Action<Action<SessionStore>> storeAction) { bridge = b; onStore = storeAction; }

    // ---- entry points (WinUI thread) ----

    public static void Toggle() { if (shown) Hide(); else Show(Reason.Manual); }

    public static void Update(CardSnapshot s)
    {
        var old = snap;
        snap = s;
        // New permission / question: open (Mac: $pendingPermissions / $pendingQuestions sinks).
        if (s.PendingCount > 0 && s.PendingCount > lastPending)
            Show(s.Permissions.Count > old.Permissions.Count ? Reason.Permission : Reason.Question);
        // Answered the last one: a card that opened by itself closes by itself (450 ms later).
        if (s.PendingCount == 0 && lastPending > 0 && shown && autoOpened)
            autoCloseAt = DateTimeOffset.Now.AddMilliseconds(450);
        lastPending = s.PendingCount;
        if (s.AttentionSeq != lastAttentionSeq)
        {
            lastAttentionSeq = s.AttentionSeq;
            HandleAttention(s.Attention);
        }
        if (shown && finishedSessionId == null) closeAt = DateTimeOffset.Now.AddSeconds(IdleClose);   // store activity
        if (shown) Render();
    }

    static void HandleAttention(SessionPhase? phase)
    {
        switch (phase)
        {
            case SessionPhase.Finished:
                if (snap.PendingCount > 0) return;
                var newest = snap.Sessions.Where(x => x.Phase == SessionPhase.Finished).MaxBy(x => x.UpdatedAt);
                if (newest == null) return;
                finishedSessionId = newest.Id;
                Show(Reason.Finished);
                break;
            case SessionPhase.Error:
                if (snap.PendingCount > 0) return;
                finishedSessionId = null;
                Show(Reason.Error);
                break;
        }
    }

    static void Show(Reason reason)
    {
        autoOpened = (reason is Reason.Permission or Reason.Question) && (!shown || autoOpened);
        autoCloseAt = DateTimeOffset.MaxValue;
        if (reason is Reason.Manual or Reason.Permission or Reason.Question) finishedSessionId = null;
        EnsureWindow();
        closeAt = DateTimeOffset.Now.AddSeconds(reason == Reason.Finished ? FinishedClose : IdleClose);
        Render();
        if (!shown)
        {
            shown = true;
            IsShown = true;
            win!.AppWindow.Show(false);   // do not take the focus from the user's app
        }
        Place();
    }

    static void Hide()
    {
        if (!shown) return;
        shown = false;
        IsShown = false;
        autoOpened = false;
        finishedSessionId = null;
        autoCloseAt = closeAt = DateTimeOffset.MaxValue;
        win?.AppWindow.Hide();
    }

    static void Tick()
    {
        if (!shown) return;
        var now = DateTimeOffset.Now;
        bool pending = snap.PendingCount > 0;
        if (now >= autoCloseAt) { autoCloseAt = DateTimeOffset.MaxValue; if (autoOpened && !pinned && !pending) { Hide(); return; } }
        if (now >= closeAt)
        {
            if (pending || pinned) closeAt = now.AddSeconds(IdleClose);   // stays open until answered; the pin keeps it open
            else { Hide(); return; }
        }
        Place();
    }

    // ---- window ----

    static void EnsureWindow()
    {
        if (win != null) return;
        win = new Window { Title = "Pengu agents" };
        try { win.SystemBackdrop = new DesktopAcrylicBackdrop(); } catch { }
        var aw = win.AppWindow;
        aw.IsShownInSwitchers = false;
        if (aw.Presenter is OverlappedPresenter op)
        {
            op.SetBorderAndTitleBar(true, false);
            op.IsResizable = false; op.IsMaximizable = false; op.IsMinimizable = false;
            op.IsAlwaysOnTop = true;
        }
        aw.Closing += (s, e) => { e.Cancel = true; Hide(); };
        root = new Grid { Width = WidthDip, VerticalAlignment = VerticalAlignment.Top };
        win.Content = new Border { Child = root, Background = new SolidColorBrush(Colors.Transparent) };
        timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(100);
        timer.Tick += (_, _) => Tick();
        timer.Start();
    }

    static double Dpi() => Native.GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(win!)) / 96.0;

    /// <summary>Above the pet's head, inside the work area of its monitor (Mac: layout()).</summary>
    static void Place()
    {
        if (win == null || root == null) return;
        double s = Dpi();
        root.Measure(new Windows.Foundation.Size(WidthDip, double.PositiveInfinity));
        int w = (int)Math.Ceiling((WidthDip + 2) * s), h = (int)Math.Ceiling((root.DesiredSize.Height + 2) * s);
        var (ax, ay) = PetAnchor.Get();
        var mi = new NativeShell.MONITORINFO { cbSize = Marshal.SizeOf<NativeShell.MONITORINFO>() };
        NativeShell.GetMonitorInfoW(NativeShell.MonitorFromPoint(new Native.POINT { X = ax, Y = ay }, NativeShell.MONITOR_DEFAULTTONEAREST), ref mi);
        var wa = mi.rcWork;
        int m = (int)(Margin * s);
        int maxH = wa.Bottom - wa.Top - 2 * m;
        h = Math.Min(h, maxH);
        int left = Math.Clamp(ax - w / 2, wa.Left + m, Math.Max(wa.Left + m, wa.Right - m - w));
        int top = Math.Clamp(ay - (int)(4 * s) - h, wa.Top + m, Math.Max(wa.Top + m, wa.Bottom - m - h));
        var cur = win.AppWindow.Position; var sz = win.AppWindow.Size;
        if (cur.X != left || cur.Y != top || sz.Width != w || sz.Height != h)
            win.AppWindow.MoveAndResize(new RectInt32(left, top, w, h));
    }

    // ---- views ----

    static Brush Res(string key) => (Brush)Application.Current.Resources[key];
    static readonly Windows.UI.Color Orange = Windows.UI.Color.FromArgb(255, 0xFF, 0xA7, 0x26);

    public static string AgentName(AgentKind k) => k switch
    {
        AgentKind.Claude => "Claude Code", AgentKind.Codex => "Codex", AgentKind.Antigravity => "Antigravity",
        AgentKind.Gemini => "Gemini", _ => "Agent",
    };

    static (string, Windows.UI.Color) PhaseInfo(SessionPhase p) => p switch
    {
        SessionPhase.Working => ("Working", Windows.UI.Color.FromArgb(255, 0x3B, 0x82, 0xF6)),
        SessionPhase.Thinking => ("Thinking", Windows.UI.Color.FromArgb(255, 0x3B, 0x82, 0xF6)),
        SessionPhase.WaitingPermission => ("Needs approval", Orange),
        SessionPhase.WaitingAnswer => ("Has a question", Orange),
        SessionPhase.Finished => ("Finished", Windows.UI.Color.FromArgb(255, 0x22, 0xA0, 0x55)),
        SessionPhase.Error => ("Error", Windows.UI.Color.FromArgb(255, 0xE0, 0x3E, 0x3E)),
        _ => ("Idle", Windows.UI.Color.FromArgb(255, 0x88, 0x88, 0x88)),
    };

    static string Relative(DateTimeOffset d)
    {
        int s = (int)(DateTimeOffset.Now - d).TotalSeconds;
        return s < 5 ? "now" : s < 60 ? $"{s}s" : s < 3600 ? $"{s / 60}m" : s < 86400 ? $"{s / 3600}h" : $"{s / 86400}d";
    }

    static void Render()
    {
        if (root == null) return;
        string key;
        UIElement view;
        CardSession? SessionOf(string id) => snap.Sessions.FirstOrDefault(x => x.Id == id);
        if (snap.Permissions.Count > 0)
        {
            var p = snap.Permissions[0];
            key = "perm:" + p.Id;
            if (key == viewKey) return;   // do not rebuild (keeps hover / scroll) while the same request is shown
            view = PermissionView(p, SessionOf(p.SessionId));
        }
        else if (snap.Questions.Count > 0)
        {
            var q = snap.Questions[0];
            key = "q:" + q.Id;
            if (key == viewKey) return;   // keeps the user's picks
            if (answeringId != q.Id) { answeringId = q.Id; picks.Clear(); otherText.Clear(); otherOn.Clear(); }
            view = QuestionView(q, SessionOf(q.SessionId));
        }
        else if (finishedSessionId != null && SessionOf(finishedSessionId) is CardSession fs)
        {
            key = "fin:" + fs.Id + fs.UpdatedAt.Ticks;
            view = FinishedView(fs);
        }
        else
        {
            key = "ov:" + string.Join(",", snap.Sessions.Select(x => x.Id + x.Phase + x.UpdatedAt.Ticks + x.LastStep));
            view = OverviewView();
        }
        if (key == viewKey) return;
        viewKey = key;
        root.Children.Clear();
        root.Children.Add(view);
        Place();
    }

    static StackPanel Card(string title, string? subtitle, string glyph, bool showMore = true)
    {
        var sp = new StackPanel { Spacing = 11, Padding = new Thickness(16, 14, 16, 14) };
        var head = new Grid { ColumnSpacing = 10 };
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        head.Children.Add(new FontIcon { Glyph = glyph, FontSize = 18, Foreground = new SolidColorBrush(Orange), VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(0, 2, 0, 0) });
        var titles = new StackPanel { Spacing = 1 };
        titles.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        if (!string.IsNullOrEmpty(subtitle)) titles.Children.Add(new TextBlock { Text = subtitle, FontSize = 12, Foreground = Res("TextFillColorSecondaryBrush"), TextTrimming = TextTrimming.CharacterEllipsis });
        Grid.SetColumn(titles, 1);
        head.Children.Add(titles);
        var right = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4, VerticalAlignment = VerticalAlignment.Top };
        if (showMore && snap.PendingCount > 1)
            right.Children.Add(new TextBlock { Text = $"+{snap.PendingCount - 1} more", FontSize = 11, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Foreground = Res("TextFillColorSecondaryBrush"), VerticalAlignment = VerticalAlignment.Center });
        var pin = new Microsoft.UI.Xaml.Controls.Primitives.ToggleButton { Content = new FontIcon { Glyph = "", FontSize = 12 }, IsChecked = pinned, Padding = new Thickness(6), MinWidth = 0, MinHeight = 0 };
        ToolTipService.SetToolTip(pin, "Keep the card open");
        pin.Click += (_, _) => pinned = pin.IsChecked == true;
        right.Children.Add(pin);
        var close = new Button { Content = new FontIcon { Glyph = "", FontSize = 12 }, Padding = new Thickness(6), MinWidth = 0, MinHeight = 0 };
        ToolTipService.SetToolTip(close, "Close");
        close.Click += (_, _) => { pinned = false; Hide(); };
        right.Children.Add(close);
        Grid.SetColumn(right, 2);
        head.Children.Add(right);
        sp.Children.Add(head);
        return sp;
    }

    static FrameworkElement CodeBox(string text, double maxHeight = 160) => new Border
    {
        CornerRadius = new CornerRadius(8), Padding = new Thickness(10, 8, 10, 8), Background = Res("SubtleFillColorSecondaryBrush"),
        Child = new ScrollViewer
        {
            MaxHeight = maxHeight, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            Content = new TextBlock { Text = text, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 12, IsTextSelectionEnabled = true },
        },
    };

    static FrameworkElement DiffView(FileDiff d, double maxHeight = 220)
    {
        var lines = new StackPanel();
        int shown = 0;
        foreach (var hunk in d.Hunks)
        {
            if (lines.Children.Count > 0) lines.Children.Add(new TextBlock { Text = "···", FontSize = 10, Foreground = Res("TextFillColorTertiaryBrush") });
            foreach (var l in hunk.Lines)
            {
                if (++shown > 400) break;
                var (prefix, bg) = l.Kind switch
                {
                    DiffLineKind.Added => ("+ ", Windows.UI.Color.FromArgb(40, 0x22, 0xA0, 0x55)),
                    DiffLineKind.Removed => ("- ", Windows.UI.Color.FromArgb(40, 0xE0, 0x3E, 0x3E)),
                    _ => ("  ", Colors.Transparent),
                };
                lines.Children.Add(new Border
                {
                    Background = new SolidColorBrush(bg),
                    Child = new TextBlock { Text = prefix + l.Text, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 11.5 },
                });
            }
        }
        if (d.TooLarge) lines.Children.Add(new TextBlock { Text = "(diff too large to show)", FontSize = 11, Foreground = Res("TextFillColorTertiaryBrush") });
        return new Border
        {
            CornerRadius = new CornerRadius(8), Padding = new Thickness(6), Background = Res("SubtleFillColorSecondaryBrush"),
            Child = new ScrollViewer { MaxHeight = maxHeight, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, Content = lines },
        };
    }

    static Button ActionButton(string text, bool primary, bool destructive, Action click)
    {
        var b = new Button { Content = text, MinWidth = 86, HorizontalAlignment = HorizontalAlignment.Stretch };
        if (primary) b.Style = (Style)Application.Current.Resources["AccentButtonStyle"];
        if (destructive) b.Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xD0, 0x30, 0x30));
        b.Click += (_, _) => click();
        return b;
    }

    static HyperlinkButton Link(string text, Action click)
    {
        var l = new HyperlinkButton { Content = text, FontSize = 12, Padding = new Thickness(0) };
        l.Click += (_, _) => click();
        return l;
    }

    static void Store(Action<SessionStore> a) => onStore?.Invoke(a);

    static UIElement PermissionView(PermissionRequest r, CardSession? s)
    {
        string verb = r.Tool switch
        {
            "Bash" => "run a command",
            "Edit" or "MultiEdit" or "NotebookEdit" => "edit a file",
            "Write" => "write a file",
            "WebFetch" or "WebSearch" => "use the web",
            _ => $"use {r.Tool}",
        };
        var sp = Card($"{AgentName(s?.Agent ?? AgentKind.Claude)} wants to {verb}",
                      string.Join("  ·  ", new[] { s?.Project, r.Tool }.Where(x => !string.IsNullOrEmpty(x))), "");
        if (r.Diff is FileDiff d)
        {
            var row = new Grid();
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.Children.Add(new TextBlock { Text = d.Path, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 11.5, TextTrimming = TextTrimming.CharacterEllipsis });
            var counts = new TextBlock { FontSize = 11.5, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold };
            counts.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = $"+{d.Added} ", Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0x22, 0xA0, 0x55)) });
            counts.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = $"-{d.Removed}", Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x3E, 0x3E)) });
            Grid.SetColumn(counts, 1);
            row.Children.Add(counts);
            sp.Children.Add(row);
            sp.Children.Add(DiffView(d));
        }
        else sp.Children.Add(CodeBox(r.Detail ?? r.Summary));
        var buttons = new Grid { ColumnSpacing = 8 };
        var list = new List<Button> { ActionButton("Deny", false, true, () => Store(st => st.Decide(r.Id, PermissionDecision.Deny))) };
        if (r.CanAlways) list.Add(ActionButton("Always", false, false, () => Store(st => st.Decide(r.Id, PermissionDecision.Always))));
        // Safety: no keyboard shortcut. A permission is only ever granted by a click.
        list.Add(ActionButton("Allow", true, false, () => Store(st => st.Decide(r.Id, PermissionDecision.Allow))));
        for (int i = 0; i < list.Count; i++)
        {
            buttons.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            Grid.SetColumn(list[i], i);
            buttons.Children.Add(list[i]);
        }
        sp.Children.Add(buttons);
        sp.Children.Add(Link("Reply in terminal", () => Store(st => st.ReplyInTerminal(r.Id))));
        return sp;
    }

    static UIElement QuestionView(QuestionRequest r, CardSession? s)
    {
        var questions = r.Questions.Take(4).ToList();
        var sp = Card($"{AgentName(s?.Agent ?? AgentKind.Claude)} has a question", s?.Project, "");
        var submit = new Button { Content = "Submit", Style = (Style)Application.Current.Resources["AccentButtonStyle"], MinWidth = 100 };
        string Answer(int i)
        {
            var parts = questions[i].Options.Select(o => o.Label).Where(l => picks.TryGetValue(i, out var set) && set.Contains(l)).ToList();
            var o = (otherText.TryGetValue(i, out var t) ? t : "").Trim();
            if (otherOn.Contains(i) && o.Length > 0) parts.Add(o);
            return string.Join(", ", parts);
        }
        bool Complete() => Enumerable.Range(0, questions.Count).All(i => Answer(i).Length > 0);
        void Refresh() => submit.IsEnabled = Complete();

        var body = new StackPanel { Spacing = 14 };
        for (int i = 0; i < questions.Count; i++)
        {
            int qi = i;
            var q = questions[i];
            var block = new StackPanel { Spacing = 6 };
            if (!string.IsNullOrEmpty(q.Header))
                block.Children.Add(new TextBlock { Text = q.Header.ToUpperInvariant(), FontSize = 10, FontWeight = Microsoft.UI.Text.FontWeights.Bold, CharacterSpacing = 60, Foreground = new SolidColorBrush(Orange) });
            block.Children.Add(new TextBlock { Text = q.Text, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
            if (q.MultiSelect) block.Children.Add(new TextBlock { Text = "Select all that apply", FontSize = 11, Foreground = Res("TextFillColorTertiaryBrush") });
            var other = new TextBox { PlaceholderText = "Type your answer", Visibility = otherOn.Contains(qi) ? Visibility.Visible : Visibility.Collapsed };
            other.Text = otherText.TryGetValue(qi, out var ot) ? ot : "";
            other.TextChanged += (_, _) => { otherText[qi] = other.Text; Refresh(); };
            var group = "q" + qi + r.Id.ToString("N");
            foreach (var opt in q.Options)
            {
                string label = opt.Label;
                var content = new StackPanel();
                content.Children.Add(new TextBlock { Text = label, FontSize = 12.5, FontWeight = Microsoft.UI.Text.FontWeights.Medium, TextWrapping = TextWrapping.Wrap });
                if (!string.IsNullOrEmpty(opt.Description))
                    content.Children.Add(new TextBlock { Text = opt.Description, FontSize = 11, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush") });
                bool selected = picks.TryGetValue(qi, out var set0) && set0.Contains(label);
                if (q.MultiSelect)
                {
                    var cb = new CheckBox { Content = content, IsChecked = selected };
                    cb.Click += (_, _) =>
                    {
                        var set = picks.TryGetValue(qi, out var s1) ? s1 : picks[qi] = [];
                        if (cb.IsChecked == true) set.Add(label); else set.Remove(label);
                        Refresh();
                    };
                    block.Children.Add(cb);
                }
                else
                {
                    var rb = new RadioButton { Content = content, GroupName = group, IsChecked = selected };
                    rb.Checked += (_, _) => { picks[qi] = [label]; otherOn.Remove(qi); other.Visibility = Visibility.Collapsed; Refresh(); };
                    block.Children.Add(rb);
                }
            }
            // "Other": a typed answer (Mac: OptionRow "Other" + text field).
            if (q.MultiSelect)
            {
                var ocb = new CheckBox { Content = "Other", IsChecked = otherOn.Contains(qi) };
                ocb.Click += (_, _) =>
                {
                    if (ocb.IsChecked == true) { otherOn.Add(qi); other.Visibility = Visibility.Visible; other.Focus(FocusState.Programmatic); }
                    else { otherOn.Remove(qi); other.Visibility = Visibility.Collapsed; }
                    Refresh();
                };
                block.Children.Add(ocb);
            }
            else
            {
                var orb = new RadioButton { Content = "Other", GroupName = group, IsChecked = otherOn.Contains(qi) };
                orb.Checked += (_, _) => { otherOn.Add(qi); picks[qi] = []; other.Visibility = Visibility.Visible; other.Focus(FocusState.Programmatic); Refresh(); };
                block.Children.Add(orb);
            }
            block.Children.Add(other);
            body.Children.Add(block);
        }
        sp.Children.Add(new ScrollViewer { MaxHeight = 320, Content = body });
        submit.Click += (_, _) =>
        {
            if (!Complete()) return;
            var answers = new Dictionary<string, string>();
            for (int i = 0; i < questions.Count; i++) answers[questions[i].Text] = Answer(i);
            Store(st => st.Answer(r.Id, answers));
        };
        Refresh();
        var bottom = new Grid();
        bottom.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        bottom.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var link = Link("Reply in terminal", () => Store(st => st.ReplyInTerminal(r.Id)));
        link.VerticalAlignment = VerticalAlignment.Center;
        bottom.Children.Add(link);
        Grid.SetColumn(submit, 1);
        bottom.Children.Add(submit);
        sp.Children.Add(bottom);
        return sp;
    }

    static UIElement FinishedView(CardSession s)
    {
        // Mac: FinishedCard ("<project> finished", agent as subtitle, final message, Dismiss + Open terminal).
        var sp = Card($"{s.Project} finished", AgentName(s.Agent), "", showMore: false);
        if (!string.IsNullOrWhiteSpace(s.FinalMessage))
        {
            var text = s.FinalMessage!.Trim();
            var lines = text.Split('\n');
            if (lines.Length > 8) text = string.Join('\n', lines.Take(8)) + "\n…";
            sp.Children.Add(new TextBlock { Text = text, FontSize = 12.5, TextWrapping = TextWrapping.Wrap, MaxLines = 9 });
        }
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        buttons.Children.Add(ActionButton("Dismiss", false, false, () =>
        {
            Store(st => st.DismissFinished(s.Id));
            finishedSessionId = null;
            Hide();
        }));
        if (s.CanJump) buttons.Children.Add(ActionButton("Open terminal", true, false, () => Store(st => st.JumpToTerminal(s.Id))));
        sp.Children.Add(buttons);
        return sp;
    }

    static UIElement OverviewView()
    {
        var sp = Card("Agents", snap.Sessions.Count == 0 ? null : $"{snap.Sessions.Count} session{(snap.Sessions.Count == 1 ? "" : "s")}", "", showMore: false);
        if (snap.Sessions.Count == 0)
        {
            var empty = new StackPanel { Spacing = 2, Padding = new Thickness(0, 4, 0, 6) };
            empty.Children.Add(new TextBlock { Text = "No agents running", FontSize = 13.5, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
            empty.Children.Add(new TextBlock { Text = "Connect Claude Code from the Pengu panel", FontSize = 12, Foreground = Res("TextFillColorSecondaryBrush") });
            sp.Children.Add(empty);
            return sp;
        }
        var list = new StackPanel { Spacing = 6 };
        foreach (var s in snap.Sessions.Take(8))
        {
            var (label, color) = PhaseInfo(s.Phase);
            var g = new Grid { ColumnSpacing = 8, Padding = new Thickness(10, 8, 10, 8) };
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var left = new StackPanel { Spacing = 2 };
            left.Children.Add(new TextBlock { Text = $"{s.Project}  ·  {AgentName(s.Agent)}", FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis });
            left.Children.Add(new TextBlock { Text = s.LastStep ?? "No activity yet", FontSize = 11.5, TextTrimming = TextTrimming.CharacterEllipsis, Foreground = Res("TextFillColorSecondaryBrush") });
            if (s.CanJump)
            {
                string id = s.Id;
                var open = Link("Open terminal", () => Store(st => st.JumpToTerminal(id)));
                open.FontSize = 11.5;
                left.Children.Add(open);
            }
            g.Children.Add(left);
            var chip = new StackPanel { Spacing = 2, HorizontalAlignment = HorizontalAlignment.Right };
            chip.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(9), Padding = new Thickness(8, 2, 8, 2),
                Background = new SolidColorBrush(Windows.UI.Color.FromArgb(36, color.R, color.G, color.B)),
                Child = new TextBlock { Text = label, FontSize = 11, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Foreground = new SolidColorBrush(color) },
            });
            chip.Children.Add(new TextBlock { Text = Relative(s.UpdatedAt), FontSize = 10.5, HorizontalAlignment = HorizontalAlignment.Right, Foreground = Res("TextFillColorTertiaryBrush") });
            Grid.SetColumn(chip, 1);
            g.Children.Add(chip);
            list.Children.Add(new Border { CornerRadius = new CornerRadius(8), Background = Res("SubtleFillColorSecondaryBrush"), Child = g });
        }
        sp.Children.Add(list);
        return sp;
    }
}
