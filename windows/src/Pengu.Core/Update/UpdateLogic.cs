// Ports Sources/Pengu/Update/UpdateLogic.swift: versions, manifest, hash, signature, verification, decision, schedule policy.
// Pure: no network, no UI, no files except UpdateHash.Sha256Hex(string path). Same rules and error texts as the Mac app,
// so a latest.json and signature made by tools/releasesign verify the same way on both platforms.
// Windows adaptations: Ed25519 is BouncyCastle (deterministic RFC 8032 signing; CryptoKit signs with randomness, both
// verify each other); the OS version passed to UpdateDecision is a Windows version such as "10.0.19045"; times are
// DateTimeOffset / TimeSpan; UpdatePolicy.isEnabled(UserDefaults) becomes IsEnabled(bool?) (the stored value or null).
using System.Globalization;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Crypto.Signers;

namespace Pengu.Core.Update;

// MARK: - Versions

/// <summary>
/// Port of Swift <c>UpdateVersion</c>. <c>1.2.3</c>, <c>1.2</c>, <c>1.2.3-beta.1</c>. Pre-releases sort below the
/// release; the build number breaks ties (see <see cref="Compare(UpdateVersion, int, UpdateVersion, int)"/>).
/// Equality is <c>Compare == 0</c> (so "1.2" equals "1.2.0").
/// </summary>
public sealed class UpdateVersion : IComparable<UpdateVersion>, IComparable, IEquatable<UpdateVersion>
{
    readonly int[] numbers;
    readonly string[] prerelease;

    /// <summary>Always 3 entries.</summary>
    public IReadOnlyList<int> Numbers => numbers;
    /// <summary>Empty for a release.</summary>
    public IReadOnlyList<string> Prerelease => prerelease;
    /// <summary>The trimmed input text.</summary>
    public string Text { get; }

    UpdateVersion(int[] numbers, string[] prerelease, string text)
    {
        this.numbers = numbers;
        this.prerelease = prerelease;
        Text = text;
    }

    public override string ToString() => Text;

    /// <summary>Port of <c>UpdateVersion.parse</c>. Null when the text is not a version.</summary>
    public static UpdateVersion? Parse(string? raw)
    {
        if (raw is null) return null;
        var s = TrimSwiftWhitespaces(raw);
        // Swift counts Characters; once every char is ASCII the two counts can only differ by a CRLF pair, which
        // the digit/identifier rules below reject anyway, so checking Length is equivalent.
        if (s.Length == 0 || s.Length > 64) return null;
        foreach (var c in s) if (c > 0x7F) return null;

        var core = s;
        string[] pre = [];
        int dash = s.IndexOf('-');
        if (dash >= 0)
        {
            core = s[..dash];
            var tail = s[(dash + 1)..];
            if (tail.Length == 0) return null;
            pre = tail.Split('.');
            foreach (var id in pre)
            {
                if (id.Length == 0) return null;
                foreach (var c in id) if (!(char.IsAsciiLetterOrDigit(c) || c == '-')) return null;
            }
        }
        var parts = core.Split('.');
        if (parts.Length < 1 || parts.Length > 3) return null;
        var nums = new int[3];
        for (int i = 0; i < parts.Length; i++)
        {
            var p = parts[i];
            if (p.Length == 0 || p.Length > 9) return null;
            foreach (var c in p) if (!char.IsAsciiDigit(c)) return null;
            nums[i] = int.Parse(p, NumberStyles.None, CultureInfo.InvariantCulture);
        }
        return new UpdateVersion(nums, pre, s);
    }

    /// <summary>Port of <c>UpdateVersion.compare(_:_:)</c>: -1, 0 or 1.</summary>
    public static int Compare(UpdateVersion a, UpdateVersion b)
    {
        ArgumentNullException.ThrowIfNull(a);
        ArgumentNullException.ThrowIfNull(b);
        for (int i = 0; i < 3; i++)
            if (a.numbers[i] != b.numbers[i]) return a.numbers[i] < b.numbers[i] ? -1 : 1;
        if (a.prerelease.Length == 0 && b.prerelease.Length == 0) return 0;
        if (a.prerelease.Length == 0) return 1;
        if (b.prerelease.Length == 0) return -1;
        for (int i = 0; i < Math.Min(a.prerelease.Length, b.prerelease.Length); i++)
        {
            string x = a.prerelease[i], y = b.prerelease[i];
            if (x == y) continue;
            bool xn = SwiftInt(x, out long p), yn = SwiftInt(y, out long q);
            if (xn && yn) return p < q ? -1 : 1;   // as Swift: equal values with different text ("01" vs "1") give 1
            if (xn) return -1;                     // numeric identifiers sort below alphanumeric
            if (yn) return 1;
            return string.CompareOrdinal(x, y) < 0 ? -1 : 1;
        }
        if (a.prerelease.Length == b.prerelease.Length) return 0;
        return a.prerelease.Length < b.prerelease.Length ? -1 : 1;
    }

    /// <summary>Port of <c>UpdateVersion.compare(_:build:_:build:)</c>: orders (version, build) pairs, version first, then build.</summary>
    public static int Compare(UpdateVersion v1, int b1, UpdateVersion v2, int b2)
    {
        int c = Compare(v1, v2);
        if (c != 0) return c;
        return b1 == b2 ? 0 : (b1 < b2 ? -1 : 1);
    }

    public int CompareTo(UpdateVersion? other) => other is null ? 1 : Compare(this, other);

    public int CompareTo(object? obj) => obj switch
    {
        null => 1,
        UpdateVersion v => Compare(this, v),
        _ => throw new ArgumentException("Object is not an UpdateVersion.", nameof(obj)),
    };

    public bool Equals(UpdateVersion? other) => other is not null && Compare(this, other) == 0;
    public override bool Equals(object? obj) => obj is UpdateVersion v && Equals(v);

    public override int GetHashCode()
    {
        // Compare == 0 exactly when the numbers match and the pre-release identifiers are equal text.
        var h = new HashCode();
        foreach (var n in numbers) h.Add(n);
        foreach (var id in prerelease) h.Add(id, StringComparer.Ordinal);
        return h.ToHashCode();
    }

    public static bool operator ==(UpdateVersion? a, UpdateVersion? b) => a is null ? b is null : a.Equals(b);
    public static bool operator !=(UpdateVersion? a, UpdateVersion? b) => !(a == b);
    public static bool operator <(UpdateVersion a, UpdateVersion b) => Compare(a, b) < 0;
    public static bool operator >(UpdateVersion a, UpdateVersion b) => Compare(a, b) > 0;
    public static bool operator <=(UpdateVersion a, UpdateVersion b) => Compare(a, b) <= 0;
    public static bool operator >=(UpdateVersion a, UpdateVersion b) => Compare(a, b) >= 0;

    /// <summary>Swift <c>Int(String)</c>: optional + or - then ASCII digits, nil on overflow.</summary>
    static bool SwiftInt(string s, out long value) =>
        long.TryParse(s, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out value);

    /// <summary>Swift <c>trimmingCharacters(in: .whitespaces)</c>: tab and Unicode Zs, not newlines.</summary>
    static string TrimSwiftWhitespaces(string s)
    {
        static bool Ws(char c) => c == '\t' || char.GetUnicodeCategory(c) == UnicodeCategory.SpaceSeparator;
        int start = 0, end = s.Length;
        while (start < end && Ws(s[start])) start++;
        while (end > start && Ws(s[end - 1])) end--;
        return s[start..end];
    }
}

// MARK: - Manifest

/// <summary>Port of the cases of Swift <c>UpdateManifestError</c>.</summary>
public enum UpdateManifestError { NotJson, TooLarge, NotAnObject, Missing, WrongType, Invalid }

/// <summary>
/// Port of Swift <c>UpdateManifestError</c> thrown as an exception. <see cref="Key"/> is the field name for
/// Missing / WrongType / Invalid. <see cref="Exception.Message"/> is the Swift description text.
/// </summary>
public sealed class UpdateManifestException : Exception
{
    public UpdateManifestError Kind { get; }
    public string? Key { get; }

    public UpdateManifestException(UpdateManifestError kind, string? key = null) : base(Describe(kind, key))
    {
        Kind = kind;
        Key = key;
    }

    /// <summary>Same as <see cref="Exception.Message"/>: the Swift <c>description</c>.</summary>
    public string Description => Message;

    public static string Describe(UpdateManifestError kind, string? key) => kind switch
    {
        UpdateManifestError.NotJson => "manifest is not valid JSON",
        UpdateManifestError.TooLarge => "manifest is too large",
        UpdateManifestError.NotAnObject => "manifest is not a JSON object",
        UpdateManifestError.Missing => $"manifest is missing {key}",
        UpdateManifestError.WrongType => $"manifest field {key} has the wrong type",
        _ => $"manifest field {key} is invalid",
    };
}

/// <summary>
/// Port of Swift <c>UpdateManifest</c> (latest.json). Strict: required fields must be present with the right JSON
/// type; unknown keys are ignored.
/// </summary>
/// <param name="Sha256">Lowercase hex of the zip.</param>
/// <param name="Size">Bytes of the zip.</param>
/// <param name="Signature">Base64 Ed25519 over <see cref="CanonicalMessage"/>.</param>
public sealed record UpdateManifest(string Version, int Build, string MinOS, Uri Url, string Sha256, long Size,
                                    string Signature, string Notes, string Published)
{
    public const int MaxManifestBytes = 256 * 1024;
    public const long MaxZipBytes = 600L * 1024 * 1024;
    public const int MaxNotesChars = 20_000;

    public UpdateVersion? ParsedVersion => UpdateVersion.Parse(Version);

    /// <summary>The exact bytes that are signed: <c>pengu-update|&lt;version&gt;|&lt;build&gt;|&lt;sha256&gt;|&lt;size&gt;</c> (UTF-8).</summary>
    public byte[] CanonicalMessage => UpdateSigning.CanonicalMessage(Version, Build, Sha256, Size);

    /// <summary>
    /// Port of <c>UpdateManifest.parse</c>. <paramref name="allowInsecureUrls"/> is for tests (file:). The app always
    /// passes false: the zip must be https. Throws <see cref="UpdateManifestException"/>.
    /// </summary>
    public static UpdateManifest Parse(byte[] data, bool allowInsecureUrls = false)
    {
        ArgumentNullException.ThrowIfNull(data);
        if (data.Length > MaxManifestBytes) throw new UpdateManifestException(UpdateManifestError.TooLarge);

        ReadOnlyMemory<byte> json = data;
        if (data.Length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) json = json[3..];   // UTF-8 BOM, as JSONSerialization
        // JSONSerialization refuses invalid UTF-8 anywhere in the text; Utf8JsonReader only checks strings it decodes.
        if (!System.Text.Unicode.Utf8.IsValid(json.Span)) throw new UpdateManifestException(UpdateManifestError.NotJson);

        JsonDocument doc;
        try { doc = JsonDocument.Parse(json, new JsonDocumentOptions { MaxDepth = 512 }); }
        catch (JsonException) { throw new UpdateManifestException(UpdateManifestError.NotJson); }
        using (doc)
        {
            var root = doc.RootElement;
            // JSONSerialization without .fragmentsAllowed only accepts an array or object at the top level.
            if (root.ValueKind != JsonValueKind.Object && root.ValueKind != JsonValueKind.Array)
                throw new UpdateManifestException(UpdateManifestError.NotJson);
            if (root.ValueKind != JsonValueKind.Object) throw new UpdateManifestException(UpdateManifestError.NotAnObject);
            var obj = new Dictionary<string, JsonElement>(StringComparer.Ordinal);
            foreach (var p in root.EnumerateObject()) obj[p.Name] = p.Value;   // duplicate keys: the last one wins
            return FromFields(obj, allowInsecureUrls);
        }
    }

    static UpdateManifest FromFields(Dictionary<string, JsonElement> obj, bool allowInsecureUrls)
    {
        static UpdateManifestException Missing(string k) => new(UpdateManifestError.Missing, k);
        static UpdateManifestException WrongType(string k) => new(UpdateManifestError.WrongType, k);
        static UpdateManifestException Invalid(string k) => new(UpdateManifestError.Invalid, k);

        string? Str(string k, bool required = true)
        {
            if (!obj.TryGetValue(k, out var v) || v.ValueKind == JsonValueKind.Null)
            {
                if (required) throw Missing(k);
                return null;
            }
            if (v.ValueKind != JsonValueKind.String) throw WrongType(k);
            try { return v.GetString()!; }
            catch (InvalidOperationException) { throw new UpdateManifestException(UpdateManifestError.NotJson); }   // e.g. a lone surrogate escape
        }
        long Int(string k)
        {
            if (!obj.TryGetValue(k, out var v) || v.ValueKind == JsonValueKind.Null) throw Missing(k);
            // true/false are their own JSON kinds here, so a boolean is never taken as a number.
            if (v.ValueKind != JsonValueKind.Number) throw WrongType(k);
            // Swift: Int(exactly: n.doubleValue), so 5.0 and 5e0 are 5 and 5.5 is invalid.
            if (!v.TryGetDouble(out double d) || !double.IsFinite(d) || Math.Floor(d) != d
                || d < -9223372036854775808.0 || d >= 9223372036854775808.0) throw Invalid(k);
            return (long)d;
        }

        var version = Str("version")!;
        if (UpdateVersion.Parse(version) is null) throw Invalid("version");
        long build = Int("build");
        if (build < 0 || build >= 1_000_000_000) throw Invalid("build");
        var minOS = Str("minOS")!;
        if (UpdateVersion.Parse(minOS) is null) throw Invalid("minOS");
        var urlText = Str("url")!;
        var url = ParseUrl(urlText, allowInsecureUrls) ?? throw Invalid("url");
        var sha = Str("sha256")!;
        if (!UpdateHash.IsHex64(sha)) throw Invalid("sha256");
        long size = Int("size");
        if (size <= 0 || size > MaxZipBytes) throw Invalid("size");
        var sig = Str("signature")!;
        var sigData = UpdateSigning.DecodeBase64(sig);
        if (sigData is null || sigData.Length != 64) throw Invalid("signature");
        var notes = Str("notes", required: false) ?? "";
        if (ExceedsCharacters(notes, MaxNotesChars)) throw Invalid("notes");
        var published = Str("published", required: false) ?? "";
        if (ExceedsCharacters(published, 64)) throw Invalid("published");

        return new UpdateManifest(version, (int)build, minOS, url, sha, size, sig, notes, published);
    }

    /// <summary>Swift <c>String.count &gt; max</c> (grapheme clusters). A string never has more clusters than UTF-16 units.</summary>
    static bool ExceedsCharacters(string s, int max) => s.Length > max && new StringInfo(s).LengthInTextElements > max;

    /// <summary>
    /// The URL rule of <c>UpdateManifest.parse</c>: https with a host, or (tests only) file:. Stricter than .NET's Uri
    /// alone, which would accept "https:host" and trim surrounding spaces.
    /// </summary>
    static Uri? ParseUrl(string text, bool allowInsecureUrls)
    {
        foreach (var c in text) if (c <= ' ' || c == 0x7F) return null;
        int colon = text.IndexOf(':');
        if (colon <= 0 || !char.IsAsciiLetter(text[0])) return null;
        for (int i = 1; i < colon; i++)
        {
            char c = text[i];
            if (!(char.IsAsciiLetterOrDigit(c) || c == '+' || c == '-' || c == '.')) return null;
        }
        var scheme = text[..colon].ToLowerInvariant();
        if (scheme == "https")
        {
            if (!text.AsSpan(colon + 1).StartsWith("//")) return null;
            return Uri.TryCreate(text, UriKind.Absolute, out var u) && u.Scheme == Uri.UriSchemeHttps && u.Host.Length > 0 ? u : null;
        }
        if (scheme == "file" && allowInsecureUrls)
            return Uri.TryCreate(text, UriKind.Absolute, out var f) && f.IsFile ? f : null;
        return null;
    }
}

// MARK: - Hash + signature

/// <summary>Port of Swift <c>UpdateHash</c>.</summary>
public static class UpdateHash
{
    /// <summary>Exactly 64 lowercase hex digits.</summary>
    public static bool IsHex64(string? s)
    {
        if (s is null || s.Length != 64) return false;
        foreach (var c in s) if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
        return true;
    }

    /// <summary>Lowercase hex SHA-256 of <paramref name="data"/>.</summary>
    public static string Sha256Hex(byte[] data)
    {
        ArgumentNullException.ThrowIfNull(data);
        return Convert.ToHexStringLower(SHA256.HashData(data));
    }

    /// <summary>
    /// Port of <c>sha256Hex(ofFile:)</c>: streams the file in 1 MB chunks. Returns (hex, byte count), or null when the
    /// file cannot be opened. A read error ends the stream early, as in Swift; the size check catches the short read.
    /// </summary>
    public static (string Hex, long Size)? Sha256Hex(string path)
    {
        if (string.IsNullOrEmpty(path)) return null;
        FileStream fs;
        try { fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, bufferSize: 1, FileOptions.SequentialScan); }
        catch (Exception) { return null; }
        using (fs)
        using (var hasher = IncrementalHash.CreateHash(HashAlgorithmName.SHA256))
        {
            var buf = new byte[1 << 20];
            long total = 0;
            while (true)
            {
                int n;
                try { n = fs.Read(buf, 0, buf.Length); }
                catch (Exception) { break; }
                if (n <= 0) break;
                hasher.AppendData(buf, 0, n);
                total += n;
            }
            return (Convert.ToHexStringLower(hasher.GetHashAndReset()), total);
        }
    }
}

/// <summary>
/// Port of Swift <c>UpdateSigning</c>, with BouncyCastle Ed25519. Keys are raw 32 bytes (private key = the RFC 8032
/// seed, as CryptoKit's <c>rawRepresentation</c> and tools/releasesign), signatures raw 64 bytes, both base64.
/// Nothing here throws on a malformed key or signature: it returns null or false.
/// </summary>
public static class UpdateSigning
{
    public const int PublicKeyBytes = 32;
    public const int PrivateKeyBytes = 32;
    public const int SignatureBytes = 64;

    /// <summary>UTF-8 of <c>pengu-update|&lt;version&gt;|&lt;build&gt;|&lt;sha256&gt;|&lt;size&gt;</c>.</summary>
    public static byte[] CanonicalMessage(string version, int build, string sha256, long size) =>
        Encoding.UTF8.GetBytes(string.Create(CultureInfo.InvariantCulture, $"pengu-update|{version}|{build}|{sha256}|{size}"));

    /// <summary>
    /// Port of <c>publicKey(base64:)</c>: trims whitespace and newlines, then the base64 must decode to exactly 32 bytes.
    /// Like CryptoKit's <c>PublicKey(rawRepresentation:)</c> only the length is checked here; a 32-byte value that is
    /// not a curve point is accepted and simply never verifies.
    /// </summary>
    public static byte[]? PublicKey(string? base64)
    {
        if (base64 is null) return null;
        var d = DecodeBase64(base64.Trim());
        return d is { Length: PublicKeyBytes } ? d : null;
    }

    /// <summary>The raw 32-byte public key for a raw 32-byte private key seed, or null when the seed is not 32 bytes.</summary>
    public static byte[]? PublicKeyFromPrivate(byte[]? privateKeySeed)
    {
        if (privateKeySeed is not { Length: PrivateKeyBytes }) return null;
        try { return new Ed25519PrivateKeyParameters(privateKeySeed, 0).GeneratePublicKey().GetEncoded(); }
        catch (Exception) { return null; }
    }

    /// <summary>Ed25519 signature (64 bytes) of <paramref name="message"/>, or null when the seed is not 32 bytes.</summary>
    public static byte[]? Sign(byte[] message, byte[]? privateKeySeed)
    {
        ArgumentNullException.ThrowIfNull(message);
        if (privateKeySeed is not { Length: PrivateKeyBytes }) return null;
        try
        {
            var signer = new Ed25519Signer();
            signer.Init(true, new Ed25519PrivateKeyParameters(privateKeySeed, 0));
            signer.BlockUpdate(message, 0, message.Length);
            return signer.GenerateSignature();
        }
        catch (Exception) { return null; }
    }

    /// <summary>Port of <c>sign(version:build:sha256:size:key:)</c>: base64 signature over the canonical message, or null.</summary>
    public static string? Sign(string version, int build, string sha256, long size, byte[]? privateKeySeed)
    {
        var sig = Sign(CanonicalMessage(version, build, sha256, size), privateKeySeed);
        return sig is null ? null : Convert.ToBase64String(sig);
    }

    /// <summary>
    /// Ed25519 verification (CryptoKit <c>isValidSignature</c>). False for a key that is not 32 bytes or not a valid
    /// point, a signature that is not 64 bytes, or a signature that does not match. Never throws.
    /// </summary>
    public static bool Verify(byte[]? publicKey, byte[]? message, byte[]? signature)
    {
        if (publicKey is not { Length: PublicKeyBytes } || signature is not { Length: SignatureBytes } || message is null) return false;
        try
        {
            var verifier = new Ed25519Signer();
            verifier.Init(false, new Ed25519PublicKeyParameters(publicKey, 0));
            verifier.BlockUpdate(message, 0, message.Length);
            return verifier.VerifySignature(signature);
        }
        catch (Exception) { return false; }
    }

    /// <summary>
    /// Foundation <c>Data(base64Encoded:)</c>: standard alphabet with padding, no whitespace or other characters
    /// (Convert alone would skip spaces and newlines). Null when not valid.
    /// </summary>
    public static byte[]? DecodeBase64(string? s)
    {
        if (s is null) return null;
        foreach (var c in s) if (c is ' ' or '\t' or '\r' or '\n') return null;
        var buf = new byte[(s.Length / 4 + 1) * 3];
        return Convert.TryFromBase64String(s, buf, out int n) ? buf[..n] : null;
    }
}

/// <summary>Port of Swift <c>UpdateVerifyError</c>.</summary>
public enum UpdateVerifyError { BadPublicKey, BadSignatureEncoding, SignatureMismatch, SizeMismatch, HashMismatch, Unreadable }

/// <summary>Port of Swift <c>UpdateVerifyError</c> thrown as an exception. <see cref="Exception.Message"/> is the Swift description.</summary>
public sealed class UpdateVerifyException : Exception
{
    public UpdateVerifyError Kind { get; }

    public UpdateVerifyException(UpdateVerifyError kind) : base(Describe(kind)) => Kind = kind;

    /// <summary>Same as <see cref="Exception.Message"/>: the Swift <c>description</c>.</summary>
    public string Description => Message;

    public static string Describe(UpdateVerifyError kind) => kind switch
    {
        UpdateVerifyError.BadPublicKey => "the app's update key is missing or malformed",
        UpdateVerifyError.BadSignatureEncoding => "the update signature is malformed",
        UpdateVerifyError.SignatureMismatch => "the update signature does not match",
        UpdateVerifyError.SizeMismatch => "the downloaded file has the wrong size",
        UpdateVerifyError.HashMismatch => "the downloaded file does not match its checksum",
        _ => "the downloaded file could not be read",
    };
}

/// <summary>Port of Swift <c>UpdateVerifier</c>. Each method throws <see cref="UpdateVerifyException"/> on failure.</summary>
public static class UpdateVerifier
{
    /// <summary>Step 1, before any download: the manifest's fields are signed by the maintainer.</summary>
    public static void VerifyManifestSignature(UpdateManifest m, string? publicKeyBase64)
    {
        ArgumentNullException.ThrowIfNull(m);
        var key = UpdateSigning.PublicKey(publicKeyBase64) ?? throw new UpdateVerifyException(UpdateVerifyError.BadPublicKey);
        var sig = UpdateSigning.DecodeBase64(m.Signature);
        if (sig is not { Length: UpdateSigning.SignatureBytes }) throw new UpdateVerifyException(UpdateVerifyError.BadSignatureEncoding);
        if (!UpdateSigning.Verify(key, m.CanonicalMessage, sig)) throw new UpdateVerifyException(UpdateVerifyError.SignatureMismatch);
    }

    /// <summary>Step 2, after the download: size and sha256 of the zip equal the (signed) manifest.</summary>
    public static void VerifyFile(string path, UpdateManifest m)
    {
        ArgumentNullException.ThrowIfNull(m);
        var r = UpdateHash.Sha256Hex(path) ?? throw new UpdateVerifyException(UpdateVerifyError.Unreadable);
        if (r.Size != m.Size) throw new UpdateVerifyException(UpdateVerifyError.SizeMismatch);
        if (r.Hex != m.Sha256) throw new UpdateVerifyException(UpdateVerifyError.HashMismatch);
    }

    /// <summary>Both steps (Swift <c>verify(zipAt:manifest:publicKeyBase64:)</c>).</summary>
    public static void Verify(string zipPath, UpdateManifest m, string? publicKeyBase64)
    {
        VerifyManifestSignature(m, publicKeyBase64);
        VerifyFile(zipPath, m);
    }
}

// MARK: - Decision

/// <summary>The cases of Swift <c>UpdateDecision</c>.</summary>
public enum UpdateDecisionKind
{
    UpToDate,
    Available,
    /// <summary>Newer, but the user chose to skip this version.</summary>
    Skipped,
    /// <summary>The manifest is older than what runs.</summary>
    DowngradeRefused,
    /// <summary>minOS is above this Windows version; <see cref="UpdateDecision.MinOS"/> holds it.</summary>
    NeedsNewerOS,
    /// <summary>A version is unparseable.</summary>
    Invalid,
}

/// <summary>Port of Swift <c>UpdateDecision</c>. <see cref="MinOS"/> is set only for <see cref="UpdateDecisionKind.NeedsNewerOS"/>.</summary>
public readonly record struct UpdateDecision(UpdateDecisionKind Kind, string? MinOS = null)
{
    public static UpdateDecision UpToDate => new(UpdateDecisionKind.UpToDate);
    public static UpdateDecision Available => new(UpdateDecisionKind.Available);
    public static UpdateDecision Skipped => new(UpdateDecisionKind.Skipped);
    public static UpdateDecision DowngradeRefused => new(UpdateDecisionKind.DowngradeRefused);
    public static UpdateDecision NeedsNewerOS(string minOS) => new(UpdateDecisionKind.NeedsNewerOS, minOS);
    public static UpdateDecision Invalid => new(UpdateDecisionKind.Invalid);

    /// <summary>The Swift case text: <c>upToDate</c>, <c>needsNewerOS("10.0.22000")</c>, ...</summary>
    public override string ToString() => Kind switch
    {
        UpdateDecisionKind.UpToDate => "upToDate",
        UpdateDecisionKind.Available => "available",
        UpdateDecisionKind.Skipped => "skipped",
        UpdateDecisionKind.DowngradeRefused => "downgradeRefused",
        UpdateDecisionKind.NeedsNewerOS => $"needsNewerOS(\"{MinOS}\")",
        _ => "invalid",
    };

    /// <summary>
    /// Port of <c>UpdateDecision.evaluate</c>. <paramref name="osVersion"/> is this Windows version, at most three
    /// parts (e.g. "10.0.19045"; a four-part "10.0.19045.1234" does not parse and gives Invalid, as in Swift).
    /// <paramref name="ignoreSkip"/> is true for a manual "Check for updates" (the user asked, so show it).
    /// </summary>
    public static UpdateDecision Evaluate(UpdateManifest m, string currentVersion, int currentBuild, string osVersion,
                                          string? skippedVersion, bool ignoreSkip = false)
    {
        ArgumentNullException.ThrowIfNull(m);
        var @new = UpdateVersion.Parse(m.Version);
        var cur = UpdateVersion.Parse(currentVersion);
        var os = UpdateVersion.Parse(osVersion);
        var need = UpdateVersion.Parse(m.MinOS);
        if (@new is null || cur is null || os is null || need is null) return Invalid;
        int c = UpdateVersion.Compare(@new, m.Build, cur, currentBuild);
        if (c < 0) return DowngradeRefused;
        if (c == 0) return UpToDate;
        if (UpdateVersion.Compare(os, need) < 0) return NeedsNewerOS(m.MinOS);
        if (!ignoreSkip && skippedVersion is not null && skippedVersion == m.Version) return Skipped;
        return Available;
    }
}

// MARK: - Schedule policy

/// <summary>Port of Swift <c>UpdatePolicy</c>: when to check.</summary>
public static class UpdatePolicy
{
    public const string EnabledKey = "pengu.pref.updateCheck";
    public const string SkippedKey = "pengu.update.skippedVersion";
    public const string LastAttemptKey = "pengu.update.lastAttempt";
    public const string LastSuccessKey = "pengu.update.lastSuccess";

    /// <summary>Periodic check.</summary>
    public static readonly TimeSpan Interval = TimeSpan.FromHours(24);
    /// <summary>Never automatic more often than this.</summary>
    public static readonly TimeSpan MinGap = TimeSpan.FromHours(6);
    /// <summary>A manual check can repeat after this.</summary>
    public static readonly TimeSpan ManualDebounce = TimeSpan.FromSeconds(10);

    public enum Trigger { Launch, Periodic, Manual }

    /// <summary>
    /// <paramref name="lastAttempt"/> is the last time ANY check ran (success or not), so failures don't retry in a
    /// loop. A last attempt in the future (clock moved back) allows a check.
    /// </summary>
    public static bool ShouldCheck(Trigger trigger, DateTimeOffset now, DateTimeOffset? lastAttempt, bool enabled, bool inFlight = false)
    {
        if (inFlight) return false;
        TimeSpan? since = lastAttempt is { } last ? now - last : null;
        switch (trigger)
        {
            case Trigger.Manual:
                if (since is not { } m) return true;
                return m < TimeSpan.Zero || m >= ManualDebounce;
            case Trigger.Launch:
                if (!enabled) return false;
                if (since is not { } l) return true;
                return l < TimeSpan.Zero || l >= MinGap;
            default:
                if (!enabled) return false;
                if (since is not { } p) return true;
                return p < TimeSpan.Zero || p >= Interval;
        }
    }

    /// <summary>How long the periodic loop should sleep before looking again: between one minute and one hour.</summary>
    public static TimeSpan NextWake(DateTimeOffset now, DateTimeOffset? lastAttempt)
    {
        if (lastAttempt is not { } last) return TimeSpan.FromSeconds(60);
        var due = last + Interval - now;
        var min = TimeSpan.FromSeconds(60);
        var max = TimeSpan.FromSeconds(3600);
        return due < min ? min : due > max ? max : due;
    }

    /// <summary>Port of <c>isEnabled(_:)</c> without UserDefaults: <paramref name="stored"/> is the saved toggle, or null when never set (defaults on).</summary>
    public static bool IsEnabled(bool? stored) => stored ?? true;
}

// MARK: - Misc pure helpers

/// <summary>Port of Swift <c>UpdateText</c>.</summary>
public static class UpdateText
{
    /// <summary>"Checked 3 min ago" style text for the About page, relative to now.</summary>
    public static string LastChecked(DateTimeOffset? date) => LastChecked(date, DateTimeOffset.Now);

    /// <summary>"Never", "Just now", "N min ago", "N h ago" or "N d ago" (truncated).</summary>
    public static string LastChecked(DateTimeOffset? date, DateTimeOffset now)
    {
        if (date is not { } d) return "Never";
        double s = (now - d).TotalSeconds;
        if (s < 60) return "Just now";
        if (s < 3600) return string.Create(CultureInfo.InvariantCulture, $"{(long)(s / 60)} min ago");
        if (s < 86400) return string.Create(CultureInfo.InvariantCulture, $"{(long)(s / 3600)} h ago");
        return string.Create(CultureInfo.InvariantCulture, $"{(long)(s / 86400)} d ago");
    }
}
