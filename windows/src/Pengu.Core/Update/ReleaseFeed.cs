using System.Text.Json;

namespace Pengu.Core.Update;

/// <summary>
/// PHASE 7 (Windows only; the Mac reads releases/latest/download/latest.json). Where the Windows update manifest lives
/// in the shared GitHub repo: Windows releases are tagged "windows-v&lt;version&gt;", carry "latest-windows.json" and are
/// never marked "latest", so the Mac's "latest" link keeps pointing at a Mac release. Pure: the app downloads, this
/// decides.
/// </summary>
public static class ReleaseFeed
{
    public const string ManifestAsset = "latest-windows.json";
    public const string TagPrefix = "windows-v";

    /// <summary>From the GitHub "list releases" JSON: the latest-windows.json download URL (https) of the newest
    /// release that is published (not draft), not a pre-release, and tagged windows-v*. Null when there is none or the
    /// JSON is not a list. The API lists newest first; a later published_at wins, the API order breaks ties.</summary>
    public static string? PickManifestUrl(ReadOnlySpan<byte> releasesJson)
    {
        JsonDocument doc;
        try { doc = JsonDocument.Parse(releasesJson.ToArray()); } catch (JsonException) { return null; }
        using (doc)
        {
            if (doc.RootElement.ValueKind != JsonValueKind.Array) return null;
            string? best = null;
            DateTimeOffset bestWhen = DateTimeOffset.MinValue;
            foreach (var r in doc.RootElement.EnumerateArray())
            {
                if (r.ValueKind != JsonValueKind.Object || Bool(r, "draft") || Bool(r, "prerelease")) continue;
                if (!(Str(r, "tag_name") is { } tag && tag.StartsWith(TagPrefix, StringComparison.Ordinal))) continue;
                if (!r.TryGetProperty("assets", out var assets) || assets.ValueKind != JsonValueKind.Array) continue;
                string? url = null;
                foreach (var a in assets.EnumerateArray())
                {
                    if (a.ValueKind != JsonValueKind.Object || Str(a, "name") != ManifestAsset) continue;
                    if (Str(a, "browser_download_url") is { } u && Uri.TryCreate(u, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps)
                        url = uri.AbsoluteUri;
                    break;
                }
                if (url == null) continue;
                var when = Str(r, "published_at") is { } p && DateTimeOffset.TryParse(p, System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.AssumeUniversal, out var t) ? t : DateTimeOffset.MinValue;
                if (best == null || when > bestWhen) { best = url; bestWhen = when; }
            }
            return best;
        }

        static bool Bool(JsonElement o, string k) => o.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.True;
        static string? Str(JsonElement o, string k) => o.TryGetProperty(k, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;
    }

    /// <summary>The update package must be a full Velopack package downloaded over https from this repo's windows-v*
    /// releases (a signed manifest pointing anywhere else is refused).</summary>
    public static bool IsOurReleaseAsset(Uri url, string repo) =>
        url.Scheme == Uri.UriSchemeHttps && url.Host.Equals("github.com", StringComparison.OrdinalIgnoreCase)
        && string.IsNullOrEmpty(url.Query) && string.IsNullOrEmpty(url.Fragment)
        && url.AbsolutePath.StartsWith($"/{repo}/releases/download/{TagPrefix}", StringComparison.OrdinalIgnoreCase)
        && url.AbsolutePath.EndsWith("-full.nupkg", StringComparison.OrdinalIgnoreCase)
        && !url.AbsolutePath.Contains("/../", StringComparison.Ordinal);
}
