import AppKit
import SwiftUI
import BossCore

struct MatrixView: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            Header(title: "WORK MATRIX",
                   trailing: store.focused.map { String(localized: "\($0.spec.name) · esc to return") }
                       ?? "\(store.teams.filter(\.isAlive).count) / \(maxTeams)")
            if let f = store.focused {
                TileView(store: store, session: f, index: (store.teams.firstIndex { $0 === f } ?? 0) + 1)
                    // Keyed like the grid cells: switching the expanded tile then makes a new terminal box
                    // (which owns the terminal) instead of reusing the old one under another session.
                    .id(ObjectIdentifier(f))
            } else {
                grid
            }
        }
        .background(Button("") { store.escapeKey() }.keyboardShortcut(.escape, modifiers: []).opacity(0))
        // Here, not on TileView: with a tile expanded the other tiles are not mounted, and a
        // team turning red then is exactly the one the user is not looking at. View-side
        // because needs-you is derived from several Session fields.
        .onChange(of: Set(store.teams.filter(\.needsAttention).map(ObjectIdentifier.init))) { old, new in
            for s in store.teams where new.subtracting(old).contains(ObjectIdentifier(s)) {
                announce(needsYouAnnouncement(name: s.spec.name, reason: s.reason))
            }
        }
        .sheet(isPresented: Binding(get: { ImportModel.shared.open }, set: { ImportModel.shared.open = $0 })) {
            ImportSheet(store: store, model: ImportModel.shared)
        }
    }

    /// Equal cells sized by tile count. Exact cell sizes, not infinite frames: with flexible
    /// cells every change made the stacks re-measure every tile (run4 churn stalls).
    private var grid: some View {
        let (cols, rows) = gridShape(store.teams.count)
        return GeometryReader { g in
            let w = max(0, (g.size.width - CGFloat(cols - 1) * Theme.line) / CGFloat(cols))
            let h = max(0, (g.size.height - CGFloat(rows - 1) * Theme.line) / CGFloat(rows))
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { row in
                    if row > 0 { Rectangle().fill(Theme.border).frame(height: Theme.line) }
                    HStack(spacing: 0) {
                        ForEach(0..<cols, id: \.self) { col in
                            if col > 0 { Rectangle().fill(Theme.border).frame(width: Theme.line) }
                            cell(row * cols + col).frame(width: w, height: h)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ i: Int) -> some View {
        if i < store.teams.count {
            // Keyed by session, not slot: cells are indexed, so without this a tile that shifts
            // into a closed tile's slot reuses its terminal box, and the closed session's dead
            // terminal stays drawn over the live one (seen: "Resume this session with ...").
            TileView(store: store, session: store.teams[i], index: i + 1)
                .id(ObjectIdentifier(store.teams[i]))
        } else {
            // empty slot: an idle mascot scene (or blank when switched off); IMPORT lives in the button panel
            if ThemeStore.shared.mascot { MascotView(slot: i - store.teams.count) } else { Color.clear }
        }
    }
}

struct TileView: View {
    let store: Store
    let session: Session
    let index: Int

    var body: some View {
        let red = session.needsAttention
        VStack(spacing: 0) {
            header(red: red)
            if session.approveAll {
                CautionTape().frame(height: 5)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
            }
            Text(planStepLine(plan, red: red, user: store.files.paths.user, path: path))
                .font(Theme.mono(9)).foregroundStyle(Theme.mute).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 2)
            HStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    TerminalHost(session: session).background(Theme.paper)
                    if !session.pending.isEmpty {
                        PermissionBox(session: session, store: store).padding(6)
                    } else if let why = session.reason {
                        NeedsYouBox(session: session, why: why).padding(6)
                    }
                }
                // Expanded tile: the checklist stays open as a rail on the right.
                if let plan, store.focused === session {
                    Rectangle().fill(Theme.border).frame(width: Theme.line)
                    PlanChecklist(plan: plan, history: history, footer: path, rail: true, doneOpen: doneOpen).frame(width: 300)
                }
            }
            footer
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(a11y.label)
        .accessibilityValue(a11y.value)
        .overlay {
            // ponytail: TimelineView blink instead of @State animation; SwiftUI's @State macro
            // plugin ships only with Xcode, and this app builds with Command Line Tools.
            // Reduce Motion (like MascotView): a steady red border instead of the blink.
            if red && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                Rectangle().strokeBorder(Theme.accent, lineWidth: 4).allowsHitTesting(false)
            } else if red {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    let on = Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
                    Rectangle().strokeBorder(Theme.accent, lineWidth: 4).opacity(on ? 1 : 0.15)
                }
                .allowsHitTesting(false)
            }
        }
    }

    private var plan: PlanProgress? { store.plans[session.spec.name] }
    private var history: PlanHistory? { store.planHistory[session.spec.name] }
    private var doneOpen: Binding<Bool> { Binding(get: { store.planDoneOpen }, set: { store.planDoneOpen = $0 }) }
    private var path: String { session.spec.dir.replacingOccurrences(of: NSHomeDirectory(), with: "~") + " · " + session.spec.task }

    private var a11y: (label: String, value: String) {
        tileAccessibility(index: index, name: session.spec.name, state: session.label,
                          reason: session.needsAttention ? session.reason : nil, task: session.spec.task)
    }

    private func header(red: Bool) -> some View {
        // Red (needs you) wins over yellow (approve all); the caution tape under the bar stays.
        let warn = session.approveAll && !red
        let n = session.subagents.count
        return TileTitleBar(
            index: index, name: (session.approveAll ? "⚠ " : "") + session.spec.name,
            meta: (session.modelLabel.map { "\($0) · " } ?? "") + (n == 1 ? String(localized: "1 agent") : String(localized: "\(n) agents")),
            metaHelp: String(localized: "\(n) running / \(session.subagentsTotal) started"),
            label: session.label, alive: session.isAlive, focused: store.focused === session,
            fg: warn ? Theme.warnInk : Theme.paper,
            plan: plan, history: history, chipAlarm: red || session.approveAll,
            onResume: { store.resume(session) },
            onTranscript: { session.revealTranscript(claudeHome: store.files.claudeHome) },
            onFocus: { store.planHover = nil; store.focused = store.focused === session ? nil : session },
            // Name or chip click pins the checklist open; without a plan (or expanded) it expands as before.
            onPin: { store.pinPlan(session) },
            onClose: { store.close(session) })
        .background(red ? Theme.accent : (warn ? Theme.warn : Theme.ink))
        .overlay { Notches().fill(Theme.paper).allowsHitTesting(false) }
        // The whole header is a click target: a red tile should be one click away.
        .contentShape(Rectangle())
        .onTapGesture { store.planHover = nil; store.planPinned = false; store.focused = store.focused === session ? nil : session }
        // Hover the title for the checklist (not when expanded: the rail already shows it).
        .onHover { inside in
            let me = ObjectIdentifier(session)
            // Only in the active app: a background window can miss the exit and leave the popover stuck.
            // A clicked-open checklist stays until Esc or a click outside (while its tile still shows it).
            if store.planPinned, let h = store.planHover,
               store.teams.contains(where: { ObjectIdentifier($0) == h && store.plans[$0.spec.name] != nil && store.focused !== $0 }) { return }
            if inside, plan != nil, store.focused !== session, NSApp.isActive { store.planHover = me; store.planPinned = false }
            else if !inside, store.planHover == me { store.planHover = nil }
        }
        .popover(isPresented: Binding(get: { store.planHover == ObjectIdentifier(session) && plan != nil && store.focused !== session },
                                      set: { if !$0 { store.planHover = nil; store.planPinned = false } }), arrowEdge: .bottom) {
            if let plan { PlanChecklist(plan: plan, history: history, footer: path, doneOpen: doneOpen) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(red ? Theme.accent : Theme.border).frame(height: Theme.line) }
    }

    // Narrowest tiles (~96pt): elapsed time and the toggle's label go, so the row fits its column.
    private var footer: some View { ViewThatFits(in: .horizontal) { footer(compact: false); footer(compact: true) } }

    private func footer(compact: Bool) -> some View {
        HStack(spacing: 0) {
            if !compact {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text(elapsed(ctx.date)).fixedSize().padding(.horizontal, 6)
                }
                Text("·")
            }
            Text(usd(session.cost)).fixedSize().padding(.horizontal, 6)   // never truncated: the label shrinks instead
            Spacer()
            Toggle(isOn: Binding(get: { session.approveAll }, set: { store.setApproveAll(session, $0) })) {
                if !compact {
                    Text(session.approveAll ? "APPROVE ALL" : "approve all").lineLimit(1).minimumScaleFactor(0.6)
                        .font(Theme.mono(10, session.approveAll ? .heavy : .regular))
                        .foregroundStyle(session.approveAll ? Theme.warnInk : Theme.ink)
                        .frame(minWidth: 0, idealWidth: 0)   // may be cut: does not push the row to compact
                }
            }
            // Yellow, not red: red is reserved for "needs you". Matches the yellow title bar.
            .toggleStyle(.switch).controlSize(.mini).tint(session.approveAll ? Theme.warnInk : Theme.ink)
            .padding(.horizontal, 8).frame(maxHeight: .infinity)
            .background(session.approveAll ? Theme.warn : Color.clear)
            .help("Dangerously approve every permission request from this team")
            .accessibilityLabel("Approve all permission requests")
        }
        .font(Theme.mono(10)).frame(height: 22)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func elapsed(_ now: Date) -> String {
        let m = Int(now.timeIntervalSince(session.startedAt) / 60)
        return m < 60 ? "\(m)m" : "\(m / 60)h\(String(format: "%02d", m % 60))"
    }
}

struct PermissionBox: View {
    let session: Session
    let store: Store

    var body: some View {
        if let p = session.pending.first {
            VStack(alignment: .leading, spacing: 6) {
                Text(session.pending.count > 1 ? "PERMISSION · \(p.tool) · +\(session.pending.count - 1) more" : "PERMISSION · \(p.tool)")
                    .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.accent)
                if p.prompts.isEmpty {
                    Text(p.summary).font(Theme.mono(10)).lineLimit(4).textSelection(.enabled)
                        .padding(5).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.paper).background(Theme.ink)
                } else if p.prompts.count == 1 {
                    AskOptions(session: session, request: p, size: 10)
                } else {
                    // Several questions do not fit a tile: answer them in the READ sheet.
                    Text("\(p.prompts.count) questions: READ to answer").font(Theme.mono(10, .bold))
                }
                // Narrow tiles: one row cut the labels to "A…", so they wrap to two rows, then stack (~96pt).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { primary(p); secondary(p, readWidth: 56) }
                    VStack(spacing: 4) { HStack(spacing: 6) { primary(p) }; HStack(spacing: 6) { secondary(p, readWidth: .infinity) } }
                    VStack(spacing: 4) { primary(p); secondary(p, readWidth: .infinity) }
                }
            }
            .padding(8).background(Theme.paper).boxed(Theme.accent)
            // Closes itself once this request is answered anywhere (tile, terminal, APPROVE ALL).
            .sheet(isPresented: Binding(get: { session.readID != nil && session.readID == session.pending.first?.id },
                                        set: { if !$0 { session.readID = nil } })) {
                PermissionReadSheet(session: session, request: p)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Permission request: \(p.tool)")
        }
    }

    @ViewBuilder private func primary(_ p: PendingPermission) -> some View {
        // IN TERMINAL lets Claude Code's own selector take it, in the terminal.
        BlockButton(title: p.prompts.isEmpty ? "APPROVE" : "IN TERMINAL", filled: p.prompts.isEmpty) { session.answer(.allow) }
        BlockButton(title: "DENY") { session.answer(.deny) }
    }

    @ViewBuilder private func secondary(_ p: PendingPermission, readWidth: CGFloat) -> some View {
        if p.prompts.isEmpty { BlockButton(title: "ALWAYS") { session.answer(.always) } }
        BlockButton(title: "READ") { session.readID = p.id }.frame(maxWidth: readWidth)
            .help("Read the whole request")
    }
}

/// A permission request in full, at reading size; the buttons act like the card's,
/// but only on this request.
struct PermissionReadSheet: View {
    let session: Session
    let request: PendingPermission

    var body: some View {
        VStack(spacing: 0) {
            Header(verbatim: "PERMISSION · \(request.tool)", trailing: session.spec.name)
            ScrollView {
                Group {
                    if request.prompts.isEmpty {
                        Text(request.full.isEmpty ? request.summary : request.full)
                            .font(Theme.mono(13)).lineSpacing(4).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        AskOptions(session: session, request: request, size: 13)
                    }
                }
                .frame(maxWidth: MarkdownView.readableWidth, alignment: .leading)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .themedScroller()
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                Spacer()
                if request.prompts.isEmpty {
                    BlockButton(title: "APPROVE", filled: true) { pick(.allow) }.frame(width: 100)
                    BlockButton(title: "DENY") { pick(.deny) }.frame(width: 80)
                    BlockButton(title: "ALWAYS") { pick(.always) }.frame(width: 80)
                } else {
                    BlockButton(title: "IN TERMINAL") { pick(.allow) }.frame(width: 110)
                    BlockButton(title: "DENY") { pick(.deny) }.frame(width: 80)
                }
                BlockButton(title: "CLOSE") { session.readID = nil }.frame(width: 80)
                    .keyboardShortcut(.cancelAction)
            }.padding(10)
        }
        .frame(width: 760, height: 560)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }

    private func pick(_ c: PermissionChoice) {
        session.answer(c, id: request.id)
        session.readID = nil
    }
}

/// AskUserQuestion answered by click: one button per option. A single one-choice question
/// sends on click; otherwise clicks toggle picks and SEND goes once every question has one.
/// A typed answer is offered for a single question (Claude Code's "Type something").
struct AskOptions: View {
    let session: Session
    let request: PendingPermission
    let size: CGFloat

    private var instant: Bool { request.prompts.count == 1 && !request.prompts[0].multi }

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.6) {
            // A short tile: only the questions scroll, so SEND and the card's buttons stay in view.
            ViewThatFits(in: .vertical) { questions; ScrollView { questions }.themedScroller() }
            if request.prompts.count == 1 {
                let q = request.prompts[0]
                HStack(spacing: 6) {
                    TextField("type something", text: Binding(get: { request.typed }, set: { request.typed = $0 }))
                        .textFieldStyle(.plain).font(Theme.mono(size)).padding(3).boxed()
                        .onSubmit { sendTyped(q) }
                    BlockButton(title: "SEND", filled: true) { instant ? sendTyped(q) : session.sendAsk(request) }
                        .frame(width: 56).disabled(!instant && request.answers == nil && request.typed.isEmpty)
                }
            } else {
                BlockButton(title: "SEND", filled: true) { session.sendAsk(request) }.disabled(request.answers == nil)
            }
        }
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: size * 0.6) {
            ForEach(request.prompts, id: \.question) { q in
                Text(verbatim: q.question + (q.multi ? "  (pick any)" : ""))
                    .font(Theme.prose(size, .bold)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(q.options.enumerated()), id: \.offset) { i, o in
                    let on = request.picks[q.question]?.contains(o) ?? false
                    // Long labels wrap instead of cutting with "…"; the height grows with them (the questions scroll).
                    BlockButton(verbatim: o, filled: on, lines: nil) {
                        toggle(q, o)
                        if instant { session.sendAsk(request) }
                    }.frame(minHeight: size * 2.2).fixedSize(horizontal: false, vertical: true)
                    // Descriptions only at reading size (the READ sheet); the card stays compact.
                    if size > 10, i < q.notes.count, !q.notes[i].isEmpty {
                        Text(verbatim: q.notes[i]).font(Theme.prose(size - 1)).foregroundStyle(Theme.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func toggle(_ q: AskPrompt, _ o: String) {
        var p = request.picks[q.question] ?? []
        if !q.multi { p = [o] } else if let i = p.firstIndex(of: o) { p.remove(at: i) } else { p.append(o) }
        request.picks[q.question] = p
    }

    private func sendTyped(_ q: AskPrompt) {
        let t = request.typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { request.picks[q.question] = (q.multi ? request.picks[q.question] ?? [] : []) + [t] }
        session.sendAsk(request)
    }
}

struct NeedsYouBox: View {
    let session: Session
    let why: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("NEEDS YOU").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.accent)
            Text(why).font(Theme.mono(10)).lineLimit(3).textSelection(.enabled)
            if session.canAnswerQuestion { answerRow } else {
                Text("answer in the terminal, or ask the manager").font(Theme.mono(9)).foregroundStyle(Theme.mute)
            }
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Theme.paper).boxed(Theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Needs you")
    }

    /// Answers go straight into this session's terminal as the user's keystrokes, never via mgr.
    @ViewBuilder private var answerRow: some View {
        if let draft = session.replyDraft {
            HStack(spacing: 6) {
                TextField("your answer", text: Binding(get: { draft }, set: { session.replyDraft = $0 }))
                    .textFieldStyle(.plain).font(Theme.mono(10)).padding(3).boxed()
                    .onSubmit { session.answerQuestion(session.replyDraft ?? "") }
                    .accessibilityLabel("Your answer to \(session.spec.name)")
                BlockButton(title: "SEND", filled: true) { session.answerQuestion(session.replyDraft ?? "") }.frame(width: 50)
                BlockButton(title: "×") { session.replyDraft = nil }.frame(width: 24)
                    .accessibilityLabel("Cancel reply")
            }
        } else {
            HStack(spacing: 6) {
                // Mirrored and tinted against APPROVE / DENY / ALWAYS, which share this spot:
                // a stray click meant for APPROVE lands on REPLY…, which only opens a field.
                BlockButton(title: "REPLY…") { session.replyDraft = "" }
                    .accessibilityLabel("Reply to \(session.spec.name)")
                BlockButton(title: "NO", tint: Theme.accent) { session.answerQuestion("no") }
                    .accessibilityLabel("Answer no to \(session.spec.name)")
                BlockButton(title: "YES", filled: true, tint: Theme.accent) { session.answerQuestion("yes") }
                    .accessibilityLabel("Answer yes to \(session.spec.name)")
            }
        }
    }
}

/// A tile's title bar. One line when the full team name fits; else two: the name alone on
/// line 1 (12+ tiles cut "webapp-pr28-zo…"), model, state and buttons on line 2.
struct TileTitleBar: View {
    let index: Int
    let name: String
    let meta: String
    let metaHelp: String
    let label: String
    let alive: Bool
    let focused: Bool
    let fg: SwiftUI.Color
    let plan: PlanProgress?
    let history: PlanHistory?
    let chipAlarm: Bool
    let onResume: () -> Void
    let onTranscript: () -> Void
    let onFocus: () -> Void
    let onPin: () -> Void
    let onClose: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                badge
                Text(name + " · " + meta).lineLimit(1).help(metaHelp).onTapGesture(perform: onPin)
                chip
                Spacer(minLength: 8)
                controls
            }
            .frame(height: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    badge
                    // Last resort on a very narrow tile: shrink, then cut.
                    Text(name).lineLimit(1).minimumScaleFactor(0.75).onTapGesture(perform: onPin)
                }
                HStack(spacing: 8) {
                    chip
                    Text(meta).font(Theme.mono(10, .bold)).lineLimit(1).help(metaHelp)
                    Spacer(minLength: 4)
                    controls
                }
            }
            .padding(.vertical, 4)
            // Narrowest (5x3): the chip moves up next to the name, so line 2 keeps the label and buttons.
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    badge
                    Text(name).lineLimit(1).minimumScaleFactor(0.6).onTapGesture(perform: onPin)
                    chip(compact: true)
                }
                HStack(spacing: 4) {   // 4, not 8: a dead tile's extra ↻ still fits ~96pt
                    Text(meta).font(Theme.mono(10, .bold)).lineLimit(1).help(metaHelp)
                    Spacer(minLength: 4)
                    controls
                }
            }
            .padding(.vertical, 4)
        }
        .font(Theme.mono(12, .heavy))
        .padding(.horizontal, 8 + Notches.width)
        .foregroundStyle(fg)
    }

    @ViewBuilder private var chip: some View { chip(compact: false) }

    @ViewBuilder private func chip(compact: Bool) -> some View {
        if let plan {
            HStack(spacing: 3) {
                PlanChip(plan: plan, fg: fg, alarm: chipAlarm, compact: compact, ghost: history?.growth?.ghost)
                // Scope grew: "+N" for a while. Not at 5x3, where the ghost tick shows the growth.
                if !compact, let added = history?.growth?.added { Text("+\(added)").font(Theme.mono(10, .heavy)).fixedSize() }
            }.onTapGesture(perform: onPin)
        }
    }

    private var badge: some View {
        Text("\(index)").font(Theme.mono(11, .heavy)).padding(.horizontal, 4)
            .overlay(Rectangle().strokeBorder(fg, lineWidth: 2))
    }

    @ViewBuilder private var controls: some View {
        // Wins space over the model text, then shrinks on a narrow tile ("NEEDS YOU" is wider than "IDLE");
        // the buttons keep their size.
        Text(label).font(Theme.mono(10, .bold)).tracking(1).lineLimit(1).minimumScaleFactor(0.5).layoutPriority(1)
        if !alive {
            Button("↻", action: onResume).buttonStyle(.plain).help("Resume this session")
                .accessibilityLabel("Resume \(name)").fixedSize()
        }
        Button("≡", action: onTranscript).buttonStyle(.plain).help("Show the full transcript in Finder")
            .accessibilityLabel("Show \(name) transcript in Finder").fixedSize()
        Button(focused ? "▣" : "⤢", action: onFocus).buttonStyle(.plain).help("Expand / return to matrix")
            .accessibilityLabel(focused ? "Return to matrix" : "Expand \(name)").fixedSize()
        Button("×", action: onClose).buttonStyle(.plain).help("Close this team")
            .accessibilityLabel("Close \(name)").fixedSize()
    }
}

/// Asks VoiceOver to speak `text` now, ahead of what it was reading.
@MainActor func announce(_ text: String) {
    precondition(!text.isEmpty)
    // mainWindow is nil while the app is in the background, which is when this matters most.
    guard let window = NSApp.mainWindow ?? NSApp.windows.first else { return }
    NSAccessibility.post(element: window, notification: .announcementRequested,
                         userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
}

/// Diagonal yellow/ink caution tape under an approve-all tile's title bar.
struct CautionTape: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.warn))
            let w: CGFloat = 6, h = size.height
            var p = Path()
            for x in stride(from: -h, to: size.width + h, by: 2 * w) {
                p.addLines([CGPoint(x: x, y: h), CGPoint(x: x + h, y: 0), CGPoint(x: x + h + w, y: 0), CGPoint(x: x + w, y: h)])
                p.closeSubpath()
            }
            ctx.fill(p, with: .color(Theme.warnInk))
        }
        .allowsHitTesting(false)
    }
}

/// Inward triangles at both ends of a tile title bar: side by side, two bars' notches
/// form a paper diamond, so adjacent ink bars do not merge into one band.
struct Notches: Shape {
    static let width: CGFloat = 6
    func path(in r: CGRect) -> Path {
        let w = Self.width, h = 2 * w, top = (r.height - h).rounded() / 2
        var p = Path()
        p.addLines([CGPoint(x: r.minX, y: top), CGPoint(x: r.minX + w, y: top + w), CGPoint(x: r.minX, y: top + h)])
        p.closeSubpath()
        p.addLines([CGPoint(x: r.maxX, y: top), CGPoint(x: r.maxX - w, y: top + w), CGPoint(x: r.maxX, y: top + h)])
        p.closeSubpath()
        return p
    }
}
