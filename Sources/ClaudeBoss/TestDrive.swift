import AppKit
import Foundation
import BossCore

/// Test-instance-only actions, so a team can prove a UI change without Accessibility or the manager's
/// process tree: open a task's LOG / TASK sheet, hover or click a tile title (plan popover, pin), fold done steps, Esc, expand or collapse a
/// tile, press START, drive UPDATE, and screenshot the window with its sheet and popover.
/// Two ways in, same handler: /api/action (manager tree) and a file queue in <support>/drive/
/// (`swift scripts/test-drive.swift act <scratch> <action> k=v...`). Off unless testDriveEnabled.
/// Tiles whose `permission` curl setup is still pressing shift+tab (TestDrive only).
@MainActor private var drivePermissionBusy = Set<String>()

extension Store {
    private var driveOn: Bool {
        testDriveEnabled(env: ProcessInfo.processInfo.environment, bundleID: Bundle.main.bundleIdentifier)
    }

    /// Watches <support>/drive/ for `<id>.json` requests and answers each in `<id>.out`.
    func startTestDrive() {
        guard driveOn, driveWatch == nil else { return }
        let dir = files.support.appendingPathComponent("drive").path
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        // Requests left from an earlier run (a client that timed out) are dropped, never replayed.
        for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] { try? FileManager.default.removeItem(atPath: dir + "/" + f) }
        driveWatch = FileWatch(root: dir) { [weak self] _ in self?.runDriveQueue(dir) }
    }

    private func runDriveQueue(_ dir: String) {
        let fm = FileManager.default
        for f in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() where f.hasSuffix(".json") {
            let req = dir + "/" + f
            guard let data = fm.contents(atPath: req) else { continue }
            try? fm.removeItem(atPath: req)
            let fields = try? JSONDecoder().decode([String: String].self, from: data)
            let (_, body) = fields.map { f in testAction(f) ?? (400, driveJSON(["error": "unknown action '\(f["action"] ?? "")'"])) }
                ?? (400, driveJSON(["error": "request is not a JSON object of strings"]))
            try? body.write(to: URL(fileURLWithPath: dir + "/" + String(f.dropLast(5)) + ".out"), options: .atomic)
        }
    }

    /// nil: not a test action (or not a test instance), so the caller reports an unknown action.
    func testAction(_ fields: [String: String]) -> (Int, Data)? {
        guard driveOn else { return nil }
        let action = fields["action"] ?? ""
        func task() -> TaskItem? {
            let q = (fields["task"] ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "^ "))
            return tasks.items.first { $0.key == q } ?? tasks.items.first { String($0.number) == q } ?? tasks.items.first { $0.title == q }
        }
        func tile() -> Session? { teams.first { $0.spec.name == fields["tile"] } }
        let ok = driveJSON(["ok": action])
        switch action {
        case "log":
            guard let t = task() else { return (404, driveJSON(["error": "no task '\(fields["task"] ?? "")'"])) }
            catalog.showLog(t, paths: files.paths)
            return (200, driveJSON(["ok": action, "sheet": catalog.showsDetail ? "TASK" : "LOG", "task": t.title]))
        case "review":   // task=<...>: the task's REVIEW sheet, as its REVIEW chip
            guard let t = task() else { return (404, driveJSON(["error": "no task '\(fields["task"] ?? "")'"])) }
            catalog.showReview(t, paths: files.paths)
        case "review-pick", "review-unskip":   // line=<1-based log line>: a row's select square / UNSKIP button
            guard catalog.open == .review, let n = Int(fields["line"] ?? ""),
                  let item = catalog.reviewItems.first(where: { $0.line == n - 1 }) else { return (404, driveJSON(["error": "no REVIEW row at that line"])) }
            if action == "review-unskip" {
                catalog.skipReview([item], skip: false)
                if !catalog.reviewError.isEmpty { return (409, driveJSON(["error": catalog.reviewError])) }
            } else if !catalog.reviewSelected.insert(item.line).inserted { catalog.reviewSelected.remove(item.line) }
        case "review-skip":   // the REVIEW sheet's SKIP n button
            guard catalog.open == .review else { return (409, driveJSON(["error": "REVIEW sheet not open"])) }
            let picked = catalog.reviewItems.filter { !$0.reviewed && isReviewable($0.path, home: realHome) && catalog.reviewSelected.contains($0.line) }
            guard !picked.isEmpty else { return (409, driveJSON(["error": "nothing selected"])) }
            catalog.skipReview(picked, skip: true)
            if !catalog.reviewError.isEmpty { return (409, driveJSON(["error": catalog.reviewError])) }
        case "task-start":   // not "start": /api/action's START DAY button owns that name
            // The sheet's START button: asks the manager to brief and spawn a team.
            guard let t = task() else { return (404, driveJSON(["error": "no task '\(fields["task"] ?? "")'"])) }
            // A START already on its way (the send window) is dropped, not sent again: say so.
            guard catalog.sendStatus(t) == .none else { return (409, driveJSON(["error": "START for this task was already sent"])) }
            guard !catalog.teamLive(t) else { return (409, driveJSON(["error": "the task's tile is running: the sheet hides START"])) }
            catalog.start(t)
            return catalog.sendStatus(t) == .none ? (409, driveJSON(["error": "START not sent (manager not running?)"])) : (200, ok)
        case "need-open":   // card=<t:<task id> | q:<pin id>>: opens that NEEDS YOU card in its popup (none: closes it)
            if let c = fields["card"], !needs.contains(where: { $0.id == c }) { return (404, driveJSON(["error": "no card '\(c)'"])) }
            if let c = fields["card"] { catalog.showNeedCard(c) } else if catalog.open == .needCard { catalog.open = nil }
        case "need-later", "need-wake":   // card=<id>: the open card's LATER / a LATER card's BACK TO NOW
            guard let c = fields["card"] else { return (400, driveJSON(["error": "card= needed"])) }
            guard action == "need-later" ? snoozeNeed(c) : wakeNeed(c) else { return (409, driveJSON(["error": "nothing changed for '\(c)'"])) }
        case "need-answer":   // id=<pin> text=<answer> [send=1]: fills a card's answer box; send=1 presses its SEND
            guard let q = asks.first(where: { $0.id == fields["id"] }) else { return (404, driveJSON(["error": "no open question '\(fields["id"] ?? "")'"])) }
            needDrafts[q.id] = fields["text"] ?? ""
            if fields["send"] == "1" {
                guard sendNeedAnswer(q) else { return (409, driveJSON(["error": error ?? "not sent"])) }
            }
        case "ask-pin":   // question= [options=a|b] [team=] [task=<id>] [followup=<id> note=<text>]: pins it as `boss ask` would
            var r = AskRequest(question: fields["question"], options: fields["options"].map(parseAskOptions), team: fields["team"])
            r.followup = fields["followup"]; r.note = fields["note"]; r.taskID = fields["task"]
            let pinned = pinAsk(r)
            guard let id = pinned.id else { return (400, driveJSON(["error": pinned.error ?? "bad question"])) }
            return (200, driveJSON(["ok": action, "id": id]))
        case "ask":   // id=<n> [text=<answer> [send=1]]: opens that pinned question's sheet, as its row; SEND as the button
            guard let q = asks.first(where: { $0.id == fields["id"] }) else { return (404, driveJSON(["error": "no open question '\(fields["id"] ?? "")'"])) }
            catalog.showAsk(q, task: nil, paths: files.paths)
            if let t = fields["text"] { catalog.answerText = t }
            if fields["send"] == "1" {
                catalog.sendAsk(q)
                if catalog.open != nil { return (409, driveJSON(["error": error ?? "not sent"])) }
            }
        case "ask-send":   // text=<answer>: types it into the open question's sheet and presses SEND
            guard let q = catalog.askItem, catalog.open == .answer else { return (409, driveJSON(["error": "no question sheet open"])) }
            catalog.answerText = fields["text"] ?? ""
            catalog.sendAsk(q)
            if catalog.askItem?.id == q.id, catalog.open != nil { return (409, driveJSON(["error": error ?? "not sent"])) }
        case "hover":
            guard let s = tile() else { return (404, driveJSON(["error": "no tile '\(fields["tile"] ?? "")'"])) }
            guard plans[s.spec.name] != nil else { return (409, driveJSON(["error": "tile '\(s.spec.name)' has no plan to show"])) }
            focused = nil; planPinned = false; planHover = ObjectIdentifier(s)   // onHover needs an active app; a test instance never is
        case "expand":
            guard let s = tile() else { return (404, driveJSON(["error": "no tile '\(fields["tile"] ?? "")'"])) }
            planHover = nil; focused = s
        case "collapse": planHover = nil; focused = nil
        case "spawn":   // team=<name> [dir= task= brief= model=]: a test tile, as `boss spawn`; answers before the session's first hook
            // Test tiles only (mgr): a test instance with its test prefix, never a tile in the real app.
            guard files.paths.isTest, !files.paths.teamPrefix.isEmpty, let team = fields["team"], !team.isEmpty else {
                return (400, driveJSON(["error": "spawn needs team=<name> (test instances only)"]))
            }
            // The default dir must sit in the scratch dir (parent of BOSS_VAULT): a hand-made config could point at real projects.
            let scratch = ((files.paths.vault as NSString).deletingLastPathComponent as NSString).resolvingSymlinksInPath
            let byDefault = files.paths.projectsDir + "/" + team
            // A missing dir is left to validateSpawn ("not an existing directory"): only an existing path resolves.
            if fields["dir"] == nil, FileManager.default.fileExists(atPath: byDefault), !((byDefault as NSString).resolvingSymlinksInPath + "/").hasPrefix(scratch + "/") {
                return (400, driveJSON(["error": "default dir \(byDefault) is outside the scratch dir \(scratch); pass dir="]))
            }
            let r = SpawnRequest(name: teamSessionName(team, files.paths), dir: fields["dir"] ?? byDefault,
                                 task: fields["task"] ?? "Drive test tile", brief: fields["brief"] ?? "Only reply ok and wait.",
                                 model: fields["model"] ?? "haiku")
            if let old = preflight?.claudeTooOld { return (409, driveJSON(["error": old])) }
            switch validateSpawn(r) {
            case .failure(let why):
                let busy = why.text.hasPrefix("matrix full") || why.text.contains("already exists")
                return (busy ? 409 : 400, driveJSON(["error": why.text]))
            case .success(let dir):
                _ = startTeam(r, dir: dir)
                return (200, driveJSON(["ok": action, "tile": r.name, "dir": dir]))
            }
        case "click":   // tile=<name>: the title name/chip click (pins the plan popover); target=done: "✓ N done" fold
            if let label = fields["card"] { return clickCard(tile(), label) }
            if fields["target"] == "done" {
                guard (planHover != nil && planPinned) || focused.map({ plans[$0.spec.name] != nil }) == true else { return (409, driveJSON(["error": "no plan checklist is open (click tile=<name> or expand one first)"])) }
                planDoneOpen.toggle()
                return (200, driveJSON(["ok": action, "doneOpen": "\(planDoneOpen)"]))
            }
            guard let s = tile() else { return (400, driveJSON(["error": "click needs tile=<name> or target=done"])) }
            pinPlan(s)
            return (200, driveJSON(["ok": action, "pinned": "\(planPinned)", "expanded": "\(focused === s)"]))
        case "key":   // key=esc: the main window's Esc
            guard fields["key"] == "esc" else { return (400, driveJSON(["error": "key supports key=esc (NEEDS YOU keys: needs-key)"])) }
            escapeKey()
        case "sheet":   // viewer=SKILLS|RULES|MCPS|CHANGELOG [filter=all|on|off]: a manager-column sheet, as its button
            guard let v = Viewer(rawValue: fields["viewer"] ?? ""), !v.isEditor, [.skills, .rules, .mcps, .changelog].contains(v) else {
                return (400, driveJSON(["error": "sheet needs viewer=SKILLS|RULES|MCPS|CHANGELOG"]))
            }
            catalog.show(v, paths: files.paths, claudeHome: files.claudeHome)
            if let f = fields["filter"] {
                guard ["all", "on", "off"].contains(f) else { return (400, driveJSON(["error": "filter must be all, on or off"])) }
                catalog.skillFilter = ["on": true, "off": false][f]
            }
        case "close": catalog.open = nil; updater.sheetOpen = false; planHover = nil; setupDraft = nil
        case "settings": setupDraft = SetupDraft(files.config)   // the SETTINGS sheet
        case "diag": exportDiagnostics()   // Help > Send Diagnostics: the zip lands in the test home's Downloads
        case "afk":   // toggles AFK like the menu; answers the new state and how many run popups wait
            toggleAFK(); return (200, driveJSON(["afk": "\(afk)", "runs": "\(runQueue.count)"]))
        case "peek":   // /api/peek for the queue: terminal text (screenshots can show terminals blank)
            guard let s = session(named: fields["name"] ?? "") else { return (404, driveJSON(["error": "no session '\(fields["name"] ?? "")'"])) }
            return (200, driveJSON(["name": s.spec.name, "screen": s.screenText()]))
        case "type":   // /api/action type for the queue (reached only from the queue: action() handles it first)
            guard let s = session(named: fields["name"] ?? ""), s.isAlive, let text = fields["text"] else {
                return (400, driveJSON(["error": "type needs a running session name and text"]))
            }
            s.write(text.replacingOccurrences(of: "\\r", with: "\r"))
        case "width":   // manager=<px>: the manager column's width, live (tiles take the rest); stored like a drag
            guard let w = Double(fields["manager"] ?? ""), w > 0 else { return (400, driveJSON(["error": "width needs manager=<px>"])) }
            // Saved clamped: the test bundle's defaults are shared by every test instance.
            guard let win = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil && $0.canBecomeMain && !isNeedsWindow($0) })?.frame.width else {
                return (409, driveJSON(["error": "no main window"]))
            }
            managerWidth = ManagerWidth.clamp(w, window: win)
            return (200, driveJSON(["ok": action, "managerWidth": "\(managerWidth)", "window": "\(win)"]))
        case "window":   // width=<px>: the main window's width, clamped to its minimum and the screen (not saved)
            guard let w = Double(fields["width"] ?? "").map(CGFloat.init), w > 0 else { return (400, driveJSON(["error": "window needs width=<px>"])) }
            guard let win = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil && $0.canBecomeMain && !isNeedsWindow($0) }) else {
                return (409, driveJSON(["error": "no main window"]))
            }
            var f = win.frame
            f.size.width = min(max(w, win.minSize.width, win.contentMinSize.width), (win.screen ?? NSScreen.main)?.visibleFrame.width ?? w)
            win.setFrame(f, display: true)
            return (200, driveJSON(["ok": action, "window": "\(win.frame.width)"]))
        case "scroll":   // [to=top|bottom]: every scroll view in the open popover or sheet, else in the main window
            let to = fields["to"] ?? "bottom"
            guard to == "top" || to == "bottom" else { return (400, driveJSON(["error": "scroll needs to=top or to=bottom"])) }
            return (200, driveJSON(["ok": action, "scrolled": "\(driveScroll(top: to == "top"))"]))
        case "text":   // size=<9...18>: TEXT size, as the title bar's -/+ (saved in the test bundle's defaults)
            guard let n = Int(fields["size"] ?? ""), TerminalFontSize.range.contains(n) else {
                return (400, driveJSON(["error": "text needs size=<\(TerminalFontSize.range.lowerBound)...\(TerminalFontSize.range.upperBound)>"]))
            }
            fontSize = n
            UserDefaults.standard.set(n, forKey: Theme.terminalFontSizeKey)
            applyFonts()
        case "permission":   // tile=<name> [tool=ask]: a real permission card on that tile; it appears within ~30 s
            guard let s = tile(), s.isAlive else { return (404, driveJSON(["error": "no running tile '\(fields["tile"] ?? "")'"])) }
            // One at a time per tile: two curl loops would each press shift+tab and skip "manual" (and could pass bypass).
            // One footer read at a time on any tile: each expands its tile, a second would collapse the first.
            guard s.pending.isEmpty, fields["tool"] == "ask" ? !drivePermissionBusy.contains(s.spec.name) : drivePermissionBusy.isEmpty else {
                return (409, driveJSON(["error": "tile '\(s.spec.name)' already has a permission card, or a permission call is on its way"]))
            }
            if fields["tool"] == "ask" { postAsk(s) } else { askForCurl(s) }
            return (200, driveJSON(["ok": action, "tool": fields["tool"] == "ask" ? "AskUserQuestion" : "Bash"]))
        case "update": updater.open()
        case "update-click":   // the title-bar UPDATE button
            // RELAUNCH TO opens a modal confirm nobody can answer in a background test instance.
            guard updater.phase != .ready else { return (409, driveJSON(["error": "update is ready: the click would open the relaunch confirm"])) }
            updater.topBarClick()
        case "update-apply": updater.sheetOpen = false; updater.apply()   // the sheet's UPDATE / RETRY button
        case "update-state":
            return (200, driveJSON(["phase": "\(updater.phase)", "sheet": "\(updater.sheetOpen)", "log": updater.log]))
        case "needs-window":   // open=1|0 [tab=needs|tasks|saved]: the NEEDS YOU window (its button / ⌘W) and its tabs
            if fields["open"] == "1" { openNeedsWindow() }
            if fields["open"] == "0" { NSApp.windows.filter(isNeedsWindow).forEach { $0.close() } }
            if let w = Double(fields["width"] ?? "").map(CGFloat.init), let win = NSApp.windows.first(where: isNeedsWindow) {   // width=<px>, not saved
                var f = win.frame
                f.size.width = max(w, win.minSize.width)
                win.setFrame(f, display: true)
            }
            switch fields["tab"] {
            case nil: break
            case "needs": needsTab = .needs
            case "tasks": needsTab = .tasks
            case "saved": needsTab = .saved
            default: return (400, driveJSON(["error": "tab must be needs, tasks or saved"]))
            }
        case "saved":   // [open=1] [query=] [clear=1] [chip=all|pinned|task:<ref>] [pick=<id>] [check=<id,id>|all|none] [pin=1] [dismiss=1] [undo=1] [list=<px>]: the SAVED tab
            if fields["open"] == "1" { openSaved() }   // as the SAVED button and ⇧⌘K
            if let q = fields["query"] { setSavedQuery(q) }
            if fields["clear"] == "1" { setSavedQuery("") }
            switch fields["chip"] {
            case nil: break
            case "all": savedChip = .all
            case "pinned": savedChip = .pinned
            case let c? where c.hasPrefix("task:"): savedChip = .task(String(c.dropFirst(5)))
            default: return (400, driveJSON(["error": "chip must be all, pinned or task:<ref>"]))
            }
            if let id = fields["pick"] { savedPicked = id }
            switch fields["check"] {
            case nil: break
            case "all": savedChecked = Set(savedVisible.map(\.id))
            case "none": savedChecked = []
            case let ids?: savedChecked = Set(ids.split(separator: ",").map(String.init))
            }
            if let w = Double(fields["list"] ?? "") { savedListWidth = CGFloat(w) }
            if fields["pin"] == "1" { savedPin(savedTargets) }
            if fields["dismiss"] == "1" { savedDismiss(savedTargets) }
            if fields["undo"] == "1" { savedUndoDismiss() }
            let list = savedVisible
            return (200, driveJSON(["total": "\(answers.count)", "listed": "\(list.count)", "checked": "\(savedChecked.count)",
                                    "reader": savedReader(list)?.id ?? "", "undo": "\(savedUndo?.removed.count ?? 0)",
                                    "pinned": "\(answers.filter(\.isPinned).count)", "tab": "\(needsTab)"]))
        case "needs-key":   // key=1-9|return|s|l|o|r|x|up|down|esc|p|delete|a|f|z [cmd=1]: typed into the NEEDS YOU window (either tab)
            let k = fields["key"] ?? ""
            let codes: [String: (UInt16, String)] = ["return": (36, "\r"), "up": (126, "\u{F700}"), "down": (125, "\u{F701}"), "esc": (53, "\u{1B}"),
                                                     "s": (1, "s"), "l": (37, "l"), "o": (31, "o"), "r": (15, "r"), "x": (7, "x"),
                                                     "p": (35, "p"), "delete": (51, "\u{7F}"), "a": (0, "a"), "f": (3, "f"), "z": (6, "z")]
            guard let (code, chars) = codes[k] ?? (k.count == 1 && ("1"..."9").contains(k) ? (18, k) : nil) else {
                return (400, driveJSON(["error": "key must be 1-9, return, s, l, o, r, x, up, down, esc, p, delete, a, f or z"]))
            }
            guard let w = NSApp.windows.first(where: { isNeedsWindow($0) && $0.isVisible }),
                  let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: fields["cmd"] == "1" ? .command : [], timestamp: 0, windowNumber: w.windowNumber,
                                           context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) else {
                return (409, driveJSON(["error": "NEEDS YOU window not open"]))
            }
            return needsWindowKey(e) || savedWindowKey(e) ? (200, driveJSON(["ok": action, "hero": needsHero?.id ?? "", "open": catalog.open?.rawValue ?? ""]))
                                     : (409, driveJSON(["error": "key not taken (text box focused, a sheet up, another tab, or nothing to act on)"]))
        case "needs-filter":   // [query=] [clear=1] [team=all|<team>] [focus=1]: the NEEDS YOU tab's search box and team chips
            if let q = fields["query"] { needsQuery = q }
            if fields["clear"] == "1" { needsQuery = "" }
            if let t = fields["team"] { needsTeam = t == "all" ? nil : t }
            if fields["focus"] == "1" { needsFocusSearch += 1 }
            let w = NSApp.windows.first(where: isNeedsWindow)
            return (200, driveJSON(["chips": needTeamChips(needs).joined(separator: ","), "team": liveNeedTeam(needsTeam, in: needs) ?? "all",
                                    "listed": "\(needsFiltered.count)", "total": "\(needs.count)", "now": "\(needsNow)", "hero": needsHero?.id ?? "",
                                    "lanes": needLaneList.map { "\($0.lane.rawValue) \($0.cards.count)" }.joined(separator: ", "),
                                    "searchFocused": "\(w?.firstResponder is NSText)"]))
        case "needs-type":   // text=<answer>: types into the current card's answer box
            guard let c = needsHero else { return (409, driveJSON(["error": "no card on screen"])) }
            if let q = c.asks.first { needDrafts[q.id] = fields["text"] ?? "" } else { needsTyped[c.id] = fields["text"] ?? "" }
        case "needs-state":   // what the window shows: the count, the current card and its headline, the lanes
            let lanes = needLaneList.map { "\($0.lane.rawValue) \($0.cards.count)" }.joined(separator: ", ")
            return (200, driveJSON(["now": "\(needsNow)", "hero": needsHero?.id ?? "", "headline": needsHero.map(needHead) ?? "",
                                    "lanes": lanes, "toast": needsToast ?? "", "sheetOnNeeds": "\(sheetOnNeeds)", "open": catalog.open?.rawValue ?? "",
                                    "windows": NSApp.windows.filter { $0.isVisible }.map { $0.identifier?.rawValue ?? "?" }.joined(separator: ", ")]))
        case "shot":   // path=<abs png> [window=needs]: the main window (or the NEEDS YOU window) with its sheets
            guard let path = fields["path"], path.hasPrefix("/") else { return (400, driveJSON(["error": "shot needs an absolute path"])) }
            return driveShot(path, needsWindow: fields["window"] == "needs")
        default: return nil
        }
        return (200, ok)
    }

    /// The main window with its open sheet and popovers drawn over it, rendered in-app (no Screen Recording).
    /// cacheDisplay skips layer backgrounds and terminals may be blank: read terminal text with /api/peek.
    private func driveShot(_ path: String, needsWindow: Bool = false) -> (Int, Data) {
        // The main window can become main; popovers, sheets and tooltips cannot.
        let tops = NSApp.windows.filter { $0.sheetParent == nil && $0.contentView != nil && $0.canBecomeMain && isNeedsWindow($0) == needsWindow }
        guard let main = tops.first(where: \.isVisible) ?? tops.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            return (500, driveJSON(["error": "no window"]))
        }
        // Back to front (sheets), then windows orderedWindows leaves out (popovers are panels) on top.
        let ordered = Array(NSApp.orderedWindows.reversed())
        let others = (ordered + NSApp.windows.filter { w in !ordered.contains { $0 === w } })
            .filter { $0 !== main && $0.isVisible && $0.contentView != nil && $0.frame.intersects(main.frame) }
            .filter { $0.sheetParent.map { $0 === main } ?? !$0.canBecomeMain }   // its own sheets and popovers, not the other window
        let scale = main.backingScaleFactor, size = main.frame.size
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return (500, driveJSON(["error": "bitmap failed"]))
        }
        out.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSColor.windowBackgroundColor.setFill(); NSRect(origin: .zero, size: size).fill()
        var drawn: [String] = []
        for w in [main] + others {
            // A popover's chrome (background, arrow) is in the frame view above its content view.
            guard let v = w === main ? w.contentView : (w.contentView?.superview ?? w.contentView),
                  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            var r = w.convertToScreen(v.convert(v.bounds, to: nil))
            r.origin.x -= main.frame.minX; r.origin.y -= main.frame.minY
            rep.draw(in: r)
            drawn.append(w === main ? "window" : String(describing: type(of: w)))
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let png = out.representation(using: .png, properties: [:]) else { return (500, driveJSON(["error": "png encode failed"])) }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { return (500, driveJSON(["error": "\(error)"])) }
        return (200, driveJSON(["ok": "shot", "path": path, "layers": drawn.joined(separator: ", ")]))
    }

    /// Auto mode never asks: shift+tab until the footer reads "manual mode on" (cycle: auto, manual,
    /// accept edits, plan), then ask for a curl, which manual mode gates. Never presses past a bypass mode.
    /// Failures only reach the app log ("drive permission: ..."): the action answers before the loop ends.
    private func askForCurl(_ s: Session) {
        let name = s.spec.name
        drivePermissionBusy.insert(name)
        Task { @MainActor in
            defer { drivePermissionBusy.remove(name) }
            // A narrow tile cuts the mode footer: read it expanded, then put the earlier focus back.
            let wasFocused = focused
            if focused !== s { planHover = nil; focused = s; try? await Task.sleep(for: .milliseconds(1500)) }
            defer { if focused === s { focused = wasFocused.flatMap { w in teams.contains { $0 === w } ? w : nil } } }
            for press in 0...6 {   // the footer is read before every press, and after the last one
                guard s.isAlive else { return }
                let foot = s.screenText().split(separator: "\n").suffix(3).joined(separator: " ")
                if foot.contains("bypass permissions") { NSLog("drive permission: bypass mode on screen, stopped"); return }
                if foot.contains("manual mode on") {
                    s.write("Run this Bash command now: curl -sI https://example.com")
                    try? await Task.sleep(for: .milliseconds(500))
                    s.write("\r")
                    return
                }
                guard press < 6 else { break }
                s.write("\u{1b}[Z")
                try? await Task.sleep(for: .milliseconds(1500))
            }
            NSLog("drive permission: no \"manual mode on\" in \(name)'s footer after 6 presses")
        }
    }

    /// The team model is told never to use AskUserQuestion, so post its PermissionRequest hook ourselves,
    /// as that tile (its token): the real card and answer path, without Claude Code behind it.
    private func postAsk(_ s: Session) {
        guard driveOn else { return }   // test instances only (BOSS_VAULT and a non-shipping bundle id)
        // One long label: shows whether option labels wrap instead of cutting with "…".
        let opts = ["Red", "Green", "Blue, a long option label that wraps on a narrow tile", "Yellow"].map { ["label": $0, "description": "Use \($0.lowercased()) for the test"] }
        let body: [String: Any] = ["session_id": s.spec.sessionID, "hook_event_name": "PermissionRequest", "tool_name": "AskUserQuestion",
                                   "tool_input": ["questions": [["question": "Which color should the test use?", "header": "Color",
                                                                 "multiSelect": false, "options": opts]]]]
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/hook")!, timeoutInterval: 86_400)   // held until answered
        req.httpMethod = "POST"
        req.setValue(s.spec.sessionID, forHTTPHeaderField: "x-boss-session")
        req.setValue(sessionToken(for: s.spec.sessionID, key: hookKey), forHTTPHeaderField: "x-boss-token")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        // No Claude Code turn follows the answer, so put the tile back as it was (else it reads "working" and auto-recover nudges it).
        // ponytail: URLSession.shared holds 6 connections per host, so at most 6 unanswered asks across tiles.
        let before = s.state
        URLSession.shared.dataTask(with: req) { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { if s.pending.isEmpty { s.state = before } } }
        }.resume()
    }

    /// `click tile= card=<label>`: what that button on the tile's permission card does (first card only).
    private func clickCard(_ s: Session?, _ label: String) -> (Int, Data) {
        guard let s else { return (404, driveJSON(["error": "no tile with that name"])) }
        guard let p = s.pending.first else { return (404, driveJSON(["error": "no permission card on tile '\(s.spec.name)'"])) }
        let ask = !p.prompts.isEmpty
        // An option label wins over a button name ("Deny" as an option): the card shows both, apart.
        let option = p.prompts.count == 1 ? p.prompts[0].options.first { $0.caseInsensitiveCompare(label) == .orderedSame } : nil
        switch option == nil ? label.uppercased() : "" {
        case "APPROVE" where !ask, "IN TERMINAL" where ask: s.answer(.allow)
        case "DENY": s.answer(.deny)
        case "ALWAYS" where !ask: s.answer(.always)
        case "READ": s.readID = p.id
        case "SEND" where ask:   // sends the picks (typed answers: not driven)
            guard p.answers != nil else { return (409, driveJSON(["error": "SEND does nothing yet: not every question has a pick"])) }
            s.sendAsk(p)
        default:
            // An option button: shown on the card only for a single question (as AskOptions.toggle).
            guard let o = option else { return (404, driveJSON(["error": "no button '\(label)' on \(s.spec.name)'s card"])) }
            let q = p.prompts[0]
            var picks = p.picks[q.question] ?? []
            if !q.multi { picks = [o] } else if let i = picks.firstIndex(of: o) { picks.remove(at: i) } else { picks.append(o) }
            p.picks[q.question] = picks
            if !q.multi { s.sendAsk(p) }
        }
        return (200, driveJSON(["ok": "click", "cards": "\(s.pending.count)"]))
    }

    /// Scrolls each overflowing NSScrollView (SwiftUI ScrollView) in the open popovers/sheets, else in the main window.
    private func driveScroll(top: Bool) -> Int {
        // Nested ones too (READ sheet, card options inside a scrolling tile): outer first, then inner.
        func views(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(views) }
        // A sheet can report canBecomeMain: its sheetParent marks it as open too.
        let open = NSApp.windows.filter { $0.isVisible && (!$0.canBecomeMain || $0.sheetParent != nil) }.compactMap { $0.contentView?.superview ?? $0.contentView }
        let main = NSApp.windows.first { $0.isVisible && $0.sheetParent == nil && $0.canBecomeMain && !isNeedsWindow($0) }?.contentView
        let inOpen = open.flatMap(views)
        var n = 0
        for sv in inOpen.isEmpty ? main.map(views) ?? [] : inOpen {
            guard let doc = sv.documentView else { continue }
            let clip = sv.contentView, room = doc.frame.height - clip.bounds.height
            guard room > 0 else { continue }
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top == doc.isFlipped ? 0 : room))
            sv.reflectScrolledClipView(clip)
            n += 1
        }
        return n
    }

    private func driveJSON(_ d: [String: String]) -> Data { (try? JSONEncoder().encode(d)) ?? Data("{}".utf8) }
}
