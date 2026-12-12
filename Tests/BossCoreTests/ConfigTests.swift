import Foundation
import Testing
@testable import BossCore

private let home = "/Users/ana"
private func dirs(_ set: Set<String>) -> (String) -> Bool { { set.contains($0) } }

@Test func missingOrGarbageConfigDecodesToNil() {
    #expect(decodeConfig(nil) == nil)
    #expect(decodeConfig(Data("not json".utf8)) == nil)
    #expect(decodeConfig(Data("[1,2]".utf8)) == nil)
}

@Test func configRoundTrips() {
    let c = UserConfig(name: "Ana", workspace: "/w", projectsDir: "/p", notesRoot: "/n", blockedDirs: ["/b"])
    #expect(decodeConfig(encodeConfig(c)) == c)
}

@Test func partialConfigDecodesWithBlanksAndIsRejected() {
    let c = decodeConfig(Data(#"{"name":"Ana"}"#.utf8))
    #expect(c == UserConfig(name: "Ana", autoTrust: true, gcloud: true))   // keys from before opt-in: on
    #expect(c?.normalized(home: home).problem(isDir: { _ in true }) != nil)
}

@Test func tildeAndDotsAreExpanded() {
    #expect(expandPath("~", home: home) == home)
    #expect(expandPath(" ~/Documents/Claude Boss ", home: home) == home + "/Documents/Claude Boss")
    #expect(expandPath("/a//b/../c", home: home) == "/a/c")
    #expect(expandPath("relative/x", home: home) == "relative/x")   // left for problem() to reject
    #expect(expandPath("~bob/x", home: home) == "~bob/x")
}

@Test func problemsNameBadFields() {
    let ok = UserConfig(name: "Ana", workspace: home + "/W", projectsDir: home + "/P")
    let isDir = dirs([home + "/P"])
    #expect(ok.problem(isDir: isDir) == nil)   // workspace may be missing: setup creates it
    var c = ok; c.name = ""
    #expect(c.problem(isDir: isDir) != nil)
    c = ok; c.name = "a\nb"
    #expect(c.problem(isDir: isDir) != nil)
    c = ok; c.workspace = "W"
    #expect(c.problem(isDir: isDir)?.contains("workspace") == true)
    c = ok; c.projectsDir = "P"
    #expect(c.problem(isDir: isDir)?.contains("projects") == true)
    c = ok; c.projectsDir = home + "/missing"
    #expect(c.problem(isDir: isDir)?.contains("does not exist") == true)
}

@Test func defaultsPreferDeveloperThenProjectsThenHome() {
    let both = defaultConfig(home: home, fullName: "Ana Lima", isDir: dirs([home + "/Local Dev", home + "/Developer", home + "/Projects"]))
    #expect(both.name == "Ana")
    #expect(both.workspace == home + "/Documents/Claude Boss")
    #expect(both.projectsDir == home + "/Developer")
    #expect(both.blockedDirs.isEmpty && both.notesRoot == nil)
    #expect(defaultConfig(home: home, fullName: "", isDir: dirs([home + "/Projects"])).projectsDir == home + "/Projects")
    // A personal folder name is never suggested.
    #expect(defaultConfig(home: home, fullName: "", isDir: dirs([home + "/Local Dev"])).projectsDir == home)
    let none = defaultConfig(home: home, fullName: "", isDir: dirs([]))
    #expect(none.projectsDir == home && none.name.isEmpty)
}

/// N3, Q23: a stranger opts in to folder trust and GCLOUD; a config from before keeps both on.
@Test func trustAndGcloudAreOptInButOldConfigsKeepThem() {
    let fresh = defaultConfig(home: home, fullName: "Ana", isDir: { _ in false })
    #expect(!fresh.autoTrust && !fresh.gcloud)
    let old = decodeConfig(Data(#"{"name":"P","workspace":"/w","projectsDir":"/p"}"#.utf8))!
    #expect(old.autoTrust && old.gcloud)
    var off = fresh; off.workspace = "/w"; off.projectsDir = "/p"
    let back = decodeConfig(encodeConfig(off))!
    #expect(back == off && !back.autoTrust && !back.gcloud)
    #expect(off.normalized(home: home).autoTrust == false)
    var on = off; on.autoTrust = true; on.gcloud = true
    #expect(on.normalized(home: home) == on)
}

@Test func promptsUseConfiguredNameAndFolder() {
    let p = BossPaths(workspace: "/w", user: "Ana", projectsDir: "/tmp/x")
    let all = [managerPrompt(p), teamPrompt(name: "t", task: "do", p), importBrief(name: "t", task: "do", p),
               finishTeamMessage(p), afkOnMessage(p)].joined(separator: "\n")
    #expect(!all.contains("Alex"))
    #expect(!all.contains("Local Dev"))
    #expect(!all.contains(" his ") && !all.contains(" him"))
    #expect(managerPrompt(p).contains("folders in /tmp/x"))
    #expect(managerPrompt(p).contains("waiting on Ana"))
    #expect(p.tasks == "/w/Tasks.md" && p.projects == "/w/Projects")
}

@Test func afkIsStateAndManagerIsTheOnlyGate() {
    let p = BossPaths(workspace: "/w", user: "Ana", projectsDir: "/p")
    let on = afkOnMessage(p)
    #expect(on.hasPrefix("[BOSS] AFK ON") && on.contains("boss state") && !on.contains("/give-it-your-best"))
    let mgr = managerPrompt(p)
    #expect(mgr.contains("run `boss state`"))
    #expect(mgr.contains("afk true: never wait on Ana") && mgr.contains("most reversible option"))
    #expect(mgr.contains("remote true") && mgr.contains("PushNotification") && mgr.contains("status proactive"))
    #expect(mgr.contains("single gate"))
    #expect(!mgr.contains("AFK OFF:"))
    let team = teamPrompt(name: "t", task: "do", p)
    #expect(team.contains("starting \"Question for Ana:\""))
    #expect(team.contains("tells you to raise it in your tile"))
    #expect(!team.contains("AFK"))
}

@Test func starterFilesAreNeutral() {
    let rules = starterRules(name: "Ana", personal: "")
    #expect(!rules.contains("Alex") && !rules.contains("/Users/"))
    #expect(rules.contains("For Ana to review") && rules.contains("git pull --ff-only") && rules.contains("When Ana must choose"))
    let mine = starterRules(name: "Ana", personal: "Never touch ~/Private\n\n- Ask before deleting\n")
    #expect(mine.hasSuffix("- Never touch ~/Private\n- Ask before deleting\n"))
    #expect(starterTasks(name: "Ana").contains("waiting on Ana"))
}

/// START always launches a fresh manager: its START DAY routine must restore continuity
/// from its own log, for whichever edition's manager name.
@Test func startDayReadsOwnLogTail() {
    var p = BossPaths(workspace: "/w", user: "Ana", projectsDir: "/tmp/x")
    #expect(managerPrompt(p).contains("last ~80 lines of /w/Logs/mgr.md"))
    p.edition = Edition(isHome: true, claudeConfigDir: "/h/.claude-personal")
    #expect(managerPrompt(p).contains("last ~80 lines of /w/Logs/homemgr.md"))
}

@Test func freshColleagueGetsNothingOfUser() {
    let home = "/Users/sam"
    let c = defaultConfig(home: home, fullName: "Test Colleague", isDir: { _ in false })
    #expect(c == UserConfig(name: "Test", workspace: home + "/Documents/Claude Boss", projectsDir: home))
    let p = BossPaths(workspace: c.workspace, user: c.name, projectsDir: c.projectsDir)
    let all = [managerPrompt(p), teamPrompt(name: "t", task: "do", p),
               starterRules(name: c.name, personal: "")].joined(separator: "\n")
    for s in ["Alex", "My_Notes", "Local Dev", "cmux", "Jira"] { #expect(!all.contains(s), "\(s)") }
}

/// Q35: APPROVE ALL's time limit is a config.json setting, default 60 minutes.
@Test func approveAllMinutesDefaultsAndRoundTrips() throws {
    func read(_ json: String) throws -> Int { try JSONDecoder().decode(UserConfig.self, from: Data(json.utf8)).approveAllMinutes }
    #expect(try read("{}") == 60)
    #expect(try read(#"{"approveAllMinutes": 15}"#) == 15)
    #expect(try read(#"{"approveAllMinutes": 0}"#) == 60)
    #expect(try read(#"{"approveAllMinutes": 5000}"#) == 60)
    #expect(try read(#"{"approveAllMinutes": "x"}"#) == 60)
    let c = UserConfig(name: "Ana", approveAllMinutes: 5)
    #expect(try JSONDecoder().decode(UserConfig.self, from: JSONEncoder().encode(c)) == c)
    #expect(c.normalized(home: "/h").approveAllMinutes == 5)
    // SETTINGS refuses a value out of range (an unparsable field arrives as 0).
    let ok = UserConfig(name: "Ana", workspace: "/w", projectsDir: "/p")
    for (m, bad) in [(0, true), (1, false), (1440, false), (1441, true)] {
        var x = ok; x.approveAllMinutes = m
        #expect((x.problem(isDir: { _ in true }) != nil) == bad, "\(m)")
    }
}

/// N3: auto-trust answers; without it the tile asks once and recovers once answered.
@Test func trustStepsWithAndWithoutAutoTrust() {
    #expect(trustStep(autoTrust: true, onScreen: true, awaiting: false) == .answer)
    #expect(trustStep(autoTrust: true, onScreen: true, awaiting: true) == .answer)   // auto-trust switched on while red
    #expect(trustStep(autoTrust: true, onScreen: false, awaiting: false) == .none)
    #expect(trustStep(autoTrust: true, onScreen: false, awaiting: true) == .answered)   // red, cursor unread, human answered
    #expect(trustStep(autoTrust: false, onScreen: true, awaiting: false) == .askUser)
    #expect(trustStep(autoTrust: false, onScreen: true, awaiting: true) == .none)   // stays red, asked once
    #expect(trustStep(autoTrust: false, onScreen: false, awaiting: true) == .answered)
    #expect(trustStep(autoTrust: false, onScreen: false, awaiting: false) == .none)
    // Auto-trust answers once per prompt; a second arrow down would wrap back to "No, exit".
    #expect(trustStep(autoTrust: true, onScreen: true, awaiting: false, answeredAgo: 3) == .none)
    #expect(trustStep(autoTrust: true, onScreen: true, awaiting: false, answeredAgo: trustRetryWindow) == .askUser)
    #expect(trustStep(autoTrust: true, onScreen: true, awaiting: true, answeredAgo: 60) == .none)
    #expect(trustStep(autoTrust: true, onScreen: false, awaiting: true, answeredAgo: 60) == .answered)
    #expect(trustStep(autoTrust: true, onScreen: false, awaiting: false, answeredAgo: 60) == .none)
}

/// Auto-recover is on by default and for configs from before it; off survives save (normalized) and reload.
@Test func autoRecoverDefaultsOnAndOffRoundTrips() {
    #expect(UserConfig().autoRecover)
    var c = decodeConfig(Data(#"{"name":"P","workspace":"/w","projectsDir":"/p"}"#.utf8))!
    #expect(c.autoRecover)
    c.autoRecover = false
    #expect(decodeConfig(encodeConfig(c.normalized(home: home)))?.autoRecover == false)
}

@Test func oldNeedsWindowKeyStillLoadsAndIsKept() {
    // 0.14.35-0.14.37 wrote "needsWindow"; the setting is gone, the key rides along in extra.
    let c = decodeConfig(Data(#"{"name":"P","workspace":"/w","projectsDir":"/p","needsWindow":true}"#.utf8))!
    #expect(c.name == "P")
    #expect(String(decoding: encodeConfig(c.normalized(home: home)), as: UTF8.self).contains("needsWindow"))
}
