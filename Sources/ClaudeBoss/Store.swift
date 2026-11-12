import AppKit
import Foundation
import Observation
import BossCore

struct RateWindow { var used: Double; var resetsAt: Date? }

/// The whole app's state. Main-actor only: hook events, timers and UI all meet here.
@MainActor @Observable
final class Store {
    // Font size depends on the role and on focus, so every change of these re-applies it.
    var manager: Session? { didSet { applyFonts() } }
    var teams: [Session] = [] { didSet { applyFonts() } }
    var tasks = TaskParse()
    var filter: TaskFilter = .all
    /// Unchecked "For Peter to review" items per team, from the team logs (Store+Review).
    var unreviewed: [String: ReviewCount] = [:]
    var usage = UsageLedger(dayStart: Calendar.current.startOfDay(for: Date()))
    /// Leaderboard breakdown tab, remembered per user.
    var usageGroup = UserDefaults.standard.string(forKey: "usageGroup").flatMap(UsageGroup.init) ?? .team {
        didSet { UserDefaults.standard.set(usageGroup.rawValue, forKey: "usageGroup") }
    }
    var fiveHour: RateWindow?
    var weekly: RateWindow?
    /// Closed days' usage and observed limit resets (Store+History), for the TREND tab.
    var history = UsageHistory()
    @ObservationIgnored var historyScanning = false
    /// Never save before the file was read: an empty history would overwrite past days.
    @ObservationIgnored var historyLoaded = false
    /// TREND tab: 30 / 90 days of daily bars, or 7 days hourly (0). Filters: nil = all.
    var trendDays = UserDefaults.standard.object(forKey: "trendDays") as? Int ?? 30 {
        didSet { UserDefaults.standard.set(trendDays, forKey: "trendDays") }
    }
    var trendTeam: String?
    var trendProject: String?
    var trendModel: String?
    var afk = false
    /// AWAKE button (Store+Awake): the mode, and whether the assertions are held right now.
    var awake = AwakeSetting()
    var awakeHeld = false
    @ObservationIgnored let keepAwake = KeepAwake()
    /// REMOTE: Remote Control on the manager. Applied by relaunching it (see toggleRemote).
    var remote = false
    /// REMOTE was pressed while the manager was mid-turn: relaunch once it is quiet.
    var remotePending = false
    /// RELOAD in progress: sessions still waiting to be quiet enough to type into.
    var reload: ReloadRun?
    /// GCLOUD AUTH: gcloud's path (nil = not installed, button hidden), what is running,
    /// and whether the user / application-default credentials are valid (nil = unchecked).
    var gcloudPath: String?
    var gcloudBusy: String?
    var gcloudOK: Bool?
    /// MAIL: email-watch job status; nil = not installed, indicator hidden.
    var mailWatch: MailStatus?
    var focused: Session? { didSet { applyFonts() } }
    /// Terminal text size N (Cmd+= / Cmd+- / Cmd+0). Stored values are untrusted, so sanitized.
    /// Manager column width, dragged via the divider handle. Clamped at use, so stored junk is safe.
    var managerWidth = UserDefaults.standard.double(forKey: "managerWidth") {
        didSet { UserDefaults.standard.set(managerWidth, forKey: "managerWidth") }
    }
    var fontSize = TerminalFontSize.sanitize(UserDefaults.standard.integer(forKey: Theme.terminalFontSizeKey))
    /// Title-bar messages: dismissable, history behind a counter.
    var notices = Notices()
    var noticesOpen = false
    /// Existing call sites set this: a text posts an error. nil does nothing (it cannot tell
    /// which message recovered); use `notices.clear(prefix:)` for that.
    var error: String? {
        get { notices.current?.text }
        set { if let newValue { notices.post(newValue, now: Date()) } }
    }
    /// AFK state still to type into each session, sent only while it is quiet.
    @ObservationIgnored var afkDelivery = AfkDelivery()
    /// What `boss state` prints; synced from afk/remote/dayClosed by `stateNow()`.
    @ObservationIgnored var toggles = BossState()
    var restartPending = false

    /// Rebuilt when setup or SETTINGS saves a new config.
    var files = AppFiles.make()
    /// The setup / SETTINGS sheet is open on this draft.
    var setupDraft: SetupDraft?
    /// Last preflight result (Store+Preflight); nil until the first check finishes.
    var preflight: Preflight?
    var preflightRunning = false
    /// The CHECKS sheet.
    var checksOpen = false
    /// Sessions already warned about missing hook events (Q14).
    @ObservationIgnored var hookWarned = Set<String>()
    /// Sessions already relaunched once after refusing auto mode (Q2).
    @ObservationIgnored var autoRetried = Set<String>()
    /// START ANYWAY: the user overrode a blocking check (it can be wrong); START works again.
    var checksOverridden = false
    /// `boss ask-run` requests waiting for Peter's click; the first one is on screen.
    var runQueue: [PendingRun] = []
    /// `boss ask` questions waiting for Peter (Q&A tab, QUESTIONS); kept in state.json.
    var asks: [OpenQuestion] = [] { didSet { if asks.isEmpty { qaPick = nil } } }   // none open: back to ANSWERS
    @ObservationIgnored var nextAsk = 1
    /// Q&A pins made from the manager's held AskUserQuestion: pin id → that request and question.
    @ObservationIgnored var heldAsks: [String: (request: UUID, question: String)] = [:]
    /// `boss answer` answers in the Q&A tab, newest first.
    var answers: [SavedAnswer] = []
    @ObservationIgnored var nextAnswer = 1
    /// Bottom of the manager column: the task list or the Q&A tab.
    var showQA = false
    /// Q&A sub-tab Peter clicked; nil = QUESTIONS while any are open, else ANSWERS.
    var qaPick: Bool?
    var qaAnswersTab: Bool { qaPick ?? asks.isEmpty }
    /// Answer cards folded to their question line.
    var foldedAnswers: Set<String> = []
    /// Read-only rules / skills / MCP viewers (observable on its own).
    @ObservationIgnored let catalog = Catalog()
    /// UPDATE button state (checks origin for a newer VERSION).
    @ObservationIgnored let updater = Updater()
    /// Derives each session's own hook token (Q34). The `boss` API needs no extra secret: the
    /// server checks the caller sits under the manager's process tree (Q16).
    @ObservationIgnored let hookKey = Store.makeToken()
    /// Today's cost per session id, including closed sessions.
    var costs: [String: Double] = [:]
    var dayClosedShown = false
    @ObservationIgnored var port: UInt16 = 0
    @ObservationIgnored var server: BossServer?
    @ObservationIgnored var preview: PreviewServer?
    @ObservationIgnored private var serverRestart = ServerRestart()
    @ObservationIgnored private var scanner: UsageScanner
    @ObservationIgnored private var tasksModified: Date?
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var currentDay = Store.dayKey()
    @ObservationIgnored private var timers: [Timer] = []
    @ObservationIgnored private var vaultWatch: FileWatch?
    @ObservationIgnored var dayClosed = false
    @ObservationIgnored var finishSentAt: Date?
    /// Q31: which teams have stopped since FINISH (leaderboard line). Shown only while
    /// `sentAt == finishSentAt`, so a new day's manager hides it.
    var finishProgress: FinishProgress?
    @ObservationIgnored var todaySpecs: [LaunchSpec] = []
    /// state.json keys a newer app wrote: saved back unchanged.
    @ObservationIgnored var savedExtra: [String: JSONValue] = [:]
    /// state.json has been read this launch; until then persist() must not overwrite it.
    /// Observed: the CHECKS sheet offers START ANYWAY until the day has started.
    private(set) var restored = false
    /// Option held while the app opened: safe mode (read at init, before the key is let go).
    @ObservationIgnored let launchOption = NSEvent.modifierFlags.contains(.option)
    /// Personal standing rules typed in first-run setup, for the new Rules.md.
    @ObservationIgnored var setupRules = ""
    @ObservationIgnored var setupStarter = false

    init() {
        // claudeHome never depends on the config, so a fresh AppFiles gives the same one.
        scanner = UsageScanner(claudeHome: AppFiles.make().claudeHome)
        ThemeStore.shared.onChange = { [weak self] in self?.applyTheme(); self?.applyFonts() }
        catalog.sendToManager = { [weak self] text in self?.typeToManager(text) ?? false }
        catalog.managerBusy = { [weak self] in self?.manager?.isBusy ?? false }
        catalog.answerAsk = { [weak self] q, text in self?.answerAsk(q, text) ?? false }
        catalog.taskAnswered = { [weak self] t in self?.dropAsks(task: t) }
        catalog.sendReviewComment = { [weak self] team, path, text in self?.deliverReviewComment(team: team, path: path, text: text) }
        catalog.commentsFile = files.state.deletingLastPathComponent().appendingPathComponent("review-comments.json")
    }

    private static func makeToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        precondition(status == errSecSuccess, "no secure randomness")
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Boot

    func boot() {
        // onAppear can fire more than once (window reopen); boot exactly once.
        guard server == nil else { return }
        applyTheme()   // the restored palette's appearance (dark/light native controls)
        // First run: the setup sheet calls boot() again once a config is saved.
        guard !files.needsSetup else { setupDraft = SetupDraft(files.config); return }
        do {
            try files.seedVault(personalRules: setupRules, starter: setupStarter)
            try startServer(port: 0)
            startPreview()
            updater.start()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Q224: one stable, self-reloading browser tab per design (see Preview.swift).
    private func startPreview() {
        let root = (files.paths.reviewHome as NSString).expandingTildeInPath + "/Downloads/" + reviewDirName
        try? FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        preview = PreviewServer(root: root, port: previewPort(isTest: files.paths.isTest))
        preview?.start()
    }

    /// port 0 = any free port (first boot); a restart rebinds the one sessions already use.
    private func startServer(port: UInt16) throws {
        let server = try BossServer(key: hookKey, port: port) {
            [weak self] req, caller, reply in
            MainActor.assumeIsolated { self?.handle(req, caller, reply) }
        }
        self.server = server
        // A restarted listener keeps serving the running manager.
        if let m = manager, m.isAlive { server.setManagerRoot(m.terminal.process.shellPid) }
        server.start { [weak self, weak server] port in
            DispatchQueue.main.async {
                // A late report from a listener that was already replaced is not news.
                guard let self, let server, self.server === server else { return }
                self.serverReady(port)
            }
        }
    }

    /// Q11: a listener that fails after boot (sleep/wake, network stack) is rebound on the
    /// same port with backoff; otherwise every tile freezes and permissions fall back to the terminal.
    private func serverFailed(_ why: Error) {
        guard port > 0 else {   // first boot
            error = "Local server failed to start: \(why.localizedDescription). Quit and reopen the app"; return
        }
        Log.error("local server failed after boot: \(why.localizedDescription)")
        server?.cancel()
        guard let delay = serverRestart.failed() else {
            error = "Local server stopped: tiles no longer update and permissions fall back to the terminal. Quit and reopen \(appEdition.appName)."
            return
        }
        notices.post("Local server failed; restarting in \(Int(delay))s", level: .warning, now: Date())
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                do { try self.startServer(port: self.port) } catch { self.serverFailed(error) }
            }
        }
    }

    private func serverReady(_ result: Result<UInt16, Error>) {
        let port: UInt16
        switch result {
        case .success(let p): port = p
        case .failure(let e): serverFailed(e); return
        }
        if self.port > 0 {   // a restart: sessions, settings and timers are already in place
            assert(port == self.port)
            serverRestart.recovered()
            notices.clear(prefix: "Local server")
            notices.post("Local server restarted", level: .info, now: Date())
            return
        }
        self.port = port
        do { try files.install(port: port) } catch {
            self.error = String(localized: "Setup failed: \(error.localizedDescription)")
            return
        }
        preflightThenStart()   // restoreOrStartDay once claude is found and logged in
        startTimers()
    }

    /// After FINISH: fresh day. Crash or quit mid-day: resume every tile where it was.
    /// A new calendar day without FINISH: resume the teams (keep their progress) but start
    /// a fresh manager whose START DAY routine picks them up via `boss list`.
    func restoreOrStartDay() {
        let (saved, notice) = files.load()
        restored = true
        if let notice { notices.post(notice, now: Date()) }
        savedExtra = saved.extra
        // An app killed without its quit path (SIGKILL, crash) leaves its claude running, and the
        // resume below would fail with "session ID in use". Only this instance's saved ids match.
        let ids = Set((saved.teams + [saved.manager].compactMap { $0 }).map(\.sessionID))
        for pid in ProcessTree.reapOrphans(sessionIDs: ids, settingsPath: files.settings.path) { Log.info("reaped orphan session process \(pid)") }
        // Safe mode: Option held at launch, BOSS_SAFE_MODE=1, or (asked) the last launch never got going.
        let forced = launchOption || ProcessInfo.processInfo.environment["BOSS_SAFE_MODE"] == "1"
        let choice = safeModeChoice(forced: forced, previousUnfinished: files.launchMarker.begin(),
                                    hasSessions: saved.hasSessionsToResume)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [files] in files.launchMarker.finish() }
        let safe = choice == .safe || (choice == .ask && askSafeMode(saved))
        // Open questions outlive days and FINISH: only an answer or `boss ask --done` clears them.
        asks = saved.asks
        nextAsk = max(saved.nextAsk, (asks.compactMap { Int($0.id) }.max() ?? 0) + 1)
        answers = saved.answers
        showQA = !asks.isEmpty   // open questions waiting: show them first
        nextAnswer = max(saved.nextAnswer, (answers.compactMap { Int($0.id) }.max() ?? 0) + 1)
        afk = saved.afk
        remote = saved.remote
        // Applied by the 2s tick, never here: checkAwake can persist(), and mid-restore that would
        // save state.json without the sessions (and before the safe-mode backup copies it).
        awake = saved.awake
        toggles.afk = saved.afk; toggles.remote = saved.remote; toggles.dayClosed = saved.dayClosed
        toggles.afkSince = saved.afkSince; toggles.remoteSince = saved.remoteSince
        toggles.dayClosedSince = saved.dayClosedSince
        let sameDay = saved.todayDate == Store.dayKey()
        if sameDay { todaySpecs = saved.today; costs = saved.costs }
        repoRoots = RepoRoots(saved.repoRoots)
        if safe {
            // The next save drops the sessions from state.json: keep them where IMPORT can't lose them.
            let bak = backupFile(files.state, tag: "safe-mode")
            notices.post(String(localized: "Safe mode: started without resuming \(saved.teams.count) team(s) and the manager. ")
                         + (bak.map { String(localized: "Their state is kept in \($0.lastPathComponent). ") } ?? "")
                         + String(localized: "Press START for a fresh manager; IMPORT brings a team back"), level: .warning, now: Date())
            persist()
            return
        }
        guard !saved.dayClosed else { startManager(fresh: true); return }
        for spec in saved.teams.prefix(maxTeams) {
            let s = makeSession(spec)
            s.costBase = sameDay ? saved.costs[spec.sessionID] ?? 0 : 0
            s.question = saved.questions[spec.sessionID]
            teams.append(s)
            launch(s, resume: true, prompt: nil)
        }
        // A saved manager under another name belongs to another instance: never resume it.
        guard sameDay, let mgr = saved.manager, mgr.name == files.paths.managerName else {
            startManager(fresh: true); return
        }
        manager = makeSession(mgr)
        manager!.costBase = saved.costs[mgr.sessionID] ?? 0
        launch(manager!, resume: true, prompt: nil)
        assert(manager != nil)
    }

    /// The last launch did not get going: ask before resuming what may have crashed it.
    private func askSafeMode(_ saved: SavedState) -> Bool {
        let a = NSAlert()
        a.messageText = String(localized: "\(appEdition.appName) did not finish starting last time")
        a.informativeText = saved.manager == nil
            ? String(localized: "It can resume the \(saved.teams.count) saved team(s) as usual, or start without resuming them (safe mode). Their state is kept either way.")
            : String(localized: "It can resume the \(saved.teams.count) saved team(s) and the manager as usual, or start without resuming them (safe mode). Their state is kept either way.")
        a.addButton(withTitle: String(localized: "Resume"))
        a.addButton(withTitle: String(localized: "Start Without Resuming"))
        return a.runModal() == .alertSecondButtonReturn
    }

    private func startTimers() {
        reloadTasks()
        watchVault()
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkRestart(); self?.checkRemote(); self?.checkReload(); self?.checkAfk(); self?.checkGcloud(); self?.checkMailWatch(); self?.checkStuck(); self?.checkHooksReach(); self?.checkMidnight(); self?.expireApproveAll(); self?.checkAwake(); self?.dropHeldAsks()
            }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scanUsage()
                // "SENT TO MGR…" falls back to RESUME after the window even if the manager never answered.
                if var g = self?.catalog.sends, g.prune(.now) { self?.catalog.sends = g }
            }
        })
        // Fallback: iCloud does not always fire file events, and a vault moved in SETTINGS
        // needs a new watch. Also retries a Tasks.md read that failed (tasksModified = nil).
        timers.append(Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchVault(); self?.reloadTasks(); self?.scanReviews() }
        })
        scanUsage()
        scanReviews()
        loadHistory()
    }

    /// N5: Tasks.md and Logs/ are watched (FSEvents) instead of polled every 2 s / 5 s.
    private func watchVault() {
        let root = files.paths.root
        guard vaultWatch?.root != root else { return }
        vaultWatch = FileWatch(root: root) { [weak self] changed in
            MainActor.assumeIsolated {
                guard let self else { return }
                let c = vaultChange(changed)
                if c.tasks { self.reloadTasks() }
                // Review counts depend on the task list as well as the logs.
                if c.tasks || c.logs { self.scanReviews() }
            }
        }
        if vaultWatch == nil { Log.error("cannot watch \(root); falling back to the slow poll") }
    }

    // MARK: Sessions

    func makeSession(_ spec: LaunchSpec) -> Session {
        let s = Session(spec: spec)
        s.onExit = { [weak self] dead in
            self?.persist()
            if self?.autoModeRefused(dead) == true { return }
            if dead.isManager { self?.managerExited(dead) }
        }
        s.onAnswered = { [weak self] who, text in
            if !who.isManager { self?.closeAsks(team: who.spec.name, answer: text) }
        }
        assert(s.spec.sessionID == spec.sessionID)
        return s
    }

    func launch(_ s: Session, resume requested: Bool, prompt: String?) {
        precondition(port > 0, "server must be up before launching sessions")
        if prompt != nil { s.spec.prompt = prompt }
        // Nothing to resume if it never got past startup (e.g. quit at the trust prompt).
        let resume = requested && hasTranscript(s.spec)
        let prompt = requested && !resume ? s.spec.prompt : prompt
        var paths = files.paths
        paths.autoMode = permissionMode == .auto
        let system = s.isManager ? managerPrompt(paths)
                                 : teamPrompt(name: s.spec.name, task: s.spec.task, paths)
        let args = claudeArgs(s.spec, resume: resume, settingsPath: files.settings.path,
                              systemPrompt: system, vaultDir: files.paths.root, initialPrompt: prompt,
                              remoteControl: remote && s.isManager, remoteName: appEdition.remoteSessionName,
                              permissionMode: permissionMode)
        let env: [String]
        do { env = try sessionEnv(s.spec) } catch {
            notices.post(String(localized: "Could not start \(s.spec.name): \(error.localizedDescription)"), level: .warning, now: Date())
            return
        }
        s.launch(args: args, env: env, resumed: prompt == nil)   // no prompt = no hook will fire: idle, not "stuck"
        // Only processes under this one may call the `boss` API (Q16); a relaunch moves it.
        if s.isManager { server?.setManagerRoot(s.terminal.process.shellPid) }
        if !todaySpecs.contains(where: { $0.sessionID == s.spec.sessionID }) { todaySpecs.append(s.spec) }
        persist()
    }

    /// The user's environment minus anything that would make claude think it is
    /// nested inside another Claude Code session, plus our own variables.
    private func sessionEnv(_ spec: LaunchSpec) throws -> [String] {
        var env = ProcessInfo.processInfo.environment.filter { key, _ in
            // CLAUDE_CONFIG_DIR selects the account: never inherited, set below by the edition.
            key != "CLAUDECODE" && key != "CLAUDE_CONFIG_DIR"
                && !key.hasPrefix("CLAUDE_CODE_") && !key.hasPrefix("BOSS_")
        }
        appEdition.apply(to: &env)
        // Q34: a token that speaks only for this session, for hooks, the status line and `boss`.
        let token = BossCore.sessionToken(for: spec.sessionID, key: hookKey)
        env["BOSS_TOKEN"] = token
        env["BOSS_SESSION"] = spec.sessionID
        env["BOSS_CURLRC"] = try files.writeCurlrc(sessionID: spec.sessionID, token: token).path
        env["BOSS_PORT"] = String(port)
        env["BOSS_BIN"] = files.bin.path
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        assert(env["BOSS_TOKEN"]?.isEmpty == false)
        return env.map { "\($0.key)=\($0.value)" }
    }

    func startManager(fresh: Bool) {
        if let m = manager, m.isAlive { m.terminate() }
        // The manager lives in the projects folder: that folder's memory knows every project.
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dir = FileManager.default.fileExists(atPath: files.paths.projectsDir) ? files.paths.projectsDir : home
        let spec = LaunchSpec(name: files.paths.managerName, dir: dir, sessionID: UUID().uuidString.lowercased(),
                              task: "General manager",
                              model: managerModel(), role: .manager)
        manager = makeSession(spec)
        dayClosed = false
        dayClosedShown = false
        finishSentAt = nil   // a new day's DAY CLOSED needs a new FINISH (closesDay)
        launch(manager!, resume: false, prompt: fresh ? startDayMessage : nil)
        // No AFK message for a new manager: it runs `boss state` before asking the user.
    }

    /// Crossing midnight with the app open: today's SPEND and session list start over.
    /// (No automatic fresh day at midnight: Peter presses START in the morning.)
    private func checkMidnight() {
        let today = Store.dayKey()
        guard today != currentDay else { return }
        currentDay = today
        costs = [:]
        let live = ([manager] + teams).compactMap { $0 }.filter(\.isAlive)
        todaySpecs = live.map(\.spec)
        // Status-line cost is per process lifetime; offset it so today starts at zero.
        for s in live { s.costBase = -s.costNow }
        persist()
        updateHistory()   // yesterday is closed now
        assert(costs.isEmpty)
    }

    /// Flags sessions that never produced a hook 25s after a fresh start.
    private func hasTranscript(_ spec: LaunchSpec) -> Bool {
        // claudeHome is exactly where sessions write (the edition's account dir, real path).
        // Missing the transcript means a relaunch with --session-id on an id claude already
        // has: "Session ID is already in use".
        FileManager.default.fileExists(atPath: "\(files.claudeHome.path)/projects/\(transcriptDirName(for: spec.dir))/\(spec.sessionID).jsonl")
    }

    /// Claude Code's first-use "trust this folder?" prompt. With auto-trust (opt-in in setup)
    /// the app answers yes; spawns are already restricted away from forbidden folders.
    /// Without it the tile turns red until the user answers in its terminal.
    private func handleTrust(_ s: Session) {
        guard Date().timeIntervalSince(s.startedAt) > 2 else { return }
        switch trustStep(autoTrust: files.config.autoTrust, onScreen: isTrustPrompt(s.screenText()), awaiting: s.awaitingTrust) {
        case .none: return
        case .askUser:
            Log.info("trust prompt in \(s.spec.dir): waiting for the user")
            s.awaitingTrust = true
            s.state = .needsYou("Trust this folder? Answer in its terminal (SETTINGS can auto-trust)")
        case .answered:
            Log.info("trust prompt answered in \(s.spec.dir)")
            s.awaitingTrust = false
            s.state = .starting
            s.startedAt = Date()
            resendBriefIfDropped(s)
        case .answer:
            Log.info("auto-trusting \(s.spec.dir)")
            s.write("\u{1b}[B")   // arrow down to "Yes, I trust this folder"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { s.write("\r") }
            s.startedAt = Date()   // restart the stuck clock so it is not flagged meanwhile
            resendBriefIfDropped(s)
        }
    }

    /// If Claude Code dropped the launch prompt while the trust dialog was up, no prompt hook
    /// will come: type the brief ourselves. A hook arriving first means it was kept.
    private func resendBriefIfDropped(_ s: Session) {
        guard let brief = s.spec.prompt else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak s] in
            guard let s, !s.sawHook, s.isAlive else { return }
            Log.info("re-sending brief to \(s.spec.name) after trust prompt")
            s.write(brief)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { s.write("\r") }
        }
    }

    private func checkStuck() {
        for s in [manager] + teams {
            guard let s, !s.sawHook else { continue }
            if s.state == .starting || s.awaitingTrust { handleTrust(s) }
            guard s.state == .starting else { continue }
            guard Date().timeIntervalSince(s.startedAt) > 25 else { continue }
            s.state = .needsYou("Stuck at startup — check its terminal (folder trust or login prompt?)")
        }
    }

    func session(id: String) -> Session? {
        if manager?.spec.sessionID == id { return manager }
        return teams.first { $0.spec.sessionID == id }
    }

    /// Live sessions win over exited tiles with the same name.
    func session(named name: String) -> Session? {
        let all = ([manager] + teams).compactMap { $0 }.filter { $0.spec.name == name }
        return all.first(where: \.isAlive) ?? all.first
    }

    /// The toggles as `boss state` and state.json report them, since-times stamped on change.
    func stateNow() -> BossState {
        toggles.update(afk: afk, remote: remote, dayClosed: dayClosed, now: Date())
        return toggles
    }

    func persist() {
        // Before the file was read (setup sheet, server failed to start) a save would erase it.
        guard restored else { return }
        var s = SavedState()
        s.extra = savedExtra
        s.manager = manager?.spec
        s.teams = teams.filter(\.isAlive).map(\.spec)
        let t = stateNow()
        s.afk = t.afk; s.remote = t.remote; s.dayClosed = t.dayClosed
        s.afkSince = t.afkSince; s.remoteSince = t.remoteSince; s.dayClosedSince = t.dayClosedSince
        s.today = todaySpecs
        s.todayDate = Store.dayKey()
        s.costs = costs
        s.asks = asks
        s.nextAsk = nextAsk
        s.awake = awake
        s.answers = answers
        s.nextAnswer = nextAnswer
        // Resolved while the worktrees still exist, so removing one later keeps its repo.
        for spec in todaySpecs { _ = repoRoots.root(spec.dir) }
        s.repoRoots = repoRoots.known
        for t in teams where t.isAlive {
            if let q = t.question { s.questions[t.spec.sessionID] = q }
        }
        do {
            try files.save(s)
            notices.clear(prefix: "State not saved")
        } catch {
            Log.error("could not save state: \(error)")
            notices.post("State not saved: \(error.localizedDescription) Sessions will not resume after a quit until this is fixed", now: Date())
        }
    }

    // MARK: Tasks and usage

    func reloadTasks() {
        let path = files.paths.tasks
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let modified = attrs?[.modificationDate] as? Date
        guard modified != tasksModified else { return }   // cheap mtime check; file is tiny anyway
        tasksModified = modified
        do {
            let old = tasks.items
            tasks = parseTasks(try String(contentsOfFile: path, encoding: .utf8))
            closeAsks(tasksLeftWaiting: tasksLeftWaiting(old: old, new: tasks.items))
            notices.clear(prefix: "Cannot read Tasks.md")   // recovered (iCloud sync)
        } catch {
            tasksModified = nil   // retry next tick
            self.error = "Cannot read Tasks.md: \(error.localizedDescription)"
        }
    }

    static func dayKey(_ d: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    private func scanUsage() {
        // One scan at a time: after midnight a rescan of every transcript can take a while.
        guard !scanning else { return }
        scanning = true
        // Includes closed teams; the scanner's day filter ignores yesterday's lines.
        let live = ([manager] + teams).compactMap { $0?.spec }
        let specs = todaySpecs + live.filter { l in !todaySpecs.contains { $0.sessionID == l.sessionID } }
        Task { [scanner] in
            let ledger = await scanner.scan(specs)
            let failure = await scanner.lastError
            await MainActor.run {
                self.usage = ledger; self.scanning = false
                if let failure { self.notices.post("Usage read failed: \(failure)", level: .warning, now: Date()) }
                else { self.notices.clear(prefix: "Usage read failed") }
            }
        }
    }

    var totalCost: Double { costs.values.reduce(0, +) }

    /// Today's cost per name (a team may have had several sessions).
    var costByName: [String: Double] {
        var out: [String: Double] = [:]
        for spec in todaySpecs { out[spec.name, default: 0] += costs[spec.sessionID] ?? 0 }
        return out
    }

    /// Session dir -> main worktree for the PROJECT tab. Not observed: a cache.
    @ObservationIgnored var repoRoots = RepoRoots()

    /// Today's cost per session dir, matching `UsageLedger.byDir`.
    var costByDir: [String: Double] {
        var out: [String: Double] = [:]
        for spec in todaySpecs { out[spec.dir, default: 0] += costs[spec.sessionID] ?? 0 }
        return out
    }
}
