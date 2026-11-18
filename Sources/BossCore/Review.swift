import Foundation

/// One line of a team log's `## For <user> to review` section: `- [ ] /abs/path — note`.
public struct ReviewItem: Equatable, Sendable, Identifiable {
    /// 0-based line index in the log, plus the raw line: together they locate the
    /// checkbox to flip, and a changed raw line means the file moved under us.
    public let line: Int
    public let raw: String
    public let path: String
    public let note: String
    /// `[x]` or `[-]`: handled, so every "waiting" filter (`!reviewed`) leaves it out.
    public let reviewed: Bool
    /// `[-]`: the user (or mgr for them) skipped it without reviewing; UNSKIP puts `[ ]` back.
    public var skipped = false
    public var id: Int { line }
}

/// Every item under every `## For <user> to review` heading (case-insensitive, any suffix
/// such as `:` or `(round 2)`), up to the
/// next `#`/`##` heading. Tolerant: `*` or `-` bullets, `[x]`/`[X]`, a path in backticks,
/// `~/` expanded, note after an em dash, en dash or ` - `. Lines without an absolute
/// path are skipped: a relative one would resolve against wherever the app runs.
public func parseReview(_ log: String, user: String, home: String) -> [ReviewItem] {
    precondition(home.hasPrefix("/"))
    let heading = "## for \(user.lowercased()) to review"
    var out: [ReviewItem] = []
    var inside = false
    for (i, line) in log.components(separatedBy: "\n").enumerated() {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("# ") || t.hasPrefix("## ") { inside = t.lowercased().hasPrefix(heading); continue }
        guard inside, t.hasPrefix("- [") || t.hasPrefix("* ["), t.count >= 6 else { continue }
        let chars = Array(t)
        guard chars[4] == "]", chars[5] == " " else { continue }
        let reviewed: Bool
        switch chars[3] {
        case " ": reviewed = false
        case "x", "X", "-": reviewed = true
        default: continue
        }
        var body = String(chars[6...]).trimmingCharacters(in: .whitespaces)
        var note = ""
        let whole = expand(unquote(body), home: home)
        // Em/en dash first: a plain " - " also shows up inside file names ("Session 2026-11-01 - x.md").
        for sep in [" — ", " – ", " - "] {
            if let r = body.range(of: sep) {
                // No note, just a name with a dash in it: keep the whole line as the path.
                let head = expand(unquote(body[..<r.lowerBound].trimmingCharacters(in: .whitespaces)), home: home)
                if FileManager.default.fileExists(atPath: whole), !FileManager.default.fileExists(atPath: head) { break }
                note = body[r.upperBound...].trimmingCharacters(in: .whitespaces)
                body = body[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                break
            }
        }
        body = expand(unquote(body), home: home)
        guard body.hasPrefix("/") else { continue }
        out.append(ReviewItem(line: i, raw: line, path: body, note: note, reviewed: reviewed, skipped: chars[3] == "-"))
    }
    assert(out.allSatisfy { $0.path.hasPrefix("/") })
    return out
}

private func unquote(_ s: String) -> String {
    s.count > 1 && s.hasPrefix("`") && s.hasSuffix("`") ? String(s.dropFirst().dropLast()) : s
}

private func expand(_ s: String, home: String) -> String { s.hasPrefix("~/") ? home + s.dropFirst(1) : s }

/// The log with `item`'s `[ ]` flipped to `[x]`. Nil when that line is no longer what
/// was parsed (the team rewrote the log meanwhile): the caller re-reads, never guesses.
public func markReviewed(_ log: String, _ item: ReviewItem) -> String? {
    var lines = log.components(separatedBy: "\n")
    guard item.line < lines.count, lines[item.line] == item.raw,
          let r = item.raw.range(of: "[ ]") else { return nil }
    lines[item.line] = item.raw.replacingCharacters(in: r, with: "[x]")
    return lines.joined(separator: "\n")
}

/// The log with every item's `[ ]` set to `[-]` (skip) or `[-]` back to `[ ]` (unskip).
/// All or none: nil when any line is no longer what was parsed, or is not in the state to flip.
public func markSkipped(_ log: String, _ items: [ReviewItem], skip: Bool) -> String? {
    var lines = log.components(separatedBy: "\n")
    let (from, to) = skip ? ("[ ]", "[-]") : ("[-]", "[ ]")
    var seen = Set<Int>()
    for item in items where seen.insert(item.line).inserted {   // the same item twice is one flip
        guard item.line < lines.count, lines[item.line] == item.raw,
              item.reviewed == item.skipped, item.skipped != skip,
              let r = item.raw.range(of: from) else { return nil }
        lines[item.line] = item.raw.replacingCharacters(in: r, with: to)
    }
    return lines.joined(separator: "\n")
}

/// The id `boss review` shows and takes: the task's ID, the item's 1-based line and 4 characters
/// of its path's hash, `tk7q2.42.k3x9`. The hash catches a line that moved (a team edited the log
/// above it) between `list` and `skip`: the id then names no item instead of the wrong one.
public func reviewItemID(taskID: String, _ item: ReviewItem) -> String { "\(taskID).\(item.line + 1).\(pathTag(item.path))" }

/// FNV-1a of the path, 4 base36 characters: stable across runs (Swift's Hasher is seeded per process).
func pathTag(_ path: String) -> String {
    var h: UInt64 = 0xcbf29ce484222325
    for b in path.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    let s = String(h % 1_679_616, radix: 36)   // 36^4
    return String(repeating: "0", count: 4 - s.count) + s
}

/// What clicking an item may do. Only files under the user's home open, and nothing
/// that runs code: those are revealed in Finder instead.
public enum ReviewTarget: Equatable, Sendable {
    case open(String)            // file or plain folder: the default app / Finder
    case executable(String)      // revealed in Finder, never opened
    case outsideHome(String)
    case missing
}

/// Document types safe to hand to their default app. Anything else, extensionless files
/// included, may run code or hand a URL to another app (.command, .webloc, .afploc, ...).
/// HTML is allowed on purpose: deliverables must be reviewable, and browsers sandbox file:// pages.
/// ponytail: an allowlist; add a type here when teams start delivering it.
let openableExtensions: Set<String> = [
    "md", "markdown", "txt", "rtf", "pdf", "html", "htm",
    "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp",
    "csv", "tsv", "json", "yaml", "yml", "log",
    "docx", "doc", "xlsx", "xls", "pptx", "ppt", "key", "pages", "numbers",
    "mov", "mp4", "m4v", "mp3", "m4a", "wav",
]

/// Resolves symlinks first, so a link in ~ pointing at /etc or at a script is judged by its target.
public func reviewTarget(_ path: String, home: String) -> ReviewTarget {
    precondition(home.hasPrefix("/"))
    let fm = FileManager.default
    guard fm.fileExists(atPath: path) else { return .missing }
    let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    let realHome = URL(fileURLWithPath: home).resolvingSymlinksInPath().path
    guard resolved.path.hasPrefix(realHome + "/") else { return .outsideHome(resolved.path) }
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: resolved.path, isDirectory: &isDir) else { return .missing }
    if isDir.boolValue {
        // A package (bundle) folder launches or loads instead of showing in Finder.
        let pkg = (try? resolved.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
        return pkg ? .executable(resolved.path) : .open(resolved.path)
    }
    // LaunchServices goes by the type, not the mode bits: a 0755 .png still opens in Preview.
    return openableExtensions.contains(resolved.pathExtension.lowercased()) ? .open(resolved.path) : .executable(resolved.path)
}

/// Counted in the REVIEW chip and listed in the sheet: only what a click actually opens.
/// Missing files, anything outside home (/private/tmp), executables and packages are not.
/// Unreadable-but-present (Downloads without privacy access) still counts: the click opens it.
public func isReviewable(_ path: String, home: String) -> Bool {
    if case .open = reviewTarget(path, home: home) { return true }
    return false
}

/// Counted in the REVIEW chip / tab: unchecked. With taskDone (the caller passes it for a
/// cancelled task) items drop out unless the team flagged the line "(needs <user>)"; they still
/// show in its LOG and REVIEW sheets. Matched on the raw line: the flag may sit in the
/// note or, without a dash, end up glued to the path.
public func countsTowardReview(_ item: ReviewItem, taskDone: Bool, user: String) -> Bool {
    !item.reviewed && (!taskDone || item.raw.lowercased().contains("(needs \(user.lowercased()))"))
}

/// The raw unchecked, openable review lines of a done task's log: what will linger in REVIEW.
/// `boss task <id> --status done` prints them so mgr ticks the ones Alex no longer needs.
public func lingeringReviewLines(_ log: String, user: String, home: String) -> [String] {
    parseReview(log, user: user, home: home)
        .filter { isReviewable($0.path, home: home) && countsTowardReview($0, taskDone: false, user: user) }
        .map(\.raw)
}

/// One team log's unchecked review items: `open` counts for its open and done tasks, `needs`
/// (lines flagged "(needs <user>)") for its cancelled ones. Pass only reviewable items.
public struct ReviewCount: Equatable, Sendable {
    public let open: Int, needs: Int
    public init(_ items: [ReviewItem], user: String) {
        open = items.filter { countsTowardReview($0, taskDone: false, user: user) }.count
        needs = items.filter { countsTowardReview($0, taskDone: true, user: user) }.count
    }
}

/// The REVIEW chip / tab count for one task, by its own status: a done task keeps every
/// unticked line (ticked ones are gone), a cancelled one shows only "(needs <user>)" lines.
public func reviewChipCount(_ status: TaskStatus, _ c: ReviewCount?) -> Int {
    guard let c else { return 0 }
    return status == .cancelled ? c.needs : c.open
}

/// Review documents shown inside the app (Markdown sheet) instead of their default app.
public func isTextDoc(_ path: String) -> Bool {
    ["md", "markdown", "txt"].contains((path as NSString).pathExtension.lowercased())
}

let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "tif", "bmp"]

public func isImageFile(_ path: String) -> Bool { imageExtensions.contains((path as NSString).pathExtension.lowercased()) }

/// A Markdown document split at lines that are only an image: `![alt](src)`.
public enum DocSegment: Equatable, Sendable {
    case text(String)
    /// Resolved, inside home, existing image file. Nil `path`: shown as its alt text.
    case image(alt: String, path: String?)
}

/// Splits `text` so a standalone `![alt](src)` line can be drawn as an image. `src` is
/// resolved against `dir` (the document's folder), `~/` against home, and must pass
/// `reviewTarget` as `.open` (inside home after symlinks, existing) and be an image.
/// Anything else (a URL, outside home, missing) keeps only its alt text.
/// ponytail: standalone image lines only; inline images inside a paragraph stay text.
public func splitDocImages(_ text: String, dir: String, home: String) -> [DocSegment] {
    precondition(dir.hasPrefix("/") && home.hasPrefix("/"))
    var out: [DocSegment] = []
    var buf: [String] = []
    var fenced = false
    func flush() { if !buf.isEmpty { out.append(.text(buf.joined(separator: "\n"))); buf = [] } }
    for line in text.components(separatedBy: "\n") {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("```") || t.hasPrefix("~~~") { fenced.toggle() }
        guard !fenced, t.hasPrefix("!["), t.hasSuffix(")"),
              let mid = t.range(of: "]("), !t[mid.upperBound...].contains("](") else { buf.append(line); continue }
        let alt = String(t[t.index(t.startIndex, offsetBy: 2)..<mid.lowerBound])
        var src = String(t[mid.upperBound..<t.index(before: t.endIndex)]).trimmingCharacters(in: .whitespaces)
        if src.hasPrefix("<"), src.hasSuffix(">") { src = String(src.dropFirst().dropLast()) }
        if let sp = src.range(of: " \"") { src = String(src[..<sp.lowerBound]) }   // ![a](x.png "title")
        src = src.removingPercentEncoding ?? src
        let abs = src.hasPrefix("~/") ? home + src.dropFirst(1)
            : src.hasPrefix("/") ? src
            : src.contains("://") ? "" : (dir as NSString).appendingPathComponent(src)
        var path: String?
        if !abs.isEmpty, case .open(let p) = reviewTarget((abs as NSString).standardizingPath, home: home), isImageFile(p) { path = p }
        flush()
        out.append(.image(alt: alt, path: path))
    }
    flush()
    return out
}

// MARK: boss review (mgr lists and skips items for the user)

/// One team log as `boss review` sees it: the task it is listed under (tasks sharing a team share
/// the log; the caller picks one that is not cancelled when there is one), `cancelled` only when
/// every task of the log is, the other tasks' IDs (an id with any of them resolves), and its items.
public struct ReviewLog: Sendable {
    public let taskID: String, title: String, team: String, cancelled: Bool, path: String
    public let items: [ReviewItem]
    public let otherIDs: [String]
    public init(taskID: String, title: String, team: String, cancelled: Bool, path: String, items: [ReviewItem], otherIDs: [String] = []) {
        (self.taskID, self.title, self.team, self.cancelled, self.path, self.items, self.otherIDs) = (taskID, title, team, cancelled, path, items, otherIDs)
    }
}

/// One line of `boss review list`.
public struct ReviewListEntry: Codable, Equatable, Sendable {
    public let id: String, task: String, title: String, team: String, path: String, note: String
    public let skipped: Bool
}

/// What REVIEW shows (reviewable, counting toward the chip) plus the skipped ones, so mgr can unskip.
public func reviewList(_ logs: [ReviewLog], user: String, home: String) -> [ReviewListEntry] {
    logs.flatMap { log in
        log.items.filter { isReviewable($0.path, home: home) && ($0.skipped || countsTowardReview($0, taskDone: log.cancelled, user: user)) }
            .map { ReviewListEntry(id: reviewItemID(taskID: log.taskID, $0), task: log.taskID, title: log.title,
                                   team: log.team, path: $0.path, note: $0.note, skipped: $0.skipped) }
    }
}

/// Resolves `boss review skip|unskip` refs, an id (`tk7q2.42.k3x9`; without the hash part only the line is checked) or an absolute / `~/` path, to the
/// items to flip, grouped by log path. Throws (nothing is written) when any ref matches no item in
/// the right state (waiting to skip, skipped to unskip), or a path matches more than one item.
public func resolveReviewRefs(_ refs: [String], in logs: [ReviewLog], skip: Bool, home: String) throws -> [String: [ReviewItem]] {
    precondition(home.hasPrefix("/"))
    let verb = skip ? "skip" : "unskip"
    func fits(_ i: ReviewItem) -> Bool { skip ? !i.reviewed : i.skipped }
    var out: [String: [ReviewItem]] = [:]
    for ref in refs {
        let r = ref.trimmingCharacters(in: .whitespaces)
        var match: (String, ReviewItem)?
        let parts = r.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if r.hasPrefix("/") || r.hasPrefix("~/") {
            let path = r.hasPrefix("~/") ? home + r.dropFirst(1) : r
            let hits = logs.flatMap { l in l.items.filter { $0.path == path && fits($0) }.map { (l.path, $0) } }
            guard hits.count <= 1 else { throw ReviewRefError("\(ref): \(hits.count) items have this path; use an id from boss review list") }
            match = hits.first
        } else if parts.count == 2 || parts.count == 3, let n = Int(parts[1]) {
            let task = parts[0].hasPrefix("^") ? String(parts[0].dropFirst()) : parts[0]
            // Any task of a team shares its log; the id names the line in it, the tag its path.
            if let l = logs.first(where: { $0.taskID == task || $0.otherIDs.contains(task) }),
               let i = l.items.first(where: { $0.line == n - 1 && fits($0) && (parts.count == 2 || pathTag($0.path) == parts[2]) }) { match = (l.path, i) }
        } else { throw ReviewRefError("\(ref): not an id (tk7q2.42.k3x9) or an absolute path") }
        guard let (path, item) = match else { throw ReviewRefError("\(ref): no item to \(verb) (see boss review list)") }
        out[path, default: []].append(item)
    }
    return out
}

public struct ReviewRefError: Error, CustomStringConvertible {
    public let description: String
    init(_ s: String) { description = s }
}
