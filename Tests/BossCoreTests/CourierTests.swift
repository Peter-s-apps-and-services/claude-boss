import Foundation
import Testing
@testable import BossCore

// MARK: screen + key classification

@Test func promptBoxReadsClaudeCodeScreen() {
    let rule = String(repeating: "─", count: 40)
    #expect(promptBox(rows: ["Claude Code", rule, "❯\u{a0}", rule, "  ? for shortcuts"]) == .empty)
    // Placeholder is dim; the app blanks dim cells before this sees the row.
    #expect(promptBox(rows: [rule, "❯\u{a0}                         ", rule]) == .empty)
    #expect(promptBox(rows: [rule, "❯ hello wor", rule]) == .draft)
    #expect(promptBox(rows: ["\0\0◐ medium\0", rule, "❯      \0\0\0\0", rule + "\0"]) == .empty)
    #expect(promptBox(rows: [rule, "❯ ", "  second line", rule]) == .draft)
    // A dialog's menu cursor is not the prompt box; no rule under it means not found either.
    #expect(promptBox(rows: ["Trust this folder?", "❯ No, exit", "  Yes"]) == .notFound)
    #expect(promptBox(rows: [rule, "❯ hello"]) == .notFound)
    // --name (every Boss session) puts the name in the top rule; captured from claude 2.1.318.
    let named = String(repeating: "─", count: 75) + " mgr-test ─"
    #expect(promptBox(rows: ["❯ reply with just: ok", "⏺ ok", named, "❯\u{a0}", rule, "  mgr · $1.23"]) == .empty)
    #expect(promptBox(rows: [named, "❯ x", rule]) == .draft)
    // The last box wins (an old one may still be in view above).
    #expect(promptBox(rows: [rule, "❯ old", rule, "out", rule, "❯ ", rule]) == .empty)
}

@Test func typingIgnoresTerminalReplies() {
    func b(_ s: String) -> [UInt8] { Array(s.utf8) }
    #expect(isTyping(b("a")))
    #expect(isTyping(b("\r")))
    #expect(isTyping(b("\u{1b}[A")))           // up arrow recalls history: a draft
    #expect(isTyping(b("\u{1b}[115;5u")))      // kitty-encoded key
    #expect(!isTyping(b("\u{1b}[I")))          // focus in
    #expect(!isTyping(b("\u{1b}[<0;10;5M")))   // mouse
    #expect(!isTyping(b("\u{1b}[12;40R")))     // cursor position report
    #expect(!isTyping(b("\u{1b}[?1u")))        // kitty flags reply
    #expect(!isTyping(b("\u{1b}]11;rgb:0/0/0\u{7}")))
}

// MARK: delivery, against a model of Claude Code's box (Ctrl+S stash, restore on submit)

@MainActor
final class FakeBox {
    var value = ""
    var stash: String?
    var submitted: [String] = []
    var stashWorks = true
    var visible = true
    var reads = 0
    var ctrlS = 0
    /// The stash shows only after this many more reads (a slow redraw).
    var lateReads = 0
    var shown: String?
    var screen: PromptBox {
        reads += 1
        if lateReads > 0 { lateReads -= 1 } else { shown = value }
        return visible ? ((shown ?? value).isEmpty ? .empty : .draft) : .notFound
    }

    func feed(_ bytes: [UInt8]) {
        for c in String(decoding: bytes, as: UTF8.self) {
            switch c {
            case "\u{13}":
                ctrlS += 1
                guard stashWorks else { continue }
                if !value.isEmpty { stash = value; value = "" } else if let s = stash { value = s; stash = nil }
            case "\r":
                submitted.append(value); value = stash ?? ""; stash = nil
            default: value.append(c)
            }
        }
    }
}

@MainActor
func makeCourier(_ box: FakeBox, ready: Bool = true) -> Courier {
    Courier(tick: 0.02, write: { box.feed($0) }, screen: { box.screen }, ready: { ready })
}

@MainActor
func settle(_ c: Courier, _ seconds: Double = 2) async {
    for _ in 0..<Int(seconds * 100) where c.delivering || !c.outbox.isEmpty {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
func userTypes(_ c: Courier, _ box: FakeBox, _ s: String) {
    for ch in s { let b = Array(String(ch).utf8); if c.key(b) { box.feed(b) } }
}

@Test @MainActor func emptyBoxSendsAtOnce() async {
    let box = FakeBox(), c = makeCourier(box)
    c.send("[BOSS] RUN RESULT x: exit 0")
    await settle(c)
    #expect(box.submitted == ["[BOSS] RUN RESULT x: exit 0"])
    #expect(box.value == "" && box.stash == nil)
}

@Test @MainActor func draftIsStashedAndRestoredWithKeysTypedMeanwhile() async {
    let box = FakeBox(), c = makeCourier(box)
    userTypes(c, box, "hello wor")
    try? await Task.sleep(for: .milliseconds(50))
    c.send("[BOSS] ANSWER Q1: yes")
    #expect(c.delivering)
    userTypes(c, box, "ld")   // lands mid-delivery: held, not merged into the note
    await settle(c)
    #expect(box.submitted == ["[BOSS] ANSWER Q1: yes"])
    #expect(box.value == "hello world")
    box.feed([0x0d])
    #expect(box.submitted == ["[BOSS] ANSWER Q1: yes", "hello world"])
}

@Test @MainActor func userOwnStashHoldsInsteadOfOverwriting() async {
    let box = FakeBox(), c = makeCourier(box)
    userTypes(c, box, "saved"); userTypes(c, box, "\u{13}"); userTypes(c, box, "new draft")
    #expect(box.stash == "saved")
    c.send("[BOSS] note")
    await settle(c, 0.3)
    #expect(box.submitted.isEmpty && box.value == "new draft" && box.stash == "saved")
    #expect(c.heldSince != nil && c.outbox.count == 1)
    #expect(!c.showsBadge() && c.showsBadge(now: Date() + Courier.badgeAfter))
    // Sam submits: Claude Code pops his stash into the box, so it is a plain draft now.
    userTypes(c, box, "\r"); c.promptSubmitted("new draft")
    await settle(c)
    #expect(box.submitted == ["new draft", "[BOSS] note"])
    #expect(box.value == "saved" && c.heldSince == nil)
}

@Test @MainActor func stashThatDoesNotClearHoldsAndNeverTypesOverDraft() async {
    let box = FakeBox(), c = makeCourier(box)
    box.stashWorks = false
    userTypes(c, box, "half typed")
    c.send("[BOSS] note")
    await settle(c, 0.3)
    #expect(box.submitted.isEmpty && box.value == "half typed")
    #expect(c.heldSince != nil)
    // Held: hooks keep calling flush(), yet one retry timer runs and Ctrl+S is never pressed again.
    for _ in 0..<10 { c.flush() }
    let r0 = box.reads
    try? await Task.sleep(for: .milliseconds(200))   // 10 ticks
    #expect(box.ctrlS == 1)
    #expect(box.reads - r0 <= 14)
}

@Test @MainActor func slowStashRedrawStillDelivers() async {
    let box = FakeBox(), c = makeCourier(box)
    userTypes(c, box, "draft")
    try? await Task.sleep(for: .milliseconds(30))
    _ = box.screen   // settle what is shown
    box.lateReads = 12   // the stash shows a little more than 1 tick late
    c.send("[BOSS] note")
    await settle(c)
    #expect(box.submitted == ["[BOSS] note"] && box.value == "draft" && box.ctrlS == 1)
}

@Test @MainActor func heldEnterIsReplayedApartFromText() async {
    var writes: [[UInt8]] = []
    let box = FakeBox()
    let c = Courier(tick: 0.02, write: { writes.append($0); box.feed($0) }, screen: { box.screen }, ready: { true })
    c.send("[BOSS] note")
    userTypes(c, box, "hi\r")
    await settle(c)
    #expect(box.submitted == ["[BOSS] note", "hi"])
    #expect(writes.suffix(2) == [Array("hi".utf8), [0x0d]])
}

@Test @MainActor func unseenBoxSendsOnlyWhenUserHasNotTyped() async {
    let box = FakeBox(), c = makeCourier(box)
    box.visible = false
    c.send("[BOSS] one")
    await settle(c)
    #expect(box.submitted == ["[BOSS] one"])
    userTypes(c, box, "draft")
    c.send("[BOSS] two")
    await settle(c, 0.3)
    #expect(box.submitted == ["[BOSS] one"] && c.heldSince != nil)
}

@Test @MainActor func notReadyWaitsForFlush() async {
    let box = FakeBox(), c = makeCourier(box, ready: false)
    c.send("[BOSS] x")
    await settle(c, 0.2)
    #expect(box.submitted.isEmpty && c.outbox == ["[BOSS] x"] && c.heldSince == nil)
}

@Test @MainActor func queuedMessagesStaySeparate() async {
    let box = FakeBox(), c = makeCourier(box)
    c.send("a"); c.send("b"); c.send("c")
    await settle(c)
    #expect(box.submitted == ["a", "b", "c"])
}

// MARK: false holds (badge while Sam's box is empty)

@Test @MainActor func keysThatLeaveNoDraftDoNotHoldOnceTheBoxWasSeenEmpty() async {
    let box = FakeBox(), c = makeCourier(box)
    userTypes(c, box, "\u{1b}"); box.value = ""   // Esc: a key, but no text in the box
    c.send("[BOSS] one")             // box seen empty: sent, and that proves no draft
    await settle(c)
    box.visible = false              // Ctrl+O transcript view: no box on screen
    c.send("[BOSS] two")
    await settle(c)
    #expect(box.submitted == ["[BOSS] one", "[BOSS] two"] && c.heldSince == nil)
}

@Test @MainActor func holdThenNotReadyDropsTheBadgeAndLogsTransitionsOnly() async {
    let box = FakeBox()
    var ready = true, logs: [String] = []
    let c = Courier(tick: 0.02, write: { box.feed($0) }, screen: { box.screen }, ready: { ready },
                    log: { logs.append($0) })
    userTypes(c, box, "saved"); userTypes(c, box, "\u{13}"); userTypes(c, box, "new draft")
    c.send("[BOSS] secret note")
    try? await Task.sleep(for: .milliseconds(300))   // ~15 retries
    #expect(c.heldSince != nil && c.holdReason?.contains("own Ctrl+S stash") == true)
    #expect(c.holdReason?.contains("Sam") == false)   // every user reads it: no hardcoded name
    #expect(logs.count == 1 && logs[0].hasPrefix("courier: hold"))
    ready = false; c.flush()         // a permission came up: not a draft hold any more
    try? await Task.sleep(for: .milliseconds(100))   // a retry in flight ends first
    #expect(c.heldSince == nil && c.holdReason == nil && c.outbox.count == 1)
    #expect(logs.count == 2 && logs[1].hasPrefix("courier: release"))
    #expect(!logs.contains { $0.contains("secret") })
}

@Test @MainActor func deliverNowSendsPastAnUnseenBoxButNeverTypesOverADraft() async {
    let box = FakeBox(), c = makeCourier(box)
    box.visible = false
    userTypes(c, box, "x\u{7f}")         // typed and deleted; the box cannot be seen
    box.value = ""
    c.send("[BOSS] one")
    await settle(c, 0.3)
    #expect(box.submitted.isEmpty && c.holdReason?.contains("not visible") == true)
    #expect(c.holdReason?.contains("Sam") == false)
    c.deliverNow()
    await settle(c)
    #expect(box.submitted == ["[BOSS] one"] && c.heldSince == nil && c.holdReason == nil)
    // A real draft with Sam's own stash stays held, DELIVER NOW or not.
    box.visible = true
    userTypes(c, box, "saved"); userTypes(c, box, "\u{13}"); userTypes(c, box, "new draft")
    c.send("[BOSS] two")
    await settle(c, 0.3)
    c.deliverNow()
    await settle(c, 0.3)
    #expect(box.submitted == ["[BOSS] one"] && box.value == "new draft" && box.stash == "saved")
}

@Test @MainActor func lateHookOfAQueuedNoteKeepsSamStash() async {
    let box = FakeBox(), c = makeCourier(box)
    c.send("[BOSS] note 1")   // claude is busy: queued, its UserPromptSubmit fires later
    await settle(c)
    userTypes(c, box, "saved"); userTypes(c, box, "\u{13}"); userTypes(c, box, "new draft")
    c.promptSubmitted("[BOSS] note 1")   // the queued note's hook, after delivery
    c.send("[BOSS] note 2")
    await settle(c, 0.3)
    #expect(box.stash == "saved" && box.value == "new draft" && c.outbox.count == 1)
    userTypes(c, box, "\r"); c.promptSubmitted("new draft")   // Sam's own submit releases it
    await settle(c)
    #expect(box.submitted == ["[BOSS] note 1", "new draft", "[BOSS] note 2"])
}

@Test @MainActor func lateHookOfSamQueuedPromptKeepsHisNewStash() async {
    let box = FakeBox(), c = makeCourier(box)
    userTypes(c, box, "foo"); userTypes(c, box, "\r")   // claude is busy: queued, its hook fires later
    userTypes(c, box, "bar"); userTypes(c, box, "\u{13}"); userTypes(c, box, "baz")
    c.promptSubmitted("foo")   // the late hook of "foo", after his new stash
    c.send("[BOSS] note")
    await settle(c, 0.3)
    #expect(box.stash == "bar" && box.value == "baz" && c.outbox.count == 1)
    userTypes(c, box, "\r"); c.promptSubmitted("baz")   // his Enter on a draft: stash popped, released
    await settle(c)
    #expect(box.submitted == ["foo", "baz", "[BOSS] note"] && box.value == "bar")
}
