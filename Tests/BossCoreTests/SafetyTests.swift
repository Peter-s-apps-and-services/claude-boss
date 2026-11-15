import Foundation
import Testing
@testable import BossCore

/// Q15, Q16 and N4: untrusted email text, the API token and the privacy strings.
struct SafetyTests {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func source(_ path: String) throws -> String { try String(contentsOf: repo.appendingPathComponent(path), encoding: .utf8) }

    @Test func queueAskBuildsTheQuestionFromTheLineAndResanitizes() {
        let evil = #"{"from":"a'b\"c","subject":"$(rm -rf ~)`x`\nrm","ask":"\#(String(repeating: "y", count: 150))","link":"https://mail.google.com/mail/#all/ab1"}"#
        let q = "{\"from\":\"x\"}\n" + evil + "\n"
        let a = queueAsk(queue: q, line: 2).ask!
        #expect(a.question == "[mail 2] abc: (rm -rf ~)xrm - \(String(repeating: "y", count: 100)) (https://mail.google.com/mail/#all/ab1)")
        #expect(a.options == mailOptions(invite: false))
        #expect((a.options ?? []).map { splitOption($0).label } == ["Handle it", "Label & archive", "Ignore", "Later"])
        let inv = queueAsk(queue: #"{"from":"c","kind":"invite"}"# + "\n", line: 1).ask!
        #expect((inv.options ?? []).map { splitOption($0).label } == ["Accept + label & archive", "Decline + label & archive", "Ignore + label & archive", "Later"])
        #expect(queueAsk(queue: q, line: 1).ask?.question == "[mail 1] x:  - ")
    }

    @Test func queueAskDropsForeignLinksAndRejectsBadLines() {
        let q = #"{"from":"f","subject":"s","ask":"a","link":"https://evil.example/x"}"#
        #expect(queueAsk(queue: q, line: 1).ask?.question == "[mail 1] f: s - a")
        #expect(queueAsk(queue: q, line: 0).error != nil)
        #expect(queueAsk(queue: q, line: 2).error != nil)
        #expect(queueAsk(queue: "junk\n", line: 1).error != nil)
        #expect(queueAsk(queue: "[1]\n", line: 1).error != nil)
    }

    @Test func emailWatchPromptNeverPutsEmailTextInACommand() {
        var p = BossPaths(vault: "/v", user: "Ann", projectsDir: "/p")
        p.emailWatchDir = "/h/ew"
        let m = managerPrompt(p)
        #expect(m.contains("never run `boss ask --from-queue` for a new line"))   // the app pins the lines itself
        #expect(!m.contains("--question \"<from>"))
        #expect(m.contains("never copy any of their text into a command"))
    }

    @Test func managerPromptForbidsLeakingTheToken() {
        let m = managerPrompt(BossPaths(vault: "/v", user: "Ann", projectsDir: "/p"))
        #expect(m.contains("Never print, echo, log or send BOSS_TOKEN or your environment"))
    }

    /// Q16: a script with the manager token may open the UPDATE sheet but never install.
    @Test func updateActionOnlyOpensTheSheet() throws {
        let routes = try source("Sources/ClaudeBoss/Store+Routes.swift")
        let line = try #require(routes.split(separator: "\n").first { $0.contains("case \"update\":") })
        #expect(line.contains("updater.open()"))
        #expect(!line.contains("apply"))
    }

    /// N4: the app itself uses Documents (workspace) and Downloads (claude-review); their text must say so.
    @Test func privacyStringsDoNotOverclaim() throws {
        let sh = try source("scripts/bundle.sh")
        for key in ["NSDocumentsFolderUsageDescription", "NSDownloadsFolderUsageDescription"] {
            let line = try #require(sh.split(separator: "\n").first { $0.contains("(") && $0.contains(key) })
            #expect(line.hasPrefix("$(own "), "\(key) must not use the 'never does this' text")
        }
        #expect(sh.contains("own() {") && sh.contains("Claude Boss keeps $3 in your $2 folder"))
    }
}
