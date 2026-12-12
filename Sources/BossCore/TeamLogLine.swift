import Foundation

/// `boss log <team> "<line>"`: the text to append to a team log so the line lands under today's
/// `## YYYY-MM-DD` heading, never inside a `## Plan` or `## For Alex to review` section.
/// `existing` is the log's current text ("" for a new file); `now` gives the date and HH:MM.
public func teamLogAppend(existing: String, line: String, now: Date, calendar: Calendar = .current) -> String? {
    let text = line.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }.joined(separator: " ")
    guard !text.isEmpty else { return nil }
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
    let day = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    let entry = String(format: "- %02d:%02d ", c.hour ?? 0, c.minute ?? 0) + text + "\n"
    let lastHeading = existing.split(whereSeparator: \.isNewline).last { $0.hasPrefix("## ") }
    var out = existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n"
    if lastHeading.map({ $0.trimmingCharacters(in: .whitespaces) }) != "## " + day {
        out += (existing.isEmpty ? "" : "\n") + "## \(day)\n"
    }
    return out + entry
}

/// A team name `boss log` accepts: letters, digits, `-`, `_` and `.`, not starting with `.`.
public func isSafeLogName(_ name: String) -> Bool {
    !name.isEmpty && name.count <= 100 && !name.hasPrefix(".")
        && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == ".") }
}

/// Appends `line` to `<logs>/<file>.md`. The file is opened relative to the resolved logs folder and
/// must be a regular file with one link: a symlink, hard link, FIFO or anything else is refused, so a
/// line never lands outside `logs`. Returns nil on success, else the reason.
public func appendTeamLog(logs: String, file: String, line: String, now: Date = Date()) -> String? {
    guard isSafeLogName(file) else { return "bad team name '\(file)'" }
    let dir = URL(fileURLWithPath: logs).resolvingSymlinksInPath().standardizedFileURL.path
    let dfd = open(dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
    guard dfd >= 0 else { return "no logs folder at \(logs)" }
    defer { close(dfd) }
    let name = file + ".md"
    let fd = openat(dfd, name, O_RDWR | O_APPEND | O_CREAT | O_NOFOLLOW | O_NONBLOCK, 0o644)
    guard fd >= 0 else { return "refused: cannot open \(dir)/\(name): \(String(cString: strerror(errno)))" }
    defer { close(fd) }
    var st = stat()
    guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_nlink == 1 else {
        return "refused: \(dir)/\(name) is not a plain file (link or special file)"
    }
    // Read through the same descriptor, leniently: a stray invalid byte must not hide the last heading.
    var bytes = [UInt8](repeating: 0, count: Int(st.st_size))
    guard bytes.isEmpty || pread(fd, &bytes, bytes.count, 0) == bytes.count else { return "read failed: \(String(cString: strerror(errno)))" }
    guard let add = teamLogAppend(existing: String(decoding: bytes, as: UTF8.self), line: line, now: now) else { return "empty line" }
    let data = Array(add.utf8)
    guard write(fd, data, data.count) == data.count else { return "write failed: \(String(cString: strerror(errno)))" }
    return nil
}
