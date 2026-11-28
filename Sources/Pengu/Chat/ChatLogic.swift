import Foundation

// Pure chat logic (no AppKit): prompt building, claude CLI arguments, stream-json parsing, path quoting,
// history trimming, dictation text merging. Unit tested by Tests/test-chat.sh.

/// Settings keys for chat (stored next to the other `pengu.pref.*` values).
enum ChatPrefs {
    static let chatKey = "pengu.pref.chatEnabled"
    static let dictationKey = "pengu.pref.dictationEnabled"
    static func chatEnabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: chatKey) as? Bool ?? true }
    static func dictationEnabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: dictationKey) as? Bool ?? true }
}

struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant, error }
    let id: UUID
    var role: Role
    var text: String
    /// Paths attached to a user message (shown as chips).
    var attachments: [String]
    init(id: UUID = UUID(), role: Role, text: String, attachments: [String] = []) {
        self.id = id; self.role = role; self.text = text; self.attachments = attachments
    }
}

enum ChatLogic {
    static let maxMessages = 40
    static let maxPromptCharacters = 8000
    static let systemPrompt = "You are Pengu, a small friendly penguin desktop pet chatting with the user. Keep answers short and warm. You may read files the user attaches by path, but you cannot change anything."

    // MARK: History

    /// Keeps the newest `limit` messages.
    static func trimmed(_ messages: [ChatMessage], limit: Int = maxMessages) -> [ChatMessage] {
        messages.count > limit ? Array(messages.suffix(limit)) : messages
    }

    // MARK: Paths

    /// A path as text: unchanged when it only has safe characters, otherwise single-quoted (a quote inside becomes '\'').
    static func quotePath(_ path: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/._-+@%:,~")
        if !path.isEmpty, path.unicodeScalars.allSatisfy({ safe.contains($0) }) { return path }
        return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Adds paths to an attachment list: no duplicates, order kept, empty strings ignored.
    static func adding(_ paths: [String], to existing: [String]) -> [String] {
        var out = existing
        for p in paths where !p.isEmpty && !out.contains(p) { out.append(p) }
        return out
    }

    /// Directories claude should be allowed to read: the folder itself, or the parent of a file.
    static func readDirectories(for paths: [String], isDirectory: (String) -> Bool) -> [String] {
        var out: [String] = []
        for p in paths {
            let d = isDirectory(p) ? p : (p as NSString).deletingLastPathComponent
            if !d.isEmpty, !out.contains(d) { out.append(d) }
        }
        return out
    }

    // MARK: Prompt and arguments

    /// What is sent to claude: the typed text plus the attached paths as plain text (contents are never read by Pengu).
    static func buildPrompt(text: String, attachments: [String]) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > maxPromptCharacters { t = String(t.prefix(maxPromptCharacters)) }
        guard !attachments.isEmpty else { return t }
        let list = attachments.map { "- " + quotePath($0) }.joined(separator: "\n")
        let head = t.isEmpty ? "Please look at this:" : t
        return head + "\n\nAttached paths:\n" + list
    }

    /// Arguments for one chat turn. The first turn creates the session id, later turns resume it. Only read-only tools
    /// are allowed; user/project settings (and with them the hooks) are not loaded, so the chat does not show up as an
    /// agent session. The prompt goes after `--` so a prompt starting with "-" is never taken as a flag.
    static func arguments(prompt: String, sessionId: String, isFirstTurn: Bool, addDirs: [String]) -> [String] {
        var a = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                 "--setting-sources", "", "--allowedTools", "Read,Glob,Grep",
                 "--append-system-prompt", systemPrompt]
        a += isFirstTurn ? ["--session-id", sessionId] : ["--resume", sessionId]
        for d in addDirs { a += ["--add-dir", d] }
        a += ["--", prompt]
        return a
    }

    /// Where the claude CLI usually lives (a menu bar app does not inherit the shell PATH).
    static func cliCandidates(home: String) -> [String] {
        [home + "/.local/bin/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude",
         "/usr/local/bin/claude", home + "/.npm-global/bin/claude", home + "/.bun/bin/claude"]
    }

    static func searchPATH(home: String) -> String {
        [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
    }

    // MARK: Stream parsing

    enum StreamEvent: Equatable, Sendable {
        case session(String)
        case textDelta(String)
        /// A tool started (claude is reading something).
        case toolStart(String)
        case thinkingStart
        /// Complete assistant text of one message (used when no deltas arrived).
        case assistantText(String)
        case result(text: String, isError: Bool, sessionId: String?)
    }

    /// Parses one line of `--output-format stream-json`; nil for lines we do not care about (hooks, status, usage).
    static func parseStreamLine(_ line: String) -> StreamEvent? {
        let s = line.trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("{"), let data = s.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = o["type"] as? String else { return nil }
        switch type {
        case "system":
            if o["subtype"] as? String == "init", let id = o["session_id"] as? String { return .session(id) }
            return nil
        case "stream_event":
            guard let e = o["event"] as? [String: Any], let et = e["type"] as? String else { return nil }
            if et == "content_block_delta", let d = e["delta"] as? [String: Any],
               d["type"] as? String == "text_delta", let t = d["text"] as? String, !t.isEmpty { return .textDelta(t) }
            if et == "content_block_start", let b = e["content_block"] as? [String: Any] {
                if b["type"] as? String == "tool_use" { return .toolStart(b["name"] as? String ?? "tool") }
                if b["type"] as? String == "thinking" { return .thinkingStart }
            }
            return nil
        case "assistant":
            guard let m = o["message"] as? [String: Any], let c = m["content"] as? [[String: Any]] else { return nil }
            let text = c.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
            return text.isEmpty ? nil : .assistantText(text)
        case "result":
            let isError = o["is_error"] as? Bool ?? (o["subtype"] as? String).map { $0 != "success" } ?? false
            return .result(text: o["result"] as? String ?? "", isError: isError, sessionId: o["session_id"] as? String)
        default:
            return nil
        }
    }

    /// Short plain-English version of a CLI failure (stderr), for the error line in the card.
    static func friendlyError(stderr: String, exitCode: Int32) -> String {
        let e = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = e.lowercased()
        if low.contains("login") || low.contains("authenticat") || low.contains("401") || low.contains("not logged") {
            return "Claude Code is not logged in. Open Terminal, run `claude`, and sign in, then try again."
        }
        if e.isEmpty { return "Claude stopped unexpectedly (exit code \(exitCode))." }
        return String(e.suffix(400))
    }

    static let cliMissingMessage = "I can't find the Claude Code command (`claude`). Install Claude Code and sign in once in Terminal, then try again."

    // MARK: Reactions

    enum Phase { case sent, streaming, finished, failed }
    /// The existing reaction clip (Brain/Reactions) Pengu plays for each phase of a chat turn.
    static func reaction(for phase: Phase) -> String {
        switch phase {
        case .sent: return "thinking"
        case .streaming: return "typing"
        case .finished: return "love"
        case .failed: return "surprised"
        }
    }

    // MARK: Dictation

    /// The text to show while dictating: what was typed before plus the spoken text so far.
    static func mergeDictation(base: String, spoken: String) -> String {
        let s = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return base }
        if base.isEmpty || base.hasSuffix(" ") || base.hasSuffix("\n") { return base + s }
        return base + " " + s
    }
}

/// Splits a byte stream into lines (a chunk can end mid-line).
struct LineBuffer {
    private var pending = Data()
    mutating func feed(_ chunk: Data) -> [String] {
        pending.append(chunk)
        var lines: [String] = []
        while let nl = pending.firstIndex(of: 0x0A) {
            let lineData = pending[pending.startIndex..<nl]
            pending = Data(pending[(nl + 1)...])
            if let s = String(data: lineData, encoding: .utf8), !s.isEmpty { lines.append(s) }
        }
        return lines
    }
    mutating func flush() -> String? {
        defer { pending = Data() }
        guard !pending.isEmpty, let s = String(data: pending, encoding: .utf8) else { return nil }
        return s
    }
}
