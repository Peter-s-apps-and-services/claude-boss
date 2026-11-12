import Testing
@testable import BossCore

@Test func tileReadsNameStateReasonAndTask() {
    let a = tileAccessibility(index: 2, name: "api-fix", state: "NEEDS YOU", reason: "Approve the deploy?", task: "fix login")
    #expect(a.label == "Team 2, api-fix")
    #expect(a.value == "needs you, Approve the deploy?, task: fix login")
    #expect(tileAccessibility(index: 1, name: "x", state: "IDLE", reason: nil, task: "").value == "idle")
    #expect(needsYouAnnouncement(name: "api-fix", reason: "Pick one\nA or B") == "api-fix needs you: Pick one")
    #expect(needsYouAnnouncement(name: "web", reason: nil) == "web needs you")
    #expect(needsYouAnnouncement(name: "w", reason: String(repeating: "a", count: 400)).count == 160)
}

@Test func chromeGrowsWithTextButNeverShrinks() {
    #expect(TerminalFontSize.uiScale(TerminalFontSize.standard) == 1)
    #expect(TerminalFontSize.uiScale(9) == 1)
    #expect(abs(TerminalFontSize.uiScale(18) - 1.3) < 1e-9)
    #expect(TerminalFontSize.uiScale(0) == 1)   // never set
}

@Test func keyboardCyclesThroughTerminals() {
    #expect(cycledIndex(from: nil, count: 3, forward: true) == 0)
    #expect(cycledIndex(from: nil, count: 3, forward: false) == 2)
    #expect(cycledIndex(from: 2, count: 3, forward: true) == 0)
    #expect(cycledIndex(from: 0, count: 3, forward: false) == 2)
    #expect(cycledIndex(from: 1, count: 3, forward: true) == 2)
    #expect(cycledIndex(from: 7, count: 3, forward: true) == 0)   // a closed tile's stale index
}
