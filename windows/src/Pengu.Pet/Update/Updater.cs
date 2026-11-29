using System.Net;
using System.Net.Http.Headers;
using Pengu.Core.Update;
using Velopack;
using Velopack.Sources;

namespace Pengu.Pet;

/// <summary>Mac: UpdateStatus (+ notInstalled: only the installed Pengu can update itself; folderNotWritable has no
/// Windows counterpart because Velopack installs per user).</summary>
internal enum UpdateState { Idle, Checking, UpToDate, Available, Skipped, NeedsNewerOs, Unavailable, Offline, Failed, Downloading, Installing, NotInstalled }

internal sealed record UpdateSnapshot(UpdateState State, UpdateManifest? Manifest, string Detail, int Percent, DateTimeOffset? LastChecked, bool AutoCheck)
{
    public bool Busy => State is UpdateState.Checking or UpdateState.Downloading or UpdateState.Installing;
}

/// <summary>
/// PHASE 7. Port of Sources/Pengu/Update/UpdateChecker.swift (+ UpdatePipeline) on top of Velopack.
///
/// Trust model (same as the Mac): nothing is downloaded before the manifest's Ed25519 signature checks out with the key
/// built into this exe, and nothing is applied before the downloaded package's size and SHA-256 equal the signed values.
/// - Where the manifest is: the newest published (not draft, not pre-release) GitHub release whose tag starts with
///   "windows-v" and that has a "latest-windows.json" asset. Windows releases are never marked "latest", so the Mac's
///   releases/latest/download/latest.json keeps pointing at a Mac release.
/// - The manifest's url is the full Velopack package (PenguApp-&lt;version&gt;-full.nupkg) in that same release; Velopack
///   reads releases.win.json next to it. Deltas are off (MaximumDeltasBeforeFallback = 0) so the file Velopack keeps is
///   exactly the signed one.
/// - Install is never silent: only the "Install and restart" button calls <see cref="InstallAndRestart"/>.
/// For a local test, PENGU_UPDATE_FEED=&lt;folder&gt; reads latest-windows.json and the Velopack feed from that folder
/// (file: URLs allowed); the signature and hash checks are exactly the same.
/// </summary>
internal static class Updater
{
    const string ManifestAsset = ReleaseFeed.ManifestAsset;

    static readonly object gate = new();
    static UpdatePrefs prefs = new();
    static Action<UpdatePrefs>? save;
    static Action? quit;
    static Task? loop;
    static string lastLoggedProblem = "";
    static volatile UpdateSnapshot snapshot = new(UpdateState.Idle, null, "", 0, null, true);

    public static UpdateSnapshot Snapshot => snapshot;
    static string? FeedOverride => Environment.GetEnvironmentVariable("PENGU_UPDATE_FEED") is { Length: > 0 } f ? f : null;

    /// <summary>Pet thread, once: the stored prefs, a way to save them (posted to the pet thread) and to quit Pengu.</summary>
    public static void Init(UpdatePrefs stored, Action<UpdatePrefs> saveOnPetThread, Action quitOnPetThread)
    {
        lock (gate)
        {
            prefs = stored.Copy();
            save = saveOnPetThread;
            quit = quitOnPetThread;
            snapshot = snapshot with { LastChecked = prefs.LastSuccess, AutoCheck = prefs.AutoCheck };
        }
    }

    /// <summary>Mac: UpdateChecker.start(): a check 20 s after launch, then about hourly wake-ups (24 h between checks).</summary>
    public static void Start()
    {
        lock (gate) { if (loop != null) return; loop = Task.Run(Loop); }
    }

    static async Task Loop()
    {
        await Task.Delay(TimeSpan.FromSeconds(20));
        var trigger = UpdatePolicy.Trigger.Launch;
        while (true)
        {
            try { await Check(trigger); } catch (Exception e) { Log($"update check crashed: {e.Message}"); }
            trigger = UpdatePolicy.Trigger.Periodic;
            DateTimeOffset? last; lock (gate) last = prefs.LastAttempt;
            await Task.Delay(UpdatePolicy.NextWake(DateTimeOffset.Now, last));
        }
    }

    // ---- actions (any thread) ----

    public static void CheckNow() => _ = Task.Run(() => Check(UpdatePolicy.Trigger.Manual));

    public static void SetAutoCheck(bool on)
    {
        lock (gate) { prefs.AutoCheck = on; snapshot = snapshot with { AutoCheck = on }; }
        Persist();
    }

    public static void SkipThisVersion()
    {
        lock (gate)
        {
            if (snapshot is not { State: UpdateState.Available, Manifest: { } m }) return;
            prefs.SkippedVersion = m.Version;
            snapshot = snapshot with { State = UpdateState.Skipped };
        }
        Persist();
    }

    static void Set(UpdateState s, UpdateManifest? m = null, string detail = "", int percent = 0)
    {
        lock (gate) snapshot = snapshot with { State = s, Manifest = m ?? (s is UpdateState.Downloading or UpdateState.Installing ? snapshot.Manifest : null), Detail = detail, Percent = percent };
    }

    static void Persist()
    {
        UpdatePrefs copy; lock (gate) copy = prefs.Copy();
        save?.Invoke(copy);
    }

    static void Log(string s)
    {
        if (s == lastLoggedProblem) return;
        lastLoggedProblem = s;
        AppLog.Write("update: " + s);
    }

    // ---- check ----

    static async Task Check(UpdatePolicy.Trigger trigger)
    {
        DateTimeOffset? lastAttempt; bool enabled, busy; string? skipped;
        lock (gate) { lastAttempt = prefs.LastAttempt; enabled = prefs.AutoCheck; busy = snapshot.Busy; skipped = prefs.SkippedVersion; }
        if (!UpdatePolicy.ShouldCheck(trigger, DateTimeOffset.Now, lastAttempt, enabled, busy)) return;
        Set(UpdateState.Checking);
        lock (gate) prefs.LastAttempt = DateTimeOffset.Now;
        Persist();

        var (kind, manifest, problem) = await FetchManifest();
        switch (kind)
        {
            case FetchKind.Manifest:
                lock (gate) { prefs.LastSuccess = DateTimeOffset.Now; snapshot = snapshot with { LastChecked = prefs.LastSuccess }; }
                Persist();
                var d = UpdateDecision.Evaluate(manifest!, AppInfo.Version, AppInfo.Build, AppInfo.OsVersion, skipped,
                                                ignoreSkip: trigger == UpdatePolicy.Trigger.Manual);
                switch (d.Kind)
                {
                    case UpdateDecisionKind.Available: Set(UpdateState.Available, manifest); break;
                    case UpdateDecisionKind.Skipped: Set(UpdateState.Skipped, manifest); break;
                    case UpdateDecisionKind.NeedsNewerOS: Set(UpdateState.NeedsNewerOs, manifest, d.MinOS ?? manifest!.MinOS); break;
                    case UpdateDecisionKind.UpToDate or UpdateDecisionKind.DowngradeRefused: Set(UpdateState.UpToDate); break;
                    default: Set(UpdateState.Failed, null, "the update information is not understood"); break;
                }
                break;
            case FetchKind.Unavailable: Set(UpdateState.Unavailable); break;
            case FetchKind.Offline: Set(UpdateState.Offline); break;
            default: Set(UpdateState.Failed, null, problem ?? "unknown problem"); Log(problem ?? "unknown problem"); break;
        }
    }

    enum FetchKind { Manifest, Unavailable, Offline, Failed }

    static HttpClient MakeClient()
    {
        // No cookies, no cached credentials (Mac: an ephemeral URLSession).
        var h = new HttpClientHandler { UseCookies = false, UseDefaultCredentials = false, AllowAutoRedirect = true, AutomaticDecompression = DecompressionMethods.All };
        var c = new HttpClient(h) { Timeout = TimeSpan.FromSeconds(15) };
        c.DefaultRequestHeaders.UserAgent.Add(new ProductInfoHeaderValue("Pengu-Updater", AppInfo.Version));
        c.DefaultRequestHeaders.CacheControl = new CacheControlHeaderValue { NoCache = true };
        return c;
    }

    static async Task<(FetchKind, UpdateManifest?, string?)> FetchManifest()
    {
        try
        {
            byte[] data;
            bool local = FeedOverride != null;
            if (local)
            {
                string path = Path.Combine(FeedOverride!, ManifestAsset);
                if (!File.Exists(path)) return (FetchKind.Unavailable, null, null);
                data = await File.ReadAllBytesAsync(path);
            }
            else
            {
                using var http = MakeClient();
                var (status, url) = await FindManifestUrl(http);
                if (status != HttpStatusCode.OK) return status is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.NotFound
                    ? (FetchKind.Unavailable, null, null) : (FetchKind.Failed, null, $"server answered {(int)status}");
                if (url == null) return (FetchKind.Unavailable, null, null);   // no Windows release yet
                using var resp = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead);
                if (resp.StatusCode != HttpStatusCode.OK)
                    return resp.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden or HttpStatusCode.NotFound
                        ? (FetchKind.Unavailable, null, null) : (FetchKind.Failed, null, $"server answered {(int)resp.StatusCode}");
                data = await ReadCapped(resp, UpdateManifest.MaxManifestBytes);
            }
            var m = UpdateManifest.Parse(data, allowInsecureUrls: local);
            if (!local && !ReleaseFeed.IsOurReleaseAsset(m.Url, AppInfo.Repo)) return (FetchKind.Failed, null, "the update package is not in this app's GitHub releases");
            UpdateVerifier.VerifyManifestSignature(m, AppInfo.PublicKey);
            return (FetchKind.Manifest, m, null);
        }
        catch (UpdateManifestException e) { return (FetchKind.Failed, null, e.Message); }
        catch (UpdateVerifyException e) { return (FetchKind.Failed, null, e.Message); }
        catch (HttpRequestException) { return (FetchKind.Offline, null, null); }
        catch (TaskCanceledException) { return (FetchKind.Offline, null, null); }
        catch (IOException e) { return (FetchKind.Failed, null, e.Message); }
    }

    /// <summary>GitHub API: the newest published release tagged windows-v* that carries latest-windows.json.</summary>
    static async Task<(HttpStatusCode, string?)> FindManifestUrl(HttpClient http)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, $"https://api.github.com/repos/{AppInfo.Repo}/releases?per_page=30");
        req.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));
        using var resp = await http.SendAsync(req, HttpCompletionOption.ResponseHeadersRead);
        if (resp.StatusCode != HttpStatusCode.OK) return (resp.StatusCode, null);
        var bytes = await ReadCapped(resp, 4 << 20);
        return (HttpStatusCode.OK, ReleaseFeed.PickManifestUrl(bytes));
    }

    static async Task<byte[]> ReadCapped(HttpResponseMessage resp, int max)
    {
        if (resp.Content.Headers.ContentLength is long n && n > max) throw new IOException("the answer is too large");
        await using var s = await resp.Content.ReadAsStreamAsync();
        var ms = new MemoryStream();
        var buf = new byte[81920];
        int read;
        while ((read = await s.ReadAsync(buf)) > 0)
        {
            if (ms.Length + read > max) throw new IOException("the answer is too large");
            ms.Write(buf, 0, read);
        }
        return ms.ToArray();
    }

    // ---- install ----

    /// <summary>Mac: installAndRelaunch(). Never silent: only the button calls this.</summary>
    public static void InstallAndRestart()
    {
        UpdateManifest m;
        lock (gate)
        {
            if (snapshot is not { State: UpdateState.Available, Manifest: { } mm }) return;
            m = mm;
        }
        _ = Task.Run(async () =>
        {
            try { await Install(m); }
            catch (Exception e) { Set(UpdateState.Failed, null, e.Message); Log(e.Message); }
        });
    }

    static async Task Install(UpdateManifest m)
    {
        // Step 1 again (the manifest in memory could be from an older check): the signature must still verify.
        UpdateVerifier.VerifyManifestSignature(m, AppInfo.PublicKey);
        IUpdateSource source = FeedOverride is { } dir
            ? new SimpleFileSource(new DirectoryInfo(dir))
            : new SimpleWebSource(new Uri(m.Url, "./").AbsoluteUri);   // the release's download folder
        var mgr = new UpdateManager(source, new UpdateOptions { MaximumDeltasBeforeFallback = 0 });
        if (!mgr.IsInstalled) { Set(UpdateState.NotInstalled, m); return; }

        Set(UpdateState.Downloading, m);
        var info = await mgr.CheckForUpdatesAsync();
        var target = info?.TargetFullRelease;
        string expectedFile = Path.GetFileName(m.Url.LocalPath);
        if (target == null || UpdateVersion.Parse(target.Version.ToString()) is not { } tv || UpdateVersion.Parse(m.Version) is not { } mv
            || UpdateVersion.Compare(tv, mv) != 0 || target.Size != m.Size || !string.Equals(target.FileName, expectedFile, StringComparison.OrdinalIgnoreCase))
        {
            Set(UpdateState.Failed, null, "the update feed does not match the signed update information");
            Log($"feed mismatch: feed {target?.Version} {target?.FileName} {target?.Size}, manifest {m.Version} {expectedFile} {m.Size}");
            return;
        }
        await mgr.DownloadUpdatesAsync(info!, p => Set(UpdateState.Downloading, m, "", p));

        // Step 2: the file Velopack will apply must be exactly the signed one (size + SHA-256).
        // VelopackLocator.Current is set by VelopackApp.Run() at startup (InstallHooks.Run); it is the same locator the
        // UpdateManager downloads with.
        string? packages = Velopack.Locators.VelopackLocator.IsCurrentSet ? Velopack.Locators.VelopackLocator.Current.PackagesDir : null;
        if (packages == null) { Set(UpdateState.Failed, null, "Velopack did not say where the update was downloaded"); return; }
        string file = Path.Combine(packages, target.FileName);
        try { UpdateVerifier.Verify(file, m, AppInfo.PublicKey); }
        catch (UpdateVerifyException e)
        {
            try { File.Delete(file); } catch { }
            Set(UpdateState.Failed, null, e.Message);
            Log($"downloaded package rejected: {e.Message}");
            return;
        }
        Set(UpdateState.Installing, m);
        Log($"installing {m.Version} ({m.Build}); Pengu restarts");
        // Velopack's Update.exe waits for Pengu to exit, swaps the 'current' folder, then starts the new Pengu.
        mgr.WaitExitThenApplyUpdates(target, silent: false, restart: true);
        quit?.Invoke();
    }
}
