import Foundation
import Testing
@testable import BossCore

@Suite struct UpdateTests {
    /// The 30-min origin check only alerts (PRIVACY.md): pull and build start from a click on UPDATE.
    @Test func originCheckNeverBuilds() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let src = try String(contentsOf: repo.appendingPathComponent("Sources/ClaudeBoss/Store+Update.swift"), encoding: .utf8)
        let check = try #require(src.range(of: "    func check() {")), next = try #require(src.range(of: "\n    func ", range: check.upperBound..<src.endIndex))
        let body = src[check.upperBound..<next.lowerBound]
        #expect(!body.contains("apply("))
        #expect(!body.contains("merge"))
        #expect(!body.contains("install.sh"))
    }

    @Test func checkFailedShowsAfterThreeInARow() {
        #expect(!updateCheckFailedVisible(failuresInARow: 0))
        #expect(!updateCheckFailedVisible(failuresInARow: 2))
        #expect(updateCheckFailedVisible(failuresInARow: 3))
    }

    @Test func compare() {
        #expect(versionNewer("0.5.0", than: "0.4.0"))
        #expect(versionNewer("0.10.0", than: "0.9.0"))
        #expect(versionNewer("1.0", than: "0.9.9"))
        #expect(!versionNewer("0.4.0", than: "0.4.0"))
        #expect(!versionNewer("0.4", than: "0.4.0"))
        #expect(!versionNewer("0.3.9", than: "0.4.0"))
        #expect(!versionNewer("garbage", than: "0.4.0"))
        #expect(versionNewer("v0.5.0\n", than: "0.4.0"))
    }

    let md = "# Changelog\n\n## [Unreleased]\n\n- x\n\n## [0.5.0]\n\n### Added\n- new thing\n\n## [0.4.0]\n\n- old\n"

    @Test func section() {
        #expect(changelogSection(md, version: "0.5.0") == "### Added\n- new thing")
        #expect(changelogSection(md, version: "v0.4.0") == "- old")
        #expect(changelogSection(md, version: "0.9.0") == nil)
    }
}

@Suite struct UpdatePlanTests {
    let d0 = Date(timeIntervalSince1970: 100), d1 = Date(timeIntervalSince1970: 200)
    @Test func plan() {
        func p(_ o: Bool, _ l: Bool, _ c: Bool, _ f: Bool) -> UpdatePlan { planUpdate(originNewer: o, localNewer: l, treeClean: c, fastForwardable: f) }
        #expect(p(true, true, true, true) == UpdatePlan(pull: true, install: true, skipNote: nil))
        #expect(p(false, false, true, true) == UpdatePlan(pull: false, install: false, skipNote: nil))
        #expect(p(false, false, false, false).skipNote == nil)
        // origin newer, tracked changes: nothing, and it says why
        #expect(p(true, false, false, true).pull == false && p(true, false, false, true).install == false)
        #expect(p(true, false, false, true).skipNote?.contains("uncommitted") == true)
        // diverged: no pull; install local HEAD only when it is newer
        #expect(p(true, false, true, false) == UpdatePlan(pull: false, install: false, skipNote: "Skipped the pull: the branch has diverged from origin."))
        #expect(p(true, true, true, false).install && !p(true, true, true, false).pull)
        // The 0.6.0 bug: HEAD == origin (0.7.0), installed 0.6.0 -> install without a pull
        #expect(p(false, true, true, true) == UpdatePlan(pull: false, install: true, skipNote: nil))
        #expect(p(false, true, false, true) == UpdatePlan(pull: false, install: false, skipNote: "Skipped the install of local HEAD: the source tree has uncommitted changes to tracked files."))
    }
    @Test func installed() {
        let run = (version: "0.5.0", sha: "abc")
        #expect(!installedDiffers(running: run, installed: AppStamp(version: "0.5.0", sha: "abc", mtime: d0)))
        #expect(!installedDiffers(running: run, installed: nil))
        #expect(installedDiffers(running: run, installed: AppStamp(version: "0.6.0", sha: "abd", mtime: d0)))
        #expect(installedDiffers(running: run, installed: AppStamp(version: "0.5.0", sha: "def", mtime: d0)))
        #expect(!installedDiffers(running: run, installed: AppStamp(version: "0.4.0", sha: "def", mtime: d0)))   // older: no downgrade
        // The other edition's RELAUNCH reinstalls this one with the same build: a new mtime alone is not an update.
        #expect(!installedDiffers(running: run, installed: AppStamp(version: "0.5.0", sha: "abc", mtime: d1)))
    }
    /// Ready only for a newer build; the running build (after the relaunch onto it) and older ones are idle.
    @Test func newerBuild() {
        let run = (version: "0.13.3", sha: "3edffdb")
        #expect(!isNewerBuild(version: "0.13.3", sha: "3edffdb", running: run))         // staged == running
        #expect(!isNewerBuild(version: "0.13.3", sha: "3edffdb-dirty", running: run))   // same commit, dirty tree
        #expect(!isNewerBuild(version: "0.13.2", sha: "b1f3211", running: run))         // staged older
        #expect(isNewerBuild(version: "0.13.4", sha: "abc1234", running: run))          // newer version
        #expect(isNewerBuild(version: "0.13.3", sha: "abc1234", running: run))          // same version, another commit
    }
    @Test func relaunch() {
        #expect(shouldRelaunch(installed: true, installedDiffers: false))
        #expect(shouldRelaunch(installed: false, installedDiffers: true))
        #expect(!shouldRelaunch(installed: false, installedDiffers: false))
    }
}

@Suite struct UpdateRepoGuardTests {
    @Test func remoteFromRef() {
        #expect(remoteName(ofRef: "origin/main") == "origin")
        #expect(remoteName(ofRef: "upstream/feature/x") == "upstream")
        #expect(remoteName(ofRef: "main") == "origin")
    }

    @Test func onlyAClaudeBossCloneUpdates() {
        func p(_ git: Bool, _ url: String?) -> String? { updateRepoProblem(repo: "/r", hasGitDir: git, remote: "origin", remoteURL: url) }
        #expect(p(true, "https://github.com/Peter-s-apps-and-services/claude-boss.git\n") == nil)
        #expect(p(true, "git@github-personal:Peter-s-apps-and-services/claude-boss.git") == nil)
        #expect(p(true, "https://github.com/someone/Claude-Boss/") == nil)
        #expect(p(false, "https://github.com/Peter-s-apps-and-services/claude-boss.git")?.contains("not a git clone") == true)
        #expect(p(true, nil)?.contains("no git remote \"origin\"") == true)
        #expect(p(true, "")?.contains("no git remote") == true)
        #expect(p(true, "https://github.com/x/claude-boss-fork.git")?.contains("not a claude-boss repository") == true)
        #expect(p(true, "git@github.com:x/other.git")?.contains("not a claude-boss repository") == true)
    }
}

@Suite struct StageTests {
    @Test func stamp() {
        #expect(StageStamp("0.12.0 abc1234\n") == StageStamp("0.12.0  abc1234"))
        #expect(StageStamp("0.12.0 abc1234")?.sha == "abc1234")
        #expect(StageStamp("") == nil)
        #expect(StageStamp("0.12.0") == nil)
    }

    @Test func usable() {
        let s = StageStamp("0.12.0 abc1234-dirty")!
        #expect(stagedUsable(s, running: ("0.11.0", "fff0000")))
        #expect(!stagedUsable(s, running: ("0.12.0", "abc1234")))          // that is what runs
        #expect(!stagedUsable(s, running: ("0.13.0", "fff0000")))          // stale leftover
        #expect(stagedUsable(s, running: ("0.12.0", "fff0000")))           // same version, newer commit
    }

    @Test func head() {
        let s = StageStamp("0.12.0 abc1234-dirty")
        #expect(stagedIsHead(s, head: "abc1234"))
        #expect(!stagedIsHead(s, head: "def5678"))
        #expect(!stagedIsHead(nil, head: "abc1234"))
        #expect(!stagedIsHead(s, head: ""))
    }
}

/// install.sh --staged: refuses a folder without a finished build and leaves the installed app alone.
@Suite struct InstallStagedTests {
    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../scripts/install.sh").standardized.path

    func run(_ args: [String], installDir: URL) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = [script] + args
        p.environment = ["INSTALL_DIR": installDir.path, "PATH": "/usr/bin:/bin", "HOME": installDir.path]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        return p.terminationStatus
    }

    @Test func swap() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let inst = root.appendingPathComponent("Applications"), stage = root.appendingPathComponent("stage")
        let app = inst.appendingPathComponent("Claude Boss.app")
        try fm.createDirectory(at: app, withIntermediateDirectories: true)
        try "old".write(to: app.appendingPathComponent("v"), atomically: true, encoding: .utf8)
        try fm.createDirectory(at: stage.appendingPathComponent("Claude Boss.app"), withIntermediateDirectories: true)
        try "new".write(to: stage.appendingPathComponent("Claude Boss.app/v"), atomically: true, encoding: .utf8)

        // No .stamp: an unfinished build. Nothing is installed.
        #expect(try run(["--staged", stage.path], installDir: inst) != 0)
        #expect(try String(contentsOf: app.appendingPathComponent("v"), encoding: .utf8) == "old")

        try "0.12.0 abc1234".write(to: stage.appendingPathComponent(".stamp"), atomically: true, encoding: .utf8)
        #expect(try run(["--staged", stage.path], installDir: inst) == 0)
        #expect(try String(contentsOf: app.appendingPathComponent("v"), encoding: .utf8) == "new")
        #expect(!fm.fileExists(atPath: stage.path))                                  // staged build consumed
        #expect(!fm.fileExists(atPath: inst.appendingPathComponent(".Claude Boss.app.new").path))
    }
}
