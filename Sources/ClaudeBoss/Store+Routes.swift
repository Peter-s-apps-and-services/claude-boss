import AppKit
import SwiftUI
import Foundation
import BossCore

struct SpawnRequest: Codable {
    let name: String
    let dir: String
    let task: String
    let brief: String?
    let model: String?
}

struct TileInfo: Codable {
    let name: String
    let dir: String
    let task: String
    let state: String
    let waitingOn: String?
    let subagents: Int
    let planDone: Int?
    let planTotal: Int?
    let currentStep: String?
}

/// HTTP routes: hooks and status line from every session, the `boss` API from the manager only.
extension Store {
    func handle(_ req: HTTPRequest, _ caller: Caller, _ reply: Reply) {
        switch (req.method, req.path) {
        case ("POST", "/hook"): hook(req.body, caller, reply)
        case ("POST", "/status"): status(req.body, caller, reply)
        default:
            // BossServer already refuses this; kept as a second gate on the trust boundary.
            guard caller.manager else { reply.send(403, errorBody(notManagerError)); return }
            api(req, reply)
        }
    }

    private func api(_ req: HTTPRequest, _ reply: Reply) {
        switch (req.method, req.path) {
        case ("GET", "/api/list"): reply.send(200, encode(tileList()))
        case ("GET", "/api/state"): reply.send(200, encode(stateNow()))
        case ("POST", "/api/spawn"): spawn(req.body, reply)
        case ("POST", "/api/import"): importRoute(req.body, reply)
        case ("POST", "/api/stop"): stop(req.body, reply)
        case ("POST", "/api/ask-run"): askRunRoute(req.body, reply)
        case ("POST", "/api/ask"): askRoute(req.body, reply)
        case ("GET", "/api/asks"): reply.send(200, encode(asks))
        case ("POST", "/api/answer"): answerRoute(req.body, reply)
        case ("GET", "/api/answers"): reply.send(200, encode(answers))
        case ("POST", "/api/answers/find"):
            guard let q = (try? JSONDecoder().decode([String: String].self, from: req.body))?["query"] else {
                reply.send(400, errorBody("expected JSON {query}")); return
            }
            reply.send(200, encode(findAnswers(answers, query: q)))
        case ("POST", "/api/peek"): peek(req.body, reply)
        case ("POST", "/api/action"): action(req.body, reply)
        case ("GET", "/api/snapshot"): snapshot(reply)
        case ("GET", "/api/starter"): starterList(reply)
        case ("POST", "/api/starter/install"): starterInstall(req.body, reply)
        case ("POST", "/api/starter/tasks"): starterTasksRoute(req.body, reply)
        case ("POST", "/api/task"): taskRoute(req.body, reply)
        case ("GET", "/api/review"): reply.send(200, encode(reviewList(reviewLogs(), user: files.paths.user, home: realHome)))
        case ("POST", "/api/review/skip"): reviewSkipRoute(req.body, reply)
        default: reply.send(404, errorBody("no route \(req.method) \(req.path)"))
        }
    }

    private func hook(_ body: Data, _ caller: Caller, _ reply: Reply) {
        guard let p = try? JSONDecoder().decode(HookPayload.self, from: body) else {
            reply.send(400, errorBody("bad hook payload")); return
        }
        // Q34: a session's token reports only for that session (no forged red, idle or answers).
        guard p.session_id == caller.sessionID, let s = session(id: p.session_id) else {
            reply.send(200); return   // not one of ours: empty 200 means "no opinion"
        }
        expireApproveAll()
        if !s.sawHook { Log.info(Diagnostics.event("ready", ["team": s.spec.name, "ms": String(Int(Date().timeIntervalSince(s.startedAt) * 1000))])) }
        s.sawHook = true
        s.lastHookAt = Date()
        guard p.hook_event_name == "PermissionRequest" else {
            applyEvent(p, to: s)
            reply.send(200)
            return
        }
        // APPROVE ALL never lets AskUserQuestion through unanswered: it would land in the terminal only.
        guard !s.approveAll || p.tool_name == "AskUserQuestion" else {
            reply.send(200, permissionResponse(.allow, suggestions: nil)); return
        }
        let held = PendingPermission(tool: p.tool_name ?? "Tool", input: p.tool_input,
                                     suggestions: p.permission_suggestions, reply: reply)
        // Claude Code gave up waiting (or Alex answered in the terminal): drop the box.
        reply.onGone = { [weak s] in
            s?.dialogOpen = true   // its own prompt may now be on screen
            s?.forget(held.id)
        }
        s.pending.append(held)
        if s.isManager, !held.prompts.isEmpty { pinHeldAsk(held) }
        s.state = .needsYou("Permission: \(held.tool)")
        assert(!s.pending.isEmpty)
    }

    /// Non-permission hook events: state machine plus dialog tracking.
    private func applyEvent(_ p: HookPayload, to s: Session) {
        if !s.isManager { recover.hook(s.spec.name, prompt: p.hook_event_name == "UserPromptSubmit" ? p.prompt ?? "" : nil) }
        switch p.hook_event_name {
        case "SubagentStart":
            if let id = p.agent_id, s.subagents[id] == nil { s.subagents[id] = Date(); s.subagentsTotal += 1 }
            return
        case "SubagentStop":
            if let id = p.agent_id { s.subagents[id] = nil }
            return
        case "SessionEnd":
            s.subagents = [:]
        case "Notification":
            let dialogs = ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog"]
            if dialogs.contains(p.notification_type ?? "") { s.dialogOpen = true }
        case "UserPromptSubmit", "PostToolUse", "Stop":
            if clearsDialog(p) { s.dialogOpen = false }
        default:
            break
        }
        // Assigned only on a change: every team tool call would otherwise redraw the leaderboard.
        if !s.isManager, var f = finishProgress,
           f.event(sessionID: s.spec.sessionID, name: p.hook_event_name, prompt: p.prompt) { finishProgress = f }
        let asked = s.question
        var next = nextState(s.state, event: p)
        if case .asking(let q) = next { s.question = q; next = .idle }
        if !s.isManager, s.question == nil, let r = managerUnreachable(p, manager: files.paths.managerName) { s.question = r }
        if p.hook_event_name == "UserPromptSubmit" {
            s.courier.promptSubmitted(p.prompt)
            // Typed straight into the terminal while the question was open (buttons report themselves).
            if asked != nil, isUserPrompt(p.prompt) { s.onAnswered?(s, asked, p.prompt ?? "") }
            s.question = nil
        }
        // So an open question survives a relaunch. UserPromptSubmit always saves: a YES/NO click
        // already cleared the question, so the compare alone would leave it in state.json.
        if s.question != asked || p.hook_event_name == "UserPromptSubmit" { persist() }
        // idle_prompt = sitting at an empty prompt: no dialog, not working. This also
        // unsticks a session where Alex pressed Esc or denied in the terminal.
        if p.hook_event_name == "Notification", p.notification_type == "idle_prompt" {
            s.dialogOpen = false
            if s.pending.isEmpty { next = .idle }
        }
        // Held permissions keep the tile red whatever else the session reports.
        s.state = s.pending.isEmpty ? next : .needsYou("Permission: \(s.pending[0].tool)")
        if s.isManager {
            switch p.hook_event_name {
            case "UserPromptSubmit": catalog.sends.promptSubmitted(at: .now)
            case "PostToolUse", "Stop": catalog.sends.managerActed(at: .now)
            default: break
            }
        }
        if s.isManager, closesDay(event: p.hook_event_name, lastMessage: p.last_assistant_message,
                                  finishSent: finishSentAt != nil) {
            dayClosedShown = true
            // Next launch starts a fresh day instead of resuming these sessions.
            dayClosed = true
            persist()
        }
        s.flush()
    }

    private func status(_ body: Data, _ caller: Caller, _ reply: Reply) {
        guard let st = try? JSONDecoder().decode(StatusLine.self, from: body) else {
            reply.send(400, errorBody("bad status payload")); return
        }
        reply.send(200)
        guard st.session_id == caller.sessionID else { return }   // Q34: no spoofed costs or limits
        if let id = st.session_id, let s = session(id: id), let m = st.model?.display_name, !m.isEmpty { s.modelName = m }
        if let id = st.session_id, let s = session(id: id), let c = st.cost?.total_cost_usd, c >= 0 {
            s.costNow = c
            costs[id] = s.cost
        }
        // Account-wide windows: whichever session reported last is the freshest.
        if let w = st.rate_limits?.five_hour, let used = w.used_percentage {
            fiveHour = RateWindow(used: used, resetsAt: w.resets_at.map { Date(timeIntervalSince1970: $0) })
        }
        if let w = st.rate_limits?.seven_day, let used = w.used_percentage {
            weekly = RateWindow(used: used, resetsAt: w.resets_at.map { Date(timeIntervalSince1970: $0) })
        }
        recordResets()
    }

    private func tileList() -> [TileInfo] {
        teams.map { t in
            var waiting: String?
            waiting = t.reason
            if t.crashed { waiting = t.exitReason ?? "Session exited unexpectedly" }
            let plan = plans[t.spec.name]
            return TileInfo(name: t.spec.name, dir: t.spec.dir, task: t.spec.task,
                            state: t.label, waitingOn: waiting, subagents: t.subagents.count,
                            planDone: plan?.done, planTotal: plan?.total, currentStep: plan?.currentStep)
        }
    }

    private func spawn(_ body: Data, _ reply: Reply) {
        guard let raw = try? JSONDecoder().decode(SpawnRequest.self, from: body) else {
            reply.send(400, errorBody("expected JSON {name, dir, task, brief?, model?}")); return
        }
        // Test prefix via teamSessionName only: idempotent, so never test-test-x.
        let r = SpawnRequest(name: teamSessionName(raw.name, files.paths), dir: raw.dir, task: raw.task,
                             brief: raw.brief, model: raw.model)
        if let old = preflight?.claudeTooOld { reply.send(409, errorBody(old)); return }
        switch validateSpawn(r) {
        case .failure(let why):
            reply.send(why.text.hasPrefix("matrix full") ? 409 : 400, errorBody(why.text))
        case .success(let dir):
            let s = startTeam(r, dir: dir)
            // Q13: hold the reply until the session proves itself (first hook) or dies (a refused
            // model, plan or login), so the manager learns why instead of a 200 for a dead tile.
            holdSpawnReply(s, reply, deadline: Date().addingTimeInterval(spawnHoldSeconds))
        }
    }

    /// A validated spawn: the tile and its launch (also the test drive's `spawn`).
    func startTeam(_ r: SpawnRequest, dir: String) -> Session {
        let spec = LaunchSpec(name: r.name, dir: dir, sessionID: UUID().uuidString.lowercased(),
                              task: r.task, model: r.model, role: .team)
        let s = makeSession(spec)
        // Reuse the slot of an exited tile with the same name, else take a new one.
        if let i = teams.firstIndex(where: { $0.spec.name == r.name && !$0.isAlive }) {
            teams[i] = s
            plans[r.name] = nil; planHistory[r.name] = nil   // a new team: its plan as it stands is the baseline
        } else {
            teams.append(s)
        }
        assert(teams.count <= maxTeams)
        scanReviews()   // a respawned team's log may already hold a plan
        let brief = "[BOSS] START: \(r.task)." + (r.brief.map { " \($0)" } ?? "")
        launch(s, resume: false, prompt: brief)
        return s
    }

    /// Checks a spawn request; returns the resolved absolute directory.
    func validateSpawn(_ r: SpawnRequest) -> Result<String, SpawnError> {
        guard isValidTeamName(r.name, manager: files.paths.managerName) else {
            let pre = files.paths.teamPrefix
            let budget = pre.isEmpty ? "" : " including the \(pre) prefix, so at most \(24 - pre.count) chars for the team name"
            return .failure("invalid team name '\(r.name)': lowercase letters, digits, dashes, max 24\(budget)")
        }
        guard !teams.contains(where: { $0.spec.name == r.name && $0.isAlive }) else {
            return .failure("team '\(r.name)' already exists")
        }
        // Exited tiles still occupy a slot (Alex should see a crash) unless reused by name.
        let reusing = teams.contains { $0.spec.name == r.name && !$0.isAlive }
        guard reusing || teams.count < maxTeams else {
            return .failure("matrix full (\(maxTeams)/\(maxTeams)); `boss stop` a finished or exited team first")
        }
        guard !r.task.isEmpty else { return .failure("task is required") }
        if let m = r.model, !m.isEmpty, !isPlausibleModel(m) {
            return .failure("model '\(m)' is not a model name (e.g. opus, sonnet, haiku or a full claude-… id)")
        }
        let dir = URL(fileURLWithPath: (r.dir as NSString).expandingTildeInPath)
            .resolvingSymlinksInPath().standardized.path
        var isDir: ObjCBool = false
        guard dir.hasPrefix("/") else { return .failure("dir must be absolute") }
        guard FileManager.default.fileExists(atPath: dir, isDirectory: &isDir), isDir.boolValue else {
            return .failure("dir '\(r.dir)' is not an existing directory")
        }
        guard !isForbiddenDir(dir, blocked: files.config.blockedDirs) else {
            return .failure("dir is inside a blocked folder (see config.json blockedDirs)")
        }
        return .success(dir)
    }

    private func holdSpawnReply(_ s: Session, _ reply: Reply, deadline: Date) {
        // Waits the whole window: the first hook (UserPromptSubmit) fires before the API call,
        // so a refused model shows up only later, on screen, while claude stays alive.
        let failure = s.isAlive ? knownFailure(screen: s.screenText()) : nil
        let outcome: SpawnOutcome? = !s.isAlive ? .died(s.exitReason ?? "exited")
            : failure.map { .died($0) } ?? (Date() < deadline ? nil : s.sawHook ? .alive : .timedOut)
        guard let outcome else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.holdSpawnReply(s, reply, deadline: deadline) }
            return
        }
        let r = spawnReply(name: s.spec.name, outcome)
        reply.send(r.status, encode(r.fields))
    }

    private func nameFrom(_ body: Data, _ reply: Reply) -> String? {
        guard let r = try? JSONDecoder().decode([String: String].self, from: body), let name = r["name"] else {
            reply.send(400, errorBody("expected JSON {name}")); return nil
        }
        return name
    }

    private func peek(_ body: Data, _ reply: Reply) {
        guard let name = nameFrom(body, reply) else { return }
        guard let s = session(named: name) else { reply.send(404, errorBody("no session '\(name)'")); return }
        reply.send(200, Data(s.screenText().utf8))
    }

    private func stop(_ body: Data, _ reply: Reply) {
        guard let name = nameFrom(body, reply) else { return }
        guard let t = session(named: name), !t.isManager else {
            reply.send(404, errorBody("no team '\(name)'")); return
        }
        close(t)
        reply.send(200, encode(["ok": "stopped \(name)"]))
    }

    /// The four big buttons, scriptable (tests, Raycast, a hotkey).
    private func action(_ body: Data, _ reply: Reply) {
        let fields = (try? JSONDecoder().decode([String: String].self, from: body)) ?? [:]
        let name = fields["action"] ?? ""
        switch name {
        case "palette":
            // Same path as a COLORS-sheet click, so tests can check live re-theming without clicks.
            guard let preset = PalettePreset(rawValue: fields["preset"] ?? "") else {
                reply.send(400, errorBody("preset must be ivory|paper|sepia|dark|soot|night|noir")); return
            }
            ThemeStore.shared.palette = preset.palette
        case "colors": ThemeStore.shared.sheetOpen.toggle()
        case "photo":
            // Test hook: same path as dropping a picture on COLORS (runs claude, previews live).
            guard let path = fields["path"], FileManager.default.fileExists(atPath: path) else {
                reply.send(400, errorBody("photo needs an existing path")); return
            }
            ThemeStore.shared.sheetOpen = true
            PhotoPaletteModel.shared.pick(URL(fileURLWithPath: path))
        case "start": start()
        case "finish": finish()
        case "restart": restart()
        case "afk": toggleAFK()
        case "reload": startReload()
        case "update": updater.open()   // the sheet only: installing needs a click in it, never a script
        case "type":
            // Test instances only: raw pty bytes would let the manager answer a team's permission prompt.
            // Lets a test type into a background window (no focus, no keystrokes); read back with /api/peek.
            guard ProcessInfo.processInfo.environment["BOSS_VAULT"] != nil else {
                reply.send(403, errorBody("type is for test instances (BOSS_VAULT) only")); return
            }
            guard let s = session(named: fields["name"] ?? ""), s.isAlive, let text = fields["text"] else {
                reply.send(400, errorBody("type needs a running session name and text")); return
            }
            s.write(text)
        default:
            // Test instances only: open sheets, hover, expand, START, screenshot (TestDrive.swift).
            if let (code, body) = testAction(fields) { reply.send(code, body); return }
            reply.send(400, errorBody("action must be start|finish|restart|afk|reload|update|palette|colors|photo|type")); return
        }
        reply.send(200, encode(["ok": name]))
    }

    /// Renders the window (or its open sheet) to a PNG. cacheDisplay skips layer backgrounds
    /// (SwiftTerm paints the terminal background there) and SwiftTerm draws nothing while the
    /// window is occluded, so the reply also says whether it was visible and lists each
    /// terminal's real colors.
    private func snapshot(_ reply: Reply) {
        // A window that is not on screen (launched in the background) still draws into a cache: `visible` says which.
        let tops = NSApp.windows.filter { $0.sheetParent == nil && $0.contentView != nil && !isNeedsWindow($0) }
        guard let main = tops.first(where: \.isVisible) ?? tops.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }),
              let view = (main.attachedSheet ?? main).contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            reply.send(500, errorBody("no window")); return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = files.support.appendingPathComponent("snapshot.png")
        guard let png = rep.representation(using: .png, properties: [:]) else {
            reply.send(500, errorBody("png encode failed")); return
        }
        do { try png.write(to: url) } catch { reply.send(500, errorBody("\(error)")); return }
        var out = ["path": url.path, "visible": "\(main.occlusionState.contains(.visible))"]
        for s in ([manager] + teams).compactMap({ $0 }) {
            let t = s.terminal
            let bg = ColorsSheet.rgb(SwiftUI.Color(nsColor: t.nativeBackgroundColor))?.hex ?? "?"
            let fg = ColorsSheet.rgb(SwiftUI.Color(nsColor: t.nativeForegroundColor))?.hex ?? "?"
            out[s.spec.name] = "bg \(bg) fg \(fg)"
        }
        reply.send(200, encode(out))
    }

    private func encode<T: Encodable>(_ v: T) -> Data {
        do { return try JSONEncoder().encode(v) } catch {
            Log.error("encode failed: \(error)")
            return Data("{\"error\":\"encode failed\"}".utf8)
        }
    }

    private func errorBody(_ s: String) -> Data { encode(["error": s]) }

    /// `boss task`: edits one Tasks.md line by ID, or adds one; in place on the fresh text (append-safe).
    private func taskRoute(_ body: Data, _ reply: Reply) {
        guard let e = try? JSONDecoder().decode(TaskEdit.self, from: body) else { reply.send(400, errorBody("bad task edit")); return }
        var line = "", pins: [String] = []
        do {
            try rewriteInPlace(files.paths.tasks) { text in
                let r = try applyTaskEdit(text, e)
                line = r.line
                // On a status change: which linked pins the Tasks.md watcher closes, and which stay open.
                // Old line by the edit's ref (as the watcher, it may lack an ID yet); new one from the whole file (real number).
                let after = parseTasks(r.text).items
                if let ref = e.ref, let old = findTask(ref, in: parseTasks(text).items),
                   let k = parseTasks(line).items.first?.key, let new = after.first(where: { $0.key == k }), new.status != old.status {
                    pins = taskPinNotes(asksForTaskChange(from: old.status, to: new, asks: asks, tasks: after))
                }
                return r.text == text ? nil : r.text
            }
            reply.send(200, taskReply(line, pins: pins))
        } catch let error as TaskEditError { reply.send(400, errorBody(error.description)) }
        catch { reply.send(500, errorBody("could not write Tasks.md: \(error.localizedDescription)")) }
    }

    private struct TaskReply: Codable { let line: String; var questions: [String]?; var log: String?; var review: [String]?; var hint: String? }

    /// A task set done whose team log still has unticked review lines lists them, so mgr ticks
    /// the ones Alex no longer needs in the same step (they stay in REVIEW otherwise).
    private func taskReply(_ line: String, pins: [String] = []) -> Data {
        var r = TaskReply(line: line)
        if !pins.isEmpty { r.questions = pins }
        let p = files.paths
        if let t = parseTasks(line).items.first, t.status == .done,
           let path = taskLogPath(team: t.team, p), let text = try? String(contentsOfFile: path, encoding: .utf8) {
            let open = lingeringReviewLines(text, user: p.user, home: realHome)
            if !open.isEmpty {
                r.log = path; r.review = open
                r.hint = "these stay in \(p.user)'s REVIEW: tick [x] in the log every line \(p.user) no longer needs to open"
            }
        }
        return encode(r)
    }

    // MARK: boss review

    /// Every task team's log once, read fresh. Listed under its first task that is not cancelled
    /// (else its first): a done task's chip counts every unticked line, a cancelled one only "(needs ...)".
    func reviewLogs() -> [ReviewLog] {
        let p = files.paths
        var byLog: [String: [TaskItem]] = [:], order: [String] = []
        for t in tasks.items {
            guard t.key != nil, let path = taskLogPath(team: t.team, p) else { continue }
            if byLog[path] == nil { order.append(path) }
            byLog[path, default: []].append(t)
        }
        return order.compactMap { path in
            let ts = byLog[path]!
            let t = ts.first { $0.status != .cancelled } ?? ts[0]
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
            return ReviewLog(taskID: t.key!, title: t.title, team: t.team!, cancelled: t.status == .cancelled, path: path,
                             items: parseReview(text, user: p.user, home: realHome), otherIDs: ts.compactMap(\.key).filter { $0 != t.key })
        }
    }

    struct ReviewSkipRequest: Codable { let refs: [String]; let skip: Bool }

    /// `boss review skip|unskip <id|path>...`: every ref must resolve before anything is written;
    /// then one in-place write per log, all of that log's lines or none (a line that drifted refuses its log).
    private func reviewSkipRoute(_ body: Data, _ reply: Reply) {
        guard let r = try? JSONDecoder().decode(ReviewSkipRequest.self, from: body), !r.refs.isEmpty else {
            reply.send(400, errorBody("bad review request")); return
        }
        let logs = reviewLogs()
        let groups: [String: [ReviewItem]]
        do { groups = try resolveReviewRefs(r.refs, in: logs, skip: r.skip, home: realHome) }
        catch { reply.send(400, errorBody("\(error)")); return }
        var done: [String] = [], failed: [String] = []
        for (path, items) in groups.sorted(by: { $0.key < $1.key }) {
            let ids = items.map { i in reviewItemID(taskID: logs.first { $0.path == path }!.taskID, i) }
            do {
                if try rewriteInPlace(path, { markSkipped($0, items, skip: r.skip) }) { done += ids }
                else { failed += ids.map { "\($0): log changed, run boss review list again" } }
            } catch { failed += ids.map { "\($0): \(error.localizedDescription)" } }
        }
        scanReviews()
        catalog.reloadOpenReview(changed: Set(groups.keys))
        reply.send(failed.isEmpty ? 200 : 409, encode([r.skip ? "skipped" : "unskipped": done, "failed": failed]))
    }

    // MARK: Starter kit (the manager walks the user through these; see starter/guides/README.md)

    private struct StarterTaskInfo: Codable { let title: String; let guide: String; let inTasks: Bool }
    private struct StarterSkillInfo: Codable { let name: String; let state: String }
    /// A boss plugin skill (always on in Boss as boss:<name>) and what happens to a global copy of the same name.
    private struct PluginSkillInfo: Codable { let name: String; let globalCopy: String }
    private struct StarterInfo: Codable {
        let skillsDir: String; let tasks: [StarterTaskInfo]; let skills: [StarterSkillInfo]
        let pluginSkills: [PluginSkillInfo]; let pluginUses: [StarterSkillInfo]
    }

    private func starterList(_ reply: Reply) {
        let p = files.paths
        guard let dir = p.starterDir else { reply.send(404, errorBody("this build has no starter kit")); return }
        let have = Set(parseTasks((try? String(contentsOfFile: p.tasks, encoding: .utf8)) ?? "").items.map(\.title))
        let tasks = starterTaskList.map {
            StarterTaskInfo(title: $0.title, guide: dir + "/guides/" + $0.slug + ".md", inTasks: have.contains($0.title))
        }
        let skills = bundledSkills(dir).map {
            StarterSkillInfo(name: $0, state: skillState(bundled: dir + "/skills/" + $0, installed: p.skillsDir + "/" + $0).rawValue)
        }
        let global = files.claudeHome.path + "/skills/", hidden = files.config.hiddenSkills
        let plugin = (p.pluginDir.map(pluginSkills) ?? []).map { n in
            PluginSkillInfo(name: "boss:" + n, globalCopy:
                !FileManager.default.fileExists(atPath: global + n) ? "none"
                : hidden.contains(n) ? "hidden in Boss (SETTINGS > HIDE SKILLS IN BOSS)"
                : isUnchangedBossCopy(global + n) ? "unchanged Claude Boss copy: hidden in Boss, kept in normal Claude"
                : "edited or your own: listed next to boss:\(n) in Boss; tell the user both exist (SETTINGS > HIDE SKILLS IN BOSS hides it)")
        }
        let uses = (p.pluginDir.map { pluginNeeds($0, starterDir: dir) } ?? []).map {
            StarterSkillInfo(name: $0, state: skillState(bundled: dir + "/skills/" + $0, installed: p.skillsDir + "/" + $0).rawValue)
        }
        reply.send(200, encode(StarterInfo(skillsDir: p.skillsDir, tasks: tasks, skills: skills, pluginSkills: plugin, pluginUses: uses)))
    }

    private func starterInstall(_ body: Data, _ reply: Reply) {
        let p = files.paths
        guard let dir = p.starterDir else { reply.send(404, errorBody("this build has no starter kit")); return }
        guard let name = (try? JSONDecoder().decode([String: String].self, from: body))?["name"] else {
            reply.send(400, errorBody("expected JSON {name}")); return
        }
        do { reply.send(200, encode(["result": try installStarterSkill(name, starterDir: dir, skillsDir: p.skillsDir)])) }
        catch { reply.send(409, errorBody("\(error)")) }
    }

    /// Appends the missing starter lines to Tasks.md (never rewrites what is there).
    private func starterTasksRoute(_ body: Data, _ reply: Reply) {
        let all = (try? JSONDecoder().decode([String: Bool].self, from: body))?["all"] ?? false
        do { reply.send(200, encode(["added": try addMissingStarterTasks(all: all)])) }
        catch { reply.send(500, errorBody("could not write Tasks.md: \(error.localizedDescription)")) }
    }

    /// `boss starter add-tasks` and SETTINGS > ADD STARTER TASKS: appends only missing titles;
    /// existing lines (done, skipped [-]) are left as they are. Returns the added lines.
    func addMissingStarterTasks(all: Bool = false) throws -> [String] {
        let p = files.paths
        var added: [String] = []
        // In place on the fresh text: no rename that could drop a concurrent append.
        try rewriteInPlace(p.tasks, create: true) { text in
            let r = addStarterTasks(to: text, workspace: p.root, isHome: p.edition.isHome, all: all)
            added = r.added
            return r.added.isEmpty ? nil : r.text
        }
        return added
    }
}

struct SpawnError: Error, ExpressibleByStringInterpolation, CustomStringConvertible {
    let text: String
    init(stringLiteral value: String) { text = value }
    var description: String { text }
}
