import Foundation
import CryptoKit

// releasesign: Ed25519 keys + signatures for Pengu updates. Compiled together with
// Sources/Pengu/Update/UpdateLogic.swift (scripts/gen-update-key.sh builds it), so the signed
// message format is defined in exactly one place.
//
//   releasesign keygen <keyfile>                       creates the key if missing, prints ONLY the public key
//   releasesign pubkey <keyfile>                       prints the public key
//   releasesign sign <keyfile> <zip> <version> <build> prints sha256=, size= and signature= lines
//   releasesign verify <pubkey-b64> <zip> <version> <build> <signature-b64>
//
// The private key is never printed.

func fail(_ m: String) -> Never { FileHandle.standardError.write(Data((m + "\n").utf8)); exit(1) }

func loadKey(_ path: String) -> Curve25519.Signing.PrivateKey {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8),
          let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)), raw.count == 32,
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else { fail("cannot read a valid key at \(path)") }
    return key
}

func writeNewKey(_ path: String, _ key: Curve25519.Signing.PrivateKey) {
    let dir = (path as NSString).deletingLastPathComponent
    let fm = FileManager.default
    if !fm.fileExists(atPath: dir) {
        do { try fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { fail("cannot create \(dir)") }
    }
    // O_EXCL: never overwrite an existing key; mode 0600 from the first byte.
    let fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
    if fd < 0 { fail("cannot create key file (exists or not writable)") }
    let data = Data((key.rawRepresentation.base64EncodedString() + "\n").utf8)
    let ok = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) == data.count }
    close(fd)
    if !ok { fail("could not write key file") }
    chmod(path, 0o600)
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { fail("usage: releasesign keygen|pubkey|sign|verify ...") }

switch cmd {
case "keygen":
    guard args.count == 2 else { fail("usage: releasesign keygen <keyfile>") }
    let path = args[1]
    if FileManager.default.fileExists(atPath: path) {
        FileHandle.standardError.write(Data("key already exists, not overwriting\n".utf8))
        print(loadKey(path).publicKey.rawRepresentation.base64EncodedString())
    } else {
        let key = Curve25519.Signing.PrivateKey()
        writeNewKey(path, key)
        print(key.publicKey.rawRepresentation.base64EncodedString())
    }
case "pubkey":
    guard args.count == 2 else { fail("usage: releasesign pubkey <keyfile>") }
    print(loadKey(args[1]).publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard args.count == 5, let build = Int(args[4]), UpdateVersion.parse(args[3]) != nil else { fail("usage: releasesign sign <keyfile> <zip> <version> <build>") }
    guard let r = UpdateHash.sha256Hex(ofFile: URL(fileURLWithPath: args[2])) else { fail("cannot read \(args[2])") }
    guard let sig = UpdateSigning.sign(version: args[3], build: build, sha256: r.hex, size: r.size, key: loadKey(args[1])) else { fail("signing failed") }
    print("sha256=\(r.hex)")
    print("size=\(r.size)")
    print("signature=\(sig)")
case "verify":
    guard args.count == 6, let build = Int(args[4]), let key = UpdateSigning.publicKey(base64: args[1]) else { fail("usage: releasesign verify <pubkey> <zip> <version> <build> <signature>") }
    guard let r = UpdateHash.sha256Hex(ofFile: URL(fileURLWithPath: args[2])),
          let sig = Data(base64Encoded: args[5]),
          key.isValidSignature(sig, for: UpdateSigning.canonicalMessage(version: args[3], build: build, sha256: r.hex, size: r.size))
    else { print("INVALID"); exit(2) }
    print("OK")
default:
    fail("unknown command \(cmd)")
}
