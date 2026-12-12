import AppKit
import Foundation
import Observation
import SwiftTerm
import BossCore

/// A permission request held open until Alex clicks.
@MainActor @Observable
final class PendingPermission: Identifiable {
    let id = UUID()
    let tool: String
    let summary: String
    /// The whole tool input, for the READ sheet (JSONValue.readable).
    let full: String
    let input: JSONValue?
    let suggestions: JSONValue?
    let reply: Reply
    /// AskUserQuestion: its questions, and Alex's picks so far (question → labels, in click order).
    let prompts: [AskPrompt]
    var picks: [String: [String]] = [:]
    var typed = ""

    init(tool: String, input: JSONValue?, suggestions: JSONValue?, reply: Reply) {
        self.tool = tool; self.input = input; self.suggestions = suggestions; self.reply = reply
        summary = input?.summary ?? ""
        full = input?.readable ?? ""
        prompts = tool == "AskUserQuestion" ? askPrompts(input) : []
    }

    /// Every question has an answer: ready to send.
    var answers: [String: String]? {
        let a = prompts.reduce(into: [String: String]()) { a, q in
            if let p = picks[q.question], !p.isEmpty { a[q.question] = p.joined(separator: ", ") }
        }
        return a.count == prompts.count && !a.isEmpty ? a : nil
    }
}

/// One claude process in a real terminal: the manager or a team tile.
@MainActor @Observable
final class Session: NSObject, LocalProcessTerminalViewDelegate {
    var spec: LaunchSpec
    var state: TileState = .starting {
        didSet { if "\(oldValue)".prefix { $0 != "(" } != "\(state)".prefix { $0 != "(" } { Log.info(Diagnostics.event("state", ["team": spec.name, "state": String("\(state)".prefix { $0 != "(" })])) } }
    }
    var approveAll = false
    /// When APPROVE ALL was switched on; it expires (Store.expireApproveAll).
    var approveAllSince: Date?
    /// FIFO: parallel subagents can each ask; the tile shows the oldest first.
    var pending: [PendingPermission] = []
    /// The request open in the READ sheet; the sheet shows only while it is still the oldest.
    var readID: UUID?
    /// A terminal dialog (permission prompt, elicitation, trust prompt) may be on screen.
    /// While true, typed text could answer it, so app messages wait in `outbox`.
    var dialogOpen = false
    /// Cost before this process started (resumed sessions report from zero).
    var costBase: Double = 0
    var costNow: Double = 0
    var startedAt = Date()
    /// False until the first hook arrives; a fresh session with no hooks after a while
    /// is stuck on a startup screen (folder-trust prompt, login) that only Alex can answer.
    var sawHook = false
    /// Last hook of any kind; a working tile silent for long may be hung mid-turn (checkRecover).
    var lastHookAt = Date()
    /// hungMidTurn's cache, per transcript write: a tool call left open, the last conversation line.
    @ObservationIgnored var toolScan: (mtime: Date, open: Bool, activity: Date?, orphaned: Bool)?
    /// Lines carried across a relaunch or quit (manager: AUTO-RECOVER and one-shot; team: one-shot), typed once it is ready.
    @ObservationIgnored var carried: [String] = []
    /// The trust prompt is up and auto-trust is off: the user answers it in the terminal.
    var awaitingTrust = false
    /// When the app auto-answered the trust prompt (it answers only once), as systemUptime:
    /// monotonic, so a wall-clock change cannot shift the retry window.
    var trustAnsweredAt: TimeInterval?
    /// Claude Code reported its trust dialog over OSC 7501 this launch (2.1.326+): from then on the
    /// report alone says whether it is open, and the screen-text fallback is off.
    var trustReported = false
    /// Running subagents by agent_id (SubagentStart/Stop); `subagentsTotal` counts starts since launch.
    var subagents: [String: Date] = [:]
    var subagentsTotal = 0
    /// From the status line ("Sonnet 5.5"); follows /model changes. Until then, the --model alias.
    var modelName: String?
    var modelLabel: String? { modelName ?? spec.model.flatMap { $0.isEmpty ? nil : $0.capitalized } }
    /// Exit we did not ask for (crash, failed start): shown red so it is never missed.
    var crashed = false
    /// Why the crash happened, from the exit code and the last screen (nil when not crashed).
    var exitReason: String?
    /// An open NEEDS-HUMAN question. Kept apart from `state` so a permission request
    /// arriving later (and being approved) cannot erase it; cleared by the next prompt.
    var question: String?
    /// Alex's free-text answer while the REPLY field is open; nil when closed.
    var replyDraft: String?
    /// App messages queued behind Alex's draft (mirrors the courier, for the badge).
    var waiting = 0
    var heldSince: Date?
    /// The waiting badge's popover is open.
    var heldOpen = false
    /// Delivers app messages around Alex's draft; see Courier.
    @ObservationIgnored private(set) var courier: Courier!
    /// When the last held permission was answered; question buttons ignore clicks for 1 s after.
    @ObservationIgnored private var permissionClosedAt = Date.distantPast
    /// Boss asked this process to end (terminate): its exit is not a crash or a failed start.
    @ObservationIgnored private(set) var closing = false
    @ObservationIgnored let terminal: BossTerminalView
    /// The terminal box that owns `terminal`: the newest one. Only it may (re)attach the terminal.
    @ObservationIgnored weak var host: NSView?
    /// Claude Code's OSC 7501 report changed (see programStatusChanged).
    @ObservationIgnored var onProgramStatus: ((Session) -> Void)?
    @ObservationIgnored var onExit: ((Session) -> Void)?
    /// Alex answered this session's NEEDS-HUMAN (tile buttons or typed in the terminal).
    /// Args: the session, the NEEDS-HUMAN question answered, the answer.
    @ObservationIgnored var onAnswered: ((Session, String?, String) -> Void)?

    init(spec: LaunchSpec) {
        precondition(spec.dir.hasPrefix("/"))
        self.spec = spec
        terminal = BossTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        super.init()
        terminal.processDelegate = self
        courier = Courier(
            write: { [weak self] in self?.write($0) },
            screen: { [weak self] in self.map { promptBox(rows: $0.visibleRows()) } ?? .notFound },
            ready: { [weak self] in self.map { $0.isAlive && !$0.dialogOpen && $0.pending.isEmpty } ?? false },
            onChange: { [weak self] in
                guard let self else { return }
                self.waiting = self.courier.outbox.count
                self.heldSince = self.courier.heldSince
            },
            log: { [weak self] in Log.info("\(self?.spec.name ?? "?") \($0)") })
        terminal.onKey = { [weak self] in self?.courier.key($0) ?? true }
        Theme.style(terminal)
        terminal.changeScrollback(Self.scrollbackLines)
        // SwiftTerm's view is its own accessibility text area; this names it. (Its
        // `screenReaderMode` option is a no-op in this version, so it is not set.)
        terminal.setAccessibilityLabel(spec.role == .manager ? String(localized: "Manager terminal") : String(localized: "\(spec.name) terminal"))
    }

    /// SwiftTerm's default is 500. A cell is 8 bytes and a line object about 200 more, so a
    /// full 5000-line history at 100-200 columns is 4-8 MB per terminal, 70-140 MB across the
    /// manager and 16 teams at worst. Lines are allocated only as output arrives, and the
    /// alternate screen has no scrollback. Older output is in the transcript (revealTranscript).
    static let scrollbackLines = 5000

    var isManager: Bool { spec.role == .manager }
    var isAlive: Bool { state != .exited }
    /// A line typed now would not be read at once: mid-turn, a dialog up, or lines still queued.
    var isBusy: Bool { state != .idle || dialogOpen || !pending.isEmpty || courier.isBusy }
    var cost: Double { costBase + costNow }
    var needsAttention: Bool { state.isNeedsYou || !pending.isEmpty || crashed || question != nil }
    var label: String { question != nil && isAlive ? "NEEDS YOU" : state.label }

    /// What the red box says (permissions have their own box).
    var reason: String? {
        if crashed { return String(localized: "\(exitReason ?? String(localized: "Session exited unexpectedly")). ↻ resumes it, × closes the tile.") }
        return question ?? state.reason
    }

    func launch(args: [String], env: [String], resumed: Bool) {
        precondition(!args.isEmpty)
        let wrapped = shellWrapped(args, edition: appEdition)
        startedAt = Date()
        lastHookAt = startedAt
        sawHook = false
        // Live, not dead: resuming a tile that quit at the trust prompt has no transcript, so it
        // relaunches fresh on this Session (Store.launch) and can show a fresh trust prompt.
        awaitingTrust = false; trustAnsweredAt = nil; trustReported = false
        subagents = [:]; subagentsTotal = 0
        crashed = false
        exitReason = nil
        closing = false
        costBase += costNow
        costNow = 0
        // A resumed session gets no prompt, so no hook will ever say "working": it is idle.
        state = resumed ? .idle : .starting
        dialogOpen = !resumed   // fresh sessions may show the trust prompt until the first hook
        // Whatever was queued for the old process (a YES for a question that is gone) is stale.
        courier.reset()
        terminal.startProcess(executable: wrapped.exe, args: wrapped.args, environment: env,
                              currentDirectory: spec.dir)
        assert(costNow == 0)
    }

    /// Types an app message as its own prompt: never while a dialog could swallow it,
    /// and never merged with Alex's draft (Courier stashes it, or holds the message).
    func type(_ text: String) {
        guard isAlive else { return }
        courier.send(text)
    }

    func flush() { courier.flush() }

    /// Raw bytes to claude, past the key interception (Alex's keys go through `onKey`).
    func write(_ bytes: [UInt8]) { terminal.process.send(data: bytes[...]) }
    func write(_ text: String) { write(Array(text.utf8)) }

    /// Visible rows with dim cells blanked: the empty prompt box shows a dim placeholder.
    func visibleRows() -> [String] {
        guard let snap = terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: -1)) else { return [] }
        return snap.rows.map { row in
            row.cells.map { $0.attribute.style.contains(.dim) ? " " : ($0.text.isEmpty ? " " : $0.text) }.joined()
        }
    }

    /// The visible screen as text, so the manager can see what a team shows: the last 80
    /// lines. Reads only the screen plus 80 history rows, never the whole scrollback, and
    /// leaves Alex's selection alone.
    func screenText(region: TerminalContentRegion = .history(maximumScrollbackRows: 80), limit: Int = 80) -> String {
        guard let snap = terminal.terminalContentSnapshot(region: region) else { return "" }
        // Width 0 is the right half of a wide character: the left cell already holds its text.
        // An unwritten cell reads as NUL; a space keeps substring matches across it working.
        let rows = snap.rows.map { row in
            let cells = row.cells.filter { $0.width > 0 }.map { $0.text.isEmpty || $0.text == "\u{0}" ? " " : $0.text }
            return (text: cells.joined(), isWrapped: row.isWrapped)
        }
        return joinScreenRows(rows, limit: limit)
    }

    /// The live screen only, no scrollback (a 15-tile grid shows ~6 rows).
    func liveScreen() -> String { screenText(region: .history(maximumScrollbackRows: -1)) }

    /// Shows this session's Claude Code transcript in Finder: the whole history, past what the
    /// terminal's scrollback keeps. Revealed, not opened: transcripts reach 80 MB and .jsonl
    /// often has no default app. No transcript yet: the account's projects folder instead.
    func revealTranscript(claudeHome: URL) {
        precondition(claudeHome.path.hasPrefix("/"))
        if let f = transcriptFile(claudeHome: claudeHome, cwd: spec.dir, sessionID: spec.sessionID) {
            NSWorkspace.shared.activateFileViewerSelecting([f])
        } else {
            Log.info("no transcript yet for \(spec.name) (\(spec.sessionID))")
            NSWorkspace.shared.open(claudeHome.appendingPathComponent("projects", isDirectory: true))
        }
    }

    /// YES / NO / REPLY are offered only for a NEEDS-HUMAN question: a permission or
    /// terminal dialog is a different red state, and typed text could answer that instead.
    var canAnswerQuestion: Bool {
        guard question != nil, isAlive, !crashed, pending.isEmpty else { return false }
        if case .needsYou = state { return false }
        return true
    }

    /// Types Alex's answer into this session's own terminal, as if he typed it, and drops
    /// the red at once; UserPromptSubmit would clear it too, but only after the queue drains.
    func answerQuestion(_ raw: String) {
        // The question box takes the permission box's place: a second click meant for
        // APPROVE must not land on a question button.
        guard Date().timeIntervalSince(permissionClosedAt) >= 1 else { return }
        guard canAnswerQuestion, let line = typedAnswer(raw) else { return }
        type(line)
        onAnswered?(self, question, line)
        question = nil
        replyDraft = nil
        assert(question == nil && replyDraft == nil)
        assert(!needsAttention)   // guard excluded pending, crash and dialog red
    }

    /// Answers the oldest pending request, or with `id` exactly that one (no-op once it is
    /// gone, so a READ sheet or Q&A pin never answers a newer request that took its place).
    func answer(_ choice: PermissionChoice, id: UUID? = nil, input: JSONValue? = nil) {
        guard let i = id.map({ id in pending.firstIndex { $0.id == id } }) ?? (pending.isEmpty ? nil : 0) else { return }
        let p = pending.remove(at: i)
        p.reply.send(200, permissionResponse(choice, suggestions: p.suggestions, updatedInput: input))
        settleAfterPermission()
    }

    /// AskUserQuestion: sends Alex's picks once every question has one.
    func sendAsk(_ p: PendingPermission) {
        guard let a = p.answers, let input = p.input else { return }
        answer(.allow, id: p.id, input: askAnswered(input, a))
    }

    /// Drops a request whose client already went away.
    func forget(_ id: UUID) {
        pending.removeAll { $0.id == id }
        settleAfterPermission()
    }

    private func settleAfterPermission() {
        // Only dialog-red clears here; a NEEDS-HUMAN question stays until answered.
        if pending.isEmpty { permissionClosedAt = Date() }
        if pending.isEmpty, case .needsYou = state { state = .working }
        flush()
    }

    /// Q9: SIGTERM to the whole tree (MCP and dev servers may sit in their own process
    /// groups), then SIGKILL whatever ignored it, so × / START / RESTART never orphan a process.
    static let killGrace: TimeInterval = 5

    func terminate() {
        closing = true
        // Held hook requests would otherwise hang until their timeout.
        while !pending.isEmpty { answer(.deny) }
        // Snapshot first: once claude dies its children reparent to launchd and are untraceable.
        let tree = ProcessTree.snapshot(root: terminal.process.shellPid)
        terminal.terminate()
        tree.signal(SIGTERM)
        // The tree, not the Session: checkRestart drops the tiles right away. Start times in the
        // snapshot keep a reused pid safe. processTerminated still fires after a SIGKILL.
        DispatchQueue.main.asyncAfter(deadline: .now() + Session.killGrace) { tree.signal(SIGKILL) }
    }

    /// The live process tree, for the blocking reap at quit.
    var processTree: ProcessTree { ProcessTree.snapshot(root: terminal.process.shellPid) }

    // MARK: LocalProcessTerminalViewDelegate

    nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
    /// Claude Code's OSC 7501 Program Status reports. SwiftTerm answers the "7501;?" probe itself,
    /// so Claude Code reports state=blocked:kind=permission:msg=trust this folder while its
    /// folder-trust dialog is open, whatever the tile width. A process exit drops blocked records.
    nonisolated func programStatusChanged(source: TerminalView, records: [TerminalProgramStatus]) {
        let line = records.map { "state=\($0.state.rawValue) kind=\($0.kind?.rawValue ?? "-") msg=\($0.message ?? "")" }.joined(separator: "; ")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Startup only: later reports carry tool prompts' command text (may hold secrets) all day.
            if !self.sawHook { Log.info("osc7501 \(self.spec.name) \(line.isEmpty ? "cleared" : line)") }
            if self.trustBlocked { self.trustReported = true }
            self.onProgramStatus?(self)
        }
    }

    /// Claude Code reports a dialog or prompt blocking it now (any OSC 7501 record in state blocked).
    var dialogBlocked: Bool { terminal.programStatusRecords.contains { $0.state == .blocked } }

    /// Claude Code's folder-trust dialog is open now (its current OSC 7501 records).
    var trustBlocked: Bool {
        isFolderTrustStatus(terminal.programStatusRecords.map { (state: $0.state.rawValue, message: $0.message) })
    }
    nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            while !self.pending.isEmpty { self.answer(.deny) }
            // SessionEnd already marked a clean /exit; only an unannounced exit is a crash.
            self.crashed = !self.closing && self.state != .exited
            self.exitReason = self.crashed ? BossCore.exitReason(code: exitCode, screen: self.screenText()) : nil
            if let r = self.exitReason { Log.error("\(self.spec.name) exited: \(r)") }
            Log.info(Diagnostics.event("exit", ["team": self.spec.name, "code": exitCode.map { String($0) } ?? "none", "uptime": String(Int(Date().timeIntervalSince(self.startedAt)))]))
            self.state = .exited
            self.onExit?(self)
        }
    }

    nonisolated func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let why = startFailure("\(error)", dir: self.spec.dir)
            Log.error("\(self.spec.name): \(why)")
            Log.error(Diagnostics.event("start-failed", ["team": self.spec.name]))
            self.exitReason = why
            self.crashed = true
            self.state = .exited
            self.onExit?(self)   // persist, so state.json does not keep it as live
        }
    }
}

/// Hands every byte the view would send (Alex's keys, pastes, replies) to `onKey` first:
/// false holds it back (the courier replays it after its own message).
final class BossTerminalView: LocalProcessTerminalView {
    var onKey: (([UInt8]) -> Bool)?

    override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        guard onKey?(Array(data)) ?? true else { return }
        super.send(source: source, data: data)
    }
}
