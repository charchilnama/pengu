using System.Runtime.InteropServices;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Pengu.Core.Recap;
using Windows.Graphics;

namespace Pengu.Pet;

/// <summary>
/// Port of Sources/Pengu/Recap/RecapCardController.swift + RecapCardView (WinUI thread): the small recap card above the
/// pet, shown automatically once a day (first poke / pick-up from 18:00 local, when something finished today) or from
/// the tray item "Today's Recap". Follows the pet and closes by itself after 20 s. Same window style as the agent card.
/// </summary>
internal static class RecapCard
{
    const double WidthDip = 300, HeightDip = 150, Margin = 8, AutoHide = 20;
    static Window? win;
    static DispatcherQueueTimer? timer;
    static DateTimeOffset hideAt = DateTimeOffset.MaxValue;
    static bool shown;
    public static volatile bool IsShown;

    /// <summary>WinUI thread.</summary>
    public static void Present(RecapStats s)
    {
        EnsureWindow();
        win!.Content = View(s);
        hideAt = DateTimeOffset.Now.AddSeconds(AutoHide);
        if (!shown) { shown = true; IsShown = true; win.AppWindow.Show(false); }
        Place();
    }

    public static void Hide()
    {
        if (!shown) return;
        shown = false; IsShown = false;
        hideAt = DateTimeOffset.MaxValue;
        win?.AppWindow.Hide();
    }

    static void EnsureWindow()
    {
        if (win != null) return;
        win = new Window { Title = "Pengu recap" };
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
        timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        timer.Interval = TimeSpan.FromMilliseconds(1000.0 / 30);
        timer.Tick += (_, _) =>
        {
            if (!shown) return;
            if (DateTimeOffset.Now >= hideAt) { Hide(); return; }
            Place();
        };
        timer.Start();
    }

    /// <summary>Centred above the pet's head, inside the work area of its monitor (Mac: layout()).</summary>
    static void Place()
    {
        if (win == null) return;
        double s = Native.GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(win)) / 96.0;
        int w = (int)Math.Ceiling(WidthDip * s), h = (int)Math.Ceiling(HeightDip * s);
        var (ax, ay) = PetAnchor.Get();
        var mi = new NativeShell.MONITORINFO { cbSize = Marshal.SizeOf<NativeShell.MONITORINFO>() };
        NativeShell.GetMonitorInfoW(NativeShell.MonitorFromPoint(new Native.POINT { X = ax, Y = ay }, NativeShell.MONITOR_DEFAULTTONEAREST), ref mi);
        var wa = mi.rcWork;
        int m = (int)(Margin * s);
        int left = Math.Clamp(ax - w / 2, wa.Left + m, Math.Max(wa.Left + m, wa.Right - m - w));
        int top = Math.Clamp(ay - (int)(2 * s) - h, wa.Top + m, Math.Max(wa.Top + m, wa.Bottom - m - h));
        var cur = win.AppWindow.Position; var sz = win.AppWindow.Size;
        if (cur.X != left || cur.Y != top || sz.Width != w || sz.Height != h) win.AppWindow.MoveAndResize(new RectInt32(left, top, w, h));
    }

    static Brush Res(string key) => (Brush)Application.Current.Resources[key];

    static UIElement View(RecapStats st)
    {
        var sp = new StackPanel { Spacing = 8, Padding = new Thickness(14) };
        var head = new Grid();
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        head.Children.Add(new TextBlock { Text = st.IsBigDay ? "What a day!" : "Today's recap", FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.Bold, VerticalAlignment = VerticalAlignment.Center });
        var close = new Button { Content = new FontIcon { Glyph = "", FontSize = 11 }, Padding = new Thickness(5), MinWidth = 0, MinHeight = 0 };
        ToolTipService.SetToolTip(close, "Close");
        close.Click += (_, _) => Hide();
        Grid.SetColumn(close, 1);
        head.Children.Add(close);
        sp.Children.Add(head);
        sp.Children.Add(new TextBlock { Text = RecapText.Summary(st), FontSize = 12.5, TextWrapping = TextWrapping.Wrap });
        var minis = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14 };
        void Mini(string v, string t)
        {
            var m = new StackPanel { Spacing = 1 };
            m.Children.Add(new TextBlock { Text = v, FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.Bold });
            m.Children.Add(new TextBlock { Text = t, FontSize = 10.5, Foreground = Res("TextFillColorSecondaryBrush") });
            minis.Children.Add(m);
        }
        Mini($"{st.Tasks}", "tasks");
        Mini(st.WorkSeconds >= 60 ? RecapText.Duration(st.WorkSeconds) : "-", "working");
        if (st.StreakDays > 1) Mini($"{st.StreakDays}", "day streak");
        if (st.Errors > 0) Mini($"{st.Errors}", "errors");
        sp.Children.Add(minis);
        return new Border { Child = sp, Background = new SolidColorBrush(Colors.Transparent) };
    }
}
