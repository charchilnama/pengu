import Foundation
import Combine

// Stub with the same API as Sources/Pengu/Agents/SessionStore.swift, for the offscreen harness only.
@MainActor final class SessionStore: ObservableObject {
    static let shared = SessionStore()
    @Published var sessions: [AgentSession] = []
    @Published var pendingPermissions: [PermissionRequest] = []
    @Published var pendingQuestions: [QuestionRequest] = []
    var overallPhase: SessionPhase { .idle }
    func decide(_ id: UUID, _ d: PermissionDecision) {}
    func answer(_ id: UUID, answers: [String: String]) {}
    func replyInTerminal(_ id: UUID) {}
    func dismissFinished(sessionId: String) {}
    func jumpToTerminal(sessionId: String) {}
}
