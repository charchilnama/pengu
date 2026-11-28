import Foundation

// P1 contract: shared types between the hook transport (HookServer + pengu-hook helper),
// the event router / session store, the installer and the card UI. Owned by the integrator;
// agents code against it and propose changes in their reports.

// MARK: - Transport -> router

/// One message received from the pengu-hook helper.
struct HookMessage: Sendable {
    enum Kind: String, Sendable {
        /// Fire-and-forget hook event (SessionStart, UserPromptSubmit, PreToolUse, PostToolUse, Stop, ...).
        case event
        /// PermissionRequest: the helper waits for a decision (reply via HookResponder).
        case permission
        /// AskUserQuestion (PreToolUse matcher): the helper waits for answers.
        case question
        /// Claude Code status line (plan usage etc.).
        case statusLine
    }
    let kind: Kind
    /// The hook's JSON object as the agent sent it (Claude Code; Codex and Antigravity payloads are normalised in the router), plus `pengu_env` added by the helper:
    /// { term_program, term_session_id, iterm_session_id, bundle_id, cwd, tty, agent }.
    let payload: [String: any Sendable]
    /// Set for `.permission` and `.question`: the connection waiting for a reply.
    let requestId: UUID?
    let receivedAt: Date
}

/// Implemented by HookServer. Replies go back to the waiting helper exactly once.
@MainActor
protocol HookResponder: AnyObject {
    /// Permission decision for a `.permission` request.
    func respondPermission(_ requestId: UUID, decision: PermissionDecision)
    /// Answers for a `.question` request: question text -> chosen label(s) joined by ", ".
    func respondQuestion(_ requestId: UUID, answers: [String: String])
    /// Give up waiting (user chose "reply in terminal", card dismissed, session ended):
    /// the helper exits without a decision and Claude Code falls back to its own prompt.
    func release(_ requestId: UUID)
    /// True while the helper on the other end is still connected.
    func isWaiting(_ requestId: UUID) -> Bool
}

/// Implemented by AgentEventRouter. HookServer calls it on the main actor for every message,
/// and when a waiting helper disconnects on its own (Claude Code handled it elsewhere / timed out).
@MainActor
protocol HookMessageHandler: AnyObject {
    func handle(_ message: HookMessage)
    func requestAbandoned(_ requestId: UUID)
}

// MARK: - Model (router/store -> UI)

enum PermissionDecision: String, Sendable {
    case allow, deny
    /// Allow and remember (Claude Code's permission_suggestions are applied).
    case always
}

enum AgentKind: String, Sendable, CaseIterable {
    case claude, codex, antigravity, gemini, other
}

enum SessionPhase: String, Sendable {
    case idle, working, thinking, waitingPermission, waitingAnswer, finished, error
}

/// Where a session runs, for "jump to terminal".
struct SessionHost: Sendable, Equatable {
    var bundleId: String?
    var termProgram: String?
    var termSessionId: String?
    var itermSessionId: String?
    var tty: String?
}

struct AgentStep: Identifiable, Sendable, Equatable {
    enum Kind: String, Sendable { case read, edit, write, run, search, web, task, other }
    let id: UUID
    let date: Date
    let kind: Kind
    /// Short line for the list, e.g. "Edit App.swift  +12 -3" or "Run npm test".
    let title: String
    /// Optional longer text (full command, path).
    let detail: String?
    /// For edits/writes: the file diff (DiffEngine).
    let diff: FileDiff?
}

struct AgentSession: Identifiable, Sendable, Equatable {
    let id: String              // Claude Code session_id
    var agent: AgentKind
    var project: String         // cwd basename
    var cwd: String
    var phase: SessionPhase
    var steps: [AgentStep]      // newest last, capped (e.g. 200)
    var lastPrompt: String?
    var finalMessage: String?   // last assistant message on Stop
    var startedAt: Date
    var updatedAt: Date
    var host: SessionHost
}

struct PermissionRequest: Identifiable, Sendable, Equatable {
    let id: UUID                // == HookMessage.requestId
    let sessionId: String
    let tool: String            // Bash, Edit, Write, WebFetch, ...
    let summary: String         // command / file path / url
    let detail: String?         // full input, pretty
    let diff: FileDiff?         // for Edit/Write
    let canAlways: Bool         // permission_suggestions present
    let receivedAt: Date
}

struct QuestionRequest: Identifiable, Sendable, Equatable {
    struct Question: Sendable, Equatable {
        let header: String?
        let question: String
        let options: [Option]
        let multiSelect: Bool
    }
    struct Option: Sendable, Equatable {
        let label: String
        let description: String?
    }
    let id: UUID
    let sessionId: String
    let questions: [Question]
    let receivedAt: Date
}

// MARK: - Pet reactions (router -> brain/controller; P2 designs the full set)

extension Notification.Name {
    /// Posted by the store when something needs the user's attention (permission/question) or a session finishes/errors.
    /// userInfo["phase"] = SessionPhase.rawValue
    static let penguAgentAttention = Notification.Name("pengu.agentAttention")
}
