import Foundation
import CryptoKit

// Pure auto-update logic: versions, manifest, verification, policy. No network, no UI, no files
// except `UpdateHash.sha256Hex(ofFile:)`. Shared with tools/releasesign so signer and app agree.

// MARK: - Versions

/// `1.2.3`, `1.2`, `1.2.3-beta.1`. Pre-releases sort below the release; build number breaks ties.
struct UpdateVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    let numbers: [Int]          // always 3 entries
    let prerelease: [String]    // empty for a release
    let text: String

    var description: String { text }

    static func parse(_ raw: String) -> UpdateVersion? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 64, s.allSatisfy({ $0.isASCII }) else { return nil }
        var core = s
        var pre: [String] = []
        if let dash = s.firstIndex(of: "-") {
            core = String(s[..<dash])
            let tail = String(s[s.index(after: dash)...])
            guard !tail.isEmpty else { return nil }
            pre = tail.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            for id in pre {
                guard !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
            }
        }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 9, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            nums.append(n)
        }
        while nums.count < 3 { nums.append(0) }
        return UpdateVersion(numbers: nums, prerelease: pre, text: s)
    }

    static func == (a: UpdateVersion, b: UpdateVersion) -> Bool { compare(a, b) == 0 }
    static func < (a: UpdateVersion, b: UpdateVersion) -> Bool { compare(a, b) < 0 }

    static func compare(_ a: UpdateVersion, _ b: UpdateVersion) -> Int {
        for i in 0..<3 where a.numbers[i] != b.numbers[i] { return a.numbers[i] < b.numbers[i] ? -1 : 1 }
        if a.prerelease.isEmpty && b.prerelease.isEmpty { return 0 }
        if a.prerelease.isEmpty { return 1 }
        if b.prerelease.isEmpty { return -1 }
        for i in 0..<min(a.prerelease.count, b.prerelease.count) {
            let x = a.prerelease[i], y = b.prerelease[i]
            if x == y { continue }
            let xn = Int(x), yn = Int(y)
            switch (xn, yn) {
            case let (p?, q?): return p < q ? -1 : 1
            case (_?, nil): return -1          // numeric identifiers sort below alphanumeric
            case (nil, _?): return 1
            default: return x < y ? -1 : 1
            }
        }
        if a.prerelease.count == b.prerelease.count { return 0 }
        return a.prerelease.count < b.prerelease.count ? -1 : 1
    }

    /// Orders (version, build) pairs: version first, then build.
    static func compare(_ v1: UpdateVersion, build b1: Int, _ v2: UpdateVersion, build b2: Int) -> Int {
        let c = compare(v1, v2)
        if c != 0 { return c }
        return b1 == b2 ? 0 : (b1 < b2 ? -1 : 1)
    }
}

// MARK: - Manifest

enum UpdateManifestError: Error, Equatable, CustomStringConvertible {
    case notJSON, tooLarge, notAnObject
    case missing(String)
    case wrongType(String)
    case invalid(String)
    var description: String {
        switch self {
        case .notJSON: "manifest is not valid JSON"
        case .tooLarge: "manifest is too large"
        case .notAnObject: "manifest is not a JSON object"
        case .missing(let k): "manifest is missing \(k)"
        case .wrongType(let k): "manifest field \(k) has the wrong type"
        case .invalid(let k): "manifest field \(k) is invalid"
        }
    }
}

/// latest.json. Strict: required fields must be present with the right JSON type; unknown keys are ignored.
struct UpdateManifest: Equatable, Sendable {
    var version: String
    var build: Int
    var minOS: String
    var url: URL
    var sha256: String      // lowercase hex of the zip
    var size: Int           // bytes of the zip
    var signature: String   // base64 Ed25519 over canonicalMessage
    var notes: String
    var published: String

    static let maxManifestBytes = 256 * 1024
    static let maxZipBytes = 600 * 1024 * 1024
    static let maxNotesChars = 20_000

    var parsedVersion: UpdateVersion? { UpdateVersion.parse(version) }

    /// The exact bytes that are signed: `pengu-update|<version>|<build>|<sha256>|<size>`.
    var canonicalMessage: Data { UpdateSigning.canonicalMessage(version: version, build: build, sha256: sha256, size: size) }

    /// `allowInsecureURLs` is for tests (file://). The app always passes false: the zip must be https.
    static func parse(_ data: Data, allowInsecureURLs: Bool = false) throws -> UpdateManifest {
        guard data.count <= maxManifestBytes else { throw UpdateManifestError.tooLarge }
        guard let any = try? JSONSerialization.jsonObject(with: data) else { throw UpdateManifestError.notJSON }
        guard let obj = any as? [String: Any] else { throw UpdateManifestError.notAnObject }

        func str(_ k: String, required: Bool = true) throws -> String? {
            guard let v = obj[k], !(v is NSNull) else {
                if required { throw UpdateManifestError.missing(k) }
                return nil
            }
            guard let s = v as? String, !(v is NSNumber) else { throw UpdateManifestError.wrongType(k) }
            return s
        }
        func int(_ k: String) throws -> Int {
            guard let v = obj[k], !(v is NSNull) else { throw UpdateManifestError.missing(k) }
            guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { throw UpdateManifestError.wrongType(k) }
            guard let i = Int(exactly: n.doubleValue), n.doubleValue == Double(i) else { throw UpdateManifestError.invalid(k) }
            return i
        }

        let version = try str("version")!
        guard UpdateVersion.parse(version) != nil else { throw UpdateManifestError.invalid("version") }
        let build = try int("build")
        guard build >= 0, build < 1_000_000_000 else { throw UpdateManifestError.invalid("build") }
        let minOS = try str("minOS")!
        guard UpdateVersion.parse(minOS) != nil else { throw UpdateManifestError.invalid("minOS") }
        let urlText = try str("url")!
        guard let url = URL(string: urlText), let scheme = url.scheme?.lowercased(), url.host != nil || scheme == "file" else {
            throw UpdateManifestError.invalid("url")
        }
        guard scheme == "https" || (allowInsecureURLs && scheme == "file") else { throw UpdateManifestError.invalid("url") }
        let sha = try str("sha256")!
        guard UpdateHash.isHex64(sha) else { throw UpdateManifestError.invalid("sha256") }
        let size = try int("size")
        guard size > 0, size <= maxZipBytes else { throw UpdateManifestError.invalid("size") }
        let sig = try str("signature")!
        guard let sigData = Data(base64Encoded: sig), sigData.count == 64 else { throw UpdateManifestError.invalid("signature") }
        let notes = try str("notes", required: false) ?? ""
        guard notes.count <= maxNotesChars else { throw UpdateManifestError.invalid("notes") }
        let published = try str("published", required: false) ?? ""
        guard published.count <= 64 else { throw UpdateManifestError.invalid("published") }

        return UpdateManifest(version: version, build: build, minOS: minOS, url: url, sha256: sha, size: size,
                              signature: sig, notes: notes, published: published)
    }
}

// MARK: - Hash + signature

enum UpdateHash {
    static func isHex64(_ s: String) -> Bool {
        s.utf8.count == 64 && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }
    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    /// Streams the file in 1 MB chunks. Returns (hex, byte count), or nil when unreadable.
    static func sha256Hex(ofFile url: URL) -> (hex: String, size: Int)? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        var total = 0
        while true {
            // read(upToCount:) returns nil or empty at end of file; a short read is caught by the size check.
            guard let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
            total += chunk.count
        }
        return (hasher.finalize().map { String(format: "%02x", $0) }.joined(), total)
    }
}

enum UpdateSigning {
    static func canonicalMessage(version: String, build: Int, sha256: String, size: Int) -> Data {
        Data("pengu-update|\(version)|\(build)|\(sha256)|\(size)".utf8)
    }

    static func publicKey(base64: String) -> Curve25519.Signing.PublicKey? {
        guard let d = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines)), d.count == 32 else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: d)
    }

    static func sign(version: String, build: Int, sha256: String, size: Int, key: Curve25519.Signing.PrivateKey) -> String? {
        let msg = canonicalMessage(version: version, build: build, sha256: sha256, size: size)
        return (try? key.signature(for: msg))?.base64EncodedString()
    }
}

enum UpdateVerifyError: Error, Equatable, CustomStringConvertible {
    case badPublicKey, badSignatureEncoding, signatureMismatch, sizeMismatch, hashMismatch, unreadable
    var description: String {
        switch self {
        case .badPublicKey: "the app's update key is missing or malformed"
        case .badSignatureEncoding: "the update signature is malformed"
        case .signatureMismatch: "the update signature does not match"
        case .sizeMismatch: "the downloaded file has the wrong size"
        case .hashMismatch: "the downloaded file does not match its checksum"
        case .unreadable: "the downloaded file could not be read"
        }
    }
}

enum UpdateVerifier {
    /// Step 1, before any download: the manifest's fields are signed by the maintainer.
    static func verifyManifestSignature(_ m: UpdateManifest, publicKeyBase64: String) throws {
        guard let key = UpdateSigning.publicKey(base64: publicKeyBase64) else { throw UpdateVerifyError.badPublicKey }
        guard let sig = Data(base64Encoded: m.signature), sig.count == 64 else { throw UpdateVerifyError.badSignatureEncoding }
        guard key.isValidSignature(sig, for: m.canonicalMessage) else { throw UpdateVerifyError.signatureMismatch }
    }

    /// Step 2, after the download: size and sha256 of the zip equal the (signed) manifest.
    static func verifyFile(at url: URL, against m: UpdateManifest) throws {
        guard let r = UpdateHash.sha256Hex(ofFile: url) else { throw UpdateVerifyError.unreadable }
        guard r.size == m.size else { throw UpdateVerifyError.sizeMismatch }
        guard r.hex == m.sha256 else { throw UpdateVerifyError.hashMismatch }
    }

    /// Both steps.
    static func verify(zipAt url: URL, manifest m: UpdateManifest, publicKeyBase64: String) throws {
        try verifyManifestSignature(m, publicKeyBase64: publicKeyBase64)
        try verifyFile(at: url, against: m)
    }
}

// MARK: - Decision

enum UpdateDecision: Equatable, Sendable {
    case upToDate
    case available
    case skipped                  // newer, but the user chose to skip this version
    case downgradeRefused         // manifest is older than what runs
    case needsNewerOS(String)     // minOS above this Mac
    case invalid                  // version unparseable

    /// `ignoreSkip` is true for a manual "Check for updates" (the user asked, so show it).
    static func evaluate(manifest m: UpdateManifest, currentVersion: String, currentBuild: Int,
                         osVersion: String, skippedVersion: String?, ignoreSkip: Bool = false) -> UpdateDecision {
        guard let new = UpdateVersion.parse(m.version), let cur = UpdateVersion.parse(currentVersion),
              let os = UpdateVersion.parse(osVersion), let need = UpdateVersion.parse(m.minOS) else { return .invalid }
        let c = UpdateVersion.compare(new, build: m.build, cur, build: currentBuild)
        if c < 0 { return .downgradeRefused }
        if c == 0 { return .upToDate }
        if UpdateVersion.compare(os, need) < 0 { return .needsNewerOS(m.minOS) }
        if !ignoreSkip, let s = skippedVersion, s == m.version { return .skipped }
        return .available
    }
}

// MARK: - Schedule policy

struct UpdatePolicy: Sendable {
    static let enabledKey = "pengu.pref.updateCheck"
    static let skippedKey = "pengu.update.skippedVersion"
    static let lastAttemptKey = "pengu.update.lastAttempt"
    static let lastSuccessKey = "pengu.update.lastSuccess"

    static let interval: TimeInterval = 24 * 3600      // periodic check
    static let minGap: TimeInterval = 6 * 3600         // never automatic more often than this
    static let manualDebounce: TimeInterval = 10       // a manual check can repeat after this

    enum Trigger: Sendable { case launch, periodic, manual }

    /// `lastAttempt` is the last time ANY check ran (success or not), so failures don't retry in a loop.
    static func shouldCheck(trigger: Trigger, now: Date, lastAttempt: Date?, enabled: Bool, inFlight: Bool = false) -> Bool {
        if inFlight { return false }
        let since = lastAttempt.map { now.timeIntervalSince($0) }
        switch trigger {
        case .manual:
            guard let since else { return true }
            return since < 0 || since >= manualDebounce
        case .launch:
            guard enabled else { return false }
            guard let since else { return true }
            return since < 0 || since >= minGap
        case .periodic:
            guard enabled else { return false }
            guard let since else { return true }
            return since < 0 || since >= interval
        }
    }

    /// How long the periodic loop should sleep before looking again (always at least a minute).
    static func nextWake(now: Date, lastAttempt: Date?) -> TimeInterval {
        guard let last = lastAttempt else { return 60 }
        let due = last.addingTimeInterval(interval).timeIntervalSince(now)
        return min(max(due, 60), 3600)
    }

    static func isEnabled(_ d: UserDefaults = .standard) -> Bool {
        d.object(forKey: enabledKey) == nil ? true : d.bool(forKey: enabledKey)
    }
}

// MARK: - Misc pure helpers

enum UpdateText {
    /// "Checked 3 min ago" style text for the About page.
    static func lastChecked(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "Never" }
        let s = now.timeIntervalSince(date)
        if s < 60 { return "Just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86400 { return "\(Int(s / 3600)) h ago" }
        return "\(Int(s / 86400)) d ago"
    }
}
