import Foundation
import BossCore

/// Which bundle this is (work or Home), read once from Info.plist. The config dir resolves
/// against the real home: sessions run claude with the real $HOME even under CFFIXED_USER_HOME.
/// BOSS_VAULT (a test instance, see AppFiles.make) gives work its own account dir, ~/.claude-boss-test.
/// The switch: make it opt-in by also requiring an env var here, e.g. `&& env["BOSS_TEST_ACCOUNT"] != nil`.
let appEdition = Edition(info: Bundle.main.infoDictionary, home: realHome,
                         isTest: ProcessInfo.processInfo.environment["BOSS_VAULT"] != nil)

/// File locations and one-time setup. Everything app-private lives in
/// Application Support; everything the user should read lives in the workspace.
struct AppFiles {
    let support: URL
    let bin: URL
    let settings: URL
    let state: URL
    let configFile: URL
    /// As loaded (possibly partial): prefills the setup sheet.
    let config: UserConfig
    /// No usable config yet: show the setup sheet before starting anything.
    let needsSetup: Bool
    let paths: BossPaths
    let claudeHome: URL

    static func make() -> AppFiles {
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment
        let home = fm.homeDirectoryForCurrentUser.path
        // The account sessions run on (see Edition.shellAccountLine): usage, IMPORT and SKILLS read it.
        // Real home, not CFFIXED_USER_HOME: sessions run claude with the real $HOME.
        let claudeHome = URL(fileURLWithPath: appEdition.claudeConfigDir ?? realHome + "/.claude").resolvingSymlinksInPath()
        // BOSS_VAULT points the app at a scratch vault without a rebuild: a test instance.
        let testVault = env["BOSS_VAULT"].map { expandPath($0, home: home) }
        let isTest = testVault != nil
        // A test instance gets its own support dir: sharing it would let it resume the real
        // sessions (state.json) and rewrite the real hook settings, curlrc and bin/boss.
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(appEdition.supportDirName(isTest: isTest), isDirectory: true)
        assert(support.lastPathComponent.hasSuffix("-test") == isTest)
        let state = support.appendingPathComponent("state.json")
        let configFile = support.appendingPathComponent("config.json")
        func isDir(_ p: String) -> Bool {
            var d: ObjCBool = false
            return fm.fileExists(atPath: p, isDirectory: &d) && d.boolValue
        }
        let configData = try? Data(contentsOf: configFile)
        let config = decodeConfig(configData)?.normalized(home: home)
        // Unreadable: the setup sheet will overwrite it, so keep the user's file first.
        if configData != nil, config == nil, let bak = backupFile(configFile, tag: "corrupt") {
            Log.error("config.json unreadable, kept as \(bak.path)")
        }
        let needsSetup = config?.problem(isDir: isDir) != nil || config == nil
        // Until setup is done the paths only need to be well-formed: nothing is started.
        let c = needsSetup ? appEdition.defaultConfig(home: home, fullName: NSFullUserName(), isDir: isDir) : config!
        let user = c.name.isEmpty ? "you" : c.name
        var paths = testVault.map { BossPaths(vault: $0, user: user, projectsDir: c.projectsDir, isTest: true) }
            ?? BossPaths(workspace: c.workspace, vault: c.notesRoot, user: user, projectsDir: c.projectsDir)
        paths.edition = appEdition
        if isTest { paths.testID = env["BOSS_TEST_ID"].map { String($0.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }.prefix(24)) } ?? "" }
        if isTest {
            paths.testTag = String((env["BOSS_TEST_TAG"] ?? "").lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(4))
            paths.testPreviewPort = env["BOSS_PREVIEW_PORT"].flatMap { UInt16($0) }.flatMap { $0 >= 1024 ? $0 : nil }
        }
        if isTest { paths.reviewHome = home }  // the scratch home (CFFIXED_USER_HOME), never the real Downloads
        // Starter kit (guides + generic skills): bundled by bundle.sh; a debug build reads the repo's.
        paths.starterDir = [Bundle.main.resourcePath, UserDefaults.standard.string(forKey: "BossRepoPath")]
            .compactMap { $0.map { $0 + "/starter" } }.first { fm.fileExists(atPath: $0 + "/guides") }
        paths.pluginDir = [Bundle.main.resourcePath, UserDefaults.standard.string(forKey: "BossRepoPath")]
            .compactMap { $0.map { $0 + "/plugin/boss" } }.first { fm.fileExists(atPath: $0 + "/.claude-plugin/plugin.json") }
        paths.readme = [Bundle.main.resourcePath, UserDefaults.standard.string(forKey: "BossRepoPath")]
            .compactMap { $0.map { $0 + "/README.md" } }.first { fm.fileExists(atPath: $0) }
        paths.dailyReview = [Bundle.main.resourcePath.map { $0 + "/daily-review.py" },
                             UserDefaults.standard.string(forKey: "BossRepoPath").map { $0 + "/scripts/daily-review.py" }]
            .compactMap { $0 }.first { fm.fileExists(atPath: $0) }
        // Not on a test instance: gcloud there is the real one, and a RUN would rewrite real credentials.
        if !isTest { paths.loginCheck = [Bundle.main.resourcePath.map { $0 + "/login-check.py" },
                            UserDefaults.standard.string(forKey: "BossRepoPath").map { $0 + "/scripts/login-check.py" }]
            .compactMap { $0 }.first { fm.fileExists(atPath: $0) } }
        paths.skillsDir = starterSkillsDir(claudeHome: claudeHome.path, isTest: isTest, supportDir: support.path,
                                           override: env["BOSS_SKILLS_DIR"].map { expandPath($0, home: home) })
        // The module runs on the work account and queues for the real work app only (a test instance must not drain it).
        // BOSS_TEST_MAIL_DIR: a scratch queue for scripts/launch-smoke.sh, honored only in a test instance.
        let mail = !isTest ? mailWatchDir(home: home, edition: appEdition) : appEdition.isHome ? nil
            : getpwuid(getuid()).flatMap { testMailDir(env["BOSS_TEST_MAIL_DIR"].map { expandPath($0, home: home) },
                                                       realHome: String(cString: $0.pointee.pw_dir)) }   // no real home: refuse
        if let mail, fm.fileExists(atPath: mail + "/watch.sh") { paths.emailWatchDir = mail }
        return AppFiles(support: support,
                        bin: support.appendingPathComponent("bin", isDirectory: true),
                        settings: support.appendingPathComponent("session-settings.json"),
                        state: state,
                        configFile: configFile,
                        config: config ?? c,
                        needsSetup: needsSetup,
                        paths: paths,
                        claudeHome: claudeHome)
    }

    /// Writes config.json. The caller validates first and rebuilds AppFiles after.
    func saveConfig(_ c: UserConfig) throws {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try encodeConfig(c).write(to: configFile, options: .atomic)
    }

    /// One curlrc per session (Q34), each holding only that session's token.
    var curlrcDir: URL { support.appendingPathComponent("curlrc") }

    /// The status line's curl reads the token from a 0600 file: on the command line it would be
    /// visible to every user via `ps`. Tokens change every launch, so stale files are useless.
    func writeCurlrc(sessionID: String, token: String) throws -> URL {
        let fm = FileManager.default
        guard !sessionID.isEmpty, !sessionID.contains("/"), sessionID != "..", !token.isEmpty else {
            throw NSError(domain: "boss", code: 2, userInfo: [NSLocalizedDescriptionKey: "bad session id '\(sessionID)'"])
        }
        try fm.createDirectory(at: curlrcDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = curlrcDir.appendingPathComponent(sessionID)
        try? fm.removeItem(at: url)
        let body = "header = \"X-Boss-Token: \(token)\"\nheader = \"X-Boss-Session: \(sessionID)\"\n"
        guard fm.createFile(atPath: url.path, contents: Data(body.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw NSError(domain: "boss", code: 2, userInfo: [NSLocalizedDescriptionKey: "cannot write curlrc"])
        }
        return url
    }

    /// Writes the per-launch settings and helper scripts. The port changes every launch, so
    /// these are rewritten every time; last launch's per-session curlrc files are dropped.
    func install(port: UInt16) throws {
        precondition(port > 0)
        let fm = FileManager.default
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        try? fm.removeItem(at: curlrcDir)
        try? fm.removeItem(at: support.appendingPathComponent("statusline.curlrc"))   // pre-Q34 shared file
        let statusLine = bin.appendingPathComponent("boss-statusline")
        // Claude Code runs this through a shell and "Application Support" has a space: quote it.
        precondition(!statusLine.path.contains("'"))
        try writeSessionSettings(port: port)
        let exe = Bundle.main.executablePath ?? CommandLine.arguments[0]
        try writeScript(bin.appendingPathComponent("boss"), "#!/bin/sh\nexec \"\(exe)\" cli \"$@\"\n")
        // Posts the status JSON to the app, then hands it to the user's own status line
        // so their terminal footer looks the same as everywhere else.
        try writeScript(statusLine, """
        #!/bin/sh
        input=$(cat)
        printf '%s' "$input" | curl -s -m 1 -K "$BOSS_CURLRC" --data-binary @- \
          "http://127.0.0.1:$BOSS_PORT/status" >/dev/null 2>&1
        \(ownStatusLineShell(settingsJSON: fm.contents(atPath: claudeHome.path + "/settings.json"), claudeHome: claudeHome.path))
        """)
        assert(fm.isExecutableFile(atPath: statusLine.path))
    }

    /// The --settings file every session loads (hooks, statusline, hidden skills). SETTINGS > SAVE rewrites it.
    func writeSessionSettings(port: UInt16) throws {
        let statusLine = bin.appendingPathComponent("boss-statusline")
        try sessionSettingsJSON(port: port, statusLineCommand: "'\(statusLine.path)'",
                                claudeMdExcludes: appEdition.claudeMdExcludes,
                                deny: paths.isTest ? testSessionDeny : [],
                                skillsOff: bossSkillsOff(skillsDir: claudeHome.path + "/skills",
                                                         pluginSkills: paths.pluginDir.map(pluginSkills) ?? [],
                                                         hidden: config.hiddenSkills),
                                additionalDirectories: [paths.root]).write(to: settings, options: .atomic)  // live sessions may re-read it
    }

    private func writeScript(_ url: URL, _ body: String) throws {
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// Creates the workspace and starter files only when missing: never overwrite
    /// what the user or the manager wrote. `personalRules` (from setup) go into a new Rules.md.
    /// `starter`: the setup sheet's starter-kit checkbox (first run only).
    func seedVault(personalRules: String = "", starter: Bool = false) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: paths.logs, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: paths.tasks) {
            let lines = starter ? starterTaskLines(workspace: paths.root, isHome: paths.edition.isHome) : []
            try starterTasks(name: paths.user, starter: lines).write(toFile: paths.tasks, atomically: true, encoding: .utf8)
        }
        if !fm.fileExists(atPath: paths.rules) {
            try starterRules(name: paths.user, personal: personalRules).write(toFile: paths.rules, atomically: true, encoding: .utf8)
        }
        assert(fm.fileExists(atPath: paths.tasks) && fm.fileExists(atPath: paths.rules))
    }
}

extension AppFiles {
    var stateFile: StateFile { StateFile(url: state) }
    /// Safe mode: present while a launch has not got going yet.
    var launchMarker: LaunchMarker { LaunchMarker(url: support.appendingPathComponent("launching")) }

    /// The saved state, plus a notice when state.json was not read as is (see StateFile.load).
    func load() -> (state: SavedState, notice: String?) {
        let r = stateFile.load()
        if let n = r.notice { Log.error(n) }
        return r
    }

    func save(_ s: SavedState) throws { try stateFile.save(s) }
}
