import AppKit
import SwiftUI
import BossCore

struct ManagerColumn: View {
    let store: Store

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
            PanelSwitch(store: store)
            Group { if store.showQA { QAPanel(store: store) } else { TaskList(store: store) } }.frame(height: 300)
        }
    }

    /// Every vault file is edited and every config viewed in a sheet inside the app:
    /// no hop to another app, whatever the Mac's default for .md is.
    private var rulesRow: some View {
        HStack(spacing: 6) {
            ForEach([Viewer.editRules, .editTasks, .rules, .skills, .mcps]) { v in
                if v != .editRules { Text(v == .rules ? "|" : "·") }
                Button(v.rawValue) { store.catalog.show(v, paths: store.files.paths, claudeHome: store.files.claudeHome) }
                    .buttonStyle(.plain).font(Theme.mono(11, .heavy))
            }
            Spacer()
        }
        .padding(.horizontal, 10).frame(height: 28)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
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
        let isUserWaiting = task.waiting?.who.lowercased() == paths.user.lowercased()
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(waitingText(task)).font(Theme.mono(10, isUserWaiting ? .heavy : .regular))
                    .foregroundStyle(isUserWaiting ? Theme.accent : Theme.mute).lineLimit(1)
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

/// TASKS | Q&A above the bottom panel. Q&A is red while a `boss ask` question is open.
struct PanelSwitch: View {
    let store: Store

    var body: some View {
        let red = !store.asks.isEmpty
        HStack(spacing: 0) {
            tab("TASKS \(store.tasks.items.count)", on: !store.showQA, red: false) { store.showQA = false }
            Rectangle().fill(Theme.border).frame(width: Theme.line)
            tab("Q&A · \(store.asks.count) Q · \(store.answers.count) A", on: store.showQA, red: red) { store.showQA = true }
        }
        .frame(height: 26)   // the divider Rectangle would otherwise take all the height it is offered
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func tab(_ title: LocalizedStringKey, on: Bool, red: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.mono(11, .heavy)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(red || on ? Theme.paper : Theme.ink)
                .background(red ? Theme.accent : on ? Theme.ink : Theme.paper)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityValue(red ? "question waiting" : "")
    }
}

/// The Q&A tab: QUESTIONS (red, `boss ask`, click to answer) | ANSWERS (green, `boss answer`,
/// kept until the user dismisses them) sub-tabs, styled like the TASKS filters. One list at a
/// time; every item is its own bordered card with a colored stripe and a gap between cards.
struct QAPanel: View {
    let store: Store

    var body: some View {
        let answersTab = store.qaAnswersTab
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tab("QUESTIONS \(store.asks.count)", Theme.accent, on: !answersTab) { store.qaPick = false }
                tab("ANSWERS \(store.answers.count)", Theme.green, on: answersTab) { store.qaPick = true }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if answersTab { answerList } else { questionList }
                }
                .padding(8).padding(.trailing, 3)
                .themedScroller()
            }
            .background((answersTab ? Theme.green : Theme.accent).opacity(0.06))
        }
    }

    @ViewBuilder private var questionList: some View {
        if store.asks.isEmpty {
            empty("No questions waiting. \(store.files.paths.managerName) pins them here when it needs you.")
        }
        ForEach(store.asks) { q in
            Button {
                store.catalog.showAsk(q, task: store.tasks.items.first { q.isLinked(to: $0) }, paths: store.files.paths)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    Text("Q\(q.id)").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.accent)
                    Text(q.question.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
                        .font(Theme.prose(11, .bold)).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let n = q.taskID ?? q.task.map(String.init) { Text("task \(n)").font(Theme.mono(10)).foregroundStyle(Theme.mute) }
                }
                .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(q.question)
            .qaCard(Theme.accent)
        }
    }

    @ViewBuilder private var answerList: some View {
        if store.answers.isEmpty {
            empty("Answers \(store.files.paths.managerName) gives you in chat are kept here until you dismiss them.")
        }
        ForEach(store.answers) { a in AnswerCard(store: store, answer: a) }
    }

    /// Same shape as the TASKS filters; the selected tab fills with its color.
    private func tab(_ title: LocalizedStringKey, _ color: SwiftUI.Color, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.mono(11, .bold)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(on ? Theme.paper : color)
                .background(on ? color : Theme.paper)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: Theme.line) }
    }

    private func empty(_ text: LocalizedStringKey) -> some View {
        Text(text).font(Theme.mono(11)).foregroundStyle(Theme.mute)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// One Q&A item: paper card, palette border, a colored stripe on the left.
    func qaCard(_ color: SwiftUI.Color) -> some View {
        background(Theme.paper)
            .overlay(alignment: .leading) { Rectangle().fill(color).frame(width: 4) }
            .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
    }
}

/// One saved answer: question as the title (click folds it), × dismisses, markdown body,
/// and a COPY row per web link so a URL is one click from the clipboard.
struct AnswerCard: View {
    let store: Store
    let answer: SavedAnswer

    var body: some View {
        let folded = store.foldedAnswers.contains(answer.id)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                Button {
                    if folded { store.foldedAnswers.remove(answer.id) } else { store.foldedAnswers.insert(answer.id) }
                } label: {
                    HStack(alignment: .top, spacing: 6) {
                        Text(folded ? "▸" : "▾")
                        Text(answer.question).font(Theme.prose(11, .bold)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(answer.question)
                .accessibilityValue(folded ? "collapsed" : "expanded")
                Button { store.dismissAnswer(answer.id) } label: {
                    Text("×").font(Theme.mono(11, .heavy)).frame(width: 18, height: 18)
                        .background(Theme.paper).overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("dismiss").accessibilityLabel("Dismiss answer")
            }
            .font(Theme.mono(11, .heavy))
            .padding(.leading, 12).padding(.trailing, 8).padding(.vertical, 5)
            .background(Theme.green.opacity(0.12))
            if !folded {
                Rectangle().fill(Theme.border).frame(height: Theme.line)
                VStack(alignment: .leading, spacing: 6) {
                    MarkdownView(text: answer.text)
                    ForEach(answerLinks(answer.text), id: \.self) { link in LinkRow(link: link) }
                    Text(meta).font(Theme.mono(10)).foregroundStyle(Theme.mute)
                }
                .padding(.leading, 12).padding([.trailing, .vertical], 8)
            }
        }
        .qaCard(Theme.green)
    }

    private var meta: String {
        let when = ISO8601DateFormatter().date(from: answer.at)
            .map { $0.formatted(date: Calendar.current.isDateInToday($0) ? .omitted : .abbreviated, time: .shortened) } ?? ""
        return ([store.files.paths.managerName, when] + ((answer.taskID ?? answer.task.map(String.init)).map { [String(localized: "task \($0)")] } ?? [])).filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// A URL in an answer: opens in the browser on click, COPY puts it on the clipboard.
private struct LinkRow: View {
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

/// App messages held behind the user's draft for a while (the courier could not stash it).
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

