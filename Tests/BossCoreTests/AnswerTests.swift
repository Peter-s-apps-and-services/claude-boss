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

@Test func saveAnswerAtCapRetiresOldestButStillReplaces() {
    let full = (1...answerMaxSaved).map { SavedAnswer(id: "\($0)", question: "q\($0)", text: "x", at: "") }
    let r = saveAnswer(AnswerRequest(question: "new", text: "x"), into: full, id: "99", at: "")
    #expect(r.error == nil && r.id == "99" && r.retired == "\(answerMaxSaved)")
    #expect(r.answers.count == answerMaxSaved && r.answers.first?.id == "99" && !r.answers.contains { $0.id == "\(answerMaxSaved)" })
    let same = saveAnswer(AnswerRequest(question: "q7", text: "y"), into: full, id: "99", at: "")
    #expect(same.id == "7" && same.retired == nil && same.answers.count == answerMaxSaved)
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
