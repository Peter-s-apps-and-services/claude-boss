import AppKit
import SwiftUI
import BossCore

/// SAVED filter chips (BossCore `AnswerFilter`).
typealias SavedChip = AnswerFilter

/// The last bulk dismiss in SAVED, until UNDO or the next dismiss.
struct SavedUndo {
    let removed: [(index: Int, answer: SavedAnswer)]
}

extension Store {
    /// The SAVED list in order: search and chip applied, newest first.
    var savedVisible: [SavedAnswer] { filterAnswers(answers, query: savedQuery, filter: savedChip) }

    /// A new search keeps only the checked answers it still lists, so PIN / DISMISS never touch hidden ones.
    func setSavedQuery(_ q: String) {
        savedQuery = q
        savedChecked.formIntersection(savedVisible.map(\.id))
    }

    /// After answers go or lose their pin: a chip with nothing left falls back to ALL.
    func savedFixChip() { savedChip = liveFilter(savedChip, in: answers) }

    /// The task chips: one per task that has answers, newest first, named after its team (else its title).
    var savedTaskChips: [(ref: String, label: String)] {
        var seen = Set<String>(), out: [(ref: String, label: String)] = []
        for a in answers {
            guard let ref = a.taskRef, seen.insert(ref).inserted else { continue }
            let t = findTask(ref, in: tasks.items)
            out.append((ref, t?.team ?? t.map { needCut($0.title, 18) } ?? String(localized: "task \(ref)")))
        }
        return out
    }

    /// The answer in the reader: the picked one while it is listed, else the first listed.
    func savedReader(_ list: [SavedAnswer]) -> SavedAnswer? {
        list.first { $0.id == savedPicked } ?? savedGroups(list).first?.answers.first
    }

    func savedGroups(_ list: [SavedAnswer]) -> [(title: String, answers: [SavedAnswer])] {
        let now = Date()
        return answerGroups(list) { a in answerDay(a.at, now: now) }
    }

    /// A click on a row: plain picks it for the reader, ⌘ checks or unchecks it, ⇧ checks the range from the last click.
    func savedClick(_ id: String, in list: [SavedAnswer]) {
        let mods = NSEvent.modifierFlags
        if mods.contains(.shift) {
            let order = savedGroups(list).flatMap(\.answers).map(\.id)
            savedChecked.formUnion(idRange(order, from: savedAnchor ?? savedPicked, to: id))
        } else if mods.contains(.command) {
            savedToggleCheck(id)
        } else {
            savedPicked = id
        }
        savedAnchor = id
        // out of the search box, so P, ↑↓ and ⌫ act on the list after a click
        if let w = NSApp.windows.first(where: isNeedsWindow), w.firstResponder is NSText { w.makeFirstResponder(nil) }
    }

    func savedToggleCheck(_ id: String) {
        if savedChecked.contains(id) { savedChecked.remove(id) } else { savedChecked.insert(id) }
        savedAnchor = id
    }

    /// DISMISS on the checked answers (or the one in the reader): gone at once, UNDO brings them back.
    func savedDismiss(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let list = savedGroups(savedVisible).flatMap(\.answers)
        // The reader moves on to the next answer that stays.
        savedPicked = nextReader(after: savedPicked, in: list.map(\.id), removing: ids)
        let r = removeAnswers(ids, from: answers)
        answers = r.kept
        savedChecked.subtract(ids)
        savedFixChip()
        savedUndo = SavedUndo(removed: r.removed)
        persist()
    }

    func savedUndoDismiss() {
        guard let u = savedUndo else { return }
        answers = restoreAnswers(u.removed, into: answers)
        savedUndo = nil
        persist()
    }

    /// PIN on the checked answers (or the one in the reader): pins them all, or unpins them all when all are pinned.
    func savedPin(_ ids: Set<String>) {
        if savedChecked.isEmpty, ids.count == 1 { savedPicked = ids.first }   // the reader stays on it as it moves in or out of PINNED
        answers = togglePins(ids, in: answers)
        savedFixChip()
        persist()
    }

    /// What PIN, DISMISS and ⌫ act on: the checked answers, else the one in the reader.
    var savedTargets: Set<String> {
        if !savedChecked.isEmpty { return savedChecked }
        return savedReader(savedVisible).map { [$0.id] } ?? []
    }

    /// SAVED keys, from the app's keyDown monitor: ↑↓ move the reader, ⌘F search, ⌘A check all listed,
    /// ⌫ dismiss, P pin, ⌘Z undo, Esc uncheck (or leave the search box). True when the key was used.
    func savedWindowKey(_ e: NSEvent) -> Bool {
        guard let w = e.window, isNeedsWindow(w), w.attachedSheet == nil, needsTab == .saved else { return false }
        let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .command, key == "f" { savedFocusSearch += 1; return true }
        if w.firstResponder is NSText {
            guard e.keyCode == 53 else { return false }   // Esc: out of the search box, so the keys work again
            w.makeFirstResponder(nil)
            return true
        }
        let list = savedGroups(savedVisible).flatMap(\.answers)
        if mods == .command {
            switch key {
            case "a": savedChecked = Set(list.map(\.id)); return true
            case "z": guard savedUndo != nil else { return false }; savedUndoDismiss(); return true
            default: return false
            }
        }
        guard mods.isEmpty else { return false }
        switch e.keyCode {
        case 125, 126:
            let i = list.firstIndex { $0.id == savedReader(list)?.id } ?? -1
            let j = max(0, min(list.count - 1, i + (e.keyCode == 125 ? 1 : -1)))
            if list.indices.contains(j) { savedPicked = list[j].id; savedAnchor = list[j].id }
            return true
        case 53: guard !savedChecked.isEmpty else { return false }; savedChecked = []; return true
        case 51, 117:   // not while a search is typed: Esc then ⌫ is often meant for the query
            guard savedQuery.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
            savedDismiss(savedTargets); return true
        default: break
        }
        if key == "p" { savedPin(savedTargets); return true }
        return false
    }
}

/// SAVED tab of the NEEDS YOU window: search and chips on top, the answers by day on the left
/// (check several for PIN / DISMISS), the picked one in full on the right. The divider drags.
struct SavedView: View {
    let store: Store

    var body: some View {
        let list = store.savedVisible
        GeometryReader { geo in
        let total = geo.size.width
        let w = listWidth(total)
        VStack(spacing: 0) {
            SavedTopBar(store: store, listWidth: w)
            if !store.savedChecked.isEmpty {
                SavedBulkBar(store: store, listed: list)
            } else if let u = store.savedUndo {
                SavedUndoBar(store: store, count: u.removed.count)
            }
            if store.answers.isEmpty {
                message(String(localized: "Answers \(store.files.paths.managerName) gives you in chat are kept here until you dismiss them. Open this tab any time with SAVED or ⇧⌘K."))
            } else if list.isEmpty {
                HStack(spacing: 8) {
                    let q = store.savedQuery.trimmingCharacters(in: .whitespaces)
                    Text(verbatim: q.isEmpty ? String(localized: "No answer under this filter.") : String(localized: "No answer matches “\(q)”."))
                        .font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    BlockButton(title: "CLEAR") { store.savedQuery = ""; store.savedChip = .all }.fixedSize()
                    Spacer(minLength: 0)
                }
                .padding(12)
                Spacer(minLength: 0)
            } else {
                HStack(spacing: 0) {
                    SavedList(store: store, list: list).frame(width: w)
                    SavedDivider(store: store, current: w, total: total)
                    ScrollView {
                        if let a = store.savedReader(list) { SavedReader(store: store, answer: a).id(a.id) }   // a new answer opens at its top
                    }
                    .themedScroller()
                }
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            Text(total < 900 ? "⌘F search · ⌘/⇧-click check · ↑↓ move · P pin · ⌫ dismiss · ⌘Z undo"
                             : "⌘F search · click read · ⌘-click / ⇧-click check · ⌘A check all · ↑↓ move · P pin · ⌫ dismiss · ⌘Z undo")
                .font(Theme.mono(10)).foregroundStyle(Theme.mute).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
        }
    }

    /// The list column: dragged width, else 40% of the window, kept between 220 pt and the reader's 300 pt.
    private func listWidth(_ total: CGFloat) -> CGFloat {
        let want = store.savedListWidth > 0 ? store.savedListWidth : min(440, max(270, total * 0.4))
        return max(220, min(want, total - 300))
    }

    private func message(_ s: String) -> some View {
        VStack {
            Text(verbatim: s).font(Theme.mono(11)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            Spacer(minLength: 0)
        }
    }
}

/// Search box (⌘F) over the list column, ending at the divider, and the chips over the reader: ALL, PINNED, one per task.
private struct SavedTopBar: View {
    let store: Store
    let listWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            SearchBox(text: Binding(get: { store.savedQuery }, set: { store.setSavedQuery($0) }),
                      prompt: store.answers.isEmpty ? "Search answers" : "Search \(store.answers.count) answers",
                      label: "Search saved answers", focus: store.savedFocusSearch)
            .frame(width: max(0, listWidth - 20))
            Spacer().frame(width: 26)   // the chips start where the reader's text does
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("ALL", .all)
                    if store.answers.contains(where: \.isPinned) { chip("PINNED", .pinned) }
                    ForEach(store.savedTaskChips, id: \.ref) { c in chip(LocalizedStringKey(stringLiteral: c.label), .task(c.ref), verbatim: c.label.uppercased()).help(c.label) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }

    private func chip(_ title: LocalizedStringKey, _ c: SavedChip, verbatim: String? = nil) -> some View {
        let on = store.savedChip == c
        return FilterChip(title: title, verbatim: verbatim, on: on) { store.savedChip = on && c != .all ? .all : c; store.savedChecked = [] }
    }
}

/// The search box of SAVED and NEEDS YOU: ⌕, the query, × to clear, ⌘F. `focus` is a counter: each bump focuses it.
struct SearchBox: View {
    let text: Binding<String>
    let prompt: LocalizedStringKey
    let label: LocalizedStringKey
    let focus: Int
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: "⌕").foregroundStyle(Theme.mute)
            TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.mute))
                .textFieldStyle(.plain).font(Theme.mono(12)).focused($searching)
                .accessibilityLabel(label)
            if !text.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty {
                Button { text.wrappedValue = "" } label: { Text(verbatim: "×").font(Theme.mono(12, .heavy)) }
                    .buttonStyle(.plain).help("clear the search").accessibilityLabel("Clear search")
            }
            Text(verbatim: "⌘F").font(Theme.mono(10)).foregroundStyle(Theme.mute)
        }
        .padding(.horizontal, 6).frame(height: 24)
        .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
        .onChange(of: focus) { _, _ in searching = true }
    }
}

/// A filter chip of SAVED and NEEDS YOU: ink when on.
struct FilterChip: View {
    let title: LocalizedStringKey
    var verbatim: String?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group { if let verbatim { Text(verbatim: verbatim) } else { Text(title) } }
                .font(Theme.mono(10, .heavy)).lineLimit(1)
                .padding(.horizontal, 6).frame(height: 22)
                .foregroundStyle(on ? Theme.paper : Theme.ink).background(on ? Theme.ink : Theme.paper)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: Theme.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shown while answers are checked: how many, CHECK ALL (the listed ones), PIN, DISMISS, CLEAR.
private struct SavedBulkBar: View {
    let store: Store
    let listed: [SavedAnswer]

    var body: some View {
        let n = store.savedChecked.count
        HStack(spacing: 8) {
            Text("\(n) CHECKED").font(Theme.mono(11, .heavy))
            if n < listed.count {
                BlockButton(title: "CHECK ALL \(listed.count)") { store.savedChecked = Set(listed.map(\.id)) }.fixedSize()
            }
            Spacer(minLength: 6)
            BlockButton(title: "PIN") { store.savedPin(store.savedChecked) }.fixedSize()
            BlockButton(title: "DISMISS \(n)", filled: true) { store.savedDismiss(store.savedChecked) }.fixedSize()
            BlockButton(title: "UNCHECK ESC") { store.savedChecked = [] }.fixedSize()
        }
        .padding(.horizontal, 10).frame(minHeight: 34)
        .background(Theme.green.opacity(0.12))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }
}

/// After a dismiss: how many went, and UNDO.
private struct SavedUndoBar: View {
    let store: Store
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: count == 1 ? String(localized: "Dismissed 1 answer.") : String(localized: "Dismissed \(count) answers."))
                .font(Theme.mono(11, .heavy))
            BlockButton(title: "UNDO ⌘Z") { store.savedUndoDismiss() }.fixedSize()
            Spacer(minLength: 0)
            Button { store.savedUndo = nil } label: { Text(verbatim: "×").font(Theme.mono(12, .heavy)) }
                .buttonStyle(.plain).help("hide").accessibilityLabel("Hide")
        }
        .padding(.horizontal, 10).frame(minHeight: 34)
        .background(Theme.green.opacity(0.12))   // the same slot and tint as the bulk bar
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border).frame(height: Theme.line) }
    }
}

/// The answers by day (PINNED first), one line each, lazy so a thousand stay quick.
private struct SavedList: View {
    let store: Store
    let list: [SavedAnswer]

    var body: some View {
        let groups = store.savedGroups(list)
        let reader = store.savedReader(list)?.id
        let now = Date()
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(groups, id: \.title) { g in
                        Section {
                            ForEach(g.answers) { a in
                                // TODAY and PINNED rows show an age; under a past day's header the clock time, so the column never disagrees with it
                                SavedRow(store: store, answer: a, list: list, reading: a.id == reader,
                                         age: g.title == "TODAY" || g.title == "PINNED" ? answerAge(a.at, now: now) : answerClock(a.at)).id(a.id)
                            }
                        } header: {
                            HStack {
                                Text(verbatim: String(localized: String.LocalizationValue(g.title)))
                                Spacer()
                                Text(verbatim: "\(g.answers.count)")
                            }
                            .font(Theme.mono(10, .heavy)).foregroundStyle(Theme.mute)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Theme.paper)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
                        }
                    }
                }
            }
            .themedScroller()
            .onChange(of: reader) { _, id in if let id { proxy.scrollTo(id, anchor: .center) } }
            .onAppear { if let reader { proxy.scrollTo(reader, anchor: .center) } }
        }
    }
}

private struct SavedRow: View {
    let store: Store
    let answer: SavedAnswer
    let list: [SavedAnswer]
    let reading: Bool
    let age: String

    var body: some View {
        let checked = store.savedChecked.contains(answer.id)
        HStack(spacing: 6) {
            Button { store.savedToggleCheck(answer.id) } label: {
                ZStack {
                    Rectangle().fill(checked ? Theme.ink : Theme.paper)
                    if checked { Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(Theme.paper) }
                }
                .frame(width: 13, height: 13)
                .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5))
                .padding(4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Check")
            .accessibilityValue(checked ? "on" : "off")
            Text(verbatim: answer.isPinned ? "★" : " ").font(.system(size: 12 * Theme.uiScale, weight: .heavy)).foregroundStyle(Theme.green)
                .frame(width: 10).accessibilityHidden(!answer.isPinned)
            Text(verbatim: answer.question).font(Theme.prose(12, .bold)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Text(verbatim: age).font(Theme.mono(10)).foregroundStyle(Theme.mute).fixedSize()
        }
        .padding(.leading, 6).padding(.trailing, 10).frame(minHeight: 28)
        .background(reading ? Theme.green.opacity(0.2) : checked ? Theme.green.opacity(0.08) : Theme.paper)
        .overlay(alignment: .leading) { if reading { Rectangle().fill(Theme.green).frame(width: 4) } }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
        .contentShape(Rectangle())
        .onTapGesture { store.savedClick(answer.id, in: list) }
        .help(answer.question)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(reading ? [.isButton, .isSelected] : .isButton)
    }
}

/// The 2 pt line between list and reader; drag it to give either side more room.
private struct SavedDivider: View {
    let store: Store
    let current: CGFloat
    let total: CGFloat

    var body: some View {
        Rectangle().fill(Theme.border).frame(width: Theme.line)
            .overlay(Color.clear.frame(width: 9).contentShape(Rectangle())
                .onHover { inside in
                    if inside, !store.savedCursorPushed { NSCursor.resizeLeftRight.push(); store.savedCursorPushed = true }
                    if !inside, store.savedCursorPushed { NSCursor.pop(); store.savedCursorPushed = false }
                }
                .onDisappear { if store.savedCursorPushed { NSCursor.pop(); store.savedCursorPushed = false } }
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        if store.savedDragStart == nil { store.savedDragStart = current }
                        store.savedListWidth = max(220, min(total - 300, (store.savedDragStart ?? current) + v.translation.width))
                    }
                    .onEnded { _ in store.savedDragStart = nil }))
            .accessibilityHidden(true)
    }
}

/// The picked answer in full: question, markdown, a COPY row per link, and its actions.
private struct SavedReader: View {
    let store: Store
    let answer: SavedAnswer

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("ANSWER").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.paper)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.green)
                Text(verbatim: meta).font(Theme.mono(11, .bold)).foregroundStyle(Theme.mute).lineLimit(1)
            }
            Text(verbatim: answer.question).font(Theme.prose(18, .bold)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            MarkdownView(text: answer.text)
            ForEach(answerLinks(answer.text), id: \.self) { link in LinkRow(link: link) }
            HStack(spacing: 8) {
                BlockButton(title: "COPY ANSWER", filled: true) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(answer.text, forType: .string)
                }.fixedSize()
                BlockButton(title: answer.isPinned ? "UNPIN" : "PIN") { store.savedPin([answer.id]) }.fixedSize()
                BlockButton(title: "DISMISS") { store.savedDismiss([answer.id]) }.fixedSize()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var meta: String {
        let d = try? Date(answer.at, strategy: .iso8601)
        let when = d.map { _ in "\(answerDay(answer.at, now: Date())) \(answerClock(answer.at))" } ?? ""
        let task = answer.taskRef.map { ref in store.savedTaskChips.first { $0.ref == ref }?.label ?? String(localized: "task \(ref)") }
        return ([when, store.files.paths.managerName] + (task.map { [$0] } ?? []))
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
