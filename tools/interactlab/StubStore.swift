import Foundation
import Combine

// Recording stub with the real SessionStore's API (interaction test only).
@MainActor var recorded: [String] = []
@MainActor final class SessionStore: ObservableObject {
    static let shared = SessionStore()
    @Published var sessions: [AgentSession] = []
    @Published var pendingPermissions: [PermissionRequest] = []
    @Published var pendingQuestions: [QuestionRequest] = []
    var overallPhase: SessionPhase { .idle }
    func decide(_ id: UUID, _ d: PermissionDecision) { recorded.append("decide:\(d.rawValue)") }
    func answer(_ id: UUID, answers: [String: String]) { recorded.append("answer:\(answers.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "|"))") }
    func replyInTerminal(_ id: UUID) { recorded.append("terminal") }
    func dismissFinished(sessionId: String) {}
    func jumpToTerminal(sessionId: String) {}
}
