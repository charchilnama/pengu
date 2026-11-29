using System.Text;
using Pengu.Core.Update;
using Xunit;

namespace Pengu.Tests;

/// <summary>PHASE 7: finding the Windows manifest among the shared repo's GitHub releases, and the package URL rule.</summary>
public class ReleaseFeedTests
{
    const string Repo = "charchilnama/pengu";

    static string Release(string tag, bool draft = false, bool pre = false, string? published = "2026-12-01T10:00:00Z", params string[] assets)
    {
        var a = string.Join(",", assets.Select(n => $$"""{"name":"{{n}}","browser_download_url":"https://github.com/{{Repo}}/releases/download/{{tag}}/{{n}}"}"""));
        string pub = published == null ? "null" : $"\"{published}\"";
        return $$"""{"tag_name":"{{tag}}","draft":{{(draft ? "true" : "false")}},"prerelease":{{(pre ? "true" : "false")}},"published_at":{{pub}},"assets":[{{a}}]}""";
    }

    static string? Pick(params string[] releases) => ReleaseFeed.PickManifestUrl(Encoding.UTF8.GetBytes("[" + string.Join(",", releases) + "]"));

    [Fact]
    public void PicksTheWindowsReleaseEvenWhenAMacReleaseIsNewer()
    {
        string? u = Pick(
            Release("v1.4.0", published: "2026-12-05T10:00:00Z", assets: ["Pengu-1.4.0.zip", "latest.json"]),
            Release("windows-v0.1.1", published: "2026-12-03T10:00:00Z", assets: ["PenguApp-0.1.1-full.nupkg", "latest-windows.json"]),
            Release("windows-v0.1.0", published: "2026-12-01T10:00:00Z", assets: ["latest-windows.json"]));
        Assert.Equal($"https://github.com/{Repo}/releases/download/windows-v0.1.1/latest-windows.json", u);
    }

    [Fact]
    public void SkipsDraftsPrereleasesAndReleasesWithoutTheManifest()
    {
        string? u = Pick(
            Release("windows-v0.3.0", draft: true, assets: ["latest-windows.json"]),
            Release("windows-v0.2.0-beta.1", pre: true, assets: ["latest-windows.json"]),
            Release("windows-v0.1.2", assets: ["PenguApp-0.1.2-full.nupkg"]),
            Release("windows-v0.1.1", published: "2026-11-30T10:00:00Z", assets: ["latest-windows.json"]));
        Assert.Equal($"https://github.com/{Repo}/releases/download/windows-v0.1.1/latest-windows.json", u);
    }

    [Fact]
    public void LaterPublishedWinsOverListOrder()
    {
        string? u = Pick(
            Release("windows-v0.1.0", published: "2026-11-01T10:00:00Z", assets: ["latest-windows.json"]),
            Release("windows-v0.1.1", published: "2026-11-02T10:00:00Z", assets: ["latest-windows.json"]));
        Assert.EndsWith("/windows-v0.1.1/latest-windows.json", u);
    }

    [Fact]
    public void NothingUsableGivesNull()
    {
        Assert.Null(Pick());
        Assert.Null(Pick(Release("v1.0.0", assets: ["latest.json"])));
        Assert.Null(ReleaseFeed.PickManifestUrl("{\"message\":\"Not Found\"}"u8));
        Assert.Null(ReleaseFeed.PickManifestUrl("not json"u8));
        // An http (not https) download URL is ignored.
        Assert.Null(ReleaseFeed.PickManifestUrl(Encoding.UTF8.GetBytes(
            """[{"tag_name":"windows-v0.1.0","draft":false,"prerelease":false,"assets":[{"name":"latest-windows.json","browser_download_url":"http://example.com/latest-windows.json"}]}]""")));
        // A tag that only contains the prefix somewhere else does not count.
        Assert.Null(Pick(Release("v1-windows-v0.1.0", assets: ["latest-windows.json"])));
    }

    [Theory]
    [InlineData("https://github.com/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", true)]
    [InlineData("https://GitHub.com/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", true)]
    [InlineData("http://github.com/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", false)]
    [InlineData("https://github.com/someone/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", false)]
    [InlineData("https://github.com/charchilnama/pengu/releases/download/v1.4.0/PenguApp-0.1.1-full.nupkg", false)]
    [InlineData("https://github.com/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-delta.nupkg", false)]
    [InlineData("https://evil.example/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", false)]
    [InlineData("https://github.com.evil.example/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg", false)]
    [InlineData("https://github.com/charchilnama/pengu/releases/download/windows-v0.1.1/PenguApp-0.1.1-full.nupkg?x=1", false)]
    public void PackageUrlRule(string url, bool ok) => Assert.Equal(ok, ReleaseFeed.IsOurReleaseAsset(new Uri(url), Repo));
}
