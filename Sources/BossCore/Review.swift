import Foundation

/// One line of a team log's `## For <user> to review` section: `- [ ] /abs/path — note`.
public struct ReviewItem: Equatable, Sendable, Identifiable {
    /// 0-based line index in the log, plus the raw line: together they locate the
    /// checkbox to flip, and a changed raw line means the file moved under us.
    public let line: Int
    public let raw: String
    public let path: String
    public let note: String
    public let reviewed: Bool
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
        case "x", "X": reviewed = true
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
        out.append(ReviewItem(line: i, raw: line, path: body, note: note, reviewed: reviewed))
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

/// Counted in the REVIEW chip / tab: unchecked, and the task is not done yet. A done
/// task's items drop out unless the team flagged the line "(needs <user>)"; they still
/// show in its LOG and REVIEW sheets. Matched on the raw line: the flag may sit in the
/// note or, without a dash, end up glued to the path.
public func countsTowardReview(_ item: ReviewItem, taskDone: Bool, user: String) -> Bool {
    !item.reviewed && (!taskDone || item.raw.lowercased().contains("(needs \(user.lowercased()))"))
}

/// One team log's unchecked review items: `open` counts for its open tasks, `needs` (lines
/// flagged "(needs <user>)") for its done or cancelled ones. Pass only reviewable items.
public struct ReviewCount: Equatable, Sendable {
    public let open: Int, needs: Int
    public init(_ items: [ReviewItem], user: String) {
        open = items.filter { countsTowardReview($0, taskDone: false, user: user) }.count
        needs = items.filter { countsTowardReview($0, taskDone: true, user: user) }.count
    }
}

/// The REVIEW chip / tab count for one task, by its own status: a done or cancelled task
/// shows only "(needs <user>)" lines, so a manager that forgets to tick lines leaves no chip.
/// Other open tasks of the same team keep the full count.
public func reviewChipCount(_ status: TaskStatus, _ c: ReviewCount?) -> Int {
    guard let c else { return 0 }
    return status == .done || status == .cancelled ? c.needs : c.open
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
