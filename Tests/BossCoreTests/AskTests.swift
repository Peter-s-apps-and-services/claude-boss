import Foundation
import Testing
@testable import BossCore

@Test func askOptionsSplitOnPipe() {
    #expect(parseAskOptions(" a | b||c ") == ["a", "b", "c"])
    #expect(parseAskOptions("") == [])
}

@Test func optionSplitsLabelFromExplanation() {
    #expect(splitOption("Ship it") == ("Ship it", ""))
    #expect(splitOption(" Ship :: tests pass, so release today. ") == ("Ship", "tests pass, so release today."))
    #expect(splitOption("A::b::c") == ("A", "b::c"))
    #expect(splitOption("::no label") == ("::no label", ""))
    #expect(parseAskOptions("Yes::do it|No") == ["Yes::do it", "No"])
}

@Test func newQuestionValidates() {
    let ok = newQuestion(AskRequest(question: "  Ship it?\n", options: ["yes", " ", "no"], task: 3), id: "1", open: 0)
    #expect(ok.q == OpenQuestion(id: "1", question: "Ship it?", options: ["yes", "no"], task: 3))
    #expect(newQuestion(AskRequest(question: " "), id: "1", open: 0).error != nil)
    #expect(newQuestion(AskRequest(question: "q"), id: "1", open: askMaxOpen).error != nil)
    #expect(newQuestion(AskRequest(question: "q"), id: "1", open: askMaxOpenEmail).error == nil)
    #expect(newQuestion(AskRequest(question: "q"), id: "1", open: askMaxOpenEmail, limit: askMaxOpenEmail).error != nil)
    #expect(newQuestion(AskRequest(question: "q", task: 0), id: "1", open: 0).error != nil)
    #expect(newQuestion(AskRequest(question: String(repeating: "x", count: askMaxQuestion + 1)), id: "1", open: 0).error != nil)
    #expect(newQuestion(AskRequest(question: "q", options: (0...askMaxOptions).map(String.init)), id: "1", open: 0).error != nil)
}

@Test func askAnswerIsOneLine() {
    let q = OpenQuestion(id: "4", question: "Which\nones?", options: [], task: 2, taskTitle: "Import")
    #expect(askAnswerMessage(q, "all\r\nof\tthem") == "[BOSS] ANSWER Q4 (\"Which ones?\", task 2): all  of them")
    let long = OpenQuestion(id: "5", question: String(repeating: "x", count: 300), options: [], task: nil)
    #expect(askAnswerMessage(long, "y").hasPrefix("[BOSS] ANSWER Q5 (\"" + String(repeating: "x", count: 200) + "…\"): y"))
}

@Test func askLinksByNumberAndTitle() {
    let t = parseTasks("- [ ] a\n- [?] Import | t").items[1]
    #expect(OpenQuestion(id: "1", question: "q", options: [], task: 2, taskTitle: "Import").isLinked(to: t))
    #expect(OpenQuestion(id: "1", question: "q", options: [], task: 2).isLinked(to: t))
    #expect(!OpenQuestion(id: "1", question: "q", options: [], task: 2, taskTitle: "Other").isLinked(to: t))
    #expect(!OpenQuestion(id: "1", question: "q", options: [], task: 1, taskTitle: "Import").isLinked(to: t))
    #expect(newQuestion(AskRequest(question: "q", options: ["yes", "yes", "no"]), id: "1", open: 0).q?.options == ["yes", "no"])
}

@Test func askTakesTeam() {
    let q = newQuestion(AskRequest(question: "q", team: " alpha "), id: "1", open: 0).q
    #expect(q?.team == "alpha")
    #expect(newQuestion(AskRequest(question: "q", team: " "), id: "1", open: 0).q?.team == nil)
}

@Test func tileAnswerClosesOnlyTheMatchingQuestion() {
    // Intended change (0.14.26 closed 1 and 2 on any answer): only the pin carrying the answered NEEDS-HUMAN closes.
    let tasks = parseTasks("- [?] Import | alpha\n- [ ] Other | beta").items
    let asks = [
        OpenQuestion(id: "1", question: "Alpha: approve the Q444 results summary?", options: [], task: nil, team: "alpha"),
        OpenQuestion(id: "2", question: "alpha asks: Grant read-only log access for the import?", options: [], task: 1, taskTitle: "Import"),
        OpenQuestion(id: "3", question: "Grant read-only log access for the import?", options: [], task: 2, taskTitle: "Other"),
        OpenQuestion(id: "4", question: "Grant read-only log access for the import?", options: [], task: nil),
        OpenQuestion(id: "5", question: "Which onboarding scenarios for Q447?", options: [], task: nil, team: "alpha"),
    ]
    let nh = "Grant read-only log access for the import? (yes/no)"
    // Truncated or longer tile text still matches its pin; other team pins, other teams and unlinked pins stay.
    #expect(asksClosed(byTeam: "alpha", needsHuman: "grant READ-ONLY log access for the import", asks: asks, tasks: tasks).map(\.id) == ["2"])
    // Both sides add text the other lacks: no match, so the pin stays (the safe miss).
    #expect(asksClosed(byTeam: "alpha", needsHuman: nh, asks: asks, tasks: tasks).isEmpty)
    #expect(askClosedInTileMessage(asks[0], team: "alpha", answer: "yes\nship it") == "[BOSS] Q1 closed: answered in alpha tile: yes ship it")
}

@Test func waitingTaskPinWithoutTeamSurvivesItsTilesOwnAnswer() {
    // 2026-12-03 (Q718, Q719, Q693): a [?] task's pin made with --task only (no --team) closed when
    // Alex answered a different NEEDS-HUMAN in that task's tile.
    let tasks = parseTasks("- [?] Import | alpha ^t1111").items
    var pin = OpenQuestion(id: "718", question: "Should the import keep the legacy CSV columns?", options: [], task: nil)
    pin.taskID = "t1111"
    #expect(pin.team == nil && pin.isLinked(to: tasks[0]))
    #expect(asksClosed(byTeam: "alpha", needsHuman: "May I restart the import worker now?", asks: [pin], tasks: tasks).isEmpty)
    #expect(asksClosed(byTeam: "alpha", needsHuman: nil, asks: [pin], tasks: tasks).isEmpty)
    // The tile's answer to that very question still closes it.
    #expect(asksClosed(byTeam: "alpha", needsHuman: "keep the legacy CSV columns?", asks: [pin], tasks: tasks).map(\.id) == ["718"])
}

@Test func unrelatedTileYesKeepsBothTeamPins() {
    let asks = [
        OpenQuestion(id: "444", question: "Review the Q444 results before the team publishes them?", options: [], task: nil, team: "alpha"),
        OpenQuestion(id: "447", question: "Which onboarding scenarios should the team run?", options: [], task: nil, team: "alpha"),
    ]
    #expect(asksClosed(byTeam: "alpha", needsHuman: "May I read the app log read-only to check the crash?", asks: asks, tasks: []).isEmpty)
    #expect(asksClosed(byTeam: "alpha", needsHuman: nil, asks: asks, tasks: []).isEmpty)
    #expect(asksClosed(byTeam: "alpha", needsHuman: "Needs your input", asks: asks, tasks: []).isEmpty)
    #expect(!pinMatches("yes", needsHuman: "yes"))   // too short to trust
    // A short pin inside a longer, unrelated tile question stays open.
    #expect(!pinMatches("Approve the release?", needsHuman: "Before I approve the release notes draft, may I read the crash log?"))
    #expect(asksClosed(byTeam: "alpha", needsHuman: "Which onboarding scenarios should the team run?", asks: asks, tasks: []).map(\.id) == ["447"])
}

@Test func taskStatusClosesLinkedPinsOnlyWhenDoneOrCancelled() {
    let items = parseTasks("- [/] Import | alpha ^t1111\n- [/] Report | alpha ^t2222\n- [ ] Solo | gamma ^t3333").items
    let asks = [
        OpenQuestion(id: "449", question: "q", options: [], task: nil, team: "alpha"),   // team only
        { var q = OpenQuestion(id: "450", question: "q", options: [], task: 1, taskTitle: "Import", team: "alpha"); q.taskID = "t1111"; return q }(),
        OpenQuestion(id: "451", question: "q", options: [], task: nil, team: "gamma"),
    ]
    // [?] -> [/]: nothing closes, both linked pins reported as kept.
    let resumed = asksForTaskChange(from: .waiting, to: items[0], asks: asks, tasks: items)
    #expect(resumed.close.isEmpty && resumed.keep.map(\.id) == ["449", "450"])
    #expect(taskPinNotes(resumed) == ["keeps Q449 open: q", "keeps Q450 open: q"])
    // [?] -> [x]: its own pin closes; the team-only pin stays while Report still runs on alpha.
    let done = parseTasks("- [x] Import | alpha ^t1111\n- [/] Report | alpha ^t2222").items
    let r = asksForTaskChange(from: .waiting, to: done[0], asks: asks, tasks: done)
    #expect(r.close.map(\.id) == ["450"] && r.keep.map(\.id) == ["449"])
    #expect(taskPinNotes(r).first == "closes Q450 (unanswered): q")
    // [?] -> [-] on the team's only task closes its team pin too.
    let gone = parseTasks("- [-] Solo | gamma ^t3333").items
    #expect(asksForTaskChange(from: .waiting, to: gone[0], asks: asks, tasks: gone).close.map(\.id) == ["451"])
    // Intended change (2026-12-03 review): [/] -> [x] closes too, so a pin kept on [?] -> [/] does not outlive its task.
    #expect(asksForTaskChange(from: .running, to: done[0], asks: asks, tasks: done).close.map(\.id) == ["450"])
    #expect(asksForTaskChange(from: .done, to: done[0], asks: asks, tasks: done).close.isEmpty)   // already done: no change
    // A [ ] backlog line on the team does not keep the team-only pin open.
    let backlog = parseTasks("- [x] Import | alpha ^t1111\n- [ ] Later | alpha ^t2222").items
    #expect(asksForTaskChange(from: .waiting, to: backlog[0], asks: asks, tasks: backlog).close.map(\.id) == ["449", "450"])
    // Cancelling a backlog line ([ ] -> [-]) never closes a team-only pin.
    let tidy = parseTasks("- [-] Old idea | alpha ^t1111").items
    #expect(asksForTaskChange(from: .todo, to: tidy[0], asks: asks, tasks: tidy).close.map(\.id) == ["450"])
    #expect(askClosedTaskMessage(asks[1], task: done[0]) == "[BOSS] Q450 closed: unanswered, task t1111 \"Import\" set done")
}

@Test func onlyUserPromptsCount() {
    #expect(isUserPrompt("yes, go"))
    #expect(!isUserPrompt("[BOSS] AFK ON"))
    #expect(!isUserPrompt("/give-it-your-best [BOSS] AFK ON"))
    #expect(!isUserPrompt("<cross-session-message from=\"mgr\">hi"))
    #expect(!isUserPrompt("  "))
    #expect(!isUserPrompt(nil))
}

@Test func taskStatusChangesCarryTheOldStatus() {
    let old = parseTasks("- [?] A | t1 ^t1111\n- [/] B | t2 ^t2222\n- [ ] C").items
    let new = parseTasks("- [ ] C\n- [x] B | t2 ^t2222\n- [?] A | t1 ^t1111").items
    let c = taskStatusChanges(old: old, new: new)
    #expect(c.map(\.task.title) == ["B"] && c.first?.from == .running)
    #expect(taskStatusChanges(old: old, new: []).isEmpty)
}

@Test func tileMatchUsesTheFirstLineAndCountsLetters() {
    let asks = [OpenQuestion(id: "1", question: "Ship now or wait? (release 0.14.38)", options: ["Ship now", "Wait"], task: nil, team: "alpha")]
    // Option lines under the NEEDS-HUMAN are not part of the pin's question.
    #expect(asksClosed(byTeam: "alpha", needsHuman: "Ship now or wait?\n- Ship now\n- Wait", asks: asks, tasks: []).map(\.id) == ["1"])
    // A short lead-in line: the whole text still matches a pin that carries it.
    let lead = [OpenQuestion(id: "2", question: "Quick check: May I restart the import worker now?", options: [], task: nil, team: "alpha")]
    #expect(asksClosed(byTeam: "alpha", needsHuman: "Quick check:\nMay I restart the import worker now?", asks: lead, tasks: []).map(\.id) == ["2"])
    // "may i deploy" is 12 characters but 10 letters: too short to trust.
    #expect(!pinMatches("Before release, may I deploy the docs site?", needsHuman: "May I deploy?"))
}

@Test func tasksLeavingWaitingMatchByTitle() {
    let old = parseTasks("- [?] A | t1\n- [?] B | t2\n- [ ] C").items
    let new = parseTasks("- [ ] C\n- [/] A | t1\n- [?] B | t2").items   // reordered: A moved, still there
    #expect(tasksLeftWaiting(old: old, new: new).map(\.title) == ["A"])
    #expect(tasksLeftWaiting(old: old, new: []).isEmpty)   // half-synced file closes nothing
}

@Test func askFollowup() throws {
    var r = AskRequest(question: "Ship it?")
    r.followup = "Q437"; r.note = "  Yes: https://x.example/llms.txt  "
    let q = try #require(newQuestion(r, id: "438", open: 0).q)
    #expect(q.followup == "437" && q.note == "Yes: https://x.example/llms.txt" && q.asked == nil)
    r.note = String(repeating: "x", count: askMaxQuestion + 1)
    #expect(newQuestion(r, id: "438", open: 0).error != nil)
    #expect(newQuestion(AskRequest(question: "q"), id: "1", open: 0).q?.followup == nil)
    var lower = AskRequest(question: "q"); lower.followup = "q12:"; lower.note = "n"
    #expect(newQuestion(lower, id: "13", open: 0).q?.followup == "12")
    // Intended change (2026-12-03): a new question may carry a note alone, shown as context.
    var context = AskRequest(question: "q"); context.note = "  Context: https://x.example/a  "
    let cq = newQuestion(context, id: "1", open: 0).q
    #expect(cq?.note == "Context: https://x.example/a" && cq?.followup == nil)
    // CLI: --followup and --note need --question; --followup needs --note, --note stands alone.
    let d = try #require(BossCLI.askBody(["--question", "q", "--followup", "437", "--note", "n"]))
    let back = try JSONDecoder().decode(AskRequest.self, from: d)
    #expect(back.followup == "437" && back.note == "n")
    #expect(BossCLI.askBody(["--followup", "437", "--note", "n"]) == nil)
    #expect(BossCLI.askBody(["--question", "q", "--followup", "437"]) == nil)
    let nd = try #require(BossCLI.askBody(["--question", "q", "--note", "n"]))
    let nb = try JSONDecoder().decode(AskRequest.self, from: nd)
    #expect(nb.note == "n" && nb.followup == nil)
    #expect(BossCLI.askBody(["--done", "4", "--note", "n"]) == nil)
}

@Test func askFollowupHint() {
    let q = OpenQuestion(id: "437", question: "Publish llm.txt?", options: [], task: nil)
    let m = askAnswerMessage(q, "would llms find this llm.txt?\n")
    #expect(m.hasSuffix("would llms find this llm.txt? (ends in ?: if it is a question for you, answer it, then re-pin with boss ask --question \"...\" --followup 437 --note '<your answer>')"))
    let mail = OpenQuestion(id: "9", question: "[mail 3] Reply to Dana?", options: [], task: nil)
    #expect(!askAnswerMessage(mail, "Tell her: can we move it to Thursday?").contains("ends in ?"))
    #expect(!m.contains("\n"))
    #expect(!askAnswerMessage(q, "yes").contains("ends in ?"))
}

@Test func keepReplyKeepsNewest() {
    var r: [String: String] = [:]
    for i in 1...(askMaxReplies + 5) { r = keepReply(r, id: String(i), reply: "r\(i)") }
    #expect(r.count == askMaxReplies && r["5"] == nil && r["6"] == "r6" && r[String(askMaxReplies + 5)] != nil)
    #expect(keepReply([:], id: "1", reply: String(repeating: "x", count: askMaxQuestion + 50))["1"]?.count == askMaxQuestion)
}

