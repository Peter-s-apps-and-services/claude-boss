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
        // Manager only: teams never hear AFK, they ask the manager (see teamPrompt).
        let live = [manager].compactMap { $0 }.filter(\.isAlive)
        afkDelivery.set(afk, sessions: live.map(\.spec.name), now: Date())
        checkAfk()
        persist()
    }

    /// Called every 2s. Wakes a quiet manager with a one-line AFK ON (the truth is `boss state`),
    /// so a manager idling on a pinned question settles it. OFF is only recorded, never typed:
    /// pinned questions are still there when Peter is back. AfkDelivery still guarantees one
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
            // Error level so it is still there when Peter is back.
            notices.post(String(localized: "AFK not delivered yet (busy or asking): \(late.joined(separator: ", ")). Retrying when idle"),
                         level: .error, now: now)
        }
        notices.expire(now: now)
    }

    /// REMOTE: Remote Control for the manager only, so Peter can run the day from his phone.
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
        // Red sessions wait on Peter and will not finish by themselves: not "busy".
        let busy = ([manager] + teams).contains { s in
            guard let s, s.isAlive else { return false }
            return s.state == .working || s.state == .starting
        }
        // Wait for the manager's DAY CLOSED (it comes only after every team said LOGGED):
        // "nobody busy" alone can be a gap between a Stop and the queued FINISH prompt.
        // A dead manager can never say DAY CLOSED: do not make Peter wait 15 minutes for it.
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
