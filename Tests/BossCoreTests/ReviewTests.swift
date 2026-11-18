import Foundation
import Testing
@testable import BossCore

private let log = """
# boss-x
## 2026-11-02
- [ ] not a review item, wrong section
## For Alex to review
- [ ] /Users/sam/shots — all screenshots
- [x] /Users/sam/a.png - done one
* [X] `/Users/sam/b c.pdf` – en dash note
- [ ] ~/r.md
- [ ] relative/path.png — skipped
- [?] /Users/sam/odd — skipped
- [ ] /Users/sam/Claude Code Session 2026-11-01 - x.md — em dash wins over hyphen
## Next
- [ ] /Users/sam/after — outside the section
## for alex to review (round 2)
- [ ] /Users/sam/second — second section counts too
"""

@Test func parseReviewIsTolerant() {
    let items = parseReview(log, user: "Alex", home: "/Users/sam")
    #expect(items.map(\.path) == ["/Users/sam/shots", "/Users/sam/a.png", "/Users/sam/b c.pdf", "/Users/sam/r.md",
                                  "/Users/sam/Claude Code Session 2026-11-01 - x.md", "/Users/sam/second"])
    #expect(items.map(\.reviewed) == [false, true, true, false, false, false])
    #expect(items[0].note == "all screenshots")
    #expect(items[2].note == "en dash note")
    #expect(items[3].note == "")
    #expect(parseReview("no section", user: "Alex", home: "/Users/sam").isEmpty)
}

@Test func markReviewedFlipsOnlyThatLineAndRefusesDrift() {
    let item = parseReview(log, user: "Alex", home: "/Users/sam")[0]
    let out = markReviewed(log, item)!
    #expect(out.contains("- [x] /Users/sam/shots — all screenshots"))
    #expect(out.contains("- [ ] not a review item"))
    #expect(out.components(separatedBy: "\n").count == log.components(separatedBy: "\n").count)
    // The line changed on disk since parsing: refused.
    #expect(markReviewed(log.replacingOccurrences(of: "all screenshots", with: "edited"), item) == nil)
    #expect(markReviewed("short", item) == nil)
}

private let skipLog = """
## For Alex to review
- [ ] /Users/sam/a.png — one
- [x] /Users/sam/b.png — done
- [-] /Users/sam/c.png — skipped earlier (needs Alex)
- [ ] /Users/sam/d.png — two
"""

@Test func skippedLinesParseAsHandledAndNeverCount() {
    let items = parseReview(skipLog, user: "Alex", home: "/Users/sam")
    #expect(items.map(\.skipped) == [false, false, true, false])
    #expect(items.map(\.reviewed) == [false, true, true, false])
    // Skipped never counts, not even on a cancelled task with a "(needs Alex)" flag.
    #expect(!countsTowardReview(items[2], taskDone: true, user: "Alex"))
    let c = ReviewCount(items, user: "Alex")
    #expect(c.open == 2 && c.needs == 0)
    #expect(reviewItemID(taskID: "tk7q2", items[0]).hasPrefix("tk7q2.2."))
    #expect(reviewItemID(taskID: "tk7q2", items[0]).count == "tk7q2.2.".count + 4)
}

@Test func markSkippedFlipsOnlyThoseLinesAllOrNone() {
    let items = parseReview(skipLog, user: "Alex", home: "/Users/sam")
    let out = markSkipped(skipLog, [items[0], items[3], items[0]], skip: true)!
    #expect(out == skipLog.replacingOccurrences(of: "- [ ] /Users/sam/a", with: "- [-] /Users/sam/a")
                          .replacingOccurrences(of: "- [ ] /Users/sam/d", with: "- [-] /Users/sam/d"))
    #expect(parseReview(out, user: "Alex", home: "/Users/sam").filter(\.skipped).count == 3)
    // Unskip puts [ ] back.
    #expect(markSkipped(skipLog, [items[2]], skip: false) == skipLog.replacingOccurrences(of: "[-]", with: "[ ]"))
    // Wrong state (an [x] item, skipping a skipped one, unskipping a waiting one): refused, nothing written.
    #expect(markSkipped(skipLog, [items[0], items[1]], skip: true) == nil)
    #expect(markSkipped(skipLog, [items[2]], skip: true) == nil)
    #expect(markSkipped(skipLog, [items[0]], skip: false) == nil)
    // Drift: the line changed since parsing.
    #expect(markSkipped(skipLog.replacingOccurrences(of: "— two", with: "— edited"), [items[0], items[3]], skip: true) == nil)
}

@Test func reviewTargetGuardsHomeExecutablesAndSymlinks() throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)").path
    let outside = fm.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: home); try? fm.removeItem(atPath: outside) }
    try fm.createDirectory(atPath: home + "/shots", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: home + "/X.app", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
    try "x".write(toFile: home + "/a.png", atomically: true, encoding: .utf8)
    try "x".write(toFile: home + "/run.command", atomically: true, encoding: .utf8)
    try "x".write(toFile: home + "/script", atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/script")
    try "x".write(toFile: outside + "/secret.txt", atomically: true, encoding: .utf8)
    try fm.createSymbolicLink(atPath: home + "/link.txt", withDestinationPath: outside + "/secret.txt")
    try "x".write(toFile: home + "/shot.png", atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home + "/shot.png")
    try fm.createSymbolicLink(atPath: home + "/innocent.png", withDestinationPath: home + "/run.command")
    for f in ["/share.afploc", "/share.ftploc", "/notes", "/page.html", "/doc.pdf"] {
        try "x".write(toFile: home + f, atomically: true, encoding: .utf8)
    }

    let real = { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    #expect(reviewTarget(home + "/a.png", home: home) == .open(real(home + "/a.png")))
    #expect(reviewTarget(home + "/shots", home: home) == .open(real(home + "/shots")))
    #expect(reviewTarget(home + "/X.app", home: home) == .executable(real(home + "/X.app")))
    #expect(reviewTarget(home + "/run.command", home: home) == .executable(real(home + "/run.command")))
    #expect(reviewTarget(home + "/script", home: home) == .executable(real(home + "/script")))
    #expect(reviewTarget(home + "/innocent.png", home: home) == .executable(real(home + "/run.command")))
    #expect(reviewTarget(home + "/link.txt", home: home) == .outsideHome(real(outside + "/secret.txt")))
    #expect(reviewTarget(outside + "/secret.txt", home: home) == .outsideHome(real(outside + "/secret.txt")))
    #expect(reviewTarget(home + "/nope.png", home: home) == .missing)
    #expect(reviewTarget(home + "/shot.png", home: home) == .open(real(home + "/shot.png")))   // 0755 screenshot still opens
    // Allowlist: link-out types and extensionless files (even without the exec bit) never open.
    for f in ["/share.afploc", "/share.ftploc", "/notes"] { #expect(reviewTarget(home + f, home: home) == .executable(real(home + f))) }
    for f in ["/page.html", "/doc.pdf"] { #expect(reviewTarget(home + f, home: home) == .open(real(home + f))) }
    let escape = home + "/../" + (outside as NSString).lastPathComponent + "/secret.txt"
    #expect(reviewTarget(escape, home: home) == .outsideHome(real(outside + "/secret.txt")))
    // A sibling folder sharing the home's name as a prefix is not inside it.
    #expect(reviewTarget(outside + "/secret.txt", home: String(outside.dropLast(3))) != .open(real(outside + "/secret.txt")))
    // Only what opens is reviewable: no missing, outside-home (/private/tmp), executable or link-out items.
    #expect(["/a.png", "/shots", "/shot.png", "/page.html", "/doc.pdf"].allSatisfy { isReviewable(home + $0, home: home) })
    #expect(!["/X.app", "/run.command", "/script", "/innocent.png", "/link.txt", "/nope.png",
      "/share.afploc", "/share.ftploc", "/notes"].contains { isReviewable(home + $0, home: home) })
    #expect(!isReviewable(outside + "/secret.txt", home: home))
    #expect(!isReviewable("/private/tmp", home: home))
}

@Test func reviewFilterUsesCountNotStatus() {
    #expect(TaskFilter.review.matches(.done, unreviewed: 2))
    #expect(!TaskFilter.review.matches(.waiting))
    #expect(TaskFilter.all.matches(.done, unreviewed: 0))
}

@Test func promptsAskTeamsToListReviewItems() {
    let p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    #expect(teamPrompt(name: "t", task: "x", p).contains("## For Alex to review"))
    #expect(importBrief(name: "t", task: "x", p).contains("## For Alex to review"))
    #expect(managerPrompt(p).contains("## For Alex to review"))
    #expect(teamPrompt(name: "t", task: "x", p).contains("At most 3 items"))
    #expect(managerPrompt(p).contains("When you act on a review item"))
}

@Test func dashInFileNameWithoutNoteKeepsWholePath() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rv-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let file = dir + "/Session 2026-11-01 - topic.md"
    try "x".write(toFile: file, atomically: true, encoding: .utf8)
    let items = parseReview("## For Alex to review\n- [ ] \(file)\n- [ ] \(dir) - folder note", user: "Alex", home: "/h")
    #expect(items.map(\.path) == [file, dir])
    #expect(items.map(\.note) == ["", "folder note"])
}

@Test func doneTaskKeepsUntickedItemsCancelledNeedsFlag() {
    let text = """
    ## For Alex to review
    - [ ] /Users/sam/a.png — plain
    - [ ] /Users/sam/b.png — check this (needs Alex)
    - [ ] /Users/sam/c.png (NEEDS alex)
    - [x] /Users/sam/d.png — reviewed (needs Alex)
    """
    let items = parseReview(text, user: "Alex", home: "/Users/sam")
    #expect(items.map { countsTowardReview($0, taskDone: false, user: "Alex") } == [true, true, true, false])
    #expect(items.map { countsTowardReview($0, taskDone: true, user: "Alex") } == [false, true, true, false])
    #expect(!countsTowardReview(items[1], taskDone: true, user: "Anna"))
    let c = ReviewCount(items, user: "Alex")
    #expect(reviewChipCount(.running, c) == 3 && reviewChipCount(.waiting, c) == 3)
    #expect(reviewChipCount(.done, c) == 3 && reviewChipCount(.cancelled, c) == 2)
    let plain = ReviewCount(Array(items.prefix(1)), user: "Alex")
    #expect(reviewChipCount(.done, plain) == 1 && reviewChipCount(.cancelled, plain) == 0)
    let ticked = ReviewCount(Array(items.suffix(1)), user: "Alex")
    #expect(reviewChipCount(.done, ticked) == 0)
    #expect(reviewChipCount(.todo, nil) == 0)
}

@Test func splitDocImagesResolvesOnlyInsideHome() throws {
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("md-\(UUID().uuidString)").resolvingSymlinksInPath().path
    let outside = home + "-out"
    defer { try? fm.removeItem(atPath: home); try? fm.removeItem(atPath: outside) }
    try fm.createDirectory(atPath: home + "/docs/img", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
    for p in [home + "/docs/img/a.png", home + "/top.png", outside + "/x.png", home + "/docs/notes.txt"] { fm.createFile(atPath: p, contents: Data([1])) }
    try fm.createSymbolicLink(atPath: home + "/docs/link.png", withDestinationPath: outside + "/x.png")
    let md = """
    # Title
    ![shot](img/a.png)
    text ![inline](img/a.png) stays text
    ![up](../top.png "title")
    ![tilde](~/top.png)
    ![escape](../../\((outside as NSString).lastPathComponent)/x.png)
    ![link](link.png)
    ![web](https://example.com/a.png)
    ![txt](notes.txt)
    ```
    ![fenced](img/a.png)
    ```
    """
    let segs = splitDocImages(md, dir: home + "/docs", home: home)
    #expect(segs == [
        .text("# Title"),
        .image(alt: "shot", path: home + "/docs/img/a.png"),
        .text("text ![inline](img/a.png) stays text"),
        .image(alt: "up", path: home + "/top.png"),
        .image(alt: "tilde", path: home + "/top.png"),
        .image(alt: "escape", path: nil),
        .image(alt: "link", path: nil),
        .image(alt: "web", path: nil),
        .image(alt: "txt", path: nil),
        .text("```\n![fenced](img/a.png)\n```"),
    ])
    #expect(isTextDoc("/a/B.MD") && isTextDoc("/a/b.txt") && !isTextDoc("/a/b.pdf"))
}

@Test func reviewCommentGoesToTeamOrManagerOnOneLine() {
    #expect(reviewCommentMessage(path: "/Users/sam/a.png", text: "make it\nbigger", team: "x", user: "Alex", toManager: false)
        == "[BOSS] REVIEW COMMENT from Alex on /Users/sam/a.png (an item you listed; act on it: fix, redo or answer, then log it): make it bigger")
    let m = reviewCommentMessage(path: "/Users/sam/a.png", text: "ok", team: "x", user: "Alex", toManager: true)!
    #expect(m.contains("team \"x\"") && m.contains("/Users/sam/a.png") && m.hasSuffix(": ok"))
    #expect(reviewCommentMessage(path: "/Users/sam/a.png", text: " \n\u{1b} ", team: "x", user: "Alex", toManager: false) == nil)
}

@Test func reviewCommentHistoryKeepsLastFiveAndRoundTrips() throws {
    var all: ReviewComments = [:]
    for i in 0..<7 { addReviewComment(ReviewComment(text: "\(i)", to: "x", at: Date(timeIntervalSince1970: Double(i))), path: "/p", to: &all) }
    #expect(all["/p"]!.map(\.text) == ["2", "3", "4", "5", "6"])
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rc-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(loadReviewComments(url).isEmpty)
    try saveReviewComments(all, to: url)
    #expect(loadReviewComments(url) == all)
}

/// `boss task <id> --status done` lists exactly what would linger in REVIEW: unticked and openable.
@Test func lingeringReviewLinesSkipsTickedAndMissing() throws {
    let home = NSTemporaryDirectory() + "linger-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: home) }
    for f in ["a.png", "b.html"] { try "x".write(toFile: home + "/" + f, atomically: true, encoding: .utf8) }
    let text = """
    ## For Alex to review
    - [ ] \(home)/a.png — shot
    - [x] \(home)/b.html — already seen
    - [ ] \(home)/gone.png — missing file
    """
    #expect(lingeringReviewLines(text, user: "Alex", home: home) == ["- [ ] \(home)/a.png — shot"])
    #expect(lingeringReviewLines("no section", user: "Alex", home: home).isEmpty)
}

@Test func reviewListAndRefsForBossReview() throws {
    let home = NSTemporaryDirectory() + "rvskip-\(UUID().uuidString)"
    try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: home) }
    for f in ["a.png", "b.png", "c.png", "same.png"] { try "x".write(toFile: home + "/" + f, atomically: true, encoding: .utf8) }
    let one = """
    ## For Alex to review
    - [ ] \(home)/a.png — shot
    - [x] \(home)/b.png — seen
    - [-] \(home)/c.png — skipped
    - [ ] \(home)/same.png — in two logs
    - [ ] \(home)/gone.png — missing file
    """
    let two = """
    ## For Alex to review
    - [ ] \(home)/same.png — again
    - [ ] \(home)/b.png — cancelled task, no flag
    """
    let logs = [ReviewLog(taskID: "tk7q2", title: "One", team: "one", cancelled: false, path: "/L/one.md", items: parseReview(one, user: "Alex", home: home)),
                ReviewLog(taskID: "tzzzz", title: "Two", team: "two", cancelled: true, path: "/L/two.md", items: parseReview(two, user: "Alex", home: home))]
    let list = reviewList(logs, user: "Alex", home: home)
    #expect(list.map { $0.id.split(separator: ".").prefix(2).joined(separator: ".") } == ["tk7q2.2", "tk7q2.4", "tk7q2.5"])
    #expect(list.map(\.skipped) == [false, true, false])
    // Ids, ^-prefixed ids and a unique path resolve; grouped per log.
    let r = try resolveReviewRefs(["tk7q2.2", "^tk7q2.5"], in: logs, skip: true, home: home)
    #expect(r["/L/one.md"]?.map(\.line) == [1, 4])
    #expect(try resolveReviewRefs(["\(home)/c.png"], in: logs, skip: false, home: home)["/L/one.md"]?.map(\.line) == [3])
    // Errors: a path in two logs, an id in the wrong state, an unknown task, garbage.
    #expect(throws: ReviewRefError.self) { try resolveReviewRefs(["\(home)/same.png"], in: logs, skip: true, home: home) }
    #expect(throws: ReviewRefError.self) { try resolveReviewRefs(["tk7q2.4"], in: logs, skip: true, home: home) }
    #expect(throws: ReviewRefError.self) { try resolveReviewRefs(["tk7q2.2", "tqqqq.2"], in: logs, skip: true, home: home) }
    #expect(throws: ReviewRefError.self) { try resolveReviewRefs(["foo"], in: logs, skip: true, home: home) }
    // The listed id (with its path tag) resolves; after a line is inserted above, it names nothing
    // instead of the item that moved onto that line.
    #expect(try resolveReviewRefs([list[0].id], in: logs, skip: true, home: home)["/L/one.md"]?.map(\.line) == [1])
    let moved = one.replacingOccurrences(of: "## For Alex to review\n", with: "## For Alex to review\n- [ ] \(home)/b.png — inserted\n")
    let logs2 = [ReviewLog(taskID: "tk7q2", title: "One", team: "one", cancelled: false, path: "/L/one.md",
                           items: parseReview(moved, user: "Alex", home: home), otherIDs: ["taaaa"])]
    #expect(throws: ReviewRefError.self) { try resolveReviewRefs([list[0].id], in: logs2, skip: true, home: home) }
    // Another task of the same team resolves to the same log.
    #expect(try resolveReviewRefs(["taaaa.2"], in: logs2, skip: true, home: home)["/L/one.md"]?.map(\.line) == [1])
}

@Test func reviewBodyParsesSkipAndUnskip() throws {
    let d = try #require(BossCLI.reviewBody(["skip", "tk7q2.2", "~/a.png"]))
    let o = try JSONSerialization.jsonObject(with: d) as! [String: Any]
    #expect(o["refs"] as? [String] == ["tk7q2.2", "~/a.png"] && o["skip"] as? Bool == true)
    #expect((try JSONSerialization.jsonObject(with: try #require(BossCLI.reviewBody(["unskip", "tk7q2.2"]))) as! [String: Any])["skip"] as? Bool == false)
    #expect(BossCLI.reviewBody(["skip"]) == nil)
    #expect(BossCLI.reviewBody(["skip", "--all"]) == nil)
    #expect(BossCLI.reviewBody(["done", "tk7q2.2"]) == nil)
}
