using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Pengu.Core;
using Pengu.Platform.Chat;
using Windows.Graphics;

namespace Pengu.Pet;

/// <summary>
/// The chat card above the pet (Mac: ChatCardController + ChatCardViews + the UI half of ChatModel), WinUI on the shared
/// WinUI thread. 360 x 360, follows the pet's head, takes the keyboard when it opens (Mac: makeKey), and the pet stands
/// still while it is open. Enter sends, Shift+Enter starts a new line (Mac: Return submits).
/// Differences from the Mac: no dictation button yet (dictation is phase 6), no fade animation, a rounded Windows card.
/// </summary>
internal static class ChatCard
{
    const double SizeDip = 360, Margin = 8;
    static Window? win;
    static ChatSession? chat;
    static PetBridge? bridge;
    static Action<ChatPrefs>? savePrefs;
    static bool shown;
    static DispatcherQueueTimer? followTimer;
    static StackPanel? list;
    static ScrollViewer? scroller;
    static StackPanel? attachRow;
    static ScrollViewer? attachScroller;
    static TextBox? input;
    static Button? sendButton, stopButton, newButton;
    static TextBlock? activityLine;
    static readonly List<(Guid Id, TextBlock Text)> bubbles = [];
    static ChatPrefs prefs = new();

    /// <summary>Read by the pet thread: the pet stands still while the card is open (Mac: PetController `cardOpen`).</summary>
    public static volatile bool IsShown;

    /// <summary>Chat on/off (settings "Chat.ChatEnabled"); read by the tray menu and the file drop on the pet thread.</summary>
    public static volatile bool Enabled = true;

    /// <summary>Pet thread, once at start: the bridge (for reactions) and the stored prefs with a way to save them.</summary>
    public static void Init(PetBridge b, ChatPrefs? stored, Action<ChatPrefs> save)
    {
        bridge = b;
        prefs = stored ?? new ChatPrefs();
        Enabled = prefs.ChatEnabled;
        savePrefs = save;
    }

    // ---- entry points (any thread) ----

    /// <summary>Opens or closes the chat card. Safe from any thread (tray menu; phase 6 binds the Ctrl+Alt+Shift+C
    /// shortcut to this; the Mac shortcut also shows a hidden pet first).</summary>
    public static void Toggle() => PanelHost.Run(() => { if (shown) Hide(); else Show(); });

    /// <summary>Opens the chat card (no-op when chat is off). Safe from any thread.</summary>
    public static void Open() => PanelHost.Run(Show);

    /// <summary>Dropped files: their paths go into the chat box and the card opens (Mac: FileDropController.dropped).</summary>
    public static void AddDroppedPaths(IReadOnlyList<string> paths) => PanelHost.Run(() =>
    {
        if (!Enabled || paths.Count == 0) return;
        Session().AddAttachments(paths);
        Show();
    });

    /// <summary>Panel (WinUI thread): chat on / off. Off closes the card (Mac: ChatSettingsSection onChange).</summary>
    public static void SetEnabled(bool on)
    {
        Enabled = on;
        prefs.ChatEnabled = on;
        var copy = new ChatPrefs { ChatEnabled = prefs.ChatEnabled, DictationEnabled = prefs.DictationEnabled };
        savePrefs?.Invoke(copy);
        if (!on) Hide();
    }

    // ---- model ----

    static ChatSession Session()
    {
        if (chat != null) return chat;
        var dq = DispatcherQueue.GetForCurrentThread();
        chat = new ChatSession(() => new ClaudeRunner(), ClaudeLocator.Locate, a => dq.TryEnqueue(() =>
        {
            try { a(); } catch (Exception e) { Console.Error.WriteLine($"\nchat: {e.Message}"); }
        }), Directory.Exists);
        chat.Changed += Render;
        chat.React += name => bridge?.Post(() => Program.Pet?.PlayReaction(name));
        chat.Log = s => Console.WriteLine($"\nchat: {s}");
        return chat;
    }

    // ---- show / hide (WinUI thread) ----

    static void Show()
    {
        if (!Enabled) return;
        EnsureWindow();
        Render();
        Place();
        if (!shown)
        {
            shown = true;
            IsShown = true;
            win!.AppWindow.Show(true);
            followTimer!.Start();
            Console.WriteLine("\nchat: card shown");
        }
        win!.Activate();   // take the keyboard (Mac: makeKey)
        input?.Focus(FocusState.Programmatic);
    }

    static void Hide()
    {
        if (!shown) return;
        shown = false;
        IsShown = false;
        followTimer?.Stop();
        win?.AppWindow.Hide();
        Console.WriteLine("\nchat: card hidden");
    }

    static void EnsureWindow()
    {
        if (win != null) return;
        var c = Session();
        win = new Window { Title = "Chat with Pengu" };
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

        var root = new Grid { Width = SizeDip, Height = SizeDip };
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });                       // header
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });  // messages
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });                       // attachments
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });                       // input

        // Header: title, New chat, Close.
        var header = new Grid { Padding = new Thickness(12, 8, 8, 8), ColumnSpacing = 4, BorderBrush = Res("DividerStrokeColorDefaultBrush"), BorderThickness = new Thickness(0, 0, 0, 1) };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        header.Children.Add(new TextBlock { Text = "Chat with Pengu", FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
        newButton = IconButton("", "New chat", () => Session().NewChat());
        Grid.SetColumn(newButton, 1);
        header.Children.Add(newButton);
        var close = IconButton("", "Close", Hide);
        Grid.SetColumn(close, 2);
        header.Children.Add(close);
        root.Children.Add(header);

        list = new StackPanel { Spacing = 8, Padding = new Thickness(12) };
        scroller = new ScrollViewer { Content = list, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
        Grid.SetRow(scroller, 1);
        root.Children.Add(scroller);
        activityLine = new TextBlock { FontSize = 11.5, Foreground = Res("TextFillColorTertiaryBrush") };

        attachRow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, Padding = new Thickness(12, 6, 12, 0) };
        attachScroller = new ScrollViewer
        {
            Content = attachRow, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            HorizontalScrollMode = ScrollMode.Enabled, VerticalScrollMode = ScrollMode.Disabled, Visibility = Visibility.Collapsed,
        };
        Grid.SetRow(attachScroller, 2);
        root.Children.Add(attachScroller);

        // Input row: text box, Send / Stop.
        var inputRow = new Grid { Padding = new Thickness(10), ColumnSpacing = 8 };
        inputRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        inputRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        input = new TextBox
        {
            PlaceholderText = "Message Pengu", AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, FontSize = 13,
            MaxHeight = 96, VerticalAlignment = VerticalAlignment.Bottom,   // about 4 lines (Mac: lineLimit 1...4)
        };
        ScrollViewer.SetVerticalScrollBarVisibility(input, ScrollBarVisibility.Auto);
        input.TextChanged += (_, _) => { if (chat != null && chat.Input != input.Text) { chat.Input = input.Text; UpdateButtons(); } };
        input.PreviewKeyDown += OnInputKey;
        inputRow.Children.Add(input);
        sendButton = IconButton("", "Send", () => Session().Send(), size: 16);
        sendButton.Style = (Style)Application.Current.Resources["AccentButtonStyle"];
        stopButton = IconButton("", "Stop", () => Session().Cancel(), size: 16);
        foreach (var b in new[] { sendButton, stopButton }) { b.VerticalAlignment = VerticalAlignment.Bottom; Grid.SetColumn(b, 1); inputRow.Children.Add(b); }
        Grid.SetRow(inputRow, 3);
        root.Children.Add(inputRow);

        win.Content = new Border { Child = root, Background = new SolidColorBrush(Colors.Transparent) };
        followTimer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        followTimer.Interval = TimeSpan.FromMilliseconds(1000.0 / 30);   // Mac: 30 Hz follow timer
        followTimer.Tick += (_, _) => Place();
        _ = c;
    }

    static void OnInputKey(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != Windows.System.VirtualKey.Enter) return;
        var shift = Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(Windows.System.VirtualKey.Shift);
        if (shift.HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down)) return;   // Shift+Enter: new line
        e.Handled = true;
        Session().Send();
    }

    static Button IconButton(string glyph, string tip, Action click, double size = 12)
    {
        var b = new Button { Content = new FontIcon { Glyph = glyph, FontSize = size }, Padding = new Thickness(size > 12 ? 8 : 6), MinWidth = 0, MinHeight = 0 };
        ToolTipService.SetToolTip(b, tip);
        b.Click += (_, _) => click();
        return b;
    }

    static double Dpi() => Native.GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(win!)) / 96.0;

    /// <summary>Card centred above the pet's head, kept inside the work area of the pet's monitor (Mac: layout()).</summary>
    static void Place()
    {
        if (win == null) return;
        double s = Dpi();
        int w = (int)Math.Ceiling((SizeDip + 2) * s), h = (int)Math.Ceiling((SizeDip + 2) * s);
        var (ax, ay) = PetAnchor.Get();
        var mi = new NativeShell.MONITORINFO { cbSize = Marshal.SizeOf<NativeShell.MONITORINFO>() };
        NativeShell.GetMonitorInfoW(NativeShell.MonitorFromPoint(new Native.POINT { X = ax, Y = ay }, NativeShell.MONITOR_DEFAULTTONEAREST), ref mi);
        var wa = mi.rcWork;
        int m = (int)(Margin * s);
        int left = Math.Clamp(ax - w / 2, wa.Left + m, Math.Max(wa.Left + m, wa.Right - m - w));
        int top = Math.Clamp(ay - (int)(2 * s) - h, wa.Top + m, Math.Max(wa.Top + m, wa.Bottom - m - h));
        var cur = win.AppWindow.Position; var sz = win.AppWindow.Size;
        if (cur.X != left || cur.Y != top || sz.Width != w || sz.Height != h)
            win.AppWindow.MoveAndResize(new RectInt32(left, top, w, h));
    }

    // ---- views ----

    static Brush Res(string key) => (Brush)Application.Current.Resources[key];
    static Windows.UI.Color Accent(byte alpha)
    {
        var c = Application.Current.Resources.TryGetValue("SystemAccentColor", out var v) && v is Windows.UI.Color a ? a : Windows.UI.Color.FromArgb(255, 0, 120, 212);
        return Windows.UI.Color.FromArgb(alpha, c.R, c.G, c.B);
    }

    static void UpdateButtons()
    {
        if (chat == null || sendButton == null || stopButton == null || newButton == null) return;
        sendButton.Visibility = chat.IsSending ? Visibility.Collapsed : Visibility.Visible;
        stopButton.Visibility = chat.IsSending ? Visibility.Visible : Visibility.Collapsed;
        sendButton.IsEnabled = chat.CanSend;
        newButton.IsEnabled = !(chat.Messages.Count == 0 && !chat.IsSending);
    }

    static void Render()
    {
        if (win == null || list == null || chat == null) return;
        if (input != null && input.Text != chat.Input) input.Text = chat.Input;   // Send / New chat cleared it
        var msgs = chat.Messages;
        // Same messages as shown: only update texts (streaming), so a selection or the scroll position survive.
        bool same = msgs.Count == bubbles.Count && msgs.Select(m => m.Id).SequenceEqual(bubbles.Select(b => b.Id));
        if (same)
        {
            for (int i = 0; i < msgs.Count; i++) if (bubbles[i].Text.Text != msgs[i].Text) bubbles[i].Text.Text = msgs[i].Text;
        }
        else
        {
            list.Children.Clear();
            bubbles.Clear();
            if (msgs.Count == 0)
                list.Children.Add(new TextBlock { Text = "Say hi, ask a question, or drop a file onto me.", FontSize = 12.5, Foreground = Res("TextFillColorSecondaryBrush"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 8, 0, 0) });
            foreach (var m in msgs) list.Children.Add(Bubble(m));
        }
        list.Children.Remove(activityLine);
        if (chat.IsSending && chat.Activity.Length > 0) { activityLine!.Text = chat.Activity + "..."; list.Children.Add(activityLine); }
        RenderAttachments();
        UpdateButtons();
        // Keep the newest message in view (Mac: scrollTo("end")).
        scroller!.UpdateLayout();
        scroller.ChangeView(null, scroller.ScrollableHeight, null, true);
    }

    static UIElement Bubble(ChatMessage m)
    {
        var text = new TextBlock { Text = m.Text, FontSize = m.Role == ChatRole.Error ? 12 : 13, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
        bubbles.Add((m.Id, text));
        var b = new Border { CornerRadius = new CornerRadius(12), Padding = new Thickness(10, 7, 10, 7), MaxWidth = SizeDip - 24 - 30 };
        switch (m.Role)
        {
            case ChatRole.User:
                var sp = new StackPanel { Spacing = 4 };
                if (m.Text.Length > 0) sp.Children.Add(text);
                foreach (var a in m.Attachments) sp.Children.Add(Chip(a, removable: false));
                b.Child = sp;
                b.Background = new SolidColorBrush(Accent(56));   // Mac: accent at 22 %
                b.HorizontalAlignment = HorizontalAlignment.Right;
                break;
            case ChatRole.Assistant:
                b.Child = text;
                b.Background = Res("SubtleFillColorSecondaryBrush");   // Mac: primary at 7 %
                b.HorizontalAlignment = HorizontalAlignment.Left;
                break;
            default:
                text.Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x3E, 0x3E));
                b.Child = text;
                b.Background = new SolidColorBrush(Windows.UI.Color.FromArgb(26, 0xE0, 0x3E, 0x3E));   // Mac: red at 10 %
                b.HorizontalAlignment = HorizontalAlignment.Left;
                break;
        }
        return b;
    }

    static FrameworkElement Chip(string path, bool removable)
    {
        var sp = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
        sp.Children.Add(new FontIcon { Glyph = "", FontSize = 11, Foreground = Res("TextFillColorSecondaryBrush") });
        sp.Children.Add(new TextBlock { Text = ChatLogic.DisplayName(path), FontSize = 11, MaxWidth = 200, TextTrimming = TextTrimming.CharacterEllipsis, Foreground = Res("TextFillColorSecondaryBrush"), VerticalAlignment = VerticalAlignment.Center });
        if (removable)
        {
            var x = new Button { Content = new FontIcon { Glyph = "", FontSize = 8 }, Padding = new Thickness(3), MinWidth = 0, MinHeight = 0, Background = new SolidColorBrush(Colors.Transparent), BorderThickness = new Thickness(0) };
            ToolTipService.SetToolTip(x, "Remove");
            x.Click += (_, _) => Session().RemoveAttachment(path);
            sp.Children.Add(x);
        }
        ToolTipService.SetToolTip(sp, path);
        if (!removable) return sp;
        return new Border { Child = sp, CornerRadius = new CornerRadius(10), Padding = new Thickness(8, 3, 4, 3), Background = Res("SubtleFillColorTertiaryBrush") };
    }

    static void RenderAttachments()
    {
        if (attachRow == null || attachScroller == null || chat == null) return;
        attachRow.Children.Clear();
        foreach (var p in chat.Attachments) attachRow.Children.Add(Chip(p, removable: true));
        attachScroller.Visibility = chat.Attachments.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }
}
