import Foundation
import Testing
@testable import BossCore

@Test func finishProgressCountsStopsAfterTheFinishPrompt() {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    var f = FinishProgress(sentAt: t0, teams: [("1", "alpha"), ("2", "beta"), ("3", "gamma"), ("4", "delta")])
    let alive: Set = ["1", "2", "3"]   // delta has exited: done
    // A Stop before the FINISH prompt is submitted is the end of the previous turn.
    f.event(sessionID: "1", name: "Stop", prompt: nil)
    #expect(f.summary(now: t0, alive: alive).waiting == ["alpha", "beta", "gamma"])
    f.event(sessionID: "1", name: "UserPromptSubmit", prompt: "[BOSS] FINISH DAY — Peter is closing")
    f.event(sessionID: "1", name: "Stop", prompt: nil)
    f.event(sessionID: "2", name: "UserPromptSubmit", prompt: "[BOSS] FINISH DAY — Peter is closing")
    #expect(f.line(now: t0, alive: alive) == "FINISH 2/4 done, waiting on beta, gamma")
    #expect(f.line(now: t0 + finishTeamTimeout, alive: alive) == "FINISH 2/4 done, timed out: beta, gamma")
    #expect(FinishProgress(sentAt: t0, teams: []).line(now: t0, alive: []) == nil)
    // The marker matched above is what the app types (Prompts.swift).
    #expect(finishTeamMessage(BossPaths(vault: "/v", user: "Peter", projectsDir: "/p")).contains("[BOSS] FINISH DAY"))
}
