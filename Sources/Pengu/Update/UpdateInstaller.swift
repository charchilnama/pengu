import Foundation
import AppKit

// Replaces the running Pengu.app. The swap runs from a small detached shell script that waits for this
// process to exit, so the bundle is never replaced while it runs. One previous generation is kept as
// `<name>-previous.app` next to the app. No admin prompt ever: if the folder is not writable we say so.

enum UpdateInstallError: Error, CustomStringConvertible {
    case notWritable
    case badPlan(String)
    case stage(String)
    case launch(String)
    var description: String {
        switch self {
        case .notWritable: "Move Pengu to /Applications or make the folder writable."
        case .badPlan(let s): "internal error: \(s)"
        case .stage(let s): "could not prepare the update: \(s)"
        case .launch(let s): "could not start the installer: \(s)"
        }
    }
}

/// What the script does, as plain data. Pure and testable.
struct UpdateSwapPlan: Sendable {
    enum Mode: Sendable { case install, revert }
    var mode: Mode
    var current: URL        // <dir>/Pengu.app (the running bundle)
    var pid: Int32
    var workDir: URL        // temp dir that holds the script; removed at the end (install only)
    var logPath: String

    var dir: URL { current.deletingLastPathComponent() }
    var baseName: String { String(current.lastPathComponent.dropLast(4)) }
    var staged: URL { dir.appendingPathComponent("\(baseName)-new.app", isDirectory: true) }
    var previous: URL { dir.appendingPathComponent("\(baseName)-previous.app", isDirectory: true) }
    var swap: URL { dir.appendingPathComponent("\(baseName)-swap.app", isDirectory: true) }
}

enum UpdateInstallerScript {
    /// POSIX single-quote escaping: ' becomes '\''.
    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func script(_ p: UpdateSwapPlan) throws -> String {
        let name = p.current.lastPathComponent
        guard name.hasSuffix(".app"), name.count > 4, p.current.path.hasPrefix("/") else { throw UpdateInstallError.badPlan("not an .app path") }
        for s in [p.current.path, p.workDir.path, p.logPath] {
            guard !s.contains("\n"), !s.contains("\0") else { throw UpdateInstallError.badPlan("control character in path") }
        }
        guard p.baseName.range(of: "[/]", options: .regularExpression) == nil, !p.baseName.isEmpty else { throw UpdateInstallError.badPlan("bad name") }
        guard p.workDir.lastPathComponent.hasPrefix("pengu-update-"), p.pid > 1 else { throw UpdateInstallError.badPlan("bad work dir or pid") }

        var s = """
        #!/bin/sh
        # Pengu updater swap script (generated). Waits for Pengu to quit, swaps bundles, relaunches.
        CUR=\(quote(p.current.path))
        NEW=\(quote(p.staged.path))
        PREV=\(quote(p.previous.path))
        SWAP=\(quote(p.swap.path))
        WORK=\(quote(p.workDir.path))
        LOG=\(quote(p.logPath))
        PID=\(p.pid)
        log() { echo "$(date '+%Y-%m-%dT%H:%M:%S') swap: $*" >> "$LOG" 2>/dev/null; }
        n=0
        while kill -0 "$PID" 2>/dev/null; do
          n=$((n + 1))
          if [ "$n" -gt 150 ]; then log "Pengu did not quit in 30 s, giving up"; rm -rf -- "$NEW"; rm -rf -- "$WORK"; exit 1; fi
          sleep 0.2
        done

        """
        switch p.mode {
        case .install:
            s += """
            [ -e "$PREV" ] && rm -rf -- "$PREV"
            if ! mv "$CUR" "$PREV"; then
              log "could not move the current app aside, nothing changed"
              rm -rf -- "$NEW"; rm -rf -- "$WORK"; open "$CUR"; exit 1
            fi
            if ! mv "$NEW" "$CUR"; then
              log "could not move the new app in, rolling back"
              mv "$PREV" "$CUR"
              rm -rf -- "$NEW"; rm -rf -- "$WORK"; open "$CUR"; exit 1
            fi
            xattr -dr com.apple.quarantine "$CUR" 2>/dev/null
            log "installed, relaunching"
            open "$CUR"
            rm -rf -- "$WORK"
            exit 0

            """
        case .revert:
            s += """
            [ -e "$SWAP" ] && rm -rf -- "$SWAP"
            if ! mv "$CUR" "$SWAP"; then
              log "could not move the current app aside, nothing changed"
              open "$CUR"; exit 1
            fi
            if ! mv "$PREV" "$CUR"; then
              log "could not move the previous app back, rolling back"
              mv "$SWAP" "$CUR"
              open "$CUR"; exit 1
            fi
            mv "$SWAP" "$PREV" || log "could not keep the newer app as previous"
            xattr -dr com.apple.quarantine "$CUR" 2>/dev/null
            log "reverted, relaunching"
            open "$CUR"
            rm -rf -- "$WORK"
            exit 0

            """
        }
        return s
    }
}

enum UpdateInstaller {
    static var runningBundle: URL { Bundle.main.bundleURL.resolvingSymlinksInPath() }
    static var logPath: String {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/Pengu/update.log").path
    }

    static func previousBundleExists() -> Bool {
        let cur = runningBundle
        guard cur.pathExtension == "app" else { return false }
        let prev = cur.deletingLastPathComponent().appendingPathComponent(String(cur.lastPathComponent.dropLast(4)) + "-previous.app")
        return FileManager.default.fileExists(atPath: prev.path)
    }

    static func canReplaceRunningBundle() -> Bool {
        let cur = runningBundle
        guard cur.pathExtension == "app" else { return false }
        let fm = FileManager.default
        return fm.isWritableFile(atPath: cur.deletingLastPathComponent().path) && fm.isWritableFile(atPath: cur.path)
    }

    /// Stage the verified bundle next to the running one (same volume, so the swap is two renames), write the
    /// script, start it detached, quit. The caller has verified `unpackedApp` already.
    @MainActor static func installAndQuit(unpackedApp: URL, workDir: URL) async throws {
        guard canReplaceRunningBundle() else { throw UpdateInstallError.notWritable }
        let plan = UpdateSwapPlan(mode: .install, current: runningBundle, pid: getpid(), workDir: workDir, logPath: logPath)
        let text = try UpdateInstallerScript.script(plan)
        let fm = FileManager.default
        if fm.fileExists(atPath: plan.staged.path) { try? fm.removeItem(at: plan.staged) }
        let r = await UpdateProcess.run("/usr/bin/ditto", [unpackedApp.path, plan.staged.path])
        guard r.status == 0 else { try? fm.removeItem(at: plan.staged); throw UpdateInstallError.stage("copy exit \(r.status)") }
        do { try launch(script: text, workDir: workDir) }
        catch { try? fm.removeItem(at: plan.staged); throw error }
        PenguLog.write("update: handing over to the swap script")
        NSApp.terminate(nil)
    }

    @MainActor static func revertAndQuit() throws {
        guard canReplaceRunningBundle(), previousBundleExists() else { throw UpdateInstallError.notWritable }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("pengu-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let plan = UpdateSwapPlan(mode: .revert, current: runningBundle, pid: getpid(), workDir: work, logPath: logPath)
        try launch(script: try UpdateInstallerScript.script(plan), workDir: work)
        PenguLog.write("update: reverting to the previous version")
        NSApp.terminate(nil)
    }

    private static func launch(script: String, workDir: URL) throws {
        let path = workDir.appendingPathComponent("swap.sh")
        do {
            try script.write(to: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
        } catch { throw UpdateInstallError.launch("cannot write the script") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // nohup + background: the script outlives this process.
        p.arguments = ["-c", "nohup /bin/sh \"$0\" >/dev/null 2>&1 &", path.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { throw UpdateInstallError.launch("\(error)") }
    }
}
