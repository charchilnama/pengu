using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Pengu.Core.Update;
using Pengu.Tests.Golden;
using Xunit;

namespace Pengu.Tests;

/// <summary>
/// Port of the UpdateLogic parts of Tests/UpdateTests.swift (versions, manifest, signatures, decision, policy, text),
/// plus RFC 8032 Ed25519 vectors, tamper cases, a Sign/verify cross-check, file checks and a CryptoKit interop check.
/// Not ported (macOS only): the installer swap script (UpdateInstallerScript, /bin/sh) and the end-to-end pipeline
/// (UpdatePipeline, URLSession, ditto, codesign, Info.plist bundles).
/// </summary>
public class UpdateLogicTests
{
    static UpdateVersion V(string s) => UpdateVersion.Parse(s) ?? throw new InvalidOperationException($"bad version {s}");

    const string DefaultUrl = "https://github.com/charchilnama/pengu/releases/download/v1.2.0/Pengu-1.2.0.zip";
    static readonly string DefaultSig = Convert.ToBase64String(Enumerable.Repeat((byte)7, 64).ToArray());

    /// <summary>Pass as notes / published to leave the key out (Swift passes nil).</summary>
    static readonly object Omit = new();

    /// <summary>Swift <c>manifestJSON</c>: values are boxed so a test can put any JSON type in a field; null means the default.</summary>
    static byte[] ManifestJson(string version = "1.2.0", object? build = null, string minOS = "10.0", string url = DefaultUrl,
                               string? sha = null, object? size = null, string? sig = null, object? notes = null,
                               object? published = null, string[]? drop = null)
    {
        var d = new Dictionary<string, object?>
        {
            ["version"] = version, ["build"] = build ?? 5, ["minOS"] = minOS, ["url"] = url,
            ["sha256"] = sha ?? new string('a', 64), ["size"] = size ?? 1000, ["signature"] = sig ?? DefaultSig,
        };
        if (notes != Omit) d["notes"] = notes ?? "Notes";
        if (published != Omit) d["published"] = published ?? "2026-11-28";
        foreach (var k in drop ?? []) d.Remove(k);
        return JsonSerializer.SerializeToUtf8Bytes(d);
    }

    static byte[] ManifestJsonNoOptionals() => ManifestJson(notes: Omit, published: Omit);

    /// <summary>Swift <c>parseError</c>: null when the manifest parses.</summary>
    static (UpdateManifestError Kind, string? Key)? ParseError(byte[] data, bool insecure = false)
    {
        try { UpdateManifest.Parse(data, allowInsecureUrls: insecure); return null; }
        catch (UpdateManifestException e) { return (e.Kind, e.Key); }
    }

    static (UpdateManifestError Kind, string? Key)? E(UpdateManifestError kind, string? key = null) => (kind, key);

    static UpdateVerifyError? VerifyError(Action body)
    {
        try { body(); return null; }
        catch (UpdateVerifyException e) { return e.Kind; }
    }

    static byte[] Hex(string s) => Convert.FromHexString(s);

    /// <summary>A temp directory removed on dispose.</summary>
    sealed class TempDir : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "pengu-updtest-" + Guid.NewGuid().ToString("N"));
        public TempDir() => Directory.CreateDirectory(Path);
        public string File(string name) => System.IO.Path.Combine(Path, name);
        public void Dispose() { try { Directory.Delete(Path, recursive: true); } catch (IOException) { } catch (UnauthorizedAccessException) { } }
    }

    /// <summary>The Swift "signatures" fixture: a fresh key, a 5000-byte zip, its hash and signature.</summary>
    sealed class SignedRelease : IDisposable
    {
        public readonly TempDir Work = new();
        public readonly byte[] Priv = RandomNumberGenerator.GetBytes(32);
        public readonly string Pub;
        public readonly byte[] ZipBytes = Enumerable.Range(0, 5000).Select(i => (byte)(i % 251)).ToArray();
        public readonly string ZipPath;
        public readonly string Sha;
        public readonly string Signed;

        public SignedRelease()
        {
            Pub = Convert.ToBase64String(UpdateSigning.PublicKeyFromPrivate(Priv)!);
            ZipPath = Work.File("a.zip");
            File.WriteAllBytes(ZipPath, ZipBytes);
            Sha = UpdateHash.Sha256Hex(ZipBytes);
            Signed = UpdateSigning.Sign("1.2.0", 5, Sha, ZipBytes.Length, Priv)!;
        }

        public UpdateManifest Man(string version = "1.2.0", int build = 5, string? sha = null, long? size = null, string? sig = null) =>
            UpdateManifest.Parse(ManifestJson(version: version, build: build, sha: sha ?? Sha, size: size ?? ZipBytes.Length, sig: sig ?? Signed));

        public void Dispose() => Work.Dispose();
    }

    // ---------- versions

    [Fact]
    public void VersionOrdering()
    {
        Assert.True(V("1.2.3") < V("1.2.4"), "patch");
        Assert.True(V("1.10.0") > V("1.9.9"), "numeric not lexical");
        Assert.True(V("1.2") == V("1.2.0"), "short form pads");
        Assert.True(V("2") > V("1.99.99"), "major only");
        Assert.True(V("1.0.0-beta.1") < V("1.0.0"), "pre-release below release");
        Assert.True(V("1.0.0-beta.1") < V("1.0.0-beta.2"), "beta.1 < beta.2");
        Assert.True(V("1.0.0-beta.2") < V("1.0.0-beta.10"), "numeric identifiers");
        Assert.True(V("1.0.0-alpha") < V("1.0.0-beta"), "alpha < beta");
        Assert.True(V("1.0.0-1") < V("1.0.0-alpha"), "numeric below alphanumeric");
        Assert.True(V("1.0.0-beta") < V("1.0.0-beta.1"), "shorter pre-release first");
    }

    [Fact]
    public void VersionCompareWithBuild()
    {
        Assert.True(UpdateVersion.Compare(V("1.0.0"), 1, V("1.0.0"), 2) < 0, "build tie-break lower");
        Assert.True(UpdateVersion.Compare(V("1.0.0"), 3, V("1.0.0"), 2) > 0, "build tie-break higher");
        Assert.True(UpdateVersion.Compare(V("1.0.1"), 1, V("1.0.0"), 99) > 0, "version beats build");
        Assert.Equal(0, UpdateVersion.Compare(V("1.0"), 4, V("1.0.0"), 4));
    }

    [Theory]
    [InlineData("")]
    [InlineData("a.b")]
    [InlineData("1..2")]
    [InlineData("1.2.3.4")]
    [InlineData("v1.2.3")]
    [InlineData("1.2.3-")]
    [InlineData("-1")]
    [InlineData("1.2.x")]
    [InlineData("1.2.3-be ta")]
    [InlineData("9999999999.0.0")]
    [InlineData("1.2.3\0")]
    public void VersionRejects(string bad) => Assert.Null(UpdateVersion.Parse(bad));

    [Fact]
    public void VersionParseDetails()
    {
        var v = V(" 1.2.3-rc.1 ");
        Assert.Equal(new[] { 1, 2, 3 }, v.Numbers);
        Assert.Equal(new[] { "rc", "1" }, v.Prerelease);
        Assert.Equal("1.2.3-rc.1", v.Text);
        Assert.Equal("1.2.3-rc.1", v.ToString());
        Assert.Equal(new[] { 1, 0, 0 }, V("1").Numbers);
        Assert.Empty(V("1.2").Prerelease);
        Assert.Null(UpdateVersion.Parse("1.2.3\n"));           // Swift trims .whitespaces only, not newlines
        Assert.Null(UpdateVersion.Parse("1.2.3-é"));
        Assert.Null(UpdateVersion.Parse(new string('1', 65)));
        Assert.Null(UpdateVersion.Parse(null));
        // IComparable, Equals and hash agree with Compare.
        var sorted = new[] { V("1.0.0"), V("1.0.0-beta.2"), V("0.9"), V("1.0.0-alpha") }.Order().Select(x => x.Text);
        Assert.Equal(new[] { "0.9", "1.0.0-alpha", "1.0.0-beta.2", "1.0.0" }, sorted);
        Assert.True(V("1.2").Equals(V("1.2.0")));
        Assert.Equal(V("1.2").GetHashCode(), V("1.2.0").GetHashCode());
        Assert.Equal(0, V("1.2").CompareTo((object)V("1.2.0")));
    }

    // ---------- manifest parsing

    [Fact]
    public void GoodManifestParses()
    {
        var good = UpdateManifest.Parse(ManifestJson());
        Assert.Equal("1.2.0", good.Version);
        Assert.Equal(5, good.Build);
        Assert.Equal(1000, good.Size);
        Assert.Equal("Notes", good.Notes);
        Assert.Equal("2026-11-28", good.Published);
        Assert.Equal("10.0", good.MinOS);
        Assert.Equal(new Uri(DefaultUrl), good.Url);
        Assert.Equal(V("1.2.0"), good.ParsedVersion);
    }

    [Fact]
    public void ManifestNotJsonOrNotObject()
    {
        Assert.Equal(E(UpdateManifestError.NotJson), ParseError("nope"u8.ToArray()));
        Assert.Equal(E(UpdateManifestError.NotAnObject), ParseError("[1,2]"u8.ToArray()));
    }

    [Theory]
    [InlineData("version")]
    [InlineData("build")]
    [InlineData("minOS")]
    [InlineData("url")]
    [InlineData("sha256")]
    [InlineData("size")]
    [InlineData("signature")]
    public void ManifestMissingField(string k) => Assert.Equal(E(UpdateManifestError.Missing, k), ParseError(ManifestJson(drop: [k])));

    [Fact]
    public void ManifestOptionalFields()
    {
        Assert.Null(ParseError(ManifestJsonNoOptionals()));
        var m = UpdateManifest.Parse(ManifestJsonNoOptionals());
        Assert.Equal("", m.Notes);
        Assert.Equal("", m.Published);
    }

    [Fact]
    public void ManifestFieldTypesAndRanges()
    {
        Assert.Equal(E(UpdateManifestError.WrongType, "build"), ParseError(ManifestJson(build: "5")));
        Assert.Equal(E(UpdateManifestError.WrongType, "build"), ParseError(ManifestJson(build: true)));
        Assert.Equal(E(UpdateManifestError.Invalid, "build"), ParseError(ManifestJson(build: 5.5)));
        Assert.Equal(E(UpdateManifestError.Invalid, "build"), ParseError(ManifestJson(build: -1)));
        Assert.Equal(E(UpdateManifestError.WrongType, "size"), ParseError(ManifestJson(size: "1000")));
        Assert.Equal(E(UpdateManifestError.Invalid, "size"), ParseError(ManifestJson(size: 0)));
        Assert.Equal(E(UpdateManifestError.Invalid, "size"), ParseError(ManifestJson(size: UpdateManifest.MaxZipBytes + 1)));
        Assert.Equal(E(UpdateManifestError.Invalid, "version"), ParseError(ManifestJson(version: "banana")));
        Assert.Equal(E(UpdateManifestError.Invalid, "minOS"), ParseError(ManifestJson(minOS: "x")));
        Assert.Equal(E(UpdateManifestError.Invalid, "sha256"), ParseError(ManifestJson(sha: "ABC")));
        Assert.Equal(E(UpdateManifestError.Invalid, "sha256"), ParseError(ManifestJson(sha: new string('A', 64))));
        Assert.Equal(E(UpdateManifestError.Invalid, "signature"), ParseError(ManifestJson(sig: "!!!")));
        Assert.Equal(E(UpdateManifestError.Invalid, "signature"), ParseError(ManifestJson(sig: Convert.ToBase64String(Enumerable.Repeat((byte)1, 32).ToArray()))));
        Assert.Equal(E(UpdateManifestError.WrongType, "notes"), ParseError(ManifestJson(notes: 12)));
        Assert.Equal(E(UpdateManifestError.Invalid, "notes"), ParseError(ManifestJson(notes: new string('x', 20_001))));
        Assert.Equal(E(UpdateManifestError.TooLarge), ParseError(new byte[UpdateManifest.MaxManifestBytes + 1]));
    }

    [Fact]
    public void ManifestUrlRules()
    {
        Assert.Equal(E(UpdateManifestError.Invalid, "url"), ParseError(ManifestJson(url: "http://example.com/a.zip")));
        Assert.Equal(E(UpdateManifestError.Invalid, "url"), ParseError(ManifestJson(url: "file:///tmp/a.zip")));
        Assert.Null(ParseError(ManifestJson(url: "file:///tmp/a.zip"), insecure: true));
        Assert.Equal(E(UpdateManifestError.Invalid, "url"), ParseError(ManifestJson(url: "http://example.com/a.zip"), insecure: true));
        Assert.Equal(E(UpdateManifestError.Invalid, "url"), ParseError(ManifestJson(url: "https://")));
    }

    [Fact]
    public void ManifestNumbersAndErrorTexts()
    {
        // Integer-valued numbers in any JSON spelling are accepted (Swift Int(exactly: doubleValue)).
        var text = Encoding.UTF8.GetString(ManifestJson());
        Assert.Contains("\"build\":5,", text);
        Assert.Equal(5, UpdateManifest.Parse(Encoding.UTF8.GetBytes(text.Replace("\"build\":5,", "\"build\":5.0,"))).Build);
        Assert.Equal(5, UpdateManifest.Parse(Encoding.UTF8.GetBytes(text.Replace("\"build\":5,", "\"build\":5e0,"))).Build);
        Assert.Equal(E(UpdateManifestError.Invalid, "build"), ParseError(Encoding.UTF8.GetBytes(text.Replace("\"build\":5,", "\"build\":5.000001,"))));
        // Duplicate keys: the last one wins (JSONSerialization builds a dictionary).
        Assert.Equal(9, UpdateManifest.Parse(Encoding.UTF8.GetBytes(text.Replace("\"build\":5,", "\"build\":5,\"build\":9,"))).Build);
        // A UTF-8 BOM is accepted; invalid UTF-8 is not JSON.
        Assert.Null(ParseError([0xEF, 0xBB, 0xBF, .. ManifestJson()]));
        var badUtf8 = ManifestJson();
        badUtf8[text.IndexOf("Notes", StringComparison.Ordinal)] = 0xFF;   // the text is ASCII: char index == byte index
        Assert.Equal(E(UpdateManifestError.NotJson), ParseError(badUtf8));
        Assert.Equal(E(UpdateManifestError.WrongType, "size"), ParseError(ManifestJson(size: false)));
        Assert.Equal(E(UpdateManifestError.WrongType, "version"), ParseError("{\"version\":1.2}"u8.ToArray()));
        Assert.Equal(E(UpdateManifestError.Invalid, "build"), ParseError(ManifestJson(build: 1_000_000_000)));
        // Unknown keys are ignored; null counts as missing.
        var withExtra = Encoding.UTF8.GetString(ManifestJson()).Replace("{", "{\"extra\":{\"deep\":[1,true,null]},");
        Assert.Null(ParseError(Encoding.UTF8.GetBytes(withExtra)));
        var nullSig = Encoding.UTF8.GetString(ManifestJson(drop: ["signature"])).Replace("{", "{\"signature\":null,");
        Assert.Equal(E(UpdateManifestError.Missing, "signature"), ParseError(Encoding.UTF8.GetBytes(nullSig)));
        // Top-level fragment is not JSON for JSONSerialization.
        Assert.Equal(E(UpdateManifestError.NotJson), ParseError("5"u8.ToArray()));
        Assert.Equal("manifest is not valid JSON", new UpdateManifestException(UpdateManifestError.NotJson).Message);
        Assert.Equal("manifest is too large", new UpdateManifestException(UpdateManifestError.TooLarge).Message);
        Assert.Equal("manifest is not a JSON object", new UpdateManifestException(UpdateManifestError.NotAnObject).Message);
        Assert.Equal("manifest is missing url", new UpdateManifestException(UpdateManifestError.Missing, "url").Message);
        Assert.Equal("manifest field build has the wrong type", new UpdateManifestException(UpdateManifestError.WrongType, "build").Message);
        Assert.Equal("manifest field sha256 is invalid", new UpdateManifestException(UpdateManifestError.Invalid, "sha256").Message);
    }

    // ---------- signatures

    [Fact]
    public void StreamedHashAndCanonicalMessage()
    {
        using var r = new SignedRelease();
        var h = UpdateHash.Sha256Hex(r.ZipPath);
        Assert.NotNull(h);
        Assert.Equal(r.Sha, h.Value.Hex);
        Assert.Equal(5000, h.Value.Size);
        Assert.Equal($"pengu-update|1.2.0|5|{r.Sha}|5000", Encoding.UTF8.GetString(r.Man().CanonicalMessage));
        Assert.Equal("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", UpdateHash.Sha256Hex([]));
        Assert.True(UpdateHash.IsHex64(r.Sha));
        Assert.False(UpdateHash.IsHex64(r.Sha.ToUpperInvariant()));
        Assert.False(UpdateHash.IsHex64(r.Sha[..63]));
    }

    [Fact]
    public void StreamedHashCrossesChunkBoundary()
    {
        using var t = new TempDir();
        var bytes = new byte[(1 << 20) * 2 + 17];
        new Random(42).NextBytes(bytes);
        var p = t.File("big.zip");
        File.WriteAllBytes(p, bytes);
        var h = UpdateHash.Sha256Hex(p);
        Assert.NotNull(h);
        Assert.Equal(UpdateHash.Sha256Hex(bytes), h.Value.Hex);
        Assert.Equal(bytes.Length, h.Value.Size);
        Assert.Null(UpdateHash.Sha256Hex(t.File("none.zip")));
        Assert.Null(UpdateHash.Sha256Hex(""));
    }

    [Fact]
    public void ValidReleaseAccepted()
    {
        using var r = new SignedRelease();
        Assert.Null(VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), r.Pub)));
    }

    [Fact]
    public void TamperedManifestFieldsRejected()
    {
        using var r = new SignedRelease();
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(version: "1.2.1"), r.Pub)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(build: 6), r.Pub)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(sha: new string('b', 64)), r.Pub)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(size: 4999), r.Pub)));
    }

    [Fact]
    public void TamperedOrTruncatedZipRejected()
    {
        using var r = new SignedRelease();
        var flipped = (byte[])r.ZipBytes.Clone();
        flipped[100] ^= 0xFF;
        var zip2 = r.Work.File("b.zip");
        File.WriteAllBytes(zip2, flipped);
        Assert.Equal(UpdateVerifyError.HashMismatch, VerifyError(() => UpdateVerifier.Verify(zip2, r.Man(), r.Pub)));
        var zip3 = r.Work.File("c.zip");
        File.WriteAllBytes(zip3, r.ZipBytes[..4000]);
        Assert.Equal(UpdateVerifyError.SizeMismatch, VerifyError(() => UpdateVerifier.Verify(zip3, r.Man(), r.Pub)));
    }

    [Fact]
    public void WrongOrMalformedKeyRejected()
    {
        using var r = new SignedRelease();
        var other = Convert.ToBase64String(UpdateSigning.PublicKeyFromPrivate(RandomNumberGenerator.GetBytes(32))!);
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), other)));
        Assert.Equal(UpdateVerifyError.BadPublicKey, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), "")));
        Assert.Equal(UpdateVerifyError.BadPublicKey, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), "AAAA")));
        Assert.Equal(UpdateVerifyError.BadPublicKey, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), null)));
        Assert.Equal(UpdateVerifyError.BadPublicKey, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), "not base64!")));
        // Surrounding whitespace and newlines are trimmed from the key (publicKey(base64:)).
        Assert.Null(VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(), " " + r.Pub + "\n")));
    }

    [Fact]
    public void BadSignaturesRejected()
    {
        using var r = new SignedRelease();
        var sigBytes = Convert.FromBase64String(r.Signed);
        var m = r.Man() with { Signature = Convert.ToBase64String(sigBytes[..63]) };
        Assert.Equal(UpdateVerifyError.BadSignatureEncoding, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, m, r.Pub)));
        var bad = (byte[])sigBytes.Clone();
        bad[0] ^= 1;
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.Verify(r.ZipPath, r.Man(sig: Convert.ToBase64String(bad)), r.Pub)));
        Assert.Equal(UpdateVerifyError.Unreadable, VerifyError(() => UpdateVerifier.Verify(r.Work.File("none.zip"), r.Man(), r.Pub)));
    }

    [Fact]
    public void VerifyErrorTexts()
    {
        Assert.Equal("the app's update key is missing or malformed", new UpdateVerifyException(UpdateVerifyError.BadPublicKey).Message);
        Assert.Equal("the update signature is malformed", new UpdateVerifyException(UpdateVerifyError.BadSignatureEncoding).Message);
        Assert.Equal("the update signature does not match", new UpdateVerifyException(UpdateVerifyError.SignatureMismatch).Message);
        Assert.Equal("the downloaded file has the wrong size", new UpdateVerifyException(UpdateVerifyError.SizeMismatch).Message);
        Assert.Equal("the downloaded file does not match its checksum", new UpdateVerifyException(UpdateVerifyError.HashMismatch).Message);
        Assert.Equal("the downloaded file could not be read", new UpdateVerifyException(UpdateVerifyError.Unreadable).Message);
    }

    // ---------- Ed25519 (RFC 8032 section 7.1) and malformed input

    [Theory]
    [InlineData("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
                "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
                "",
                "e5564300c360ac729086e2cc806e828a" + "84877f1eb8e5d974d873e06522490155" + "5fb8821590a33bacc61e39701cf9b46b" + "d25bf5f0595bbe24655141438e7a100b")]
    [InlineData("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
                "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
                "72",
                "92a009a9f0d4cab8720e820b5f642540" + "a2b27b5416503f8fb3762223ebdb69da" + "085ac1e43e15996e458f3613d0f11d8c" + "387b2eaeb4302aeeb00d291612bb0c00")]
    public void Rfc8032Vectors(string secretHex, string publicHex, string messageHex, string signatureHex)
    {
        byte[] secret = Hex(secretHex), pub = Hex(publicHex), msg = Hex(messageHex), sig = Hex(signatureHex);
        Assert.True(UpdateSigning.Verify(pub, msg, sig), "known signature verifies with the known public key");
        Assert.Equal(pub, UpdateSigning.PublicKeyFromPrivate(secret));
        Assert.Equal(sig, UpdateSigning.Sign(msg, secret));
        // The base64 path used by the app gives the same key.
        Assert.Equal(pub, UpdateSigning.PublicKey(Convert.ToBase64String(pub)));

        // Tampered message: one more byte, or one bit changed.
        Assert.False(UpdateSigning.Verify(pub, [.. msg, 0x00], sig));
        if (msg.Length > 0)
        {
            var m2 = (byte[])msg.Clone();
            m2[0] ^= 0x01;
            Assert.False(UpdateSigning.Verify(pub, m2, sig));
        }
        // Tampered signature: a bit in R, a bit in S, and S + L (non-canonical).
        foreach (int i in new[] { 0, 31, 32, 63 })
        {
            var s2 = (byte[])sig.Clone();
            s2[i] ^= 0x01;
            Assert.False(UpdateSigning.Verify(pub, msg, s2), $"flipped signature byte {i}");
        }
        Assert.False(UpdateSigning.Verify(pub, msg, AddLToS(sig)), "S + L is not accepted");
        // Wrong key.
        var otherPub = (byte[])pub.Clone();
        otherPub[0] ^= 0x01;
        Assert.False(UpdateSigning.Verify(otherPub, msg, sig));
    }

    /// <summary>Signature with S replaced by S + L (the group order): the same point equation, but not canonical.</summary>
    static byte[] AddLToS(byte[] sig)
    {
        var l = new System.Numerics.BigInteger(Hex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010"), isUnsigned: true, isBigEndian: false);
        var s = new System.Numerics.BigInteger(sig.AsSpan(32), isUnsigned: true, isBigEndian: false);
        var sum = (s + l).ToByteArray(isUnsigned: true, isBigEndian: false);
        var out_ = (byte[])sig.Clone();
        Array.Clear(out_, 32, 32);
        sum.CopyTo(out_, 32);
        return out_;
    }

    [Fact]
    public void MalformedKeysAndSignaturesNeverThrow()
    {
        var msg = "pengu-update|1.0.0|1|x|1"u8.ToArray();
        var seed = RandomNumberGenerator.GetBytes(32);
        var pub = UpdateSigning.PublicKeyFromPrivate(seed)!;
        var sig = UpdateSigning.Sign(msg, seed)!;
        Assert.True(UpdateSigning.Verify(pub, msg, sig));
        Assert.False(UpdateSigning.Verify(null, msg, sig));
        Assert.False(UpdateSigning.Verify(pub, msg, null));
        Assert.False(UpdateSigning.Verify(pub, null, sig));
        Assert.False(UpdateSigning.Verify(pub[..31], msg, sig));
        Assert.False(UpdateSigning.Verify([.. pub, 0], msg, sig));
        Assert.False(UpdateSigning.Verify(pub, msg, sig[..63]));
        Assert.False(UpdateSigning.Verify(pub, msg, [.. sig, 0]));
        Assert.False(UpdateSigning.Verify(pub, msg, new byte[64]));
        Assert.False(UpdateSigning.Verify(new byte[32], msg, sig));
        // y = 2^255 - 1 is not a canonical field element: not a valid point. Accepted as a 32-byte key (as CryptoKit),
        // never verifies.
        var notAPoint = Enumerable.Repeat((byte)0xFF, 31).Append((byte)0x7F).ToArray();
        Assert.False(UpdateSigning.Verify(notAPoint, msg, sig));
        Assert.NotNull(UpdateSigning.PublicKey(Convert.ToBase64String(notAPoint)));
        Assert.Null(UpdateSigning.Sign(msg, seed[..31]));
        Assert.Null(UpdateSigning.Sign(msg, null));
        Assert.Null(UpdateSigning.Sign("1.0.0", 1, new string('a', 64), 1, new byte[33]));
        Assert.Null(UpdateSigning.PublicKeyFromPrivate(new byte[31]));
        // Strict base64 (Data(base64Encoded:)): no embedded whitespace, padding required.
        Assert.Null(UpdateSigning.DecodeBase64("AAAA AAAA"));
        Assert.Null(UpdateSigning.DecodeBase64("AAAA\nAAAA"));
        Assert.Null(UpdateSigning.DecodeBase64("AAA"));
        Assert.Equal(new byte[6], UpdateSigning.DecodeBase64("AAAAAAAA"));
    }

    [Fact]
    public void ManifestSignedBySignVerifies()
    {
        var seed = RandomNumberGenerator.GetBytes(32);
        var pub = Convert.ToBase64String(UpdateSigning.PublicKeyFromPrivate(seed)!);
        var sha = UpdateHash.Sha256Hex("zip"u8.ToArray());
        var sig = UpdateSigning.Sign("2.0.0-beta.3", 41, sha, 3, seed);
        Assert.NotNull(sig);
        Assert.Equal(64, Convert.FromBase64String(sig).Length);
        var m = UpdateManifest.Parse(ManifestJson(version: "2.0.0-beta.3", build: 41, sha: sha, size: 3, sig: sig));
        Assert.Null(VerifyError(() => UpdateVerifier.VerifyManifestSignature(m, pub)));
        // Deterministic RFC 8032 signing: the same input gives the same signature.
        Assert.Equal(sig, UpdateSigning.Sign("2.0.0-beta.3", 41, sha, 3, seed));
        Assert.True(UpdateSigning.Verify(Convert.FromBase64String(pub), UpdateSigning.CanonicalMessage("2.0.0-beta.3", 41, sha, 3), Convert.FromBase64String(sig)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.VerifyManifestSignature(m with { Build = 42 }, pub)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.VerifyManifestSignature(m with { Version = "2.0.0-beta.4" }, pub)));
    }

    [Fact]
    public void FileVerificationCatchesOneByteAndSizeChanges()
    {
        using var t = new TempDir();
        var bytes = Enumerable.Range(0, 3000).Select(i => (byte)(i * 7)).ToArray();
        var m = UpdateManifest.Parse(ManifestJson(sha: UpdateHash.Sha256Hex(bytes), size: bytes.Length));
        var good = t.File("good.zip");
        File.WriteAllBytes(good, bytes);
        Assert.Null(VerifyError(() => UpdateVerifier.VerifyFile(good, m)));

        foreach (int i in new[] { 0, 1500, 2999 })
        {
            var changed = (byte[])bytes.Clone();
            changed[i] ^= 0x01;
            var p = t.File($"changed{i}.zip");
            File.WriteAllBytes(p, changed);
            Assert.Equal(UpdateVerifyError.HashMismatch, VerifyError(() => UpdateVerifier.VerifyFile(p, m)));
        }
        var longer = t.File("longer.zip");
        File.WriteAllBytes(longer, [.. bytes, 0]);
        Assert.Equal(UpdateVerifyError.SizeMismatch, VerifyError(() => UpdateVerifier.VerifyFile(longer, m)));
        var shorter = t.File("shorter.zip");
        File.WriteAllBytes(shorter, bytes[..^1]);
        Assert.Equal(UpdateVerifyError.SizeMismatch, VerifyError(() => UpdateVerifier.VerifyFile(shorter, m)));
        var empty = t.File("empty.zip");
        File.WriteAllBytes(empty, []);
        Assert.Equal(UpdateVerifyError.SizeMismatch, VerifyError(() => UpdateVerifier.VerifyFile(empty, m)));
        Assert.Equal(UpdateVerifyError.Unreadable, VerifyError(() => UpdateVerifier.VerifyFile(t.File("missing.zip"), m)));
    }

    /// <summary>
    /// Interop: a signature made by CryptoKit on the Mac (pinned in windows/spec/golden/update.json with the TEST ONLY
    /// key) verifies with BouncyCastle, and BouncyCastle derives the same public key from the published test seed.
    /// </summary>
    [Fact]
    public void CryptoKitSignatureFromGoldenVerifies()
    {
        var g = Spec.Golden("update.json");
        var key = g.GetProperty("testOnlyKey");
        var pub = key.GetProperty("publicKeyBase64").GetString()!;
        var otherPub = key.GetProperty("otherPublicKeyBase64").GetString()!;
        Assert.Equal(pub, Convert.ToBase64String(UpdateSigning.PublicKeyFromPrivate(Hex(key.GetProperty("seedHex").GetString()!))!));
        Assert.Equal(otherPub, Convert.ToBase64String(UpdateSigning.PublicKeyFromPrivate(Hex(key.GetProperty("otherSeedHex").GetString()!))!));
        var valid = g.GetProperty("manifests").EnumerateArray().First(e => e.GetProperty("name").GetString() == "valid");
        var m = UpdateManifest.Parse(Encoding.UTF8.GetBytes(valid.GetProperty("text").GetString()!));
        Assert.Equal(valid.GetProperty("canonicalMessage").GetString(), Encoding.UTF8.GetString(m.CanonicalMessage));
        Assert.Null(VerifyError(() => UpdateVerifier.VerifyManifestSignature(m, pub)));
        Assert.Equal(UpdateVerifyError.SignatureMismatch, VerifyError(() => UpdateVerifier.VerifyManifestSignature(m, otherPub)));
    }

    // ---------- decision

    static UpdateDecision Dec(UpdateManifest m, string cur = "1.0.0", int build = 1, string os = "10.0.19045", string? skip = null, bool ignore = false) =>
        UpdateDecision.Evaluate(m, cur, build, os, skip, ignore);

    /// <summary>The decision does not look at the signature, so the Swift man() fixture's signing is not needed here.</summary>
    static UpdateManifest Man(string version = "1.2.0", int build = 5) => UpdateManifest.Parse(ManifestJson(version: version, build: build));

    [Fact]
    public void DecisionVersions()
    {
        Assert.Equal(UpdateDecision.Available, Dec(Man(version: "1.2.0")));
        Assert.Equal(UpdateDecision.Available, Dec(Man(version: "1.0.0", build: 2)));
        Assert.Equal(UpdateDecision.UpToDate, Dec(Man(version: "1.0.0", build: 1)));
        Assert.Equal(UpdateDecision.DowngradeRefused, Dec(Man(version: "0.9.0", build: 50)));
        Assert.Equal(UpdateDecision.DowngradeRefused, Dec(Man(version: "1.0.0", build: 1), cur: "1.0.0", build: 2));
        Assert.Equal(UpdateDecision.DowngradeRefused, Dec(Man(version: "1.1.0-beta.1"), cur: "1.1.0", build: 1));
        Assert.Equal(UpdateDecision.Available, Dec(Man(version: "1.1.0"), cur: "1.1.0-beta.1", build: 1));
        Assert.Equal(UpdateDecision.Invalid, Dec(Man(version: "1.2.0"), cur: "garbage"));
    }

    [Fact]
    public void DecisionMinOS()
    {
        var needs = Dec(UpdateManifest.Parse(ManifestJson(minOS: "10.0.22000")), os: "10.0.19045");
        Assert.Equal(UpdateDecision.NeedsNewerOS("10.0.22000"), needs);
        Assert.Equal(UpdateDecisionKind.NeedsNewerOS, needs.Kind);
        Assert.Equal("10.0.22000", needs.MinOS);
        Assert.Equal("needsNewerOS(\"10.0.22000\")", needs.ToString());
        Assert.Equal(UpdateDecision.Available, Dec(UpdateManifest.Parse(ManifestJson(minOS: "10.0.19045")), os: "10.0.19045"));
        Assert.Equal(UpdateDecision.Available, Dec(UpdateManifest.Parse(ManifestJson(minOS: "10.0")), os: "10.0.19045"));
        // Windows reports four parts with the UBR; the caller must pass at most major.minor.build.
        Assert.Equal(UpdateDecision.Invalid, Dec(UpdateManifest.Parse(ManifestJson(minOS: "10.0")), os: "10.0.19045.1234"));
    }

    [Fact]
    public void DecisionSkip()
    {
        Assert.Equal(UpdateDecision.Skipped, Dec(Man(version: "1.2.0"), skip: "1.2.0"));
        Assert.Equal(UpdateDecision.Available, Dec(Man(version: "1.2.0"), skip: "1.2.0", ignore: true));
        Assert.Equal(UpdateDecision.Available, Dec(Man(version: "1.3.0"), skip: "1.2.0"));
        Assert.Equal("skipped", UpdateDecision.Skipped.ToString());
    }

    // ---------- policy

    static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
    static DateTimeOffset Ago(TimeSpan s) => Now - s;
    static readonly TimeSpan H = TimeSpan.FromHours(1);

    [Fact]
    public void PolicyShouldCheck()
    {
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Launch, Now, null, enabled: true), "launch: first run checks");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Launch, Now, Ago(5 * H), enabled: true), "launch: not within 6 h");
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Launch, Now, Ago(6 * H), enabled: true), "launch: after 6 h");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Launch, Now, null, enabled: false), "launch: off toggle");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Periodic, Now, Ago(23 * H), enabled: true), "periodic: not before 24 h");
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Periodic, Now, Ago(24 * H), enabled: true), "periodic: at 24 h");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Periodic, Now, Ago(48 * H), enabled: false), "periodic: off toggle");
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Manual, Now, Ago(TimeSpan.FromSeconds(60)), enabled: false), "manual works with the toggle off");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Manual, Now, Ago(TimeSpan.FromSeconds(2)), enabled: true), "manual debounced");
        Assert.False(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Manual, Now, null, enabled: true, inFlight: true), "no check while one runs");
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Launch, Now, Now + 3 * H, enabled: true), "clock moved back: allowed");
        Assert.True(UpdatePolicy.ShouldCheck(UpdatePolicy.Trigger.Manual, Now, Ago(UpdatePolicy.ManualDebounce), enabled: true), "manual at exactly the debounce");
    }

    [Fact]
    public void PolicyConstants()
    {
        Assert.Equal(TimeSpan.FromHours(24), UpdatePolicy.Interval);
        Assert.Equal(TimeSpan.FromHours(6), UpdatePolicy.MinGap);
        Assert.Equal(TimeSpan.FromSeconds(10), UpdatePolicy.ManualDebounce);
        Assert.Equal("pengu.pref.updateCheck", UpdatePolicy.EnabledKey);
        Assert.Equal("pengu.update.skippedVersion", UpdatePolicy.SkippedKey);
        Assert.Equal("pengu.update.lastAttempt", UpdatePolicy.LastAttemptKey);
        Assert.Equal("pengu.update.lastSuccess", UpdatePolicy.LastSuccessKey);
        Assert.Equal(256 * 1024, UpdateManifest.MaxManifestBytes);
        Assert.Equal(600L * 1024 * 1024, UpdateManifest.MaxZipBytes);
        Assert.Equal(20_000, UpdateManifest.MaxNotesChars);
    }

    [Fact]
    public void PolicyNextWake()
    {
        Assert.Equal(TimeSpan.FromSeconds(60), UpdatePolicy.NextWake(Now, null));
        Assert.Equal(TimeSpan.FromSeconds(360), UpdatePolicy.NextWake(Now, Ago(TimeSpan.FromSeconds(86040))));
        Assert.Equal(TimeSpan.FromSeconds(3600), UpdatePolicy.NextWake(Now, Ago(1 * H)));
        Assert.Equal(TimeSpan.FromSeconds(60), UpdatePolicy.NextWake(Now, Ago(30 * H)));
    }

    [Fact]
    public void PolicyToggleDefaultsOn()
    {
        Assert.True(UpdatePolicy.IsEnabled(null), "toggle defaults on");
        Assert.False(UpdatePolicy.IsEnabled(false), "toggle off is read");
        Assert.True(UpdatePolicy.IsEnabled(true));
    }

    [Fact]
    public void LastCheckedText()
    {
        Assert.Equal("Never", UpdateText.LastChecked(null));
        Assert.Equal("2 h ago", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(7200)), Now));
        Assert.Equal("Just now", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(59)), Now));
        Assert.Equal("1 min ago", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(60)), Now));
        Assert.Equal("59 min ago", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(3599)), Now));
        Assert.Equal("23 h ago", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(86399)), Now));
        Assert.Equal("3 d ago", UpdateText.LastChecked(Ago(TimeSpan.FromSeconds(259200)), Now));
        Assert.Equal("Just now", UpdateText.LastChecked(Now + H, Now));
    }
}
