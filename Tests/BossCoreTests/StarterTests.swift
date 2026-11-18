import Testing
import Foundation
@testable import BossCore

private let repoStarter = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("starter").path

private func scratch() throws -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("starter-\(UUID().uuidString)").path
    try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return d
}

/// A tiny bundled kit: starter/skills/demo with SKILL.md + VERSION.
private func kit(version: String = "1") throws -> String {
    let s = try scratch() + "/starter"
    try FileManager.default.createDirectory(atPath: s + "/skills/demo", withIntermediateDirectories: true)
    try "---\nname: demo\n---\nhi\n".write(toFile: s + "/skills/demo/SKILL.md", atomically: true, encoding: .utf8)
    try version.write(toFile: s + "/skills/demo/VERSION", atomically: true, encoding: .utf8)
    return s
}

@Test func starterLinesParseAsTeamlessTasks() {
    let work = starterTaskLines(workspace: "/w", isHome: false)
    let items = parseTasks(work.joined(separator: "\n")).items
    #expect(items.count == starterTaskList.count)
    #expect(items.allSatisfy { $0.team == nil && $0.dir == "/w" && $0.status == .todo && $0.title.hasPrefix(starterPrefix) })
    let home = starterTaskLines(workspace: "/w", isHome: true)
    #expect(!home.contains { $0.contains("Slack") })
    #expect(starterTaskLines(workspace: "/w", isHome: true, all: true).count == starterTaskList.count)
}

/// The manager offers the top open starter task first, one a day: day one must be the first real task.
@Test func firstRealTaskIsOfferedFirst() {
    for isHome in [false, true] {
        let first = parseTasks(starterTaskLines(workspace: "/w", isHome: isHome)[0]).items[0]
        #expect(first.title == "Starter: Write your first real task")
    }
}

@Test func seedingIsOptIn() {
    #expect(!starterTasks(name: "Ana").contains(starterPrefix))
    let seeded = starterTasks(name: "Ana", starter: starterTaskLines(workspace: "/w", isHome: false))
    #expect(parseTasks(seeded).items.count == starterTaskList.count)
    #expect(parseTasks(seeded).badLines.isEmpty)
}

@Test func addStarterTasksAppendsOnlyMissing() {
    let existing = "# Tasks\n- [x] Starter: Connect Slack | | /w\n- [ ] Real work | team | /p"   // no trailing newline
    let r = addStarterTasks(to: existing, workspace: "/w", isHome: false)
    #expect(r.text.hasPrefix(existing + "\n"))
    #expect(r.added.count == starterTaskList.count - 1)
    #expect(!r.added.contains { $0.contains("Connect Slack") })
    let again = addStarterTasks(to: r.text, workspace: "/w", isHome: false)
    #expect(again.added.isEmpty && again.text == r.text)
}

@Test func testInstanceNeverGetsTheRealSkillsDir() {
    #expect(starterSkillsDir(claudeHome: "/h/.claude", isTest: false, supportDir: "/s", override: nil) == "/h/.claude/skills")
    #expect(starterSkillsDir(claudeHome: "/h/.claude", isTest: true, supportDir: "/s", override: nil) == "/s/test-skills")
    #expect(starterSkillsDir(claudeHome: "/h/.claude", isTest: false, supportDir: "/s", override: "/x") == "/x")
    #expect(starterSkillsDir(claudeHome: "/h/.claude-personal", isTest: false, supportDir: "/s", override: nil) == "/h/.claude-personal/skills")
}

@Test func installUpdateAndNeverOverwrite() throws {
    let s = try kit(), skills = try scratch() + "/skills"
    let dst = skills + "/demo"
    #expect(skillState(bundled: s + "/skills/demo", installed: dst) == .notInstalled)
    #expect(try installStarterSkill("demo", starterDir: s, skillsDir: skills).contains("installed"))
    #expect(skillState(bundled: s + "/skills/demo", installed: dst) == .installed)
    #expect(try installStarterSkill("demo", starterDir: s, skillsDir: skills).contains("already"))

    // A new bundled version updates an unmodified copy and keeps its dot files.
    try "secret".write(toFile: dst + "/.env", atomically: true, encoding: .utf8)
    try "2".write(toFile: s + "/skills/demo/VERSION", atomically: true, encoding: .utf8)
    #expect(skillState(bundled: s + "/skills/demo", installed: dst) == .updateAvailable)
    #expect(try installStarterSkill("demo", starterDir: s, skillsDir: skills).contains("updated"))
    #expect(FileManager.default.fileExists(atPath: dst + "/.env"))

    // Edited by the user: theirs now, refused.
    try "mine\n".write(toFile: dst + "/SKILL.md", atomically: true, encoding: .utf8)
    try "3".write(toFile: s + "/skills/demo/VERSION", atomically: true, encoding: .utf8)
    #expect(skillState(bundled: s + "/skills/demo", installed: dst) == .modified)
    #expect(throws: StarterError.self) { try installStarterSkill("demo", starterDir: s, skillsDir: skills) }
    #expect(try String(contentsOfFile: dst + "/SKILL.md", encoding: .utf8) == "mine\n")
}

/// REQUIRES is followed transitively, only bundled names count, and install names the missing ones.
@Test func installNamesMissingDependencies() throws {
    let s = try kit(), skills = try scratch() + "/skills", fm = FileManager.default
    for n in ["page", "qa"] {
        try fm.createDirectory(atPath: s + "/skills/" + n, withIntermediateDirectories: true)
        try "x".write(toFile: s + "/skills/\(n)/SKILL.md", atomically: true, encoding: .utf8)
    }
    try "page\n../etc nope demo".write(toFile: s + "/skills/demo/REQUIRES", atomically: true, encoding: .utf8)
    try "qa".write(toFile: s + "/skills/page/REQUIRES", atomically: true, encoding: .utf8)
    #expect(skillNeeds("demo", starterDir: s) == ["page", "qa"])
    _ = try installStarterSkill("qa", starterDir: s, skillsDir: skills)
    let r = try installStarterSkill("demo", starterDir: s, skillsDir: skills)
    #expect(r.hasSuffix("it uses page, not installed: offer them"))
    #expect(!(try installStarterSkill("qa", starterDir: s, skillsDir: skills)).contains("uses"))
}

@Test func foreignSkillAndBadNamesRefused() throws {
    let s = try kit(), skills = try scratch() + "/skills"
    try FileManager.default.createDirectory(atPath: skills + "/demo", withIntermediateDirectories: true)
    try "own".write(toFile: skills + "/demo/SKILL.md", atomically: true, encoding: .utf8)
    #expect(skillState(bundled: s + "/skills/demo", installed: skills + "/demo") == .foreign)
    #expect(throws: StarterError.self) { try installStarterSkill("demo", starterDir: s, skillsDir: skills) }
    #expect(try String(contentsOfFile: skills + "/demo/SKILL.md", encoding: .utf8) == "own")
    #expect(throws: StarterError.self) { try installStarterSkill("../demo", starterDir: s, skillsDir: skills) }
    #expect(throws: StarterError.self) { try installStarterSkill("nope", starterDir: s, skillsDir: skills) }
}

@Test func idleWatchReportsOncePerStretch() {
    var w = IdleWatch(after: 120)
    let t0 = Date(timeIntervalSince1970: 0)
    #expect(w.update([("a", "IDLE"), ("b", "WORKING")], now: t0).isEmpty)
    #expect(w.update([("a", "IDLE"), ("b", "IDLE")], now: t0 + 121) == ["a"])
    #expect(w.update([("a", "IDLE"), ("b", "IDLE")], now: t0 + 250) == ["b"])
    #expect(w.update([("a", "WORKING"), ("b", "IDLE")], now: t0 + 260).isEmpty)
    #expect(w.update([("a", "IDLE")], now: t0 + 270).isEmpty)
    #expect(w.update([("a", "IDLE")], now: t0 + 390) == ["a"])
}

@Test func managerPromptHasStarterSectionOnlyWithKit() {
    var p = BossPaths(workspace: "/w", user: "Ana", projectsDir: "/p")
    #expect(!managerPrompt(p).contains("STARTER TASKS"))
    p.starterDir = "/kit"
    #expect(managerPrompt(p).contains("STARTER TASKS"))
    #expect(managerPrompt(p).contains("/kit/guides/"))
    #expect(teamPrompt(name: "t", task: "x", p).contains("/w/Taste/Taste.md"))
}

/// The shipped kit: every task has a guide, every skill a VERSION, and nothing personal leaks.
@Test func bundledKitIsCompleteAndGeneric() throws {
    let fm = FileManager.default
    for t in starterTaskList { #expect(fm.fileExists(atPath: repoStarter + "/guides/\(t.slug).md"), "\(t.slug)") }
    let skills = bundledSkills(repoStarter)
    #expect(Set(skills) == ["email-archive", "give-it-your-best", "inbox-triage", "log", "pull-all", "readable-text", "slack-send-file"])
    for s in skills { #expect(fm.fileExists(atPath: repoStarter + "/skills/\(s)/VERSION"), "\(s)") }
    for s in skills {   // a typo in REQUIRES would silently drop a dependency
        let req = (try? String(contentsOfFile: repoStarter + "/skills/\(s)/REQUIRES", encoding: .utf8)) ?? ""
        for d in req.split(whereSeparator: \.isWhitespace) { #expect(skills.contains(String(d)), "\(s) REQUIRES \(d)") }
    }
    let banned = try NSRegularExpression(pattern: #"/Users/|my_notes|icloud|xox[abp]-\d"#,
                                         options: [.caseInsensitive])
    let e = fm.enumerator(atPath: repoStarter)!
    while let rel = e.nextObject() as? String {
        guard let text = try? String(contentsOfFile: repoStarter + "/" + rel, encoding: .utf8) else { continue }
        let hit = banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
        #expect(hit == nil, "\(rel) has a personal reference")
    }
}

/// The bundled README: both prompts point at it, and it names nothing personal (it ships to every install).
@Test func readmeIsPromptedAndGeneric() throws {
    var p = BossPaths(vault: "/v", user: "u", projectsDir: "/p", isTest: false)
    #expect(!managerPrompt(p).contains("Questions about Claude Boss"))
    p.readme = "/App/Contents/Resources/README.md"
    #expect(managerPrompt(p).contains("read `/App/Contents/Resources/README.md` first"))
    #expect(teamPrompt(name: "t", task: "x", p).contains("read `/App/Contents/Resources/README.md` first"))
    let readme = (repoStarter as NSString).deletingLastPathComponent + "/README.md"
    // Allowed: the repo's owner (cloning, bundle ids) and the example path. Everything else personal is banned.
    let text = try String(contentsOfFile: readme, encoding: .utf8)
        .replacingOccurrences(of: "Peter-s-apps-and-services/claude-boss", with: "")
        .replacingOccurrences(of: "com.peterv.", with: "")
        .replacingOccurrences(of: "/Users/you/", with: "")
    let banned = try NSRegularExpression(pattern: #"/Users/|my_notes|mobile documents|local dev|cmux|jira|xox[abp]-\d"#,
                                         options: [.caseInsensitive])
    let hit = banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    #expect(hit == nil, "README.md has a personal reference: \(hit.map { (text as NSString).substring(with: $0.range) } ?? "")")
}

@Test func dailyReviewStepOnlyWithHelper() {
    var p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    #expect(!managerPrompt(p).contains("daily-review.py"))
    p.dailyReview = "/App/Contents/Resources/daily-review.py"
    let m = managerPrompt(p)
    #expect(m.contains("python3 -I '/App/Contents/Resources/daily-review.py' --logs '\(p.logs)'"))
    #expect(m.contains("## Daily review YYYY-MM-DD") && m.contains("(from daily review)"))
}

@Test func loginCheckStepOnlyWithHelper() {
    var p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    #expect(!managerPrompt(p).contains("login-check.py"))
    p.loginCheck = "/App/Contents/Resources/login-check.py"
    let m = managerPrompt(p)
    #expect(m.contains("python3 -I '/App/Contents/Resources/login-check.py'") && m.contains("boss ask-run --interactive"))
    #expect(m.range(of: "login-check.py")!.lowerBound < m.range(of: "spawn teams for running")!.lowerBound)
}

@Test func autoRecoverNudgesThenRestartsOnceWhenNoAnswer() {
    var r = AutoRecover(idleAfter: 600, answerWithin: 300)
    let t0 = Date(timeIntervalSince1970: 0)
    let on = [(name: "a", task: "T", eligible: true)]
    #expect(r.update(on, now: t0).isEmpty)
    #expect(r.update(on, now: t0 + 599).isEmpty)
    #expect(r.update(on, now: t0 + 600).map(\.action) == [.nudge])
    #expect(r.update(on, now: t0 + 899).isEmpty)
    #expect(r.update(on, now: t0 + 900).map(\.action) == [.restart])
    // The new session hangs too: nudged again, then only mgr hears, once.
    #expect(r.update(on, now: t0 + 1000).isEmpty)
    #expect(r.update(on, now: t0 + 1600).map(\.action) == [.nudge])
    #expect(r.update(on, now: t0 + 1900).map(\.action) == [.tellManager])
    #expect(r.update(on, now: t0 + 9000).isEmpty)
}

@Test func autoRecoverNeverRestartsATeamThatAnswered() {
    var r = AutoRecover(idleAfter: 600, answerWithin: 300)
    let t0 = Date(timeIntervalSince1970: 0)
    let on = [(name: "a", task: "T", eligible: true)], off = [(name: "a", task: "T", eligible: false)]
    _ = r.update(on, now: t0); _ = r.update(on, now: t0 + 600)
    r.hook("a", prompt: nudgePrefix + " you have been idle")
    #expect(r.update(off, now: t0 + 610).isEmpty)   // working on the nudge
    #expect(r.update(on, now: t0 + 700).isEmpty)
    #expect(r.update(on, now: t0 + 1299).isEmpty)
    #expect(r.update(on, now: t0 + 1300).map(\.action) == [.tellManager])
    #expect(r.update(on, now: t0 + 5000).isEmpty)
    // mgr answers: a fresh ladder.
    r.hook("a", prompt: "mgr says go on")
    _ = r.update(on, now: t0 + 6000)
    #expect(r.update(on, now: t0 + 6600).map(\.action) == [.nudge])
}

@Test func autoRecoverIgnoresIneligibleTiles() {
    var r = AutoRecover(idleAfter: 600, answerWithin: 300)
    let t0 = Date(timeIntervalSince1970: 0)
    let off = [(name: "a", task: "T", eligible: false)]
    #expect(r.update(off, now: t0).isEmpty)
    #expect(r.update(off, now: t0 + 5000).isEmpty)
    // A held nudge (courier busy) makes the tile ineligible: the answer clock starts again.
    let on = [(name: "a", task: "T", eligible: true)]
    _ = r.update(on, now: t0 + 5000); _ = r.update(on, now: t0 + 5600)
    _ = r.update(off, now: t0 + 5700)
    #expect(r.update(on, now: t0 + 5950).isEmpty)
    #expect(r.update(on, now: t0 + 6249).isEmpty)
    #expect(r.update(on, now: t0 + 6250).map(\.action) == [.restart])
}

@Test func autoRecoverFastAnswerBetweenTicksRestartsTheIdleClock() {
    var r = AutoRecover(idleAfter: 600, answerWithin: 300)
    let t0 = Date(timeIntervalSince1970: 0)
    let on = [(name: "a", task: "T", eligible: true)]
    _ = r.update(on, now: t0); _ = r.update(on, now: t0 + 600)
    r.hook("a", prompt: nudgePrefix + " x"); r.hook("a", prompt: nil)   // reply and Stop between ticks
    #expect(r.update(on, now: t0 + 602).isEmpty)
    #expect(r.update(on, now: t0 + 1201).isEmpty)
    #expect(r.update(on, now: t0 + 1202).map(\.action) == [.tellManager])
    // pause() forgets the clocks: nothing fires on stale times.
    r.hook("a", prompt: "new work")
    _ = r.update(on, now: t0 + 2000)
    r.pause()
    #expect(r.update(on, now: t0 + 9000).isEmpty)
}

private let repoPlugin = (repoStarter as NSString).deletingLastPathComponent + "/plugin/boss"

/// The bundled boss plugin: the 7 Boss skills, a manifest, REQUIRES that resolve, nothing personal, no global paths.
@Test func bundledPluginIsCompleteAndGeneric() throws {
    let fm = FileManager.default
    let manifest = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: URL(fileURLWithPath: repoPlugin + "/.claude-plugin/plugin.json")))
    #expect(manifest["name"] == "boss" && manifest["version"] == "0.0.0")   // bundle.sh stamps VERSION
    let skills = pluginSkills(repoPlugin)
    #expect(skills == ["context-cost", "design-qa", "explainer", "mockup", "plan", "review-page", "trigger-test"])
    #expect(Set(skills).isDisjoint(with: bundledSkills(repoStarter)))   // the starter no longer offers them
    for s in skills {
        let req = (try? String(contentsOfFile: repoPlugin + "/skills/\(s)/REQUIRES", encoding: .utf8)) ?? ""
        for d in req.split(whereSeparator: \.isWhitespace) {
            #expect(skills.contains(String(d)) || bundledSkills(repoStarter).contains(String(d)), "\(s) REQUIRES \(d)")
        }
        let body = try String(contentsOfFile: repoPlugin + "/skills/\(s)/SKILL.md", encoding: .utf8)
        #expect(!body.contains(".claude}/skills"), "\(s) hardcodes the global skills folder")
        for n in ["review-page", "design-qa", "explainer", "mockup"] where n != s { #expect(!body.contains("`\(n)`"), "\(s) names \(n) without boss:") }
    }
    #expect(pluginNeeds(repoPlugin, starterDir: repoStarter) == ["readable-text"])
    let banned = try NSRegularExpression(pattern: #"/Users/|my_notes|icloud|xox[abp]-\d"#,
                                         options: [.caseInsensitive])
    let e = fm.enumerator(atPath: repoPlugin)!
    while let rel = e.nextObject() as? String {
        guard let text = try? String(contentsOfFile: repoPlugin + "/" + rel, encoding: .utf8) else { continue }
        #expect(banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil, "\(rel) has a personal reference")
    }
}

/// Inside Boss only unchanged Boss-installed copies are switched off automatically; edited or foreign
/// copies stay unless the user listed them.
@Test func bossSkillsOffHidesOnlyUnchangedCopies() throws {
    let root = NSTemporaryDirectory() + "boss-off-\(UUID().uuidString)"
    let s = root + "/starter", skills = root + "/skills"
    defer { try? FileManager.default.removeItem(atPath: root) }
    for n in ["a", "b"] {
        try FileManager.default.createDirectory(atPath: s + "/skills/" + n, withIntermediateDirectories: true)
        try "---\nname: \(n)\n---\n".write(toFile: s + "/skills/\(n)/SKILL.md", atomically: true, encoding: .utf8)
        _ = try installStarterSkill(n, starterDir: s, skillsDir: skills)
    }
    try FileManager.default.createDirectory(atPath: skills + "/a/snaps", withIntermediateDirectories: true)   // used context-cost output
    try "{}".write(toFile: skills + "/a/snaps/1.json", atomically: true, encoding: .utf8)
    try "edited".write(toFile: skills + "/b/SKILL.md", atomically: true, encoding: .utf8)
    try FileManager.default.createDirectory(atPath: skills + "/c", withIntermediateDirectories: true)   // the user's own
    #expect(isUnchangedBossCopy(skills + "/a") && !isUnchangedBossCopy(skills + "/b") && !isUnchangedBossCopy(skills + "/c"))
    #expect(bossSkillsOff(skillsDir: skills, pluginSkills: ["a", "b", "c", "d"], hidden: []) == ["a"])
    #expect(bossSkillsOff(skillsDir: skills, pluginSkills: ["a", "b", "c"], hidden: ["c", "a"]) == ["a", "c"])
    let json = String(decoding: sessionSettingsJSON(port: 1, statusLineCommand: "/s", skillsOff: ["a", "c"]), as: UTF8.self)
    #expect(json.contains(#""skillOverrides":{"#) && json.contains(#""a":"off""#) && json.contains(#""c":"off""#))
    #expect(!String(decoding: sessionSettingsJSON(port: 1, statusLineCommand: "/s"), as: UTF8.self).contains("skillOverrides"))
    #expect(parseSkillNames(" plan, review-page\nplan ../x .hidden boss:plan mockup") == ["plan", "review-page", "mockup"])
    let c = try JSONDecoder().decode(UserConfig.self, from: Data(#"{"name":"u","hiddenSkills":["plan"," ","x/y"]}"#.utf8)).normalized(home: "/h")
    #expect(c.hiddenSkills == ["plan"])
}

/// Mid-turn hang: hooks and transcript both quiet; a long tool call (build, tests) gets 6x the time.
@Test func hungMidTurnNeedsQuietHooksAndTranscript() {
    #expect(!isHungMidTurn(hookAge: 240, transcriptAge: 900, toolOpen: false, after: 300))   // hook 4 min ago
    #expect(!isHungMidTurn(hookAge: 360, transcriptAge: 60, toolOpen: false, after: 300))    // still writing
    #expect(isHungMidTurn(hookAge: 360, transcriptAge: 360, toolOpen: false, after: 300))
    // Long tool call: 20 min of a test run is not a hang; 30 min is.
    #expect(!isHungMidTurn(hookAge: 1200, transcriptAge: 1200, toolOpen: true, after: 300))
    #expect(isHungMidTurn(hookAge: 1800, transcriptAge: 1800, toolOpen: true, after: 300))
}

@Test func transcriptTailFindsOpenToolAndLastConversationLine() {
    let use = #"{"type":"assistant","timestamp":"2026-11-13T15:00:00.000Z","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash"}]}}"#
    let result = #"{"type":"user","timestamp":"2026-11-13T15:01:00.000Z","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}"#
    let prompt = #"{"type":"user","timestamp":"2026-11-13T15:02:00.500Z","message":{"content":"hi"}}"#
    // Bookkeeping after the tool_use (a queued nudge, an API retry) is not activity.
    let noise = #"{"type":"queue-operation","timestamp":"2026-11-13T15:09:00.000Z"}"# + "\n" + #"{"type":"api-request","timestamp":"2026-11-13T15:09:30.000Z"}"#
    let open = scanTranscriptTail("cut-off line\n" + use + "\n" + noise + "\n")
    #expect(open.toolOpen && open.lastActivity == Date(timeIntervalSince1970: 1_794_582_000))
    let done = scanTranscriptTail([use, result, prompt].joined(separator: "\n"))
    #expect(!done.toolOpen && done.lastActivity == Date(timeIntervalSince1970: 1_794_582_120.5))
    #expect(scanTranscriptTail("").lastActivity == nil && !scanTranscriptTail("").toolOpen)
    #expect(!done.orphaned)
}

/// A background job that died with a restart: CC's note (a plain-string user line) ends the transcript.
@Test func transcriptTailSeesJobOrphanedByRestart() {
    let stop = #"{"type":"assistant","timestamp":"2026-11-15T16:36:49.000Z","message":{"content":[{"type":"text","text":"waiting for the review"}]}}"#
    let note = #"{"type":"user","timestamp":"2026-11-15T16:37:07.000Z","message":{"role":"user","content":"<task-notification>\n<status>stopped</status>\n<summary>Background agent \"code-review\" didn't finish before the previous session ended</summary>\n</task-notification>"}}"#
    let queued = #"{"type":"queue-operation","operation":"enqueue","timestamp":"2026-11-15T16:37:08.000Z","content":"x"}"#
    let reply = #"{"type":"assistant","timestamp":"2026-11-15T16:38:00.000Z","message":{"content":[{"type":"text","text":"re-running it"}]}}"#
    #expect(scanTranscriptTail([stop, note, queued].joined(separator: "\n")).orphaned)
    #expect(!scanTranscriptTail([stop, note, reply].joined(separator: "\n")).orphaned)   // answered: no longer stuck on it
    #expect(!scanTranscriptTail(stop).orphaned)
    let quoted = #"{"type":"user","timestamp":"2026-11-15T16:40:00.000Z","message":{"content":"mgr: it says didn't finish before the previous session ended"}}"#
    #expect(!scanTranscriptTail([stop, quoted].joined(separator: "\n")).orphaned)   // a prompt quoting it is not the note
}

/// One-shot lines to mgr survive a relaunch; re-sent or stale ones do not.
@Test func oneShotLinesAreCarriedOthersAreNot() {
    let t = parseTasks("- [?] Fix it | t").items[0]
    let q = OpenQuestion(id: "4", question: "Which?", options: [], task: 1, taskTitle: "Fix it")
    let p = BossPaths(vault: "/v", user: "Alex", projectsDir: "/p")
    for l in [runResultMessage(id: "r1", exit: 0, output: "ok"), runCancelledMessage(id: "r1"),
              askAnswerMessage(q, "yes"), answerMessage(t, "yes"), askClosedTaskMessage(q, task: t),
              askClosedInTileMessage(q, team: "a", answer: "y"), resumeMessage(t), startMessage(t), starterNowMessage(t),
              reviewCommentMessage(path: "/r.md", text: "fix", team: "a", user: "Alex", toManager: true)!] {
        #expect(isOneShot(l), "\(l)")
    }
    for l in [startDayMessage, finishManagerMessage, finishTeamMessage(p), afkOnMessage(p), "\(nudgePrefix) idle",
              autoRecoverPrefix("a") + "idle", "[BOSS] START: task", "ANSWER Q1: plain text", ""] {
        #expect(!isOneShot(l), "\(l)")
    }
}
