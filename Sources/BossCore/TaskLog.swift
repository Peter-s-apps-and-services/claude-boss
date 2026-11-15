import Foundation

/// What the task-log sheet shows for one task. Every outcome carries a message
/// for the user: a click must never end in an empty sheet.
public enum TaskLog: Equatable, Sendable {
    case noTeam
    case badTeam(String)
    case missing(path: String)
    case unreadable(path: String, reason: String)
    case text(path: String, String)
}

/// The vault log file for a task's team, or nil when the team field cannot name one.
/// The team field is free text the user (or the manager) typed, so anything that could
/// leave the Logs folder (`/`, a leading `.`) is refused rather than resolved.
public func taskLogPath(team: String?, _ p: BossPaths) -> String? {
    precondition(p.logs.hasPrefix("/"))
    guard let team, !team.isEmpty else { return nil }
    guard !team.contains("/"), !team.hasPrefix("."), !team.contains("\0") else { return nil }
    // The log is written under the session name, which carries the test prefix.
    let path = p.logs + "/" + teamSessionName(team, p) + ".md"
    assert(path.hasPrefix(p.logs + "/") && path.hasSuffix(".md"))
    return path
}

/// Reads the log fresh on every call: the team may have appended since the last look.
public func loadTaskLog(_ task: TaskItem, _ p: BossPaths) -> TaskLog {
    precondition(!task.title.isEmpty)
    guard let team = task.team else { return .noTeam }
    guard let path = taskLogPath(team: team, p) else { return .badTeam(team) }
    assert(path.hasPrefix(p.logs + "/"))   // nothing outside Logs is ever read
    guard FileManager.default.fileExists(atPath: path) else { return .missing(path: path) }
    do {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        return .text(path: path, text)
    } catch {
        return .unreadable(path: path, reason: error.localizedDescription)
    }
}

/// The `/log` skill names its notes "Claude Code Session <date> - <topic>"; teams link
/// them from their log. Only those links count: a log may link other notes in passing.
public let sessionNotePrefix = "Claude Code Session"

/// Session-note names linked from a log, in order of first mention, deduped.
/// `[[name|alias]]` and `[[name#heading]]` resolve to `name`, as in Obsidian.
public func sessionNoteLinks(_ text: String) -> [String] {
    var out: [String] = []
    var rest = Substring(text)
    while let open = rest.range(of: "[["), let close = rest[open.upperBound...].range(of: "]]") {
        let inner = rest[open.upperBound..<close.lowerBound]
        let name = inner.split(whereSeparator: { $0 == "|" || $0 == "#" }).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        // A "/" would make it a path that could point outside the note's own name: skipped.
        if name.hasPrefix(sessionNotePrefix), !name.contains("/"), !out.contains(name) { out.append(name) }
        rest = rest[close.upperBound...]
    }
    assert(out.allSatisfy { $0.hasPrefix(sessionNotePrefix) })
    return out
}

public struct SessionNote: Equatable, Sendable {
    public let name: String
    public let path: String?    // nil: no `<name>.md` anywhere in the vault
    public let text: String?    // nil with a path: found but unreadable
}

/// Resolves each name to `<vault>/**/<name>.md` the way Obsidian does for a bare link:
/// by file name, wherever it lives. Hidden folders (.obsidian, .trash) are skipped.
/// ponytail: walks the whole vault per open (~300 files, milliseconds); index it if the vault grows huge.
public func resolveSessionNotes(_ names: [String], vault: String) -> [SessionNote] {
    precondition(vault.hasPrefix("/"))
    precondition(names.allSatisfy { !$0.contains("/") })   // a name is a file name, never a path
    guard !names.isEmpty else { return [] }
    var found: [String: String] = [:]
    let wanted = Set(names.map { $0 + ".md" })
    // Path-based walk keeps the vault's own spelling (a URL walk resolves symlinks like /var -> /private/var).
    let walker = FileManager.default.enumerator(atPath: vault)
    while let rel = walker?.nextObject() as? String {
        let file = (rel as NSString).lastPathComponent
        if file.hasPrefix(".") { walker?.skipDescendants(); continue }
        // First match wins, like Obsidian's shortest-path pick when names collide.
        if wanted.contains(file), found[file] == nil { found[file] = vault + "/" + rel }
    }
    let notes = names.map { name -> SessionNote in
        guard let path = found[name + ".md"] else { return SessionNote(name: name, path: nil, text: nil) }
        return SessionNote(name: name, path: path, text: try? String(contentsOfFile: path, encoding: .utf8))
    }
    assert(notes.count == names.count)
    assert(notes.allSatisfy { $0.path?.hasPrefix(vault + "/") ?? true })
    return notes
}

/// A team's question for the user, from the latest `## Question for <user>` section of its log.
/// `- [ ] option` lines become quick-answer buttons and are left out of the body.
public struct Question: Equatable, Sendable {
    public let body: String
    public let options: [String]
}

/// The LAST `## Question for <user>` section (heading match ignores case), up to the next
/// `#` or `##` heading. Nil when there is no such section or it is empty.
/// With `task`: only a section tagged with that task ("## Question for <user> (task 13)"), or,
/// when `shared` is false (the team has no other [?] task), the last untagged one. A team with
/// several waiting tasks must not show one task's questions on another's sheet.
public func parseQuestion(_ log: String, user: String, task: Int? = nil, key: String? = nil, shared: Bool = false) -> Question? {
    // CRLF logs: split on any newline, so no line keeps a trailing \r.
    let lines = log.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    let heading = "## question for \(user.lowercased())"
    // nil: not a question heading; .some(nil): untagged; .some(t): tagged with task t (ID or legacy number).
    let tag = { (l: String) -> String?? in
        var t = l.trimmingCharacters(in: .whitespaces).lowercased()
        if t.hasSuffix(":") { t.removeLast() }   // models often write "## Question for <user>:"
        guard t.hasPrefix(heading) else { return nil }
        let rest = t.dropFirst(heading.count)
        if rest.isEmpty { return .some(nil) }
        if rest.first!.isLetter || rest.first!.isNumber { return nil }   // "## Question for Samuel"
        guard let m = rest.firstMatch(of: /(?:task\s*#?|#)\^?(t[0-9a-z]{4}|\d+)/) else { return .some(nil) }
        return .some(String(m.1))
    }
    // ID tags are permanent; legacy number tags shift when Tasks.md is reordered, so they come second.
    let tags = lines.map(tag)
    let start: Int? = if task == nil && key == nil { tags.lastIndex { $0 != nil } } else {
        key.flatMap { k in tags.lastIndex { $0 == .some(k) } }
            ?? task.flatMap { n in tags.lastIndex { $0 == .some(String(n)) } }
            ?? (shared ? nil : tags.lastIndex { $0 == .some(nil) })
    }
    guard let start else { return nil }
    var body: [String] = []
    var options: [String] = []
    for line in lines[(start + 1)...] {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("# ") || t.hasPrefix("## ") { break }
        if t == "- [ ]" { continue }   // an empty option: dropped
        if t.hasPrefix("- [ ] ") {
            let o = t.dropFirst(6).trimmingCharacters(in: .whitespaces)
            if !o.isEmpty { options.append(o) }
        } else {
            body.append(line)
        }
    }
    let text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty && options.isEmpty ? nil : Question(body: text, options: options)
}
