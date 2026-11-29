using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Text.Json.Nodes;
using Org.BouncyCastle.Crypto.Parameters;
using Org.BouncyCastle.Security;
using Pengu.Core.Update;

// releasesign for Windows (port of tools/releasesign/main.swift). The private key is never printed.
//
//   keygen   <keyfile>                                   create the key if missing; prints ONLY the public key
//   pubkey   <keyfile>                                   prints the public key
//   sign     <keyfile> <file> <version> <build>          prints sha256=, size=, signature=
//   verify   <pubkey-b64> <file> <version> <build> <sig> prints OK, or INVALID (exit 2)
//   manifest <keyfile> <file> <version> <build> <url> <minOS> <notes.md> <out.json>   writes latest-windows.json
//   check    <pubkey-b64> <manifest.json> <file> [--local] parses the manifest like the app and verifies it (exit 2 if not)

static int Fail(string m) { Console.Error.WriteLine(m); return 1; }

static byte[] LoadKey(string path)
{
    string text;
    try { text = File.ReadAllText(path); } catch { throw new InvalidOperationException($"cannot read a valid key at {path}"); }
    byte[] raw;
    try { raw = Convert.FromBase64String(text.Trim()); } catch { throw new InvalidOperationException($"cannot read a valid key at {path}"); }
    if (raw.Length != 32) throw new InvalidOperationException($"cannot read a valid key at {path}");
    return raw;
}

static string PublicOf(byte[] seed) => Convert.ToBase64String(new Ed25519PrivateKeyParameters(seed, 0).GeneratePublicKey().GetEncoded());

/// <summary>New key file: never overwrites (FileMode.CreateNew), and only the current user may read it (inheritance
/// off, one rule for the user: the Windows form of the Mac's mode 0600 in a 0700 folder).</summary>
static void WriteNewKey(string path, byte[] seed)
{
    var me = WindowsIdentity.GetCurrent().User!;
    string dir = Path.GetDirectoryName(Path.GetFullPath(path))!;
    if (!Directory.Exists(dir))
    {
        var ds = new DirectorySecurity();
        ds.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);
        ds.AddAccessRule(new FileSystemAccessRule(me, FileSystemRights.FullControl, InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        new DirectoryInfo(dir).Create(ds);
    }
    var fs = new FileSecurity();
    fs.SetAccessRuleProtection(isProtected: true, preserveInheritance: false);
    fs.AddAccessRule(new FileSystemAccessRule(me, FileSystemRights.FullControl, AccessControlType.Allow));
    using var f = new FileInfo(path).Create(FileMode.CreateNew, FileSystemRights.Write | FileSystemRights.ReadPermissions, FileShare.None, 4096, FileOptions.None, fs);
    var bytes = Encoding.ASCII.GetBytes(Convert.ToBase64String(seed) + "\n");
    f.Write(bytes);
}

static (string Hex, long Size) HashFile(string path) =>
    UpdateHash.Sha256Hex(path) is { } r ? (r.Hex, r.Size) : throw new InvalidOperationException($"cannot read {path}");

try
{
    if (args.Length == 0) return Fail("usage: releasesign keygen|pubkey|sign|verify|manifest|check ...");
    switch (args[0])
    {
        case "keygen":
        {
            if (args.Length != 2) return Fail("usage: releasesign keygen <keyfile>");
            if (File.Exists(args[1]))
            {
                Console.Error.WriteLine("key already exists, not overwriting");
                Console.WriteLine(PublicOf(LoadKey(args[1])));
                return 0;
            }
            var key = new Ed25519PrivateKeyParameters(new SecureRandom());
            byte[] seed = key.GetEncoded();
            WriteNewKey(args[1], seed);
            Console.WriteLine(PublicOf(seed));
            return 0;
        }
        case "pubkey":
            if (args.Length != 2) return Fail("usage: releasesign pubkey <keyfile>");
            Console.WriteLine(PublicOf(LoadKey(args[1])));
            return 0;
        case "sign":
        {
            if (args.Length != 5 || !int.TryParse(args[4], out int build) || UpdateVersion.Parse(args[3]) == null)
                return Fail("usage: releasesign sign <keyfile> <file> <version> <build>");
            var (hex, size) = HashFile(args[2]);
            string sig = UpdateSigning.Sign(args[3], build, hex, size, LoadKey(args[1])) ?? throw new InvalidOperationException("signing failed");
            Console.WriteLine($"sha256={hex}");
            Console.WriteLine($"size={size}");
            Console.WriteLine($"signature={sig}");
            return 0;
        }
        case "verify":
        {
            if (args.Length != 6 || !int.TryParse(args[4], out int build)) return Fail("usage: releasesign verify <pubkey> <file> <version> <build> <signature>");
            var (hex, size) = HashFile(args[2]);
            bool ok = UpdateSigning.Verify(UpdateSigning.PublicKey(args[1]), UpdateSigning.CanonicalMessage(args[3], build, hex, size),
                                           UpdateSigning.DecodeBase64(args[5]));
            Console.WriteLine(ok ? "OK" : "INVALID");
            return ok ? 0 : 2;
        }
        case "manifest":
        {
            if (args.Length != 9 || !int.TryParse(args[4], out int build) || build < 0 || UpdateVersion.Parse(args[3]) == null || UpdateVersion.Parse(args[6]) == null)
                return Fail("usage: releasesign manifest <keyfile> <file> <version> <build> <url> <minOS> <notes.md> <out.json>");
            var (hex, size) = HashFile(args[2]);
            string sig = UpdateSigning.Sign(args[3], build, hex, size, LoadKey(args[1])) ?? throw new InvalidOperationException("signing failed");
            string notes = File.Exists(args[7]) ? File.ReadAllText(args[7]).Trim() : "";
            var o = new JsonObject
            {
                ["version"] = args[3], ["build"] = build, ["minOS"] = args[6], ["url"] = args[5],
                ["sha256"] = hex, ["size"] = size, ["signature"] = sig, ["notes"] = notes,
                ["published"] = DateTimeOffset.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'"),
            };
            byte[] json = Encoding.UTF8.GetBytes(o.ToJsonString(new System.Text.Json.JsonSerializerOptions { WriteIndented = true }) + "\n");
            // Self-check with the app's own parser before writing anything.
            UpdateManifest.Parse(json, allowInsecureUrls: args[5].StartsWith("file:", StringComparison.OrdinalIgnoreCase));
            File.WriteAllBytes(args[8], json);
            Console.WriteLine($"wrote {args[8]} (sha256={hex}, size={size})");
            return 0;
        }
        case "check":
        {
            if (args.Length is < 4 or > 5) return Fail("usage: releasesign check <pubkey> <manifest.json> <file> [--local]");
            var m = UpdateManifest.Parse(File.ReadAllBytes(args[2]), allowInsecureUrls: args.Length == 5 && args[4] == "--local");
            try { UpdateVerifier.Verify(args[3], m, args[1]); }
            catch (UpdateVerifyException e) { Console.WriteLine($"INVALID: {e.Message}"); return 2; }
            Console.WriteLine($"OK: {m.Version} ({m.Build}), {m.Size} bytes, signature and SHA-256 verified");
            return 0;
        }
        default:
            return Fail($"unknown command {args[0]}");
    }
}
catch (Exception e) when (e is InvalidOperationException or UpdateManifestException or IOException or UnauthorizedAccessException)
{
    return Fail(e.Message);
}
