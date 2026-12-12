import Foundation
import Testing
@testable import BossCore

@Test func saveAnswerValidatesAndPutsNewestFirst() {
    let a = saveAnswer(AnswerRequest(question: " Demo URL? ", text: "https://x.io ", task: 2), into: [], id: "1", at: "t1")
    #expect(a.error == nil && a.id == "1")
    #expect(a.answers == [SavedAnswer(id: "1", question: "Demo URL?", text: "https://x.io", task: 2, at: "t1")])
    let b = saveAnswer(AnswerRequest(question: "Branch?", text: "dev/m1"), into: a.answers, id: "2", at: "t2")
    #expect(b.answers.map(\.id) == ["2", "1"])
    #expect(saveAnswer(AnswerRequest(question: " ", text: "x"), into: [], id: "1", at: "").error != nil)
    #expect(saveAnswer(AnswerRequest(question: "q", text: "\n"), into: [], id: "1", at: "").error != nil)
    #expect(saveAnswer(AnswerRequest(question: "q", text: "x", task: 0), into: [], id: "1", at: "").error != nil)
    #expect(saveAnswer(AnswerRequest(question: "q", text: String(repeating: "x", count: answerMaxText + 1)), into: [], id: "1", at: "").error != nil)
}

@Test func sameQuestionReplacesAndKeepsId() {
    let first = saveAnswer(AnswerRequest(question: "What is the demo URL?", text: "old", task: 2), into: [], id: "1", at: "t1").answers
    let more = saveAnswer(AnswerRequest(question: "Other", text: "x"), into: first, id: "2", at: "t2").answers
    let r = saveAnswer(AnswerRequest(question: "what is the  demo url", text: "new"), into: more, id: "3", at: "t3")
    #expect(r.id == "1")
    #expect(r.answers.map(\.id) == ["1", "2"] && r.answers[0].text == "new" && r.answers[0].task == 2)
}

@Test func saveAnswerHasNoCap() {
    let many = (1...1000).map { SavedAnswer(id: "\($0)", question: "q\($0)", text: "x", at: "") }
    let r = saveAnswer(AnswerRequest(question: "new", text: "x"), into: many, id: "1001", at: "")
    #expect(r.error == nil && r.id == "1001" && r.answers.count == 1001 && r.answers.first?.id == "1001")
    let same = saveAnswer(AnswerRequest(question: "q7", text: "y"), into: many, id: "1001", at: "")
    #expect(same.id == "7" && same.answers.count == 1000 && same.answers.first?.text == "y")
}

@Test func answerLinksFindsWebURLsOnce() {
    let t = "Live: https://demo.x.io/a and [notes](https://n.io/c). Again https://demo.x.io/a, mail a@b.co"
    #expect(answerLinks(t) == ["https://demo.x.io/a", "https://n.io/c"])
    #expect(answerLinks("no links") == [])
}

@Test func answersSurviveStateRoundTrip() throws {
    var s = SavedState()
    s.answers = [SavedAnswer(id: "3", question: "q", text: "a", task: 1, at: "t")]
    s.nextAnswer = 4
    let back = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(s))
    #expect(back.answers == s.answers && back.nextAnswer == 4 && back.skipped == 0)
    #expect(try JSONDecoder().decode(SavedState.self, from: Data("{}".utf8)).answers.isEmpty)
}

@Test func answerCLIParses() throws {
    let d = try #require(BossCLI.answerBody(["--question", "q", "--text", "a", "--task", "3"]))
    let r = try JSONDecoder().decode(AnswerRequest.self, from: d)
    #expect(r.question == "q" && r.text == "a" && r.task == 3 && r.done == nil)
    #expect(BossCLI.answerBody(["--done", "4"]) != nil)
    #expect(BossCLI.answerBody(["--done", "4", "--text", "a"]) == nil)
    #expect(BossCLI.answerBody(["--question", "q"]) == nil)
    #expect(BossCLI.answerBody(["--question", "q", "--text"]) == nil)
    #expect(BossCLI.answerBody(["--task", "x", "--question", "q", "--text", "a"]) != nil)   // an ID now; the app checks it exists
}

@Test func reaskingAPinnedQuestionKeepsThePin() {
    var pin = SavedAnswer(id: "p", question: "pinned q", text: "x", at: ""); pin.pinned = true
    let other = SavedAnswer(id: "1", question: "other", text: "x", at: "")
    let re = saveAnswer(AnswerRequest(question: "Pinned Q?", text: "new text"), into: [other, pin], id: "99", at: "")
    #expect(re.id == "p" && re.answers.map(\.id) == ["p", "1"])
    #expect(re.answers.first?.isPinned == true && re.answers.first?.text == "new text")
}

@Test func findAnswersMatchesWordsNewestFirstAndCaps() {
    let xs = (1...30).map { SavedAnswer(id: "\($0)", question: "Where is demo \($0)?", text: $0 % 2 == 0 ? "even VPN" : "odd", at: "") }
    #expect(findAnswers(xs, query: "demo vpn").map(\.id) == stride(from: 2, through: 30, by: 2).map(String.init))
    #expect(findAnswers(xs, query: "demo").count == 20)
    #expect(findAnswers(xs, query: "demo", limit: 3).map(\.id) == ["1", "2", "3"])
    #expect(findAnswers(xs, query: "kubernetes").isEmpty)
}

@Test func pinnedFieldIsOptionalInOldState() throws {
    let old = #"{"id":"1","question":"q","text":"t","at":"x"}"#
    let a = try JSONDecoder().decode(SavedAnswer.self, from: Data(old.utf8))
    #expect(!a.isPinned)
}

@Test func answerMatchesEveryWordInQuestionOrText() {
    let a = SavedAnswer(id: "1", question: "Where is demo staging?", text: "Behind VPN on the staging host", at: "")
    #expect(answerMatches(a, query: ""))
    #expect(answerMatches(a, query: "DEMO vpn"))
    #expect(!answerMatches(a, query: "demo kubernetes"))
}

@Test func answerGroupsPutPinnedFirstThenDays() {
    var xs = [("1", "TODAY"), ("2", "TODAY"), ("3", "YESTERDAY"), ("4", "TUE 1 DEC")].map { SavedAnswer(id: $0.0, question: $0.1, text: "x", at: "") }
    #expect(answerGroups(xs, day: \.question).map(\.title) == ["TODAY", "YESTERDAY", "TUE 1 DEC"])
    xs[2].pinned = true
    let g = answerGroups(xs, day: \.question)
    #expect(g.map(\.title) == ["PINNED", "TODAY", "TUE 1 DEC"])
    #expect(g[0].answers.map(\.id) == ["3"] && g[1].answers.map(\.id) == ["1", "2"])
    #expect(answerGroups([], day: \.question).isEmpty)
}

@Test func idRangeSelectsBetweenAnchorAndClick() {
    let ids = ["a", "b", "c", "d", "e"]
    #expect(idRange(ids, from: "b", to: "d") == ["b", "c", "d"])
    #expect(idRange(ids, from: "d", to: "b") == ["b", "c", "d"])
    #expect(idRange(ids, from: nil, to: "c") == ["c"])
    #expect(idRange(ids, from: "gone", to: "c") == ["c"])
    #expect(idRange(ids, from: "a", to: "gone").isEmpty)
}

@Test func bulkDismissAndUndoRestoreOrder() {
    let xs = ["1", "2", "3", "4", "5"].map { SavedAnswer(id: $0, question: "q\($0)", text: "x", at: "2026-12-0\(6 - Int($0)!)T10:00:00Z") }
    let r = removeAnswers(["2", "4", "9"], from: xs)
    #expect(r.kept.map(\.id) == ["1", "3", "5"] && r.removed.map(\.index) == [1, 3])
    #expect(restoreAnswers(r.removed, into: r.kept).map(\.id) == ["1", "2", "3", "4", "5"])
    // two newer answers arrived meanwhile, and q4 was asked again: the newer one wins, q2 goes back by its time
    let newer = [SavedAnswer(id: "8", question: "new", text: "x", at: "2026-12-09T10:00:00Z"),
                 SavedAnswer(id: "9", question: "Q4", text: "new", at: "2026-12-08T10:00:00Z")] + r.kept
    #expect(restoreAnswers(r.removed, into: newer).map(\.id) == ["8", "9", "1", "2", "3", "5"])
    #expect(restoreAnswers([], into: xs) == xs)
}

@Test func answerGroupsMergeADayEvenOutOfOrder() {
    let xs = [("1", "TODAY"), ("2", "YESTERDAY"), ("3", "TODAY")].map { SavedAnswer(id: $0.0, question: $0.1, text: "x", at: "") }
    let g = answerGroups(xs, day: \.question)
    #expect(g.map(\.title) == ["TODAY", "YESTERDAY"] && g[0].answers.map(\.id) == ["1", "3"])
}

@Test func filterAnswersByChipAndSearch() {
    var xs = [SavedAnswer(id: "1", question: "Demo URL?", text: "x", at: ""), SavedAnswer(id: "2", question: "Branch?", text: "demo branch", at: ""),
              SavedAnswer(id: "3", question: "Other", text: "y", at: "")]
    xs[0].pinned = true; xs[1].taskID = "t0001"
    #expect(filterAnswers(xs, query: "", filter: .all).count == 3)
    #expect(filterAnswers(xs, query: " demo ", filter: .all).map(\.id) == ["1", "2"])
    #expect(filterAnswers(xs, query: "demo", filter: .pinned).map(\.id) == ["1"])
    #expect(filterAnswers(xs, query: "", filter: .task("t0001")).map(\.id) == ["2"])
    #expect(liveFilter(.task("t0001"), in: xs) == .task("t0001"))
    #expect(liveFilter(.task("gone"), in: xs) == .all)
    #expect(liveFilter(.pinned, in: [xs[2]]) == .all)
}

@Test func answerAgeAndDay() throws {
    let now = try Date("2026-12-03T15:30:00Z", strategy: .iso8601)
    #expect(answerAge("2026-12-03T15:25:00Z", now: now) == "5m")
    #expect(answerAge("2026-12-03T12:29:00Z", now: now) == "3h")
    #expect(answerAge("2026-12-01T15:30:00Z", now: now) == "2d")
    #expect(answerAge("2026-12-04T15:30:00Z", now: now) == "0m")
    #expect(answerAge("bad", now: now) == "")
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let en = Locale(identifier: "en_GB")
    #expect(answerDay("2026-12-03T01:00:00Z", now: now, calendar: cal, locale: en) == "TODAY")
    #expect(answerDay("2026-12-02T23:59:00Z", now: now, calendar: cal, locale: en) == "YESTERDAY")
    #expect(answerDay("2026-12-01T10:00:00Z", now: now, calendar: cal, locale: en) == "TUE 1 DEC")
    #expect(answerDay("bad", now: now, calendar: cal, locale: en) == "EARLIER")
    #expect(answerDay("2025-12-01T10:00:00Z", now: now, calendar: cal, locale: en) == "MON 1 DEC 2025")
}

@Test func answerFindBodyJoinsWords() throws {
    let d = try #require(BossCLI.answerFindBody(["demo", "staging"]))
    #expect(try JSONDecoder().decode([String: String].self, from: d) == ["query": "demo staging"])
    #expect(BossCLI.answerFindBody([]) == nil)
    #expect(BossCLI.answerFindBody([" "]) == nil)
}

@Test func answerClockIsTwentyFourHourWithZeros() {
    let utc = TimeZone(identifier: "UTC")!
    #expect(answerClock("2026-12-01T00:13:00Z", timeZone: utc) == "00:13")
    #expect(answerClock("2026-12-01T14:31:00Z", timeZone: utc) == "14:31")
    #expect(answerClock("2026-12-01T22:05:00Z", timeZone: TimeZone(identifier: "Europe/Athens")!) == "00:05")
    #expect(answerClock("bad", timeZone: utc) == "")
}

@Test func nextReaderSkipsRemovedAnswers() {
    let order = ["a", "b", "c", "d"]
    #expect(nextReader(after: "b", in: order, removing: ["b", "c"]) == "d")
    #expect(nextReader(after: "d", in: order, removing: ["d"]) == "c")
    #expect(nextReader(after: "a", in: order, removing: ["b"]) == "a")
    #expect(nextReader(after: nil, in: order, removing: ["a"]) == nil)
    #expect(nextReader(after: "a", in: order, removing: Set(order)) == nil)
}

@Test func togglePinsPinsAllOrUnpinsAll() {
    var xs = ["1", "2", "3"].map { SavedAnswer(id: $0, question: $0, text: "x", at: "") }
    xs[0].pinned = true
    let pinned = togglePins(["1", "2"], in: xs)
    #expect(pinned.map(\.isPinned) == [true, true, false])
    #expect(togglePins(["1", "2"], in: pinned).map(\.isPinned) == [false, false, false])
    #expect(togglePins([], in: xs) == xs)
}
