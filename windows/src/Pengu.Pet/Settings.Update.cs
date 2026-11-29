namespace Pengu.Pet;

/// <summary>PHASE 7: update prefs (Mac: UpdatePolicy keys pengu.pref.updateCheck / pengu.update.skippedVersion /
/// lastAttempt / lastSuccess in UserDefaults).</summary>
public sealed class UpdatePrefs
{
    public bool AutoCheck { get; set; } = true;
    public string? SkippedVersion { get; set; }
    public DateTimeOffset? LastAttempt { get; set; }
    public DateTimeOffset? LastSuccess { get; set; }

    public UpdatePrefs Copy() => new() { AutoCheck = AutoCheck, SkippedVersion = SkippedVersion, LastAttempt = LastAttempt, LastSuccess = LastSuccess };
}

public sealed partial class Settings
{
    public UpdatePrefs Update { get; set; } = new();
}
