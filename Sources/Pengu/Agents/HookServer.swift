// Portions adapted from Coucou (MIT, © Louis Raillé): Unix socket hook server design
// (0600 socket, same-UID check, connection cap, per-connection thread, size/time caps,
// held connections for permission/question with a read source to detect the helper going away).
//
// Wire format between pengu-hook and HookServer (one JSON line each way, '\n' terminated):
//   helper -> server : {"pengu_kind":"event|permission|question|statusLine","payload":{...}}
//   server -> helper : event/statusLine  {"ok":true}
//                      permission        {"decision":"allow"|"deny"|"always"}
//                      question          {"answers":{"<question>":"<label(s)>"}}
//                      release / timeout: connection closed with no data ("no decision").
// PENGU_SOCKET overrides the socket path (tests only).

import Foundation

@MainActor
final class HookServer: HookResponder {
    static let shared = HookServer()

    nonisolated static var permissionTimeout: TimeInterval {
        HookTimeouts.override("PENGU_PERMISSION_TIMEOUT", default: HookTimeouts.serverPermission)
    }
    nonisolated static var questionTimeout: TimeInterval {
        HookTimeouts.override("PENGU_QUESTION_TIMEOUT", default: HookTimeouts.serverQuestion)
    }
    nonisolated static let maxMessageBytes = 1_048_576
    nonisolated static let maxConnections = 32
    nonisolated static let readTimeout: TimeInterval = 5

    nonisolated static var socketPath: String {
        if let p = ProcessInfo.processInfo.environment["PENGU_SOCKET"], !p.isEmpty { return p }
        return NSHomeDirectory() + "/Library/Application Support/Pengu/pengu.sock"
    }

    private weak var handler: HookMessageHandler?
    private var core: Core?

    init() {}

    func start(handler: HookMessageHandler) {
        stop()
        self.handler = handler
        let path = Self.socketPath
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        guard let listenFD = Core.makeListener(path: path) else { return }
        let c = Core(listenFD: listenFD, path: path, owner: self)
        core = c
        let t = Thread { c.acceptLoop() }
        t.name = "pengu.hook.accept"
        t.qualityOfService = .userInitiated
        t.start()
    }

    func stop() {
        guard let c = core else { return }
        core = nil
        c.shutdown()
    }

    // MARK: HookResponder

    func respondPermission(_ requestId: UUID, decision: PermissionDecision) {
        core?.reply(requestId, line: "{\"decision\":\"\(decision.rawValue)\"}\n")
    }

    func respondQuestion(_ requestId: UUID, answers: [String: String]) {
        guard let d = try? JSONSerialization.data(withJSONObject: ["answers": answers],
                                                  options: [.sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else { release(requestId); return }
        core?.reply(requestId, line: s + "\n")
    }

    func release(_ requestId: UUID) {
        core?.reply(requestId, line: nil)
    }

    func isWaiting(_ requestId: UUID) -> Bool {
        core?.isPending(requestId) ?? false
    }

    // MARK: main-actor delivery (called from background threads via Task)

    fileprivate func deliver(_ message: HookMessage) {
        handler?.handle(message)
    }

    fileprivate func abandoned(_ id: UUID) {
        handler?.requestAbandoned(id)
    }
}

// MARK: - Background core (all state behind a lock; no main-actor access)

private final class Held: @unchecked Sendable {
    let fd: Int32
    var source: DispatchSourceRead?
    var timer: DispatchSourceTimer?
    var armed = false
    let gate = NSLock()
    init(fd: Int32) { self.fd = fd }
}

private final class Core: @unchecked Sendable {
    private let listenFD: Int32
    private let path: String
    private let owner: HookServer   // MainActor class => Sendable; only touched via Task { @MainActor }
    private let lock = NSLock()
    private var stopped = false
    private var count = 0
    private var held: [UUID: Held] = [:]
    private let ioQueue = DispatchQueue(label: "pengu.hook.io")

    init(listenFD: Int32, path: String, owner: HookServer) {
        self.listenFD = listenFD
        self.path = path
        self.owner = owner
    }

    // MARK: listener

    static func makeListener(path: String) -> Int32? {
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return nil }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            for (i, b) in bytes.enumerated() { raw[i] = b }
            raw[bytes.count] = 0
        }
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let old = umask(0o177)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) }
        }
        umask(old)
        if rc != 0 { close(fd); return nil }
        chmod(path, 0o600)
        if listen(fd, 16) != 0 { close(fd); unlink(path); return nil }
        return fd
    }

    func acceptLoop() {
        while true {
            lock.lock(); let s = stopped; lock.unlock()
            if s { return }
            var pfd = pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0)
            let pr = poll(&pfd, 1, 300)
            if pr <= 0 { continue }
            let cfd = accept(listenFD, nil, nil)
            if cfd < 0 { continue }
            var one: Int32 = 1
            setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            // Same-UID only.
            var uid: uid_t = 0, gid: gid_t = 0
            if getpeereid(cfd, &uid, &gid) != 0 || uid != getuid() { close(cfd); continue }
            lock.lock()
            let over = count >= HookServer.maxConnections
            if !over { count += 1 }
            lock.unlock()
            if over { close(cfd); continue }
            let t = Thread { [self] in handleConnection(cfd) }
            t.name = "pengu.hook.conn"
            t.start()
        }
    }

    func shutdown() {
        lock.lock()
        stopped = true
        let all = held
        held.removeAll()
        lock.unlock()
        for (_, h) in all { teardown(h) }
        close(listenFD)
        unlink(path)
    }

    // MARK: connection

    private func decrement() {
        lock.lock(); count -= 1; lock.unlock()
    }

    private func handleConnection(_ fd: Int32) {
        var tv = timeval(tv_sec: Int(HookServer.readTimeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        guard let line = Self.readLine(fd),
              let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let kindStr = obj["pengu_kind"] as? String,
              let kind = HookMessage.Kind(rawValue: kindStr),
              let rawPayload = obj["payload"] as? [String: Any] else {
            close(fd); decrement(); return
        }
        let payload = Self.sendable(rawPayload) as? [String: any Sendable] ?? [:]
        let owner = self.owner

        switch kind {
        case .event, .statusLine:
            _ = Self.writeAll(fd, "{\"ok\":true}\n")
            close(fd); decrement()
            let msg = HookMessage(kind: kind, payload: payload, requestId: nil, receivedAt: Date())
            Task { @MainActor in owner.deliver(msg) }

        case .permission, .question:
            let id = UUID()
            let h = Held(fd: fd)
            let timeout = kind == .permission ? HookServer.permissionTimeout : HookServer.questionTimeout
            // Clear the read timeout; the read source takes over.
            var none = timeval(tv_sec: 0, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &none, socklen_t(MemoryLayout<timeval>.size))
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

            let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: ioQueue)
            src.setEventHandler { [self] in
                var buf = [UInt8](repeating: 0, count: 256)
                let n = read(fd, &buf, buf.count)
                if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) {
                    // Helper went away on its own.
                    if let gone = take(id) {
                        teardown(gone)
                        Task { @MainActor in owner.abandoned(id) }
                    }
                }
            }
            src.setCancelHandler { [self] in _ = fd; close(fd); decrement() }
            let timer = DispatchSource.makeTimerSource(queue: ioQueue)
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler { [self] in
                if let gone = take(id) {
                    teardown(gone)
                    Task { @MainActor in owner.abandoned(id) }
                }
            }
            h.source = src
            h.timer = timer
            lock.lock()
            let isStopped = stopped
            if !isStopped { held[id] = h }
            lock.unlock()
            if isStopped { close(fd); decrement(); return }
            let msg = HookMessage(kind: kind, payload: payload, requestId: id, receivedAt: Date())
            // Deliver before arming sources so the router knows the id before any abandon fires.
            Task { @MainActor in
                owner.deliver(msg)
                self.armHeld(id)
            }
        }
    }

    // MARK: held table

    private func take(_ id: UUID) -> Held? {
        lock.lock(); defer { lock.unlock() }
        return held.removeValue(forKey: id)
    }

    /// Starts the sources (once). Libdispatch objects must be resumed before they are released.
    private func arm(_ h: Held) {
        h.gate.lock(); defer { h.gate.unlock() }
        if h.armed { return }
        h.armed = true
        h.source?.resume()
        h.timer?.resume()
    }

    func armHeld(_ id: UUID) {
        lock.lock(); let h = held[id]; lock.unlock()
        if let h { arm(h) }
    }

    private func teardown(_ h: Held) {
        arm(h)   // no-op when already running
        h.gate.lock(); defer { h.gate.unlock() }
        h.timer?.cancel()
        h.timer = nil
        h.source?.cancel()   // cancel handler closes the fd
        h.source = nil
    }

    func isPending(_ id: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return held[id] != nil
    }

    /// Replies exactly once (the entry is removed atomically), then closes. nil line = close only.
    func reply(_ id: UUID, line: String?) {
        guard let h = take(id) else { return }
        if let line { _ = Self.writeAll(h.fd, line) }
        teardown(h)
    }

    // MARK: IO helpers

    private static func readLine(_ fd: Int32) -> Data? {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = read(fd, &buf, buf.count)
            if n < 0 { if errno == EINTR { continue }; return nil }   // incl. timeout
            if n == 0 { break }
            data.append(buf, count: n)
            if data.count > HookServer.maxMessageBytes + 1 { return nil }
            if let nl = data.firstIndex(of: 10) {
                return Data(data[data.startIndex..<nl])
            }
        }
        return data.isEmpty ? nil : data
    }

    private static func writeAll(_ fd: Int32, _ s: String) -> Bool {
        let bytes = Array(s.utf8)
        var off = 0
        var spins = 0
        while off < bytes.count {
            let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + off, bytes.count - off) }
            if n < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN, spins < 50 { spins += 1; usleep(10_000); continue }
                return false
            }
            off += n
        }
        return true
    }

    /// Converts JSONSerialization output into Sendable values.
    private static func sendable(_ v: Any) -> any Sendable {
        switch v {
        case let d as [String: Any]:
            var out: [String: any Sendable] = [:]
            for (k, x) in d { out[k] = sendable(x) }
            return out
        case let a as [Any]:
            return a.map { sendable($0) }
        case let s as String:
            return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
            if CFNumberIsFloatType(n) { return n.doubleValue }
            return n.intValue
        default:
            return NSNull()
        }
    }
}
