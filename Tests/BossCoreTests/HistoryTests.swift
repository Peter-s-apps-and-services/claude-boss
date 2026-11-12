import Foundation
import Testing
@testable import BossCore

// Jerusalem: DST ends 2026-10-25 (02:00 -> 01:00), so day boundaries are checked off-UTC.
private let jlm: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Jerusalem")!; return c }()

private func at(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

private func line(_ id: String, _ ts: String, model: String = "claude-opus-5-5", out: Int = 10, read: Int = 0) -> String {
    #"{"type":"assistant","timestamp":"\#(ts)","message":{"id":"\#(id)","model":"\#(model)","usage":{"input_tokens":1,"cache_creation_input_tokens":0,"cache_read_input_tokens":\#(read),"output_tokens":\#(out)}}}"#
}

private func scratch() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

private func write(_ url: URL, _ lines: [String]) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
}

@Test func dayKeysAreLocalAndPadded() {
    // 21:30Z on Nov 4 is 23:30 in Jerusalem; 22:30Z is already Nov 5 there.
    #expect(historyDay(at("2026-11-04T21:30:00Z"), jlm) == "2026-11-04")
    #expect(historyDay(at("2026-11-04T22:30:00Z"), jlm) == "2026-11-05")
}

@Test func rollupBucketsByLocalHourAcrossMidnight() {
    var r = HistoryRollup(calendar: jlm)
    for (id, ts) in [("a", "2026-11-04T21:59:00.000Z"), ("b", "2026-11-04T22:01:00.000Z")] {
        r.add(parseUsageLine(Substring(line(id, ts)))!, team: "t", dir: "/d")
    }
    let rows = r.rows.sorted { $0.day < $1.day }
    #expect(rows.map(\.day) == ["2026-11-04", "2026-11-05"])
    #expect(rows.map(\.hour) == [23, 0])
}

@Test func ledgerFeedsHourlyOnlyOnce() {
    var l = UsageLedger(dayStart: at("2026-11-04T22:00:00Z"), calendar: jlm)
    let r = parseUsageLine(Substring(line("m1", "2026-11-05T08:00:00.000Z")))!
    l.add(r, team: "t", dir: "/d"); l.add(r, team: "t", dir: "/d")   // same message id twice
    #expect(l.hourly.rows.count == 1)
    #expect(l.hourly.rows[0].tokens.counted == l.total.counted)
}

@Test func scanAttributesTeamsDedupesAndKeepsUnnamedAsUnknown() {
    let projects = scratch()
    let dir = projects.appendingPathComponent("-x-repo")
    let named = dir.appendingPathComponent("s1.jsonl")
    write(named, [#"{"type":"agent-name","agentName":"alpha"}"#, #"{"type":"user","cwd":"/x/repo"}"#,
                  line("m1", "2026-11-03T10:00:00.000Z"), line("m1", "2026-11-03T10:00:00.000Z")])   // two content blocks, one message
    // Subagent: parent's team; a resumed session repeats m1 and must not count it twice.
    write(dir.appendingPathComponent("s1/subagents/agent-1.jsonl"), [line("m2", "2026-11-03T10:30:00.000Z", model: "claude-haiku-5-5")])
    write(dir.appendingPathComponent("s2.jsonl"), [#"{"type":"agent-name","agentName":"alpha"}"#, #"{"type":"user","cwd":"/x/repo"}"#, line("m1", "2026-11-03T10:00:00.000Z")])
    write(dir.appendingPathComponent("manual.jsonl"), [line("m3", "2026-11-03T11:00:00.000Z")])
    let rows = scanTranscriptHistory(projects: projects, since: nil, calendar: jlm)
    #expect(rows.count == 3)
    #expect(Set(rows.map(\.team)) == ["alpha", unknownTeam])   // manual.jsonl has no name
    #expect(Set(rows.filter { $0.team == "alpha" }.map(\.dir)) == ["/x/repo"])
    #expect(rows.reduce(0) { $0 + $1.tokens.counted } == 33)   // m1 + m2 + m3, 11 each
}

@Test func absorbAddsOnlyNewClosedDaysAndNeverRewrites() {
    let today = at("2026-11-05T10:00:00Z")
    func row(_ day: String, _ n: Int) -> HistoryRow {
        var t = TokenCount(); t.output = n
        return HistoryRow(day: day, hour: 9, team: "t", dir: "/d", model: "claude-opus-5-5", tokens: t)
    }
    var h = UsageHistory()
    h.absorb([row("2026-11-03", 1), row("2026-11-04", 2), row("2026-11-05", 99)], yesterday: "2026-11-04", today: today, calendar: jlm)
    #expect(h.rows.map(\.day) == ["2026-11-03", "2026-11-04"])   // today is live, never stored
    #expect(h.filledThrough == "2026-11-04")
    // A later rescan sees the same days again (and more): only the new day goes in.
    h.absorb([row("2026-11-04", 2), row("2026-11-05", 5)], yesterday: "2026-11-05", today: at("2026-11-06T10:00:00Z"), calendar: jlm)
    #expect(h.rows.map(\.tokens.output) == [1, 2, 5])
}

@Test func oldHourlyRowsRollUpToDaily() {
    var t = TokenCount(); t.output = 3
    let old = (8...10).map { HistoryRow(day: "2026-10-01", hour: $0, team: "t", dir: "/d", model: "m", tokens: t) }
    var h = UsageHistory()
    h.absorb(old, yesterday: "2026-11-04", today: at("2026-11-05T10:00:00Z"), calendar: jlm)
    #expect(h.rows.count == 1)
    #expect(h.rows[0].hour == -1)
    #expect(h.rows[0].tokens.output == 9)
}

@Test func fileRoundTripsAndBadFileIsMovedAside() throws {
    let dir = scratch()
    let url = dir.appendingPathComponent("usage-history.json")
    var h = UsageHistory()
    h.rows = [HistoryRow(day: "2026-11-04", hour: 3, team: "t", dir: "/d", model: "m", tokens: TokenCount())]
    UsageHistory.record(at("2026-11-05T12:00:00Z"), in: &h.resets5h)
    UsageHistory.record(at("2026-11-05T12:00:01Z"), in: &h.resets5h)   // jitter: same reset
    try h.save(url)
    #expect(UsageHistory.load(url) == h)
    #expect(h.resets5h.count == 1)
    try Data(#"{"version":2}"#.utf8).write(to: url)   // a newer app's file: never overwritten
    #expect(UsageHistory.load(url, now: Date(timeIntervalSince1970: 7)) == UsageHistory())
    #expect(FileManager.default.fileExists(atPath: url.path + ".bad-7"))
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func weeklyResetsStepBackAWeek() {
    let r = pastWeeklyResets(latest: at("2026-11-07T08:00:00Z"), from: at("2026-10-20T00:00:00Z"))
    #expect(r == ["2026-10-24T08:00:00Z", "2026-10-31T08:00:00Z", "2026-11-07T08:00:00Z"].map(at))
}

@Test func costUsesThePriceTable() {
    var t = TokenCount(); t.input = 1_000_000; t.output = 1_000_000; t.cacheRead = 1_000_000
    #expect(abs(estimatedCost(model: "claude-opus-5-5", t) - 24.20) < 1e-9)
    #expect(abs(estimatedCost(model: "claude-haiku-5-5", t) - 0.61) < 1e-9)
    #expect(abs(estimatedCost(model: "claude-opus-4-8", t) - 30.50) < 1e-9)
}

@Test func trendBucketsFilterAndSum() {
    var t = TokenCount(); t.output = 1_000_000
    let rows = [HistoryRow(day: "2026-11-04", hour: 1, team: "a", dir: "/d", model: "claude-opus-5-5", tokens: t),
                HistoryRow(day: "2026-11-04", hour: 2, team: "b", dir: "/d", model: "claude-opus-5-5", tokens: t),
                HistoryRow(day: "2026-11-04", hour: 2, team: "a", dir: "/d", model: "claude-opus-5-5", tokens: t)]
    let daily = trendBuckets(rows, hourly: false) { $0.team == "a" }
    #expect(daily["2026-11-04"]?.cost == 40)
    #expect(trendBuckets(rows, hourly: true) { _ in true }["2026-11-04 02"]?.tokens == 2_000_000)
}

@Test func advisorCallsAndHourCacheWritesAreCosted() {
    let l = #"{"type":"assistant","timestamp":"2026-11-05T08:00:00.000Z","message":{"id":"a1","model":"claude-opus-5-5","usage":{"input_tokens":0,"cache_creation_input_tokens":1000000,"cache_read_input_tokens":0,"output_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":1000000},"iterations":[{"type":"message","input_tokens":0,"output_tokens":0},{"type":"advisor_message","model":"claude-fable-5-1","input_tokens":1000000,"output_tokens":0}]}}}"#
    let r = parseUsageLine(Substring(l))!
    #expect(abs(estimatedCost(model: r.model, r.tokens) - 8) < 1e-9)   // 1 h write = 2x input
    #expect(r.advisor["claude-fable-5-1"]?.input == 1_000_000)
    var roll = HistoryRollup(calendar: jlm)
    roll.add(r, team: "t", dir: "/d")
    #expect(Set(roll.rows.map(\.model)) == ["claude-opus-5-5", "claude-fable-5-1"])
    #expect(abs(roll.rows.reduce(0) { $0 + $1.cost } - 18) < 1e-9)   // advisor priced at its own model
}
