using Microsoft.UI.Input;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Pengu.Core.Music;
using Pengu.Core.Recap;
using Pengu.Core.Shortcuts;
using Pengu.Core.Sound;
using Windows.System;
using Windows.UI.Core;

namespace Pengu.Pet;

// Phase 6 panel pages (Mac: HomePage.swift, RecapViews.swift RecapPage + RecapSettingsSection, and the General page's
// MusicSettingsSection, SoundSettingsSection and ShortcutsSettingsSection). Controls read Phase6.Snapshot (published by
// the pet thread) and post changes to the pet thread through the bridge.
internal sealed partial class PanelWindow
{
    static Phase6Snapshot? P6 => Phase6.Snapshot;

    void Post6(Action a) => bridge.Post(a);

    /// <summary>A toggle that follows the phase 6 snapshot; <paramref name="enabled"/> greys it out (Mac .disabled).</summary>
    ToggleSwitch Toggle6(StackPanel group, string label, Func<Phase6Snapshot, bool> get, Action<bool> set, Func<Phase6Snapshot, bool>? enabled = null)
    {
        var t = new ToggleSwitch { OnContent = label, OffContent = label };
        t.Toggled += (_, _) => { if (!updating) set(t.IsOn); };
        refreshers.Add(_ =>
        {
            if (P6 is not { } s) return;
            bool v = get(s); if (t.IsOn != v) t.IsOn = v;
            bool en = enabled?.Invoke(s) ?? true; if (t.IsEnabled != en) t.IsEnabled = en;
        });
        Add(group, t);
        return t;
    }

    StackPanel Group6(StackPanel page, string title, Action? reset, string? caption = null)
    {
        var g = Group(page, title, null, caption);
        if (reset != null && g.Children[0] is Grid head)
        {
            var r = new HyperlinkButton { Content = "Reset to defaults", FontSize = 12, Padding = new Thickness(4, 0, 4, 0) };
            r.Click += (_, _) => reset();
            Grid.SetColumn(r, 1);
            head.Children.Add(r);
        }
        return g;
    }

    TextBlock StatusLine(StackPanel group, string glyph, Func<Phase6Snapshot, string> text)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        row.Children.Add(new FontIcon { Glyph = glyph, FontSize = 13, Foreground = Res("TextFillColorSecondaryBrush") });
        var tb = new TextBlock { FontSize = 12, Foreground = Res("TextFillColorSecondaryBrush") };
        row.Children.Add(tb);
        refreshers.Add(_ => { if (P6 is { } s) { string v = text(s); if (tb.Text != v) tb.Text = v; } });
        Add(group, row);
        return tb;
    }

    // ---- Home (Mac HomePage) ----

    void BuildHome(StackPanel page)
    {
        Header(page, "Pengu", "Your desktop penguin and AI agent watcher");

        var pg = Group(page, "Pet");
        var petRow = new Grid { ColumnSpacing = 8 };
        petRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        petRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        petRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var petState = new TextBlock { VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") };
        var showBtn = new Button();
        var sleepBtn = new Button();
        showBtn.Click += (_, _) => Post6(() => Program.Pet!.SetVisible(!Program.Pet.IsVisible));
        sleepBtn.Click += (_, _) => Post6(() => { var p = Program.Pet!; if (p.IsSleeping) p.WakeUp(); else p.SleepNow(); });
        Grid.SetColumn(showBtn, 1); Grid.SetColumn(sleepBtn, 2);
        petRow.Children.Add(petState); petRow.Children.Add(showBtn); petRow.Children.Add(sleepBtn);
        Add(pg, petRow);
        refreshers.Add(s =>
        {
            petState.Text = s.Visible ? (s.Sleeping ? "Asleep" : "Awake") : "Hidden";
            showBtn.Content = s.Visible ? "Hide Pengu" : "Show Pengu";
            sleepBtn.Content = s.Sleeping ? "Wake up" : "Put to sleep";
            sleepBtn.IsEnabled = s.Visible;
        });

        var ag = Group(page, "AI agents");
        var connRow = new Grid { ColumnSpacing = 8 };
        connRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        connRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        connRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var dot = new Microsoft.UI.Xaml.Shapes.Ellipse { Width = 8, Height = 8, VerticalAlignment = VerticalAlignment.Center };
        var connText = new TextBlock { VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") };
        var connBtn = new Button();
        connBtn.Click += (_, _) => SelectPage("agents");
        Grid.SetColumn(connText, 1); Grid.SetColumn(connBtn, 2);
        connRow.Children.Add(dot); connRow.Children.Add(connText); connRow.Children.Add(connBtn);
        Add(ag, connRow);
        var waitRow = new Grid { ColumnSpacing = 8 };
        waitRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        waitRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var waitText = new TextBlock { VerticalAlignment = VerticalAlignment.Center };
        var openCard = new Button { Content = "Open agent card" };
        openCard.Click += (_, _) => AgentCard.Toggle();
        Grid.SetColumn(openCard, 1);
        waitRow.Children.Add(waitText); waitRow.Children.Add(openCard);
        Add(ag, waitRow);
        var coucou = new TextBlock { Text = "Coucou is also connected: approvals may be asked twice. Use one app at a time.", FontSize = 12,
                                     TextWrapping = TextWrapping.Wrap, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x8A, 0x00)), Visibility = Visibility.Collapsed };
        Add(ag, coucou);
        double lastReport = -1;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        refreshers.Add(_ =>
        {
            var c = AgentCard.Current;
            int waiting = c.PendingCount;
            waitText.Text = (waiting > 0 ? $"{waiting} request{(waiting == 1 ? "" : "s")} waiting for you" : "Nothing waiting")
                            + $" · {c.Sessions.Count} session{(c.Sessions.Count == 1 ? "" : "s")}";
            waitText.Foreground = waiting > 0 ? new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x8A, 0x00)) : Res("TextFillColorSecondaryBrush");
            if (lastReport >= 0 && sw.Elapsed.TotalSeconds - lastReport < 2) return;   // the file check, every 2 s
            lastReport = sw.Elapsed.TotalSeconds;
            try
            {
                var r = Pengu.Platform.Agents.ClaudeHookInstaller.Standard(Program.BundledHelperPath()).GetReport();
                var st = r.Status;
                dot.Fill = new SolidColorBrush(st switch
                {
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.Connected => Windows.UI.Color.FromArgb(255, 0x22, 0xA0, 0x55),
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.NeedsUpdate => Windows.UI.Color.FromArgb(255, 0xFF, 0xA7, 0x26),
                    _ => Windows.UI.Color.FromArgb(255, 0x88, 0x88, 0x88),
                });
                connText.Text = st switch
                {
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.Connected => "Claude Code is connected",
                    Pengu.Platform.Agents.ClaudeHookInstaller.Status.NeedsUpdate => "Claude Code hooks need an update",
                    _ => "Claude Code is not connected",
                };
                connBtn.Content = st == Pengu.Platform.Agents.ClaudeHookInstaller.Status.Connected ? "Review hooks..." : "Connect Claude Code...";
                coucou.Visibility = r.CoucouPresent ? Visibility.Visible : Visibility.Collapsed;
            }
            catch { connText.Text = "Claude Code status unknown"; }
        });

        // Reactions (phase 5 adds the page; the group shows once it exists).
        if (nav.MenuItems.OfType<NavigationViewItem>().Any(i => i.Tag as string == "reactions"))
        {
            var rg = Group(page, "Reactions");
            var rr = new Grid();
            rr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            rr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            rr.Children.Add(new TextBlock { Text = "Reactions to preview and rate", VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
            var ob = new Button { Content = "Open Reactions" };
            ob.Click += (_, _) => SelectPage("reactions");
            Grid.SetColumn(ob, 1);
            rr.Children.Add(ob);
            Add(rg, rr);
        }
    }

    void SelectPage(string tag)
    {
        var item = nav.MenuItems.OfType<NavigationViewItem>().FirstOrDefault(i => i.Tag as string == tag);
        if (item != null) nav.SelectedItem = item;
    }

    // ---- General page sections (Mac MusicSettingsSection, SoundSettingsSection, ShortcutsSettingsSection) ----

    void BuildGeneralPhase6(StackPanel page)
    {
        // Dictation (D7): Windows voice typing, no audio leaves the PC through Pengu.
        var dict = Group(page, "Dictation", caption:
            "Pengu has no microphone button on Windows yet. Windows voice typing works in Pengu's chat box like in any text field: " +
            "it is Windows' own feature, and its privacy settings (Settings > Privacy & security > Speech) apply.");
        Add(dict, new TextBlock { Text = "Press Win+H to dictate into the chat box.", TextWrapping = TextWrapping.Wrap });

        // Music
        var mu = Group(page, "Music", caption:
            "Pengu watches the media sessions of music apps (Spotify, Media Player, Apple Music, iTunes, VLC, foobar2000, MusicBee, AIMP); no permission is needed. " +
            "\"Any audio\" also counts other media (browsers, video) and any other app playing sound, so a call or a video can also make Pengu dance. " +
            "\"Dance to the beat\" listens to this PC's sound output only while music plays, analyses it live to find the tempo, and never records or sends it anywhere. " +
            "Without it Pengu uses the simple dance. \"Groove\" lets him bob and sway to the music while he walks, sits or pauses (and walk a little more eagerly); it is much smaller with Reduce motion.");
        Toggle6(mu, "Dance to music", s => s.Music.Dance, v => Post6(() => Phase6.SetMusic(m => m with { Dance = v })));
        Toggle6(mu, "Dance to the beat", s => s.Music.Beat, v => Post6(() => Phase6.SetMusic(m => m with { Beat = v })), s => s.Music.Dance);
        Toggle6(mu, "Groove while walking and resting", s => s.Music.Groove, v => Post6(() => Phase6.SetMusic(m => m with { Groove = v })), s => s.Music.Dance);
        StatusLine(mu, "", s => s.BeatStatus);
        Toggle6(mu, "Also dance to any audio (browser, video, other players)", s => s.Music.AnyAudio, v => Post6(() => Phase6.SetMusic(m => m with { AnyAudio = v })), s => s.Music.Dance);
        StatusLine(mu, "", s => s.MusicStatus);

        // Sounds
        var so = Group6(page, "Sounds", () => Post6(() => Phase6.SetSound(new SoundPrefs())),
            "Small sounds made by Pengu itself, quiet by default. They stay silent while this PC's sound is muted, while music plays, while Pengu sleeps, " +
            "and in quiet hours. If \"Dance to music\" is off, Pengu cannot tell that music is playing.");
        Toggle6(so, "Play sounds", s => s.Sound.Enabled, v => Post6(() => Phase6.SetSound(p => p with { Enabled = v })));
        var vol = new Slider { Minimum = 0, Maximum = 100, StepFrequency = 1, VerticalAlignment = VerticalAlignment.Center };
        var volText = new TextBlock { VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Right, Foreground = Res("TextFillColorSecondaryBrush") };
        vol.ValueChanged += (_, e) => { volText.Text = $"{(int)Math.Round(e.NewValue)} %"; if (!updating) { double v = e.NewValue / 100; Post6(() => Phase6.SetSound(p => p with { Volume = v })); } };
        refreshers.Add(_ =>
        {
            if (P6 is not { } s) return;
            double v = s.Sound.Volume * 100; if (Math.Abs(vol.Value - v) > 0.5) vol.Value = v;
            volText.Text = $"{(int)Math.Round(v)} %"; vol.IsEnabled = s.Sound.Enabled;
        });
        Add(so, Row("Volume", vol, volText));
        CategoryRow(so, "Agent: finished chime, attention tone, error blip", SoundCategory.Agent, s => s.Sound.Agent, (p, v) => p with { Agent = v });
        CategoryRow(so, "Pet: click chirp, love chirp, celebrate pop", SoundCategory.Pet, s => s.Sound.Pet, (p, v) => p with { Pet = v });
        CategoryRow(so, "Effects: throw whoosh, landing and wall thuds", SoundCategory.Effects, s => s.Sound.Effects, (p, v) => p with { Effects = v });
        Toggle6(so, "Tiny footstep taps while walking", s => s.Sound.Steps, v => Post6(() => Phase6.SetSound(p => p with { Steps = v })), s => s.Sound.Enabled && s.Sound.Pet);
        Toggle6(so, "Quiet hours", s => s.Sound.Quiet.Enabled, v => Post6(() => Phase6.SetSound(p => p with { Quiet = p.Quiet with { Enabled = v } })), s => s.Sound.Enabled);
        var hours = Enumerable.Range(0, 24).ToArray();
        var from = new ComboBox { MinWidth = 96 }; var to = new ComboBox { MinWidth = 96 };
        foreach (int h in hours) { from.Items.Add($"{h:00}:00"); to.Items.Add($"{h:00}:00"); }
        from.SelectionChanged += (_, _) => { if (!updating && from.SelectedIndex >= 0) { int h = from.SelectedIndex; Post6(() => Phase6.SetSound(p => p with { Quiet = p.Quiet with { StartMinute = h * 60 } })); } };
        to.SelectionChanged += (_, _) => { if (!updating && to.SelectedIndex >= 0) { int h = to.SelectedIndex; Post6(() => Phase6.SetSound(p => p with { Quiet = p.Quiet with { EndMinute = h * 60 } })); } };
        var qrow = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        qrow.Children.Add(new TextBlock { Text = "From", VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
        qrow.Children.Add(from);
        qrow.Children.Add(new TextBlock { Text = "to", VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
        qrow.Children.Add(to);
        refreshers.Add(_ =>
        {
            if (P6 is not { } s) return;
            qrow.Visibility = s.Sound.Quiet.Enabled ? Visibility.Visible : Visibility.Collapsed;
            int a = s.Sound.Quiet.StartMinute / 60, b = s.Sound.Quiet.EndMinute / 60;
            if (from.SelectedIndex != a) from.SelectedIndex = a;
            if (to.SelectedIndex != b) to.SelectedIndex = b;
            qrow.Opacity = s.Sound.Enabled ? 1 : 0.5; from.IsEnabled = to.IsEnabled = s.Sound.Enabled;
        });
        Add(so, qrow);

        // Shortcuts
        var sc = Group6(page, "Shortcuts", () => Post6(Phase6.ShortcutsReset),
            "Works from any app, no permission needed. Click a box, then press the keys (Esc cancels, Backspace or Delete clears). " +
            "A shortcut needs Ctrl or Alt (F-keys work alone). Approve and deny only act while a permission card is waiting, and stay off until you record a key.");
        foreach (var a in ShortcutActions.All) ShortcutRow(sc, a);
    }

    void CategoryRow(StackPanel group, string label, SoundCategory cat, Func<Phase6Snapshot, bool> get, Func<SoundPrefs, bool, SoundPrefs> set)
    {
        var g = new Grid { ColumnSpacing = 8 };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var t = new ToggleSwitch { OnContent = label, OffContent = label };
        t.Toggled += (_, _) => { if (!updating) { bool v = t.IsOn; Post6(() => Phase6.SetSound(p => set(p, v))); } };
        var preview = new Button { Content = "Preview", Padding = new Thickness(10, 3, 10, 4), FontSize = 12, VerticalAlignment = VerticalAlignment.Center };
        preview.Click += (_, _) => Post6(() => Phase6.Preview(cat));
        Grid.SetColumn(preview, 1);
        g.Children.Add(t); g.Children.Add(preview);
        refreshers.Add(_ =>
        {
            if (P6 is not { } s) return;
            bool v = get(s); if (t.IsOn != v) t.IsOn = v;
            t.IsEnabled = s.Sound.Enabled;
        });
        Add(group, g);
    }

    void ShortcutRow(StackPanel group, ShortcutAction action)
    {
        var col = new StackPanel { Spacing = 3 };
        var g = new Grid { ColumnSpacing = 6 };
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        g.Children.Add(new TextBlock { Text = action.Title(), VerticalAlignment = VerticalAlignment.Center });
        var rec = new Button { MinWidth = 150, Padding = new Thickness(10, 4, 10, 5) };
        AutomationProperties(rec, $"Shortcut for {action.Title()}");
        var clear = new Button { Content = new FontIcon { Glyph = "", FontSize = 11 }, Padding = new Thickness(6), MinWidth = 0, MinHeight = 0 };
        ToolTipService.SetToolTip(clear, "Clear this shortcut");
        AutomationProperties(clear, $"Clear the shortcut for {action.Title()}");
        Grid.SetColumn(rec, 1); Grid.SetColumn(clear, 2);
        g.Children.Add(rec); g.Children.Add(clear);
        var note = new TextBlock { FontSize = 11, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x8A, 0x00)), TextWrapping = TextWrapping.Wrap, Visibility = Visibility.Collapsed };
        col.Children.Add(g); col.Children.Add(note);
        bool recordingHere = false;
        rec.Click += (_, _) =>
        {
            if (recordingHere) Post6(Phase6.ShortcutEnd); else Post6(() => Phase6.ShortcutBegin(action));
        };
        rec.PreviewKeyDown += (_, e) =>
        {
            if (!recordingHere) return;
            uint vk = (uint)e.Key;
            bool Down(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(CoreVirtualKeyStates.Down);
            uint mods = (Down(VirtualKey.Control) ? ShortcutMods.Ctrl : 0) | (Down(VirtualKey.Menu) ? ShortcutMods.Alt : 0)
                      | (Down(VirtualKey.Shift) ? ShortcutMods.Shift : 0) | (Down(VirtualKey.LeftWindows) || Down(VirtualKey.RightWindows) ? ShortcutMods.Win : 0);
            e.Handled = true;
            Post6(() => Phase6.ShortcutKey(vk, mods));
        };
        rec.LostFocus += (_, _) => { if (recordingHere) Post6(Phase6.ShortcutEnd); };   // clicking away cancels
        clear.Click += (_, _) => Post6(() => Phase6.ShortcutClear(action));
        refreshers.Add(_ =>
        {
            if (P6 is not { } s) return;
            recordingHere = s.Recording == action;
            var combo = s.Shortcuts.GetValueOrDefault(action);
            string text = recordingHere ? "Press keys..." : combo?.Display ?? "Not set";
            if (rec.Content as string != text) rec.Content = text;
            rec.BorderBrush = recordingHere ? Res("AccentFillColorDefaultBrush") : Res("ControlElevationBorderBrush");
            clear.Visibility = combo != null && !recordingHere ? Visibility.Visible : Visibility.Collapsed;
            string? n = s.ShortcutNotes.GetValueOrDefault(action);
            note.Text = n ?? "";
            note.Visibility = n != null ? Visibility.Visible : Visibility.Collapsed;
        });
        Add(group, col);
    }

    static void AutomationProperties(FrameworkElement e, string name) => Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(e, name);

    // ---- Recap (Mac RecapPage + RecapStatsBody + RecapSettingsSection) ----

    RecapRange recapRange = RecapRange.Today;

    void BuildRecap(StackPanel page)
    {
        Header(page, "Recap", "What your agents did, kept privately on this PC");
        var seg = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 0 };
        var todayBtn = new Microsoft.UI.Xaml.Controls.Primitives.ToggleButton { Content = "Today", MinWidth = 110 };
        var weekBtn = new Microsoft.UI.Xaml.Controls.Primitives.ToggleButton { Content = "This week", MinWidth = 110 };
        todayBtn.Click += (_, _) => { recapRange = RecapRange.Today; ShowPage("recap"); };
        weekBtn.Click += (_, _) => { recapRange = RecapRange.Week; ShowPage("recap"); };
        todayBtn.IsChecked = recapRange == RecapRange.Today; weekBtn.IsChecked = recapRange == RecapRange.Week;
        seg.Children.Add(todayBtn); seg.Children.Add(weekBtn);
        page.Children.Add(seg);

        var off = new TextBlock { Text = "Recap is off, so nothing new is being recorded.", FontSize = 12, Foreground = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 0xE0, 0x8A, 0x00)) };
        page.Children.Add(off);
        var summary = new TextBlock { FontSize = 16, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap };
        page.Children.Add(summary);

        var tiles = new Grid { ColumnSpacing = 10 };
        for (int i = 0; i < 4; i++) tiles.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var tileValues = new TextBlock[4];
        string[] tileTitles = ["Tasks finished", "Working time", "Streak", "Errors"];
        for (int i = 0; i < 4; i++)
        {
            var sp = new StackPanel { Spacing = 4 };
            tileValues[i] = new TextBlock { FontSize = 20, FontWeight = Microsoft.UI.Text.FontWeights.Bold };
            sp.Children.Add(tileValues[i]);
            sp.Children.Add(new TextBlock { Text = tileTitles[i], FontSize = 11.5, Foreground = Res("TextFillColorSecondaryBrush") });
            var b = new Border { Child = sp, Padding = new Thickness(12), CornerRadius = new CornerRadius(12), Background = Res("CardBackgroundFillColorSecondaryBrush") };
            Grid.SetColumn(b, i);
            tiles.Children.Add(b);
        }
        page.Children.Add(tiles);

        StackPanel? bars = recapRange == RecapRange.Week ? Group(page, "Tasks per day") : null;
        var barGrid = new Grid { ColumnSpacing = 8, Height = 88 };
        if (bars != null) Add(bars, barGrid);

        var details = Group(page);
        TextBlock DetailRow(string title)
        {
            var g = new Grid();
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            g.Children.Add(new TextBlock { Text = title, Foreground = Res("TextFillColorSecondaryBrush") });
            var v = new TextBlock { TextTrimming = TextTrimming.CharacterEllipsis };
            Grid.SetColumn(v, 1);
            g.Children.Add(v);
            Add(details, g);
            return v;
        }
        var busiest = DetailRow("Busiest project");
        var longest = DetailRow("Longest task");
        var sessions = DetailRow("Sessions");
        var perms = DetailRow("Permissions");

        var tools = Group(page, "Tools used");
        var toolList = new StackPanel { Spacing = 6 };
        Add(tools, toolList);

        // settings (Mac RecapSettingsSection)
        var set = Group6(page, "Recap settings", () => Post6(Phase6.ResetRecapPrefs),
            "Privacy: the recap stores only times, counts, durations, tool kinds (read, edit, run...) and project folder names, in " +
            "%APPDATA%\\Pengu\\recap.json. It never stores your prompts, the agent's replies, commands, file paths, file contents or secrets, " +
            "and nothing is sent anywhere or summarised by an AI. Data older than 30 days is dropped automatically.");
        Toggle6(set, "Keep a recap of agent activity", s => s.Recap.Enabled, v => Post6(() => Phase6.SetRecap(enabled: v)));
        Toggle6(set, "Show Pengu's recap card once a day, on the first interaction in the evening", s => s.Recap.DailyCard,
                v => Post6(() => Phase6.SetRecap(dailyCard: v)), s => s.Recap.Enabled);
        var countRow = new Grid();
        countRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        countRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var count = new TextBlock { VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") };
        var clearBtn = new Button { Content = "Clear recap data..." };
        clearBtn.Click += async (_, _) =>
        {
            var dlg = new ContentDialog
            {
                Title = "Clear all recap data?", Content = "This deletes the recap file. It cannot be undone.",
                PrimaryButtonText = "Clear recap data", CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close,
                XamlRoot = win.Content.XamlRoot,
            };
            if (await dlg.ShowAsync() == ContentDialogResult.Primary) Post6(Phase6.ClearRecap);
        };
        Grid.SetColumn(clearBtn, 1);
        countRow.Children.Add(count); countRow.Children.Add(clearBtn);
        Add(set, countRow);

        string lastKey = "";
        refreshers.Add(_ =>
        {
            if (P6 is not { } p) return;
            var s = recapRange == RecapRange.Today ? p.Today : p.Week;
            off.Visibility = p.Recap.Enabled ? Visibility.Collapsed : Visibility.Visible;
            count.Text = $"{p.RecapEvents} events stored on this PC";
            clearBtn.IsEnabled = p.RecapEvents > 0;
            string key = $"{p.RecapEvents}|{s.Tasks}|{s.WorkSeconds}|{s.ToolTotal}|{s.Errors}|{s.StreakDays}|{s.Approved}|{s.Denied}|{s.Sessions}|{s.Days.Count}";
            if (key == lastKey) return;
            lastKey = key;
            summary.Text = RecapText.Summary(s);
            tileValues[0].Text = $"{s.Tasks}";
            tileValues[1].Text = s.WorkSeconds >= 60 ? RecapText.Duration(s.WorkSeconds) : "-";
            tileValues[2].Text = s.StreakDays > 0 ? $"{s.StreakDays} day{(s.StreakDays == 1 ? "" : "s")}" : "-";
            tileValues[3].Text = $"{s.Errors}";
            busiest.Text = s.TopProject is { } b ? $"{b.Project} ({RecapText.Plural(b.Tasks, "task", "tasks")})" : "-";
            longest.Text = s.LongestTask is { } l ? RecapText.Duration(l.Seconds) + (l.Project is { } lp ? $" in {lp}" : "") : "-";
            sessions.Text = $"{s.Sessions}";
            perms.Text = $"{s.Approved} approved, {s.Denied} denied";
            if (bars != null)
            {
                barGrid.Children.Clear(); barGrid.ColumnDefinitions.Clear();
                int top = Math.Max(1, s.Days.Count > 0 ? s.Days.Max(d => d.Tasks) : 1);
                for (int i = 0; i < s.Days.Count; i++)
                {
                    var d = s.Days[i];
                    barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    var col = new StackPanel { Spacing = 4, VerticalAlignment = VerticalAlignment.Bottom };
                    col.Children.Add(new TextBlock { Text = $"{d.Tasks}", FontSize = 10.5, HorizontalAlignment = HorizontalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
                    var bar = new Border { Height = Math.Max(4, 54.0 * d.Tasks / top), CornerRadius = new CornerRadius(4), Background = Res("AccentFillColorDefaultBrush"), Opacity = d.Tasks > 0 ? 0.8 : 0.15 };
                    col.Children.Add(bar);
                    col.Children.Add(new TextBlock { Text = TimeZoneInfo.ConvertTime(d.Start, TimeZoneInfo.Local).ToString("ddd"), FontSize = 10.5, HorizontalAlignment = HorizontalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
                    Grid.SetColumn(col, i);
                    barGrid.Children.Add(col);
                }
            }
            toolList.Children.Clear();
            var items = Enum.GetValues<RecapToolKind>().Where(k => s.ToolsByKind.ContainsKey(k)).Select(k => (k, n: s.ToolsByKind[k])).OrderByDescending(x => x.n).ToList();
            if (items.Count == 0) toolList.Children.Add(new TextBlock { Text = "No tool use recorded.", Foreground = Res("TextFillColorSecondaryBrush") });
            int max = Math.Max(1, items.Count > 0 ? items[0].n : 1);
            foreach (var (k, n) in items)
            {
                var g = new Grid { ColumnSpacing = 8 };
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(60) });
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(44) });
                g.Children.Add(new TextBlock { Text = k.Title() });
                var track = new Grid { VerticalAlignment = VerticalAlignment.Center };
                track.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(n, GridUnitType.Star) });
                track.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(max - n, GridUnitType.Star) });
                track.Children.Add(new Border { Height = 8, MinWidth = 3, CornerRadius = new CornerRadius(3), Background = Res("AccentFillColorDefaultBrush"), Opacity = 0.7 });
                Grid.SetColumn(track, 1);
                var num = new TextBlock { Text = $"{n}", HorizontalAlignment = HorizontalAlignment.Right, Foreground = Res("TextFillColorSecondaryBrush") };
                Grid.SetColumn(num, 2);
                g.Children.Add(track); g.Children.Add(num);
                toolList.Children.Add(g);
            }
        });
    }
}
