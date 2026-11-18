import Foundation
import Testing
@testable import BossCore

/// `boss task`: edit a Tasks.md line by ID, or add one.
private let file = """
# Tasks
- [/] Build it | t1 | /d - committed locally, not pushed ^taaaa
- [?] Ask | t2 | /d | waiting: Alex - A or B ^tbbbb
  - [ ] Indented | t3 ^tcccc
- [x] Done | t4 | /d ^tdddd - DONE: shipped
notes
"""

private func edit(_ ref: String?, _ f: (inout TaskEdit) -> Void) throws -> (text: String, line: String) {
    var e = TaskEdit(); e.ref = ref; f(&e)
    return try applyTaskEdit(file, e, mint: { "tnew1" })
}

@Test func taskEditStatusKeepsNoteAndIDLast() throws {
    let r = try edit("^taaaa") { $0.status = "done" }
    #expect(r.line == "- [x] Build it | t1 | /d - committed locally, not pushed ^taaaa")
    #expect(r.text == file.replacingOccurrences(of: "- [/] Build", with: "- [x] Build"))
}

@Test func taskEditFieldsAndNotes() throws {
    #expect(try edit("taaaa") { $0.team = "t9"; $0.dir = "/e" }.line == "- [/] Build it | t9 | /e - committed locally, not pushed ^taaaa")
    #expect(try edit("taaaa") { $0.note = "" }.line == "- [/] Build it | t1 | /d ^taaaa")
    #expect(try edit("taaaa") { $0.addNote = "pushed" }.line == "- [/] Build it | t1 | /d - committed locally, not pushed - pushed ^taaaa")
    #expect(try edit("tcccc") { $0.title = "Renamed" }.line == "  - [ ] Renamed | t3 ^tcccc")
    // Text after the ID moves before it; the ID stays last.
    #expect(try edit("tdddd") { $0.status = "cancelled" }.line == "- [-] Done | t4 | /d - DONE: shipped ^tdddd")
    // Clearing the team keeps an empty field so the dir stays the dir.
    #expect(try edit("taaaa") { $0.team = "" }.line == "- [/] Build it | | /d - committed locally, not pushed ^taaaa")
}

@Test func taskEditWaitingRules() throws {
    #expect(try edit("tbbbb") { $0.status = "running" }.line == "- [/] Ask | t2 | /d ^tbbbb")   // leaving [?] clears it
    #expect(try edit("tbbbb") { $0.status = "x"; $0.waiting = "Sam - fix" }.line == "- [x] Ask | t2 | /d | waiting: Sam - fix ^tbbbb")
    #expect(try edit("tbbbb") { $0.waiting = "Lee - review" }.line == "- [?] Ask | t2 | /d | waiting: Lee - review ^tbbbb")
    #expect(try edit("tbbbb") { $0.note = "n" }.line == "- [?] Ask | t2 | /d - n | waiting: Alex - A or B ^tbbbb")
    #expect(throws: TaskEditError.self) { try edit("taaaa") { $0.status = "waiting" } }
    #expect(try edit("taaaa") { $0.status = "?"; $0.waiting = "Alex - go?" }.line.hasPrefix("- [?] Build it"))
    #expect(throws: TaskEditError.self) { try edit("tbbbb") { $0.waiting = "" } }
}

@Test func taskEditRefusesBadValues() {
    for bad: (inout TaskEdit) -> Void in [
        { $0.title = "A | B" }, { $0.note = "x|y" }, { $0.waiting = "Alex - a | b" }, { $0.title = "two\nlines" },
        { $0.addNote = "see ^tzzzz" }, { $0.title = " " }, { $0.dir = "relative" }, { $0.dir = "/a - b" },
        { $0.team = "a b" }, { $0.status = "maybe" }, { _ in },
    ] {
        #expect(throws: TaskEditError.self) { try edit("taaaa", bad) }
    }
    #expect(throws: TaskEditError.self) { try edit("tzzzz") { $0.status = "done" } }
    #expect(throws: TaskEditError.self) { try edit("tcccc") { $0.note = "needs dir" } }
    #expect(throws: TaskEditError.self) { try applyTaskEdit("- [ ] A ^taaaa\r\n", { var e = TaskEdit(); e.ref = "taaaa"; e.status = "x"; return e }()) }
}

@Test func taskAddBottomTopAndEmpty() throws {
    let r = try edit(nil) { $0.title = "New"; $0.team = "t5"; $0.dir = "/p" }
    #expect(r.line == "- [ ] New | t5 | /p ^tnew1")
    #expect(r.text == file.replacingOccurrences(of: "\nnotes", with: "\n- [ ] New | t5 | /p ^tnew1\nnotes"))
    let t = try edit(nil) { $0.title = "First"; $0.top = true; $0.status = "/" }
    #expect(t.text.hasPrefix("# Tasks\n- [/] First ^tnew1\n- [/] Build it"))
    var e = TaskEdit(); e.title = "Only"
    #expect(try applyTaskEdit("# Tasks\n", e, mint: { "tnew1" }).text == "# Tasks\n- [ ] Only ^tnew1\n")
    #expect(throws: TaskEditError.self) { try edit(nil) { $0.team = "t" } }
}

@Test func taskCLIArgs() throws {
    let d = try #require(BossCLI.taskBody(["^taaaa", "--status", "done", "--add-note", "shipped"]))
    let e = try JSONDecoder().decode(TaskEdit.self, from: d)
    #expect(e.ref == "^taaaa" && e.status == "done" && e.addNote == "shipped" && e.top == nil)
    let a = try JSONDecoder().decode(TaskEdit.self, from: try #require(BossCLI.taskBody(["add", "--title", "T", "--top"])))
    #expect(a.ref == nil && a.title == "T" && a.top == true)
    #expect(BossCLI.taskBody(["taaaa", "--top"]) == nil)   // --top is for add only
    #expect(BossCLI.taskBody(["taaaa", "--status"]) == nil)
    #expect(BossCLI.taskBody(["taaaa", "--bogus", "x"]) == nil)
    #expect(BossCLI.taskBody([]) == nil)
}

@Test func taskEditReviewFindings() throws {
    var e = TaskEdit(); e.ref = "tbbbb"; e.status = "x"
    // Other lines are never touched, even one that lost its ID or a duplicate.
    let messy = "- [ ] Lost id\n- [ ] Copy ^taaaa\n- [ ] Orig ^taaaa\n- [ ] B ^tbbbb"
    #expect(try applyTaskEdit(messy, e).text == "- [ ] Lost id\n- [ ] Copy ^taaaa\n- [ ] Orig ^taaaa\n- [x] B ^tbbbb")
    // Only leaving [?] drops a waiting field.
    let w = "- [/] A | t | /d | waiting: P - x ^tbbbb"
    #expect(try applyTaskEdit(w, e).line == "- [x] A | t | /d | waiting: P - x ^tbbbb")
    // Emoji with a zero-width joiner and RTL marks are not control characters.
    e = TaskEdit(); e.ref = "tbbbb"; e.title = "👩‍💻 fix \u{200F}שלום"
    #expect(try applyTaskEdit(w, e).line.hasPrefix("- [/] 👩‍💻 fix"))
    // A dir field with no path is all note: kept on a status edit, kept as note when a dir is set.
    let n = "- [ ] A | t | committed locally ^tbbbb"
    e = TaskEdit(); e.ref = "tbbbb"; e.status = "x"
    #expect(try applyTaskEdit(n, e).line == "- [x] A | t | committed locally ^tbbbb")
    e = TaskEdit(); e.ref = "tbbbb"; e.dir = "/x"
    #expect(try applyTaskEdit(n, e).line == "- [ ] A | t | /x - committed locally ^tbbbb")
    e = TaskEdit(); e.ref = "tbbbb"; e.dir = "/a -"
    #expect(throws: TaskEditError.self) { try applyTaskEdit(n, e) }
    // add goes after the last task's indented child lines.
    e = TaskEdit(); e.title = "N"
    #expect(try applyTaskEdit("- [ ] A ^taaaa\n  - detail\nnotes", e, mint: { "tnew1" }).text == "- [ ] A ^taaaa\n  - detail\n- [ ] N ^tnew1\nnotes")
}
