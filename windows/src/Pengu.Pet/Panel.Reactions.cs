using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using Pengu.Core;
using Pengu.Core.Outfits;
using Pengu.Core.Reactions;

namespace Pengu.Pet;

// Phase 5 panel pages: the Reactions page (Mac ReactionsPage.swift) and the Wardrobe section of the Pet page
// (Mac OutfitSection.swift), both with the live preview stage (Panel.Stage.cs).
internal sealed partial class PanelWindow
{
    PanelStage? stage;
    static readonly Windows.UI.Color Accent = Windows.UI.Color.FromArgb(255, 0xFF, 0xA7, 0x26);   // #FFA726, Pengu's orange

    static readonly Dictionary<string, string> Blurbs = new()
    {
        ["love"] = "Happy eyes, dreamy head tilt, two heartbeat pulses.",
        ["wink"] = "A cheeky head tilt, squint and a flipper flick.",
        ["stretch"] = "Rises on its toes, arms up, big yawn, relaxed settle.",
        ["tired"] = "Droopy eyes, nodding head, a long sigh (rate limit).",
        ["dance"] = "Hip sway, alternating feet, head bobbing to a beat.",
        ["celebrate"] = "Crouch, big jump with flippers up, second hop, proud pose.",
        ["shiver"] = "A comedic cold shiver, chattering beak, big shake-off.",
        ["surprised"] = "Startle jump, wide eyes, flippers out, frozen beat.",
        ["head-scratch"] = "A puzzled head scratch with a “hmm”.",
        ["waiting"] = "Impatient weight shifting, looks around, a small sigh.",
        ["thinking"] = "Tilted head, looks up, a little “aha!”.",
        ["typing"] = "Taps with both flippers, eyes reading left to right.",
    };

    /// <summary>The shared preview penguin, created on first use and freed when the panel closes (Mac PenguinStage.release).</summary>
    PanelStage Stage()
    {
        if (stage != null) return stage;
        stage = new PanelStage();
        win.AppWindow.Closing += (_, _) => { stage?.Dispose(); stage = null; };
        return stage;
    }

    static Brush Solid(Windows.UI.Color c) => new SolidColorBrush(c);

    // ---- Reactions page ----

    /// <summary>Stage on the left (stays put), cards scroll on the right.</summary>
    void ShowReactions()
    {
        var grid = new Grid { ColumnSpacing = 6 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

        var left = new StackPanel { Spacing = 10, Width = 312, Padding = new Thickness(22, 22, 6, 22) };
        var st = Stage();
        left.Children.Add(st.MakeView(PanelStage.ReactionsSize, wardrobe: false));
        left.Children.Add(new TextBlock
        {
            Text = "Click Pengu to poke it. Move your mouse over it and it follows you.", FontSize = 11, TextWrapping = TextWrapping.Wrap,
            TextAlignment = TextAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush"),
        });
        var toggles = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center };
        ToggleButton Tb(string label, Func<bool> get, Action<bool> set)
        {
            var b = new ToggleButton { Content = label, IsChecked = get(), FontSize = 12 };
            b.Click += (_, _) => set(b.IsChecked == true);
            toggles.Children.Add(b);
            return b;
        }
        Tb("Sleep", () => st.Sleeping, v => st.Sleeping = v);
        Tb("Walk", () => st.Walking, v => st.Walking = v);
        Tb("Sit", () => st.Sitting, v => st.Sitting = v);
        var dir = new Button { Content = st.FacingRight ? "→" : "←", FontSize = 12 };
        ToolTipService.SetToolTip(dir, "Walking direction");
        dir.Click += (_, _) => { st.FacingRight = !st.FacingRight; dir.Content = st.FacingRight ? "→" : "←"; };
        toggles.Children.Add(dir);
        left.Children.Add(toggles);
        var desk = new CheckBox { Content = "Also play on the desktop Pengu", IsChecked = ReactionFeedback.AlsoOnDesktop, FontSize = 12 };
        desk.Click += (_, _) => ReactionFeedback.AlsoOnDesktop = desk.IsChecked == true;
        left.Children.Add(desk);
        grid.Children.Add(left);

        var right = new StackPanel { Spacing = 12, Padding = new Thickness(16, 22, 22, 22) };
        var head = new Grid();
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var hp = new StackPanel();
        Header(hp, "Reactions", "Play each one, then mark it Keep, Change or Drop.");
        head.Children.Add(hp);
        var copy = new Button { Content = "Copy my feedback", VerticalAlignment = VerticalAlignment.Top };
        ToolTipService.SetToolTip(copy, "Copies your Keep / Change / Drop notes as text to paste into the chat");
        copy.Click += async (_, _) =>
        {
            var dp = new Windows.ApplicationModel.DataTransfer.DataPackage();
            dp.SetText(ReactionFeedback.Summary());
            Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(dp);
            copy.Content = "Copied";
            await Task.Delay(1600);
            copy.Content = "Copy my feedback";
        };
        Grid.SetColumn(copy, 1);
        head.Children.Add(copy);
        right.Children.Add(head);

        foreach (var clip in ReactionCatalog.Shared.All) right.Children.Add(ReactionCard(clip, st));

        // PHASE 8: Mac ReactionsPage "Falls" and "Drag & throw" sections (FallCard).
        right.Children.Add(new TextBlock { Text = "Falls", FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Margin = new Thickness(0, 6, 0, 0) });
        right.Children.Add(new TextBlock
        {
            Text = "What Pengu does when you let go of it high above the floor (random pick). Preview them here.",
            FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush"),
        });
        foreach (var make in Pengu.Core.Effects.FallDirector.All)
        {
            var f = make();
            string name = "fall." + f.Id;
            right.Children.Add(SceneCard(f.Title, f.Duration, FallBlurbs.GetValueOrDefault(f.Id, ""), () =>
            {
                st.Play(name);
                if (ReactionFeedback.AlsoOnDesktop) bridge.Post(() => Program.Pet!.PlayReaction(name));
            }));
        }
        right.Children.Add(new TextBlock { Text = "Drag & throw", FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Margin = new Thickness(0, 6, 0, 0) });
        right.Children.Add(new TextBlock
        {
            Text = "What happens while you hold Pengu and when you let go fast. On the stage the window cannot fly, so the motion is simulated.",
            FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush"),
        });
        foreach (var (id, title, blurb) in DragScenes)
            right.Children.Add(SceneCard(title, null, blurb, () => st.Play(id)));

        var scroll = new ScrollViewer { Content = right };
        Grid.SetColumn(scroll, 1);
        grid.Children.Add(scroll);
        nav.Content = grid;
    }

    // PHASE 8: Mac ReactionsPage.fallBlurbs / dragScenes
    static readonly Dictionary<string, string> FallBlurbs = new()
    {
        ["cool"] = "Pilot chute, canopy opens, sunglasses glint, swings and lands.",
        ["plane"] = "A pilot penguin flies in, hooks a ring on its head and sets it down.",
        ["hat"] = "A propeller hat drops on, whirrs, lowers it, then pops off.",
        ["cape"] = "Crouch, launch, banking flight, hero pose and ta-da.",
    };

    static readonly (string Id, string Title, string Blurb)[] DragScenes =
    [
        ("drag.held", "Held", "Hangs by the scruff and swings. Low: surprised with a “!”. High or fast: worried, sweat, wind lines."),
        ("drag.dizzy", "Shake (dizzy)", "Shake it hard (4 quick reversals): spiral eyes and orbiting stars."),
        ("throw.fly", "Throw", "Spins, afterimages, speed lines, comet sparkles, “WHEE!”, bounces, then a dizzy get-up."),
        ("throw.rocket", "Rocket", "A very fast fling: flame, smoke, “ZOOM!”, hard “BONK!” landing."),
        ("throw.wall", "Wall splat", "Squashed flat against the wall (“SPLAT!”), slides down, peels off."),
        ("throw.ceiling", "Ceiling bonk", "Sticks to the ceiling (“BONK!”), stars, then drops."),
    ];

    /// <summary>Mac FallCard: title, optional duration, blurb, Play.</summary>
    Border SceneCard(string title, double? duration, string blurb, Action play)
    {
        var sp = new StackPanel { Spacing = 8 };
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.Children.Add(new TextBlock { Text = title, FontSize = 14, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        if (duration is double d)
        {
            var dur = new TextBlock { Text = $"{d:0.0} s", FontSize = 11, Foreground = Res("TextFillColorTertiaryBrush"), VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(dur, 1);
            top.Children.Add(dur);
        }
        sp.Children.Add(top);
        sp.Children.Add(new TextBlock { Text = blurb, FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush") });
        var btn = new Button { Content = "▶  Play", HorizontalAlignment = HorizontalAlignment.Stretch, Background = Solid(Accent), Foreground = Solid(Colors.White) };
        btn.Click += (_, _) => play();
        sp.Children.Add(btn);
        return new Border
        {
            Child = sp, Padding = new Thickness(14), CornerRadius = new CornerRadius(10),
            Background = Res("CardBackgroundFillColorDefaultBrush"), BorderBrush = Res("CardStrokeColorDefaultBrush"), BorderThickness = new Thickness(1),
        };
    }

    Border ReactionCard(ReactionClip clip, PanelStage st)
    {
        var sp = new StackPanel { Spacing = 8 };
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.Children.Add(new TextBlock { Text = clip.Title, FontSize = 14, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        var dur = new TextBlock { Text = $"{clip.Duration:0.0} s", FontSize = 11, Foreground = Res("TextFillColorTertiaryBrush"), VerticalAlignment = VerticalAlignment.Center };
        Grid.SetColumn(dur, 1);
        top.Children.Add(dur);
        sp.Children.Add(top);
        sp.Children.Add(new TextBlock { Text = Blurbs.GetValueOrDefault(clip.Name, ""), FontSize = 12, TextWrapping = TextWrapping.Wrap, Foreground = Res("TextFillColorSecondaryBrush") });
        var play = new Button
        {
            Content = "▶  Play", HorizontalAlignment = HorizontalAlignment.Stretch, Background = Solid(Accent),
            Foreground = Solid(Colors.White),
        };
        play.Click += (_, _) =>
        {
            st.Play(clip.Name);
            if (ReactionFeedback.AlsoOnDesktop) bridge.Post(() => Program.Pet!.PlayReaction(clip.Name));
        };
        sp.Children.Add(play);

        var verdicts = new Grid { ColumnSpacing = 6 };
        var buttons = new List<(ReactionFeedback.Verdict V, Button B)>();
        void Paint()
        {
            var cur = ReactionFeedback.Get(clip.Name).Verdict;
            foreach (var (v, b) in buttons)
            {
                var tint = v switch { ReactionFeedback.Verdict.Keep => Colors.SeaGreen, ReactionFeedback.Verdict.Change => Colors.DarkOrange, _ => Colors.IndianRed };
                b.Background = cur == v ? Solid(tint) : null;
                b.Foreground = cur == v ? Solid(Colors.White) : null;
                if (cur != v) { b.ClearValue(Control.BackgroundProperty); b.ClearValue(Control.ForegroundProperty); }
            }
        }
        int col = 0;
        foreach (var v in new[] { ReactionFeedback.Verdict.Keep, ReactionFeedback.Verdict.Change, ReactionFeedback.Verdict.Drop })
        {
            verdicts.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            var b = new Button { Content = v.ToString(), FontSize = 11.5, HorizontalAlignment = HorizontalAlignment.Stretch };
            b.Click += (_, _) =>
            {
                var cur = ReactionFeedback.Get(clip.Name).Verdict;
                ReactionFeedback.Set(clip.Name, verdict: cur == v ? ReactionFeedback.Verdict.None : v);
                Paint();
            };
            Grid.SetColumn(b, col++);
            verdicts.Children.Add(b);
            buttons.Add((v, b));
        }
        sp.Children.Add(verdicts);
        var entry = ReactionFeedback.Get(clip.Name);
        if (ReactionFeedback.PreviousText(clip.Name) is { } before && entry.Verdict == ReactionFeedback.Verdict.None && entry.Note.Length == 0)
            sp.Children.Add(new TextBlock { Text = $"Last round: {before}", FontSize = 11, TextWrapping = TextWrapping.Wrap, MaxLines = 2, Foreground = Res("TextFillColorTertiaryBrush") });
        var note = new TextBox { PlaceholderText = "Note (what to change?)", Text = entry.Note, FontSize = 12 };
        note.TextChanged += (_, _) => ReactionFeedback.Set(clip.Name, note: note.Text);
        sp.Children.Add(note);
        Paint();
        return new Border
        {
            Child = sp, Padding = new Thickness(12), CornerRadius = new CornerRadius(12),
            Background = Res("CardBackgroundFillColorDefaultBrush"), BorderBrush = Res("CardStrokeColorDefaultBrush"), BorderThickness = new Thickness(1),
        };
    }

    // ---- Wardrobe (Pet page) ----

    void BuildOutfitSection(StackPanel page)
    {
        var g = Group(page);
        var head = new Grid();
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        head.Children.Add(new TextBlock { Text = "Wardrobe", FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
        var btns = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var random = new Button { Content = "Random outfit" };
        var reset = new Button { Content = "Reset outfit" };
        btns.Children.Add(random);
        btns.Children.Add(reset);
        Grid.SetColumn(btns, 1);
        head.Children.Add(btns);
        Add(g, head);

        var tiles = new List<(Border Ring, OutfitSlot Slot, string? Id)>();
        int painted = -1;
        void Paint()
        {
            painted = OutfitStore.Version;
            var s = OutfitStore.State;
            reset.IsEnabled = s.HasItems;
            foreach (var (ring, slot, id) in tiles)
            {
                bool sel = s.ItemId(slot) == id;
                ring.BorderBrush = sel ? Solid(Accent) : Res("CardStrokeColorDefaultBrush");
                ring.BorderThickness = new Thickness(sel ? 2.5 : 1);
            }
        }
        random.Click += (_, _) => { OutfitStore.Randomise(); Paint(); };
        reset.Click += (_, _) => { OutfitStore.Reset(); Paint(); };

        var rows = new StackPanel { Spacing = 12 };
        foreach (var slot in OutfitLogic.Slots)
        {
            var r = new StackPanel { Spacing = 5 };
            r.Children.Add(new TextBlock { Text = slot.Title().ToUpperInvariant(), FontSize = 10.5, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Foreground = Res("TextFillColorSecondaryBrush") });
            var line = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
            Border Tile(string title, string? id)
            {
                var face = new Border
                {
                    Width = 74, Height = 72, CornerRadius = new CornerRadius(8), Background = Solid(Windows.UI.Color.FromArgb(235, 255, 255, 255)),
                    Child = id == null
                        ? new FontIcon { Glyph = "", FontSize = 22, Foreground = Res("TextFillColorTertiaryBrush") }
                        : new Image { Source = Stage().Thumbnail(id), Width = 74, Height = 72, Stretch = Stretch.Uniform },
                };
                var inner = new StackPanel { Spacing = 3 };
                inner.Children.Add(face);
                inner.Children.Add(new TextBlock { Text = title, FontSize = 10.5, HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
                var ring = new Border { Child = inner, Padding = new Thickness(4), Width = 84, CornerRadius = new CornerRadius(10), BorderThickness = new Thickness(1) };
                var b = new Button { Content = ring, Padding = new Thickness(0), Background = Solid(Colors.Transparent), BorderThickness = new Thickness(0) };
                AutomationPropertiesName(b, title);
                b.Click += (_, _) => { if (id == null) OutfitStore.Clear(slot); else OutfitStore.Equip(id); Paint(); };
                line.Children.Add(b);
                tiles.Add((ring, slot, id));
                return ring;
            }
            Tile("None", null);
            foreach (var it in OutfitLogic.Items(slot)) Tile(it.Name, it.Id);
            r.Children.Add(line);
            rows.Children.Add(r);
        }
        Add(g, rows);

        var st = Stage();
        var prev = new StackPanel { Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center };
        prev.Children.Add(st.MakeView(PanelStage.WardrobeSize, wardrobe: true));
        var pl = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center };
        pl.Children.Add(new TextBlock { Text = "Live preview", FontSize = 11, VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush") });
        var turn = new ToggleSwitch { OnContent = "Turn", OffContent = "Turn", IsOn = st.Turntable, FontSize = 11 };
        ToolTipService.SetToolTip(turn, "Slowly turns Pengu around so you can see every side. Drag the preview to turn it by hand.");
        turn.Toggled += (_, _) => st.Turntable = turn.IsOn;
        pl.Children.Add(turn);
        prev.Children.Add(pl);
        Add(g, prev);

        var hide = new ToggleSwitch { OnContent = "Hide outfit during reactions", OffContent = "Hide outfit during reactions", IsOn = OutfitStore.State.HideInScenes };
        hide.Toggled += (_, _) => OutfitStore.SetHideInScenes(hide.IsOn);
        Add(g, hide);
        Caption(g, "Reactions that bring their own prop swap the matching item for a moment (the propeller hat replaces the hat, Cool drop the glasses, " +
                   "the cape the scarf or bow tie) and put it back afterwards. Turn this off to keep everything on. " +
                   "(Windows: those fall scenes are not ported yet, so nothing is swapped for now.)");
        refreshers.Add(_ => { if (painted != OutfitStore.Version) { Paint(); hide.IsOn = OutfitStore.State.HideInScenes; } });
        Paint();
    }

    static void AutomationPropertiesName(DependencyObject o, string name) =>
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(o, name);
}
