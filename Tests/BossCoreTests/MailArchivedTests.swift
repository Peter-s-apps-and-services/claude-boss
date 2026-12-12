import Foundation
import Testing
@testable import BossCore

private let queue = """
{"ts":"2026-12-03T10:00:00+0200","id":"2b34ce5b2aa6f980","from":"A","subject":"s","ask":"a","link":"https://mail.google.com/mail/u/0/#all/2b34ce5b2aa6f980"}
{"ts":"2026-12-03T10:05:00+0200","id":"2b34ce5b2aa6f981","from":"B","subject":"s","ask":"a"}
{"ts":"2026-12-03T10:06:00+0200","id":"not-an-id","from":"C","subject":"s","ask":"a"}

"""

@Test func mailPinsCloseOnlyWhenLabelsSayArchived() {
    let asks = [
        OpenQuestion(id: "7", question: "[mail 1] A: s - a (https://mail.google.com/mail/u/0/#all/2b34ce5b2aa6f980)", options: [], task: nil),
        OpenQuestion(id: "8", question: "[mail 2] B: s - a", options: [], task: nil),
        OpenQuestion(id: "12", question: "[mail 1] draft ready, send?", options: [], task: nil),   // hand-made: not the queue's text
        OpenQuestion(id: "9", question: "[mail 3] C: s - a", options: [], task: nil),
        OpenQuestion(id: "10", question: "Ship 2b34ce5b2aa6f980?", options: [], task: nil),   // not a mail pin
        OpenQuestion(id: "11", question: "[mail 99] gone", options: [], task: nil),
    ]
    #expect(mailPinThread(asks[0].question, queue: queue) == "2b34ce5b2aa6f980")
    #expect(mailPinThread(asks[2].question, queue: queue) == nil && mailPinThread(asks[4].question, queue: queue) == nil)
    #expect(mailPinnedFile(asks, queue: queue) == "2b34ce5b2aa6f980\n2b34ce5b2aa6f981\n")
    #expect(mailPinnedFile([], queue: queue) == "")
    let now = Date(timeIntervalSince1970: 1_796_300_000)
    let labels = "ok 1796299900\n2b34ce5b2aa6f980 archived\n2b34ce5b2aa6f981 inbox\n"
    let a = archivedThreads(labels, now: now)
    #expect(a == ["2b34ce5b2aa6f980"])
    #expect(mailPinsArchived(asks, queue: queue, archived: a).map(\.id) == ["7"])
    #expect(mailPinThread("[mail 1] draft ready, send?", queue: queue) == nil)
    #expect(mailArchivedMessage(asks[0]) == "[BOSS] Q7 closed: archived in Gmail ([mail 1]), nothing to do")
    // Stale, future, missing or malformed files close nothing.
    #expect(archivedThreads(labels, now: now + 3600).isEmpty)
    #expect(archivedThreads("ok 1796309900\n2b34ce5b2aa6f980 archived", now: now).isEmpty)
    #expect(archivedThreads(nil, now: now).isEmpty)
    #expect(archivedThreads("2b34ce5b2aa6f980 archived", now: now).isEmpty)
    #expect(archivedThreads("ok 1796299900\n2b34ce5b2aa6f980 ARCHIVED\nxyz archived\n", now: now).isEmpty)
}
