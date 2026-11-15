import Foundation
import Testing
@testable import BossCore

private let log = """
# boss-x
## 2026-11-02
- [ ] not a review item, wrong section
## For Sam to review
- [ ] /Users/p/shots — all screenshots
- [x] /Users/p/a.png - done one
* [X] `/Users/p/b c.pdf` – en dash note
- [ ] ~/r.md
- [ ] relative/path.png — skipped
- [?] /Users/p/odd — skipped
- [ ] /Users/p/Claude Code Session 2026-11-01 - x.md — em dash wins over hyphen
## Next
- [ ] /Users/p/after — outside the section
## for sam to review (round 2)
- [ ] /Users/p/second — second section counts too
"""

@Test func parseReviewIsTolerant() {
    let items = parseReview(log, user: "Sam", home: "/Users/p")
    #expect(items.map(\.path) == ["/Users/p/shots", "/Users/p/a.png", "/Users/p/b c.pdf", "/Users/p/r.md",
                                  "/Users/p/Claude Code Session 2026-11-01 - x.md", "/Users/p/second"])
    #expect(items.map(\.reviewed) == [false, true, true, false, false, false])
    #expect(items[0].note == "all screenshots")
    #expect(items[2].note == "en dash note")
    #expect(items[3].note == "")
    #expect(parseReview("no section", user: "Sam", home: "/Users/p").isEmpty)
}

@Test func markReviewedFlipsOnlyThatLineAndRefusesDrift() {
    let item = parseReview(log, user: "Sam", home: "/Users/p")[0]
    let out = markReviewed(log, item)!
    #expect(out.contains("- [x] /Users/p/shots — all screenshots"))
    #expect(out.contains("- [ ] not a review item"))
    #expect(out.components(separatedBy: "\n").count == log.components(separatedBy: "\n").count)
    // The line changed on disk since parsing: refused.
    #expect(markReviewed(log.replacingOccurrences(of: "all screenshots", with: "edited"), item) == nil)
    #expect(markReviewed("short", item) == nil)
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
    let p = BossPaths(vault: "/v", user: "Sam", projectsDir: "/p")
    #expect(teamPrompt(name: "t", task: "x", p).contains("## For Sam to review"))
    #expect(importBrief(name: "t", task: "x", p).contains("## For Sam to review"))
    #expect(managerPrompt(p).contains("## For Sam to review"))
    #expect(teamPrompt(name: "t", task: "x", p).contains("At most 3 items"))
    #expect(managerPrompt(p).contains("When you act on a review item"))
}

@Test func dashInFileNameWithoutNoteKeepsWholePath() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rv-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let file = dir + "/Session 2026-11-01 - topic.md"
    try "x".write(toFile: file, atomically: true, encoding: .utf8)
    let items = parseReview("## For Sam to review\n- [ ] \(file)\n- [ ] \(dir) - folder note", user: "Sam", home: "/h")
    #expect(items.map(\.path) == [file, dir])
    #expect(items.map(\.note) == ["", "folder note"])
}

@Test func doneTaskKeepsUntickedItemsCancelledNeedsFlag() {
    let text = """
    ## For Sam to review
    - [ ] /Users/p/a.png — plain
    - [ ] /Users/p/b.png — check this (needs Sam)
    - [ ] /Users/p/c.png (NEEDS sam)
    - [x] /Users/p/d.png — reviewed (needs Sam)
    """
    let items = parseReview(text, user: "Sam", home: "/Users/p")
    #expect(items.map { countsTowardReview($0, taskDone: false, user: "Sam") } == [true, true, true, false])
    #expect(items.map { countsTowardReview($0, taskDone: true, user: "Sam") } == [false, true, true, false])
    #expect(!countsTowardReview(items[1], taskDone: true, user: "Anna"))
    let c = ReviewCount(items, user: "Sam")
    #expect(reviewChipCount(.running, c) == 3 && reviewChipCount(.waiting, c) == 3)
    #expect(reviewChipCount(.done, c) == 3 && reviewChipCount(.cancelled, c) == 2)
    let plain = ReviewCount(Array(items.prefix(1)), user: "Sam")
    #expect(reviewChipCount(.done, plain) == 1 && reviewChipCount(.cancelled, plain) == 0)
    let ticked = ReviewCount(Array(items.suffix(1)), user: "Sam")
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
    #expect(reviewCommentMessage(path: "/Users/p/a.png", text: "make it\nbigger", team: "x", user: "Sam", toManager: false)
        == "[BOSS] REVIEW COMMENT from Sam on /Users/p/a.png (an item you listed; act on it: fix, redo or answer, then log it): make it bigger")
    let m = reviewCommentMessage(path: "/Users/p/a.png", text: "ok", team: "x", user: "Sam", toManager: true)!
    #expect(m.contains("team \"x\"") && m.contains("/Users/p/a.png") && m.hasSuffix(": ok"))
    #expect(reviewCommentMessage(path: "/Users/p/a.png", text: " \n\u{1b} ", team: "x", user: "Sam", toManager: false) == nil)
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
