import Foundation
import SwiftUI

// Fetch -> verify -> unpack -> check. Nothing from a download is executed before it is verified
// (signature over the manifest fields, then size + sha256 of the zip, then bundle checks).

enum UpdateConstants {
    static let repo = "charchilnama/pengu"
    static let defaultManifestURL = "https://github.com/\(repo)/releases/latest/download/latest.json"
    static let releasePage = URL(string: "https://github.com/\(repo)/releases/latest")!
    static let bundleID = "com.charchil.pengu"
}

/// Where the running app says it is (Info.plist). Test code passes its own values.
struct UpdateEnvironment: Sendable {
    var version: String
    var build: Int
    var osVersion: String
    var publicKey: String
    var manifestURL: URL

    static func current() -> UpdateEnvironment {
        let info = Bundle.main.infoDictionary ?? [:]
        let v = info["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let b = Int(info["CFBundleVersion"] as? String ?? "") ?? 0
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let key = info["PenguUpdatePublicKey"] as? String ?? ""
        let url = URL(string: info["PenguUpdateManifestURL"] as? String ?? UpdateConstants.defaultManifestURL)
            ?? URL(string: UpdateConstants.defaultManifestURL)!
        return UpdateEnvironment(version: v, build: b, osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                                 publicKey: key, manifestURL: url)
    }
}

enum UpdateFetchResult: Sendable {
    case manifest(UpdateManifest)
    case unavailable          // 401/403/404 (repo still private, no release yet): "can't check right now"
    case offline              // network error / timeout
    case failed(String)       // anything else (bad JSON, server error, bad signature)
}

enum UpdatePipelineError: Error, CustomStringConvertible {
    case download(String), verify(UpdateVerifyError), unpack(String), bundle(String)
    var description: String {
        switch self {
        case .download(let s): "download failed: \(s)"
        case .verify(let e): e.description
        case .unpack(let s): "could not unpack the update: \(s)"
        case .bundle(let s): "the update is not a valid Pengu: \(s)"
        }
    }
}

/// Network + verification pipeline. Stateless; the session is injectable (tests use file:// URLs).
enum UpdatePipeline {
    static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral            // no disk cache, no cookie jar
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCredentialStorage = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 600
        let v = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"
        c.httpAdditionalHeaders = ["User-Agent": "Pengu-Updater/\(v)", "Accept": "*/*", "Accept-Language": "en"]
        return URLSession(configuration: c)
    }

    static func fetchManifest(env: UpdateEnvironment, session: URLSession, allowInsecureURLs: Bool = false) async -> UpdateFetchResult {
        var req = URLRequest(url: env.manifestURL)
        req.timeoutInterval = 15
        req.httpShouldHandleCookies = false
        do {
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse {
                switch http.statusCode {
                case 200: break
                case 401, 403, 404: return .unavailable
                default: return .failed("server answered \(http.statusCode)")
                }
            }
            let m = try UpdateManifest.parse(data, allowInsecureURLs: allowInsecureURLs)
            try UpdateVerifier.verifyManifestSignature(m, publicKeyBase64: env.publicKey)
            return .manifest(m)
        } catch let e as UpdateManifestError { return .failed(e.description) }
        catch let e as UpdateVerifyError { return .failed(e.description) }
        catch { return .offline }
    }

    /// Download the zip into `workDir`, verify, unpack with ditto, check the bundle. Returns the unpacked .app.
    /// `workDir` must be a fresh, empty directory owned by us.
    static func downloadVerifyUnpack(manifest m: UpdateManifest, env: UpdateEnvironment, session: URLSession,
                                     workDir: URL, verifyCodeSignature: Bool = true) async throws -> URL {
        do { try UpdateVerifier.verifyManifestSignature(m, publicKeyBase64: env.publicKey) }
        catch let e as UpdateVerifyError { throw UpdatePipelineError.verify(e) }
        let zip = workDir.appendingPathComponent("update.zip")
        do {
            let (tmp, resp) = try await session.download(from: m.url)
            if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw UpdatePipelineError.download("server answered \(http.statusCode)") }
            try? FileManager.default.removeItem(at: zip)
            try FileManager.default.moveItem(at: tmp, to: zip)
        } catch let e as UpdatePipelineError { throw e }
        catch { throw UpdatePipelineError.download(error.localizedDescription) }
        do { try UpdateVerifier.verifyFile(at: zip, against: m) } catch let e as UpdateVerifyError { throw UpdatePipelineError.verify(e) }

        // Verified: only now is the content touched.
        let out = workDir.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)
        let r = await UpdateProcess.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        guard r.status == 0 else { throw UpdatePipelineError.unpack("ditto exit \(r.status)") }
        let app = try findApp(in: out)
        try await checkBundle(app, manifest: m, verifySignature: verifyCodeSignature)
        return app
    }

    /// Exactly one top-level .app (a __MACOSX folder from the zip is ignored).
    static func findApp(in dir: URL) throws -> URL {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0 != "__MACOSX" && !$0.hasPrefix(".") }
        let apps = names.filter { $0.hasSuffix(".app") }
        guard apps.count == 1, names.count == 1 else { throw UpdatePipelineError.bundle("the zip must contain exactly one app") }
        return dir.appendingPathComponent(apps[0], isDirectory: true)
    }

    static func checkBundle(_ app: URL, manifest m: UpdateManifest, expectedID: String = UpdateConstants.bundleID,
                            verifySignature: Bool = true) async throws {
        let plist = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            throw UpdatePipelineError.bundle("no Info.plist")
        }
        guard info["CFBundleIdentifier"] as? String == expectedID else { throw UpdatePipelineError.bundle("wrong bundle id") }
        guard info["CFBundleShortVersionString"] as? String == m.version else { throw UpdatePipelineError.bundle("version differs from the manifest") }
        guard info["CFBundleVersion"] as? String == String(m.build) else { throw UpdatePipelineError.bundle("build differs from the manifest") }
        if verifySignature {
            let r = await UpdateProcess.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
            guard r.status == 0 else { throw UpdatePipelineError.bundle("code signature check failed") }
        }
    }
}

/// Runs a tool without a shell. Only the (truncated) output and exit status come back.
enum UpdateProcess {
    struct Result: Sendable { var status: Int32; var output: String }
    static func run(_ path: String, _ args: [String]) async -> Result {
        await withCheckedContinuation { (cont: CheckedContinuation<Result, Never>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = args
            let pipe = Pipe()
            p.standardOutput = pipe; p.standardError = pipe; p.standardInput = FileHandle.nullDevice
            p.terminationHandler = { proc in
                let d = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
                cont.resume(returning: Result(status: proc.terminationStatus, output: String(decoding: d.prefix(4000), as: UTF8.self)))
            }
            do { try p.run() } catch { cont.resume(returning: Result(status: -1, output: "\(error)")) }
        }
    }
}

// MARK: - Observable controller (UI + periodic check)

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(UpdateManifest)
    case skipped(UpdateManifest)
    case needsNewerOS(String)
    case unavailable                 // private repo / no release: "can't check right now"
    case offline
    case failed(String)
    case downloading
    case installing
    case folderNotWritable
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var status: UpdateStatus = .idle
    @Published private(set) var lastChecked: Date?
    @Published private(set) var canRevert = false
    @Published var autoCheck: Bool { didSet { UserDefaults.standard.set(autoCheck, forKey: UpdatePolicy.enabledKey) } }

    private let defaults = UserDefaults.standard
    private var loop: Task<Void, Never>?
    private var lastLoggedProblem = ""

    init() {
        autoCheck = UpdatePolicy.isEnabled()
        lastChecked = defaults.object(forKey: UpdatePolicy.lastSuccessKey) as? Date
        canRevert = UpdateInstaller.previousBundleExists()
    }

    var env: UpdateEnvironment { UpdateEnvironment.current() }
    var versionLine: String { let e = env; return "Version \(e.version) (\(e.build))" }
    var skippedVersion: String? { defaults.string(forKey: UpdatePolicy.skippedKey) }
    private var lastAttempt: Date? { defaults.object(forKey: UpdatePolicy.lastAttemptKey) as? Date }

    func refreshRevert() { canRevert = UpdateInstaller.previousBundleExists() }

    /// Called once from PenguApp: a check shortly after launch, then a loop that wakes about hourly.
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            var trigger = UpdatePolicy.Trigger.launch
            while !Task.isCancelled {
                guard let self else { return }
                await self.check(trigger: trigger)
                trigger = .periodic
                let wait = UpdatePolicy.nextWake(now: Date(), lastAttempt: self.lastAttempt)
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    func checkNow() { Task { await check(trigger: .manual) } }

    func check(trigger: UpdatePolicy.Trigger) async {
        let busy: Bool
        switch status { case .checking, .downloading, .installing: busy = true; default: busy = false }
        guard UpdatePolicy.shouldCheck(trigger: trigger, now: Date(), lastAttempt: lastAttempt, enabled: autoCheck, inFlight: busy) else { return }
        status = .checking
        defaults.set(Date(), forKey: UpdatePolicy.lastAttemptKey)
        let e = env
        let result = await UpdatePipeline.fetchManifest(env: e, session: UpdatePipeline.makeSession())
        switch result {
        case .manifest(let m):
            defaults.set(Date(), forKey: UpdatePolicy.lastSuccessKey)
            lastChecked = Date()
            let d = UpdateDecision.evaluate(manifest: m, currentVersion: e.version, currentBuild: e.build, osVersion: e.osVersion,
                                            skippedVersion: skippedVersion, ignoreSkip: trigger == .manual)
            switch d {
            case .available: status = .available(m)
            case .skipped: status = .skipped(m)
            case .needsNewerOS(let v): status = .needsNewerOS(v)
            case .upToDate, .downgradeRefused: status = .upToDate
            case .invalid: status = .failed("the update information is not understood")
            }
        case .unavailable: status = .unavailable
        case .offline: status = .offline
        case .failed(let s): status = .failed(s); logOnce(s)
        }
        refreshRevert()
    }

    func skipThisVersion() {
        if case .available(let m) = status {
            defaults.set(m.version, forKey: UpdatePolicy.skippedKey)
            status = .skipped(m)
        }
    }

    /// Download, verify, unpack, stage, then hand over to the swap script and quit. Never silent: only called from the button.
    func installAndRelaunch() {
        guard case .available(let m) = status else { return }
        let e = env
        Task {
            // Check writability first so the user is told before anything is downloaded.
            guard UpdateInstaller.canReplaceRunningBundle() else { status = .folderNotWritable; return }
            status = .downloading
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("pengu-update-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                let app = try await UpdatePipeline.downloadVerifyUnpack(manifest: m, env: e, session: UpdatePipeline.makeSession(), workDir: work)
                status = .installing
                try await UpdateInstaller.installAndQuit(unpackedApp: app, workDir: work)
            } catch {
                try? FileManager.default.removeItem(at: work)
                if case UpdateInstallError.notWritable = error { status = .folderNotWritable } else { status = .failed("\(error)"); logOnce("\(error)") }
            }
        }
    }

    func revertToPrevious() {
        do { try UpdateInstaller.revertAndQuit() }
        catch { status = .failed("\(error)") }
    }

    private func logOnce(_ s: String) {
        guard s != lastLoggedProblem else { return }
        lastLoggedProblem = s
        PenguLog.write("update: \(s)")
    }
}
