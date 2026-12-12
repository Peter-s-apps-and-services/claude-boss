import AppKit
import SwiftUI
import BossCore

/// The NEEDS YOU window: one card at a time, big, with
/// its options numbered, and the queue beside it. Opened only by the NEEDS YOU button in the manager
/// column; a new pin turns that button red and joins the queue, it never pops the window up.
let needsWindowID = "needs"

/// SwiftUI names a Window scene's NSWindow after its id ("needs-AppWindow-1").
@MainActor func isNeedsWindow(_ w: NSWindow) -> Bool { w.identifier?.rawValue.hasPrefix(needsWindowID) == true }

enum NeedsTab { case needs, tasks, saved }

extension Store {
    /// The queue in lane order (ANSWER NOW, MAIL, ASKS YOU, TO READ, LATER, ON HOLD, WAITING ON OTHERS).
    /// Under the search and the team chip, which only the window has (the button's count never filters).
    var needLaneList: [(lane: NeedLane, cards: [NeedCard])] {
        let d = Date()
        return needLanes(needsFiltered, snoozed: { self.isSnoozed($0, now: d) }, skipped: needsSkipped)
    }
    var needsFiltered: [NeedCard] { filterNeeds(needs, query: needsQuery, team: needsTeam, headline: needHead) }
    /// The search or a team chip narrows the queue (a chip whose cards are gone counts as ALL).
    var needsFiltering: Bool {
        !needsQuery.trimmingCharacters(in: .whitespaces).isEmpty || liveNeedTeam(needsTeam, in: needs) != nil
    }
    /// The NEEDS YOU button's number: cards in the now lanes (not LATER, ON HOLD or others).
    var needsNow: Int {
        let d = Date()
        return needsNowCount(needs, snoozed: { self.isSnoozed($0, now: d) })
    }
    /// The card on screen: the one picked in the queue, else the first now card.
    var needsHero: NeedCard? {
        let lanes = needLaneList
        if let id = needsCurrent, let c = lanes.lazy.flatMap(\.cards).first(where: { $0.id == id }) { return c }
        // a filter can leave only LATER / ON HOLD / others cards: show the first of those rather than nothing
        return lanes.first { $0.lane.isNow }?.cards.first ?? (needsFiltering ? lanes.first?.cards.first : nil)
    }
    func needHead(_ c: NeedCard) -> String {
        needHeadline(c, reviewNote: c.team.flatMap { reviewNotes[$0] }, user: files.paths.user)
    }

    /// S / L / RESUME / SENT ANSWER: the next now card after `c` (wrapping), computed before `c` moves.
    private func advance(from c: NeedCard) {
        let d = Date()
        let now = needLaneList.filter(\.lane.isNow).flatMap(\.cards)
        let i = now.firstIndex { $0.id == c.id } ?? -1
        needsCurrent = now.dropFirst(i + 1).first?.id ?? now.first { $0.id != c.id && !isSnoozed($0, now: d) }?.id
        needsMoved += 1
    }

    /// 1-9: picks that option of the card's first question (fills its answer box, as a click does).
    @discardableResult func needsPick(_ n: Int) -> Bool {
        guard let q = needsHero?.asks.first, q.options.indices.contains(n) else { return false }
        needDrafts[q.id] = splitOption(q.options[n]).label
        return true
    }

    /// ⏎: SEND the picked or typed answer (a question), ANSWER the [?] (typed; empty opens the ANSWER sheet),
    /// or OPEN DOC (the REVIEW sheet). True when something happened.
    @discardableResult func needsSend() -> Bool {
        guard let c = needsHero else { return false }
        let mgr = files.paths.managerName
        if let q = c.asks.first {
            let text = typedAnswer(needDrafts[q.id] ?? "") ?? ""
            guard sendNeedAnswer(q) else { return false }
            needsToast = String(localized: "“\(needCut(text, 60))” went to \(mgr): \(needCut(c.title, 60))")
            needsCurrent = nil   // the card's next question, or the next card
            needsMoved += 1
            return true
        }
        guard let t = c.task else { return false }
        if c.blocked {
            guard let text = typedAnswer(needsTyped[c.id] ?? "") else {
                guard catalog.open == nil else { return false }   // one sheet at a time, in either window
                catalog.showAnswer(t, paths: files.paths); sheetOnNeeds = true; return true
            }
            guard catalog.sendStatus(t) == .none else { return false }   // one already on its way
            guard catalog.open == nil else { return false }   // answerText is an open sheet's draft: never overwrite it
            catalog.answerText = text
            catalog.sendAnswer(t)
            guard catalog.sendStatus(t) != .none else { return false }   // manager not running: the draft stays
            needsTyped[c.id] = nil
            needsToast = String(localized: "“\(needCut(text, 60))” went to \(mgr): \(needCut(c.title, 60))")
            advance(from: c)   // it stays [?] until mgr acts on it
            return true
        }
        if c.docs > 0, catalog.open == nil { catalog.showReview(t, paths: files.paths); sheetOnNeeds = true; return true }
        return false
    }

    /// S: leave the card as it is; it goes to the end of its lane for this run of the app.
    func needsSkip() {
        guard let c = needsHero else { return }
        advance(from: c)
        needsSkipped.removeAll { $0 == c.id }
        needsSkipped.append(c.id)
        needsToast = nil
    }

    /// L: LATER (until 09:00, or news on the card); on a LATER card, back to now.
    @discardableResult func needsLater() -> Bool {
        guard let c = needsHero, c.onUser else { return false }
        if isSnoozed(c) { needsToast = nil; return wakeNeed(c.id) }
        let was = needsCurrent
        advance(from: c)
        needsToast = nil
        if snoozeNeed(c.id) { return true }
        needsCurrent = was
        return false
    }

    /// O: the whole card in the card popup (every question, the [?] strip, REVIEW, OPEN LOG).
    func needsOpenCard() {
        guard let c = needsHero, catalog.open == nil else { return }   // one sheet at a time, in either window
        catalog.showNeedCard(c.id)
        sheetOnNeeds = true   // also when no window is key (a background test instance)
    }

    /// R: RESUME on a [?] card.
    @discardableResult func needsResume() -> Bool {
        guard let c = needsHero, c.blocked || c.waitingOn != nil, let t = c.task, t.status == .waiting, catalog.resume(t) else { return false }
        needsToast = String(localized: "RESUME went to \(files.paths.managerName): \(needCut(c.title, 60))")
        advance(from: c)
        return true
    }

    /// X: ticks the card's first open document in its team log, as REVIEWED in the REVIEW sheet.
    @discardableResult func needsReviewed() -> Bool {
        guard let c = needsHero, c.docs > 0, let t = c.task,
              case .text(let path, let text) = loadTaskLog(t, files.paths), path.hasPrefix(files.paths.logs + "/"),
              let item = parseReview(text, user: files.paths.user, home: realHome).first(where: {
                  isReviewable($0.path, home: realHome) && countsTowardReview($0, taskDone: t.status == .cancelled, user: files.paths.user)
              }) else { return false }
        // In place, not an atomic rename: a team's concurrent `>>` append survives (Q27).
        guard (try? rewriteInPlace(path, { BossCore.markReviewed($0, item) })) == true else { return false }
        needsToast = String(localized: "Ticked \((item.path as NSString).lastPathComponent) as reviewed")
        scanReviews()
        return true
    }

    /// ↑ / ↓: the previous / next card in the queue (every lane).
    func needsMove(_ step: Int) {
        let all = needLaneList.flatMap(\.cards)
        guard !all.isEmpty else { return }
        let i = needsHero.flatMap { h in all.firstIndex { $0.id == h.id } } ?? -1
        needsCurrent = all[max(0, min(all.count - 1, i + step))].id
        needsMoved += 1
    }

    /// Keys in the NEEDS YOU window, from the app's keyDown monitor: ⌘F search, 1-9 pick, ⏎ send / answer / open doc,
    /// S skip, L later, O open card, R resume, X reviewed, ↑↓ move. Not while a text box has the keyboard
    /// (Esc gives it back) or a sheet is up. True when the key was used.
    func needsWindowKey(_ e: NSEvent) -> Bool {
        guard let w = e.window, isNeedsWindow(w), w.attachedSheet == nil, needsTab == .needs else { return false }
        if e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
           e.charactersIgnoringModifiers?.lowercased() == "f" { needsFocusSearch += 1; return true }
        if w.firstResponder is NSText {
            guard e.keyCode == 53 else { return false }   // Esc: out of the text box, so the keys work again
            w.makeFirstResponder(nil)
            return true
        }
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        switch e.keyCode {
        case 36, 76: return needsSend()
        case 125: needsMove(1); return true
        case 126: needsMove(-1); return true
        default: break
        }
        switch e.charactersIgnoringModifiers?.lowercased() ?? "" {
        case let k where k.count == 1 && ("1"..."9").contains(k): return needsPick(Int(k)! - 1)
        case "s": needsSkip(); return true
        case "l": return needsLater()
        case "o": needsOpenCard(); return true
        case "r": return needsResume()
        case "x": return needsReviewed()
        default: return false
        }
    }
}

extension View {
    /// A sheet's fixed size on the main window; on the NEEDS YOU window (640 x 460 at its smallest)
    /// clamped to that window, so the sheet's buttons stay on screen.
    @MainActor func sheetFrame(_ w: CGFloat, _ h: CGFloat) -> some View {
        let f = BossApp.store.sheetOnNeeds ? NSApp.windows.first(where: isNeedsWindow)?.frame.size : nil
        return frame(width: f.map { min(w, max(320, $0.width - 40)) } ?? w, height: f.map { min(h, max(320, $0.height - 60)) } ?? h)
    }
}

/// The manager column's NEEDS YOU button: the now count, red while it is above 0.
struct NeedsButton: View {
    let store: Store
    /// Only the number, for a manager column too narrow for "NEEDS YOU n".
    var compact = false

    var body: some View {
        let n = store.needsNow
        Button {
            if !(store.sheetOnNeeds && store.catalog.open != nil) { store.needsTab = .needs }   // never swap the tab under a sheet
            store.openNeedsWindow()
        } label: {
            Text(compact ? "\(n)" : "NEEDS YOU \(n)").font(Theme.mono(11, .heavy)).lineLimit(1).fixedSize()
                .padding(.horizontal, 6).frame(height: 20)
                .foregroundStyle(n > 0 ? Theme.paper : Theme.ink)
                .background(n > 0 ? Theme.accent : Theme.paper)
                .overlay(Rectangle().strokeBorder(n > 0 ? Theme.accent : Theme.border, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open the NEEDS YOU window: one question at a time, the rest queued beside it")
        .accessibilityLabel("NEEDS YOU")
        .accessibilityValue(n > 0 ? "\(n) waiting on you" : "nothing waiting")
    }
}

/// The manager column's SAVED button, beside NEEDS YOU: opens the window on SAVED. Never red:
/// saved answers never wait on Alex.
struct SavedButton: View {
    let store: Store
    /// "SAVED n"; false: only "SAVED", for a manager column too narrow for both buttons in full.
    var count = true

    var body: some View {
        Button { store.openSaved() } label: {
            (count ? Text("SAVED \(store.answers.count)") : Text(verbatim: "SAVED")).font(Theme.mono(11, .heavy)).lineLimit(1).fixedSize()
                .padding(.horizontal, 6).frame(height: 20)
                .foregroundStyle(Theme.ink).background(Theme.paper)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open the answers \(store.files.paths.managerName) saved for you (⇧⌘K)")
        .accessibilityLabel("Saved answers")
        .accessibilityValue("\(store.answers.count)")
    }
}

struct NeedsWindowView: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            tabs
            switch store.needsTab {
            case .needs: NeedsQueueView(store: store)
            case .tasks: TaskList(store: store).disabled(store.catalog.open != nil)   // one sheet at a time, in either window
            case .saved: SavedView(store: store)
            }
        }
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        // Catalog sheets opened from this window (OPEN CARD, REVIEW, ANSWER…, a task's log) show here.
        .sheet(item: Binding(get: { store.sheetOnNeeds ? store.catalog.open : nil }, set: { store.catalog.open = $0 })) { v in
            if v == .needCard { NeedCardSheet(store: store) } else { CatalogSheet(catalog: store.catalog, viewer: v) }
        }
        .onAppear { releaseKeys() }
        // The card on screen stays until Alex moves on: a new pin joins the queue, it never swaps the card under his typing.
        // Also when the search or a chip hides the card he was on: the card now shown is the one that stays.
        .onChange(of: store.needsHero?.id, initial: true) { _, id in
            guard let id, store.needsCurrent != id else { return }
            if store.needsCurrent == nil || !store.needLaneList.contains(where: { $0.cards.contains { $0.id == store.needsCurrent } }) { store.needsCurrent = id }
        }
        // A team chip whose cards are all gone goes back to ALL for good, so it never turns itself on when that team pins again.
        .onChange(of: liveNeedTeam(store.needsTeam, in: store.needs), initial: true) { _, live in if live == nil { store.needsTeam = nil } }
        .onChange(of: store.needsMoved) { _, _ in releaseKeys() }   // he moved on: the keys work again
    }

    /// A new window (or card) focuses its first text box, which would eat 1-4 / S / L: give the keys to the window.
    private func releaseKeys() {
        DispatchQueue.main.async {
            guard let w = NSApp.windows.first(where: isNeedsWindow), w.firstResponder is NSText else { return }
            w.makeFirstResponder(nil)
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            tab("NEEDS YOU \(store.needsNow)", .needs, red: store.needsNow > 0)
            Rectangle().fill(Theme.border).frame(width: Theme.line)
            tab("TASKS \(store.tasks.items.count)", .tasks, red: false)
            Rectangle().fill(Theme.border).frame(width: Theme.line)
            tab("SAVED \(store.answers.count)", .saved, red: false)
        }
        .frame(height: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func tab(_ title: LocalizedStringKey, _ t: NeedsTab, red: Bool) -> some View {
        let on = store.needsTab == t
        return Button { store.needsTab = t } label: {
            Text(title).font(Theme.mono(12, .heavy)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(on ? Theme.paper : red ? Theme.accent : Theme.ink)
                .background(on ? (red ? Theme.accent : Theme.ink) : Theme.paper, ignoresSafeAreaEdges: [])   // not up under the title bar
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// NEEDS YOU tab of the window: lane counts, the current card (hero) and UP NEXT beside it (below it under 800 pt).
private struct NeedsQueueView: View {
    let store: Store

    var body: some View {
        let lanes = store.needLaneList
        let hero = store.needsHero
        VStack(spacing: 0) {
            NeedsTopBar(store: store)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(lanes, id: \.lane) { l in
                        Text(verbatim: "\(String(localized: String.LocalizationValue(l.lane.rawValue))) \(l.cards.count)")
                            .font(Theme.mono(11, .bold)).foregroundStyle(l.lane.isNow ? Theme.ink : Theme.mute)
                    }
                    if store.needsFiltering {   // how much the search / chip hides
                        Text(verbatim: String(localized: "\(lanes.reduce(0) { $0 + $1.cards.count }) OF \(store.needs.count) CARDS"))
                            .font(Theme.mono(11, .bold)).foregroundStyle(Theme.mute)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 26)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
            GeometryReader { geo in
                if geo.size.width >= 800 {
                    HStack(spacing: 0) {
                        ScrollView { NeedsHero(store: store, card: hero).themedScroller() }
                        Rectangle().fill(Theme.border).frame(width: Theme.line)
                        ScrollView { NeedsUpNext(store: store, lanes: lanes, hero: hero).themedScroller() }
                            .frame(width: min(400, geo.size.width * 0.38))
                    }
                } else {
                    // Narrow: the card keeps the room (its answer box and buttons stay in view), the queue gets a strip.
                    VStack(spacing: 0) {
                        ScrollView { NeedsHero(store: store, card: hero).themedScroller() }
                        Rectangle().fill(Theme.border).frame(height: Theme.line)
                        ScrollView { NeedsUpNext(store: store, lanes: lanes, hero: hero).themedScroller() }
                            .frame(height: min(220, geo.size.height * 0.3))
                    }
                }
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            Text(footer(hero)).font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }

    private func footer(_ c: NeedCard?) -> LocalizedStringKey {
        guard let c else { return "⌘F search · ⌘W close" }
        let keys: LocalizedStringKey
        switch c.kind {
        case .decide?, .mail?: keys = "1-9 pick · ⏎ send"
        case .blocked?: keys = "type, then ⏎ answer · R resume"
        case .review?: keys = "⏎ open doc · X reviewed"
        case nil: keys = "R resume"
        }
        return "⌘F search · \(Text(keys)) · S skip · L later (09:00) · O open card · ↑↓ move · Esc leaves a text box · ⌘W close"
    }
}

/// Search box (⌘F) and team chips over the queue: ALL, one per team, then MAIL and MGR (pins with no team).
/// The same SearchBox and FilterChip as SAVED.
private struct NeedsTopBar: View {
    let store: Store

    var body: some View {
        let team = liveNeedTeam(store.needsTeam, in: store.needs)
        HStack(spacing: 10) {
            SearchBox(text: Binding(get: { store.needsQuery }, set: { store.needsQuery = $0 }),
                      prompt: store.needs.isEmpty ? "Search cards" : "Search \(store.needs.count) cards",
                      label: "Search NEEDS YOU", focus: store.needsFocusSearch)
                .frame(width: 260)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    FilterChip(title: "ALL", on: team == nil) { store.needsTeam = nil }
                    ForEach(needTeamChips(store.needs), id: \.self) { t in
                        FilterChip(title: LocalizedStringKey(stringLiteral: t), verbatim: t.uppercased(), on: team == t) {
                            store.needsTeam = team == t ? nil : t
                        }
                        .help(t == "MGR" ? String(localized: "Pins from \(store.files.paths.managerName) with no team") : t == "MAIL" ? String(localized: "Email pins") : t)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }
}

/// The current card, big: kind and position, the question in full, numbered options, an answer box and its buttons.
private struct NeedsHero: View {
    let store: Store
    let card: NeedCard?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t = store.needsToast {
                HStack(spacing: 8) {
                    Text(verbatim: "✓").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.paper)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.ink)
                    Text(verbatim: t).font(Theme.prose(12)).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(8).overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
            }
            if let c = card { content(c) } else if store.needsFiltering {
                let q = store.needsQuery.trimmingCharacters(in: .whitespaces)
                HStack(spacing: 8) {
                    Text(verbatim: q.isEmpty ? String(localized: "No card under this chip.") : String(localized: "No card matches “\(q)”."))
                        .font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    BlockButton(title: "CLEAR") { store.needsQuery = ""; store.needsTeam = nil }.fixedSize()
                    Spacer(minLength: 0)
                }
            } else {
                Text("Nothing waits on you.").font(Theme.prose(22, .bold))
                Text("The next question \(store.files.paths.managerName) pins comes up here, and the NEEDS YOU button in the manager column turns red.")
                    .font(Theme.prose(13)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func content(_ c: NeedCard) -> some View {
        eyebrow(c)
        Text(verbatim: store.needHead(c)).font(Theme.prose(22, .bold)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        if let q = c.asks.first {
            question(c, q)
        } else if c.blocked, let t = c.task {
            Text(verbatim: String(localized: "Task: \(c.title)")).font(Theme.prose(13)).foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
            answerBox(Binding(get: { store.needsTyped[c.id] ?? "" }, set: { store.needsTyped[c.id] = $0 }),
                      prompt: "Type your answer…")
            actions(c) {
                switch store.catalog.sendStatus(t) {
                case .none:
                    BlockButton(title: "ANSWER ⏎", filled: true, tint: Theme.accent) { store.needsSend() }.fixedSize()
                    BlockButton(title: "RESUME R") { store.needsResume() }.fixedSize()
                case .sent:
                    BlockButton(title: "SENT TO MGR…") {}.fixedSize().disabled(true)
                case .queued:
                    BlockButton(title: "QUEUED — MGR IS BUSY") {}.fixedSize().disabled(true)
                }
            }
        } else if c.docs > 0 {
            Text(verbatim: c.docs == 1 ? String(localized: "1 document from \(c.team ?? c.title)") : String(localized: "\(c.docs) documents from \(c.team ?? c.title)"))
                .font(Theme.prose(13)).foregroundStyle(Theme.mute)
            actions(c) {
                BlockButton(title: "OPEN DOC ⏎", filled: true, tint: Theme.accent) { store.needsSend() }.fixedSize()
                BlockButton(title: "REVIEWED X") { store.needsReviewed() }.fixedSize()
            }
        } else {
            if let t = c.task { Text(verbatim: waitingText(t)).font(Theme.prose(13)).foregroundStyle(Theme.mute) }
            actions(c) {
                if c.task?.status == .waiting { BlockButton(title: "RESUME R") { store.needsResume() }.fixedSize() }
            }
        }
    }

    private func eyebrow(_ c: NeedCard) -> some View {
        let now = store.needLaneList.filter(\.lane.isNow).flatMap(\.cards)
        let pos = now.firstIndex { $0.id == c.id }.map { String(localized: "\($0 + 1) OF \(now.count)") }
        let lane = needLane(c, snoozed: store.isSnoozed(c))
        return HStack(spacing: 8) {
            Text(verbatim: c.kind?.rawValue ?? "WAITING").font(Theme.mono(10, .heavy)).lineLimit(1).fixedSize()
                .padding(.horizontal, 6).padding(.vertical, 2)
                .foregroundStyle(c.kind != nil && c.kind != .review ? Theme.paper : Theme.ink)
                .background(c.kind != nil && c.kind != .review ? Theme.accent : Theme.paper)
                .overlay(Rectangle().strokeBorder(c.kind != nil && c.kind != .review ? Theme.accent : Theme.ink, lineWidth: 1))
            Text(verbatim: [pos ?? String(localized: String.LocalizationValue(lane.rawValue)), c.team ?? c.task.map { String(localized: "task \($0.ref)") } ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.mono(11, .bold)).foregroundStyle(Theme.mute).lineLimit(1)
        }
    }

    @ViewBuilder private func question(_ c: NeedCard, _ q: OpenQuestion) -> some View {
        let draft = Binding(get: { store.needDrafts[q.id] ?? "" }, set: { store.needDrafts[q.id] = $0 })
        let rest = q.question.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().first.map(String.init) ?? ""
        if isMailPin(q), let r = q.question.range(of: #"https?://[^\s)]+"#, options: .regularExpression), let url = URL(string: String(q.question[r])), url.scheme == "https", url.host == "mail.google.com" {   // email text is untrusted: only a Gmail link
            Link(destination: url) { Text("open the email").underline() }.font(Theme.prose(13)).tint(Theme.ink).help(url.absoluteString)
        } else if !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {   // the question's details below its first line
            Text(q.question).font(Theme.prose(13)).foregroundStyle(Theme.mute).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if q.asked != nil || q.note != nil { FollowupBlock(asked: q.asked, note: q.note, followup: q.followup != nil) }
        if c.asks.count > 1 {
            Text(c.asks.count == 2 ? "+1 more question on this card (OPEN CARD)." : "+\(c.asks.count - 1) more questions on this card (OPEN CARD).")
                .font(Theme.prose(12)).foregroundStyle(Theme.mute)
        }
        ForEach(Array(q.options.enumerated()), id: \.offset) { i, o in
            let (label, explain) = splitOption(o)
            let picked = draft.wrappedValue == label
            Button { draft.wrappedValue = label } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text(verbatim: "\(i + 1)").font(Theme.mono(13, .heavy)).frame(width: 24, height: 24)
                        .foregroundStyle(picked ? Theme.ink : Theme.paper).background(picked ? Theme.paper : Theme.ink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(Theme.prose(15, .bold)).fixedSize(horizontal: false, vertical: true)
                        if !explain.isEmpty {
                            Text(explain).font(Theme.prose(12)).foregroundStyle(picked ? Theme.paper.opacity(0.85) : Theme.mute)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(picked ? Theme.paper : Theme.ink)
                .background(picked ? Theme.ink : Theme.paper)
                .overlay(Rectangle().strokeBorder(picked ? Theme.ink : Theme.border, lineWidth: 2))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(i + 1): \(label)")
            .accessibilityAddTraits(picked ? .isSelected : [])
        }
        answerBox(draft, prompt: q.options.isEmpty ? "Your answer…" : "…or type your own answer")
        actions(c) {
            BlockButton(title: "SEND ⏎", filled: true, tint: Theme.accent) { store.needsSend() }.fixedSize()
                .disabled(typedAnswer(draft.wrappedValue) == nil)
        }
    }

    private func answerBox(_ text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        TextField(prompt, text: text)
            .textFieldStyle(.plain).font(Theme.prose(14))
            .padding(8).background(Theme.paper)
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
            .onSubmit { store.needsSend() }
    }

    /// The card's own buttons, then SKIP / LATER (BACK TO NOW) / OPEN CARD.
    private func actions<Main: View>(_ c: NeedCard, @ViewBuilder _ main: () -> Main) -> some View {
        HStack(spacing: 6) {
            main()
            BlockButton(title: "SKIP S") { store.needsSkip() }.fixedSize()
            if c.onUser {
                BlockButton(title: store.isSnoozed(c) ? "BACK TO NOW L" : "LATER L") { store.needsLater() }.fixedSize()
            }
            BlockButton(title: "OPEN CARD O") { store.needsOpenCard() }.fixedSize()
            Spacer(minLength: 0)
        }
    }
}

/// UP NEXT: every lane with its cards, one line each; a click puts that card on screen.
private struct NeedsUpNext: View {
    let store: Store
    let lanes: [(lane: NeedLane, cards: [NeedCard])]
    let hero: NeedCard?

    var body: some View {
        let now = lanes.filter(\.lane.isNow).reduce(0) { $0 + $1.cards.count }
        let more = max(0, now - (hero.map { needLane($0, snoozed: store.isSnoozed($0)).isNow } == true ? 1 : 0))
        // Not lazy: a lazy stack kept stale highlights on rows that moved lane (a few dozen rows at most).
        VStack(alignment: .leading, spacing: 0) {
            Text("UP NEXT · \(more) more on you").font(Theme.mono(11, .heavy)).padding(.horizontal, 10).padding(.vertical, 8)
            ForEach(lanes, id: \.lane) { l in
                Text(verbatim: "\(String(localized: String.LocalizationValue(l.lane.rawValue))) \(l.cards.count)"
                     + (l.lane == .onHold ? String(localized: " · you parked these") : ""))
                    .font(Theme.mono(10, .heavy)).foregroundStyle(l.lane.isNow ? Theme.ink : Theme.mute)
                    .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 4)
                ForEach(l.cards) { c in UpNextRow(store: store, card: c, cur: c.id == hero?.id) }
            }
        }
        .padding(.bottom, 8)
    }

}

/// One UP NEXT line: kind tag and headline; a click puts the card on screen.
private struct UpNextRow: View {
    let store: Store
    let card: NeedCard
    let cur: Bool

    var body: some View {
        let c = card
        let on = c.kind != nil && c.kind != .review
        return Button { store.needsCurrent = c.id; store.needsToast = nil; store.needsMoved += 1 } label: {
            HStack(spacing: 8) {
                Text(verbatim: c.kind?.rawValue ?? "WAIT").font(Theme.mono(8, .heavy)).lineLimit(1).fixedSize()
                    .frame(minWidth: 48).padding(.vertical, 1)
                    .foregroundStyle(on ? Theme.paper : Theme.mute).background(on ? Theme.accent : Theme.paper)
                    .overlay(Rectangle().strokeBorder(on ? Theme.accent : Theme.mute, lineWidth: 1))
                Text(verbatim: store.needHead(c)).font(Theme.prose(12, cur ? .bold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cur ? Theme.ink.opacity(0.08) : Color.clear)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.ink).frame(width: 3).opacity(cur ? 1 : 0) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(store.needHead(c))
        .accessibilityAddTraits(cur ? .isSelected : [])
    }
}
