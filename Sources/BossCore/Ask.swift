import Foundation

/// `boss ask`: a question from the manager pinned under Q&A > QUESTIONS until
/// Alex answers it, the manager clears it, or the task it is linked to is answered.
public struct OpenQuestion: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let question: String
    public let options: [String]
    /// Tasks.md number, checked against `taskTitle` because numbers shift when Tasks.md is reordered.
    public let task: Int?
    /// The task's title when asked: a moved number then no longer matches the wrong task.
    public var taskTitle: String?
    /// Team whose tile answer also closes this (`--team`, else the task's team when asked).
    public var team: String?
    /// The task's permanent ID (Tasks.md ` ^tXXXX`), set when pinned; older pins get it from `migrateAskLinks`.
    public var taskID: String?
    /// `--followup <id>`: the earlier question this one re-asks after Alex answered it with a question.
    public var followup: String?
    /// Alex's reply to that earlier question (nil when the app no longer knew it), shown as "You asked".
    public var asked: String?
    /// `--note`: the manager's answer to Alex's question (shown as "Answer"), or context for a new one (shown as "Note").
    public var note: String?
    public init(id: String, question: String, options: [String], task: Int?, taskTitle: String? = nil, team: String? = nil) {
        self.id = id; self.question = question; self.options = options; self.task = task; self.taskTitle = taskTitle
        self.team = team
    }

    /// True for the task this question was linked to: by ID, else (legacy pins) number and title when known.
    public func isLinked(to t: TaskItem) -> Bool {
        if let taskID { return t.key == taskID }
        return task == t.number && (taskTitle == nil || taskTitle == t.title)
    }
    /// How messages name the task: ID, else the legacy number.
    var taskRef: String? { taskID ?? task.map(String.init) }
}

/// Body of POST /api/ask (`--done` uses `done` alone).
public struct AskRequest: Codable, Sendable {
    public var question: String?
    public var options: [String]?
    public var task: Int?
    /// `--task <id>`: the task's permanent ID (`task` is the legacy position).
    public var taskID: String?
    public var team: String?
    public var done: String?
    /// `--from-queue <n>`: the app builds the question from email-watch queue.jsonl line n.
    public var fromQueue: Int?
    /// `--later <n>`: re-pin line n after a Later answer (`--from-queue` skips lines the app already pinned).
    public var again: Bool?
    /// `--followup <id>`: re-asks question <id>, which Alex answered with a question of his own.
    public var followup: String?
    /// `--note`: the manager's answer to Alex's question (with `--followup`), else context for a new question.
    public var note: String?
    public init(question: String? = nil, options: [String]? = nil, task: Int? = nil, team: String? = nil, done: String? = nil) {
        self.question = question; self.options = options; self.task = task; self.team = team; self.done = done
    }
}

public let askMaxQuestion = 4000
public let askMaxOpen = 20
/// Email pins (queue pump, `--from-queue`) stop here, so the last slots stay free for mgr and teams.
public let askMaxOpenEmail = 15
public let askMaxOptions = 8
/// Answered pins whose reply is kept for `--followup` (oldest dropped first).
public let askMaxReplies = 20

/// `replies` with Alex's reply to Q`id` added, keeping the newest `askMaxReplies` (ids count up).
public func keepReply(_ replies: [String: String], id: String, reply: String) -> [String: String] {
    var r = replies
    r[id] = String(reply.prefix(askMaxQuestion))
    let old = r.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }.dropLast(askMaxReplies)
    for k in old { r[k] = nil }
    return r
}

/// `"a | b|c"` -> ["a", "b", "c"]; empty pieces dropped.
public func parseAskOptions(_ s: String) -> [String] {
    s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

/// `"Label::why"` -> ("Label", "why"); no `::` -> (o, ""). The label is the answer that gets sent;
/// the explanation is shown under it on the option card. Applies to `--options` and `- [ ]` lines.
public func splitOption(_ o: String) -> (label: String, explain: String) {
    guard let r = o.range(of: "::") else { return (o, "") }
    let label = o[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
    let explain = o[r.upperBound...].trimmingCharacters(in: .whitespaces)
    return label.isEmpty ? (o, "") : (label, explain)
}

/// Validates a new question; nil error means `q` is ready to append.
public func newQuestion(_ r: AskRequest, id: String, open: Int, limit: Int = askMaxOpen) -> (q: OpenQuestion?, error: String?) {
    let text = (r.question ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return (nil, "question is empty") }
    guard text.count <= askMaxQuestion else { return (nil, "question longer than \(askMaxQuestion) chars") }
    guard open < limit else { return (nil, "\(limit) questions already open; clear some with boss ask --done <id>") }
    var options: [String] = []   // deduped: each one is a button keyed by its text
    for o in (r.options ?? []).map({ $0.trimmingCharacters(in: .whitespaces) }) where !o.isEmpty && !options.contains(o) {
        options.append(o)
    }
    guard options.count <= askMaxOptions else { return (nil, "at most \(askMaxOptions) options") }
    if let t = r.task, t < 1 { return (nil, "task must be a Tasks.md number (1 or more)") }
    let team = r.team?.trimmingCharacters(in: .whitespaces)
    var q = OpenQuestion(id: id, question: text, options: options, task: r.task, team: team?.isEmpty == false ? team : nil)
    let note = r.note?.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (note?.count ?? 0) <= askMaxQuestion else { return (nil, "note longer than \(askMaxQuestion) chars") }
    if let f = r.followup?.trimmingCharacters(in: CharacterSet(charactersIn: " Qq#:")), !f.isEmpty {
        q.followup = f
    }
    q.note = note?.isEmpty == false ? note : nil
    return (q, nil)
}

/// Legacy pins (position only) get the ID of the task they meant: the one with their title, else
/// the one at their position. Pins with an ID, or whose task is gone, are left as they are.
public func migrateAskLinks(_ asks: [OpenQuestion], tasks: [TaskItem]) -> [OpenQuestion] {
    asks.map { q in
        guard q.taskID == nil, let n = q.task else { return q }
        let t = q.taskTitle.flatMap { title in tasks.first { $0.title == title } }
            ?? (q.taskTitle == nil ? tasks.first { $0.number == n } : nil)
        var m = q
        m.taskID = t?.key
        return m
    }
}

/// Pins as (title, ID) pairs for `assignTaskIDs(previous:)`: on launch there is no previous parse, so a
/// token dropped while the app was closed gets its pinned task's ID back instead of a new one.
public func pinnedTasks(_ asks: [OpenQuestion]) -> [TaskItem] {
    asks.compactMap { q in
        guard let k = q.taskID, let title = q.taskTitle else { return nil }
        return TaskItem(id: 0, status: .waiting, title: title, team: nil, dir: nil, waiting: nil, number: 0, key: k)
    }
}

/// Typed into the manager when Alex answers `q` in the app. Carries the question (trimmed),
/// because a question can outlive the manager session that asked it.
public func askAnswerMessage(_ q: OpenQuestion, _ text: String) -> String {
    var asked = typedAnswer(q.question) ?? ""
    if asked.count > 200 { asked = String(asked.prefix(200)) + "…" }
    let task = q.taskRef.map { ", task \($0)" } ?? ""
    let reply = typedAnswer(text) ?? ""
    // Not on email pins: there a "?" is usually text for the reply to the sender.
    let hint = reply.hasSuffix("?") && !q.question.hasPrefix("[mail ")
        ? " (ends in ?: if it is a question for you, answer it, then re-pin with boss ask --question \"...\" --followup \(q.id) --note '<your answer>')" : ""
    return "[BOSS] ANSWER Q\(q.id) (\"\(asked)\"\(task)): \(reply)\(hint)"
}

/// Questions an answer in `team`'s tile closes: linked to that team, or to a task that team runs,
/// and only when the pin carries the NEEDS-HUMAN text that was answered. A "yes" to one tile question
/// must not close the team's other, unrelated pins.
public func asksClosed(byTeam team: String, needsHuman: String?, asks: [OpenQuestion], tasks: [TaskItem]) -> [OpenQuestion] {
    // The whole text, or its first line: options or context the team wrote under it are not in the pin's question.
    guard let nh = needsHuman else { return [] }
    let first = nh.split(whereSeparator: \.isNewline).first(where: { !$0.allSatisfy(\.isWhitespace) }).map(String.init) ?? nh
    let theirs = tasks.filter { $0.team == team }
    return asks.filter { q in
        (q.team == team || theirs.contains { q.isLinked(to: $0) })
            && (pinMatches(q.question, needsHuman: nh) || pinMatches(q.question, needsHuman: first))
    }
}

/// The pin's question holds the tile's NEEDS-HUMAN text, ignoring case, spacing and punctuation.
/// Only that way round: a short pin found inside a longer, unrelated tile question must stay open.
/// Under 12 letters (e.g. "Needs your input") never matches: too easy to hit by chance.
public func pinMatches(_ pin: String, needsHuman: String) -> Bool {
    func norm(_ s: String) -> String {
        s.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }
    let a = norm(pin), b = norm(needsHuman)
    guard b.filter({ $0 != " " }).count >= 12, b != norm("Needs your input") else { return false }
    return a.contains(b)
}

/// Pins a status change of a task from `from` to `new` closes, and the linked ones it keeps open.
/// Only a change to done or cancelled closes (from any other status): a [?] task going back to [/] or [ ] has not been answered.
/// A pin linked by team alone closes only when the task was running or waiting (not a backlog line)
/// and no other task on that team is running or waiting.
public func asksForTaskChange(from: TaskStatus?, to new: TaskItem, asks: [OpenQuestion], tasks: [TaskItem]) -> (close: [OpenQuestion], keep: [OpenQuestion]) {
    let linked = asks.filter { q in q.isLinked(to: new) || (new.team != nil && q.team == new.team && q.taskRef == nil) }
    let finished: (TaskStatus?) -> Bool = { $0 == .done || $0 == .cancelled }
    guard from != nil, !finished(from), finished(new.status) else { return ([], linked) }
    let sameTeamOpen = tasks.contains { t in
        t.team == new.team && (t.status == .running || t.status == .waiting) && !(t.key != nil ? t.key == new.key : t.title == new.title)
    }
    let close = linked.filter { q in q.isLinked(to: new) || (!sameTeamOpen && (from == .running || from == .waiting)) }
    return (close, linked.filter { q in !close.contains { $0.id == q.id } })
}

/// `boss task` reply lines naming the linked pins the edit closes or leaves open.
public func taskPinNotes(_ r: (close: [OpenQuestion], keep: [OpenQuestion])) -> [String] {
    func short(_ q: OpenQuestion) -> String { let t = typedAnswer(q.question) ?? ""; return t.count > 80 ? String(t.prefix(80)) + "…" : t }
    return r.close.map { "closes Q\($0.id) (unanswered): \(short($0))" } + r.keep.map { "keeps Q\($0.id) open: \(short($0))" }
}

/// Typed into the manager when a pinned question closes because Alex answered in the team's tile.
public func askClosedInTileMessage(_ q: OpenQuestion, team: String, answer: String) -> String {
    var a = typedAnswer(answer) ?? ""
    if a.count > 300 { a = String(a.prefix(300)) + "…" }
    return "[BOSS] Q\(q.id) closed: answered in \(team) tile: \(a)"
}

/// Typed into the manager when a pinned question closes because its task was set done or cancelled.
public func askClosedTaskMessage(_ q: OpenQuestion, task: TaskItem) -> String {
    "[BOSS] Q\(q.id) closed: unanswered, task \(task.ref) \"\(typedAnswer(task.title) ?? "")\" set \(task.status == .cancelled ? "cancelled" : "done")"
}

/// A prompt Alex typed into a team tile, as opposed to app or manager text typed there.
public func isUserPrompt(_ prompt: String?) -> Bool {
    guard let p = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return false }
    // ponytail: prefix heuristic; app lines start [BOSS] or /, wrapped peer messages start <.
    return !p.hasPrefix("[BOSS]") && !p.hasPrefix("/") && !p.hasPrefix("<")
}

/// One question of an AskUserQuestion call, for the click-to-answer card.
public struct AskPrompt: Equatable, Sendable {
    public let question: String
    public let multi: Bool
    public let options: [String]
    /// Each option's description ("" when none), same order as `options`.
    public var notes: [String] = []
}

/// The questions in an AskUserQuestion tool input; empty when it has none we can show.
public func askPrompts(_ input: JSONValue?) -> [AskPrompt] {
    guard case .array(let qs)? = input?["questions"] else { return [] }
    return qs.compactMap { q in
        guard let text = q["question"]?.string else { return nil }
        guard case .array(let opts)? = q["options"] else { return AskPrompt(question: text, multi: false, options: []) }
        let labeled = opts.filter { $0["label"]?.string != nil }
        return AskPrompt(question: text, multi: q["multiSelect"] == .bool(true), options: labeled.map { $0["label"]!.string! },
                         notes: labeled.map { $0["description"]?.string ?? "" })
    }
}

/// The tool input with Alex's answers added: Claude Code then skips its terminal selector
/// and hands the model "question → answer" (checked against Claude Code 2.x).
public func askAnswered(_ input: JSONValue, _ answers: [String: String]) -> JSONValue {
    guard case .object(var o) = input else { return input }
    o["answers"] = .object(answers.mapValues { .string($0) })
    return .object(o)
}

