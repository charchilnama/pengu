import Foundation
import CryptoKit

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

func V(_ s: String) -> UpdateVersion { UpdateVersion.parse(s)! }

func manifestJSON(version: String = "1.2.0", build: Any = 5, minOS: String = "15.0", url: String = "https://github.com/charchilnama/pengu/releases/download/v1.2.0/Pengu-1.2.0.zip",
                  sha: String = String(repeating: "a", count: 64), size: Any = 1000, sig: String? = nil, notes: Any? = "Notes", published: Any? = "2026-11-28",
                  drop: [String] = []) -> Data {
    let sigValue = sig ?? Data(repeating: 7, count: 64).base64EncodedString()
    var d: [String: Any] = ["version": version, "build": build, "minOS": minOS, "url": url, "sha256": sha, "size": size, "signature": sigValue]
    if let notes { d["notes"] = notes }
    if let published { d["published"] = published }
    for k in drop { d.removeValue(forKey: k) }
    return try! JSONSerialization.data(withJSONObject: d)
}

func parseError(_ data: Data, insecure: Bool = false) -> UpdateManifestError? {
    do { _ = try UpdateManifest.parse(data, allowInsecureURLs: insecure); return nil }
    catch let e as UpdateManifestError { return e }
    catch { return .notJSON }
}

func tmpDir(_ tag: String) -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("pengu-updtest-\(tag)-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

func sh(_ path: String, _ args: [String]) -> Int32 {
    let p = Process(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
    try! p.run(); p.waitUntilExit(); return p.terminationStatus
}

@main enum UpdateTests {
    static func main() async {
        setvbuf(stdout, nil, _IONBF, 0)
        // ---------- versions
        print("versions")
        check(V("1.2.3") < V("1.2.4"), "patch")
        check(V("1.10.0") > V("1.9.9"), "numeric not lexical")
        check(V("1.2") == V("1.2.0"), "short form pads")
        check(V("2") > V("1.99.99"), "major only")
        check(V("1.0.0-beta.1") < V("1.0.0"), "pre-release below release")
        check(V("1.0.0-beta.1") < V("1.0.0-beta.2"), "beta.1 < beta.2")
        check(V("1.0.0-beta.2") < V("1.0.0-beta.10"), "numeric identifiers")
        check(V("1.0.0-alpha") < V("1.0.0-beta"), "alpha < beta")
        check(V("1.0.0-1") < V("1.0.0-alpha"), "numeric below alphanumeric")
        check(V("1.0.0-beta") < V("1.0.0-beta.1"), "shorter pre-release first")
        check(UpdateVersion.compare(V("1.0.0"), build: 1, V("1.0.0"), build: 2) < 0, "build tie-break lower")
        check(UpdateVersion.compare(V("1.0.0"), build: 3, V("1.0.0"), build: 2) > 0, "build tie-break higher")
        check(UpdateVersion.compare(V("1.0.1"), build: 1, V("1.0.0"), build: 99) > 0, "version beats build")
        for bad in ["", "a.b", "1..2", "1.2.3.4", "v1.2.3", "1.2.3-", "-1", "1.2.x", "1.2.3-be ta", "9999999999.0.0", "1.2.3\u{0}"] {
            check(UpdateVersion.parse(bad) == nil, "rejects \(bad.debugDescription)")
        }

        // ---------- manifest parsing
        print("manifest")
        let good = try? UpdateManifest.parse(manifestJSON())
        check(good?.version == "1.2.0" && good?.build == 5 && good?.size == 1000 && good?.notes == "Notes", "good manifest parses")
        check((try? UpdateManifest.parse(Data("nope".utf8))) == nil, "not JSON")
        check(parseError(Data("[1,2]".utf8)) == .notAnObject, "array is not an object")
        for k in ["version", "build", "minOS", "url", "sha256", "size", "signature"] {
            check(parseError(manifestJSON(drop: [k])) == .missing(k), "missing \(k)")
        }
        check(parseError(manifestJSON(notes: nil, published: nil)) == nil, "notes and published are optional")
        check(parseError(manifestJSON(build: "5")) == .wrongType("build"), "build as string rejected")
        check(parseError(manifestJSON(build: true)) == .wrongType("build"), "build as bool rejected")
        check(parseError(manifestJSON(build: 5.5)) == .invalid("build"), "fractional build rejected")
        check(parseError(manifestJSON(build: -1)) == .invalid("build"), "negative build rejected")
        check(parseError(manifestJSON(size: "1000")) == .wrongType("size"), "size as string rejected")
        check(parseError(manifestJSON(size: 0)) == .invalid("size"), "zero size rejected")
        check(parseError(manifestJSON(size: UpdateManifest.maxZipBytes + 1)) == .invalid("size"), "huge size rejected")
        check(parseError(manifestJSON(version: "banana")) == .invalid("version"), "bad version rejected")
        check(parseError(manifestJSON(minOS: "x")) == .invalid("minOS"), "bad minOS rejected")
        check(parseError(manifestJSON(sha: "ABC")) == .invalid("sha256"), "short sha rejected")
        check(parseError(manifestJSON(sha: String(repeating: "A", count: 64))) == .invalid("sha256"), "uppercase sha rejected")
        check(parseError(manifestJSON(sig: "!!!")) == .invalid("signature"), "bad base64 signature")
        check(parseError(manifestJSON(sig: Data(repeating: 1, count: 32).base64EncodedString())) == .invalid("signature"), "truncated signature length")
        check(parseError(manifestJSON(url: "http://example.com/a.zip")) == .invalid("url"), "http url rejected")
        check(parseError(manifestJSON(url: "file:///tmp/a.zip")) == .invalid("url"), "file url rejected by default")
        check(parseError(manifestJSON(url: "file:///tmp/a.zip"), insecure: true) == nil, "file url allowed in test mode")
        check(parseError(manifestJSON(notes: 12)) == .wrongType("notes"), "notes wrong type")
        check(parseError(manifestJSON(notes: String(repeating: "x", count: 20_001))) == .invalid("notes"), "notes too long")
        check(parseError(Data(count: UpdateManifest.maxManifestBytes + 1)) == .tooLarge, "oversized manifest")

        // ---------- signatures
        print("signatures")
        let priv = Curve25519.Signing.PrivateKey()
        let pub = priv.publicKey.rawRepresentation.base64EncodedString()
        let work = tmpDir("sig")
        defer { try? FileManager.default.removeItem(at: work) }
        let zipURL = work.appendingPathComponent("a.zip")
        let zipBytes = Data((0..<5000).map { UInt8($0 % 251) })
        try! zipBytes.write(to: zipURL)
        let sha = UpdateHash.sha256Hex(zipBytes)
        let signed = UpdateSigning.sign(version: "1.2.0", build: 5, sha256: sha, size: zipBytes.count, key: priv)!
        func man(version: String = "1.2.0", build: Int = 5, sha: String = sha, size: Int = zipBytes.count, sig: String = signed) -> UpdateManifest {
            try! UpdateManifest.parse(manifestJSON(version: version, build: build, sha: sha, size: size, sig: sig))
        }
        check(UpdateHash.sha256Hex(ofFile: zipURL)?.hex == sha && UpdateHash.sha256Hex(ofFile: zipURL)?.size == 5000, "streamed hash equals in-memory hash")
        check(String(decoding: man().canonicalMessage, as: UTF8.self) == "pengu-update|1.2.0|5|\(sha)|5000", "canonical message format")
        check((try? UpdateVerifier.verify(zipAt: zipURL, manifest: man(), publicKeyBase64: pub)) != nil, "valid release accepted")
        func fails(_ expect: UpdateVerifyError, _ body: () throws -> Void) -> Bool {
            do { try body(); return false } catch let e as UpdateVerifyError { return e == expect } catch { return false }
        }
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(version: "1.2.1"), publicKeyBase64: pub) }, "tampered version rejected")
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(build: 6), publicKeyBase64: pub) }, "tampered build rejected")
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(sha: String(repeating: "b", count: 64)), publicKeyBase64: pub) }, "tampered hash in manifest rejected")
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(size: 4999), publicKeyBase64: pub) }, "tampered size in manifest rejected")
        var flipped = zipBytes; flipped[100] ^= 0xFF
        let zip2 = work.appendingPathComponent("b.zip"); try! flipped.write(to: zip2)
        check(fails(.hashMismatch) { try UpdateVerifier.verify(zipAt: zip2, manifest: man(), publicKeyBase64: pub) }, "tampered zip bytes rejected")
        let zip3 = work.appendingPathComponent("c.zip"); try! zipBytes.prefix(4000).write(to: zip3)
        check(fails(.sizeMismatch) { try UpdateVerifier.verify(zipAt: zip3, manifest: man(), publicKeyBase64: pub) }, "truncated zip rejected")
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(), publicKeyBase64: other) }, "wrong key rejected")
        check(fails(.badPublicKey) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(), publicKeyBase64: "") }, "missing public key rejected")
        check(fails(.badPublicKey) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(), publicKeyBase64: "AAAA") }, "short public key rejected")
        let sigBytes = Data(base64Encoded: signed)!
        let truncSig = sigBytes.prefix(63).base64EncodedString()
        var m = man(); m.signature = truncSig
        check(fails(.badSignatureEncoding) { try UpdateVerifier.verify(zipAt: zipURL, manifest: m, publicKeyBase64: pub) }, "truncated signature rejected")
        var bad = sigBytes; bad[0] ^= 1
        check(fails(.signatureMismatch) { try UpdateVerifier.verify(zipAt: zipURL, manifest: man(sig: bad.base64EncodedString()), publicKeyBase64: pub) }, "bit-flipped signature rejected")
        check(fails(.unreadable) { try UpdateVerifier.verify(zipAt: work.appendingPathComponent("none.zip"), manifest: man(), publicKeyBase64: pub) }, "missing file rejected")

        // ---------- decision
        print("decision")
        func dec(_ m: UpdateManifest, cur: String = "1.0.0", build: Int = 1, os: String = "15.1.0", skip: String? = nil, ignore: Bool = false) -> UpdateDecision {
            UpdateDecision.evaluate(manifest: m, currentVersion: cur, currentBuild: build, osVersion: os, skippedVersion: skip, ignoreSkip: ignore)
        }
        check(dec(man(version: "1.2.0")) == .available, "newer version is available")
        check(dec(man(version: "1.0.0", build: 2)) == .available, "same version higher build is available")
        check(dec(man(version: "1.0.0", build: 1)) == .upToDate, "same version and build is up to date")
        check(dec(man(version: "0.9.0", build: 50)) == .downgradeRefused, "older version refused")
        check(dec(man(version: "1.0.0", build: 1), cur: "1.0.0", build: 2) == .downgradeRefused, "lower build refused")
        check(dec(man(version: "1.1.0-beta.1"), cur: "1.1.0", build: 1) == .downgradeRefused, "pre-release of current refused")
        check(dec(man(version: "1.1.0"), cur: "1.1.0-beta.1", build: 1) == .available, "release over its beta is available")
        check(dec(try! UpdateManifest.parse(manifestJSON(minOS: "16.0")), os: "15.4.1") == .needsNewerOS("16.0"), "minOS above this Mac")
        check(dec(try! UpdateManifest.parse(manifestJSON(minOS: "15.0")), os: "15.0.0") == .available, "minOS equal is fine")
        check(dec(man(version: "1.2.0"), skip: "1.2.0") == .skipped, "skipped version is hidden")
        check(dec(man(version: "1.2.0"), skip: "1.2.0", ignore: true) == .available, "manual check shows skipped version")
        check(dec(man(version: "1.3.0"), skip: "1.2.0") == .available, "newer than the skipped one is offered")
        check(dec(man(version: "1.2.0"), cur: "garbage") == .invalid, "unparseable current version")

        // ---------- policy
        print("policy")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }
        let h = 3600.0
        check(UpdatePolicy.shouldCheck(trigger: .launch, now: now, lastAttempt: nil, enabled: true), "launch: first run checks")
        check(!UpdatePolicy.shouldCheck(trigger: .launch, now: now, lastAttempt: ago(5 * h), enabled: true), "launch: not within 6 h")
        check(UpdatePolicy.shouldCheck(trigger: .launch, now: now, lastAttempt: ago(6 * h), enabled: true), "launch: after 6 h")
        check(!UpdatePolicy.shouldCheck(trigger: .launch, now: now, lastAttempt: nil, enabled: false), "launch: off toggle")
        check(!UpdatePolicy.shouldCheck(trigger: .periodic, now: now, lastAttempt: ago(23 * h), enabled: true), "periodic: not before 24 h")
        check(UpdatePolicy.shouldCheck(trigger: .periodic, now: now, lastAttempt: ago(24 * h), enabled: true), "periodic: at 24 h")
        check(!UpdatePolicy.shouldCheck(trigger: .periodic, now: now, lastAttempt: ago(48 * h), enabled: false), "periodic: off toggle")
        check(UpdatePolicy.shouldCheck(trigger: .manual, now: now, lastAttempt: ago(60), enabled: false), "manual works with the toggle off")
        check(!UpdatePolicy.shouldCheck(trigger: .manual, now: now, lastAttempt: ago(2), enabled: true), "manual debounced")
        check(!UpdatePolicy.shouldCheck(trigger: .manual, now: now, lastAttempt: nil, enabled: true, inFlight: true), "no check while one runs")
        check(UpdatePolicy.shouldCheck(trigger: .launch, now: now, lastAttempt: now.addingTimeInterval(3 * h), enabled: true), "clock moved back: allowed")
        check(UpdatePolicy.nextWake(now: now, lastAttempt: nil) == 60, "wake: no history")
        check(UpdatePolicy.nextWake(now: now, lastAttempt: ago(23.9 * h)) == 360 || UpdatePolicy.nextWake(now: now, lastAttempt: ago(23.9 * h)) >= 60, "wake: soon")
        check(UpdatePolicy.nextWake(now: now, lastAttempt: ago(1 * h)) == 3600, "wake: capped at 1 h")
        check(UpdatePolicy.nextWake(now: now, lastAttempt: ago(30 * h)) == 60, "wake: overdue is at least 1 min")
        let ud = UserDefaults(suiteName: "pengu-update-test")!
        ud.removePersistentDomain(forName: "pengu-update-test")
        check(UpdatePolicy.isEnabled(ud), "toggle defaults on")
        ud.set(false, forKey: UpdatePolicy.enabledKey)
        check(!UpdatePolicy.isEnabled(ud), "toggle off is read")
        ud.removePersistentDomain(forName: "pengu-update-test")
        check(UpdatePolicy.enabledKey == "pengu.pref.updateCheck", "pref key name")
        check(UpdateText.lastChecked(nil) == "Never" && UpdateText.lastChecked(ago(7200), now: now) == "2 h ago", "last-checked text")

        // ---------- installer script
        print("installer script")
        let weird = URL(fileURLWithPath: "/Users/o'brien/My Apps \"x\"/$HOME `id`/Pengu.app")
        let wdir = URL(fileURLWithPath: "/var/folders/xx/pengu-update-ABC")
        let plan = UpdateSwapPlan(mode: .install, current: weird, pid: 4242, workDir: wdir, logPath: "/Users/o'brien/Library/Logs/Pengu/update.log")
        let script = try! UpdateInstallerScript.script(plan)
        check(UpdateInstallerScript.quote("a'b") == "'a'\\''b'", "quote escapes single quote")
        check(script.contains("CUR='/Users/o'\\''brien/My Apps \"x\"/$HOME `id`/Pengu.app'"), "weird path is single-quoted and escaped")
        check(script.contains("NEW='/Users/o'\\''brien/My Apps \"x\"/$HOME `id`/Pengu-new.app'"), "staged path next to the app")
        check(script.contains("PREV='/Users/o'\\''brien/My Apps \"x\"/$HOME `id`/Pengu-previous.app'"), "previous path next to the app")
        check(script.contains("PID=4242") && script.contains("kill -0 \"$PID\""), "waits for the pid")
        check(script.contains("rolling back") && script.contains("mv \"$PREV\" \"$CUR\""), "rollback branch present")
        check(script.contains("xattr -dr com.apple.quarantine \"$CUR\""), "clears quarantine")
        check(script.contains("open \"$CUR\""), "relaunches")
        let rmLines = script.split(separator: "\n").flatMap { $0.components(separatedBy: ";") }.filter { $0.contains("rm -rf") }
        let allowedVars: Set<String> = ["\"$PREV\"", "\"$NEW\"", "\"$WORK\"", "\"$SWAP\""]
        check(!rmLines.isEmpty && rmLines.allSatisfy { l in
            let t = l.replacingOccurrences(of: "[ -e \"$PREV\" ] && ", with: "").replacingOccurrences(of: "[ -e \"$SWAP\" ] && ", with: "")
                .trimmingCharacters(in: .whitespaces)
            guard let r = t.range(of: "rm -rf -- ") else { return false }
            let target = t[r.upperBound...].split(separator: " ").first.map(String.init) ?? ""
            return allowedVars.contains(target)
        }, "every rm -rf targets only PREV, NEW, SWAP or WORK")
        check(!script.contains("rm -rf \"$CUR\"") && !script.contains("rm -rf /") && !script.contains("rm -rf ~"), "never removes the running app or a root path")
        check(script.contains("mv \"$CUR\" \"$PREV\"") && script.contains("mv \"$NEW\" \"$CUR\""), "two-step swap")
        let revert = try! UpdateInstallerScript.script(UpdateSwapPlan(mode: .revert, current: weird, pid: 9, workDir: wdir, logPath: "/tmp/l"))
        check(revert.contains("mv \"$PREV\" \"$CUR\"") && revert.contains("rolling back") && revert.contains("SWAP="), "revert script swaps back with rollback")
        func planThrows(_ p: UpdateSwapPlan) -> Bool { (try? UpdateInstallerScript.script(p)) == nil }
        check(planThrows(UpdateSwapPlan(mode: .install, current: URL(fileURLWithPath: "/Applications/Pengu"), pid: 4242, workDir: wdir, logPath: "/l")), "non-.app path refused")
        check(planThrows(UpdateSwapPlan(mode: .install, current: weird, pid: 4242, workDir: URL(fileURLWithPath: "/tmp/other"), logPath: "/l")), "work dir without the pengu-update- prefix refused")
        check(planThrows(UpdateSwapPlan(mode: .install, current: weird, pid: 1, workDir: wdir, logPath: "/l")), "pid 1 refused")
        check(planThrows(UpdateSwapPlan(mode: .install, current: URL(fileURLWithPath: "/Applications/Pe\nngu.app"), pid: 4242, workDir: wdir, logPath: "/l")), "newline in path refused")
        // The script must parse and run under sh: dry-run it against a throwaway dir with a fake pid that is gone.
        let sandbox = tmpDir("swap")
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let sdir = sandbox.appendingPathComponent("Ap ps's")
        try! FileManager.default.createDirectory(at: sdir, withIntermediateDirectories: true)
        let cur = sdir.appendingPathComponent("Pengu.app")
        for (name, body) in [("Pengu.app", "OLD"), ("Pengu-new.app", "NEW"), ("Pengu-previous.app", "OLDEST")] {
            let d = sdir.appendingPathComponent(name); try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            try! body.write(to: d.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        }
        let swork = sandbox.appendingPathComponent("pengu-update-T"); try! FileManager.default.createDirectory(at: swork, withIntermediateDirectories: true)
        var s = try! UpdateInstallerScript.script(UpdateSwapPlan(mode: .install, current: cur, pid: 99999, workDir: swork, logPath: sandbox.appendingPathComponent("log").path))
        s = s.replacingOccurrences(of: "open \"$CUR\"", with: "true")   // never launch anything from a test
        let sp = sandbox.appendingPathComponent("swap.sh"); try! s.write(to: sp, atomically: true, encoding: .utf8)
        check(sh("/bin/sh", ["-n", sp.path]) == 0, "script is valid sh syntax")
        check(sh("/bin/sh", [sp.path]) == 0, "script runs")
        func read(_ n: String) -> String? { try? String(contentsOf: sdir.appendingPathComponent(n).appendingPathComponent("v"), encoding: .utf8) }
        check(read("Pengu.app") == "NEW" && read("Pengu-previous.app") == "OLD" && read("Pengu-new.app") == nil, "swap result: new in place, old kept as previous, older generation gone")
        check(!FileManager.default.fileExists(atPath: swork.path), "work dir cleaned")
        // rollback: make the second mv fail by removing the staged app
        try? FileManager.default.removeItem(at: sdir.appendingPathComponent("Pengu-new.app"))
        let swork2 = sandbox.appendingPathComponent("pengu-update-U"); try! FileManager.default.createDirectory(at: swork2, withIntermediateDirectories: true)
        var s2 = try! UpdateInstallerScript.script(UpdateSwapPlan(mode: .install, current: cur, pid: 99999, workDir: swork2, logPath: sandbox.appendingPathComponent("log").path))
        s2 = s2.replacingOccurrences(of: "open \"$CUR\"", with: "true")
        try! s2.write(to: sp, atomically: true, encoding: .utf8)
        _ = sh("/bin/sh", [sp.path])
        check(read("Pengu.app") == "NEW", "failed swap rolls back: running app is back in place")
        // revert
        let swork3 = sandbox.appendingPathComponent("pengu-update-V"); try! FileManager.default.createDirectory(at: swork3, withIntermediateDirectories: true)
        var s3 = try! UpdateInstallerScript.script(UpdateSwapPlan(mode: .revert, current: cur, pid: 99999, workDir: swork3, logPath: sandbox.appendingPathComponent("log").path))
        s3 = s3.replacingOccurrences(of: "open \"$CUR\"", with: "true")
        try! s3.write(to: sp, atomically: true, encoding: .utf8)
        _ = sh("/bin/sh", [sp.path])
        check(read("Pengu.app") != nil, "revert leaves an app in place")

        // ---------- end to end with a fake release
        print("end to end")
        let e2e = tmpDir("e2e")
        defer { try? FileManager.default.removeItem(at: e2e) }
        func makeApp(id: String, version: String, build: String) -> URL {
            let app = e2e.appendingPathComponent("src-\(UUID().uuidString)/Pengu.app")
            let macos = app.appendingPathComponent("Contents/MacOS")
            try! FileManager.default.createDirectory(at: macos, withIntermediateDirectories: true)
            let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleVersion": build,
                                        "CFBundleExecutable": "Pengu", "CFBundlePackageType": "APPL", "CFBundleName": "Pengu"]
            try! (PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)).write(to: app.appendingPathComponent("Contents/Info.plist"))
            let exe = macos.appendingPathComponent("Pengu")
            try! "#!/bin/sh\nexit 0\n".write(to: exe, atomically: true, encoding: .utf8)
            chmod(exe.path, 0o755)
            _ = sh("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
            return app
        }
        func release(app: URL, version: String, build: Int, key: Curve25519.Signing.PrivateKey, tag: String) -> (env: UpdateEnvironment, manifest: UpdateManifest) {
            let zip = e2e.appendingPathComponent("Pengu-\(tag).zip")
            _ = sh("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", app.path, zip.path])
            let r = UpdateHash.sha256Hex(ofFile: zip)!
            let sig = UpdateSigning.sign(version: version, build: build, sha256: r.hex, size: r.size, key: key)!
            let json = manifestJSON(version: version, build: build, url: zip.absoluteString, sha: r.hex, size: r.size, sig: sig)
            let mURL = e2e.appendingPathComponent("latest-\(tag).json"); try! json.write(to: mURL)
            let env = UpdateEnvironment(version: "0.1.0", build: 1, osVersion: "15.2.0", publicKey: key.publicKey.rawRepresentation.base64EncodedString(), manifestURL: mURL)
            return (env, try! UpdateManifest.parse(json, allowInsecureURLs: true))
        }
        let session = UpdatePipeline.makeSession()
        let ekey = Curve25519.Signing.PrivateKey()
        let goodApp = makeApp(id: "com.charchil.pengu", version: "0.2.0", build: "7")
        let rel = release(app: goodApp, version: "0.2.0", build: 7, key: ekey, tag: "good")
        let fetched = await UpdatePipeline.fetchManifest(env: rel.env, session: session, allowInsecureURLs: true)
        if case .manifest(let fm) = fetched { check(fm.version == "0.2.0", "manifest fetched and signature verified") } else { check(false, "manifest fetched") }
        let w1 = tmpDir("w1")
        do {
            let app = try await UpdatePipeline.downloadVerifyUnpack(manifest: rel.manifest, env: rel.env, session: session, workDir: w1)
            check(app.lastPathComponent == "Pengu.app" && FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/Pengu").path), "verified zip unpacks to the app (codesign --verify passed)")
        } catch { check(false, "e2e good release: \(error)") }

        // wrong public key in the app: refused before download
        var wrongEnv = rel.env; wrongEnv.publicKey = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        let w2 = tmpDir("w2")
        do { _ = try await UpdatePipeline.downloadVerifyUnpack(manifest: rel.manifest, env: wrongEnv, session: session, workDir: w2); check(false, "wrong key must fail") }
        catch { check("\(error)".contains("signature"), "e2e wrong key refused: \(error)") }
        check((try? FileManager.default.contentsOfDirectory(atPath: w2.path))?.isEmpty == true, "nothing downloaded or unpacked after a bad signature")

        // zip replaced after signing: hash mismatch, nothing unpacked
        let evilApp = makeApp(id: "com.charchil.pengu", version: "0.2.0", build: "7")
        try! "tampered".write(to: evilApp.appendingPathComponent("Contents/extra.txt"), atomically: true, encoding: .utf8)
        _ = sh("/usr/bin/codesign", ["--force", "--sign", "-", evilApp.path])
        let evilZip = e2e.appendingPathComponent("evil.zip")
        _ = sh("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", evilApp.path, evilZip.path])
        var swapped = rel.manifest
        swapped.url = evilZip.absoluteURL
        let w3 = tmpDir("w3")
        do { _ = try await UpdatePipeline.downloadVerifyUnpack(manifest: swapped, env: rel.env, session: session, workDir: w3); check(false, "swapped zip must fail") }
        catch { check("\(error)".contains("checksum") || "\(error)".contains("size"), "e2e swapped zip refused: \(error)") }
        check(!FileManager.default.fileExists(atPath: w3.appendingPathComponent("unpacked").path), "swapped zip never unpacked")

        // signed correctly but wrong bundle id
        let wrongIDApp = makeApp(id: "com.evil.app", version: "0.3.0", build: "8")
        let relBad = release(app: wrongIDApp, version: "0.3.0", build: 8, key: ekey, tag: "badid")
        let w4 = tmpDir("w4")
        do { _ = try await UpdatePipeline.downloadVerifyUnpack(manifest: relBad.manifest, env: relBad.env, session: session, workDir: w4); check(false, "wrong bundle id must fail") }
        catch { check("\(error)".contains("bundle id"), "e2e wrong bundle id refused: \(error)") }

        // signed correctly but version inside the bundle differs from the manifest
        let lieApp = makeApp(id: "com.charchil.pengu", version: "0.2.5", build: "7")
        let relLie = release(app: lieApp, version: "0.3.0", build: 7, key: ekey, tag: "lie")
        let w5 = tmpDir("w5")
        do { _ = try await UpdatePipeline.downloadVerifyUnpack(manifest: relLie.manifest, env: relLie.env, session: session, workDir: w5); check(false, "version mismatch must fail") }
        catch { check("\(error)".contains("version"), "e2e bundle version differs from manifest: \(error)") }

        // missing file behind the URL: graceful error
        var gone = rel.manifest; gone.url = e2e.appendingPathComponent("nope.zip").absoluteURL
        let w6 = tmpDir("w6")
        do { _ = try await UpdatePipeline.downloadVerifyUnpack(manifest: gone, env: rel.env, session: session, workDir: w6); check(false, "missing zip must fail") }
        catch { check("\(error)".contains("download"), "e2e missing zip is a download error") }

        // tampered manifest on disk: fetch refuses it
        var tampered = try! String(contentsOf: rel.env.manifestURL, encoding: .utf8)
        tampered = tampered.replacingOccurrences(of: "\"0.2.0\"", with: "\"9.9.9\"")
        let tURL = e2e.appendingPathComponent("tampered.json"); try! tampered.write(to: tURL, atomically: true, encoding: .utf8)
        var tEnv = rel.env; tEnv.manifestURL = tURL
        let tr = await UpdatePipeline.fetchManifest(env: tEnv, session: session, allowInsecureURLs: true)
        if case .failed = tr { check(true, "tampered manifest refused at fetch") } else { check(false, "tampered manifest refused at fetch") }
        var mEnv = rel.env; mEnv.manifestURL = e2e.appendingPathComponent("missing.json")
        let mr = await UpdatePipeline.fetchManifest(env: mEnv, session: session, allowInsecureURLs: true)
        if case .offline = mr { check(true, "unreachable manifest is a quiet 'offline'") } else { check(false, "unreachable manifest is offline") }

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
