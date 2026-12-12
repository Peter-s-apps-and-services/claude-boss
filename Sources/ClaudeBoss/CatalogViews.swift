import AppKit
import SwiftUI
import BossCore

/// The sheets opened from the manager column: two vault-file editors and four
/// read-only viewers (LOG opens from a task row, not the rules row).
enum Viewer: String, Identifiable {
    case editRules = "EDIT RULES", editTasks = "TASKS.MD"
    case rules = "RULES", skills = "SKILLS", mcps = "MCPS"
    case taskLog = "LOG"
    case changelog = "CHANGELOG"
    case answer = "ANSWER"
    case review = "REVIEW"
    case reviewDoc = "DOCUMENT"
    /// One NEEDS YOU card in a popup (NeedCardSheet, routed in Views.swift: it needs the Store).
    case needCard = "CARD"
    var id: String { rawValue }
    var isEditor: Bool { self == .editRules || self == .editTasks }
}

/// Loads what each sheet shows. Everything is read fresh on open, never cached:
/// the point is to see what is in effect right now. Only `save()` writes, and only
/// to the vault file the editor sheet opened.
@MainActor @Observable
final class Catalog {
    var open: Viewer? {
        didSet { if open != oldValue { onSheetOpen() } }
    }
    /// The NEEDS YOU card the card popup shows (its id; the card is read live from the Store).
    var needCardID: String?
    var rules: [(title: String, path: String, text: String?)] = []
    /// Each listed skill and what it does in a Boss session, on ones first.
    var skills: [(skill: SkillInfo, mode: SkillMode)] = []
    /// SKILLS filter: nil all, true on, false off.
    var skillFilter: Bool?
    var mcps: [McpServer] = []
    var mcpNote = ""
    var changelog = ""
    var mcpLoading = false
    var log: TaskLog = .noTeam
    var logNotes: [SessionNote] = []
    var logTask = ""
    /// The task behind the open LOG sheet, so a [?] one can offer RESUME / ANSWER.
    var logItem: TaskItem?
    /// The [?] task behind the open ANSWER sheet, its question and the draft answer.
    var answerItem: TaskItem?
    var question: Question?
    /// The `boss ask` question behind the open ANSWER sheet (nil: a [?] task's own ANSWER).
    var askItem: OpenQuestion?
    @ObservationIgnored var answerAsk: (OpenQuestion, String) -> Bool = { _, _ in false }
    @ObservationIgnored var taskAnswered: (TaskItem) -> Void = { _ in }
    var answerText = ""
    /// Option card under the mouse in the ANSWER sheet (no @State without Xcode macros).
    var hoverOption: String?
    /// The task behind the open REVIEW sheet, its log and the items listed there (ReviewSheet.swift).
    var reviewItem: TaskItem?
    var reviewPath = ""
    var reviewItems: [ReviewItem] = []
    var reviewError = ""
    var reviewHiddenOpen = false
    /// Waiting rows ticked for SKIP, by log line; cleared on every reload (lines may have moved).
    var reviewSelected: Set<Int> = []
    /// The Markdown / text review item open in its own sheet, and its (capped) text; nil text: unreadable.
    var reviewDoc: ReviewItem?
    var reviewDocText: String?
    /// Task detail (LOG on a task with no team log): its linked pinned questions and Goals.md goal.
    var logAsks: [OpenQuestion] = []
    var logGoal: String?
    @ObservationIgnored var linkedAsks: (TaskItem) -> [OpenQuestion] = { _ in [] }
    @ObservationIgnored var teamLive: (TaskItem) -> Bool = { _ in false }
    /// True when the LOG sheet shows the task detail instead of a log (no team log; starters keep their note).
    var showsDetail: Bool {
        guard let t = logItem, !t.title.hasPrefix(starterPrefix) else { return false }
        switch log { case .noTeam, .missing: return true; default: return false }
    }
    /// Unchecked review items in the open LOG, for its REVIEW button.
    var logUnreviewed = 0
    /// Paths of the last LOG / ANSWER opened, so either sheet can open the other.
    @ObservationIgnored var paths: BossPaths?
    /// Types a line into the manager terminal; wired by the Store.
    /// False when the manager is not running (nothing was typed).
    @ObservationIgnored var sendToManager: (String) -> Bool = { _ in false }
    /// REVIEW comments: (team, item path, note) -> who received it, nil when nobody could. Wired by the Store.
    /// A sheet appears, changes or closes: the Store picks the window it shows on.
    @ObservationIgnored var onSheetOpen: () -> Void = {}
    @ObservationIgnored var sendReviewComment: (String, String, String) -> String? = { _, _, _ in nil }
    @ObservationIgnored var commentsFile: URL?
    /// Sent comments per item path (loaded when REVIEW opens), the draft, and which list row has its box open.
    var reviewComments: ReviewComments = [:]
    var commentDraft = ""
    var commentRow: Int?

    /// RESUME / ANSWER sent and not yet answered by the manager, keyed by task title
    /// (numbers shift when the list is reordered). Drives "SENT TO MGR…" and the dedupe.
    var sends = SendGate()
    @ObservationIgnored var managerBusy: () -> Bool = { false }

    func sendStatus(_ t: TaskItem) -> SendGate.Status { sends.status(t.title, now: .now) }

    /// False when nothing reached the manager: the sheet stays open so the failure shows.
    @discardableResult func resume(_ t: TaskItem) -> Bool {
        // A second RESUME for the same task inside the window is dropped: the first is on its way.
        guard sends.send(t.title, message: "RESUME", busy: managerBusy(), at: .now) else { return false }
        if !sendToManager(resumeMessage(t)) { sends.cancel(t.title); return false }
        return true
    }
    func runStarter(_ t: TaskItem) {
        guard sends.send(t.title, message: "STARTER", busy: managerBusy(), at: .now) else { return }
        if !sendToManager(starterNowMessage(t)) { sends.cancel(t.title) }
    }
    /// False when nothing reached the manager: the sheet stays open so the failure shows.
    @discardableResult func start(_ t: TaskItem) -> Bool {
        guard sends.send(t.title, message: "START", busy: managerBusy(), at: .now) else { return false }
        if !sendToManager(startMessage(t)) { sends.cancel(t.title); return false }
        return true
    }
    func sendAnswer(_ t: TaskItem) {
        guard typedAnswer(answerText) != nil else { return }   // only control chars: nothing to send
        guard sends.send(t.title, message: "ANSWER " + answerText, busy: managerBusy(), at: .now) else { return }
        guard sendToManager(answerMessage(t, answerText)) else { sends.cancel(t.title); return }   // keep the draft and the sheet
        taskAnswered(t)
        answerText = ""
        open = nil
    }

    /// A NEEDS YOU card click: the card in its popup.
    func showNeedCard(_ id: String) {
        needCardID = id
        open = .needCard
    }

    /// Opens the ANSWER sheet. The question comes from the team log's latest
    /// "## Question for <user>" block, read fresh; without one the waiting text is the question.
    func showAnswer(_ task: TaskItem, paths: BossPaths) {
        precondition(task.status == .waiting)
        self.paths = paths
        // Same task again (ANSWER -> OPEN LOG -> ANSWER…): keep the half-typed draft.
        if askItem != nil || answerItem?.number != task.number || answerItem?.title != task.title { answerText = "" }
        askItem = nil
        answerItem = task
        if case .text(_, let text) = loadTaskLog(task, paths) {
            // Another [?] task of the same team: an untagged question section may be its, not this one's.
            let tasks = parseTasks((try? String(contentsOfFile: paths.tasks, encoding: .utf8)) ?? "").items
            let shared = tasks.contains { $0.status == .waiting && $0.team == task.team && $0.title != task.title }
            question = parseQuestion(text, user: paths.user, task: task.number, key: task.key, shared: shared)
        } else {
            question = nil
        }
        open = .answer
    }
    var editPath = ""
    var draft = ""
    var saveError = ""
    /// The file as it was when the editor opened, to detect edits made elsewhere
    /// (Obsidian, the manager) while the sheet was open.
    private var loadedText = ""
    /// Set when the file could not be read: an empty draft must never be saved over it.
    private var readFailed = false

    func show(_ v: Viewer, paths: BossPaths, claudeHome: URL) {
        precondition(claudeHome.path.hasPrefix("/"))
        switch v {
        case .editRules: loadEditor(paths.rules)
        case .editTasks: loadEditor(paths.tasks)
        case .rules: loadRules(paths: paths, claudeHome: claudeHome)
        case .skills: loadSkills(claudeHome: claudeHome.path, pluginDir: paths.pluginDir)
        case .mcps: loadMcps()
        case .changelog:
            changelog = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? String(localized: "CHANGELOG.md is not bundled in this build.")
        case .taskLog, .answer, .review, .reviewDoc, .needCard: break   // need a task: opened through showLog / showAnswer
        }
        open = v
        assert(open != nil)
    }

    /// Opens the team log of one task. Read fresh on every click: teams append all day.
    func showLog(_ task: TaskItem, paths: BossPaths) {
        precondition(!task.title.isEmpty)
        self.paths = paths
        logTask = task.title
        logItem = task
        log = loadTaskLog(task, paths)
        if case .text(_, let text) = log {
            logNotes = resolveSessionNotes(sessionNoteLinks(text), vault: paths.vault)
            logUnreviewed = parseReview(text, user: paths.user, home: realHome).filter { !$0.reviewed && isReviewable($0.path, home: realHome) }.count
            logAsks = []
            logGoal = nil
        } else {
            logNotes = []
            logUnreviewed = 0
            logAsks = linkedAsks(task)
            // Optional file: a workspace without Goals.md just shows no goal.
            logGoal = (try? String(contentsOfFile: paths.root + "/Goals.md", encoding: .utf8)).flatMap { taskGoal(task, goals: $0) }
        }
        open = .taskLog
        assert(open == .taskLog)
    }

    /// Opens the ANSWER sheet on a `boss ask` question; `task` is the task it is linked to, if any.
    func showAsk(_ q: OpenQuestion, task: TaskItem?, paths: BossPaths) {
        self.paths = paths
        if askItem?.id != q.id { answerText = "" }
        askItem = q
        answerItem = task
        question = nil
        open = .answer
    }

    func sendAsk(_ q: OpenQuestion) {
        guard typedAnswer(answerText) != nil else { return }
        guard answerAsk(q, answerText) else { return }
        answerText = ""
        open = nil
    }

    private func loadEditor(_ path: String) {
        precondition(path.hasPrefix("/"))
        editPath = path
        saveError = ""
        readFailed = false
        do {
            loadedText = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            // Never present an empty editor as the file: saving it would wipe the file.
            loadedText = ""
            readFailed = true
            saveError = String(localized: "cannot read \(path): \(error.localizedDescription)")
        }
        draft = loadedText
        assert(draft == loadedText)
    }

    /// Writes the draft back. Refuses when the file changed on disk since the sheet
    /// opened, so a newer edit (Obsidian, the manager) is never silently overwritten.
    func save() {
        precondition(open?.isEditor == true && editPath.hasPrefix("/"))
        guard !readFailed else { return }   // keeps the "cannot read" error on screen
        // In place (same inode): an atomic rename could drop a team's `>>` append and
        // looks like a new file to iCloud (conflict copies).
        let (loaded, draft) = (loadedText, self.draft)
        do {
            guard try rewriteInPlace(editPath, { $0 == loaded ? draft : nil }) else {
                saveError = String(localized: "changed on disk since you opened it. Copy your edits, CANCEL and reopen.")
                return
            }
        } catch {
            saveError = String(localized: "save failed: \(error.localizedDescription)")
            return
        }
        loadedText = draft
        saveError = ""
        open = nil
        assert(open == nil)
    }

    private func loadRules(paths: BossPaths, claudeHome: URL) {
        let files = [(String(localized: "CLAUDE BOSS RULES"), paths.rules), (String(localized: "GLOBAL CLAUDE.MD"), claudeHome.path + "/CLAUDE.md")]
        // ponytail: @-imports inside CLAUDE.md are not expanded; show them if Alex starts using them.
        rules = files.map { ($0.0, $0.1, try? String(contentsOfFile: $0.1, encoding: .utf8)) }
        assert(rules.count == 2)
    }

    private func loadSkills(claudeHome: String, pluginDir: String?) {
        let fm = FileManager.default
        var all = scanSkills(root: claudeHome + "/skills", source: "user").map { ($0, true) }
        // claude.ai-synced skills live one bucket folder deeper.
        let synced = claudeHome + "/skills/synced"
        for bucket in ((try? fm.contentsOfDirectory(atPath: synced)) ?? []).sorted() where !bucket.hasPrefix(".") {
            all += scanSkills(root: "\(synced)/\(bucket)", source: "synced").map { ($0, true) }
        }
        let installed = fm.contents(atPath: claudeHome + "/plugins/installed_plugins.json") ?? Data()
        let settings = fm.contents(atPath: claudeHome + "/settings.json") ?? Data()
        for root in pluginSkillRoots(installed: installed, settings: settings, includeDisabled: true) {
            all += scanSkills(root: root.path, source: root.plugin).map { ($0, root.enabled) }
        }
        // The bundled plugin every Boss session loads with --plugin-dir.
        if let p = pluginDir { all += scanSkills(root: p + "/skills", source: "boss").map { ($0, true) } }
        // ponytail: project-level .claude/skills are skipped; they differ per team folder.
        // Boss's own --settings file: exactly the skills it hides in its sessions.
        let user = skillOverrides(settings), boss = skillOverrides(fm.contents(atPath: BossApp.store.files.settings.path) ?? Data())
        let modes = all.map { (skill: $0.0, mode: skillMode($0.0, pluginEnabled: $0.1, user: user, boss: boss)) }
        skills = modes.filter(\.mode.isOn) + modes.filter { !$0.mode.isOn }
        skillFilter = nil
    }

    /// `claude mcp list` is the only source that also knows claude.ai connectors.
    /// It runs through the same login shell as sessions, so it reads the same account
    /// they run on (Edition.shellAccountLine). It only reads config (and pings servers).
    private func loadMcps() {
        guard !mcpLoading else { return }
        mcpLoading = true
        mcpNote = String(localized: "checking servers… (takes a few seconds)")
        let env = ProcessInfo.processInfo.environment.filter { key, _ in
            key != "CLAUDECODE" && key != "CLAUDE_CONFIG_DIR" && !key.hasPrefix("CLAUDE_CODE_")
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Catalog.runMcpList(env: env)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { BossApp.store.catalog.finishMcps(result) }
            }
        }
    }

    private func finishMcps(_ result: Result<String, Error>) {
        mcpLoading = false
        switch result {
        case .success(let text):
            mcps = parseMcpList(text)
            let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
            mcpNote = mcps.isEmpty ? (raw.isEmpty ? String(localized: "no output from claude mcp list") : raw) : ""
        case .failure(let error):
            mcpNote = String(localized: "claude mcp list failed: \(error.localizedDescription)")
        }
    }

    nonisolated private static func runMcpList(env: [String: String]) -> Result<String, Error> {
        let wrapped = shellWrapped(["mcp", "list"], edition: appEdition)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: wrapped.exe)
        p.arguments = wrapped.args
        p.environment = env
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice   // zsh -i chatter without a tty
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return .failure(error) }
        // A hung server ping must not leave the viewer spinning forever.
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if p.isRunning { p.terminate() } }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            return .failure(NSError(domain: "ClaudeBoss", code: Int(p.terminationStatus),
                                    userInfo: [NSLocalizedDescriptionKey: "exit \(p.terminationStatus)"]))
        }
        return .success(String(decoding: data, as: UTF8.self))
    }
}

struct CatalogSheet: View {
    let catalog: Catalog
    let viewer: Viewer

    @ViewBuilder var body: some View {
        if viewer == .answer, catalog.askItem != nil || catalog.answerItem != nil {
            AnswerSheet(catalog: catalog, task: catalog.answerItem, ask: catalog.askItem)
        }
        else if viewer == .review, let t = catalog.reviewItem { ReviewSheet(catalog: catalog, task: t) }
        else if viewer == .reviewDoc, let d = catalog.reviewDoc { ReviewDocSheet(catalog: catalog, item: d) }
        else { sheet }
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Header(title: catalog.showsDetail && viewer == .taskLog ? "TASK" : LocalizedStringKey(viewer.rawValue), trailing: trailing)
            if viewer.isEditor {
                TextEditor(text: Binding(get: { catalog.draft }, set: { catalog.draft = $0 }))
                    .font(Theme.mono(12)).scrollContentBackground(.hidden).padding(6)
            } else if viewer == .taskLog, catalog.showsDetail, let t = catalog.logItem {
                TaskDetailBody(task: t, asks: catalog.logAsks, goal: catalog.logGoal)
            } else if viewer == .taskLog {
                TaskLogBody(log: catalog.log, notes: catalog.logNotes, starter: catalog.logItem?.title.hasPrefix(starterPrefix) == true)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .themedScroller()
                }
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            footer.padding(8)
        }
        .sheetFrame(760, 580)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }

    private var footer: some View {
        HStack {
            if !viewer.isEditor {
                Text("read-only").font(Theme.mono(10)).foregroundStyle(Theme.mute)
                if viewer == .skills {
                    ForEach([("ALL", nil), ("ON", true), ("OFF", false)] as [(String, Bool?)], id: \.0) { f in
                        BlockButton(title: LocalizedStringKey(f.0), filled: catalog.skillFilter == f.1) { catalog.skillFilter = f.1 }.frame(width: 60)
                    }
                }
            } else if !catalog.saveError.isEmpty {
                // Red: a failed save needs Alex, his edits are not on disk.
                Text(catalog.saveError).font(Theme.mono(10, .bold)).foregroundStyle(Theme.accent).lineLimit(2)
            }
            if viewer == .taskLog, let t = catalog.logItem, catalog.logUnreviewed > 0, let p = catalog.paths {
                BlockButton(title: "REVIEW \(catalog.logUnreviewed)", tint: Theme.accent) { catalog.showReview(t, paths: p) }.frame(width: 90)
            }
            // Starter tasks have no team: the manager runs them itself, so offer to ask it now.
            if viewer == .taskLog, let t = catalog.logItem, t.team == nil, t.title.hasPrefix(starterPrefix),
               t.status == .todo || t.status == .running {
                BlockButton(title: catalog.sendStatus(t) == .none ? "ASK MGR TO DO THIS NOW" : "SENT TO MGR…") {
                    catalog.runStarter(t)
                }.frame(width: 190).disabled(catalog.sendStatus(t) != .none)
            }
            // No team yet: START asks the manager to brief and spawn one. A [/] task only without a team name:
            // with one and no log, its team was likely just spawned. Closes like RESUME: the sheet would go stale.
            if viewer == .taskLog, catalog.showsDetail, let t = catalog.logItem, t.status == .todo || (t.status == .running && t.team == nil), !catalog.teamLive(t) {
                BlockButton(title: catalog.sendStatus(t) == .none ? "START" : "SENT TO MGR…", filled: true) {
                    if catalog.start(t) { catalog.open = nil }
                }.frame(width: 120).disabled(catalog.sendStatus(t) != .none)
            }
            if viewer == .taskLog, let t = catalog.logItem, t.status == .waiting {
                BlockButton(title: "RESUME") { if catalog.resume(t) { catalog.open = nil } }.frame(width: 90)
                    .disabled(catalog.sendStatus(t) != .none)
                if let p = catalog.paths {
                    BlockButton(title: "ANSWER…") { catalog.showAnswer(t, paths: p) }.frame(width: 90)
                }
            }
            Spacer()
            BlockButton(title: viewer.isEditor ? "CANCEL" : "CLOSE") { catalog.open = nil }.frame(width: 90)
                .keyboardShortcut(.cancelAction)
            if viewer.isEditor {
                BlockButton(title: "SAVE", filled: true) { catalog.save() }.frame(width: 90)
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
    }

    private var trailing: String {
        switch viewer {
        case .editRules, .editTasks: return catalog.editPath.split(separator: "/").last.map(String.init) ?? ""
        case .rules: return String(localized: "\(catalog.rules.count) files")
        case .skills:
            let on = catalog.skills.filter(\.mode.isOn).count
            return String(localized: "\(catalog.skills.count) skills · \(on) on · \(catalog.skills.count - on) off")
        case .mcps: return catalog.mcpLoading ? String(localized: "checking…") : String(localized: "\(catalog.mcps.count) servers")
        case .taskLog: return catalog.logTask
        case .answer, .review, .reviewDoc, .needCard: return ""
        case .changelog: return AppVersion.label
        }
    }

    @ViewBuilder private var content: some View {
        switch viewer {
        case .editRules, .editTasks, .taskLog, .answer, .review, .reviewDoc, .needCard:
            EmptyView()
        case .changelog:
            MarkdownView(text: catalog.changelog).padding(10)
        case .rules:
            ForEach(catalog.rules, id: \.path) { r in
                RulesFile(title: r.title, path: r.path, text: r.text)
            }
        case .skills:
            ForEach(catalog.skills.filter { catalog.skillFilter == nil || $0.mode.isOn == catalog.skillFilter }, id: \.skill.id) { s in
                // Synced skills under the name sessions list them by.
                Row(title: s.skill.source == "user" ? s.skill.name : "\(s.skill.source == "synced" ? "anthropic-skills" : s.skill.source):\(s.skill.name)",
                    sub: s.mode.rawValue, detail: s.skill.description, dim: !s.mode.isOn)
            }
        case .mcps:
            if !catalog.mcpNote.isEmpty { Row(title: "", sub: "", detail: catalog.mcpNote) }
            ForEach(catalog.mcps) { m in
                Row(title: m.name, sub: m.status, detail: m.target, dim: !m.connected)
            }
        }
    }
}

/// One rules file rendered as Markdown; a missing file says so in accent rather than showing nothing.
private struct RulesFile: View {
    let title: String
    let path: String
    let text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(Theme.mono(12, .heavy))
                Spacer()
                Text(path).font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1)
            }
            MarkdownView(text: text ?? String(localized: "missing"), color: text == nil ? Theme.accent : Theme.ink)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }
}

private struct Row: View {
    let title: String
    let sub: String
    let detail: String
    var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !title.isEmpty {
                HStack {
                    Text(title).font(Theme.mono(12, .heavy))
                    Spacer()
                    Text(sub).font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1)
                }
            }
            Text(detail).font(Theme.mono(11)).foregroundStyle(dim ? Theme.mute : Theme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }
}

/// A task with no team log: what Tasks.md, the pinned questions and Goals.md say about it.
/// Empty fields are left out, not shown as "none".
private struct TaskDetailBody: View {
    let task: TaskItem
    let asks: [OpenQuestion]
    let goal: String?

    var body: some View {
        let (dir, note) = dirAndNote(task.dir ?? "")
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: task.title).font(Theme.mono(15, .heavy)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
                field("STATUS", status, red: task.status == .waiting)
                field("TEAM", task.team ?? String(localized: "none yet"))
                if !dir.isEmpty { field("PROJECT DIR", dir) }
                if let note { field("NOTES", note) }
                if let w = task.waiting { field("WAITING ON", w.text, red: true) }
                if let goal { field("GOAL", goal) }
                if !asks.isEmpty {
                    field("PINNED QUESTIONS", asks.map { "Q\($0.id)  \($0.question)" }.joined(separator: "\n\n"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .themedScroller()
        }
    }

    private var status: String {
        switch task.status {
        case .todo: "TODO"
        case .running: "RUNNING"
        case .waiting: "WAITING"
        case .done: "DONE"
        case .cancelled: "CANCELLED"
        }
    }

    private func field(_ label: LocalizedStringKey, _ value: String, red: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Theme.mono(10, .heavy)).foregroundStyle(Theme.mute)
            Text(verbatim: value).font(Theme.mono(12)).foregroundStyle(red ? Theme.accent : Theme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
    }
}

/// One team log, then each session note it links, newest at the bottom like the
/// file, so the sheet opens scrolled to the end. Rendered as Markdown (MarkdownView).
private struct TaskLogBody: View {
    let log: TaskLog
    let notes: [SessionNote]
    let starter: Bool

    var body: some View {
        switch log {
        case .text(let path, let text):
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section(title: "TEAM LOG", path: path, text: text)
                    ForEach(notes, id: \.name) { n in
                        if let p = n.path, let t = n.text {
                            // Collapsed: a long note must not push the log's newest lines off the bottom anchor.
                            DisclosureGroup {
                                section(title: "", path: p, text: t)
                            } label: {
                                Text("SESSION NOTE · \(n.name)").font(Theme.mono(12, .heavy)).lineLimit(1)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
                        } else {
                            // Said out loud: a link that leads nowhere is worth knowing about.
                            section(title: "SESSION NOTE · \(n.name)", path: n.path ?? "",
                                    text: n.path == nil ? String(localized: "not found anywhere in the vault") : String(localized: "cannot read this file"),
                                    red: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .themedScroller()
            }
            .defaultScrollAnchor(.bottom)
        case .noTeam: note(starter
            ? "Starter task: the manager runs it with you in its own chat, no team. ASK MGR TO DO THIS NOW below sends it the request."
            : "No log yet: this task has no team.")
        case .badTeam(let t): note("No log: team name \"\(t)\" cannot be a log file name.")
        case .missing(let path): note("No log yet.\n\(path) does not exist.")
        case .unreadable(let path, let reason): note("Cannot read \(path):\n\(reason)", red: true)
        }
    }

    private func section(title: LocalizedStringKey, path: String, text: String, red: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(Theme.mono(12, .heavy)).lineLimit(1)
                Spacer()
                Text(path.split(separator: "/").suffix(2).joined(separator: "/"))
                    .font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1)
            }
            MarkdownView(text: text, color: red ? Theme.accent : Theme.ink)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func note(_ s: LocalizedStringKey, red: Bool = false) -> some View {
        Text(s).font(Theme.mono(12, .bold)).foregroundStyle(red ? Theme.accent : Theme.mute)
            .multilineTextAlignment(.center).textSelection(.enabled)
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(20)
    }
}

/// "v0.2.0 · 0a51575" from the bundle's Info.plist (written by scripts/bundle.sh).
enum AppVersion {
    static var label: String {
        let i = Bundle.main.infoDictionary
        let v = i?["CFBundleShortVersionString"] as? String ?? "dev"
        let sha = i?["BossGitSha"] as? String
        return "v\(v)" + (sha.map { " · \($0)" } ?? "")
    }
}
