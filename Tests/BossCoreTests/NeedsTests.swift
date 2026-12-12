import Foundation
import Testing
@testable import BossCore

private let tasksMD = """
- [?] Export tab | docs-prd | /d | waiting: Alex - pick v1 scope ^tcha1
- [ ] Image tag | mgr | /d ^timg1
- [?] Jira task | calendar-sync | /d | waiting: Alex - create it? ^tjir1
- [?] Theme PR | theme-acme | /d | waiting: Lee - review ^tbra1
- [?] Guide | guide | /d | waiting: Lee - check ^tgui1
- [x] QA report | dev-qa | /d ^tqar1
- [?] No who | nowho | /d ^tnow1
- [/] Running | run | /d ^trun1
"""

private func cards(_ asks: [OpenQuestion], docs: [String: Int] = [:], grouped: Bool = true) -> [NeedCard] {
    let tasks = parseTasks(tasksMD).items
    return needCards(tasks: tasks, asks: asks, docs: { docs[$0.team ?? ""] ?? 0 }, user: "Alex", grouped: grouped)
}

private func pin(_ id: String, _ q: String, task: String? = nil) -> OpenQuestion {
    var p = OpenQuestion(id: id, question: q, options: [], task: nil)
    p.taskID = task
    return p
}

@Test func onePinnedTaskWithDocsIsOneDecideCard() {
    let c = cards([pin("1", "Show A and B?", task: "tcha1"), pin("2", "Commit it?", task: "tcha1")], docs: ["docs-prd": 2])
    let chain = c.first { $0.id == "t:tcha1" }!
    #expect(chain.kind == .decide && chain.asks.count == 2 && chain.docs == 2 && chain.blocked)
    #expect(c.filter { $0.task?.key == "tcha1" }.count == 1)
    #expect(c.first?.id == "t:tcha1")   // cards with pins come first
}

@Test func needKinds() {
    let c = cards([pin("5", "[mail 107] Google security alert"), pin("6", "Which tag format?")], docs: ["dev-qa": 1, "guide": 1])
    let by = Dictionary(uniqueKeysWithValues: c.map { ($0.id, $0) })
    #expect(by["q:5"]?.kind == .mail)
    #expect(by["q:6"]?.kind == .decide && by["q:6"]?.title == "Which tag format?")
    #expect(by["t:tjir1"]?.kind == .blocked)
    #expect(by["t:tnow1"]?.kind == .blocked)          // [?] with no waiting field: on the user
    #expect(by["t:tbra1"]?.kind == nil && by["t:tbra1"]?.waitingOn == "Lee")
    #expect(by["t:tgui1"]?.kind == .review)           // waiting on Lee, but a doc is on the user
    #expect(by["t:tqar1"]?.kind == .review)           // done task keeps its review line
    #expect(by["t:timg1"] == nil && by["t:trun1"] == nil)
}

@Test func needOrderPinsThenBlockedThenReviewThenWaiting() {
    let c = cards([pin("9", "later pin"), pin("3", "Commit?", task: "tcha1")], docs: ["dev-qa": 1])
    #expect(c.map(\.id) == ["q:9", "t:tcha1", "t:tjir1", "t:tnow1", "t:tqar1", "t:tbra1", "t:tgui1"])
}

@Test func needCountsAddUpToAll() {
    let c = cards([pin("1", "[mail 1] x"), pin("2", "q", task: "tcha1")], docs: ["dev-qa": 1])
    let n = needCounts(c)
    #expect(n[.mail] == 1 && n[.decide] == 1 && n[.blocked] == 2 && n[.review] == 1)
    #expect(n.values.reduce(0, +) == c.filter(\.onUser).count)
    #expect(c.filter { !$0.onUser }.count == 2)
}

@Test func needCardsEmpty() {
    #expect(needCards(tasks: [], asks: [], docs: { _ in 0 }, user: "Alex").isEmpty)
    #expect(needCounts([]).isEmpty)
}

@Test func ungroupedKeepsEveryPinApart() {
    let c = cards([pin("1", "A?", task: "tcha1"), pin("2", "B?", task: "tcha1")], grouped: false)
    #expect(c.filter { $0.task?.key == "tcha1" }.count == 3)   // 2 pins + the [?] card
    #expect(c.first { $0.id == "q:1" }?.team == "docs-prd")
}

@Test func pinForMissingTaskIsItsOwnCard() {
    let c = cards([pin("4", "Gone task?", task: "tzzz9")])
    #expect(c.first?.id == "q:4" && c.first?.kind == .decide)
}

@Test func teamDocsCountOnceOnItsMostOpenTask() {
    let tasks = parseTasks("""
    - [x] Old QA | qa | /d ^tqa01
    - [?] New QA | qa | /d | waiting: Alex - pick ^tqa02
    - [x] Other | qa | /d ^tqa03
    """).items
    let c = needCards(tasks: tasks, asks: [], docs: { $0.team == "qa" ? 1 : 0 }, user: "Alex")
    #expect(c.map(\.id) == ["t:tqa02"] && c.first?.docs == 1 && c.first?.kind == .blocked)
    let done = needCards(tasks: tasks.filter { $0.status == .done }, asks: [], docs: { _ in 1 }, user: "Alex")
    #expect(done.map(\.id) == ["t:tqa01"])
}

private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

@Test func snoozeWakesAtNineOrOnNews() {
    #expect(nextWake(after: at("2026-11-30T15:00:00Z"), calendar: utc) == at("2026-12-01T09:00:00Z"))
    #expect(nextWake(after: at("2026-11-30T07:30:00Z"), calendar: utc) == at("2026-11-30T09:00:00Z"))
    #expect(nextWake(after: at("2026-11-30T09:00:00Z"), calendar: utc) == at("2026-12-01T09:00:00Z"))
    let card = cards([pin("1", "A?", task: "tcha1")], docs: ["docs-prd": 1]).first { $0.id == "t:tcha1" }!
    let s = Snooze(card, until: at("2026-12-01T09:00:00Z"))
    let now = at("2026-11-30T16:00:00Z")
    #expect(isAsleep(card, s, now: now))
    #expect(!isAsleep(card, s, now: at("2026-12-01T09:00:00Z")))                       // 09:00
    var more = card; more.asks.append(pin("7", "B?", task: "tcha1"))
    #expect(!isAsleep(more, s, now: now))                                              // a new pin
    var less = card; less.asks = []; less.docs = 0
    #expect(isAsleep(less, s, now: now))                                               // answered / ticked: still asleep
    var docs = card; docs.docs = 2
    #expect(!isAsleep(docs, s, now: now))                                              // a new review line
    var review = card; review.blocked = false
    let rs = Snooze(review, until: s.until); review.blocked = true
    #expect(!isAsleep(review, rs, now: now))                                           // turned [?] on the user
}

@Test func snoozesPrunedAndKeptInState() throws {
    let c = cards([pin("1", "A?", task: "tcha1")])
    let card = c.first { $0.id == "t:tcha1" }!
    let s = Snooze(card, until: at("2026-12-01T09:00:00Z"))
    let now = at("2026-11-30T16:00:00Z")
    var news = card; news.asks.append(pin("8", "new?", task: "tcha1"))
    let live = liveSnoozes(["t:tcha1": s, "t:gone": s], cards: c, now: now)
    #expect(Set(live.keys) == ["t:tcha1"])                                            // a gone card is dropped
    #expect(liveSnoozes(["t:tcha1": s], cards: [news], now: now).isEmpty)              // woken by news: dropped
    // Lowered to what is left, so the same amount coming back is news.
    var base = card; base.docs = 1
    var ticked = base; ticked.asks = []; ticked.blocked = false
    let low = liveSnoozes(["t:tcha1": Snooze(base, until: s.until)], cards: [ticked], now: now)["t:tcha1"]
    #expect(low?.pins == [] && low?.blocked == false)
    var asksAgain = ticked; asksAgain.blocked = true
    #expect(!isAsleep(asksAgain, low!, now: now))
    #expect(liveSnoozes(["t:tcha1": s], cards: c, now: s.until).isEmpty)
    var st = SavedState(); st.snoozed = live
    let back = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(st))
    #expect(back.snoozed == live && back.skipped == 0)
}

@Test func oneBadSnoozeDropsOnlyItself() throws {
    let json = #"{"snoozed":{"t:a":{"until":817801200,"pins":["1"],"docs":0,"blocked":false},"t:b":{"until":"soon"}}}"#
    let st = try JSONDecoder().decode(SavedState.self, from: Data(json.utf8))
    #expect(Array(st.snoozed.keys) == ["t:a"] && st.skipped == 1)
}

@Test func headlineIsTheQuestion() {
    let c = cards([pin("5", "[mail 107] Google Accounts: Security alert - Check sign-in (https://mail.google.com/mail/#all/1a2)"),
                   pin("6", "Which tag format?\nDetails below", task: "tcha1")])
    let by = Dictionary(uniqueKeysWithValues: c.map { ($0.id, $0) })
    #expect(needHeadline(by["q:5"]!) == "Google Accounts: Security alert - Check sign-in")
    #expect(needHeadline(by["t:tcha1"]!) == "Which tag format?")
    #expect(needHeadline(by["t:tjir1"]!) == "create it?")              // BLOCKED: what the [?] waits on
    #expect(needHeadline(by["t:tbra1"]!) == "Waiting on Lee: review")
    #expect(needHeadline(by["t:tnow1"]!) == "No who")                  // no waiting text: the title
}

@Test func headlineReviewNoteAndPaths() {
    let c = cards([], docs: ["dev-qa": 1])
    let qa = c.first { $0.id == "t:tqar1" }!
    #expect(needHeadline(qa, reviewNote: "QA results, decide D1 (needs Alex)") == "QA results, decide D1")
    #expect(needHeadline(qa, reviewNote: nil) == "QA report")
    let p = cards([pin("7", "Beta pilot passed (page: /Users/x/Downloads/r/index.html). Run the 100 stage?")]).first!
    #expect(needHeadline(p) == "Beta pilot passed. Run the 100 stage?")
    let q = cards([pin("8", "See /Users/x/dev/a/report.md first")]).first!
    #expect(needHeadline(q) == "See report.md first")
}

@Test func headlineCut() {
    #expect(needCut("short", 150) == "short")
    let long = String(repeating: "word ", count: 50)
    let cut = needCut(long, 40)
    #expect(cut.hasSuffix("…") && cut.count <= 40)
    #expect(needCut("Cache fast path: does it answer before the LLM? " + long, 80) == "Cache fast path: does it answer before the LLM?")
}

@Test func lanesSplitNowFromHoldLaterAndOthers() {
    let md = tasksMD + "\n- [?] Parked | park | /d | waiting: Alex - on hold until the call ^tpar1\n- [?] Talk | talk | /d | waiting: Alex - talking to Lee first ^ttal1"
    let tasks = parseTasks(md).items
    let c = needCards(tasks: tasks, asks: [pin("1", "[mail 3] x"), pin("2", "Tag?", task: "tcha1")],
                      docs: { ["dev-qa": 1][$0.team ?? ""] ?? 0 }, user: "Alex")
    let by = Dictionary(uniqueKeysWithValues: c.map { ($0.id, $0) })
    #expect(isHold(by["t:tpar1"]!) && isHold(by["t:ttal1"]!) && !isHold(by["t:tjir1"]!))
    #expect(!isHold(by["t:tcha1"]!))                       // a pin on it: DECIDE, never parked
    let lanes = needLanes(c, snoozed: { $0.id == "t:tqar1" })
    #expect(lanes.map(\.lane) == [.answerNow, .mail, .asksYou, .later, .onHold, .others])
    #expect(lanes.first { $0.lane == .asksYou }?.cards.map(\.id) == ["t:tjir1", "t:tnow1"])
    #expect(needsNowCount(c, snoozed: { $0.id == "t:tqar1" }) == 4)   // 1 decide + 1 mail + 2 asks; not later, hold, others
    #expect(needsNowCount(c, snoozed: { _ in false }) == 5)
    #expect(needsNowCount([], snoozed: { _ in false }) == 0)
}

@Test func skippedCardsGoToTheEndOfTheirLane() {
    let c = cards([])
    let ids = needLanes(c, snoozed: { _ in false }, skipped: ["t:tjir1", "gone"]).first { $0.lane == .asksYou }?.cards.map(\.id)
    #expect(ids == ["t:tcha1", "t:tnow1", "t:tjir1"])
}

// NEEDS YOU search and team chips

@Test func needTeamChipsTeamsThenMailThenMgr() {
    var noted = pin("7", "Which tag format?")
    noted.note = "bump the minor"
    let c = cards([pin("5", "[mail 107] Google security alert"), noted, pin("1", "Show A and B?", task: "tcha1")], docs: ["guide": 1])
    #expect(needTeamKey(c.first { $0.id == "q:5" }!) == "MAIL")
    #expect(needTeamKey(c.first { $0.id == "q:7" }!) == "MGR")
    let chips = needTeamChips(c)
    #expect(chips.first == "docs-prd" && chips.suffix(2) == ["MAIL", "MGR"])
    #expect(Set(chips).count == chips.count)
    #expect(needTeamChips([]).isEmpty)
}

@Test func filterNeedsBySearchAndTeam() {
    var opt = OpenQuestion(id: "8", question: "Ship it?", options: ["Yes - tag 0.15", "No"], task: nil, team: "team-acme")
    opt.note = "Alex asked for the Greek copy"
    let c = cards([opt, pin("1", "Show A and B?", task: "tcha1")])
    #expect(filterNeeds(c, query: "", team: nil).count == c.count)
    #expect(filterNeeds(c, query: "greek", team: nil).map(\.id) == ["q:8"])          // the note
    #expect(filterNeeds(c, query: "TAG 0.15", team: nil).map(\.id) == ["q:8"])        // an option, case ignored, every word
    #expect(filterNeeds(c, query: "lee review", team: nil).map(\.id) == ["t:tbra1"])  // the [?] line
    #expect(filterNeeds(c, query: "ship nothing", team: nil).isEmpty)
    #expect(filterNeeds(c, query: "", team: "team-acme").map(\.id) == ["q:8"])
    #expect(filterNeeds(c, query: "show", team: "team-acme").isEmpty)                  // chip and search together
    #expect(filterNeeds(c, query: "  ", team: "docs-prd").map(\.id) == ["t:tcha1"])
    #expect(filterNeeds(c, query: "headline words", team: nil, headline: { $0.id == "t:tjir1" ? "headline words" : "" }).map(\.id) == ["t:tjir1"])
}

@Test func goneTeamChipFallsBackToAll() {
    let c = cards([pin("1", "Show A and B?", task: "tcha1")])
    #expect(liveNeedTeam("docs-prd", in: c) == "docs-prd")
    #expect(liveNeedTeam("gone-team", in: c) == nil)
    #expect(liveNeedTeam(nil, in: c) == nil)
    #expect(filterNeeds(c, query: "", team: "gone-team").count == c.count)   // the window shows ALL, never an empty chip
}
