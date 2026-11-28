import Combine
import Foundation

/// State of the chat with Claude: messages for this app session, the input text, attached paths, the running turn.
@MainActor
final class ChatModel: ObservableObject {
    static let shared = ChatModel()

    @Published private(set) var messages: [ChatMessage] = []
    @Published var input = ""
    @Published private(set) var attachments: [String] = []
    @Published private(set) var isSending = false
    /// What Claude is doing right now ("Reading ...", "Thinking"), shown while waiting.
    @Published private(set) var activity = ""
    let dictation = Dictation()

    private var sessionId = UUID().uuidString.lowercased()
    private var turns = 0
    private var runner: ClaudeRunner?
    private var cliPath: String?
    private var typingStarted = false

    private init() {}

    var canSend: Bool {
        !isSending && !(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty)
    }

    func addAttachments(_ paths: [String]) { attachments = ChatLogic.adding(paths, to: attachments) }
    func removeAttachment(_ path: String) { attachments.removeAll { $0 == path } }

    /// Starts over: new Claude session, empty list.
    func newChat() {
        cancel()
        dictation.stop()
        messages = []
        attachments = []
        input = ""
        sessionId = UUID().uuidString.lowercased()
        turns = 0
    }

    func cancel() {
        runner?.cancel()
    }

    func send() {
        guard canSend else { return }
        dictation.stop()
        let text = input
        let paths = attachments
        input = ""
        attachments = []
        append(ChatMessage(role: .user, text: text.trimmingCharacters(in: .whitespacesAndNewlines), attachments: paths))
        let prompt = ChatLogic.buildPrompt(text: text, attachments: paths)
        let dirs = ChatLogic.readDirectories(for: paths) { p in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: p, isDirectory: &isDir) && isDir.boolValue
        }
        isSending = true
        activity = "Thinking"
        typingStarted = false
        react(.sent)
        let reply = ChatMessage(role: .assistant, text: "")
        append(reply)
        let replyId = reply.id
        let first = turns == 0
        let sid = sessionId
        let r = ClaudeRunner()
        runner = r
        let (stream, cont) = AsyncStream.makeStream(of: ChatLogic.StreamEvent.self)
        // Events are consumed in order on the main actor.
        let consumer = Task { [weak self] in
            for await ev in stream { self?.handle(ev, replyId: replyId) }
        }
        Task { [weak self] in
            let cached = self?.cliPath
            let found: String?
            if let cached { found = cached } else { found = await ClaudeRunner.locateCLI() }
            guard let path = found else {
                cont.finish()
                await consumer.value
                self?.finish(replyId: replyId, error: ChatLogic.cliMissingMessage)
                return
            }
            self?.cliPath = path
            let args = ChatLogic.arguments(prompt: prompt, sessionId: sid, isFirstTurn: first, addDirs: dirs)
            let outcome = await r.run(executable: path, arguments: args) { cont.yield($0) }
            cont.finish()
            await consumer.value
            guard let self else { return }
            switch outcome {
            case .finished: self.finish(replyId: replyId, error: nil)
            case .cancelled: self.finish(replyId: replyId, error: nil, cancelled: true)
            case .cliMissing: self.finish(replyId: replyId, error: ChatLogic.cliMissingMessage)
            case .failed(let msg): self.finish(replyId: replyId, error: msg)
            }
        }
    }

    // MARK: Stream

    private func handle(_ event: ChatLogic.StreamEvent, replyId: UUID) {
        switch event {
        case .session: turns = max(turns, 1)      // the session exists now: later turns resume it
        case .textDelta(let t):
            updateReply(replyId) { $0.text += t }
            activity = ""
            if !typingStarted { typingStarted = true; react(.streaming) }
        case .assistantText(let t):
            // Only used when no deltas arrived for this message.
            updateReply(replyId) { if $0.text.isEmpty { $0.text = t } }
        case .toolStart(let name): activity = "Using \(name)"
        case .thinkingStart: activity = "Thinking"
        case .result(let text, let isError, _):
            if isError {
                failedResult = text.isEmpty ? "Claude reported an error." : text
            } else {
                updateReply(replyId) { if $0.text.isEmpty { $0.text = text } }
            }
        }
    }

    private var failedResult: String?

    private func finish(replyId: UUID, error: String?, cancelled: Bool = false) {
        isSending = false
        activity = ""
        runner = nil
        let err = error ?? failedResult
        failedResult = nil
        if let idx = messages.firstIndex(where: { $0.id == replyId }), messages[idx].text.isEmpty {
            messages.remove(at: idx)          // nothing was said: drop the empty bubble
        }
        if cancelled { return }
        if let err {
            append(ChatMessage(role: .error, text: err))
            react(.failed)
        } else {
            react(.finished)
        }
    }

    private func append(_ m: ChatMessage) { messages = ChatLogic.trimmed(messages + [m]) }

    private func updateReply(_ id: UUID, _ change: (inout ChatMessage) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        var m = messages[i]
        change(&m)
        messages[i] = m
    }

    private func react(_ phase: ChatLogic.Phase) {
        PetController.shared.playReaction(named: ChatLogic.reaction(for: phase))
    }
}
