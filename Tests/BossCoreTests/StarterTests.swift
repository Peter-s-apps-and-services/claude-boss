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
    let banned = try NSRegularExpression(pattern: #"peter|/Users/|obsidian_notes|icloud|xox[abp]-\d"#,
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
        .replacingOccurrences(of: "peterviernik/claude-boss", with: "")
        .replacingOccurrences(of: "GitHub user `peterviernik`", with: "")
        .replacingOccurrences(of: "com.peterv.", with: "")
        .replacingOccurrences(of: "/Users/you/", with: "")
    let banned = try NSRegularExpression(pattern: #"peter|/Users/|obsidian_notes|mobile documents|local dev|cmux|jira|cockpit|xox[abp]-\d"#,
                                         options: [.caseInsensitive])
    let hit = banned.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    #expect(hit == nil, "README.md has a personal reference: \(hit.map { (text as NSString).substring(with: $0.range) } ?? "")")
}
