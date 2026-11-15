import AppKit
import Foundation
import Observation
import BossCore

/// UPDATE: pull + build in the background while the app stays usable, then RELAUNCH when the user confirms.
/// Origin newer (clean, fast-forwardable tree) -> git merge --ff-only + `install.sh --stage` into a staging
/// folder (the installed app is not touched); the top bar then offers RELAUNCH TO vX, which runs
/// `install.sh --staged` (copy only) and relaunches. The 30-min origin check only shows the dot; nothing
/// is pulled or built until the user clicks UPDATE (PRIVACY.md).
/// Never prompts for credentials, never stashes / resets / rebases.
@MainActor @Observable
final class Updater {
    var available: String?          // newer version on origin, nil = none / unknown
    var installedNewer = false      // the installed app is a newer build than the running one
    var changelog = ""              // what the update brings
    var target = ""                 // "v0.6.0 · abc1234" shown in the confirm sheet
    var tooltip = String(localized: "Checking for updates…")
    var sheetOpen = false
    var log = ""
    var phase: UpdatePhase = .idle
    var installing = false          // RELAUNCH confirmed: copying the staged build into place
    var buildingVersion = ""        // the version being built, shown by the hammering Clawd
    var readyVersion = ""           // RELAUNCH TO v<this>
    var readyStaged = false         // false: someone already installed it (install.sh by hand), relaunch only
    var running: Bool { phase == .building || installing }
    var updateAvailable: Bool { available != nil || installedNewer }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks = 0
    var checkFailures = 0           // origin checks failed in a row; enough of them show UPDATE CHECK FAILED
    var checkFailed: Bool { updateCheckFailedVisible(failuresInARow: checkFailures) }
    @ObservationIgnored private let info = Bundle.main.infoDictionary
    @ObservationIgnored private var originChecked: String?   // last origin status, for the tooltip
    /// nil turns off the origin check and the background build. A test instance (BOSS_VAULT) never
    /// gets one: it would fetch, pull and build in the developer's checkout (M3 soak finding).
    /// A local pref written by scripts/install.sh, never baked into the bundle: a shared copy has none.
    private var repo: String? {
        // A test instance may point at a scratch clone (BOSS_TEST_UPDATE_REPO) to prove UPDATE end to end.
        let env = ProcessInfo.processInfo.environment
        // Only with a fake home too: install.sh installs into it (INSTALL_DIR), never /Applications.
        guard env["BOSS_VAULT"] == nil else { return testUpdateRepo(env: env) }
        return UserDefaults.standard.string(forKey: "BossRepoPath")
    }
    var hasRepo: Bool { repo != nil }
    private var ref: String { info?["BossRef"] as? String ?? "origin/main" }
    var current: String { info?["CFBundleShortVersionString"] as? String ?? "0" }
    var sha: String { info?["BossGitSha"] as? String ?? "?" }

    /// Where `install.sh --stage` builds to; under the (possibly fake) home, per edition.
    nonisolated static var stageDir: String {
        NSHomeDirectory() + "/Library/Caches/" + (Bundle.main.bundleIdentifier ?? "ClaudeBoss") + "/staged-update"
    }
    nonisolated static var buildLog: String { stageDir + ".log" }
    nonisolated static func stagedStamp() -> StageStamp? {
        (try? String(contentsOfFile: stageDir + "/.stamp", encoding: .utf8)).flatMap { StageStamp($0) }
    }

    /// Where scripts/install.sh puts the app: /Applications (admin users), else ~/Applications.
    /// Both present (old ~/Applications copy left behind): the one install.sh wrote last (newer Info.plist).
    /// A test instance (CFFIXED_USER_HOME) only looks in its own fake home, never at the real install.
    nonisolated static var installedApp: String {
        // Each edition updates and relaunches its own bundle; install.sh writes both.
        let app = appEdition.appName + ".app"
        let home = NSHomeDirectory() + "/Applications/" + app
        if ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] != nil { return home }
        let system = "/Applications/" + app
        func mtime(_ app: String) -> Date? {
            (try? FileManager.default.attributesOfItem(atPath: app + "/Contents/Info.plist"))?[.modificationDate] as? Date
        }
        switch (mtime(system), mtime(home)) {
        case let (s?, h?): return h > s ? home : system
        case (nil, _?): return home
        default: return system
        }
    }

    nonisolated static func installedStamp() -> AppStamp? {
        let plist = installedApp + "/Contents/Info.plist"
        guard let d = NSDictionary(contentsOfFile: plist),
              let m = (try? FileManager.default.attributesOfItem(atPath: plist))?[.modificationDate] as? Date else { return nil }
        return AppStamp(version: d["CFBundleShortVersionString"] as? String ?? "?", sha: d["BossGitSha"] as? String ?? "?", mtime: m)
    }

    func start() {
        check()
        // Every 60 s: the installed app (cheap, one plist). Every 30th tick: fetch origin.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.ticks += 1
                if self.ticks % 30 == 0 { self.check() } else { self.checkInstalled() }
            }
        }
    }

    func checkInstalled() {
        let st = Updater.installedStamp()
        installedNewer = installedDiffers(running: (current, sha), installed: st)
        if !running {
            if let s = Updater.stagedStamp(), stagedUsable(s, running: (current, sha)) {
                phase = .ready; readyStaged = true; readyVersion = s.version
            } else if installedNewer, let st {
                phase = .ready; readyStaged = false; readyVersion = st.version
            } else if phase == .ready { phase = .idle }
        }
        refreshTooltip()
        if installedNewer && available == nil, let st { setTarget(st) }
    }

    private func setTarget(_ st: AppStamp) {
        target = String(localized: "v\(st.version) · \(st.sha) (already installed)")
        let cl = (try? String(contentsOfFile: Updater.installedApp + "/Contents/Resources/CHANGELOG.md", encoding: .utf8)) ?? ""
        changelog = changelogSection(cl, version: st.version) ?? String(localized: "(no changelog section for \(st.version))")
    }

    private func refreshTooltip() {
        let me = "v\(current) · \(sha)"
        switch phase {
        case .building: tooltip = String(localized: "\(me) · building v\(buildingVersion) in the background; keep working. Click for the build output.")
        case .ready: tooltip = String(localized: "\(me) · v\(readyVersion) is ready. Click to relaunch onto it; your sessions resume.")
        case .failed: tooltip = String(localized: "\(me) · the update failed; the installed app was not touched. Click for the build log and RETRY.")
        case .idle:
            var parts: [String] = []
            if let a = available { parts.append(String(localized: "v\(a) is on origin")) }
            if installedNewer { parts.append(String(localized: "a newer build is installed in \((Updater.installedApp as NSString).deletingLastPathComponent)")) }
            tooltip = parts.isEmpty ? "\(me) · \(originChecked ?? String(localized: "up to date"))"
                : String(localized: "\(me) · update available: \(parts.joined(separator: String(localized: " and ")))")
        }
    }

    func check() {
        checkInstalled()
        guard !running else { return }
        guard let repo else { originChecked = String(localized: "Updates need the source: clone the claude-boss repo and install from it (see its README)."); refreshTooltip(); return }
        let ref = self.ref, cur = current
        Task.detached {
            if let problem = Updater.repoProblem(repo, ref: ref) {
                await MainActor.run { self.available = nil; self.originChecked = String(localized: "origin check off: \(problem)"); self.refreshTooltip() }
                return
            }
            let f = Updater.git(repo, ["fetch", "--quiet", remoteName(ofRef: ref)])
            guard f.status == 0 else {
                let why = f.out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? "exit \(f.status)"
                await MainActor.run { self.available = nil; self.checkFailures += 1; self.originChecked = String(localized: "update check failed: \(why)"); self.refreshTooltip() }
                return
            }
            let v = Updater.git(repo, ["show", "\(ref):VERSION"])
            let remote = v.out.trimmingCharacters(in: .whitespacesAndNewlines)
            guard v.status == 0, !remote.isEmpty else {
                await MainActor.run { self.available = nil; self.checkFailures += 1; self.originChecked = String(localized: "update check failed: no VERSION on \(ref)"); self.refreshTooltip() }
                return
            }
            let cl = Updater.git(repo, ["show", "\(ref):CHANGELOG.md"]).out
            let section = changelogSection(cl, version: remote) ?? String(localized: "(no changelog section for \(remote))")
            let osha = Updater.git(repo, ["rev-parse", "--short", ref]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            let time = Date().formatted(date: .omitted, time: .shortened)
            await MainActor.run {
                self.originChecked = String(localized: "up to date (checked \(time))")
                self.checkFailures = 0
                if versionNewer(remote, than: cur) {
                    // Alert only: the dot blinks. Pull and build wait for a click on UPDATE.
                    self.available = remote; self.changelog = section; self.target = "v\(remote) · \(osha)"
                } else {
                    self.available = nil
                    if !self.installedNewer { self.target = ""; self.changelog = "" }
                }
                self.refreshTooltip()
            }
        }
    }

    func open() { if !running { log = "" }; sheetOpen = true; check() }

    /// Top bar click: build output while building, confirm while ready, the log and RETRY after a failure, else the sheet.
    func topBarClick() {
        switch phase {
        case .building: sheetOpen = true
        case .ready: if !installing { confirmRelaunch() }
        case .failed: sheetOpen = true   // the failed log, with RETRY
        case .idle: open()
        }
    }

    /// Pull when origin is newer, then build into the staging folder in the background (skipped when that commit
    /// is already staged). The installed app is never touched here: RELAUNCH does that, after a confirm.
    func apply() {
        guard !running, let repo else { return }
        phase = .building; log = ""; buildingVersion = available ?? current; refreshTooltip()
        let ref = self.ref, cur = current
        Task.detached {
            func main(_ f: @escaping @MainActor () -> Void) { DispatchQueue.main.async { MainActor.assumeIsolated { f() } } }  // serial, keeps output in order
            let say: @Sendable (String) -> Void = { s in DispatchQueue.main.async { MainActor.assumeIsolated { self.log += s } } }
            func finish(_ phase: UpdatePhase, _ s: String) {
                main {
                    self.log += s; self.phase = phase
                    Updater.saveLog(self.log)
                    self.checkInstalled()
                }
            }
            if let problem = Updater.repoProblem(repo, ref: ref) { return finish(.failed, "\nSTOPPED: \(problem)\n") }
            // Another build (a team's bundle.sh, a second UPDATE) shares the machine: wait for it instead of failing.
            // ponytail: 5 s poll, max 20 min; a build lock file if waits ever overlap.
            var waited = 0
            while true {
                let busy = Updater.run("/usr/bin/pgrep", ["-fl", Updater.buildPattern], cwd: repo)
                guard busy.status == 0 else { break }
                let what = busy.out.split(separator: "\n").first.map { String($0.prefix(80)) } ?? "?"
                if waited >= 1200 { return finish(.failed, "\nSTOPPED: another build is still running after 20 min (\(what)). Press RETRY to try again.\n") }
                if waited == 0 { say("Waiting for another build to finish (\(what))…\n") }
                try? await Task.sleep(for: .seconds(5)); waited += 5
            }
            say("Checking origin and the installed app…\n")
            _ = Updater.git(repo, ["fetch", "--quiet", remoteName(ofRef: ref)])   // failure is fine: plan from what we know
            let remote = Updater.git(repo, ["show", "\(ref):VERSION"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            let head = Updater.git(repo, ["show", "HEAD:VERSION"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            let installedVersion = Updater.installedStamp()?.version ?? cur
            // Untracked files (results/, scratch output) never block an update: they are not built.
            let st = Updater.git(repo, ["status", "--porcelain", "--untracked-files=no"])
            let plan = planUpdate(
                originNewer: versionNewer(remote, than: cur),
                localNewer: versionNewer(head, than: installedVersion),
                treeClean: st.status == 0 && st.out.isEmpty,
                fastForwardable: Updater.git(repo, ["merge-base", "--is-ancestor", "HEAD", ref]).status == 0)
            say("Running v\(cur), installed v\(installedVersion), local HEAD v\(head), origin v\(remote).\n")
            // A dirty or diverged checkout is never stashed or reset: say why and stop.
            if let note = plan.skipNote {
                let files = st.out.split(separator: "\n").prefix(5).joined(separator: "\n")
                return finish(.failed, "\nSTOPPED: \(note)\n" + (files.isEmpty ? "" : files + "\n") + "Fix that in \(repo) and press UPDATE again.\n")
            }
            if plan.pull {
                say("$ git merge --ff-only \(ref)\n")
                guard Updater.stream("/usr/bin/git", ["-C", repo, "merge", "--ff-only", ref], cwd: repo, into: say) == 0 else {
                    return finish(.failed, "\nSTOPPED: git merge --ff-only failed.\n")
                }
            }
            guard plan.install else { return finish(.idle, "\nAlready on the latest version.\n") }
            let hsha = Updater.git(repo, ["rev-parse", "--short", "HEAD"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            let version = Updater.git(repo, ["show", "HEAD:VERSION"]).out.trimmingCharacters(in: .whitespacesAndNewlines)
            main { self.buildingVersion = version; self.refreshTooltip() }
            if stagedIsHead(Updater.stagedStamp(), head: hsha) {
                return finish(.ready, "\nv\(version) · \(hsha) is already built.\n")
            }
            say("\n$ scripts/install.sh --stage \(Updater.stageDir)\n")
            guard Updater.stream("/bin/sh", ["scripts/install.sh", "--stage", Updater.stageDir], cwd: repo, into: say) == 0 else {
                return finish(.failed, "\nSTOPPED: the build failed. The installed app was not touched.\n")
            }
            finish(.ready, "\nv\(version) is built. RELAUNCH in the top bar switches to it; your sessions resume.\n")
        }
    }

    nonisolated private static func saveLog(_ text: String) {
        try? FileManager.default.createDirectory(atPath: (buildLog as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try? text.write(toFile: buildLog, atomically: true, encoding: .utf8)
    }

    /// RELAUNCH TO vX: Now copies the staged build into place (seconds, no build) and relaunches; Later keeps it ready.
    func confirmRelaunch() {
        let a = NSAlert()
        a.messageText = String(localized: "Relaunch to v\(readyVersion)?")
        a.informativeText = String(localized: "Claude Boss quits and reopens on v\(readyVersion). Your sessions resume after the relaunch.")
        a.addButton(withTitle: String(localized: "Relaunch Now"))
        a.addButton(withTitle: String(localized: "Later"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        guard readyStaged, let repo else { return relaunch() }
        installing = true; log = ""
        Task.detached {
            let say: @Sendable (String) -> Void = { s in DispatchQueue.main.async { MainActor.assumeIsolated { self.log += s } } }
            say("$ scripts/install.sh --staged \(Updater.stageDir)\n")
            let ok = Updater.stream("/bin/sh", ["scripts/install.sh", "--staged", Updater.stageDir], cwd: repo, into: say) == 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.installing = false
                    if ok { self.relaunch(); return }
                    self.log += "\nSTOPPED: installing the staged build failed. The installed app is as it was.\n"
                    self.phase = .failed; Updater.saveLog(self.log); self.refreshTooltip()
                }
            }
        }
    }

    /// Quits this app (normal quit path: state saved, sessions resume) and opens the installed copy.
    func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Wait for this process to exit first (max ~30 s), or `open` would just focus the running instance.
        // A test instance (scratch vault / home) must come back as a test instance: `open` does not inherit our environment.
        let pass = ["CFFIXED_USER_HOME", "BOSS_VAULT", "BOSS_MANAGER_MODEL", "BOSS_BACKGROUND"].compactMap { k in
            ProcessInfo.processInfo.environment[k].map { ["--env", "\(k)=\($0)"] } }.flatMap { $0 }
            + (launchInBackground ? ["-g"] : [])   // -g: `open` must not bring a background test instance forward
        p.arguments = ["-c", "i=0; while kill -0 \"$1\" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done; shift; exec open \"$@\"",
                       "sh", String(ProcessInfo.processInfo.processIdentifier)] + pass + [Updater.installedApp]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
        Log.info("update: relaunch helper started, terminating")
        NSApp.terminate(nil)
        // terminate() can be vetoed by an open sheet / modal state; the helper is waiting, so force the
        // same save-and-end-sessions path and exit.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            Log.error("update: terminate did not quit, forcing exit")
            NSApp.delegate?.applicationWillTerminate?(Notification(name: NSApplication.willTerminateNotification))
            exit(0)
        }
    }

    // MARK: processes

    /// Matches the build processes themselves (sh scripts/bundle.sh, swift-build), not any process whose
    /// command line merely mentions them (a team's prompt does).
    nonisolated private static let buildPattern = #"^([^ ]*/)?(sh|bash|zsh) (\./|[^ ]*/)?scripts/(bundle|install)\.sh|^[^ ]*/swift-build"#

    /// nil when `repo` is a git clone of claude-boss with the ref's remote; else why UPDATE won't touch it.
    nonisolated static func repoProblem(_ repo: String, ref: String) -> String? {
        let remote = remoteName(ofRef: ref)
        let url = git(repo, ["remote", "get-url", remote])
        return updateRepoProblem(repo: repo, hasGitDir: FileManager.default.fileExists(atPath: repo + "/.git"),
                                 remote: remote, remoteURL: url.status == 0 ? url.out : nil)
    }

    /// A user's own core.sshCommand (a 1Password agent, say) wins; GIT_SSH_COMMAND would override it.
    nonisolated private static let ownSSHCommand: Bool = {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", UserDefaults.standard.string(forKey: "BossRepoPath") ?? NSHomeDirectory(), "config", "--get", "core.sshCommand"]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit(); return p.terminationStatus == 0 } catch { return false }
    }()

    nonisolated private static func env() -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["CLAUDE_CONFIG_DIR"] = nil
        e["GIT_TERMINAL_PROMPT"] = "0"
        if !ownSSHCommand { e["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes" }
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        // A test instance installs into its fake home (and skips modules), never /Applications or ~/.claude.
        if e["CFFIXED_USER_HOME"] != nil { e["INSTALL_DIR"] = (installedApp as NSString).deletingLastPathComponent }
        return e
    }

    nonisolated private static func git(_ repo: String, _ args: [String]) -> (status: Int32, out: String) {
        run("/usr/bin/git", ["-C", repo] + args, cwd: repo)
    }

    nonisolated private static func run(_ exe: String, _ args: [String], cwd: String) -> (status: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.environment = env(); p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        // A fetch stuck on the network must not pin the checker forever.
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    nonisolated private static func stream(_ exe: String, _ args: [String], cwd: String, into say: @escaping @Sendable (String) -> Void) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe); p.arguments = args
        p.environment = env(); p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { say("\(error.localizedDescription)\n"); return -1 }
        while true {
            let d = pipe.fileHandleForReading.availableData
            if d.isEmpty { break }
            say(String(decoding: d, as: UTF8.self))
        }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
