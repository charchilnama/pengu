// Test harness: runs the real HookServer with a stub handler. Used only by test-hook-transport.sh.
// Command text in tool_input.command picks the reply: allow | deny | always | release | hold.
import Foundation

@MainActor
final class StubHandler: HookMessageHandler {
    let log: String
    init(log: String) { self.log = log }

    func append(_ s: String) {
        if let h = FileHandle(forWritingAtPath: log) {
            h.seekToEndOfFile(); h.write(Data((s + "\n").utf8)); try? h.close()
        }
    }

    func handle(_ message: HookMessage) {
        let input = message.payload["tool_input"] as? [String: any Sendable]
        let cmd = input?["command"] as? String ?? ""
        let env = message.payload["pengu_env"] as? [String: any Sendable]
        append("msg kind=\(message.kind.rawValue) event=\(message.payload["hook_event_name"] as? String ?? "-") agent=\(env?["agent"] as? String ?? "-") cmd=\(cmd.prefix(20))")
        guard let id = message.requestId else { return }
        let server = HookServer.shared
        switch message.kind {
        case .permission:
            switch cmd {
            case "allow": server.respondPermission(id, decision: .allow)
            case "deny": server.respondPermission(id, decision: .deny)
            case "always": server.respondPermission(id, decision: .always)
            case "release": server.release(id)
            default: append("holding waiting=\(server.isWaiting(id))")
            }
        case .question:
            if input?["hold"] as? Bool == true { append("holding question waiting=\(server.isWaiting(id))"); break }
            server.respondQuestion(id, answers: ["Which?": "A, B"])
        default: break
        }
    }

    func requestAbandoned(_ requestId: UUID) { append("abandoned") }
}

@main
struct TestServerMain {
    static func main() {
        let log = CommandLine.arguments[1]
        MainActor.assumeIsolated {
            let h = StubHandler(log: log)
            HookServer.shared.start(handler: h)
            _ = Unmanaged.passRetained(h)
            FileManager.default.createFile(atPath: log + ".ready", contents: nil)
        }
        RunLoop.main.run()
    }
}
