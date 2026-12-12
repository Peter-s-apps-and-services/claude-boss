import Foundation
import Testing
@testable import BossCore

private let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
private let at = Date(timeIntervalSince1970: 1_796_289_300)   // 2026-12-03 09:15 UTC

@Test func teamLogLineGoesUnderTodaysHeading() {
    #expect(teamLogAppend(existing: "", line: "started", now: at, calendar: utc) == "## 2026-12-03\n- 09:15 started\n")
    // Last heading is today's: just the line.
    #expect(teamLogAppend(existing: "# t\n\n## 2026-12-03\n- 08:00 a\n", line: "b", now: at, calendar: utc) == "- 09:15 b\n")
    // Last heading is a plan or review list (or another day): a new day heading first, never inside it.
    #expect(teamLogAppend(existing: "## 2026-12-03\n## Plan\n- [ ] x\n", line: "b", now: at, calendar: utc) == "\n## 2026-12-03\n- 09:15 b\n")
    #expect(teamLogAppend(existing: "## For Alex to review\n- [ ] /p", line: "b", now: at, calendar: utc) == "\n\n## 2026-12-03\n- 09:15 b\n")
    // Line breaks fold to spaces; an empty line is refused.
    #expect(teamLogAppend(existing: "## 2026-12-03\n", line: " one\n\n two ", now: at, calendar: utc) == "- 09:15 one two\n")
    #expect(teamLogAppend(existing: "", line: " \n ", now: at, calendar: utc) == nil)
}

@Test func teamLogStaysInsideLogs() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("boss-log-\(UUID().uuidString)")
    let logs = root.appendingPathComponent("Logs"), outside = root.appendingPathComponent("outside.md")
    try fm.createDirectory(at: logs, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    #expect(appendTeamLog(logs: logs.path, file: "alpha", line: "hi", now: at) == nil)
    let text = try String(contentsOf: logs.appendingPathComponent("alpha.md"), encoding: .utf8)
    #expect(text.hasPrefix("## ") && text.hasSuffix(" hi\n"))
    for bad in ["../outside", ".hidden", "a/b", "", "a b"] { #expect(!isSafeLogName(bad)) }
    #expect(appendTeamLog(logs: logs.path, file: "../outside", line: "x", now: at) != nil)
    // A symlink in Logs pointing out is refused and the target is untouched.
    try "orig\n".write(to: outside, atomically: true, encoding: .utf8)
    try fm.createSymbolicLink(at: logs.appendingPathComponent("evil.md"), withDestinationURL: outside)
    #expect(appendTeamLog(logs: logs.path, file: "evil", line: "x", now: at) != nil)
    #expect(try String(contentsOf: outside, encoding: .utf8) == "orig\n")
    #expect(appendTeamLog(logs: root.appendingPathComponent("missing").path, file: "alpha", line: "x", now: at) != nil)
    // A hard link to a file outside is refused too, and the target is untouched.
    try fm.linkItem(at: outside, to: logs.appendingPathComponent("hard.md"))
    #expect(appendTeamLog(logs: logs.path, file: "hard", line: "x", now: at) != nil)
    #expect(try String(contentsOf: outside, encoding: .utf8) == "orig\n")
    // A symlinked logs folder itself is fine (resolved first).
    let link = root.appendingPathComponent("LogsLink")
    try fm.createSymbolicLink(at: link, withDestinationURL: logs)
    #expect(appendTeamLog(logs: link.path, file: "alpha", line: "again", now: at) == nil)
    #expect(try String(contentsOf: logs.appendingPathComponent("alpha.md"), encoding: .utf8).range(of: #" hi\n- \d\d:\d\d again\n$"#, options: .regularExpression) != nil)
}
