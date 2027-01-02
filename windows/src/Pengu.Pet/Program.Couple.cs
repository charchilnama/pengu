using Pengu.Core;
using static Pengu.Pet.Native;

namespace Pengu.Pet;

// Couple mode host: adds / removes the second penguin, runs the CoupleDirector, and the --smoke-couple test run.
internal static partial class Program
{
    static PetWindow? partner;
    static CoupleDirector? director;
    static bool reconcileWanted;

    /// <summary>The couple's screens. Turning a screen is a later wave: nothing is rotated.</summary>
    sealed class CoupleScreens : ICoupleScreens
    {
        public CoupleDisplay? Display(nint id) =>
            Screens.All(primary!.DpiScale).FirstOrDefault(s => s.Handle == id) is { } s ? new CoupleDisplay(s.Handle, s.Frame, s.Visible) : null;
        public int Angle(nint id) => 0;
        public void Rotate(nint id, int degrees) { }
    }

    /// <summary>Makes the pets match the settings and the connected displays (start, tray toggles, display changes).</summary>
    static void Reconcile()
    {
        if (primary == null) return;
        var me = primary.Controller;
        var cs = settings.Couple;
        director?.AbortVisit();
        double scale = primary.Dpi / 96.0;
        var displays = Screens.All(scale).Select(s => s.Handle).ToList();
        var homes = me.CurrentDisplay is { } current
            ? CoupleHomes.Plan(displays, current, me.HomeDisplay, partner?.Controller.HomeDisplay, cs.Enabled, cs.SingleScreen)
            : null;
        if (homes is not { } h)
        {
            if (partner == null) return;
            director?.Attach(null, null);
            me.Unpair();
            partner.Dispose();
            partner = null;
            PetWindow.Front = null;
            primary.SharedScale = null;
            primary.ResetArea();
            me.ScreensChanged();
            return;
        }

        primary.SharedScale = scale;
        me.LiveOn(h.Primary, started: true);
        bool created = partner == null;
        if (partner == null)
        {
            try { partner = CreatePetWindow(isPrimary: false); }
            catch (Exception e)
            {
                // Stay single rather than fail every start (the setting is saved).
                Console.Error.WriteLine($"\ncouple mode: the second penguin could not be created: {e}");
                me.Unpair();
                primary.SharedScale = null;
                return;
            }
            partner.SharedScale = scale;
            partner.Controller.LiveOn(h.Partner, started: false);
            partner.Controller.CopyRunState(me);
            partner.Controller.CoupleEvents = t => director?.Trigger(t);
            partner.Controller.Start();
        }
        else
        {
            partner.SharedScale = scale;
            partner.ResetArea();
            partner.Controller.LiveOn(h.Partner, started: true);
            partner.Controller.ScreensChanged();
        }
        var mine = cs.Swapped ? CoupleRole.Her : CoupleRole.Him;
        me.Pair(partner.Controller, mine);
        partner.Controller.Pair(me, mine.Other());
        if (h.SameDisplay && (created || displays.Count == 1)) partner.Controller.StandApart(me);
        director ??= new CoupleDirector(new CoupleScreens(), settings.Couple, settings.Save);
        director.Attach(me, partner.Controller);
    }

    static void ToggleCouple(bool singleScreen)
    {
        var cs = settings.Couple;
        if (singleScreen) cs.SingleScreen = !cs.SingleScreen;
        else cs.Enabled = !cs.Enabled;
        settings.Save();
        reconcileWanted = true;
        Console.WriteLine($"\nsettings: couple mode {(cs.Enabled ? "on" : "off")}, on one screen {(cs.SingleScreen ? "on" : "off")} (saved)");
    }

    // ---- --smoke-couple (CI): both pets, a forced visit and throw, ~25 s; nothing of the user's is read or written ----

    static bool smokeVisit, smokeThrow, smokeLaunch, smokeFlew, smokeDone, smokeWindows;

    static void SmokeTick(double t)
    {
        if (smokeDone) return;
        if (!smokeVisit && t >= 2 && director?.StartVisitNow() == true) { smokeVisit = true; Console.WriteLine($"smoke: {t:F1} s visit started"); }
        if (!smokeThrow && t >= 6) { smokeThrow = true; director?.ThrowNow(); Console.WriteLine($"smoke: {t:F1} s throw asked"); }
        if (!smokeLaunch && t >= 19 && partner != null)
        {
            smokeLaunch = true;
            director?.AbortVisit();
            partner.Controller.CoupleLaunch(420, 620);
            Console.WriteLine($"smoke: {t:F1} s penguin thrown");
        }
        if (partner?.Controller.IsFlying == true) smokeFlew = true;
        if (t < 25) return;
        smokeDone = true;
        smokeWindows = primary != null && partner != null && IsWindow(primary.Hwnd) && IsWindow(partner.Hwnd);
        Console.WriteLine($"smoke: windows {smokeWindows}, visit {smokeVisit}, flight {smokeFlew}, frames {primary?.Frames}/{partner?.Frames}");
        DestroyWindow(primary!.Hwnd);
    }

    static int SmokeCouple(string[] args)
    {
        string log = args.FirstOrDefault(a => a.StartsWith("--smoke-log=", StringComparison.Ordinal))?["--smoke-log=".Length..]
                     ?? Path.Combine(Path.GetTempPath(), "pengu-smoke-couple.log");
        string folder = Path.Combine(Path.GetTempPath(), "pengu-smoke-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(log))!);
        using var writer = TextWriter.Synchronized(new StreamWriter(log, append: false) { AutoFlush = true });
        Console.SetOut(writer);
        Console.SetError(writer);
        int code = 1;
        try
        {
            Directory.CreateDirectory(folder);
            Settings.FolderOverride = folder;
            code = Run(args, smoke: true);
            if (code == 0 && !smokeWindows) code = 1;
        }
        catch (Exception e) { Console.Error.WriteLine($"smoke: unhandled {e}"); code = 1; }
        finally
        {
            try { Directory.Delete(folder, recursive: true); } catch { }
        }
        Console.WriteLine($"smoke: exit {code}");
        return code;
    }
}
