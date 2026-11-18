import Foundation
import Testing
@testable import BossCore

@Suite struct EditionTests {
    let home = Edition(info: ["BossEdition": "home", "BossClaudeConfigDir": "~/.claude-personal"], home: "/Users/sam")

    @Test func workIsTodaysValues() {
        for info in [nil, [:], ["BossEdition": "work"]] as [[String: Any]?] {
            let w = Edition(info: info, home: "/Users/sam")
            #expect(w == .work && !w.isHome && w.claudeConfigDir == nil)
        }
        let w = Edition.work
        #expect(w.appName == "Claude Boss" && w.title == "CLAUDE BOSS" && w.remoteSessionName == remoteSessionName)
        #expect(w.supportDirName(isTest: false) == "ClaudeBoss" && w.supportDirName(isTest: true) == "ClaudeBoss-test")
        #expect(w.managerName(isTest: false) == "mgr" && w.managerName(isTest: true) == "mgr-test")
        #expect(w.teamPrefix(isTest: false) == "" && w.teamPrefix(isTest: true) == "test-")
    }

    @Test func homeValues() {
        #expect(home.isHome && home.claudeConfigDir == "/Users/sam/.claude-personal")
        #expect(Edition(info: ["BossEdition": "home"], home: "/Users/sam").claudeConfigDir == "/Users/sam/.claude-personal")
        #expect(home.appName == "Claude Boss Home" && home.remoteSessionName != remoteSessionName)
        #expect(home.supportDirName(isTest: false) == "ClaudeBoss-home" && home.supportDirName(isTest: true) == "ClaudeBoss-home-test")
        #expect(home.managerName(isTest: false) == "homemgr" && home.managerName(isTest: true) == "homemgr-test")
        #expect(home.teamPrefix(isTest: false) == "home-" && home.teamPrefix(isTest: true) == "home-test-")
    }

    /// Claude Code loads ~/.claude/CLAUDE.md as project memory from any cwd under $HOME:
    /// Home must exclude the work rules, work must exclude nothing.
    @Test func homeExcludesWorkRules() throws {
        #expect(Edition.work.claudeMdExcludes.isEmpty)
        #expect(home.claudeMdExcludes.contains("/Users/sam/.claude/CLAUDE.md"))
        #expect(home.claudeMdExcludes.contains("/Users/sam/.claude/rules/**"))
        let raw = { (x: [String]) in String(decoding: sessionSettingsJSON(port: 1, statusLineCommand: "/s", claudeMdExcludes: x), as: UTF8.self) }
        #expect(!raw([]).contains("claudeMdExcludes"))
        #expect(raw(home.claudeMdExcludes).contains("claudeMdExcludes"))
    }

    @Test func noCollisions() {
        let all = [Edition.work, home].flatMap { e in [false, true].map { (e, $0) } }
        #expect(Set(all.map { $0.0.supportDirName(isTest: $0.1) }).count == 4)
        #expect(Set(all.map { $0.0.managerName(isTest: $0.1) }).count == 4)
        #expect(Set(all.map { $0.0.teamPrefix(isTest: $0.1) }).count == 4)
        // A home team can never take the work manager's name, and vice versa.
        var p = BossPaths(workspace: "/w", user: "U", projectsDir: "/p"); p.edition = home
        #expect(teamSessionName("mgr", p) == "home-mgr" && p.managerName == "homemgr")
        #expect(managerPrompt(p).contains("\"home-\""))
    }

    @Test func account() {
        #expect(Edition.work.shellAccountLine == "unset CLAUDE_CONFIG_DIR")
        #expect(home.shellAccountLine == "export CLAUDE_CONFIG_DIR='/Users/sam/.claude-personal'")
        #expect(shellWrapped(["x"]).args[1].hasPrefix("unset CLAUDE_CONFIG_DIR;"))
        #expect(shellWrapped(["x"], edition: home).args[1].hasPrefix("export CLAUDE_CONFIG_DIR='/Users/sam/.claude-personal';"))
        var env = ["CLAUDE_CONFIG_DIR": "/elsewhere", "A": "1"]
        Edition.work.apply(to: &env)
        #expect(env == ["A": "1"])
        home.apply(to: &env)
        #expect(env["CLAUDE_CONFIG_DIR"] == "/Users/sam/.claude-personal")
    }

    /// A work test instance must never write the real ~/.claude: it gets its own fixed dir.
    @Test func workTestHasItsOwnAccountDir() {
        let t = Edition(info: nil, home: "/Users/sam", isTest: true)
        #expect(!t.isHome && t.claudeConfigDir == "/Users/sam/.claude-boss-test" && t.claudeMdExcludes.isEmpty)
        #expect(t.shellAccountLine == "export CLAUDE_CONFIG_DIR='/Users/sam/.claude-boss-test'")
        #expect(Edition(info: nil, home: "/Users/sam", isTest: false) == .work)
        #expect(Edition(info: ["BossEdition": "home"], home: "/Users/sam", isTest: true).claudeConfigDir == "/Users/sam/.claude-personal")
    }

    @Test func homeDefaultsAreGenericAndProbeNothing() {
        var probed: [String] = []
        let c = home.defaultConfig(home: "/Users/sam", fullName: "Ana Lima") { probed.append($0); return true }
        #expect(probed.isEmpty)
        #expect(c.projectsDir == "/Users/sam" && c.workspace == "/Users/sam/Documents/Claude Boss Home")
        #expect(c.blockedDirs.isEmpty && c.name == "Ana")
        #expect(Edition.work.defaultConfig(home: "/Users/sam", fullName: "Alex Kim") { _ in false }.workspace == "/Users/sam/Documents/Claude Boss")
    }
}

/// install.sh: Home is opt-in (`--home`), then kept for as long as it is installed.
@Suite struct InstallChoiceTests {
    func editions(_ args: [String], homeInstalled: Bool) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        if homeInstalled {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent("Claude Boss Home.app"), withIntermediateDirectories: true)
        }
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../scripts/install.sh").standardized.path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script, "--print-editions"] + args
        p.environment = ["INSTALL_DIR": dir.path, "PATH": "/usr/bin:/bin"]
        let out = Pipe(); p.standardOutput = out
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @Test func testIDNamesTheTestManager() {
        var p = BossPaths(vault: "/s/vault", user: "u", projectsDir: "/s/p", isTest: true)
        #expect(p.managerName == "mgr-test")
        p.testID = "a1"
        #expect(p.managerName == "mgr-test-a1")
        var real = BossPaths(workspace: "/w", user: "u", projectsDir: "/p")
        real.testID = "a1"
        #expect(real.managerName == "mgr")
    }

    @Test func testTagAndPortSeparateParallelInstances() {
        var p = BossPaths(vault: "/s/vault", user: "u", projectsDir: "/s/p", isTest: true)
        #expect(p.teamPrefix == "test-" && p.previewPort == 47556)
        p.testTag = "k3x9"; p.testPreviewPort = 47612
        #expect(teamSessionName("demo", p) == "test-k3x9-demo" && teamSessionName("test-k3x9-demo", p) == "test-k3x9-demo"
                && teamSessionName("test-demo", p) == "test-k3x9-demo")
        #expect(previewURL(team: "demo", port: p.previewPort) == "http://127.0.0.1:47612/demo/")
        #expect(importTeamName(title: "a very long imported session title", folder: "", taken: [], p).count <= 14)
        var real = BossPaths(workspace: "/w", user: "u", projectsDir: "/p")
        real.testTag = "k3x9"; real.testPreviewPort = 47612
        #expect(real.teamPrefix == "" && real.previewPort == 47555)
    }

    @Test func homeHasItsOwnPreviewPort() {
        var home = BossPaths(workspace: "/w", user: "u", projectsDir: "/p")
        home.edition = Edition(isHome: true, claudeConfigDir: "/u/.claude-personal")
        #expect(home.previewPort == 47557)
        var homeTest = BossPaths(vault: "/s/vault", user: "u", projectsDir: "/s/p", isTest: true)
        homeTest.edition = home.edition
        #expect(homeTest.previewPort == 47558)
        homeTest.testPreviewPort = 47612
        #expect(homeTest.previewPort == 47612)
    }

    @Test func homeIsOptIn() throws {
        #expect(try editions([], homeInstalled: false) == "Claude Boss")
        #expect(try editions(["--home"], homeInstalled: false) == "Claude Boss|Claude Boss Home")
        #expect(try editions([], homeInstalled: true) == "Claude Boss|Claude Boss Home")
    }
}
