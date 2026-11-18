import Foundation
import Testing
@testable import BossCore

@Test func planParsesDoneTotalAndCurrentStep() throws {
    let log = """
    # t
    ## 2026-11-13
    - [ ] not a plan item (before the section)
    ## Plan
    Goal: x
    - [x] 1. parse
    - [X] 2. prompt
      - [ ] 3. store
    - [-] 4. dropped
    - [ ] 5. visual
    Some prose
    ## For Alex to review
    - [ ] /Users/sam/a.png — not a plan item
    """
    let p = try #require(parsePlan(log))
    #expect(p.done == 3 && p.total == 5)
    #expect(p.currentStep == "3. store")
    #expect(p.items.map(\.done) == [true, true, false, true, false])
}

@Test func planAbsentOrEmptyMeansNoBar() {
    #expect(parsePlan("") == nil)
    #expect(parsePlan("# log\n- [ ] a\n") == nil)
    #expect(parsePlan("## Plan\nGoal only\n## Next") == nil)
    #expect(parsePlan("## Planning notes\n- [ ] a") == nil)   // only a heading named exactly Plan
    #expect(parsePlan("## Plan\n- []\n") == nil)
    #expect(parsePlan("## Plan\n- [?] odd\n- [/] doing\n")?.done == 0)   // unknown marks are open, never done
}

@Test func planLastSectionWinsAndCanGrow() throws {
    let log = "## Plan\n- [x] a\n- [x] b\n## 2026-11-14\n## Plan\n- [x] a\n- [x] b\n- [ ] c\n"
    let p = try #require(parsePlan(log))
    #expect(p.done == 2 && p.total == 3 && p.currentStep == "c")
}

@Test func planAllDoneHasNoCurrentStep() throws {
    let p = try #require(parsePlan("## Plan\r\n- [x] a\r\n- [x] b\r\n"))   // CRLF log
    #expect(p.done == 2 && p.total == 2 && p.currentStep == nil)
    #expect(parsePlan("### Plan\n- [ ] a") == nil)   // only a level-2 heading
}

@Test func teamPromptAsksForAPlanChecklist() throws {
    let prompt = teamPrompt(name: "qa", task: "x", BossPaths(vault: "/v", user: "Alex", projectsDir: "/p"))
    #expect(prompt.contains("boss:plan skill") && prompt.contains("\"## Plan\" checklist") && prompt.contains("skill review"))
    // The format the prompt asks for is the format the tile parses.
    #expect(parsePlan("## Plan\n- [x] 1. a\n- [ ] 2. b")?.currentStep == "2. b")
}

@Test func planIgnoresFencesAndHashtags() throws {
    let log = "## Plan\n- [x] a\n```sh\n# a shell comment\n## Plan\n- [ ] fenced\n```\n#tag note\n- [ ] b\n## Done\n- [ ] not plan"
    let p = try #require(parsePlan(log))
    #expect(p.count == "1/2" && p.currentStep == "b")
}

@Test func planStepLineReplacesThePath() throws {
    let path = "~/x · task"
    #expect(planStepLine(nil, red: false, user: "Alex", path: path) == path)
    let p = try #require(parsePlan("## Plan\n- [x] a\n- [ ] b"))
    #expect(planStepLine(p, red: false, user: "Alex", path: path) == "▸ 2. b")
    #expect(planStepLine(p, red: true, user: "Alex", path: path) == "■ waiting on Alex · b")
    let numbered = try #require(parsePlan("## Plan\n- [ ] 1. a"))
    #expect(planStepLine(numbered, red: false, user: "Alex", path: path) == "▸ 1. a")
    let done = try #require(parsePlan("## Plan\n- [x] a"))
    #expect(planStepLine(done, red: false, user: "Alex", path: path) == "✓ plan done · " + path)
    #expect(planStepLine(done, red: true, user: "Alex", path: path) == "■ waiting on Alex")
}

// The boss-release gate (`boss plan-check`), ported from the awk it replaced (20 cases).
private func gate(_ log: String) -> (ok: Bool, message: String) { planCheck(log, path: "L.md") }
private let rv = "- [x] Independent review: fresh agent (code-review skill)"

@Test func planCheckTickedPassesOpenRefuses() {
    #expect(gate("## Plan\n- [x] 1. build\n\(rv)\n- [ ] Release via boss-release\n") == (true, "OK: review step ticked"))
    let open = gate("## Plan\n- [ ] Independent review: fresh agent\n")
    #expect(!open.ok && open.message == "REFUSE: review not ticked in L.md:\n  - [ ] Independent review: fresh agent")
    #expect(gate("## Plan\n- [-] Independent review: fresh agent\n").message.hasSuffix("- [-] Independent review: fresh agent"))
    #expect(gate("## Plan\n- [X] Independent review\n").ok)
}

@Test func planCheckNoReviewOrNoPlanRefuses() {
    let none = "REFUSE: no review item in the last Plan of L.md"
    #expect(gate("## Plan\n- [x] 1. build\n- [x] Release via boss-release (fresh agent ran)\n") == (false, none))
    let noPlan = "REFUSE: no ## Plan found in L.md"
    #expect(gate("# log\n\(rv)\n") == (false, noPlan))
    #expect(gate("") == (false, noPlan))
    #expect(gate("### Plan\n\(rv)\n") == (false, noPlan))   // only a level-3 plan: no plan, never OK
    #expect(gate("## Plan\n- [x] Alex to review (fresh build)\n- [x] fresh-eyes reviewer pass\n") == (false, none))
}

@Test func planCheckLastPlanWins() {
    #expect(!gate("## Plan\n\(rv)\n## 2026-11-14\n## Plan\n- [ ] code-review high\n").ok)
    #expect(!gate("## Plan\n\(rv)\n## Plan (v2)\n- [ ] fresh review\n").ok)
    #expect(!gate("## Plan\n\(rv)\n### Plan\n- [ ] fresh reviewer\n").ok)  // newer lookalike plan: fail closed
    #expect(!gate("## Plan\n\(rv)\n  ## Plan\n- [ ] fresh agent\n").ok)
    #expect(gate("## Plan\n- [ ] code-review\n## Plan (v2)\n\(rv)\n## Notes\n- [ ] code-review again\n").ok)
    #expect(gate("## Plan\n\(rv)\n## Planning notes\n- [ ] code-review\n").ok)   // "Planning" is not a plan
    #expect(gate("## Plan\n\(rv)\n## Plan notes\nprose only\n").ok)            // nor is "Plan notes"
    #expect(!gate("## Plan\n\(rv)\n- [?] code-review of the fix\n").ok)         // odd mark = open
}

@Test func planCheckFencesCRLFAndEveryItemCounts() {
    #expect(gate("## Plan\n\(rv)\n```\n## Plan\n- [ ] code-review\n```\n").ok)
    #expect(gate("## Plan\r\n\(rv)\r\n- [x] 2. ship\r\n").ok)
    #expect(!gate("## Plan\r\n- [ ] Independent review\r\n").ok)
    let two = gate("## Plan\n\(rv)\n- [ ] code-review of the fix\n")
    #expect(!two.ok && two.message.hasSuffix(":\n  - [ ] code-review of the fix"))
    for key in ["independent review", "CODE-REVIEW", "Fresh Review", "fresh agent", "fresh reviewer"] {
        #expect(gate("## Plan\n- [x] \(key)\n").ok && !gate("## Plan\n- [ ] \(key)\n").ok)
    }
}

@Test func planWidenedHeadingKeepsTodaysLogsUnchanged() throws {
    // Today's logs use exactly "## Plan": same items, same done/total, dropped only marks [-].
    let p = try #require(parsePlan("## Plan\n- [x] a\n- [-] b\n- [ ] c\n## Plan\n- [x] a\n- [-] b\n- [ ] c\n"))
    #expect(p.items == [.init(text: "a", done: true), .init(text: "b", done: true, dropped: true), .init(text: "c", done: false)])
    #expect(p.count == "2/3" && p.currentStep == "c")
    #expect(parsePlan("## plan\n- [ ] a")?.total == 1)
}

@Test func planHistoryGrowthTagsAndExpiry() throws {
    func plan(_ done: Int, _ total: Int) -> PlanProgress {
        PlanProgress(items: (0..<total).map { .init(text: "step \($0)", done: $0 < done) })
    }
    let t0 = Date(timeIntervalSince1970: 0)
    // First sight: everything is baseline, nothing new, no growth.
    var h = advancePlanHistory(nil, old: nil, new: plan(7, 12), now: t0)
    #expect(h.growth == nil && !h.isNew("step 11"))
    // A tick is not growth.
    h = advancePlanHistory(h, old: plan(7, 12), new: plan(8, 12), now: t0)
    #expect(h.growth == nil)
    // 7/12 -> 7/15: +3, ghost at 7/12, the three added items are new.
    h = advancePlanHistory(h, old: plan(7, 12), new: plan(7, 15), now: t0)
    #expect(h.growth?.added == 3 && h.growth?.ghost == 7.0 / 12 && h.isNew("step 12") && h.isNew("step 14") && !h.isNew("step 11"))
    // Another growth inside the window adds up and keeps the first ghost.
    h = advancePlanHistory(h, old: plan(7, 15), new: plan(8, 16), now: t0.addingTimeInterval(60))
    #expect(h.growth?.added == 4 && h.growth?.ghost == 7.0 / 12)
    // After the window +N and the ghost clear; "new" stays.
    h = advancePlanHistory(h, old: plan(8, 16), new: plan(9, 16), now: t0.addingTimeInterval(60 + PlanHistory.window))
    #expect(h.growth == nil && h.isNew("step 15"))
    // Ticking or reflowing an item does not make it new.
    let ticked = parsePlan("## Plan\n- [x]   step  0\n- [ ] step 1")!
    #expect(!h.isNew(ticked.items[0].text))
    // Deleting an item and putting it back is not growth.
    h = advancePlanHistory(h, old: plan(9, 16), new: plan(9, 14), now: t0.addingTimeInterval(700))
    h = advancePlanHistory(h, old: plan(9, 14), new: plan(9, 16), now: t0.addingTimeInterval(700))
    #expect(h.growth == nil)
    // Renumbering after an insert keeps the old items' identity; only the inserted one is new.
    let numbered = parsePlan("## Plan\n- [x] 1. store\n- [ ] 2. view")!
    var n = advancePlanHistory(nil, old: nil, new: numbered, now: t0)
    let inserted = parsePlan("## Plan\n- [ ] 1. first\n- [x] 2. store\n- [ ] 3. view")!
    n = advancePlanHistory(n, old: numbered, new: inserted, now: t0)
    #expect(n.growth?.added == 1 && n.growth?.ghost == 0.5 && n.isNew("1. first") && !n.isNew("3. view"))
    // A re-plan sharing no item with the baseline starts over.
    let fresh = PlanProgress(items: [.init(text: "other", done: false)])
    h = advancePlanHistory(h, old: plan(9, 16), new: fresh, now: t0)
    #expect(h.base == ["other"] && h.growth == nil)
}

@Test func planHistoriesKeepAMissedScanAndDropGoneNames() throws {
    let p = try #require(parsePlan("## Plan\n- [x] a\n- [ ] b"))
    let grown = try #require(parsePlan("## Plan\n- [x] a\n- [ ] b\n- [ ] c"))
    let t0 = Date(timeIntervalSince1970: 0)
    var h = advancePlanHistories([:], old: [:], new: ["t": p], names: ["t"], now: t0)
    // The log could not be read this scan: history stays, the name is still a tile.
    h = advancePlanHistories(h, old: ["t": p], new: [:], names: ["t"], now: t0)
    #expect(h["t"]?.base == ["a", "b"])
    // Back with an item more: growth against the kept baseline (no fill just before, so no ghost).
    h = advancePlanHistories(h, old: [:], new: ["t": grown], names: ["t"], now: t0)
    #expect(h["t"]?.growth?.added == 1 && h["t"]?.growth?.ghost == nil && h["t"]?.isNew("c") == true)
    // The tile closed: its history goes.
    #expect(advancePlanHistories(h, old: [:], new: [:], names: [], now: t0).isEmpty)
}

// Review holes in the 0.13.60 gate.
@Test func planCheckRefusesNewestPlanUnderIgnoredHeading() {
    // The tile reads only "## Plan"; a newer checklist under a lookalike heading must not let an older ticked plan pass.
    for h in ["### Plan", "## Plan: B", "# Plan", "## Plan notes", "## PLAN - v2"] {
        let r = gate("## Plan\n\(rv)\n## 2026-11-14\n\(h)\n- [ ] code-review high\n")
        #expect(!r.ok && r.message.hasPrefix("REFUSE"), "\(h)")
    }
    #expect(gate("## Plan\n\(rv)\n## Plan notes\nprose only\n").ok)          // no items: nothing hidden
    #expect(gate("## Plan\n\(rv)\n## Planning notes\n- [ ] code-review\n").ok)  // not a Plan heading
    #expect(gate("### Plan\n- [ ] a\n## Plan\n\(rv)\n").ok)                  // older lookalike: the real plan is newest
    #expect(parsePlan("## Plan\n- [x] a\n### Plan\n- [ ] b\n")?.items.map(\.text) == ["a"])   // tile unchanged
}

@Test func planMarksThatAreLettersOrDigitsAreNotItems() {
    #expect(parsePlan("## Plan\n- [x] a\n- [1] https://ref\n- [b] note\n")?.total == 1)
    #expect(parsePlan("## Plan\n- [/] a\n- [?] b\n- [>] c\n")?.total == 3)   // non-alphanumeric marks stay open items
    #expect(!gate("## Plan\n\(rv)\n- [r] code-review again\n").ok)   // hidden on the tile, still open for the gate
}

@Test func planCheckRefusePrintsTheRealMark() {
    let r = gate("## Plan\n- [/] code-review\n- [?] fresh agent\n")
    #expect(!r.ok && r.message.hasSuffix(":\n  - [/] code-review\n  - [?] fresh agent"))
}

@Test func planCheckCLIResolvesTeamWithPrefix() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pc-\(UUID().uuidString)").path
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir) }
    try "## Plan\n\(rv)\n".write(toFile: dir + "/home-x.md", atomically: true, encoding: .utf8)
    try "## Plan\n- [ ] fresh agent\n".write(toFile: dir + "/x.md", atomically: true, encoding: .utf8)
    let home = ["BOSS_LOGS": dir, "BOSS_TEAM_PREFIX": "home-"]
    #expect(BossCLI.run(["plan-check", "x"], env: home) == 0)        // bare name gets the prefix
    #expect(BossCLI.run(["plan-check", "home-x"], env: home) == 0)   // tile name as is
    #expect(BossCLI.run(["plan-check", "x"], env: ["BOSS_LOGS": dir, "BOSS_TEAM_PREFIX": ""]) == 1)   // work: plain log
    #expect(BossCLI.run(["plan-check", "home-x"], env: ["BOSS_LOGS": dir, "BOSS_TEAM_PREFIX": ""]) == 0)   // work: "" is valid, release gate passes
    #expect(BossCLI.run(["plan-check", "x"], env: ["BOSS_LOGS": dir]) == 2)   // prefix unknown: fail closed
    #expect(BossCLI.run(["plan-check", dir + "/home-x.md"], env: [:]) == 0)   // a path needs neither
}

// Holes left after 0.13.64: other list markers, "## Revised plan", quoted headings, tagged names.
@Test func planCountsStarPlusAndNumberedItems() {
    let p = parsePlan("## Plan\n* [x] a\n+ [ ] b\n1. [ ] c\n2) [x] d\n- [ ] e\n10. not an item\n")
    #expect(p?.items.map(\.text) == ["a", "b", "c", "d", "e"] && p?.done == 2)
    #expect(!gate("## Plan\n- [x] code-review\n* [ ] fresh agent re-check\n").ok)
    #expect(!gate("## Plan\n- [x] code-review\n1. [ ] independent review\n").ok)
    #expect(gate("## Plan\n* [x] code-review\n1. [x] fresh agent\n").ok)
}

@Test func planCheckRefusesRevisedAndQuotedPlanHeadings() {
    for h in ["## Revised plan", "## 2026-11-14 revised plan", "## Updated Plan (v2)", "> ## Plan", "> ### Revised plan:"] {
        let r = gate("## Plan\n\(rv)\n## 2026-11-14\n\(h)\n- [ ] code-review high\n> - [ ] code-review high\n")
        #expect(!r.ok && r.message.hasPrefix("REFUSE"), "\(h)")
    }
    #expect(gate("## Plan\n\(rv)\n## boss-plan-left log\n- [ ] a\n").ok)
    #expect(gate("## Plan\n\(rv)\n## Test plan\n- [x] unit tests\n### Rollback plan\n- [ ] revert\n").ok)   // other plans
    #expect(gate("## Plan\n\(rv)\n> [!note] ideas\n> - [ ] maybe later\n").ok)   // a callout inside the real plan
    #expect(parsePlan("## Plan\n- [x] a\n```\n> ## Notes\n```\n- [ ] b\n")?.total == 2)   // fenced quote: no heading
    #expect(gate("## Plan\n\(rv)\n```\n> ## Plan\n> - [ ] x\n```\n").ok)
    #expect(gate("> ## Plan\n> - [ ] a\n## Plan\n\(rv)\n").ok)                  // older quoted plan
    #expect(parsePlan("## Plan\n- [x] a\n> ## Plan\n> - [ ] b\n")?.items.map(\.text) == ["a"])   // tile ignores quotes
    #expect(parsePlan("## Plan\n- [x] a\n> ## Notes\n- [ ] b\n")?.items.map(\.text) == ["a"])   // a quoted heading ends the section
}

@Test func planCheckCLIResolvesTaggedTestNamesLikeTeamSessionName() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pc-\(UUID().uuidString)").path
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: dir) }
    for (prefix, home) in [("test-ab-", false), ("home-test-ab-", true)] {
        var p = BossPaths(vault: dir, user: "U", projectsDir: dir, isTest: true)
        p.testTag = "ab"
        if home { p.edition = Edition(isHome: true, claudeConfigDir: "/x") }
        #expect(p.teamPrefix == prefix)
        try "## Plan\n\(rv)\n".write(toFile: dir + "/\(prefix)x.md", atomically: true, encoding: .utf8)
        let env = ["BOSS_LOGS": dir, "BOSS_TEAM_PREFIX": prefix]
        for arg in ["x", (home ? "home-test-" : "test-") + "x", prefix + "x"] {
            #expect(teamSessionName(arg, p) == prefix + "x", "\(arg)")
            #expect(BossCLI.run(["plan-check", arg], env: env) == 0, "\(arg)")
        }
    }
}

// 0.13.71 review findings.
@Test func planMultiCodePointMarksAreOpenItems() {
    #expect(parsePlan("## Plan\n- [x] a\n- [⏳️] b\n")?.total == 2)   // U+23F3 U+FE0F: two code points, one mark
    let r = gate("## Plan\n- [x] code-review\n- [⏳️] fresh agent\n")
    #expect(!r.ok && r.message.hasSuffix("- [⏳️] fresh agent"))
}

@Test func planCheckRefusesDayNPlanAndQuotedHeadingFailsClosed() {
    for h in ["## Day 2 plan", "### Day 10 Plan"] {
        #expect(!gate("## Plan\n\(rv)\n\(h)\n- [ ] code-review high\n").ok, "\(h)")
    }
    #expect(gate("## Plan\n\(rv)\n## 2026-11-11 (later): plan.html (Q265)\n- [ ] a\n").ok)   // a dated note, not a re-plan
    // A quoted heading ends the section in both scans: a review below it is not seen, so the gate refuses.
    #expect(!gate("## Plan\n- [x] a\n> ## Risks\n- [x] code-review\n").ok)
}
