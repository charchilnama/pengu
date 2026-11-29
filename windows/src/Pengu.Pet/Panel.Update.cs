using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Pengu.Pet;

// PHASE 7: the Updates group on the About page (Mac: Sources/Pengu/Update/UpdatesGroup.swift). Install is always a
// button press. No "Go back to previous version": Velopack keeps no previous version (a known gap vs the Mac).
internal sealed partial class PanelWindow
{
    void BuildUpdates(StackPanel page)
    {
        var g = Group(page, "Updates");

        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.Children.Add(new TextBlock { Text = AppInfo.VersionLine, FontSize = 12 });
        var last = new TextBlock { FontSize = 12, Foreground = Res("TextFillColorSecondaryBrush") };
        Grid.SetColumn(last, 1);
        top.Children.Add(last);
        Add(g, top);

        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        var check = new Button { Content = "Check for updates" };
        check.Click += (_, _) => Updater.CheckNow();
        var ring = new ProgressRing { IsActive = false, Width = 16, Height = 16, Visibility = Visibility.Collapsed };
        var status = new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center, Foreground = Res("TextFillColorSecondaryBrush"), MaxWidth = 460 };
        row.Children.Add(check); row.Children.Add(ring); row.Children.Add(status);
        Add(g, row);

        var notes = new TextBlock { FontSize = 12, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
        var notesBox = new Border
        {
            Child = new ScrollViewer { Content = notes, MaxHeight = 120 }, Padding = new Thickness(8), CornerRadius = new CornerRadius(8),
            Background = Res("CardBackgroundFillColorSecondaryBrush"), Visibility = Visibility.Collapsed,
        };
        Add(g, notesBox);

        var actions = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Visibility = Visibility.Collapsed };
        var install = new Button { Content = "Install and restart", Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        install.Click += (_, _) => Updater.InstallAndRestart();
        var skip = new Button { Content = "Skip this version" };
        skip.Click += (_, _) => Updater.SkipThisVersion();
        actions.Children.Add(install); actions.Children.Add(skip);
        Add(g, actions);

        var page2 = new HyperlinkButton { Content = "Open the release page", NavigateUri = new Uri(AppInfo.ReleasePage), Padding = new Thickness(0), Visibility = Visibility.Collapsed };
        Add(g, page2);

        const string autoLabel = "Check automatically";
        var auto = new ToggleSwitch { OnContent = autoLabel, OffContent = autoLabel, IsOn = Updater.Snapshot.AutoCheck };
        auto.Toggled += (_, _) => { if (!updating && auto.IsOn != Updater.Snapshot.AutoCheck) Updater.SetAutoCheck(auto.IsOn); };
        Add(g, auto);

        void Show(UpdateSnapshot u)
        {
            last.Text = "Last checked: " + Pengu.Core.Update.UpdateText.LastChecked(u.LastChecked, DateTimeOffset.Now);
            check.IsEnabled = !u.Busy;
            ring.IsActive = u.Busy; ring.Visibility = u.Busy ? Visibility.Visible : Visibility.Collapsed;
            status.Text = StatusText(u);
            bool avail = u.State == UpdateState.Available;
            actions.Visibility = avail ? Visibility.Visible : Visibility.Collapsed;
            string n = avail ? u.Manifest?.Notes ?? "" : "";
            notes.Text = n;
            notesBox.Visibility = n.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
            page2.Visibility = u.State == UpdateState.NotInstalled ? Visibility.Visible : Visibility.Collapsed;
            if (auto.IsOn != u.AutoCheck) auto.IsOn = u.AutoCheck;
        }
        Show(Updater.Snapshot);
        refreshers.Add(_ => Show(Updater.Snapshot));
    }

    /// <summary>Mac UpdatesGroup.statusText, with Windows words.</summary>
    internal static string StatusText(UpdateSnapshot u) => u.State switch
    {
        UpdateState.Idle => "",
        UpdateState.Checking => "Checking…",
        UpdateState.UpToDate => "Pengu is up to date.",
        UpdateState.Available => $"Version {u.Manifest?.Version} ({u.Manifest?.Build}) is available.",
        UpdateState.Skipped => $"Version {u.Manifest?.Version} is skipped. Check manually to see it again.",
        UpdateState.NeedsNewerOs => $"A newer Pengu needs Windows {u.Detail} or later.",
        UpdateState.Unavailable => "Can't check right now.",
        UpdateState.Offline => "Can't reach the update server.",
        UpdateState.Failed => $"Update problem: {u.Detail}",
        UpdateState.Downloading => u.Percent > 0 ? $"Downloading and verifying… {u.Percent} %" : "Downloading and verifying…",
        UpdateState.Installing => "Installing, Pengu will restart…",
        UpdateState.NotInstalled => "Updates install only in Pengu installed with Pengu-Setup.exe. Download the new version from the release page.",
        _ => "",
    };

    /// <summary>Selects a page in the navigation by tag ("about", "agents", ...). WinUI thread.</summary>
    internal void GoToPage(string tag) => SelectPage(tag);
}

public static partial class PanelHost
{
    /// <summary>Opens (or brings forward) the panel on a page. Safe from any thread.</summary>
    public static void Show(PetBridge b, string page)
    {
        Show(b);
        Run(() => { try { window?.GoToPage(page); } catch (Exception e) { LogError("selecting a page", e); } });
    }
}
