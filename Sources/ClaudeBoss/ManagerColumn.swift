import AppKit
import SwiftUI
import BossCore

struct ManagerColumn: View {
    let store: Store
    @Environment(\.openWindow) private var openWindow

    private var managerTitle: String {
        guard let m = store.manager else { return String(localized: "MANAGER") }
        let n = m.subagents.count
        let agents = n == 1 ? String(localized: "1 agent") : String(localized: "\(n) agents")
        return String(localized: "MANAGER") + (m.modelLabel.map { " · \($0)" } ?? "") + " · " + agents
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(verbatim: managerTitle, trailing: store.manager.map { "\(store.files.paths.managerName) · \($0.state.label.lowercased())" } ?? "", inverted: true, red: store.manager?.needsAttention == true || !store.asks.isEmpty)
            if let m = store.manager {
                ZStack(alignment: .bottom) {
                    // Keyed by session like tiles: START swaps in a new manager Session, and a reused
                    // box kept the dead one (drops refused, dead terminal left underneath).
                    TerminalHost(session: m).background(Theme.paper).id(ObjectIdentifier(m))
                        .onChange(of: m.needsAttention) { _, now in
                            if now { announce(needsYouAnnouncement(name: "Manager", reason: m.reason)) }
                        }
                    if !m.pending.isEmpty { PermissionBox(session: m, store: store).padding(8) }
                }
                .overlay(alignment: .topTrailing) { if let since = m.heldSince { WaitingBadge(session: m, count: m.waiting, since: since) } }
                .overlay(m.needsAttention || !store.asks.isEmpty ? Rectangle().strokeBorder(Theme.accent, lineWidth: 4) : nil)
            } else {
                Text("manager not running — press START").font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            rulesRow
        }
        .onAppear { store.openNeedsWindow = { [openWindow] in openWindow(id: needsWindowID) } }
    }

    /// Every vault file is edited and every config viewed in a sheet inside the app:
    /// no hop to another app, whatever the Mac's default for .md is.
    private var rulesRow: some View {
        // SAVED n and NEEDS YOU n on one line when they fit; else SAVED drops its count; else the two buttons
        // take a line of their own (NEEDS YOU stays readable); narrower still, the links take two lines
        // (files | configs), split between links, never inside a word, and NEEDS YOU shrinks to its number.
        ViewThatFits(in: .horizontal) {
            rulesLine([.editRules, .editTasks, .rules, .skills, .mcps], compact: false, savedCount: true, fixed: true)
            rulesLine([.editRules, .editTasks, .rules, .skills, .mcps], compact: false, fixed: true)
            VStack(alignment: .leading, spacing: 4) {
                rulesLine([.editRules, .editTasks, .rules, .skills, .mcps], button: false, fixed: true)
                rulesLine([], compact: false, savedCount: true, fixed: true).padding(.bottom, 4)   // as much room below as the links have above
            }
            VStack(alignment: .leading, spacing: 4) {
                rulesLine([.editRules, .editTasks], button: false, fixed: true)
                rulesLine([.rules, .skills, .mcps], compact: true, fixed: true)
            }
            rulesLine([.editRules, .editTasks, .rules, .skills, .mcps], compact: true, fixed: false)
        }
        .padding(.horizontal, 10).padding(.vertical, 4).frame(minHeight: 28)   // grows with TEXT size: the NEEDS YOU button keeps its margin
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func rulesLine(_ links: [Viewer], compact: Bool = true, savedCount: Bool = false, button: Bool = true, fixed: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(links) { v in
                if v != links.first { Text(v == .rules ? "|" : "·") }
                Button(v.rawValue) { store.catalog.show(v, paths: store.files.paths, claudeHome: store.files.claudeHome) }
                    .buttonStyle(.plain).font(Theme.mono(11, .heavy)).fixedSize(horizontal: fixed, vertical: false)
                    .disabled(store.catalog.open != nil)   // a sheet up on the NEEDS YOU window: never swap it away
            }
            Spacer(minLength: 6)
            if button {
                SavedButton(store: store, count: savedCount)
                NeedsButton(store: store, compact: compact)
            }
        }
    }
}

struct TaskList: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(TaskFilter.allCases, id: \.self) { f in
                    let n = store.tasks.items.filter { f.matches($0.status, unreviewed: store.unreviewedCount($0)) }.count
                    Button { store.filter = f } label: {
                        Text("\(Text(LocalizedStringKey(f.rawValue))) \(n)").font(Theme.mono(11, .bold))
                            .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)   // six tabs in a 280pt column
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundStyle(store.filter == f ? Theme.paper : Theme.ink)
                            .background(store.filter == f ? Theme.ink : Theme.paper)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(f.rawValue.lowercased()) tasks, \(n)")
                    .accessibilityAddTraits(store.filter == f ? .isSelected : [])
                    .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: Theme.line) }
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(store.tasks.items.filter { store.filter.matches($0.status, unreviewed: store.unreviewedCount($0)) }) { t in
                        VStack(spacing: 0) {
                            HStack(spacing: 0) {
                                Button { store.catalog.showLog(t, paths: store.files.paths) } label: { TaskRow(task: t, digits: String(store.tasks.items.count).count) }
                                    .buttonStyle(.plain).help(t.status == .waiting ? waitingText(t) : String(localized: "open team log"))
                                // Sibling of the row button, so a click here never opens the log.
                                let n = store.unreviewedCount(t)
                                if n > 0 {
                                    BlockButton(title: "REVIEW \(n)", tint: Theme.accent) { store.catalog.showReview(t, paths: store.files.paths) }
                                        .fixedSize().padding(.trailing, 10).help("documents waiting for your review")
                                }
                            }
                            if t.status == .waiting { WaitingStrip(catalog: store.catalog, task: t, paths: store.files.paths) }
                        }
                        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
                    }
                    if !store.tasks.badLines.isEmpty {
                        Text("unreadable lines in Tasks.md: \(store.tasks.badLines.map(String.init).joined(separator: ", "))")
                            .font(Theme.mono(10)).foregroundStyle(Theme.accent).padding(8)
                    }
                }
                .themedScroller()
            }
        }
    }
}

struct TaskRow: View {
    let task: TaskItem
    /// Digits in the largest number, so numbers right-align in one column on every tab.
    let digits: Int

    var body: some View {
        let done = task.status == .done || task.status == .cancelled
        HStack(spacing: 8) {
            Text("\(task.number)").font(Theme.mono(10)).foregroundStyle(Theme.mute)
                .frame(width: CGFloat(digits) * 7 * Theme.uiScale, alignment: .trailing)
            Rectangle()
                .fill(fill)
                .frame(width: 10, height: 10)
                .overlay(Rectangle().strokeBorder(task.status == .waiting ? Theme.accent : Theme.border, lineWidth: 2))
            Text(task.title).font(Theme.mono(12)).strikethrough(done).lineLimit(1)
                .foregroundStyle(done ? Theme.mute : Theme.ink)
            Spacer()
            // Fixed: a squeezed team label wraps one letter per line; the title truncates instead.
            Text(task.team ?? "").font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .contentShape(Rectangle())   // the whole row is the click target, not just its text
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Task \(task.number), \(task.title)")
        .accessibilityValue([String(describing: task.status), task.team.map { String(localized: "team \($0)") } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private var fill: Color {
        switch task.status {
        case .running: return Theme.ink
        case .waiting: return Theme.accent
        default: return .clear
        }
    }
}

func waitingText(_ t: TaskItem) -> String {
    guard let w = t.waiting else { return String(localized: "waiting on: unknown - ask mgr") }
    return w.what.isEmpty ? String(localized: "waiting on \(w.who)") : String(localized: "waiting on \(w.who): \(w.what)")
}

/// Second line of a [?] row: who/what it waits on, plus RESUME / ANSWER… (sibling of the
/// row button, so these clicks never open the log).
struct WaitingStrip: View {
    let catalog: Catalog
    let task: TaskItem
    let paths: BossPaths

    var body: some View {
        let alex = task.waiting?.who.lowercased() == paths.user.lowercased()
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(waitingText(task)).font(Theme.mono(10, alex ? .heavy : .regular))
                    .foregroundStyle(alex ? Theme.accent : Theme.mute).lineLimit(1)
                    .help(waitingText(task))
                Spacer(minLength: 0)
                switch catalog.sendStatus(task) {
                case .none:
                    BlockButton(title: "RESUME") { catalog.resume(task) }.frame(width: 64)
                    BlockButton(title: "ANSWER…") { catalog.showAnswer(task, paths: paths) }.frame(width: 72)
                case .sent:
                    BlockButton(title: "SENT TO MGR…") {}.frame(width: 140).disabled(true)
                        .help("Waiting for the manager to act on it (up to 2 min)")
                case .queued:
                    BlockButton(title: "QUEUED — MGR IS BUSY") {}.frame(width: 140).disabled(true)
                        .help("Typed into the manager; it reads it when its current turn ends")
                }
            }
        }
        .padding(.leading, 28).padding(.trailing, 10).padding(.bottom, 6)
    }
}

private struct NeedBadge: View {
    let card: NeedCard

    var body: some View {
        let on = card.kind != nil && card.kind != .review
        Text(verbatim: card.kind?.rawValue ?? "WAITING").font(Theme.mono(9, .heavy))
            .lineLimit(1).fixedSize()
            .frame(minWidth: 54).padding(.vertical, 2)
            .foregroundStyle(on ? Theme.paper : card.kind == nil ? Theme.mute : Theme.ink)
            .background(on ? Theme.accent : Theme.paper)
            .overlay(Rectangle().strokeBorder(card.kind == nil ? Theme.mute : on ? Theme.accent : Theme.ink, lineWidth: 1))
    }
}

extension NeedCard {
    /// Counts first, team last: a long team name cuts only itself.
    var meta: String {
        var parts: [String] = []
        if !asks.isEmpty { parts.append("\(asks.count) Q") }
        if docs > 0 { parts.append(docs == 1 ? "1 doc" : "\(docs) docs") }
        if blocked { parts.append("[?]") }
        if let w = waitingOn { parts.append("waiting on \(w)") }
        parts.append(team ?? task.map { "task \($0.ref)" } ?? "")
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The card popup (catalog viewer .needCard), 760 wide like a document sheet, narrower in a narrow
/// window: every pin with its options, text box and SEND (the same answer the sheet sends), the [?]
/// strip (RESUME / ANSWER…), and REVIEW / OPEN LOG / LATER. CLOSE (Esc) returns to the list.
struct NeedCardSheet: View {
    let store: Store

    var body: some View {
        let cat = store.catalog
        let paths = store.files.paths
        let card = cat.needCardID.flatMap { id in store.needs.first { $0.id == id } }
        // Sized to the window it shows on: the NEEDS YOU window can be narrower than the sheet's 760.
        let host = store.sheetOnNeeds ? NSApp.windows.first(where: isNeedsWindow) : NSApp.mainWindow
        let win = host?.frame.size ?? CGSize(width: 800, height: 640)
        VStack(spacing: 0) {
            Header(verbatim: (card.map { c in c.kind.map { String(localized: String.LocalizationValue($0.rawValue)) } ?? String(localized: "WAITING") } ?? ""),
                   trailing: card?.meta ?? "")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let c = card {
                        HStack(alignment: .top, spacing: 8) {
                            NeedBadge(card: c)
                            Text(verbatim: c.title).font(Theme.prose(14, .bold)).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let t = c.task, t.status == .waiting { WaitingStrip(catalog: cat, task: t, paths: paths).padding(.leading, -28) }
                        ForEach(c.asks) { q in
                            NeedQuestion(store: store, question: q, task: c.task)
                                .padding(10).qaCard(Theme.accent)
                        }
                    } else {
                        Text("Nothing left on this card.").font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .themedScroller()
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 6) {
                if let c = card, let t = c.task {
                    if c.docs > 0 {
                        BlockButton(title: c.docs == 1 ? "REVIEW 1 DOC…" : "REVIEW \(c.docs) DOCS…") { cat.showReview(t, paths: paths) }
                            .fixedSize().help("documents waiting for your review")
                    }
                    if t.team != nil {
                        BlockButton(title: "OPEN LOG") { cat.showLog(t, paths: paths) }.fixedSize()
                    }
                }
                if let c = card {
                    if store.isSnoozed(c) {
                        BlockButton(title: "BACK TO NOW") { store.wakeNeed(c.id) }.fixedSize()
                            .help("Back in NOW at once")
                    } else if c.onUser {
                        BlockButton(title: "LATER") {
                            // The window's L on its card: the window moves on to the next card.
                            if store.needsHero?.id == c.id { store.needsLater() } else { store.snoozeNeed(c.id) }
                            cat.open = nil
                        }
                        .fixedSize().help("Snooze until 09:00, or until something new lands on this card")
                    }
                }
                Spacer(minLength: 0)
                BlockButton(title: "CLOSE") { cat.open = nil }.frame(width: 80)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(8)
        }
        .frame(width: min(760, max(320, win.width - 40)), height: min(580, max(320, win.height - 60)))
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }
}

/// One pinned question inside a NEEDS YOU card: options fill its own box (like the sheet's cards),
/// SEND answers only this pin through the same path as the sheet; SHEET opens that sheet.
struct NeedQuestion: View {
    let store: Store
    let question: OpenQuestion
    let task: TaskItem?

    var body: some View {
        let q = question
        let draft = Binding(get: { store.needDrafts[q.id] ?? "" }, set: { store.needDrafts[q.id] = $0 })
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Text(verbatim: "Q\(q.id)").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.accent)
                Text(q.question).font(Theme.prose(11)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    store.catalog.showAsk(q, task: task, paths: store.files.paths)
                    if let d = store.needDrafts[q.id], !d.isEmpty { store.catalog.answerText = d }   // carry the card's draft over
                } label: {
                    Text("SHEET").font(Theme.mono(9, .heavy)).padding(.horizontal, 4).frame(height: 18)
                        .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("open in the answer sheet").accessibilityLabel("Open Q\(q.id) in the answer sheet")
            }
            if q.asked != nil || q.note != nil { FollowupBlock(asked: q.asked, note: q.note, followup: q.followup != nil) }
            ForEach(q.options, id: \.self) { o in
                let (label, explain) = splitOption(o)
                let selected = draft.wrappedValue == label
                Button { draft.wrappedValue = label } label: {
                    HStack(alignment: .top, spacing: 6) {
                        Text(selected ? "■" : "□").font(Theme.mono(11, .bold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(label).font(Theme.prose(11, .bold)).fixedSize(horizontal: false, vertical: true)
                            if !explain.isEmpty {
                                Text(explain).font(Theme.prose(10)).foregroundStyle(selected ? Theme.paper.opacity(0.85) : Theme.mute)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(selected ? Theme.paper : Theme.ink)
                    .background(selected ? Theme.ink : Theme.paper)
                    .overlay(Rectangle().strokeBorder(selected ? Theme.ink : Theme.border, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            HStack(alignment: .bottom, spacing: 6) {
                TextField("your answer", text: draft, axis: .vertical)
                    .lineLimit(1...4).textFieldStyle(.plain).font(Theme.prose(11))
                    .padding(5).background(Theme.paper)
                    .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 1))
                    .accessibilityLabel("Answer to Q\(q.id)")
                BlockButton(title: "SEND", filled: true, tint: Theme.accent) { send() }
                    .frame(width: 60)
                    .disabled(typedAnswer(draft.wrappedValue) == nil)
                    .help("Sends this answer to \(store.files.paths.managerName), as the answer sheet does")
            }
        }
    }

    private func send() { store.sendNeedAnswer(question) }
}

extension View {
    /// One Q&A item: paper card, palette border, a colored stripe on the left.
    func qaCard(_ color: SwiftUI.Color) -> some View {
        background(Theme.paper)
            .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 4) }
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
    }
}

/// A URL in an answer: opens in the browser on click, COPY puts it on the clipboard.
struct LinkRow: View {
    let link: String

    var body: some View {
        HStack(spacing: 6) {
            if let u = URL(string: link) {
                Link(destination: u) {
                    Text(link).underline().lineLimit(1).truncationMode(.middle)
                }
                .help(link)
            }
            Spacer(minLength: 0)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link, forType: .string)
            } label: {
                Text("COPY").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.paper)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.ink)
            }
            .buttonStyle(.plain).help("copy link")
        }
        .font(Theme.mono(11)).tint(Theme.ink)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
    }
}

/// App messages held behind Alex's draft for a while (the courier could not stash it).
/// Click: what is held, why, and DELIVER NOW.
private struct WaitingBadge: View {
    let session: Session
    let count: Int
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { ctx in
            if count > 0, ctx.date.timeIntervalSince(since) >= Courier.badgeAfter {
                Button { session.heldOpen.toggle() } label: {
                    (count == 1 ? Text("1 message waiting") : Text("\(count) messages waiting"))
                        .font(Theme.mono(11, .heavy)).foregroundStyle(Theme.paper)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.accent)
                }
                .buttonStyle(.plain).padding(6)
                .help("App messages wait while your draft is in the box. Click to see them.")
                .popover(isPresented: Binding(get: { session.heldOpen }, set: { session.heldOpen = $0 })) { held }
            }
        }
    }

    private var held: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.courier.holdReason ?? String(localized: "waiting")).font(Theme.mono(11, .heavy))
            ForEach(Array(session.courier.outbox.enumerated()), id: \.offset) { _, m in
                Text(verbatim: String(m.prefix(120))).font(Theme.mono(11)).lineLimit(2)
            }
            Button("DELIVER NOW") { session.courier.deliverNow(); session.heldOpen = false }
                .help("Sends them if your box is empty. Text in your box is never typed over.")
        }
        .padding(10).frame(width: 360, alignment: .leading)
    }
}


extension Store {
    /// NEEDS YOU keys, from the app's keyDown monitor: only in the NEEDS YOU window (NeedsWindow.swift).
    /// True when the key was used.
    func needKey(_ e: NSEvent) -> Bool {
        guard let w = e.window, isNeedsWindow(w) else { return false }
        return needsWindowKey(e) || savedWindowKey(e)
    }
}
