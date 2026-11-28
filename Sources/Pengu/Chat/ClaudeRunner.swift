import Foundation

/// Runs one `claude -p` turn as a child process and reports parsed stream-json events. Uses the user's own Claude Code
/// login; Pengu never sees or stores a key.
final class ClaudeRunner: @unchecked Sendable {
    enum Outcome: Sendable {
        case finished
        case cancelled
        case cliMissing
        case failed(String)
    }

    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    /// Finds the claude executable: usual install folders first, then the login shell's PATH.
    static func locateCLI() async -> String? {
        let home = NSHomeDirectory()
        for c in ChatLogic.cliCandidates(home: home) where FileManager.default.isExecutableFile(atPath: c) { return c }
        return await Task.detached { () -> String? in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/zsh")
            p.arguments = ["-lc", "command -v claude"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let s = String(data: data, encoding: .utf8)?.split(separator: "\n").last.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let s, s.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: s) else { return nil }
            return s
        }.value
    }

    private func begin(_ p: Process) { lock.lock(); process = p; cancelled = false; lock.unlock() }
    private func finish() -> Bool { lock.lock(); defer { lock.unlock() }; process = nil; return cancelled }

    func cancel() {
        lock.lock(); cancelled = true; let p = process; lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    func run(executable: String, arguments: [String], onEvent: @escaping @Sendable (ChatLogic.StreamEvent) -> Void) async -> Outcome {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ChatLogic.searchPATH(home: NSHomeDirectory())
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        begin(p)
        do { try p.run() } catch {
            return .failed("Could not start Claude: \(error.localizedDescription)")
        }
        let errHandle = err.fileHandleForReading, outHandle = out.fileHandleForReading
        let errTask = Task.detached { () -> String in
            let d = errHandle.readDataToEndOfFile()
            return String(data: d, encoding: .utf8) ?? ""
        }
        let outTask = Task.detached { () -> Bool in
            var buf = LineBuffer()
            var sawResult = false
            let h = outHandle
            while true {
                let chunk = h.availableData        // blocks until data or EOF
                if chunk.isEmpty { break }
                for line in buf.feed(chunk) {
                    guard let ev = ChatLogic.parseStreamLine(line) else { continue }
                    if case .result = ev { sawResult = true }
                    onEvent(ev)
                }
            }
            if let tail = buf.flush(), let ev = ChatLogic.parseStreamLine(tail) {
                if case .result = ev { sawResult = true }
                onEvent(ev)
            }
            return sawResult
        }
        let sawResult = await outTask.value
        let stderr = await errTask.value
        let box = UncheckedBox(p)
        let code = await Task.detached { box.value.waitUntilExit(); return box.value.terminationStatus }.value
        let wasCancelled = finish()
        if wasCancelled { return .cancelled }
        if code != 0 && !sawResult { return .failed(ChatLogic.friendlyError(stderr: stderr, exitCode: code)) }
        return .finished
    }
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
