import Foundation
import CryptoKit

// Golden vectors: sounds (synthesis + mapping + gate) and the updater (versions, manifest, signature, decision, policy).

func exportSounds() -> J {
    var synth: [J] = []
    for id in SoundID.allCases {
        let s = SoundSynth.samples(for: id)
        var peak: Float = 0, sumAbs = 0.0, sumSq = 0.0
        for v in s { peak = max(peak, abs(v)); sumAbs += Double(abs(v)); sumSq += Double(v) * Double(v) }
        let every = 64
        var dec: [Double] = []
        var i = 0
        while i < s.count { dec.append(Double(s[i])); i += every }
        // first non-silent sample index (|v| > 1e-4) and last
        let first = s.firstIndex { abs($0) > 1e-4 } ?? -1
        let last = s.lastIndex { abs($0) > 1e-4 } ?? -1
        synth.append(.obj([("id", .str(id.rawValue)), ("count", .int(s.count)), ("durationSeconds", .num(Double(s.count) / SoundSynth.sampleRate)),
                           ("peak", .num(Double(peak))), ("meanAbs", .num(sumAbs / Double(max(1, s.count)))),
                           ("rms", .num((sumSq / Double(max(1, s.count))).squareRoot())),
                           ("firstAudibleIndex", .int(first)), ("lastAudibleIndex", .int(last)),
                           ("decimationStep", .int(every)), ("decimatedSamples", .nums(dec))]))
    }
    let cues: [(String, SoundCue)] = [
        ("poke", .poke), ("thrown_0", .thrown(speed: 0)), ("thrown_1200", .thrown(speed: 1200)), ("thrown_5000", .thrown(speed: 5000)),
        ("landed_100", .landed(speed: 100)), ("landed_150", .landed(speed: 150)), ("landed_900", .landed(speed: 900)),
        ("bounced_100", .bounced(speed: 100)), ("bounced_120", .bounced(speed: 120)), ("bounced_2000", .bounced(speed: 2000)),
        ("wallHit", .wallHit), ("ceilingHit", .ceilingHit), ("agentNeedsYou", .agentNeedsYou), ("agentFinished", .agentFinished),
        ("agentError", .agentError), ("footstep", .footstep), ("clip_love", .clip("love")), ("clip_celebrate", .clip("celebrate")),
        ("clip_surprised", .clip("surprised")), ("clip_dance", .clip("dance")),
    ]
    let map: [J] = cues.map { (n, c) in
        let r = SoundMap.sound(for: c)
        return .obj([("cue", .str(n)), ("sound", r.map { .str($0.id.rawValue) } ?? .null), ("gain", r.map { .num($0.gain) } ?? .null)])
    }
    // Gate script: each step (time, sound, gain, prefs variant, env variant) -> decision
    func decJ(_ d: SoundDecision) -> J {
        switch d { case .play(let g): return .obj([("play", .bool(true)), ("gain", .num(g))]); case .skip(let r): return .obj([("play", .bool(false)), ("reason", .str(String(describing: r)))]) }
    }
    var gate = SoundGate()
    var steps: [J] = []
    var prefs = SoundPrefs()
    var env = SoundEnv()
    func step(_ t: Double, _ id: SoundID, _ g: Double, _ note: String) {
        let d = gate.request(id, gain: g, now: t, prefs: prefs, env: env)
        steps.append(.obj([("t", .num(t)), ("sound", .str(id.rawValue)), ("gain", .num(g)), ("note", .str(note)),
                           ("prefs", .obj([("enabled", .bool(prefs.enabled)), ("volume", .num(prefs.volume)), ("agent", .bool(prefs.agent)), ("pet", .bool(prefs.pet)),
                                           ("effects", .bool(prefs.effects)), ("steps", .bool(prefs.steps)), ("quietEnabled", .bool(prefs.quiet.enabled))])),
                           ("env", .obj([("macMuted", .bool(env.macMuted)), ("sleeping", .bool(env.sleeping)), ("musicPlaying", .bool(env.musicPlaying)), ("minuteOfDay", .int(env.minuteOfDay))])),
                           ("decision", decJ(d))]))
    }
    step(0, .chirp, 1, "first play"); step(0.5, .chirp, 1, "cooldown 1.2"); step(1.3, .chirp, 1, "after cooldown")
    step(2, .pop, 1, "pop"); step(2.5, .chime, 1, "chime suppressed after pop (2.5 s)"); step(4.6, .chime, 1, "chime allowed")
    step(10, .blip, 1, "blip"); step(10.5, .attention, 1, "attention suppressed after blip (2 s)"); step(12.5, .attention, 1, "attention ok")
    step(13, .blip, 1, "blip suppressed after attention (1.5 s)"); step(20, .step, 1, "step off by default")
    prefs.steps = true; step(21, .step, 1, "steps on"); step(21.1, .step, 1, "step cooldown 0.18"); step(21.3, .step, 1, "step ok")
    prefs.pet = false; step(30, .chirp, 1, "pet category off"); prefs.pet = true
    prefs.volume = 0.0005; step(31, .chirp, 1, "volume ~0"); prefs.volume = 0.35
    env.macMuted = true; step(32, .whoosh, 1, "mac muted"); env.macMuted = false
    env.sleeping = true; step(33, .whoosh, 1, "sleeping"); env.sleeping = false
    env.musicPlaying = true; step(34, .whoosh, 1, "music playing"); env.musicPlaying = false
    prefs.quiet = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
    env.minuteOfDay = 23 * 60; step(35, .whoosh, 1, "quiet hours wrap 23:00"); env.minuteOfDay = 6 * 60 + 59; step(36, .whoosh, 1, "quiet hours 06:59")
    env.minuteOfDay = 7 * 60; step(37, .whoosh, 1, "quiet hours end 07:00"); env.minuteOfDay = 12 * 60
    prefs.quiet.enabled = false
    prefs.enabled = false; step(40, .thud, 1, "master off"); prefs.enabled = true
    prefs.volume = 1; step(41, .thud, 1, "full volume gain clamp"); step(42, .thud, 5, "gain 5 clamps to 1")
    var quiet: [J] = []
    let q = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
    let q2 = QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 17 * 60)
    let q3 = QuietHours(enabled: true, startMinute: 600, endMinute: 600)
    for (name, h) in [("wrap", q), ("day", q2), ("equal", q3), ("disabled", QuietHours())] {
        quiet.append(.obj([("name", .str(name)), ("startMinute", .int(h.startMinute)), ("endMinute", .int(h.endMinute)), ("enabled", .bool(h.enabled)),
                           ("minutes", .ints([0, 60, 419, 420, 539, 540, 600, 1019, 1020, 1319, 1320, 1439])),
                           ("contains", .ints([0, 60, 419, 420, 539, 540, 600, 1019, 1020, 1319, 1320, 1439].map { h.contains(minuteOfDay: $0) ? 1 : 0 }))]))
    }
    var stepDet = StepDetector()
    var stepSeq: [J] = []
    for (ph, walking) in [(0.2, true), (0.9, true), (1.1, true), (1.5, true), (2.0, true), (2.4, false), (3.2, true), (3.9, true), (4.0, true), (-0.5, true), (-0.1, true)] {
        stepSeq.append(.arr([.num(ph), .bool(walking), .bool(stepDet.update(phase: ph, walking: walking))]))
    }
    var warm = SoundWarmPolicy()
    var wr: [J] = []
    let inputs = WarmInputs()
    warm.noteActivity(now: 100)
    for t in [100.0, 150, 189.9, 190, 400] { wr.append(.obj([("now", .num(t)), ("shouldRun", .bool(warm.shouldRun(now: t, inputs)))])) }
    warm.force(now: 500)
    for t in [501.0, 503.9, 504.0] { var i2 = inputs; i2.soundsOn = false; wr.append(.obj([("now", .num(t)), ("soundsOn", .bool(false)), ("shouldRun", .bool(warm.shouldRun(now: t, i2)))])) }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("synthPeak", .str("abs 1e-3")), ("synthMeanAbsRms", .str("rel 1e-3")), ("decimatedSamples", .str("abs 2e-3 (Float vs C# float/double sin differences accumulate in the filters); NOT a bit-exact test: also check count exactly, peak <= peakLevel, no NaN, firstAudibleIndex/lastAudibleIndex within 8 samples")), ("mapAndGate", .str("gain abs 1e-9, everything else exact"))])),
        ("synth", .arr(synth)),
        ("soundMap", .arr(map)),
        ("gateScript", .str("One SoundGate instance across all steps in order; defaults SoundPrefs() and SoundEnv() except as shown in each step.")),
        ("gateSteps", .arr(steps)),
        ("quietHours", .arr(quiet)),
        ("stepDetector", .obj([("columns", .strs(["phase", "walking", "stepLanded"])), ("rows", .arr(stepSeq))])),
        ("warmPolicy", .obj([("note", .str("noteActivity(100); force(500); WarmInputs() defaults")), ("rows", .arr(wr))])),
    ])
}

// MARK: - Updater

/// TEST ONLY key: derived from a public constant seed. It is not the release key and signs nothing but these vectors.
let testOnlySeed = Data((0..<32).map { UInt8(0xA0 &+ $0) })

func exportUpdate() -> J {
    let key = try! Curve25519.Signing.PrivateKey(rawRepresentation: testOnlySeed)
    let pubB64 = key.publicKey.rawRepresentation.base64EncodedString()
    let otherSeed = Data((0..<32).map { UInt8(0x10 &+ $0) })
    let otherPub = try! Curve25519.Signing.PrivateKey(rawRepresentation: otherSeed).publicKey.rawRepresentation.base64EncodedString()

    // versions
    let raws = ["1", "1.2", "1.2.3", "01.002.0003", "1.2.3-beta.1", "1.2.3-beta.2", "1.2.3-beta.10", "1.2.3-alpha", "1.2.3-1", "1.2.3-rc.1.5", "1.2.3-rc.1",
                "0.1.0", "0.1.1", "10.0.0", "2.0", " 1.2.3 ", "", "1.2.3.4", "1..2", "a.b.c", "1.2.x", "1.2.3-", "1.2.3-b$d", "1.2.3-beta..1", "-1.0.0",
                "1234567890", "123456789", "1.2.3-é", String(repeating: "1", count: 65), "1.0.0-0", "1.0.0-0.0"]
    let parsed: [J] = raws.map { r in
        if let v = UpdateVersion.parse(r) { return .obj([("input", .str(r)), ("valid", .bool(true)), ("numbers", .ints(v.numbers)), ("prerelease", .strs(v.prerelease)), ("text", .str(v.text))]) }
        return .obj([("input", .str(r)), ("valid", .bool(false))])
    }
    let valid = raws.compactMap { r in UpdateVersion.parse(r).map { (r, $0) } }
    var cmp: [J] = []
    for (ra, a) in valid { for (rb, b) in valid {
        cmp.append(.arr([.str(ra), .str(rb), .int(UpdateVersion.compare(a, b))]))
    } }
    let pairs: [(String, Int, String, Int)] = [("1.0.0", 5, "1.0.0", 5), ("1.0.0", 5, "1.0.0", 6), ("1.0.1", 1, "1.0.0", 99), ("1.0.0-beta", 9, "1.0.0", 1), ("2.0", 1, "2.0.0", 1)]
    let cmpBuild: [J] = pairs.map { p in
        .arr([.str(p.0), .int(p.1), .str(p.2), .int(p.3), .int(UpdateVersion.compare(UpdateVersion.parse(p.0)!, build: p.1, UpdateVersion.parse(p.2)!, build: p.3))])
    }

    // manifest + signature vectors
    let zipBytes = Data("pengu test zip payload (not a real zip)".utf8)
    let sha = UpdateHash.sha256Hex(zipBytes)
    let size = zipBytes.count
    // CryptoKit's Ed25519 signatures are randomised (two signings of the same message differ), so a signature made
    // on the fly would make the output non-reproducible. This one was made once with the TEST ONLY key over
    // "pengu-update|1.2.3|7|<sha of the payload below>|39" and is pinned; it is verified below, so a change of the
    // payload, the key or the canonical message format aborts the export instead of silently shipping a bad vector.
    let good = "eybZD3zyeTWgwp2Vhrv+x5PI87HnnQrTPtc3sh7ustgDVC+m7NypteBPUJR/UJK8p+j5iBfep08FjA3dtqLmDw=="
    do {
        let probe = try UpdateManifest.parse(Data("{\"version\":\"1.2.3\",\"build\":7,\"minOS\":\"13.0\",\"url\":\"https://example.invalid/a.zip\",\"sha256\":\"\(sha)\",\"size\":\(size),\"signature\":\"\(good)\"}".utf8))
        try UpdateVerifier.verifyManifestSignature(probe, publicKeyBase64: pubB64)
    } catch { fail("pinned test signature no longer verifies (\(error)); re-sign once with the TEST ONLY key and update ExportMisc.swift") }
    func manifest(version: String = "1.2.3", build: String = "7", minOS: String = "13.0", url: String = "https://example.invalid/Pengu-1.2.3.zip",
                  sha: String = sha, size: String = "\(size)", sig: String = good, notes: String? = "Test notes", published: String? = "2026-11-29") -> String {
        var f = ["\"version\": \(JSONWriter.escape(version))", "\"build\": \(build)", "\"minOS\": \(JSONWriter.escape(minOS))", "\"url\": \(JSONWriter.escape(url))",
                 "\"sha256\": \(JSONWriter.escape(sha))", "\"size\": \(size)", "\"signature\": \(JSONWriter.escape(sig))"]
        if let notes { f.append("\"notes\": \(JSONWriter.escape(notes))") }
        if let published { f.append("\"published\": \(JSONWriter.escape(published))") }
        return "{" + f.joined(separator: ", ") + "}"
    }
    let badSigB64 = Data(repeating: 0, count: 64).base64EncodedString()
    let texts: [(String, String)] = [
        ("valid", manifest()),
        ("valid_without_optional_fields", manifest(notes: nil, published: nil)),
        ("valid_unknown_key_ignored", String(manifest().dropLast()) + ", \"extra\": 1}"),
        ("tampered_version_signature_mismatch", manifest(version: "1.2.4")),
        ("tampered_build_signature_mismatch", manifest(build: "8")),
        ("tampered_size_signature_mismatch", manifest(size: "\(size + 1)")),
        ("tampered_sha_signature_mismatch", manifest(sha: String(repeating: "a", count: 64))),
        ("zero_signature", manifest(sig: badSigB64)),
        ("signature_wrong_length", manifest(sig: Data(repeating: 1, count: 63).base64EncodedString())),
        ("signature_not_base64", manifest(sig: "***not-base64***")),
        ("http_url", manifest(url: "http://example.invalid/Pengu.zip")),
        ("file_url", manifest(url: "file:///tmp/Pengu.zip")),
        ("no_host_url", manifest(url: "https://")),
        ("sha_uppercase", manifest(sha: String(repeating: "A", count: 64))),
        ("sha_short", manifest(sha: "abc")),
        ("size_zero", manifest(size: "0")),
        ("size_too_big", manifest(size: "\(UpdateManifest.maxZipBytes + 1)")),
        ("size_fractional", manifest(size: "12.5")),
        ("size_string", manifest(size: "\"12\"")),
        ("build_negative", manifest(build: "-1")),
        ("build_huge", manifest(build: "1000000000")),
        ("build_bool", manifest(build: "true")),
        ("version_invalid", manifest(version: "x.y")),
        ("minOS_invalid", manifest(minOS: "latest")),
        ("notes_too_long", manifest(notes: String(repeating: "n", count: UpdateManifest.maxNotesChars + 1))),
        ("published_too_long", manifest(published: String(repeating: "p", count: 65))),
        ("missing_signature", "{\"version\":\"1.2.3\",\"build\":7,\"minOS\":\"13.0\",\"url\":\"https://example.invalid/a.zip\",\"sha256\":\"\(sha)\",\"size\":\(size)}"),
        ("not_json", "this is not json"),
        ("array_not_object", "[1,2,3]"),
        ("version_number_not_string", "{\"version\":1.2,\"build\":7,\"minOS\":\"13.0\",\"url\":\"https://example.invalid/a.zip\",\"sha256\":\"\(sha)\",\"size\":\(size),\"signature\":\"\(good)\"}"),
    ]
    var man: [J] = []
    for (name, text) in texts {
        var o: [(String, J)] = [("name", .str(name)), ("text", .str(text))]
        do {
            let m = try UpdateManifest.parse(Data(text.utf8))
            o.append(("parse", .str("ok")))
            o.append(("canonicalMessage", .str(String(decoding: m.canonicalMessage, as: UTF8.self))))
            for (label, pk) in [("verifySignatureTestKey", pubB64), ("verifySignatureOtherKey", otherPub), ("verifySignatureBadKey", "AAAA")] {
                do { try UpdateVerifier.verifyManifestSignature(m, publicKeyBase64: pk); o.append((label, .str("ok"))) }
                catch { o.append((label, .str(String(describing: error)))) }
            }
        } catch { o.append(("parse", .str(String(describing: error)))) }
        man.append(.obj(o))
    }
    // oversized manifest
    let big = Data(repeating: 0x20, count: UpdateManifest.maxManifestBytes + 1)
    var bigRes = "ok"
    do { _ = try UpdateManifest.parse(big) } catch { bigRes = String(describing: error) }
    // file verification
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("specexport-\(getpid())-zip")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try! zipBytes.write(to: tmp)
    let m0 = try! UpdateManifest.parse(Data(manifest().utf8))
    func fv(_ name: String, _ m: UpdateManifest) -> J {
        var r = "ok"
        do { try UpdateVerifier.verifyFile(at: tmp, against: m) } catch { r = String(describing: error) }
        return .obj([("name", .str(name)), ("result", .str(r))])
    }
    var mSize = m0; mSize.size += 1
    var mHash = m0; mHash.sha256 = String(repeating: "0", count: 64)
    let fileCases: [J] = [fv("match", m0), fv("size_mismatch", mSize), fv("hash_mismatch", mHash)]

    // decisions
    func man2(_ v: String, _ b: Int, _ os: String = "13.0") -> UpdateManifest {
        try! UpdateManifest.parse(Data(manifest(version: v, build: String(b), minOS: os, sig: badSigB64).utf8))
    }
    var dec: [J] = []
    let dcases: [(String, Int, String, Int, String, String?, Bool)] = [
        ("1.0.1", 2, "1.0.0", 1, "14.0", nil, false), ("1.0.0", 1, "1.0.0", 1, "14.0", nil, false), ("1.0.0", 1, "1.0.1", 1, "14.0", nil, false),
        ("1.0.0", 2, "1.0.0", 1, "14.0", nil, false), ("1.0.0", 1, "1.0.0", 2, "14.0", nil, false), ("1.1.0", 1, "1.0.0", 1, "12.0", nil, false),
        ("1.1.0", 1, "1.0.0", 1, "14.0", "1.1.0", false), ("1.1.0", 1, "1.0.0", 1, "14.0", "1.1.0", true), ("1.1.0", 1, "1.0.0", 1, "14.0", "1.0.5", false),
        ("1.1.0-beta.1", 1, "1.1.0", 1, "14.0", nil, false), ("1.1.0", 1, "1.1.0-beta.1", 1, "14.0", nil, false), ("1.1.0", 1, "garbage", 1, "14.0", nil, false),
        ("1.1.0", 1, "1.0.0", 1, "bad", nil, false),
    ]
    for c in dcases {
        let m = man2(c.0, c.1, "13.0")
        let d = UpdateDecision.evaluate(manifest: m, currentVersion: c.2, currentBuild: c.3, osVersion: c.4, skippedVersion: c.5, ignoreSkip: c.6)
        dec.append(.obj([("manifestVersion", .str(c.0)), ("manifestBuild", .int(c.1)), ("manifestMinOS", .str("13.0")), ("currentVersion", .str(c.2)), ("currentBuild", .int(c.3)),
                         ("osVersion", .str(c.4)), ("skippedVersion", c.5.map { .str($0) } ?? .null), ("ignoreSkip", .bool(c.6)), ("decision", .str(String(describing: d)))]))
    }
    // adjust: first dcases use osVersion 14.0 vs minOS 13.0: needsNewerOS case uses os "12.0" in column index 4 of case 6
    // policy
    var pol: [J] = []
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    for (trig, tn) in [(UpdatePolicy.Trigger.launch, "launch"), (.periodic, "periodic"), (.manual, "manual")] {
        for last in [nil, 0.0, 5.0, 9.99, 10.0, 3600.0, 6 * 3600 - 1, 6 * 3600, 24 * 3600 - 1, 24 * 3600, -100.0] as [Double?] {
            for enabled in [true, false] {
                let la = last.map { now.addingTimeInterval(-$0) }
                pol.append(.obj([("trigger", .str(tn)), ("secondsSinceLastAttempt", last.map { .num($0) } ?? .null), ("enabled", .bool(enabled)), ("inFlight", .bool(false)),
                                 ("shouldCheck", .bool(UpdatePolicy.shouldCheck(trigger: trig, now: now, lastAttempt: la, enabled: enabled)))]))
            }
        }
    }
    pol.append(.obj([("trigger", .str("manual")), ("secondsSinceLastAttempt", .null), ("enabled", .bool(true)), ("inFlight", .bool(true)),
                     ("shouldCheck", .bool(UpdatePolicy.shouldCheck(trigger: .manual, now: now, lastAttempt: nil, enabled: true, inFlight: true)))]))
    var wake: [J] = []
    for last in [nil, 0.0, 3600.0, 23 * 3600.0, 24 * 3600.0 - 30, 30 * 3600.0] as [Double?] {
        wake.append(.obj([("secondsSinceLastAttempt", last.map { .num($0) } ?? .null),
                          ("nextWake", .num(UpdatePolicy.nextWake(now: now, lastAttempt: last.map { now.addingTimeInterval(-$0) })))]))
    }
    var lc: [J] = []
    for s in [nil, 0.0, 59.0, 60.0, 3599.0, 3600.0, 86399.0, 86400.0, 3 * 86400.0] as [Double?] {
        lc.append(.obj([("secondsAgo", s.map { .num($0) } ?? .null), ("text", .str(UpdateText.lastChecked(s.map { now.addingTimeInterval(-$0) }, now: now)))]))
    }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("all", .str("exact: strings, integers and booleans. The C# verifier must accept every signature marked ok and reject the others. Signatures here were made once (CryptoKit signs with randomness, so the exporter pins one signature and verifies it at export time); a C# signer using the same seed will produce a different but valid signature (RFC 8032 Ed25519 is deterministic in C# libraries that follow the RFC), so do not compare signature bytes from signing"))])),
        ("testOnlyKey", .obj([
            ("WARNING", .str("TEST ONLY. This key is derived from a public constant seed and is published in this file. It is NOT the Pengu release key and must never be trusted by a shipping build.")),
            ("seedHex", .str(testOnlySeed.map { String(format: "%02x", $0) }.joined())),
            ("publicKeyBase64", .str(pubB64)),
            ("otherPublicKeyBase64", .str(otherPub)),
            ("otherSeedHex", .str(otherSeed.map { String(format: "%02x", $0) }.joined())),
        ])),
        ("versionParse", .arr(parsed)),
        ("versionCompareColumns", .strs(["a", "b", "sign(a-b)"])),
        ("versionCompare", .arr(cmp)),
        ("versionCompareWithBuild", .obj([("columns", .strs(["versionA", "buildA", "versionB", "buildB", "sign"])), ("rows", .arr(cmpBuild))])),
        ("zipPayload", .obj([("text", .str("pengu test zip payload (not a real zip)")), ("size", .int(size)), ("sha256", .str(sha)), ("validSignatureForVersion_1.2.3_build_7", .str(good))])),
        ("manifestMaxBytesCheck", .obj([("bytes", .int(big.count)), ("result", .str(bigRes))])),
        ("manifests", .arr(man)),
        ("fileVerification", .obj([("note", .str("verifyFile(zip payload bytes) against the 'valid' manifest with the size or sha changed")), ("cases", .arr(fileCases))])),
        ("decisions", .arr(dec)),
        ("policyShouldCheck", .arr(pol)),
        ("policyNextWake", .arr(wake)),
        ("lastCheckedText", .arr(lc)),
    ])
}
