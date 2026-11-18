import AppKit
import Foundation
import BossCore

/// The four big buttons and the per-tile controls.
extension Store {
    /// START always gives a FRESH manager (new session id) so its context stays small;
    /// continuity comes from its log. Teams keep running and are picked up via `boss list`.
    func start() {
        // Q1: claude missing or logged out: show why instead of a crashed tile.
        if preflight?.blocking == true, !checksOverridden { checksOpen = true; return }
        dayClosed = false
        finishProgress = nil
        persist()
        guard let old = manager, old.isAlive else { startManager(fresh: true); return }
        // Never kill a reply in progress without asking.
        if startNeedsConfirm(old.state, pendingPermissions: old.pending.count) {
            let alert = NSAlert()
            alert.messageText = String(localized: "The manager is mid-turn")
            alert.informativeText = String(localized: "START ends this manager session and starts a fresh one. Its current reply will be cut off.")
            alert.addButton(withTitle: String(localized: "Start fresh"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        remotePending = false   // the fresh launch reads `remote` itself
        // Launch only after the old process is gone, like quitting the app: SIGTERM lets
        // it flush its transcript. startManager is guarded so a second press or a
        // FINISH/RESTART that replaced the manager meanwhile wins.
        old.onExit = { [weak self] dead in
            guard let self else { return }
            self.persist()
            guard self.manager === dead else { return }
            self.startManager(fresh: true)
        }
        old.terminate()   // SIGKILLs after Session.killGrace, so START never hangs
    }

    func finish() {
        dayClosedShown = false   // a stale DAY CLOSED must not let RESTART fire early
        let live = teams.filter(\.isAlive)
        for t in live { t.type(finishTeamMessage(files.paths)) }
        manager?.type(finishManagerMessage)
        let now = Date()
        finishSentAt = now
        finishProgress = FinishProgress(sentAt: now, teams: live.map { ($0.spec.sessionID, $0.spec.name) })
        // Q8: not closed yet. Only the manager's DAY CLOSED closes the day (Store+Routes),
        // so a crash or quit before that resumes the teams on the next launch.
    }

    /// Finish, wait until everyone has stopped working (or 15 minutes), then start fresh.
    func restart() {
        finish()
        restartPending = true
    }

    func toggleAFK() {
        afk.toggle()
        if !afk && !runQueue.isEmpty { bringToFront() }   // a run popup held while AFK shows now
        // Manager only: teams never hear AFK, they ask the manager (see teamPrompt).
        let live = [manager].compactMap { $0 }.filter(\.isAlive)
        afkDelivery.set(afk, sessions: live.map(\.spec.name), now: Date())
        checkAfk()
        persist()
    }

    /// Called every 2s. Wakes a quiet manager with a one-line AFK ON (the truth is `boss state`),
    /// so a manager idling on a pinned question settles it. OFF is only recorded, never typed:
    /// pinned questions are still there when Alex is back. AfkDelivery still guarantees one
    /// pending state, so toggling back before delivery sends nothing.
    func checkAfk() {
        let now = Date()
        let live = ([manager] + teams).compactMap { $0 }.filter(\.isAlive)
        let byName = Dictionary(live.map { ($0.spec.name, $0) }, uniquingKeysWith: { a, _ in a })
        let send = afkDelivery.step(now: now) { name in
            guard let s = byName[name] else { return false }
            return isQuietForRelaunch(s.state, pendingPermissions: s.pending.count, dialogOpen: s.dialogOpen)
        }
        for (name, on) in send where on { byName[name]?.type(afkOnMessage(files.paths)) }
        // An undelivered OFF is never typed anyway: no notice for it.
        let late = afkDelivery.overdue(now: now).filter { afkDelivery.pending[$0]?.on == true }
        if !late.isEmpty {
            // Error level so it is still there when Alex is back.
            notices.post(String(localized: "AFK not delivered yet (busy or asking): \(late.joined(separator: ", ")). Retrying when idle"),
                         level: .error, now: now)
        }
        notices.expire(now: now)
    }

    /// REMOTE: Remote Control for the manager only, so Alex can run the day from his phone.
    /// Applied by relaunching the manager on its own session id with or without
    /// --remote-control: typing /remote-control can turn it on, but turning it off means
    /// driving an interactive panel. A relaunch also makes the button the truth: every
    /// manager launch (crash resume, app relaunch, fresh day) reads `remote`.
    func toggleRemote() {
        precondition(manager?.isManager ?? true)
        // Q12: an account without Remote Control would only crash the manager.
        if !remote, let why = preflight?.remoteUnavailable {
            notices.post(why, level: .warning, now: Date()); return
        }
        remote.toggle()
        remotePending = true
        persist()
        checkRemote()
        assert(!remotePending || manager?.isAlive == true)
    }

    /// Called every 2s and on toggle. Never kills a manager mid-turn or with a dialog up:
    /// the relaunch waits until it is quiet.
    func checkRemote() {
        guard remotePending else { return }
        guard let old = manager, old.isAlive else {
            remotePending = false   // nothing running: the next manager launch applies it
            return
        }
        guard isQuietForRelaunch(old.state, pendingPermissions: old.pending.count,
                                 dialogOpen: old.dialogOpen) else { return }
        remotePending = false
        precondition(old.isManager)
        // Launch only after the old process is gone: its SessionEnd hook and status line
        // carry the same session id and would otherwise land on the new manager.
        old.onExit = { [weak self] dead in
            guard let self else { return }
            self.persist()
            self.relaunchManager(after: dead)
        }
        old.terminate()
        assert(!remotePending)
    }

    /// Q10: a manager that dies on its own right after launch gets an error notice, not a
    /// silently dead column. With REMOTE on, Remote Control is the usual refusal: turn it off
    /// and relaunch once (REMOTE stays off, so a second failure only shows the notice).
    func managerExited(_ dead: Session) {
        guard manager === dead,
              managerFailedToStart(uptime: Date().timeIntervalSince(dead.startedAt), endedByBoss: dead.closing)
        else { return }
        let retry = remote
        if retry { remote = false; persist() }
        let text = managerStartFailureNotice(reason: dead.exitReason, remoteTurnedOff: retry)
        Log.error(text)
        Log.error(Diagnostics.event("manager-start-failed", ["team": dead.spec.name, "result": retry ? "remote-off-retry" : "gave-up"]))
        notices.post(text, level: .error, now: Date())
        if retry { relaunchManager(after: dead) }
    }

    /// A new Session on the same id, not a relaunch of the old one: a reused Session
    /// would carry the old process's exit state.
    func relaunchManager(after old: Session) {
        precondition(!old.isAlive)
        // A FINISH/RESTART or a new day may have replaced the manager meanwhile: leave it.
        guard manager === old else { return }
        let fresh = makeSession(old.spec)
        fresh.costBase = old.cost   // resumed sessions report cost from zero
        fresh.question = old.question
        manager = fresh
        launch(fresh, resume: true, prompt: nil)
        assert(manager === fresh && fresh.isAlive)
        carryAutoRecover(from: old, to: fresh)
    }

    /// AUTO-RECOVER lines the old manager never got (queued, or still carried from the one before)
    /// go to the new one, for teams still running, and one-shot lines (isOneShot: answers, run results,
    /// review comments). Not FINISH or NUDGE: re-sent or stale. Not courier `sent` (as persist()):
    /// a line whose prompt hook never matched would repeat on every relaunch.
    func carryAutoRecover(from old: Session?, to fresh: Session) {
        carryAutoRecover((old?.carried ?? []) + (old?.courier.outbox ?? []), to: fresh)
    }

    /// The lines among `lines` worth carrying: AUTO-RECOVER about teams still running, and one-shot lines.
    func autoRecoverLines(_ lines: [String]) -> [String] {
        let live = teams.filter(\.isAlive).map { autoRecoverPrefix($0.spec.name) }
        return lines.filter { l in isOneShot(l) || live.contains { l.hasPrefix($0) } }
    }

    func carryAutoRecover(_ lines: [String], to fresh: Session) {
        fresh.carried = autoRecoverLines(lines)
        guard !fresh.carried.isEmpty else { return }
        // A resumed claude sends no hook until it gets a prompt: wait for its prompt box
        // (keys typed while it boots can be lost), at most a minute. Dies first: the lines stay
        // on it (`carried`) for the next manager.
        Task { @MainActor [weak fresh] in
            for _ in 0..<60 {
                guard let s = fresh, s.isAlive, !s.closing else { return }
                if promptBox(rows: s.visibleRows()) == .empty { break }
                try? await Task.sleep(for: .seconds(1))
            }
            guard let s = fresh, s.isAlive, !s.closing else { return }
            for t in self.autoRecoverLines(s.carried) { s.type(t) }   // a team may have died meanwhile
            s.carried = []
        }
    }

    /// RELOAD: /reload-skills and /reload-plugins in every live session, each typed only once
    /// that session is quiet. A second press while one runs is ignored.
    func startReload() {
        guard reload == nil else { return }
        let live = ([manager] + teams).compactMap { $0 }.filter(\.isAlive)
        reload = ReloadRun(sessions: live.map(\.spec.name), now: Date())
        checkReload()
    }

    /// Called every 2s while a RELOAD runs.
    func checkReload() {
        guard var run = reload else { return }
        let live = ([manager] + teams).compactMap { $0 }.filter(\.isAlive)
        let byName = Dictionary(live.map { ($0.spec.name, $0) }, uniquingKeysWith: { a, _ in a })
        let ready = run.step(now: Date()) { name in
            guard let s = byName[name] else { return false }
            return isQuietForRelaunch(s.state, pendingPermissions: s.pending.count, dialogOpen: s.dialogOpen)
        }
        for name in ready { for cmd in reloadCommands { byName[name]?.type(cmd) } }
        if run.finished {
            reload = nil
            if !run.skipped.isEmpty {
                notices.post(String(localized: "RELOAD skipped (not idle within 2 min): \(run.skipped.joined(separator: ", "))"),
                             level: .warning, now: Date())
            }
        } else {
            reload = run
        }
    }

    func setApproveAll(_ s: Session, _ on: Bool) {
        s.approveAll = on
        s.approveAllSince = on ? Date() : nil
        if on { while !s.pending.isEmpty { s.answer(.allow) } }
        persist()
    }

    /// Q35: APPROVE ALL switches itself off after `approveAllMinutes` (config.json, default 60),
    /// and is never restored after a relaunch. Called every 2s and before each permission answer.
    func expireApproveAll(now: Date = Date()) {
        let limit = TimeInterval(files.config.approveAllMinutes * 60)
        for s in teams where s.approveAll && now.timeIntervalSince(s.approveAllSince ?? .distantPast) >= limit {
            s.approveAll = false
            s.approveAllSince = nil
            notices.post(String(localized: "APPROVE ALL on \(s.spec.name) switched off after \(files.config.approveAllMinutes) min"), level: .info, now: now)
        }
    }

    /// Brings an exited tile back where it left off.
    func resume(_ s: Session) {
        guard !s.isAlive else { return }
        launch(s, resume: true, prompt: nil)
        assert(s.isAlive)
        carryAutoRecover(s.carried, to: s)   // lines carried from quit that it died before getting
    }

    func close(_ s: Session) {
        precondition(!s.isManager, "the manager is restarted, never closed")
        s.terminate()
        afkDelivery.forget(s.spec.name)
        teams.removeAll { $0 === s }
        if focused === s { focused = nil }
        persist()
    }

    /// Called every 2s. Restart proceeds once nothing is mid-turn after the finish
    /// message had time to land, or after a hard 15-minute ceiling.
    func checkRestart() {
        guard restartPending, let sent = finishSentAt else { return }
        let age = Date().timeIntervalSince(sent)
        guard age > 30 else { return }
        // Red sessions wait on Alex and will not finish by themselves: not "busy".
        let busy = ([manager] + teams).contains { s in
            guard let s, s.isAlive else { return false }
            return s.state == .working || s.state == .starting
        }
        // Wait for the manager's DAY CLOSED (it comes only after every team said LOGGED):
        // "nobody busy" alone can be a gap between a Stop and the queued FINISH prompt.
        // A dead manager can never say DAY CLOSED: do not make Alex wait 15 minutes for it.
        let closed = dayClosedShown || manager?.isAlive != true
        // Q31: a team that timed out never says LOGGED, so the manager may wait on it forever.
        let stuck = finishProgress.map { f in
            let s = f.summary(now: .now, alive: Set(teams.filter(\.isAlive).map(\.spec.sessionID)))
            return !s.timedOut.isEmpty && s.waiting.isEmpty
        } ?? false
        guard age >= 15 * 60 || ((closed || stuck) && !busy) else { return }
        restartPending = false
        finishProgress = nil
        for t in teams { t.terminate() }
        teams.removeAll()
        focused = nil
        startManager(fresh: true)
    }

    /// Cmd+= / Cmd+- / Cmd+0 and the title bar's -/+: steps N, then every terminal follows.
    func stepFont(_ step: TerminalFontSize.Step) {
        let next = TerminalFontSize.apply(step, to: fontSize)
        guard next != fontSize else { return }   // already at a clamp end
        fontSize = next
        UserDefaults.standard.set(next, forKey: Theme.terminalFontSizeKey)
        applyFonts()
        assert(fontSize == next)
        assert(manager.map { $0.terminal.font.pointSize == CGFloat(next) } ?? true)
    }

    /// Manager and focused tile at N, small tiles at N-1. Setting `font` makes SwiftTerm
    /// recompute cols/rows and push the new size to the pty (TIOCSWINSZ), so Claude Code
    /// reflows; skipped when unchanged so a re-apply does not churn the pty. Compared as whole
    /// fonts, not point sizes: SwiftTerm starts at 13pt regular, which must still become medium.
    func applyFonts() {
        precondition(TerminalFontSize.range.contains(fontSize))
        let full = Theme.terminalFont(fontSize)
        let small = Theme.terminalFont(TerminalFontSize.tile(fontSize))
        for s in [manager] + teams {
            guard let s else { continue }   // no manager yet: nothing to size
            var wanted = small
            if s === manager { wanted = full }
            if s === focused { wanted = full }
            if s.terminal.font != wanted { s.terminal.font = wanted }
        }
        assert(teams.allSatisfy { $0.terminal.font.pointSize <= CGFloat(fontSize) })
    }

    /// A palette change reaches SwiftUI through observation; terminals are AppKit views,
    /// so each one is restyled here. Native controls (sheets, ColorPicker, scrollers)
    /// follow the palette's lightness, or a Dark palette gets light system chrome.
    func applyTheme() {
        let palette = ThemeStore.shared.palette
        precondition(palette.ansi.count == 16)
        NSApp.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        let live = ([manager] + teams).compactMap { $0 }
        for s in live { Theme.style(s.terminal) }
        assert(live.allSatisfy { $0.terminal.nativeBackgroundColor == Theme.ns(palette.paper) })
    }
}

extension Store {
    /// Called every 2s. Auto-recover (AutoRecover): nudge a team idle on a [/] task that waits on
    /// nobody; restart it from its log when the nudge gets no hook at all; tell mgr either way.
    func checkRecover() {
        // FINISH, a closed day or a pending RESTART: teams sit idle on purpose.
        guard files.config.autoRecover, !restartPending, !dayClosed, finishSentAt == nil, manager?.isAlive == true else { recover.pause(); return }
        let open = tasks.items.filter { $0.status == .running }
        let tiles = teams.map { s in
            // A message held longer than the answer window is not Alex drafting (his submit would
            // reset the ladder): a hung screen the courier cannot read. It must not block recovery.
            let held = s.courier.isBusy && !(s.heldSince.map { Date().timeIntervalSince($0) >= recover.answerWithin } ?? false)
            let base = s.question == nil && s.pending.isEmpty && !s.dialogOpen
                && !held && s.subagents.isEmpty && open.contains { sameTask(s.spec.task, $0.title) }
            return (name: s.spec.name, task: s.spec.task,
             // sawHook: a resumed tile is "idle" before claude has even booted (startup screens).
             // A note this launch wrote about a job that died with the restart proves it booted; it
             // starts no turn and fires no hook, so without this the tile is never eligible.
             eligible: base && (s.sawHook || (s.state == .idle && orphanedJob(s)))
                && (s.state == .idle || (s.state == .working && hungMidTurn(s))))
        }
        for (name, action) in recover.update(tiles, now: Date()) {
            guard let s = teams.first(where: { $0.spec.name == name && $0.isAlive }) else { continue }
            if action != .restart { Log.info(Diagnostics.event("recover", ["team": name, "action": "\(action)"])) }
            switch action {
            case .nudge where s.state == .idle && orphanedJob(s):
                s.type("\(nudgePrefix) your background job or agent was stopped by the session restart, so nothing is running for you. Re-run it, or continue your plan from your log. If you are done, report DONE to mgr.")
            case .nudge:
                s.type("\(nudgePrefix) you have been \(s.state == .working ? "silent mid-turn" : "idle") 10+ min while your task is still open. Continue your plan from your log. If you are waiting on mgr, a background job or a subagent, reply in one line saying so and stay idle. If you are done, report DONE to mgr.")
            case .tellManager:
                _ = typeToManager("\(autoRecoverPrefix(name))is still \(s.state == .working ? "silent mid-turn (no hook or transcript write)" : "idle") on an open task after a nudge. Peek: \(peekLine(s)). Check it.")
            case .restart:
                let peek = peekLine(s)
                // Second signal: hooks can fail to reach the app while claude works on. A transcript
                // written in the last minute means alive: tell mgr, never kill it.
                if let f = transcriptFile(claudeHome: files.claudeHome, cwd: s.spec.dir, sessionID: s.spec.sessionID),
                   let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                   Date().timeIntervalSince(m) < 60 {
                    _ = typeToManager("\(autoRecoverPrefix(name))sent no hooks after a nudge but its transcript is still being written; not restarted. Peek: \(peek). Check it.")
                    Log.info(Diagnostics.event("recover", ["team": name, "action": "restart-skipped"]))
                    continue
                }
                Log.info(Diagnostics.event("recover", ["team": name, "action": "restart"]))
                restartStuck(s)
                _ = typeToManager("\(autoRecoverPrefix(name))did not answer a nudge (peek: \(peek)); restarted it from its log.")
            }
        }
    }

    /// Spinner forever: no hook and no conversation line in the transcript for the answer window
    /// (6x with a tool call still open). Reads the file only once hooks went quiet; no transcript
    /// (or no conversation line in its tail): never hung.
    private func hungMidTurn(_ s: Session) -> Bool {
        let now = Date(), after = recover.answerWithin
        guard now.timeIntervalSince(s.lastHookAt) >= after, let scan = transcriptScan(s), let act = scan.activity else { return false }
        // Conversation since the last hook (hooks not reaching the app): alive, and an answer to a nudge.
        if act > s.lastHookAt { s.lastHookAt = act; recover.hook(s.spec.name, prompt: nil); return false }
        return isHungMidTurn(hookAge: now.timeIntervalSince(s.lastHookAt), transcriptAge: now.timeIntervalSince(act),
                             toolOpen: scan.open, after: after)
    }

    /// The transcript ends on Claude Code's note, written by this launch, that a background job died with the restart.
    private func orphanedJob(_ s: Session) -> Bool {
        guard let scan = transcriptScan(s), scan.orphaned, let at = scan.activity else { return false }
        return at >= s.startedAt
    }

    /// The tile's transcript tail, parsed once per write (not every tick); nil without a transcript.
    private func transcriptScan(_ s: Session) -> (mtime: Date, open: Bool, activity: Date?, orphaned: Bool)? {
        guard let f = transcriptFile(claudeHome: files.claudeHome, cwd: s.spec.dir, sessionID: s.spec.sessionID),
              let m = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
        if s.toolScan?.mtime != m {
            var tail = Data()
            if let h = try? FileHandle(forReadingFrom: f) {
                defer { try? h.close() }
                let end = (try? h.seekToEnd()) ?? 0
                try? h.seek(toOffset: end > 262_144 ? end - 262_144 : 0)
                tail = (try? h.readToEnd()) ?? Data()
            }
            let scan = scanTranscriptTail(String(decoding: tail, as: UTF8.self))
            s.toolScan = (m, scan.toolOpen, scan.lastActivity, scan.orphaned)
        }
        return s.toolScan
    }

    /// What the tile shows: a known failure, else its last non-empty lines.
    private func peekLine(_ s: Session) -> String {
        let screen = s.screenText()
        if let why = knownFailure(screen: screen) { return why }
        let last = screen.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.suffix(3)
        return last.isEmpty ? "blank screen" : String(last.joined(separator: " / ").prefix(240))
    }

    /// Same slot and spec (brief included) under a new session id; a fresh session reads its log.
    /// Launches only once the old process tree is gone, so two never work in one folder.
    private func restartStuck(_ old: Session) {
        guard let i = teams.firstIndex(where: { $0 === old }) else { return }
        var spec = old.spec
        spec.sessionID = UUID().uuidString.lowercased()
        let brief = (old.spec.prompt ?? "[BOSS] START: \(spec.task).")
            + " [BOSS] Auto-recovered: your last session stopped answering. Read your log and continue from the first unticked step of its ## Plan."
        let s = makeSession(spec)
        s.approveAll = old.approveAll; s.approveAllSince = old.approveAllSince
        // Holds `old` until it exits (processTerminated captures it weakly, and nothing else does
        // once it leaves `teams`), then lets it go.
        old.onExit = { [weak self, old] _ in
            old.onExit = nil
            guard let self, self.teams.contains(where: { $0 === s }) else { return }
            self.launch(s, resume: false, prompt: brief)
            self.scanReviews()
            self.persist()
        }
        teams[i] = s
        if focused === old { focused = s }
        old.terminate()
    }
}
