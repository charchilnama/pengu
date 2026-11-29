using System.Reflection;

namespace Pengu.Pet;

/// <summary>
/// PHASE 7. What the running Pengu says it is (Mac: UpdateEnvironment.current() from Info.plist). Version, build, the
/// update public key and the GitHub repo come from the assembly (Pengu.Pet.csproj; release.ps1 sets version + build).
/// </summary>
internal static class AppInfo
{
    static readonly Assembly Me = typeof(AppInfo).Assembly;

    static string? Meta(string key) =>
        Me.GetCustomAttributes<AssemblyMetadataAttribute>().FirstOrDefault(a => a.Key == key)?.Value;

    /// <summary>"0.1.0" (the informational version without the "+commit" suffix the SDK appends).</summary>
    public static string Version
    {
        get
        {
            string v = Me.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
                       ?? Me.GetName().Version?.ToString(3) ?? "0.0.0";
            int plus = v.IndexOf('+');
            return plus >= 0 ? v[..plus] : v;
        }
    }

    public static int Build => int.TryParse(Meta("PenguBuild"), out int b) && b >= 0 ? b : 0;
    public static string PublicKey => Meta("PenguUpdatePublicKey") ?? "";
    public static string Repo => Meta("PenguUpdateRepo") ?? "charchilnama/pengu";
    public static string VersionLine => $"Version {Version} ({Build})";
    public static string ReleasePage => $"https://github.com/{Repo}/releases";

    /// <summary>"10.0.19045" (major.minor.build; .NET reports the real version, not the compatibility shim's).</summary>
    public static string OsVersion
    {
        get { var v = Environment.OSVersion.Version; return $"{v.Major}.{v.Minor}.{v.Build}"; }
    }

#if PENGU_SHIP
    public const bool IsShipBuild = true;
#else
    public const bool IsShipBuild = false;
#endif
}
