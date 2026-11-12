import Foundation

/// Task status, stored as the checkbox character in the vault's Tasks.md.
/// `/` and `-` follow the Obsidian Tasks plugin convention so the file still
/// renders sensibly in Obsidian; `?` is ours for "waiting on Peter".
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
        let parts = String(chars[6...]).split(separator: "|", maxSplits: 3).map {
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
                                  number: out.items.count + 1))
    }
    assert(out.items.allSatisfy { !$0.title.isEmpty })
    return out
}

/// The filter tabs in the UI. TODO exists so a queued task is visible
/// outside ALL; WAIT stays "waiting on Peter" only. Cancelled counts as done: it needs no attention.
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
public func resumeMessage(_ t: TaskItem) -> String { "[BOSS] RESUME task \(t.number): \(t.title)" }
public func starterNowMessage(_ t: TaskItem) -> String {
    "[BOSS] STARTER task \(t.number): \(t.title) — run this starter task with me now, following its guide."
}
public func answerMessage(_ t: TaskItem, _ text: String) -> String {
    // The multi-line box can hold \r or \t from a paste: typed into the manager's TUI they
    // would press Enter mid-answer or trigger completion, so every control char becomes a space.
    "[BOSS] ANSWER task \(t.number) \"\(t.title)\": \(typedAnswer(text) ?? "")"
}

/// Tasks that were [?] in `old` and are still in `new` (same title) with another status.
/// A task missing from `new` does not count: a half-synced Tasks.md must not close every question.
public func tasksLeftWaiting(old: [TaskItem], new: [TaskItem]) -> [TaskItem] {
    let was = Set(old.filter { $0.status == .waiting }.map(\.title))
    return new.filter { was.contains($0.title) && $0.status != .waiting }
}
