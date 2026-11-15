import Observation
import SwiftUI
import BossCore

/// State for the import sheet. An @Observable object, not @State: the @State macro
/// plugin ships only with Xcode. A singleton so Store.swift needs no new field.
@MainActor @Observable
final class ImportModel {
    static let shared = ImportModel()
    var open = false
    var loading = false
    var sessions: [PastSession] = []
    var picked: PastSession?
    /// Filters the list by title or folder as the user types.
    var query = ""
    var name = ""
    var task = ""
    /// The user confirmed a recently active session is closed in its other terminal.
    var confirmedClosed = false
    var error: String?

    /// Lists transcripts off the main thread: heads of ~180 files can take a moment.
    func show(claudeHome: URL) {
        open = true; loading = true; picked = nil; error = nil; query = ""
        Task.detached {
            let list = recentSessions(claudeHome: claudeHome)
            await MainActor.run { self.sessions = list; self.loading = false }
        }
    }

    /// The team name comes from the title (unique among live tiles); the task starts empty
    /// because the title says what the session was, not what the user wants next.
    func pick(_ s: PastSession, store: Store) {
        picked = s
        let taken = Set(store.teams.filter(\.isAlive).map(\.spec.name))
        name = importTeamName(title: s.title, folder: URL(fileURLWithPath: s.dir).lastPathComponent,
                              taken: taken, store.files.paths)
        task = ""
        confirmedClosed = false
        error = nil
    }

    func submit(_ store: Store) {
        guard let p = picked else { return }
        // Required here only: `boss import` (the manager's CLI) still falls back to the title.
        guard !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            error = String(localized: "type a task for the team first"); return
        }
        error = store.importSession(id: p.id, name: name, task: task, force: confirmedClosed)
        if error == nil { open = false }
    }
}

struct ImportSheet: View {
    let store: Store
    let model: ImportModel
    /// A property wrapper, not a macro, so it builds without Xcode.
    @FocusState private var focus: Field?
    private enum Field: Hashable { case search, task }

    var body: some View {
        VStack(spacing: 0) {
            Header(title: "IMPORT SESSION", trailing: tildePath(store.files.claudeHome.path) + String(localized: " · newest first"))
            if let p = model.picked { form(p) } else { list }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                if let e = model.error {
                    Text(e).font(Theme.mono(10, .bold)).foregroundStyle(Theme.accent).lineLimit(2)
                }
                Spacer()
                if model.picked != nil {
                    BlockButton(title: "BACK") { model.picked = nil; model.error = nil }.frame(width: 80)
                    BlockButton(title: "IMPORT", filled: true) { model.submit(store) }.frame(width: 100)
                        .disabled(model.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                BlockButton(title: "CANCEL") { model.open = false }.frame(width: 80)
            }
            .padding(8)
        }
        .frame(width: 760, height: 580)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
    }

    private var list: some View {
        VStack(spacing: 0) {
            TextField("search title or folder", text: Binding(get: { model.query }, set: { model.query = $0 }))
                .textFieldStyle(.plain).font(Theme.mono(11)).padding(5).boxed().padding(8)
                .focused($focus, equals: .search)
                .accessibilityLabel("Search sessions")
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            rows
        }
        .onAppear { focus = .search }
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if model.loading { Text("reading transcripts…").padding(10) }
                let shown = filterSessions(model.sessions, query: model.query)
                if !model.loading && shown.isEmpty {
                    Text(model.sessions.isEmpty ? "no sessions found" : "no match").padding(10)
                }
                ForEach(shown) { s in
                    Button { model.pick(s, store: store) } label: { row(s) }.buttonStyle(.plain)
                        .accessibilityLabel("\(s.title), in \(tilde(s.dir))")
                        .accessibilityValue(mayBeOpenElsewhere(s)
                            ? String(localized: "may be open elsewhere, last active \(s.lastActivity.formatted(.relative(presentation: .named)))")
                            : String(localized: "last active \(s.lastActivity.formatted(.relative(presentation: .named)))"))
                        .accessibilityHint("Pick this session to import")
                    Rectangle().fill(Theme.rule).frame(height: 1)
                }
            }
            .themedScroller()
        }
        .font(Theme.mono(11))
    }

    private func row(_ s: PastSession) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(tilde(s.dir)).font(Theme.mono(11, .heavy)).lineLimit(1)
                Spacer()
                if mayBeOpenElsewhere(s) { Text("MAY BE OPEN ELSEWHERE").font(Theme.mono(9, .heavy)) }
                Text(s.lastActivity.formatted(.relative(presentation: .named))).foregroundStyle(Theme.mute)
            }
            Text(s.title).lineLimit(1).foregroundStyle(Theme.mute)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func form(_ p: PastSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tilde(p.dir)).font(Theme.mono(12, .heavy))
            Text("session \(p.id)").foregroundStyle(Theme.mute)
            Text(p.title).foregroundStyle(Theme.mute).lineLimit(2)
            Text("TEAM NAME").font(Theme.mono(10, .heavy))
            TextField("team-name", text: Binding(get: { model.name }, set: { model.name = $0 }))
                .textFieldStyle(.plain).padding(5).boxed()
                .accessibilityLabel("Team name")
            Text("TASK").font(Theme.mono(10, .heavy))
            TextField("what should this team do now?", text: Binding(get: { model.task }, set: { model.task = $0 }))
                .textFieldStyle(.plain).padding(5).boxed()
                .focused($focus, equals: .task)
                .accessibilityLabel("Task")
                .onSubmit { model.submit(store) }
            if mayBeOpenElsewhere(p) {
                // Two processes resuming one id fork its transcript: make the user say it is closed.
                Toggle(isOn: Binding(get: { model.confirmedClosed }, set: { model.confirmedClosed = $0 })) {
                    Text("Changed \(p.lastActivity.formatted(.relative(presentation: .named))): it may still be open in another terminal. I closed it there, import anyway.")
                }
                .toggleStyle(BoxToggleStyle())
            }
            Spacer()
        }
        .font(Theme.mono(11)).padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { focus = .task }
    }

    private func tilde(_ path: String) -> String {
        path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}
