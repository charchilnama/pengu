// Portions adapted from Coucou (MIT, © Louis Raillé) — see THIRD_PARTY_NOTICES.md.
import Foundation

// MARK: - AskUserQuestion model (Foundation-only, testable)

struct AskQuestionOption: Equatable, Sendable {
    var label: String
    var description: String
}

struct AskQuestionItem: Equatable, Sendable {
    var question: String               // full question text
    var header: String                 // <= 12 chars; section label
    var options: [AskQuestionOption]   // 2-4 choices
    var multiSelect: Bool

    /// True when at least one option carries a description (the card then lists options vertically).
    var hasDescriptions: Bool { options.contains { !$0.description.isEmpty } }
}

struct AskQuestion: Equatable, Sendable {
    var questions: [AskQuestionItem]   // 1-4 questions

    /// Parses `tool_input` of an AskUserQuestion call. Nil when malformed (caller falls back to the terminal).
    static func parse(toolInput: [String: Any]) -> AskQuestion? {
        guard let rawQs = toolInput["questions"] as? [[String: Any]],
              !rawQs.isEmpty, rawQs.count <= 4 else { return nil }
        var items: [AskQuestionItem] = []
        for raw in rawQs {
            guard let question = raw["question"] as? String, !question.isEmpty,
                  let rawOpts = raw["options"] as? [[String: Any]],
                  rawOpts.count >= 2, rawOpts.count <= 4 else { return nil }
            var opts: [AskQuestionOption] = []
            for opt in rawOpts {
                guard let label = opt["label"] as? String, !label.isEmpty else { return nil }
                opts.append(AskQuestionOption(label: label, description: opt["description"] as? String ?? ""))
            }
            let header = String((raw["header"] as? String ?? "").prefix(12))
            items.append(AskQuestionItem(question: question, header: header, options: opts,
                                         multiSelect: raw["multiSelect"] as? Bool ?? false))
        }
        return AskQuestion(questions: items)
    }

    /// selections[i] = labels chosen for question i. Single-select -> String, multi-select -> [String];
    /// unanswered questions are omitted.
    static func buildAnswers(questions: [AskQuestionItem], selections: [[String]]) -> [String: Any] {
        var answers: [String: Any] = [:]
        for (i, item) in questions.enumerated() {
            guard i < selections.count, !selections[i].isEmpty else { continue }
            answers[item.question] = item.multiSelect ? selections[i] as Any : selections[i][0] as Any
        }
        return answers
    }

    /// Transport form (HookResponder.respondQuestion): question text -> label(s) joined by ", ".
    static func flatten(_ answers: [String: Any]) -> [String: String] {
        var out: [String: String] = [:]
        for (q, v) in answers {
            if let s = v as? String { out[q] = s }
            else if let a = v as? [String] { out[q] = a.joined(separator: ", ") }
        }
        return out
    }

    /// Convenience: selections -> transport answers.
    static func transportAnswers(questions: [AskQuestionItem], selections: [[String]]) -> [String: String] {
        flatten(buildAnswers(questions: questions, selections: selections))
    }

    /// Contract model for the UI.
    func request(id: UUID, sessionId: String, receivedAt: Date) -> QuestionRequest {
        QuestionRequest(id: id, sessionId: sessionId, questions: questions.map { q in
            QuestionRequest.Question(
                header: q.header.isEmpty ? nil : q.header,
                question: q.question,
                options: q.options.map { .init(label: $0.label, description: $0.description.isEmpty ? nil : $0.description) },
                multiSelect: q.multiSelect)
        }, receivedAt: receivedAt)
    }
}
