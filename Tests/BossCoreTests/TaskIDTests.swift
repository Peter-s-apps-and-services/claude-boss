import Foundation
import Testing
@testable import BossCore

/// Stable task IDs: ` ^tXXXX` tokens in Tasks.md.
private func minter(_ ids: [String]) -> () -> String {
    var rest = ids
    return { rest.removeFirst() }
}

@Test func taskIDParsedAnywhereAndStripped() {
    let r = parseTasks("""
    - [?] Fix it | t1 | /d | waiting: Sam - A or B ^tab12
    - [x] Done | t2 | /d ^tcd34 - DONE: shipped
    - [ ] Bare ^tef56
    - [ ] No id | t3
    """)
    #expect(r.badLines.isEmpty)
    #expect(r.items.map(\.key) == ["tab12", "tcd34", "tef56", nil])
    #expect(r.items[0].waiting == Waiting(who: "Sam", what: "A or B"))
    #expect(r.items[1].dir == "/d - DONE: shipped")
    #expect(r.items[2].title == "Bare")
    #expect(r.items[3].ref == "4")
    #expect(r.items[0].ref == "tab12")
}

@Test func assignAddsIDLastAndLeavesOthers() {
    let text = "# Tasks\n- [ ] A | t1 | /d ^taaaa\n- [?] B | t2 | /d | waiting: Sam - x  \n- [ ] C"
    let out = assignTaskIDs(text, mint: minter(["taaaa", "tbbbb", "tcccc"]))!   // taaaa taken: skipped
    #expect(out == "# Tasks\n- [ ] A | t1 | /d ^taaaa\n- [?] B | t2 | /d | waiting: Sam - x ^tbbbb\n- [ ] C ^tcccc")
    #expect(parseTasks(out).items[1].waiting?.what == "x")
    #expect(assignTaskIDs(out) == nil)   // nothing to do: no write, no reload loop
}

@Test func assignLeavesCRLFFileAlone() {
    #expect(assignTaskIDs("- [ ] A\r\n- [ ] B\r\n") == nil)
}

@Test func duplicatedLineGetsFreshID() {
    let out = assignTaskIDs("- [ ] A ^t1111\n- [ ] A copy ^t1111 more", mint: minter(["t2222"]))!
    #expect(out == "- [ ] A ^t1111\n- [ ] A copy more ^t2222")
}

@Test func copyPastedAboveOriginalDoesNotStealID() {
    let before = parseTasks("- [?] A ^t1111").items
    let out = assignTaskIDs("- [ ] A2 ^t1111\n- [?] A ^t1111", previous: before, mint: minter(["t2222"]))!
    #expect(out == "- [ ] A2 ^t2222\n- [?] A ^t1111")
}

@Test func lastTokenOnTheLineIsTheID() {
    let t = parseTasks("- [?] B | t | /d | waiting: t2 - blocked by ^tk7q2 ^t2222").items[0]
    #expect(t.key == "t2222")
    #expect(t.waiting?.what == "blocked by ^tk7q2")
}

@Test func pinsRestoreATokenDroppedWhileClosed() {
    var q = OpenQuestion(id: "1", question: "?", options: [], task: 1, taskTitle: "A")
    q.taskID = "t1111"
    let out = assignTaskIDs("- [?] A | t", previous: pinnedTasks([q]), mint: { Issue.record("minted"); return "t9999" })!
    #expect(parseTasks(out).items[0].key == "t1111")
}

@Test func lostTokenGetsPreviousIDBack() {
    let before = parseTasks("- [ ] A | t ^t1111\n- [?] B | t | /d | waiting: Sam - q ^t2222").items
    // mgr rewrote B's waiting field and dropped the token.
    let edited = "- [ ] A | t ^t1111\n- [?] B | t | /d | waiting: Sam - new q"
    let out = assignTaskIDs(edited, previous: before, mint: { Issue.record("minted"); return "t9999" })!
    #expect(parseTasks(out).items[1].key == "t2222")
}

@Test func idSurvivesReorderAndStatusChange() {
    let a = parseTasks("- [?] A | t1 ^t1111\n- [ ] B | t2 ^t2222").items
    let b = parseTasks("- [/] B renamed | t2 ^t2222\n- [x] A | t1 ^t1111").items
    #expect(findTask("t1111", in: a)?.title == "A")
    #expect(findTask("t1111", in: b)?.title == "A")
    #expect(findTask("^t2222", in: b)?.title == "B renamed")
    #expect(findTask("1", in: b)?.title == "B renamed")   // legacy: position
    #expect(findTask("t0000", in: b) == nil)
    #expect(findTask("9", in: b) == nil)
}

@Test func linkByIDFollowsTheTask() {
    var q = OpenQuestion(id: "1", question: "?", options: [], task: 1, taskTitle: "A")
    q.taskID = "t1111"
    let moved = parseTasks("- [ ] B ^t2222\n- [?] A renamed ^t1111").items
    #expect(!q.isLinked(to: moved[0]))
    #expect(q.isLinked(to: moved[1]))
    #expect(askClosedTaskMessage(q, task: moved[1]).contains("task t1111"))
    #expect(askAnswerMessage(q, "yes").contains(", task t1111)"))
}

@Test func legacyPinsMigrateByTitleThenPosition() {
    let tasks = parseTasks("- [ ] New top ^t0000\n- [?] A ^t1111\n- [?] B ^t2222").items
    let pins = [
        OpenQuestion(id: "1", question: "?", options: [], task: 1, taskTitle: "A"),    // A moved from 1 to 2
        OpenQuestion(id: "2", question: "?", options: [], task: 3),                    // no title: position
        OpenQuestion(id: "3", question: "?", options: [], task: 1, taskTitle: "Gone"), // task deleted: left alone
        OpenQuestion(id: "4", question: "?", options: [], task: nil),
    ]
    let m = migrateAskLinks(pins, tasks: tasks)
    #expect(m.map(\.taskID) == ["t1111", "t2222", nil, nil])
    #expect(migrateAskLinks(m, tasks: tasks) == m)
}

@Test func messagesCarryTheID() {
    let t = parseTasks("- [?] Fix | t | /d | waiting: Sam - q ^tk7q2").items[0]
    #expect(resumeMessage(t) == "[BOSS] RESUME task tk7q2: Fix")
    #expect(answerMessage(t, "go").hasPrefix("[BOSS] ANSWER task tk7q2 \"Fix\""))
}

@Test func leftWaitingMatchesByID() {
    let old = parseTasks("- [?] A | t ^t1111").items
    let new = parseTasks("- [/] A renamed | t ^t1111").items
    #expect(tasksLeftWaiting(old: old, new: new).map(\.key) == ["t1111"])
}

@Test func logHeadingTaggedWithID() {
    let log = "## Question for Sam (task t1111)\nOld?\n## Question for Sam (task 2)\nLegacy?\n## Question for Sam (task ^t2222)\nNew?"
    #expect(parseQuestion(log, user: "Sam", task: 5, key: "t1111")?.body == "Old?")
    #expect(parseQuestion(log, user: "Sam", task: 5, key: "t2222")?.body == "New?")
    #expect(parseQuestion(log, user: "Sam", task: 2, key: "t3333")?.body == "Legacy?")
}

@Test func cliTaskTakesIDOrNumber() throws {
    let a = try JSONDecoder().decode(AskRequest.self, from: BossCLI.askBody(["--question", "q", "--task", "^tk7q2"])!)
    #expect(a.taskID == "tk7q2" && a.task == nil)
    let b = try JSONDecoder().decode(AskRequest.self, from: BossCLI.askBody(["--question", "q", "--task", "3"])!)
    #expect(b.task == 3 && b.taskID == nil)
    let c = try JSONDecoder().decode(AnswerRequest.self, from: BossCLI.answerBody(["--question", "q", "--text", "t", "--task", "tk7q2"])!)
    #expect(c.taskID == "tk7q2")
}

@Test func writeTaskIDsSkipsWhenFileChangedMeanwhile() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let path = dir.appendingPathComponent("Tasks.md").path
    try "- [ ] A\n".write(toFile: path, atomically: false, encoding: .utf8)
    // mgr edits the file (python read/replace/write, same inode) between our read and write.
    let wrote = try writeTaskIDs(path) {
        try! "- [/] A\n- [ ] B\n".write(toFile: path, atomically: false, encoding: .utf8)
    }
    #expect(!wrote)
    #expect(try String(contentsOfFile: path, encoding: .utf8) == "- [/] A\n- [ ] B\n")   // their edit kept
    #expect(try writeTaskIDs(path))   // next reload: assigned
    let items = parseTasks(try String(contentsOfFile: path, encoding: .utf8)).items
    #expect(items.count == 2 && items.allSatisfy { $0.key != nil } && items[0].status == .running)
    #expect(try !writeTaskIDs(path))   // idempotent
}

@Test func taskDetailHelpers() {
    let t = TaskItem(id: 1, status: .todo, title: "Banner in Outlook (goal 3)", team: nil,
                     dir: "/x/addin - ask Kim first", waiting: nil, number: 4, key: "tk7q2")
    #expect(startMessage(t) == "[BOSS] START task tk7q2: Banner in Outlook (goal 3)")
    #expect(dirAndNote("/x/addin - ask Kim first") == ("/x/addin", "ask Kim first"))
    #expect(dirAndNote("/x/addin") == ("/x/addin", nil))
    let goals = "# Goals\n\n1. Push\n3. Outlook support\n13. Other\n"
    #expect(taskGoal(t, goals: goals) == "3. Outlook support")
    let none = TaskItem(id: 1, status: .todo, title: "Goalkeeper 3", team: nil, dir: nil, waiting: nil, number: 1)
    #expect(taskGoal(none, goals: goals) == nil)
    let missing = TaskItem(id: 1, status: .todo, title: "x", team: nil, dir: "/d - Goal 9", waiting: nil, number: 1)
    #expect(taskGoal(missing, goals: goals) == nil)
    let one = TaskItem(id: 1, status: .todo, title: "x goal 1", team: nil, dir: nil, waiting: nil, number: 1)
    #expect(taskGoal(one, goals: goals) == "1. Push")   // not "13."
    let jira = TaskItem(id: 1, status: .todo, title: "x", team: nil, dir: "/d - see goal 3", waiting: nil, number: 1)
    #expect(taskGoal(jira, goals: goals) == "3. Outlook support")
    #expect(taskGoal(t, goals: "1. Push\r\n   3. sub\r\n3. Outlook support\r\n") == "3. Outlook support")
}

@Test func sameTaskIgnoresCaseSpacingAndID() {
    #expect(sameTask("Claude Boss:  plan popover ^t0a1b", "claude boss: plan popover"))
    #expect(sameTask(" Write hello.txt ", "Write hello.txt"))
    #expect(!sameTask("Write hello.txt", "Count the words in hello.txt"))
    #expect(!sameTask("", "Write hello.txt"))
}
