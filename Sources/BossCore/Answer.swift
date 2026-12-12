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
    /// PIN in SAVED: the answer stays on top of the list. Optional so older state.json decodes.
    public var pinned: Bool?
    public var isPinned: Bool { pinned == true }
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

/// Validates `r` and saves it newest first. The same question (case and spacing ignored)
/// replaces its old answer and keeps its id (and pin), so a re-ask never leaves two cards.
/// There is no cap: answers stay until the user (or `boss answer --done`) dismisses them.
public func saveAnswer(_ r: AnswerRequest, into answers: [SavedAnswer], id: String, at: String)
    -> (answers: [SavedAnswer], id: String?, error: String?) {
    let q = (r.question ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let text = (r.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return (answers, nil, "question is empty") }
    guard !text.isEmpty else { return (answers, nil, "text is empty") }
    guard q.count <= answerMaxQuestion else { return (answers, nil, "question longer than \(answerMaxQuestion) chars") }
    guard text.count <= answerMaxText else { return (answers, nil, "text longer than \(answerMaxText) chars") }
    if let t = r.task, t < 1 { return (answers, nil, "task must be a Tasks.md number (1 or more)") }
    var rest = answers
    let old = rest.firstIndex { sameQuestion($0.question, q) }.map { rest.remove(at: $0) }
    var a = SavedAnswer(id: old?.id ?? id, question: q, text: text, task: r.task ?? old?.task, at: at)
    a.pinned = old?.pinned
    a.taskID = r.taskID ?? (r.task == nil ? old?.taskID : nil)
    return ([a] + rest, a.id, nil)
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

/// `boss answer --find`: the answers that match `query`, newest first, at most `limit`, so the manager
/// never has to pull every saved answer into its context.
public func findAnswers(_ answers: [SavedAnswer], query: String, limit: Int = 20) -> [SavedAnswer] {
    precondition(limit > 0)
    return Array(answers.lazy.filter { answerMatches($0, query: query) }.prefix(limit))
}

/// SAVED search: every word of `query` must be in the question or the answer (case ignored).
public func answerMatches(_ a: SavedAnswer, query: String) -> Bool {
    let hay = (a.question + "\n" + a.text).lowercased()
    return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains($0) }
}

/// SAVED groups in order: PINNED first, then one group per day, newest day first (answers stay newest first).
/// `day` names an answer's day (the view passes TODAY / YESTERDAY / a date).
public func answerGroups(_ answers: [SavedAnswer], day: (SavedAnswer) -> String) -> [(title: String, answers: [SavedAnswer])] {
    var out: [(title: String, answers: [SavedAnswer])] = []
    let pinned = answers.filter(\.isPinned)
    if !pinned.isEmpty { out.append(("PINNED", pinned)) }
    var at: [String: Int] = [:]   // one group per day even when the answers are out of order: titles are ids in the list
    for a in answers where !a.isPinned {
        let d = day(a)
        if let i = at[d] { out[i].answers.append(a) } else { at[d] = out.count; out.append((d, [a])) }
    }
    return out
}

extension SavedAnswer {
    /// The task a SAVED task chip filters on: the permanent ID, else the Tasks.md number.
    public var taskRef: String? { taskID ?? task.map(String.init) }
}

/// ⇧-click in SAVED: the ids from `anchor` to `id` in list order, both included; only `id`
/// when the anchor is not in the list (filtered away or dismissed).
public func idRange(_ ids: [String], from anchor: String?, to id: String) -> [String] {
    guard let j = ids.firstIndex(of: id) else { return [] }
    guard let a = anchor, let i = ids.firstIndex(of: a) else { return [id] }
    return Array(ids[min(i, j)...max(i, j)])
}

/// Bulk dismiss in SAVED: `answers` without `ids`, and what was removed with its index, for UNDO.
public func removeAnswers(_ ids: Set<String>, from answers: [SavedAnswer]) -> (kept: [SavedAnswer], removed: [(index: Int, answer: SavedAnswer)]) {
    var kept: [SavedAnswer] = [], removed: [(index: Int, answer: SavedAnswer)] = []
    for (i, a) in answers.enumerated() { if ids.contains(a.id) { removed.append((i, a)) } else { kept.append(a) } }
    return (kept, removed)
}

/// UNDO of a bulk dismiss: puts the answers back in newest-first order (by `at`), skipping ids saved again
/// in the meantime (a newer answer to the same question wins).
public func restoreAnswers(_ removed: [(index: Int, answer: SavedAnswer)], into answers: [SavedAnswer]) -> [SavedAnswer] {
    var out = answers
    for r in removed where !out.contains(where: { $0.id == r.answer.id || sameQuestion($0.question, r.answer.question) }) {
        // before the first answer older than it; ISO 8601 UTC strings sort as times
        out.insert(r.answer, at: out.firstIndex { $0.at < r.answer.at } ?? out.count)
    }
    return out
}

/// The SAVED chips: every answer, the pinned ones, or one task's (`SavedAnswer.taskRef`).
public enum AnswerFilter: Hashable, Sendable { case all, pinned, task(String) }

/// The SAVED list: the chip's answers that match the search, newest first.
public func filterAnswers(_ answers: [SavedAnswer], query: String, filter: AnswerFilter) -> [SavedAnswer] {
    let q = query.trimmingCharacters(in: .whitespaces)
    return answers.filter { a in
        switch filter {
        case .all: break
        case .pinned: guard a.isPinned else { return false }
        case .task(let ref): guard a.taskRef == ref else { return false }
        }
        return q.isEmpty || answerMatches(a, query: q)
    }
}

/// A chip whose answers are all gone (unpinned, dismissed) falls back to ALL, so the list never sits
/// empty under a chip that is no longer shown.
public func liveFilter(_ f: AnswerFilter, in answers: [SavedAnswer]) -> AnswerFilter {
    switch f {
    case .all: return .all
    case .pinned: return answers.contains(where: \.isPinned) ? f : .all
    case .task(let ref): return answers.contains { $0.taskRef == ref } ? f : .all
    }
}

/// "5m", "3h", "2d" from an answer's ISO time to `now`; "" when the time does not parse.
public func answerAge(_ at: String, now: Date) -> String {
    guard let d = try? Date(at, strategy: .iso8601) else { return "" }
    let m = max(0, Int(now.timeIntervalSince(d) / 60))
    if m < 60 { return "\(m)m" }
    if m < 60 * 24 { return "\(m / 60)h" }
    return "\(m / 60 / 24)d"
}

/// After a dismiss: the answer the reader moves to, the next listed one that stays (else the nearest one above);
/// nil when `current` is not being removed or nothing is left. `order` is the list as shown.
public func nextReader(after current: String?, in order: [String], removing ids: Set<String>) -> String? {
    guard let c = current, ids.contains(c), let i = order.firstIndex(of: c) else { return current }
    return (order[(i + 1)...] + order[..<i].reversed()).first { !ids.contains($0) }
}

/// PIN on several answers: pins them all, or unpins them all when every one is pinned already.
public func togglePins(_ ids: Set<String>, in answers: [SavedAnswer]) -> [SavedAnswer] {
    let pin = !answers.filter { ids.contains($0.id) }.allSatisfy(\.isPinned)
    return answers.map { a in
        guard ids.contains(a.id) else { return a }
        var b = a; b.pinned = pin ? true : nil; return b
    }
}

/// "09:05": an answer's ISO time as a 24-hour clock in `timeZone`, for rows under a past day's header
/// (where an age like "2d" would disagree with the header); "" when the time does not parse.
public func answerClock(_ at: String, timeZone: TimeZone = .current) -> String {
    guard let d = try? Date(at, strategy: .iso8601) else { return "" }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let c = cal.dateComponents([.hour, .minute], from: d)
    return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
}

/// The SAVED day header for an answer: TODAY, YESTERDAY, a date like "TUE 1 DEC", or EARLIER when the time does not parse.
public func answerDay(_ at: String, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
    guard let d = try? Date(at, strategy: .iso8601) else { return "EARLIER" }
    if calendar.isDate(d, inSameDayAs: now) { return "TODAY" }
    if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(d, inSameDayAs: y) { return "YESTERDAY" }
    var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale)
    // Another year gets its year, so headers (which are group keys) never merge two years' days.
    if calendar.component(.year, from: d) != calendar.component(.year, from: now) { style = style.year() }
    style.timeZone = calendar.timeZone
    return d.formatted(style).uppercased().replacingOccurrences(of: ",", with: "")
}
