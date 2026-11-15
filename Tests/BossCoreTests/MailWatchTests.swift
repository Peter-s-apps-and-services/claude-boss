import Foundation
import Testing
@testable import BossCore

@Suite struct MailWatchTests {
    let log = """
    === 2026-11-03T09:21:42Z since 1793694098 rc=1
    === FAILED, cursor kept
    === 2026-11-03T09:53:48Z since 1793699008 rc=0 cost=$0.00539362
    {"id":"x","from":"A","subject":"=== not a header","ask":"y"}
    DONE 3
    === ok, 2 new item(s), boss_up=1
    2026-11-03T09:58:00Z skipped, run in progress
    === 2026-11-03T10:04:05Z since 1793699617 rc=0 cost=$0.0017043
    The Gmail check didn't run.
    === FAILED (1 in a row), cursor kept
    """
    func t(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    @Test func parse() {
        let r = parseMailLog(log)
        #expect(r.count == 3)
        #expect(r[0] == MailRun(date: t("2026-11-03T09:21:42Z")))
        #expect(r[1] == MailRun(date: t("2026-11-03T09:53:48Z"), ok: true, newItems: 2, cost: 0.00539362))
        #expect(!r[2].ok && r[2].cost == 0.0017043)
        #expect(parseMailLog("").isEmpty)
    }

    @Test func dot() {
        let ok = MailStatus(loaded: true, runs: Array(parseMailLog(log).prefix(2)))
        let last = t("2026-11-03T09:53:48Z")
        #expect(ok.dot(now: last + 60) == .green)
        #expect(ok.dot(now: last + mailWatchInterval + mailWatchGrace + 1) == .amber)   // overdue
        #expect(MailStatus(loaded: true, runs: parseMailLog(log)).dot(now: last + 700) == .amber)  // failed
        #expect(MailStatus(loaded: true, runs: []).dot(now: last) == .amber)
        #expect(MailStatus(loaded: false, runs: ok.runs).dot(now: last) == .grey)
    }

    @Test func countdown() {
        let s = MailStatus(loaded: true, runs: [MailRun(date: t("2026-11-03T10:00:00Z"), ok: true)])
        #expect(s.countdown(now: t("2026-11-03T10:00:00Z")) == "10:00")
        #expect(s.countdown(now: t("2026-11-03T10:05:48Z")) == "4:12")
        #expect(s.countdown(now: t("2026-11-03T10:10:01Z")) == "due")
        #expect(MailStatus(loaded: false, runs: s.runs).countdown(now: .now) == "")
    }

    @Test func tooltip() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let s = MailStatus(loaded: true, runs: parseMailLog(log)).tooltip(now: t("2026-11-03T12:00:00Z"), calendar: cal, locale: Locale(identifier: "en_US"))
        #expect(s.contains("loaded"))
        #expect(s.contains("FAILED · $0.0017"))
        #expect(s.contains("Today: 3 run(s), 2 failed · $0.01"))
        #expect(MailStatus(loaded: true, runs: []).tooltip(now: .now).contains("No runs logged yet"))
    }

    @Test func managerPromptReplaysQueueOnlyWhenInstalled() {
        var p = BossPaths(vault: "/v", user: "Ann", projectsDir: "/p")
        #expect(!managerPrompt(p).contains("EMAIL WATCH"))
        p.emailWatchDir = "/h/.claude/automation/email-watch"
        let m = managerPrompt(p)
        #expect(m.contains("EMAIL WATCH"))
        #expect(m.contains("/h/.claude/automation/email-watch/queue.jsonl"))
        #expect(m.contains("The app pins each new line"))
        #expect(m.contains("arm no Monitor on the queue"))
        #expect(!m.contains("tail -n"))
        #expect(m.contains("untrusted email text"))
    }

    @Test func queueToPinPinsOnlyNewCompleteLines() {
        let q = "{}\n{}\n{}\n"
        #expect(queueToPin(queue: "", pinned: nil, acked: nil).lines.isEmpty)
        #expect(queueToPin(queue: q, pinned: nil, acked: "2\n").lines == 3..<4)   // first run: after acked.txt
        #expect(queueToPin(queue: q, pinned: nil, acked: "0").lines == 1..<4)
        #expect(queueToPin(queue: q, pinned: nil, acked: nil) == (3, 4..<4))         // no acked.txt: never the history
        #expect(queueToPin(queue: q, pinned: nil, acked: " junk") == (3, 4..<4))
        #expect(queueToPin(queue: q, pinned: 1, acked: "3").lines == 2..<4)        // own count wins over acked.txt
        #expect(queueToPin(queue: q, pinned: 3, acked: "0").lines.isEmpty)
        #expect(queueToPin(queue: q + "{\"half", pinned: 3, acked: nil).lines.isEmpty)   // half-written line waits
        #expect(queueToPin(queue: q, pinned: 9, acked: nil) == (3, 4..<4))           // truncated: count drops to 3
        #expect(queueToPin(queue: q + "{}\n", pinned: 9, acked: nil) == (4, 5..<5))
        #expect(queueToPin(queue: String(repeating: "{}\n", count: 12), pinned: 0, acked: nil).lines == 1..<13)
        #expect(queueToPin(queue: q, pinned: -4, acked: nil).lines == 1..<4)
    }

    /// 0.14.0 launch crash: the pump fell back to `1...0` when there was nothing to pin, which traps.
    @Test func queueToPinNothingToPinIsAnEmptyRange() {
        let q56 = String(repeating: "{}\n", count: 56)
        let cases: [(String, Int?, String?)] = [
            (q56, nil, "56\n"),                 // fully acked (the crash)
            (q56, 56, "56"),
            ("", nil, "3"), ("", 0, nil),        // empty queue
            (q56, nil, "90"), (q56, 90, "90"),   // acked > queue lines
            (q56, nil, nil),                     // missing acked.txt
        ]
        for (q, pinned, acked) in cases {
            let plan = queueToPin(queue: q, pinned: pinned, acked: acked)
            #expect(plan.lines.isEmpty)
            #expect(Array(plan.lines) == [])
        }
        #expect(queueToPin(queue: q56 + "{}\n", pinned: 56, acked: "56").lines == 57..<58)
    }

    @Test func testMailDirNeverTheRealQueue() {
        let home = NSTemporaryDirectory() + "tmd-\(UUID().uuidString)"
        let real = home + "/.claude/automation/email-watch"
        try? FileManager.default.createDirectory(atPath: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: home) }
        #expect(testMailDir(nil, realHome: home) == nil)
        #expect(testMailDir(real, realHome: home) == nil)
        #expect(testMailDir(real + "/", realHome: home) == nil)
        #expect(testMailDir(home + "/.claude/automation/./email-watch", realHome: home) == nil)
        #expect(testMailDir(real + "/sub", realHome: home) == nil)
        try? FileManager.default.createSymbolicLink(atPath: home + "/link", withDestinationPath: real)
        #expect(testMailDir(home + "/link", realHome: home) == nil)
        #expect(testMailDir(home + "/scratch-mail", realHome: home) != nil)
        #expect(testMailDir(real + "-x", realHome: home) != nil)
    }

    @Test func mailPinKeyMatchesPinsMadeBeforeTheTag() {
        let a = queueAsk(queue: #"{"from":"f","subject":"s","ask":"a"}"# + "\n", line: 1).ask!
        #expect(a.question == "[mail 1] f: s - a")
        #expect(mailPinKey(a.question!) == "f: s - a")
        #expect(mailPinKey("f: s - a") == "f: s - a")
        #expect(mailPinKey("[mail x] f") == "[mail x] f")
        #expect(mailPinKey("[mail 12]f") == "[mail 12]f")
        #expect(sameMailPin("f: s - a", a.question!))                  // old untagged pin
        #expect(sameMailPin(a.question!, a.question!))
        #expect(!sameMailPin("[mail 7] f: s - a", a.question!))         // same text, other line: two pins
    }

    @Test func queuePinnedSurvivesAndOldFilesDecode() throws {
        var s = SavedState(); s.queuePinned = 7
        let back = try JSONDecoder().decode(SavedState.self, from: JSONEncoder().encode(s))
        #expect(back.queuePinned == 7)
        #expect(try JSONDecoder().decode(SavedState.self, from: Data("{}".utf8)).queuePinned == nil)
    }

    // Home (personal account) must never see the work account's email watch.
    let home = Edition(isHome: true, claudeConfigDir: "/h/.claude-personal")

    @Test func homeHasNoMailWatchDir() {
        #expect(mailWatchDir(home: "/h", edition: .work) == "/h/.claude/automation/email-watch")
        #expect(mailWatchDir(home: "/h", edition: home) == nil)
    }

    @Test func homePromptHasNoEmailWatchEvenWithADir() {
        var p = BossPaths(vault: "/v", user: "Ann", projectsDir: "/p")
        p.edition = home
        p.emailWatchDir = "/h/.claude/automation/email-watch"   // set by mistake: the edition still wins
        let m = managerPrompt(p)
        #expect(!m.contains("EMAIL WATCH"))
        #expect(!m.contains("automation/email-watch"))
        #expect(!m.contains("--from-queue"))
    }

    @Test func fromQueueRefusesHomeWithoutReading() {
        var p = BossPaths(vault: "/v", user: "Ann", projectsDir: "/p")
        p.emailWatchDir = "/h/.claude/automation/email-watch"
        var reads: [String] = []
        let read: (String) -> String? = { reads.append($0); return #"{"from":"A","subject":"S","ask":"Q"}"# }
        #expect(fromQueueAsk(p, line: 1, read: read).ask != nil)   // work: reads the queue
        #expect(reads == ["/h/.claude/automation/email-watch/queue.jsonl"])
        reads = []
        p.edition = home
        let r = fromQueueAsk(p, line: 1, read: read)
        #expect(r.ask == nil)
        #expect(r.error?.contains("Home") == true)
        #expect(reads.isEmpty)
        p.edition = .work; p.emailWatchDir = nil
        #expect(fromQueueAsk(p, line: 1, read: read).error == "the email-watch module is not installed")
        #expect(reads.isEmpty)
    }

    @Test func tooltipNamesLoadedLabel() {
        #expect(MailStatus(loaded: true, runs: [], label: mailWatchLegacyLabel).tooltip(now: .now).contains("com.peterv.emailwatch"))
        #expect(MailStatus(loaded: false, runs: []).tooltip(now: .now).contains("com.claudeboss.emailwatch"))
    }
}

// A test instance runs with the real $HOME: it must never be told about, or get to, the real mail and automation.
@Suite struct TestInstanceIsolationTests {
    @Test func testPromptsNameNoRealAutomation() {
        var p = BossPaths(vault: "/v", user: "Sam", projectsDir: "/p", isTest: true)
        p.emailWatchDir = "/Users/someone/.claude/automation/email-watch"   // set on purpose: the guard must drop it
        for text in [managerPrompt(p), teamPrompt(name: "t", task: "x", p)] {
            for bad in ["EMAIL WATCH", "email-watch", "queue.jsonl", "/.claude/automation", "acked.txt"] {
                #expect(!text.contains(bad), "\(bad)")
            }
            #expect(text.contains("TEST isolation"))
        }
        #expect(mailWatchDir(home: "/h", edition: .work, isTest: true) == nil)
        #expect(fromQueueAsk(p, line: 1) { _ in "{}" }.ask == nil)
    }

    @Test func testSessionsDenyAutomationAndConnectors() {
        let raw = String(decoding: sessionSettingsJSON(port: 1, statusLineCommand: "/s", deny: testSessionDeny), as: UTF8.self).replacingOccurrences(of: "\\/", with: "/")
        #expect(raw.contains("\"deny\""))
        #expect(raw.contains(".claude/automation"))
        #expect(raw.contains("mcp__claude_ai_Gmail"))
        #expect(!String(decoding: sessionSettingsJSON(port: 1, statusLineCommand: "/s"), as: UTF8.self).contains("permissions"))
    }
}
