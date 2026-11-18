import Foundation

/// `boss answer`: a factual answer the manager gave the user in chat, saved in the Q&A tab
/// until the user dismisses it, so they never have to ask again.
public struct SavedAnswer: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var question: String
    /// Markdown.
    public var text: String
    public var task: Int?
    /// The task's permanent ID, when linked with `--task <id>`.
    public var taskID: String?
    /// ISO 8601, when saved or last replaced.
    public var at: String
    public init(id: String, question: String, text: String, task: Int? = nil, at: String) {
        self.id = id; self.question = question; self.text = text; self.task = task; self.at = at
    }
}

/// Body of POST /api/answer (`--done` uses `done` alone).
public struct AnswerRequest: Codable, Sendable {
    public var question: String?
    public var text: String?
    public var task: Int?
    public var taskID: String?
    public var done: String?
    public init(question: String? = nil, text: String? = nil, task: Int? = nil, done: String? = nil) {
        self.question = question; self.text = text; self.task = task; self.done = done
    }
}

public let answerMaxQuestion = 500
public let answerMaxText = 8000
public let answerMaxSaved = 50

/// Validates `r` and saves it newest first. The same question (case and spacing ignored)
/// replaces its old answer and keeps its id, so a re-ask never leaves two cards. At the cap
/// the oldest answer is retired (`retired`), so a new answer is never refused.
public func saveAnswer(_ r: AnswerRequest, into answers: [SavedAnswer], id: String, at: String)
    -> (answers: [SavedAnswer], id: String?, error: String?, retired: String?) {
    let q = (r.question ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let text = (r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return (answers, nil, "question is empty", nil) }
    guard !text.isEmpty else { return (answers, nil, "text is empty", nil) }
    guard q.count <= answerMaxQuestion else { return (answers, nil, "question longer than \(answerMaxQuestion) chars", nil) }
    guard text.count <= answerMaxText else { return (answers, nil, "text longer than \(answerMaxText) chars", nil) }
    if let t = r.task, t < 1 { return (answers, nil, "task must be a Tasks.md number (1 or more)", nil) }
    var rest = answers
    let old = rest.firstIndex { sameQuestion($0.question, q) }.map { rest.remove(at: $0) }
    // Newest first, so the last one is the least recently saved.
    let retired = old == nil && rest.count >= answerMaxSaved ? rest.removeLast().id : nil
    var a = SavedAnswer(id: old?.id ?? id, question: q, text: text, task: r.task ?? old?.task, at: at)
    a.taskID = r.taskID ?? (r.task == nil ? old?.taskID : nil)
    return ([a] + rest, a.id, nil, retired)
}

func sameQuestion(_ a: String, _ b: String) -> Bool {
    func key(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "?" }).joined(separator: " ")
    }
    return key(a) == key(b)
}

/// Web links in `text`, in order, once each: each gets its own COPY row on the card.
public func answerLinks(_ text: String) -> [String] {
    guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
    var out: [String] = []
    for m in d.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let u = m.url, u.scheme == "http" || u.scheme == "https" else { continue }
        if !out.contains(u.absoluteString) { out.append(u.absoluteString) }
    }
    return out
}
