using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Pengu.Core;

namespace Pengu.Pet;

/// <summary>
/// The Pengu settings panel (Mac: UI/Panel, PanelRoot + PetPage + GeneralPage + AboutPage), WinUI 3 on its own UI
/// thread, built in code. Pages for later phases (Home, Reactions, Agents, Recap) are added with their phases.
/// Every control posts to the pet thread through <see cref="PetBridge"/>; the controls follow the pet's published
/// snapshot twice a second (so tray / menu changes show up here too).
/// </summary>
public static class PanelHost
{
    static Thread? thread;
    static DispatcherQueue? dispatcher;
    static PanelWindow? window;
    static PetBridge? bridge;
    static readonly object gate = new();
    static readonly List<Action> pending = [];   // actions queued before WinUI was up

    /// <summary>Opens (or brings forward) the panel. Safe from any thread.</summary>
    public static void Show(PetBridge b)
    {
        bridge = b;
        Run(() =>
        {
            try { (window ??= new PanelWindow(bridge!)).ShowAndActivate(); }
            catch (Exception e) { LogError("opening the panel", e); }
        });
    }

    /// <summary>Runs an action on the WinUI thread (the panel and the agent card), starting WinUI on first use.
    /// Safe from any thread.</summary>
    public static void Run(Action action)
    {
        lock (gate)
        {
            if (dispatcher == null)
            {
                pending.Add(action);
                if (thread == null)
                {
                    thread = new Thread(Start) { IsBackground = true, Name = "Pengu WinUI" };
                    thread.SetApartmentState(ApartmentState.STA);
                    thread.Start();
                }
                return;
            }
        }
        dispatcher.TryEnqueue(() =>
        {
            try { action(); } catch (Exception e) { LogError("WinUI action", e); }
        });
    }

    static void Start()
    {
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(callbackParams =>
        {
            var dq = DispatcherQueue.GetForCurrentThread();
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(dq));
            var app = new PanelApp(() =>
            {
                List<Action> todo;
                lock (gate) { dispatcher = dq; todo = [.. pending]; pending.Clear(); }
                foreach (var a in todo)
                {
                    try { a(); } catch (Exception e) { LogError("WinUI action", e); }
                }
            });
            app.UnhandledException += (_, e) => { LogError("WinUI unhandled", e.Exception, e.Message); e.Handled = true; };
        });
    }

    /// <summary>Panel errors go to the console and %APPDATA%\Pengu\panel-error.log (the pet keeps running).</summary>
    internal static void LogError(string what, Exception? e, string? message = null)
    {
        string text = $"[{DateTime.Now:yyyy-MM-dd HH:mm:ss}] {what}: {message}\n{e}\n";
        Console.Error.WriteLine("\n" + text);
        try { Directory.CreateDirectory(Settings.Folder); File.AppendAllText(Path.Combine(Settings.Folder, "panel-error.log"), text); } catch { }
    }

    /// <summary>Code-only WinUI app: there is no App.xaml, so the Application itself must be the XAML type provider
    /// (normally generated) or WinUI cannot resolve the types in its own theme dictionaries ("Cannot find a resource
    /// with the given key: AcrylicBackgroundFillColorDefaultBrush").</summary>
    sealed class PanelApp : Application, Microsoft.UI.Xaml.Markup.IXamlMetadataProvider
    {
        readonly Microsoft.UI.Xaml.XamlTypeInfo.XamlControlsXamlMetaDataProvider provider = new();
        public Microsoft.UI.Xaml.Markup.IXamlType GetXamlType(Type type) => provider.GetXamlType(type);
        public Microsoft.UI.Xaml.Markup.IXamlType GetXamlType(string fullName) => provider.GetXamlType(fullName);
        public Microsoft.UI.Xaml.Markup.XmlnsDefinition[] GetXmlnsDefinitions() => provider.GetXmlnsDefinitions();

        readonly Action onLaunched;
        public PanelApp(Action onLaunched)
        {
            this.onLaunched = onLaunched;
            DispatcherShutdownMode = DispatcherShutdownMode.OnExplicitShutdown;   // closing the panel must not end WinUI
        }

        protected override void OnLaunched(LaunchActivatedEventArgs args)
        {
            try { Resources.MergedDictionaries.Add(new XamlControlsResources()); }
            catch (Exception e) { LogError("loading XamlControlsResources", e); }
            onLaunched();
        }
    }
}

internal sealed class PanelWindow
{
    readonly Window win;
    readonly PetBridge bridge;
    readonly NavigationView nav;
    readonly List<Action<PetSnapshot>> refreshers = [];
    /// <summary>Kept in a field: a DispatcherQueueTimer held only by a local is collected and silently stops ticking.</summary>
    readonly DispatcherQueueTimer refreshTimer;
    bool updating;   // true while controls follow the snapshot: their change handlers must not post back

    static readonly (string Label, int Minutes)[] SleepChoices =
        [("After 2 minutes", 2), ("After 5 minutes", 5), ("After 10 minutes", 10), ("After 30 minutes", 30), ("Never", 0)];

    public PanelWindow(PetBridge bridge)
    {
        this.bridge = bridge;
        win = new Window { Title = "Pengu" };
        try { win.SystemBackdrop = new MicaBackdrop(); } catch { }
        nav = new NavigationView
        {
            PaneDisplayMode = NavigationViewPaneDisplayMode.Left,
            IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
            IsSettingsVisible = false,
            OpenPaneLength = 190,
            IsPaneToggleButtonVisible = false,
        };
        nav.MenuItems.Add(new NavigationViewItem { Content = "Pet", Tag = "pet", Icon = new SymbolIcon(Symbol.Emoji2) });
        nav.MenuItems.Add(new NavigationViewItem { Content = "Agents", Tag = "agents", Icon = new SymbolIcon(Symbol.People) });
        nav.MenuItems.Add(new NavigationViewItem { Content = "General", Tag = "general", Icon = new SymbolIcon(Symbol.Setting) });
        nav.MenuItems.Add(new NavigationViewItem { Content = "About", Tag = "about", Icon = new SymbolIcon(Symbol.Help) });
        nav.SelectionChanged += (_, e) => ShowPage((e.SelectedItem as NavigationViewItem)?.Tag as string ?? "pet");
        win.Content = nav;
        nav.SelectedItem = nav.MenuItems[0];

        var aw = win.AppWindow;
        double scale = NativeDpi(win);
        aw.Resize(new Windows.Graphics.SizeInt32((int)(820 * scale), (int)(640 * scale)));
        aw.Closing += (s, e) => { e.Cancel = true; s.Hide(); };   // keep the window (and WinUI) for the next open

        refreshTimer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        refreshTimer.Interval = TimeSpan.FromMilliseconds(500);
        refreshTimer.Tick += (_, _) => Refresh();
        refreshTimer.Start();
    }

    static double NativeDpi(Window w)
    {
        nint h = WinRT.Interop.WindowNative.GetWindowHandle(w);
        return Native.GetDpiForWindow(h) / 96.0;
    }

    public void ShowAndActivate()
    {
        win.AppWindow.Show();
        win.Activate();
    }

    void Refresh()
    {
        var s = bridge.Snapshot;
        updating = true;
        try { foreach (var r in refreshers) r(s); }
        finally { updating = false; }
    }

    void ShowPage(string tag)
    {
        refreshers.Clear();
        var page = new StackPanel { Spacing = 14, Padding = new Thickness(28, 24, 28, 28), MaxWidth = 720, HorizontalAlignment = HorizontalAlignment.Left };
        switch (tag)
        {
            case "general": BuildGeneral(page); break;
            case "agents": BuildAgents(page); break;
            case "about": BuildAbout(page); break;
            default: BuildPet(page); break;
        }
        nav.Content = new ScrollViewer { Content = page };
        Refresh();
    }

    // ---- building blocks (Mac: PageHeader, PanelGroup, SettingsSection, SliderRow, ChoiceRow) ----

    static Brush Res(string key) => (Brush)Application.Current.Resources[key];

    static void Header(StackPanel page, string title, string? subtitle = null)
    {
        var sp = new StackPanel { Spacing = 3, Margin = new Thickness(0, 0, 0, 6) };
        sp.Children.Add(new TextBlock { Text = title, FontSize = 26, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        if (subtitle != null) sp.Children.Add(new TextBlock { Text = subtitle, Foreground = Res("TextFillColorSecondaryBrush") });
        page.Children.Add(sp);
    }

    StackPanel Group(StackPanel page, string? title = null, PetPrefs.Section? resetSection = null, string? caption = null)
    {
        var inner = new StackPanel { Spacing = 10 };
        if (title != null)
        {
            var head = new Grid();
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.Children.Add(new TextBlock { Text = title, FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
            if (resetSection is PetPrefs.Section sec)
            {
                var reset = new HyperlinkButton { Content = "Reset to defaults", FontSize = 12, Padding = new Thickness(4, 0, 4, 0) };
                reset.Click += (_, _) => bridge.Post(() => Program.ApplyPrefs(PetPrefs.Current.Reset(sec)));
                Grid.SetColumn(reset, 1);
                head.Children.Add(reset);
            }
            inner.Children.Add(head);
        }
        var border = new Border
        {
            Child = inner, Padding = new Thickness(16), CornerRadius = new CornerRadius(8),
            Background = Res("CardBackgroundFillColorDefaultBrush"), BorderBrush = Res("CardStrokeColorDefaultBrush"), BorderThickness = new Thickness(1),
        };
        page.Children.Add(border);
        if (caption != null) Caption(inner, caption);
        return inner;
    }

    static void Caption(StackPanel parent, string text) =>
        parent.Children.Add(new TextBlock { Text = text, FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorTertiaryBrush") });

    /// <summary>Inserts before the caption (if any), so captions stay at the bottom of a group like on the Mac.</summary>
    static void Add(StackPanel group, UIElement e)
    {
        int at = group.Children.Count;
        if (at > 0 && group.Children[at - 1] is TextBlock tb && tb.FontSize == 12) at--;
        group.Children.Insert(at, e);
    }

    void Toggle(StackPanel group, string label, Func<PetSnapshot, bool> get, Action<bool> set)
    {
        var t = new ToggleSwitch { OnContent = label, OffContent = label };
        t.Toggled += (_, _) => { if (!updating) set(t.IsOn); };
        refreshers.Add(s => { bool v = get(s); if (t.IsOn != v) t.IsOn = v; });
        Add(group, t);
    }

    static Grid Row(string label, FrameworkElement control, FrameworkElement? trailing = null)
    {
        var g = new Grid { ColumnSpacing = 12 };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(130) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(64) });
        g.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(control, 1);
        g.Children.Add(control);
        if (trailing != null) { Grid.SetColumn(trailing, 2); g.Children.Add(trailing); }
        return g;
    }

    void SliderRow(StackPanel group, string label, RangeD range, Func<PetSnapshot, double> get, Action<double> set)
    {
        var sl = new Slider { Minimum = range.LowerBound, Maximum = range.UpperBound, StepFrequency = 5, VerticalAlignment = VerticalAlignment.Center };
        var val = new TextBlock { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Right, Foreground = Res("TextFillColorSecondaryBrush") };
        sl.ValueChanged += (_, e) => { val.Text = $"{(int)e.NewValue} %"; if (!updating) set(e.NewValue); };
        refreshers.Add(s => { double v = get(s); if (Math.Abs(sl.Value - v) > 0.01) sl.Value = v; val.Text = $"{(int)v} %"; });
        Add(group, Row(label, sl, val));
    }

    void ChoiceRow<T>(StackPanel group, string label, T[] values, Func<T, string> name, Func<PetSnapshot, T> get, Action<T> set) where T : notnull
    {
        var cb = new ComboBox { MinWidth = 200 };
        foreach (var v in values) cb.Items.Add(name(v));
        cb.SelectionChanged += (_, _) => { if (!updating && cb.SelectedIndex >= 0) set(values[cb.SelectedIndex]); };
        refreshers.Add(s => { int i = Array.IndexOf(values, get(s)); if (cb.SelectedIndex != i) cb.SelectedIndex = i; });
        Add(group, Row(label, cb));
    }

    void SetPrefs(Func<PetPrefs, PetPrefs> change) => bridge.Post(() => Program.ApplyPrefs(change(PetPrefs.Current)));

    // ---- pages ----

    void BuildPet(StackPanel page)
    {
        Header(page, "Pet", "How Pengu behaves on your desktop.");

        var g = Group(page, caption: "Takes effect the next time Pengu wakes up. Pengu only dozes off when you are not near it.");
        Toggle(g, "Show Pengu on the desktop", s => s.Visible, v => bridge.Post(() => Program.Pet!.SetVisible(v)));
        Toggle(g, "Roam around (walk along the bottom of the screen)", s => s.Roaming, v => bridge.Post(() => Program.Pet!.RoamingEnabled = v));
        ChoiceRow(g, "Fall asleep", SleepChoices.Select(c => c.Minutes).ToArray(), m => SleepChoices.First(c => c.Minutes == m).Label,
            s => SleepChoices.Any(c => c.Minutes == s.SleepMinutes) ? s.SleepMinutes : 5,
            m => bridge.Post(() => Program.SetSleepMinutes(m)));

        var size = Group(page, "Size", PetPrefs.Section.Size,
            "Pengu resizes around its feet and stays on the floor and inside the screen. Falls, throws and walking scale with the size.");
        SliderRow(size, "Pet size", PetPrefs.SizeRange, s => s.Prefs.SizePercent, v => SetPrefs(p => p with { SizePercent = v }));
        var presets = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var dims = new TextBlock { VerticalAlignment = VerticalAlignment.Center, FontSize = 12, Margin = new Thickness(12, 0, 0, 0), Foreground = Res("TextFillColorTertiaryBrush") };
        foreach (var (name, v) in new[] { ("Small", 75.0), ("Normal", 100.0), ("Large", 130.0) })
        {
            var b = new Button { Content = name };
            b.Click += (_, _) => SetPrefs(p => p with { SizePercent = v });
            presets.Children.Add(b);
        }
        presets.Children.Add(dims);
        refreshers.Add(s => dims.Text = $"{(int)(PetGeometry.Width * s.Prefs.Scale)} x {(int)(PetGeometry.Height * s.Prefs.Scale)} pt window");
        Add(size, presets);

        var beh = Group(page, "Behaviour", PetPrefs.Section.Behaviour,
            "Calm roams less, sits more and dozes off sooner; Lively walks and hops more and stays up longer. Idle reactions are the random " +
            "stretch, head scratch, love and wink (about one every 40 to 90 s on Normal). React to agent activity makes Pengu type or think " +
            "while an agent works, wait when it needs you, celebrate a long finished task, and look surprised or shiver at failures. " +
            "(Windows: the reaction clips and agent hooks come in later phases.)");
        SliderRow(beh, "Walking speed", PetPrefs.SpeedRange, s => s.Prefs.WalkSpeedPercent, v => SetPrefs(p => p with { WalkSpeedPercent = v }));
        ChoiceRow(beh, "Activity level", Enum.GetValues<ActivityLevel>(), l => l.Label(), s => s.Prefs.Activity, v => SetPrefs(p => p with { Activity = v }));
        ChoiceRow(beh, "Idle reactions", Enum.GetValues<IdleFrequency>(), f => f.Label(), s => s.Prefs.IdleReactions, v => SetPrefs(p => p with { IdleReactions = v }));
        Toggle(beh, "React to agent activity", s => s.Prefs.ReactToAgents, v => SetPrefs(p => p with { ReactToAgents = v }));

        var quick = Group(page, "Quick actions", caption:
            "Click Pengu to poke it, drag it to move it around, click it a few times fast to make it dizzy. " +
            "(Stretch and Celebrate need the reaction clips, which come in a later phase.)");
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var sleep = new Button();
        sleep.Click += (_, _) => bridge.Post(() => { if (Program.Pet!.IsSleeping) Program.Pet.WakeUp(); else Program.Pet.SleepNow(); });
        refreshers.Add(s => sleep.Content = s.Sleeping ? "Wake up" : "Put to sleep");
        row.Children.Add(sleep);
        row.Children.Add(new Button { Content = "Stretch", IsEnabled = false });
        row.Children.Add(new Button { Content = "Celebrate", IsEnabled = false });
        Add(quick, row);
    }

    void BuildGeneral(StackPanel page)
    {
        Header(page, "General");
        var g = Group(page);
        var login = new ToggleSwitch { OnContent = "Launch Pengu at login", OffContent = "Launch Pengu at login" };
        login.Toggled += (_, _) =>
        {
            if (updating) return;
            try { LaunchAtLogin.Set(login.IsOn); } catch (Exception e) { Console.Error.WriteLine($"\nlaunch at login: {e.Message}"); }
        };
        refreshers.Add(_ => { bool v = LaunchAtLogin.IsEnabled; if (login.IsOn != v) login.IsOn = v; });
        Add(g, login);
        Toggle(g, "Open this panel when Pengu starts", s => s.OpenPanelAtLaunch, v => bridge.Post(() => Program.SetOpenPanelAtLaunch(v)));

        var fx = Group(page, "Effects", PetPrefs.Section.Effects,
            "Reduce motion switches off the big scenes and the throw and dizzy overlays; a simple squash and landing stay. " +
            "(Windows: the fall scenes and overlays come in a later phase.)");
        Toggle(fx, "Fall scenes (parachute, plane, hat, cape on drops)", s => s.Prefs.FallScenes, v => SetPrefs(p => p with { FallScenes = v }));
        Toggle(fx, "Throw and drag effects", s => s.Prefs.ThrowEffects, v => SetPrefs(p => p with { ThrowEffects = v }));
        Toggle(fx, "Reduce motion", s => s.Prefs.ReduceMotion, v => SetPrefs(p => p with { ReduceMotion = v }));

        var w = Group(page, "Window", PetPrefs.Section.Window,
            "Always on top keeps Pengu above other windows. Hide over fullscreen apps hides Pengu while a game, video or presentation fills the screen.");
        Toggle(w, "Always on top", s => s.Prefs.AlwaysOnTop, v => SetPrefs(p => p with { AlwaysOnTop = v }));
        Toggle(w, "Hide over fullscreen apps", s => s.HideOverFullscreen, v => bridge.Post(() => Program.SetHideOverFullscreen(v)));

        var q = Group(page, "Quality", PetPrefs.Section.Quality,
            "Fur detail. Auto follows the pet size; Low is lighter on older PCs; High always draws the full fur.");
        ChoiceRow(q, "Fur quality", Enum.GetValues<FurQuality>(), f => f.Label(), s => s.Prefs.FurQuality, v => SetPrefs(p => p with { FurQuality = v }));

        var logs = Group(page, "Settings file");
        var path = new TextBlock { Text = Settings.FilePath, FontFamily = new FontFamily("Consolas"), FontSize = 12, Foreground = Res("TextFillColorSecondaryBrush"), TextWrapping = TextWrapping.Wrap };
        Add(logs, path);
        var open = new Button { Content = "Show in Explorer" };
        open.Click += (_, _) =>
        {
            Directory.CreateDirectory(Settings.Folder);
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo("explorer.exe", $"\"{Settings.Folder}\"") { UseShellExecute = true });
        };
        Add(logs, open);
    }

    // ---- Agents (Mac: AgentsPage + SetupWindow): connect Claude Code with a preview of the exact change ----

    void BuildAgents(StackPanel page)
    {
        Header(page, "Agents", "Connect your AI coding agents so Pengu can show what they do and answer their questions.");
        var installer = Pengu.Platform.Agents.ClaudeHookInstaller.Standard(Program.BundledHelperPath());
        var g = Group(page, "Claude Code", caption:
            "Connecting adds Pengu's hooks to Claude Code's settings.json (only entries for pengu-hook; everything else is kept, " +
            "and a dated backup is made first). Claude Code sessions started after that, in a terminal, an IDE or the Claude desktop " +
            "app, send their events to Pengu, and permission requests and questions also appear on Pengu's card. If Pengu is not " +
            "running, Claude Code works exactly as before.");
        var status = new TextBlock { FontWeight = Microsoft.UI.Text.FontWeights.SemiBold };
        var paths = new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush"),
            Text = $"Settings: {installer.SettingsPath}\nHelper: {installer.StableHelperPath}" };
        var warn = new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xC0, 0x6A, 0x00)) };
        var connect = new Button { Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        var disconnect = new Button { Content = "Disconnect..." };
        var result = new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap };
        void Refresh()
        {
            try
            {
                var r = installer.GetReport();
                status.Text = r.Status switch
                {
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.Connected => "Connected",
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.NeedsUpdate => "Connected, needs an update",
                    _ => "Not connected",
                };
                connect.Content = r.Status == Pengu.Platform.Agents.ClaudeHookInstaller.Status.NotConnected ? "Connect..." : "Update...";
                connect.IsEnabled = r.Status != Pengu.Platform.Agents.ClaudeHookInstaller.Status.Connected;
                disconnect.IsEnabled = r.Status != Pengu.Platform.Agents.ClaudeHookInstaller.Status.NotConnected;
                warn.Text = r.CoucouPresent ? "Coucou's hooks are also installed. Pengu never changes them, but both apps will react to Claude Code." : "";
                warn.Visibility = r.CoucouPresent ? Visibility.Visible : Visibility.Collapsed;
            }
            catch (Exception e)
            {
                status.Text = "Can't read the settings";
                warn.Text = e.Message; warn.Visibility = Visibility.Visible;
                connect.IsEnabled = disconnect.IsEnabled = false;
            }
        }
        connect.Click += async (_, _) => await RunInstaller(installer, Pengu.Platform.Agents.ClaudeHookInstaller.Action.Install, result, Refresh);
        disconnect.Click += async (_, _) => await RunInstaller(installer, Pengu.Platform.Agents.ClaudeHookInstaller.Action.Uninstall, result, Refresh);
        Add(g, status);
        Add(g, paths);
        Add(g, warn);
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        row.Children.Add(connect);
        row.Children.Add(disconnect);
        Add(g, row);
        Add(g, result);
        Refresh();

        var later = Group(page, "Codex and Antigravity");
        Add(later, new TextBlock { Text = "Coming next: Pengu will connect these the same way once Claude Code works on Windows.", TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush") });
    }

    /// <summary>Preview dialog with the exact change, then apply on "Connect" / "Disconnect" (Mac: SetupWindow).</summary>
    async Task RunInstaller(Pengu.Platform.Agents.ClaudeHookInstaller installer, Pengu.Platform.Agents.ClaudeHookInstaller.Action action,
                            TextBlock result, Action refresh)
    {
        bool install = action == Pengu.Platform.Agents.ClaudeHookInstaller.Action.Install;
        Pengu.Platform.Agents.ClaudeHookInstaller.Preview pv;
        try { pv = installer.MakePreview(action); }
        catch (Exception e) { result.Text = e.Message; return; }
        if (!pv.HasChanges)
        {
            if (!install) installer.Apply(pv);
            result.Text = install ? "Already up to date. Nothing was written." : "Nothing to remove.";
            refresh();
            return;
        }
        var lines = new StackPanel();
        foreach (var d in pv.Diff)
        {
            var (prefix, color) = d.Kind switch
            {
                Pengu.Platform.Agents.ClaudeHookInstaller.DiffKind.Added => ("+ ", Windows.UI.Color.FromArgb(40, 0x22, 0xA0, 0x55)),
                Pengu.Platform.Agents.ClaudeHookInstaller.DiffKind.Removed => ("- ", Windows.UI.Color.FromArgb(40, 0xE0, 0x3E, 0x3E)),
                Pengu.Platform.Agents.ClaudeHookInstaller.DiffKind.Gap => ("", Microsoft.UI.Colors.Transparent),
                _ => ("  ", Microsoft.UI.Colors.Transparent),
            };
            lines.Children.Add(new Border { Background = new SolidColorBrush(color), Child = new TextBlock { Text = prefix + d.Text, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 11.5 } });
        }
        var body = new StackPanel { Spacing = 10, MaxWidth = 640 };
        body.Children.Add(new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            Text = (install
                ? (pv.WillCreateFile ? $"Pengu will create {installer.SettingsPath} with its hooks, and copy the helper to {installer.StableHelperPath}."
                                     : $"Pengu will change {installer.SettingsPath} as shown below. A dated backup is made first.")
                : $"Pengu will remove its own hook entries from {installer.SettingsPath} as shown below. A dated backup is made first.")
                + (install ? " Claude Code sessions started after this will report to Pengu." : ""),
        });
        body.Children.Add(new Border
        {
            CornerRadius = new CornerRadius(6), Padding = new Thickness(8), Background = Res("SubtleFillColorSecondaryBrush"),
            Child = new ScrollViewer { MaxHeight = 360, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto, Content = lines },
        });
        var dialog = new ContentDialog
        {
            XamlRoot = win.Content.XamlRoot,
            Title = install ? "Connect Claude Code" : "Disconnect Claude Code",
            Content = body,
            PrimaryButtonText = install ? "Connect" : "Disconnect",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,   // nothing is written unless the user clicks the action
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) { result.Text = "Cancelled. Nothing was written."; return; }
        try
        {
            var r = installer.Apply(pv);
            result.Text = (install ? "Connected." : "Disconnected.")
                + (r.Backup != null ? $" Backup: {r.Backup}" : r.CreatedFile ? " (settings.json was created)" : "")
                + (install ? " Start a new Claude Code session to use it." : "");
            Console.WriteLine($"\nagents: Claude Code {(install ? "connected" : "disconnected")}; backup {r.Backup ?? "none"}");
        }
        catch (Exception e) { result.Text = e.Message; }
        refresh();
    }

    static void BuildAbout(StackPanel page)
    {
        Header(page, "About");
        var sp = new StackPanel { Spacing = 8 };
        sp.Children.Add(new TextBlock { Text = "Pengu for Windows", FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        string ver = typeof(PanelHost).Assembly.GetName().Version?.ToString(3) ?? "dev";
        sp.Children.Add(new TextBlock { Text = $"Version {ver} (development build). A native port of the Mac app: the penguin, its walking, " +
            "throwing and naps are here; agent cards, chat, reactions, outfits and sounds come in the next phases.", TextWrapping = TextWrapping.Wrap });
        sp.Children.Add(new TextBlock { Text = "MIT licence. Uses the Windows App SDK (Microsoft licence) and Vortice.Windows (MIT).", TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush") });
        var link = new HyperlinkButton { Content = "github.com/charchilnama/pengu", NavigateUri = new Uri("https://github.com/charchilnama/pengu"), Padding = new Thickness(0) };
        sp.Children.Add(link);
        page.Children.Add(new Border
        {
            Child = sp, Padding = new Thickness(16), CornerRadius = new CornerRadius(8),
            Background = Res("CardBackgroundFillColorDefaultBrush"), BorderBrush = Res("CardStrokeColorDefaultBrush"), BorderThickness = new Thickness(1),
        });
    }
}
