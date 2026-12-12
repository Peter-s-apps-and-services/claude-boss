import Foundation

/// Task status, stored as the checkbox character in the vault's Tasks.md.
/// `/` and `-` follow the Obsidian Tasks plugin convention so the file still
/// renders sensibly in Obsidian; `?` is ours for "waiting on Alex".
public enum TaskStatus: Character, CaseIterable, Sendable {
    case todo = " "
    case running = "/"
    case waiting = "?"
    case done = "x"
    case cancelled = "-"
}

public struct TaskItem: Equatable, Sendable, Identifiable {
    public let id: Int          // line number: stable enough between reloads, never persisted
    public let status: TaskStatus
    public let title: String
    public let team: String?
    public let dir: String?
    /// Optional 4th field `waiting: <who> - <what>`; shown on [?] rows.
    public let waiting: Waiting?
    /// 1-based position among the file's tasks, which is also their priority order.
    /// Set once at parse time so every filter tab shows the same number for a task.
    public let number: Int
    /// Permanent ID from the line's ` ^tXXXX` token (Obsidian block-ID style); nil until the app assigns one.
    public var key: String? = nil
    /// What messages and `--task` use: the ID, else the position.
    public var ref: String { key ?? String(number) }
}

/// ` ^t` + 4 base36 chars, anywhere on the line (notes may be appended after it); the last one counts.
// ponytail: Regex is not Sendable; this one is immutable.
nonisolated(unsafe) let taskKeyToken = /(?:^|\s)\^(t[0-9a-z]{4})(?=\s|$)/

/// The task's ID token and the line without it.
func splitTaskKey(_ s: String) -> (key: String?, rest: String) {
    guard let m = s.matches(of: taskKeyToken).last else { return (nil, s) }
    var rest = s
    rest.replaceSubrange(m.range, with: "")
    return (String(m.1), rest)
}

/// `--task` value: digits = position (legacy), else an ID (a leading ^ is fine).
public func findTask(_ ref: String, in items: [TaskItem]) -> TaskItem? {
    let r = ref.trimmingCharacters(in: .whitespaces).lowercased()
    if let n = Int(r) { return items.first { $0.number == n } }
    let k = r.hasPrefix("^") ? String(r.dropFirst()) : r
    return items.first { $0.key == k }
}

/// `text` with an ID token added (last on the line) to every task line without one, and a fresh ID
/// for the 2nd+ copy of a duplicated ID. A line whose token was lost gets its title's ID from `previous`.
/// Nil when nothing changes, so the reload this write triggers does not write again.
public func assignTaskIDs(_ text: String, previous: [TaskItem] = [],
                          mint: () -> String = { "t" + String((0..<4).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! }) }) -> String? {
    // ponytail: "\r\n" is one Character, so parseTasks already reads a CRLF file as one line; leave it alone.
    guard !text.contains("\r\n") else { return nil }
    let items = parseTasks(text).items
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    // ponytail: "never reuse" = not reused while in the file; a deleted task's ID could be re-minted (1 in 1.6M).
    var taken = Set(lines.flatMap { $0.matches(of: taskKeyToken).map { String($0.1) } })
    // Which line keeps each ID: the one with the title it had before (a copy pasted above the
    // original must not take it), else the first. Reversed: of two exact copies, the first wins.
    var owner: [String: Int] = [:]
    for t in items { if let k = t.key, owner[k] == nil { owner[k] = t.id } }
    for t in items.reversed() {
        if let k = t.key, previous.contains(where: { $0.key == k && $0.title == t.title }) { owner[k] = t.id }
    }
    var changed = false
    for t in items {
        if let k = t.key, owner[k] == t.id { continue }
        var key = previous.first { $0.title == t.title && $0.key != nil }?.key
        if key.map({ taken.contains($0) }) ?? true {
            repeat { key = mint() } while taken.contains(key!)
        }
        taken.insert(key!)
        var line = lines[t.id - 1]
        if t.key != nil { line = splitTaskKey(line).rest }   // duplicate: drop the copied token
        while line.last?.isWhitespace == true { line.removeLast() }
        lines[t.id - 1] = line + " ^" + key!
        changed = true
    }
    return changed ? lines.joined(separator: "\n") : nil
}

/// Adds missing IDs to Tasks.md in place. Re-reads right before writing and skips the write when the
/// file changed meanwhile (mgr, teams and Obsidian edit it too): the next reload tries again.
/// `beforeWrite` is a test hook. True when IDs were written.
@discardableResult
public func writeTaskIDs(_ path: String, previous: [TaskItem] = [], beforeWrite: () -> Void = {}) throws -> Bool {
    precondition(path.hasPrefix("/"))
    let fd = open(path, O_RDWR | O_CLOEXEC)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    let data = try h.readToEnd() ?? Data()
    guard let text = String(data: data, encoding: .utf8), let new = assignTaskIDs(text, previous: previous) else { return false }
    beforeWrite()
    try h.seek(toOffset: 0)
    guard try h.readToEnd() ?? Data() == data else { return false }   // edited meanwhile: skip
    let out = Data(new.utf8)
    try h.seek(toOffset: 0)
    try h.write(contentsOf: out)
    try h.truncate(atOffset: UInt64(out.count))
    try h.synchronize()
    return true
}

public struct Waiting: Equatable, Sendable {
    public let who: String
    public let what: String
    public var text: String { what.isEmpty ? who : "\(who) - \(what)" }
}

/// Parses the text after `waiting:`. Nil when there is no who.
public func parseWaiting(_ field: String) -> Waiting? {
    let body = field.dropFirst("waiting:".count).trimmingCharacters(in: .whitespaces)
    guard !body.isEmpty else { return nil }
    guard let r = body.range(of: " - ") else { return Waiting(who: body, what: "") }
    let who = body[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
    let what = body[r.upperBound...].trimmingCharacters(in: .whitespaces)
    return who.isEmpty ? nil : Waiting(who: who, what: what)
}

public struct TaskParse: Sendable {
    public var items: [TaskItem] = []
    public init() {}
    public var badLines: [Int] = []   // checkbox lines we could not read; surfaced, never silently dropped
}

/// Parses lines of the form `- [s] Title | team | ~/project/dir | waiting: who - what` (last field only for [?]).
/// Team and dir are optional. Non-checkbox lines (headings, notes) are ignored on purpose:
/// the file is also a human document.
public func parseTasks(_ text: String) -> TaskParse {
    var out = TaskParse()
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    for (index, raw) in lines.enumerated() {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("- [") else { continue }
        let chars = Array(line)
        guard chars.count >= 6, chars[4] == "]", chars[5] == " " else {
            out.badLines.append(index + 1)
            continue
        }
        let mark = chars[3] == "X" ? "x" : chars[3]
        guard let status = TaskStatus(rawValue: mark) else {
            out.badLines.append(index + 1)
            continue
        }
        // maxSplits: the waiting text may itself contain `|`.
        let (key, body) = splitTaskKey(String(chars[6...]))
        let parts = body.split(separator: "|", maxSplits: 3).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let title = parts.first, !title.isEmpty else {
            out.badLines.append(index + 1)
            continue
        }
        let team = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
        let dir = parts.count > 2 && !parts[2].isEmpty ? parts[2] : nil
        var waiting: Waiting?
        if parts.count > 3, !parts[3].isEmpty {
            guard parts[3].lowercased().hasPrefix("waiting:"), let w = parseWaiting(parts[3]) else {
                out.badLines.append(index + 1)
                continue
            }
            waiting = w
        }
        // Only real tasks count: headings, prose and bad lines get no number.
        out.items.append(TaskItem(id: index + 1, status: status, title: title, team: team, dir: dir, waiting: waiting,
                                  number: out.items.count + 1, key: key))
    }
    assert(out.items.allSatisfy { !$0.title.isEmpty })
    return out
}

/// The filter tabs in the UI. TODO exists so a queued task is visible
/// outside ALL; WAIT stays "waiting on Alex" only. Cancelled counts as done: it needs no attention.
/// REVIEW: open tasks whose log lists unreviewed documents; done / cancelled ones only for "(needs <user>)" lines.
public enum TaskFilter: String, CaseIterable, Sendable {
    case all = "ALL", todo = "TODO", running = "RUN", waiting = "WAIT", review = "REVIEW", done = "DONE"

    /// `unreviewed`: the task's count of unchecked review items (only REVIEW looks at it).
    public func matches(_ s: TaskStatus, unreviewed: Int = 0) -> Bool {
        switch self {
        case .review: return unreviewed > 0
        case .all: return true
        case .todo: return s == .todo
        case .running: return s == .running
        case .waiting: return s == .waiting
        case .done: return s == .done || s == .cancelled
        }
    }
}

/// Typed into the manager terminal by RESUME / ANSWER on a [?] task.
public func resumeMessage(_ t: TaskItem) -> String { "[BOSS] RESUME task \(t.ref): \(t.title)" }
/// Typed into the manager terminal by START on a task with no team log: mgr writes the brief and spawns a team.
public func startMessage(_ t: TaskItem) -> String { "[BOSS] START task \(t.ref): \(t.title)" }

/// The dir field split for display: notes are appended after it as ` - <note>` (paths have no " - " in practice).
public func dirAndNote(_ field: String) -> (dir: String, note: String?) {
    guard let r = field.range(of: " - ") else { return (field, nil) }
    let note = field[r.upperBound...].trimmingCharacters(in: .whitespaces)
    return (String(field[..<r.lowerBound]), note.isEmpty ? nil : note)
}

/// The Goals.md item a task serves: the task line says `goal <n>` in title or notes,
/// and Goals.md has a top-level line `<n>. <text>`.
/// ponytail: numbers shift if Goals.md is renumbered; a goal ID token if that happens.
public func taskGoal(_ t: TaskItem, goals: String) -> String? {
    let text = t.title + " " + (t.dir ?? "")
    guard let m = text.firstMatch(of: /(?i)\bgoal (\d+)\b/) else { return nil }
    let n = String(m.1)
    // Top-level items only (an indented sub-item is not a goal); isNewline also splits CRLF.
    for line in goals.split(whereSeparator: \.isNewline) where line.hasPrefix(n + ". ") {
        return line.trimmingCharacters(in: .whitespaces)
    }
    return nil
}
public func starterNowMessage(_ t: TaskItem) -> String {
    "[BOSS] STARTER task \(t.ref): \(t.title) — run this starter task with me now, following its guide."
}
public func answerMessage(_ t: TaskItem, _ text: String) -> String {
    // The multi-line box can hold \r or \t from a paste: typed into the manager's TUI they
    // would press Enter mid-answer or trigger completion, so every control char becomes a space.
    "[BOSS] ANSWER task \(t.ref) \"\(t.title)\": \(typedAnswer(text) ?? "")"
}

/// Tasks that were [?] in `old` and are still in `new` (same title) with another status.
/// A task missing from `new` does not count: a half-synced Tasks.md must not close every question.
public func tasksLeftWaiting(old: [TaskItem], new: [TaskItem]) -> [TaskItem] {
    let was = old.filter { $0.status == .waiting }
    return new.filter { t in
        t.status != .waiting && was.contains { o in o.key != nil && t.key != nil ? o.key == t.key : o.title == t.title }
    }
}

/// Tasks whose status changed between two reads of Tasks.md (matched by ID, else title), with the old status.
public func taskStatusChanges(old: [TaskItem], new: [TaskItem]) -> [(from: TaskStatus, task: TaskItem)] {
    new.compactMap { t in
        guard let o = old.first(where: { o in o.key != nil && t.key != nil ? o.key == t.key : o.title == t.title }),
              o.status != t.status else { return nil }
        return (o.status, t)
    }
}

/// Spawn --task text vs a Tasks.md title: case, spacing and a trailing ^id do not matter.
public func sameTask(_ a: String, _ b: String) -> Bool {
    func norm(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\^t[0-9a-z]{4}\s*$"#, with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }
    return norm(a) == norm(b)
}

/// `boss task`: one edit of a Tasks.md line by ID (ref set), or a new line (ref nil). Nil fields stay as they are;
/// "" clears team, dir, waiting or note.
public struct TaskEdit: Codable, Equatable, Sendable {
    public var ref: String?
    public var status: String?
    public var title: String?
    public var team: String?
    public var dir: String?
    public var waiting: String?
    public var note: String?
    public var addNote: String?
    /// add only: insert as the first task instead of after the last one.
    public var top: Bool?
    public init() {}
}

public struct TaskEditError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = s }
}

func taskStatus(_ s: String) -> TaskStatus? {
    switch s.lowercased() {
    case "todo", " ": .todo
    case "running", "/": .running
    case "waiting", "?": .waiting
    case "done", "x": .done
    case "cancelled", "canceled", "-": .cancelled
    default: nil
    }
}

/// Applies `e` to `text` (Tasks.md). Returns the new text and the edited or added line (with its ^id).
/// Throws, writing nothing, on an unknown ID or a value that would break the line.
public func applyTaskEdit(_ text: String, _ e: TaskEdit,
                          mint: () -> String = { "t" + String((0..<4).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! }) }) throws -> (text: String, line: String) {
    guard !text.contains("\r\n") else { throw TaskEditError("Tasks.md has Windows line ends; not edited") }
    // Every value lands inside one line and one field: no "|", no line break or control char, no ^id token.
    let named: [(String, String?)] = [("title", e.title), ("team", e.team), ("dir", e.dir), ("waiting", e.waiting),
                                      ("note", e.note), ("add-note", e.addNote)]
    for case let (name, v?) in named {
        if v.contains("|") { throw TaskEditError("--\(name) contains \"|\" (it separates the fields; write \"or\")") }
        if v.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { throw TaskEditError("--\(name) contains a line break or control character") }
        if (" " + v).contains(taskKeyToken) { throw TaskEditError("--\(name) contains a ^t.... ID token") }
    }
    if let t = e.title, t.trimmingCharacters(in: .whitespaces).isEmpty { throw TaskEditError("--title is empty") }
    if let t = e.team, t.contains(where: \.isWhitespace) { throw TaskEditError("--team has spaces") }
    if let d = e.dir, !d.isEmpty {
        guard d.hasPrefix("/") || d.hasPrefix("~") else { throw TaskEditError("--dir must be an absolute path") }
        guard !d.contains(" -") else { throw TaskEditError("--dir contains \" -\" (\" - \" starts the note)") }
    }
    if let w = e.addNote, w.trimmingCharacters(in: .whitespaces).isEmpty { throw TaskEditError("--add-note is empty") }
    var newStatus: TaskStatus?
    if let s = e.status {
        guard let st = taskStatus(s) else { throw TaskEditError("--status must be todo, running, waiting, done or cancelled") }
        newStatus = st
    }
    var newWaiting: Waiting??   // .some(nil) = clear
    if let w = e.waiting {
        if w.trimmingCharacters(in: .whitespaces).isEmpty { newWaiting = .some(nil) } else {
            guard let p = parseWaiting("waiting: " + w) else { throw TaskEditError("--waiting needs \"<who> - <what>\"") }
            newWaiting = .some(p)
        }
    }

    let items = parseTasks(text).items
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let old: TaskItem?
    let index: Int
    if let ref = e.ref {
        guard [e.status, e.title, e.team, e.dir, e.waiting, e.note, e.addNote].contains(where: { $0 != nil }) else {
            throw TaskEditError("nothing to change")
        }
        guard let t = findTask(ref, in: items) else { throw TaskEditError("no task \(ref) in Tasks.md") }
        old = t
        index = t.id - 1
    } else {
        guard e.title != nil else { throw TaskEditError("add needs --title") }
        old = nil
        if e.top == true, let first = items.first { index = first.id - 1 }
        else if let last = items.last {   // after the last task and its indented child lines
            var i = last.id
            while i < lines.count, lines[i].first?.isWhitespace == true, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty { i += 1 }
            index = i
        }
        else { index = lines.last == "" ? lines.count - 1 : lines.count }   // empty task list: before the final newline
        lines.insert("", at: index)
    }

    // An untouched dir field is kept as it is; one with no path (only a note) counts as all note.
    var split = old?.dir.map(dirAndNote)
    if let s = split, !s.dir.hasPrefix("/"), !s.dir.hasPrefix("~") { split = ("", old!.dir) }
    let dir = e.dir.map { $0.trimmingCharacters(in: .whitespaces) } ?? split?.dir ?? ""
    var note = e.note.map { $0.trimmingCharacters(in: .whitespaces) } ?? split?.note ?? ""
    if let add = e.addNote?.trimmingCharacters(in: .whitespaces) { note = note.isEmpty ? add : note + " - " + add }
    let dirEdited = e.dir != nil || e.note != nil || e.addNote != nil
    if dirEdited, !note.isEmpty, dir.isEmpty { throw TaskEditError("a note needs a dir (it goes after the dir as \" - <note>\")") }
    // Leaving [?] clears the waiting field unless --waiting says otherwise; every [?] line needs one.
    let status = newStatus ?? old?.status ?? .todo
    let leaving = old?.status == .waiting && newStatus != nil && newStatus != .waiting
    let waiting = newWaiting ?? (leaving ? nil : old?.waiting)
    if status == .waiting, waiting == nil, newStatus != nil || e.waiting != nil { throw TaskEditError("a waiting task needs --waiting \"<who> - <what>\"") }
    let title = e.title?.trimmingCharacters(in: .whitespaces) ?? old!.title
    let dirField = dirEdited ? (note.isEmpty ? dir : dir + " - " + note) : old?.dir ?? ""
    let fields = [e.team ?? old?.team ?? "", dirField, waiting.map { "waiting: " + $0.text } ?? ""]
    var body = title
    for f in fields[..<(fields.lastIndex { !$0.isEmpty }.map { $0 + 1 } ?? 0)] { body += f.isEmpty ? " |" : " | " + f }
    let indent = old == nil ? "" : String(lines[index].prefix { $0.isWhitespace })
    // A new line (or one known only by position) gets its ID now; other lines are left to the app's reload.
    var key = old?.key
    if key == nil {
        let taken = Set(lines.flatMap { $0.matches(of: taskKeyToken).map { String($0.1) } })
        repeat { key = mint() } while taken.contains(key!)
    }
    lines[index] = indent + "- [\(status.rawValue)] " + body + " ^" + key!
    assert(parseTasks(lines[index]).items.count == 1)
    return (lines.joined(separator: "\n"), lines[index])
}
