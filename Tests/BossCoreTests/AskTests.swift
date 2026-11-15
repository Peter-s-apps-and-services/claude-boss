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

@Test func tileAnswerClosesTeamAndTaskQuestions() {
    let tasks = parseTasks("- [?] Import | alpha\n- [ ] Other | beta").items
    let asks = [
        OpenQuestion(id: "1", question: "a", options: [], task: nil, team: "alpha"),
        OpenQuestion(id: "2", question: "b", options: [], task: 1, taskTitle: "Import"),   // task had no team yet
        OpenQuestion(id: "3", question: "c", options: [], task: 2, taskTitle: "Other"),
        OpenQuestion(id: "4", question: "d", options: [], task: nil),
    ]
    #expect(asksClosed(byTeam: "alpha", asks: asks, tasks: tasks).map(\.id) == ["1", "2"])
    #expect(askClosedInTileMessage(asks[0], team: "alpha", answer: "yes\nship it") == "[BOSS] Q1 closed: answered in alpha tile: yes ship it")
}

@Test func onlySamPromptsCount() {
    #expect(isUserPrompt("yes, go"))
    #expect(!isUserPrompt("[BOSS] AFK ON"))
    #expect(!isUserPrompt("/give-it-your-best [BOSS] AFK ON"))
    #expect(!isUserPrompt("<cross-session-message from=\"mgr\">hi"))
    #expect(!isUserPrompt("  "))
    #expect(!isUserPrompt(nil))
}

@Test func tasksLeavingWaitingMatchByTitle() {
    let old = parseTasks("- [?] A | t1\n- [?] B | t2\n- [ ] C").items
    let new = parseTasks("- [ ] C\n- [/] A | t1\n- [?] B | t2").items   // reordered: A moved, still there
    #expect(tasksLeftWaiting(old: old, new: new).map(\.title) == ["A"])
    #expect(tasksLeftWaiting(old: old, new: []).isEmpty)   // half-synced file closes nothing
}
