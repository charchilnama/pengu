// Portions adapted from Coucou (MIT, © Louis Raillé) — see THIRD_PARTY_NOTICES.md.
import Foundation
import Combine

/// Live agent sessions and pending approvals. The card UI observes this; the router writes to it.
@MainActor
final class SessionStore: ObservableObject {
    static let shared = SessionStore()

    static let maxSessions = 20
    static let maxSteps = 200
    static let finishedLinger: TimeInterval = 600

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var pendingPermissions: [PermissionRequest] = []
    @Published private(set) var pendingQuestions: [QuestionRequest] = []

    /// Transport to answer waiting helpers. Set by the app at startup.
    weak var responder: HookResponder?

    private var finishedAt: [String: Date] = [:]
    private var pruneTimer: Timer?

    init() {
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.prune() }
        }
    }


    // MARK: - Derived

    /// waitingPermission > waitingAnswer > error > working/thinking > finished > idle.
    var overallPhase: SessionPhase {
        if !pendingPermissions.isEmpty { return .waitingPermission }
        if !pendingQuestions.isEmpty { return .waitingAnswer }
        let phases = sessions.map(\.phase)
        if phases.contains(.waitingPermission) { return .waitingPermission }
        if phases.contains(.waitingAnswer) { return .waitingAnswer }
        if phases.contains(.error) { return .error }
        if phases.contains(.working) { return .working }
        if phases.contains(.thinking) { return .thinking }
        if phases.contains(.finished) { return .finished }
        return .idle
    }

    func session(_ id: String) -> AgentSession? { sessions.first { $0.id == id } }

    // MARK: - UI actions

    func decide(_ id: UUID, _ d: PermissionDecision) {
        PenguLog.write("permission \(id.uuidString.prefix(8)): \(d.rawValue) (user click)")
        guard pendingPermissions.contains(where: { $0.id == id }) else { return }
        RecapRecorder.shared.notePermission(d, sessionId: pendingPermissions.first { $0.id == id }?.sessionId)   // Recap
        responder?.respondPermission(id, decision: d)
        removePending(id)
        if d == .deny { ReactionTrigger.denied.post() }   // automatic reactions (Brain/ReactionPolicy)
    }

    /// `answers`: question text -> label(s) joined by ", " (see AskQuestion.transportAnswers).
    func answer(_ id: UUID, answers: [String: String]) {
        guard pendingQuestions.contains(where: { $0.id == id }) else { return }
        responder?.respondQuestion(id, answers: answers)
        removePending(id)
    }

    /// "Reply in terminal": the helper exits without a decision and Claude Code asks itself.
    func replyInTerminal(_ id: UUID) {
        guard pendingPermissions.contains(where: { $0.id == id })
                || pendingQuestions.contains(where: { $0.id == id }) else { return }
        responder?.release(id)
        removePending(id)
    }

    func dismissFinished(sessionId: String) {
        guard let s = session(sessionId), s.phase == .finished || s.phase == .error else { return }
        removeSession(sessionId)
    }

    func jumpToTerminal(sessionId: String) {
        guard let s = session(sessionId) else { return }
        #if canImport(AppKit)
        TerminalJump.jump(to: s.host)
        #endif
    }

    // MARK: - Router API

    /// Creates the session if needed, applies `body`, bumps updatedAt, keeps order/cap.
    @discardableResult
    func upsert(sessionId: String, cwd: String?, agent: AgentKind?, host: SessionHost?, now: Date = Date(),
                _ body: (inout AgentSession) -> Void = { _ in }) -> AgentSession {
        var s: AgentSession
        if let i = sessions.firstIndex(where: { $0.id == sessionId }) {
            s = sessions[i]
        } else {
            let c = cwd ?? ""
            s = AgentSession(id: sessionId, agent: agent ?? .claude, project: Self.project(from: c), cwd: c,
                             phase: .idle, steps: [], lastPrompt: nil, finalMessage: nil,
                             startedAt: now, updatedAt: now, host: host ?? SessionHost())
        }
        if let c = cwd, !c.isEmpty, c != s.cwd { s.cwd = c; s.project = Self.project(from: c) }
        if let a = agent { s.agent = a }
        if let h = host { s.host = Self.merged(s.host, h) }
        let before = s.phase
        body(&s)
        s.updatedAt = now
        if s.steps.count > Self.maxSteps { s.steps.removeFirst(s.steps.count - Self.maxSteps) }
        if s.phase == .finished || s.phase == .error {
            if finishedAt[s.id] == nil || before != s.phase { finishedAt[s.id] = now }
        } else {
            finishedAt[s.id] = nil
        }
        if let i = sessions.firstIndex(where: { $0.id == sessionId }) { sessions[i] = s } else { sessions.append(s) }
        reorder()
        prune(now: now)
        return s
    }

    func removeSession(_ id: String) {
        sessions.removeAll { $0.id == id }
        finishedAt[id] = nil
    }

    func addPermission(_ p: PermissionRequest) {
        pendingPermissions.append(p)
        setWaiting(p.sessionId, .waitingPermission)
        post(.waitingPermission, sessionId: p.sessionId)
    }

    func addQuestion(_ q: QuestionRequest) {
        pendingQuestions.append(q)
        setWaiting(q.sessionId, .waitingAnswer)
        post(.waitingAnswer, sessionId: q.sessionId)
    }

    /// Removes a pending permission/question without answering (caller releases if needed).
    @discardableResult
    func removePending(_ id: UUID) -> String? {
        var sid: String?
        if let i = pendingPermissions.firstIndex(where: { $0.id == id }) { sid = pendingPermissions.remove(at: i).sessionId }
        else if let i = pendingQuestions.firstIndex(where: { $0.id == id }) { sid = pendingQuestions.remove(at: i).sessionId }
        if let sid { clearWaiting(sid) }
        return sid
    }

    /// `sessionId`: the session the event belongs to. Finished / needs-you events carry the display id of the screen
    /// that session's terminal is on ("screen"), so only the penguin on that screen reacts and shows the card.
    func post(_ phase: SessionPhase, sessionId: String? = nil) {
        var info: [String: Any] = ["phase": phase.rawValue]
        #if canImport(AppKit)
        if let sessionId, phase != .error, let s = session(sessionId), let id = SessionScreens.displayID(for: s) {
            info["screen"] = UInt32(id)
        }
        #endif
        NotificationCenter.default.post(name: .penguAgentAttention, object: nil, userInfo: info)
    }

    /// Drops finished sessions older than 10 min and enforces the cap.
    func prune(now: Date = Date()) {
        for (id, t) in finishedAt where now.timeIntervalSince(t) > Self.finishedLinger { removeSession(id) }
        while sessions.count > Self.maxSessions {
            // Oldest finished first, else the oldest overall (sessions are newest-first).
            if let i = sessions.lastIndex(where: { $0.phase == .finished || $0.phase == .error }) {
                finishedAt[sessions[i].id] = nil; sessions.remove(at: i)
            } else {
                finishedAt[sessions[sessions.count - 1].id] = nil; sessions.removeLast()
            }
        }
    }

    // MARK: - Helpers

    private func reorder() { sessions.sort { $0.updatedAt > $1.updatedAt } }

    private func setWaiting(_ sid: String, _ phase: SessionPhase) {
        upsert(sessionId: sid, cwd: nil, agent: nil, host: nil) { $0.phase = phase }
    }

    /// After a pending item is gone, a waiting session goes back to working unless something else is pending.
    private func clearWaiting(_ sid: String) {
        guard let s = session(sid), s.phase == .waitingPermission || s.phase == .waitingAnswer else { return }
        let next: SessionPhase? =
            pendingPermissions.contains { $0.sessionId == sid } ? .waitingPermission :
            pendingQuestions.contains { $0.sessionId == sid } ? .waitingAnswer : nil
        upsert(sessionId: sid, cwd: nil, agent: nil, host: nil) { $0.phase = next ?? .working }
    }

    static func project(from cwd: String) -> String {
        let n = URL(fileURLWithPath: cwd).lastPathComponent
        return cwd.isEmpty || n.isEmpty || n == "/" ? "Session" : n
    }

    private static func merged(_ a: SessionHost, _ b: SessionHost) -> SessionHost {
        SessionHost(bundleId: b.bundleId ?? a.bundleId, termProgram: b.termProgram ?? a.termProgram,
                    termSessionId: b.termSessionId ?? a.termSessionId,
                    itermSessionId: b.itermSessionId ?? a.itermSessionId, tty: b.tty ?? a.tty)
    }
}
