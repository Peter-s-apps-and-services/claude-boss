import Foundation
import Testing
@testable import BossCore

private func task(_ team: String?) -> TaskItem {
    TaskItem(id: 1, status: .done, title: "t", team: team, dir: nil, waiting: nil, number: 1)
}

@Test func taskLogPathUsesTeamNameAndTestPrefix() {
    #expect(taskLogPath(team: "boss-ui", BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")) == "/v/AI/Claude Boss/Logs/boss-ui.md")
    let test = BossPaths(vault: "/s", user: "Peter", projectsDir: "/p", isTest: true)
    #expect(taskLogPath(team: "ui", test) == "/s/AI/Claude Boss/Logs/test-ui.md")
    #expect(taskLogPath(team: "test-ui", test) == "/s/AI/Claude Boss/Logs/test-ui.md")
    // Spaces and dots inside a name are legal file names, not escapes.
    #expect(taskLogPath(team: "my team v1.2", BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")) == "/v/AI/Claude Boss/Logs/my team v1.2.md")
}

@Test func taskLogPathRefusesNamesThatLeaveLogs() {
    let p = BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")
    #expect(taskLogPath(team: nil, p) == nil)
    #expect(taskLogPath(team: "", p) == nil)
    #expect(taskLogPath(team: "../Rules", p) == nil)
    #expect(taskLogPath(team: "a/b", p) == nil)
    #expect(taskLogPath(team: ".hidden", p) == nil)
    #expect(taskLogPath(team: "..", p) == nil)
}

@Test func loadTaskLogCoversEveryOutcome() throws {
    let vault = FileManager.default.temporaryDirectory.appendingPathComponent("tasklog-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: vault) }
    let p = BossPaths(vault: vault, user: "Peter", projectsDir: "/p")
    try FileManager.default.createDirectory(atPath: p.logs, withIntermediateDirectories: true)
    try "## 2026-11-01\n- done".write(toFile: p.logs + "/alpha.md", atomically: true, encoding: .utf8)

    #expect(loadTaskLog(task("alpha"), p) == .text(path: p.logs + "/alpha.md", "## 2026-11-01\n- done"))
    #expect(loadTaskLog(task("beta"), p) == .missing(path: p.logs + "/beta.md"))
    #expect(loadTaskLog(task(nil), p) == .noTeam)
    #expect(loadTaskLog(task("../x"), p) == .badTeam("../x"))
    // A directory where the file should be cannot be read as text: reported, not empty.
    try FileManager.default.createDirectory(atPath: p.logs + "/gamma.md", withIntermediateDirectories: true)
    if case .unreadable = loadTaskLog(task("gamma"), p) {} else { Issue.record("expected unreadable") }
}

@Test func sessionNoteLinksParsesAliasesHeadingsAndDedupes() {
    let log = """
    Session note: [[Claude Code Session 2026-11-01 - A]]
    see [[Claude Code Session 2026-11-01 - B|the B note]] and [[Claude Code Session 2026-11-01 - A#Summary]]
    not ours: [[Rules]] [[Tasks|t]]
    """
    #expect(sessionNoteLinks(log) == ["Claude Code Session 2026-11-01 - A", "Claude Code Session 2026-11-01 - B"])
    #expect(sessionNoteLinks("") == [])
    #expect(sessionNoteLinks("[[Claude Code Session unclosed") == [])
    #expect(sessionNoteLinks("[[]] [[ ]] [[|x]]") == [])
    #expect(sessionNoteLinks("[[Claude Code Session ../../etc]]") == [])
}

@Test func resolveSessionNotesFindsNotesAnywhereAndReportsMissing() throws {
    let vault = FileManager.default.temporaryDirectory.appendingPathComponent("notes-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: vault) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: vault + "/Tools/deep", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: vault + "/.trash", withIntermediateDirectories: true)
    try "body".write(toFile: vault + "/Tools/deep/Claude Code Session X.md", atomically: true, encoding: .utf8)
    try "old".write(toFile: vault + "/.trash/Claude Code Session Y.md", atomically: true, encoding: .utf8)

    let notes = resolveSessionNotes(["Claude Code Session X", "Claude Code Session Y"], vault: vault)
    #expect(notes[0] == SessionNote(name: "Claude Code Session X", path: vault + "/Tools/deep/Claude Code Session X.md", text: "body"))
    #expect(notes[1] == SessionNote(name: "Claude Code Session Y", path: nil, text: nil))   // trash is not the vault
    #expect(resolveSessionNotes([], vault: vault) == [])
}

@Test func teamPromptAsksForSessionNoteLink() {
    let p = BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")
    #expect(teamPrompt(name: "t", task: "x", p).contains("Session note: [["))
    #expect(importBrief(name: "t", task: "x", p).contains("Session note: [["))
}

@Test func promptsRequireRepliesAndReviewCopies() {
    let p = BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")
    let team = teamPrompt(name: "qa", task: "x", p)
    #expect(team.contains("starts with \"Reply required:\" always gets a reply"))
    #expect(team.contains("never end your turn silently"))
    #expect(team.contains("~/Downloads/claude-review/qa/"))
    var test = BossPaths(vault: "/v", user: "Peter", projectsDir: "/p", isTest: true)
    test.reviewHome = "/Users/x/scratch/home"
    let testTeam = teamPrompt(name: "qa", task: "x", test)
    #expect(testTeam.contains("/Users/x/scratch/home/Downloads/claude-review/qa/"))
    #expect(!testTeam.contains("~/Downloads/claude-review"))
    #expect(!testTeam.contains("paths are refused"))
    #expect(managerPrompt(p).contains("Start every message that needs the team to act or answer with \"Reply required:\""))
}

@Test func parseQuestionTakesLatestBlockAndOptions() {
    let log = """
    ## 2026-11-01
    ## Question for Peter
    old question
    ## 2026-11-02
    Done: stuff
    ## question for peter
    Which cmux sessions should I import?

    Context: **3** found.
    - [ ] All of them
    - [ ]   Only work ones  
    - [ ] 
    - [x] not an option
    ## Next
    ignored
    """
    let q = parseQuestion(log, user: "Peter")
    #expect(q?.options == ["All of them", "Only work ones"])
    #expect(q?.body == "Which cmux sessions should I import?\n\nContext: **3** found.\n- [x] not an option")
    // ### sub-headings stay inside the block; a block at the end of the file runs to EOF.
    #expect(parseQuestion("## Question for Peter\nQ?\n### Detail\nmore", user: "Peter")?.body == "Q?\n### Detail\nmore")
    #expect(parseQuestion("## Question for Peter\n\n## Next", user: "Peter") == nil)
    #expect(parseQuestion("no block here", user: "Peter") == nil)
    #expect(parseQuestion("## Question for Peter:\r\nQ?\r\n- [ ] yes\r\n## Next", user: "Peter") == Question(body: "Q?", options: ["yes"]))
    #expect(parseQuestion("## Question for Peter\n- [ ] yes", user: "Peter") == Question(body: "", options: ["yes"]))
    // Task tags: one team, several [?] tasks, each sheet shows only its own section.
    let multi = "## Question for Yoav (task 13)\nWho owns info@?\n## Question for Yoav - task 14\nLXP?\n## Question for Yoav\nold untagged"
    #expect(parseQuestion(multi, user: "Yoav", task: 13, shared: true)?.body == "Who owns info@?")
    #expect(parseQuestion(multi, user: "Yoav", task: 14, shared: true)?.body == "LXP?")
    #expect(parseQuestion(multi, user: "Yoav", task: 15, shared: true) == nil)            // untagged + shared: waiting text only
    #expect(parseQuestion(multi, user: "Yoav", task: 15, shared: false)?.body == "old untagged")
    #expect(parseQuestion("## Question for Yoav #7:\nQ", user: "Yoav", task: 7, shared: true)?.body == "Q")
    #expect(parseQuestion("## Question for Peterson\nQ", user: "Peter") == nil)
}

@Test func rewriteInPlaceKeepsTheInodeAndAppendsLand() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("tasks-\(UUID().uuidString).md").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    try appendToFile(path, "- [ ] one\n")        // creates
    try appendToFile(path, "- [ ] two long line\n")
    let inode = { try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? Int }
    let before = try inode()
    #expect(try rewriteInPlace(path) { $0.replacingOccurrences(of: "- [ ] two long line", with: "- [x] 2") })
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "- [ ] one\n- [x] 2\n")   // shorter: truncated
    #expect(try inode() == before)                 // no rename
    #expect(try rewriteInPlace(path) { _ in nil } == false)
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "- [ ] one\n- [x] 2\n")
    #expect(throws: (any Error).self) { try rewriteInPlace(path + ".missing") { $0 } }
}
