// pengu-hook: Claude Code hook relay for Pengu.
// Portions adapted from Coucou (MIT, © Louis Raillé): the relay's reply-to-hook-output conversion.
//
// Usage: pengu-hook [--ask] [--statusline] [--agent <name>]
//
// Reads the hook JSON on stdin (cap 1 MB), adds `pengu_env`, and sends ONE line to Pengu's socket:
//   {"pengu_kind":"event|permission|question|statusLine","payload":{...}}\n
// `--agent antigravity` (agy, Google Antigravity CLI) hook, also `--approve` and a positional <EventName>:
//   event name = payload.hookEventName, else <EventName>. agy needs a JSON decision on stdout even when Pengu
//   is away: PreToolUse prints {"decision":"ask"} (agy keeps its own prompt), other events print {}.
//   With --approve, PreToolUse of the gated tools waits for Allow/Deny from the Pengu card (kind "permission")
//   and prints {"decision":"allow"} / {"decision":"deny","reason":...}.
// Replies (Pengu -> helper), one line, or plain close = "no decision":
//   event/statusLine : {"ok":true}
//   permission       : {"decision":"allow"|"deny"|"always"}
//   question         : {"answers":{"<question>":"<label(s)>"}}
// The helper NEVER blocks or breaks Claude Code: on any failure it exits 0 with no output.
// PENGU_SOCKET overrides the socket path (tests only).

import Foundation

let maxInput = 1_048_576
let eventWait: Double = 0.3
// Must equal HookTimeouts.helperPermission / helperQuestion (Sources/Pengu/Agents/HookTimeouts.swift; checked by
// test-hook-transport.sh). Each stays below the agent's own hook timeout (120 / 130) and above the server's (114 / 120).
// PENGU_PERMISSION_WAIT / PENGU_QUESTION_WAIT shorten them (tests only).
func waitSeconds(_ key: String, _ value: Double) -> Double {
    if let s = ProcessInfo.processInfo.environment[key], let v = Double(s), v > 0 { return v }
    return value
}
let permissionWait: Double = waitSeconds("PENGU_PERMISSION_WAIT", 115)
let questionWait: Double = waitSeconds("PENGU_QUESTION_WAIT", 125)

/// What to print on a silent exit. nil = nothing (Claude Code, Codex); set only for agy.
nonisolated(unsafe) var fallbackOutput: String? = nil

func quietExit() -> Never {
    if let f = fallbackOutput { FileHandle.standardOutput.write(Data((f + "\n").utf8)) }
    exit(0)
}

func socketPath() -> String {
    if let p = ProcessInfo.processInfo.environment["PENGU_SOCKET"], !p.isEmpty { return p }
    return NSHomeDirectory() + "/Library/Application Support/Pengu/pengu.sock"
}

func readStdin() -> Data? {
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = read(0, &buf, buf.count)
        if n < 0 { if errno == EINTR { continue }; return nil }
        if n == 0 { break }
        data.append(buf, count: n)
        if data.count > maxInput { return nil }
    }
    return data
}

func setTimeout(_ fd: Int32, _ opt: Int32, _ seconds: Double) {
    var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
    if tv.tv_sec == 0 && tv.tv_usec == 0 { tv.tv_usec = 1 }
    setsockopt(fd, SOL_SOCKET, opt, &tv, socklen_t(MemoryLayout<timeval>.size))
}

func connectSocket(_ path: String) -> Int32? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    if fd < 0 { return nil }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    setTimeout(fd, SO_SNDTIMEO, 1.0)
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    let cap = MemoryLayout.size(ofValue: addr.sun_path)
    guard bytes.count < cap else { close(fd); return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        for (i, b) in bytes.enumerated() { raw[i] = b }
        raw[bytes.count] = 0
    }
    let len = socklen_t(MemoryLayout<sockaddr_un>.size)
    let rc = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, len) }
    }
    if rc != 0 { close(fd); return nil }
    return fd
}

func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    var off = 0
    return data.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> Bool in
        while off < data.count {
            let n = write(fd, p.baseAddress! + off, data.count - off)
            if n < 0 { if errno == EINTR { continue }; return false }
            off += n
        }
        return true
    }
}

/// Reads one newline-terminated line, giving up after `seconds`. nil = nothing usable.
func readReplyLine(_ fd: Int32, seconds: Double) -> Data? {
    let deadline = Date().addingTimeInterval(seconds)
    var data = Data()
    var buf = [UInt8](repeating: 0, count: 4096)
    while true {
        let remaining = deadline.timeIntervalSinceNow
        if remaining <= 0 { return nil }
        setTimeout(fd, SO_RCVTIMEO, remaining)
        let n = read(fd, &buf, buf.count)
        if n < 0 { if errno == EINTR { continue }; return nil }
        if n == 0 { break }
        data.append(buf, count: n)
        if data.contains(10) || data.count > maxInput { break }
    }
    if let nl = data.firstIndex(of: 10) { data = data[data.startIndex..<nl] }
    return data.isEmpty ? nil : Data(data)
}

func jsonData(_ obj: Any) -> Data? {
    guard JSONSerialization.isValidJSONObject(obj) else { return nil }
    return try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes])
}

func ttyName() -> String? {
    for fd: Int32 in [0, 1, 2] {
        if let c = ttyname(fd) { return String(cString: c) }
    }
    let t = open("/dev/tty", O_RDONLY | O_NOCTTY)
    if t >= 0 {
        defer { close(t) }
        if let c = ttyname(t) { return String(cString: c) }
    }
    return nil
}

func emit(_ obj: [String: Any]) -> Never {
    if let d = jsonData(obj) {
        FileHandle.standardOutput.write(d)
        FileHandle.standardOutput.write(Data([10]))
    }
    exit(0)
}

// MARK: - main

let args = Array(CommandLine.arguments.dropFirst())
let isAsk = args.contains("--ask")
let isStatus = args.contains("--statusline")
// `--agent <name>` (codex, ...) tags the payload's pengu_env.agent. Default "claude". Unknown/odd values fall back to "claude".
let agentName: String = {
    guard let i = args.firstIndex(of: "--agent"), i + 1 < args.count else { return "claude" }
    let v = args[i + 1]
    let ok = !v.isEmpty && v.count <= 24 && v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    return ok ? v.lowercased() : "claude"
}()

// agy (antigravity): see the header. The event name is also on the command line, so even an early failure
// (unreadable stdin) can still print the neutral reply agy needs.
let isAgy = agentName == "antigravity"
let isApprove = args.contains("--approve")
let positionalEvent: String = {
    var i = 0
    while i < args.count {
        if args[i] == "--agent" { i += 2; continue }
        if !args[i].hasPrefix("--") { return args[i] }
        i += 1
    }
    return ""
}()
/// Must match AntigravityAdapter.gatedTools (Sources/Pengu/Agents/Antigravity/AntigravityAdapter.swift).
let agyGatedTools: Set<String> = ["run_command", "write_to_file", "replace_file_content",
                                  "multi_replace_file_content", "edit_file", "write_file"]
func agyFallback(_ event: String) -> String { event == "PreToolUse" ? "{\"decision\":\"ask\"}" : "{}" }
if isAgy { fallbackOutput = agyFallback(positionalEvent) }

guard let raw = readStdin() else { quietExit() }   // read failure or > 1 MB
var payload: [String: Any] = [:]
if raw.isEmpty {
    if !isStatus { quietExit() }
} else if let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] {
    payload = obj
} else {
    quietExit()
}

if isAsk, (payload["tool_name"] as? String) != "AskUserQuestion" { quietExit() }
// Never show an Allow/Deny card for AskUserQuestion (it is answered by the question card or the terminal).
if !isAsk, !isAgy, (payload["hook_event_name"] as? String) == "PermissionRequest",
   (payload["tool_name"] as? String) == "AskUserQuestion" { quietExit() }

var agyEvent = ""
var agyTool = ""
if isAgy {
    agyEvent = (payload["hookEventName"] as? String) ?? positionalEvent
    if payload["hookEventName"] == nil, !agyEvent.isEmpty { payload["hookEventName"] = agyEvent }
    agyTool = ((payload["toolCall"] as? [String: Any])?["name"] as? String) ?? ""
    fallbackOutput = agyFallback(agyEvent)
}

let env = ProcessInfo.processInfo.environment
var cwd = (payload["cwd"] as? String) ?? ""
if cwd.isEmpty { cwd = FileManager.default.currentDirectoryPath }
var penguEnv: [String: Any] = [
    "term_program": env["TERM_PROGRAM"] ?? "",
    "term_session_id": env["TERM_SESSION_ID"] ?? "",
    "iterm_session_id": env["ITERM_SESSION_ID"] ?? "",
    "bundle_id": env["__CFBundleIdentifier"] ?? "",
    "cwd": cwd,
    "agent": agentName,
]
if let tty = ttyName() { penguEnv["tty"] = tty }
payload["pengu_env"] = penguEnv

let kind: String
if isStatus { kind = "statusLine" }
else if isAgy { kind = (isApprove && agyEvent == "PreToolUse" && agyGatedTools.contains(agyTool)) ? "permission" : "event" }
else if isAsk { kind = "question" }
else if (payload["hook_event_name"] as? String) == "PermissionRequest" { kind = "permission" }
else { kind = "event" }

guard var line = jsonData(["pengu_kind": kind, "payload": payload]),
      line.count <= maxInput,
      let fd = connectSocket(socketPath()) else { quietExit() }
line.append(10)
guard writeAll(fd, line) else { quietExit() }

switch kind {
case "permission":
    guard let reply = readReplyLine(fd, seconds: permissionWait),
          let obj = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
          let decision = obj["decision"] as? String else { quietExit() }
    if isAgy {
        switch decision {
        case "allow", "always": emit(["decision": "allow"])
        case "deny": emit(["decision": "deny", "reason": "Denied from Pengu"])
        default: quietExit()   // prints {"decision":"ask"}: agy asks in its own prompt
        }
    }
    switch decision {
    case "allow":
        emit(["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": ["behavior": "allow"]]])
    case "always":
        var d: [String: Any] = ["behavior": "allow"]
        // Codex rejects updatedPermissions (fails closed), so "always" is a plain allow there.
        if agentName != "codex", let s = payload["permission_suggestions"] as? [Any], !s.isEmpty { d["updatedPermissions"] = s }
        emit(["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]])
    case "deny":
        emit(["hookSpecificOutput": ["hookEventName": "PermissionRequest",
                                     "decision": ["behavior": "deny", "message": "Denied from Pengu"]]])
    default: quietExit()
    }
case "question":
    guard let reply = readReplyLine(fd, seconds: questionWait),
          let obj = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any],
          let answers = obj["answers"] as? [String: Any] else { quietExit() }
    let input = payload["tool_input"] as? [String: Any]
    let questions = input?["questions"] ?? []
    emit(["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow",
                                 "updatedInput": ["questions": questions, "answers": answers]]])
default:
    _ = readReplyLine(fd, seconds: eventWait)   // brief ack wait; output nothing
    close(fd)
    quietExit()
}
