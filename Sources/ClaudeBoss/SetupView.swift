import AppKit
import SwiftUI
import Observation
import BossCore

/// The setup form's draft. An @Observable model because @State is unavailable here (no Xcode).
@MainActor @Observable
final class SetupDraft: Identifiable {
    var name: String
    var workspace: String
    var projectsDir: String
    /// Text, so a half-typed value stays editable; checked on save.
    var approveAllMinutes: String
    var autoTrust: Bool
    var gcloud: Bool
    var autoRecover: Bool
    /// SETTINGS: global skill names hidden inside Boss sessions, as typed.
    var hiddenSkills: String
    var rules = ""
    /// First run: seed the starter-kit tasks into the new Tasks.md. Opt-in, offered first in the first-run list.
    var starter = false
    var problem: String?
    /// SETTINGS: the result of ADD STARTER TASKS.
    var starterNote: String?
    private let base: UserConfig

    init(_ c: UserConfig) {
        base = c
        name = c.name
        workspace = c.workspace
        projectsDir = c.projectsDir
        approveAllMinutes = String(c.approveAllMinutes)
        autoTrust = c.autoTrust
        gcloud = c.gcloud
        autoRecover = c.autoRecover
        hiddenSkills = c.hiddenSkills.joined(separator: " ")
    }

    /// Keeps the fields the sheet does not show (notesRoot, blockedDirs).
    var config: UserConfig {
        var c = base
        c.name = name
        c.workspace = workspace
        c.projectsDir = projectsDir
        c.approveAllMinutes = Int(approveAllMinutes.trimmingCharacters(in: .whitespaces)) ?? 0   // 0: refused by problem()
        c.autoTrust = autoTrust
        c.gcloud = gcloud
        c.autoRecover = autoRecover
        c.hiddenSkills = parseSkillNames(hiddenSkills)
        // A new workspace has no Obsidian vault around it: links resolve inside it.
        if workspace != base.workspace { c.notesRoot = nil }
        return c
    }
}

extension Store {
    /// Validates, writes config.json and reloads paths. First run: then boots the app.
    /// Returns why it could not save, or nil.
    func saveSetup(_ draft: SetupDraft) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let c = draft.config.normalized(home: home)
        if let p = c.problem(isDir: { path in
            var d: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &d) && d.boolValue
        }) { return p }
        do { try files.saveConfig(c) } catch { return String(localized: "Could not save: \(error.localizedDescription)") }
        let firstRun = files.needsSetup
        files = AppFiles.make()
        assert(!files.needsSetup)
        setupDraft = nil
        if firstRun {
            setupRules = draft.rules
            setupStarter = draft.starter
            boot()
        } else {
            // A new workspace folder needs its starter files; never overwrites existing ones.
            do { try files.seedVault() } catch { self.error = String(localized: "Setup failed: \(error.localizedDescription)") }
            // Rewrites the session settings (hidden skills) for sessions started from now on.
            if port > 0 { do { try files.writeSessionSettings(port: port) } catch { self.error = String(localized: "Setup failed: \(error.localizedDescription)") } }
        }
        return nil
    }
}

/// First-run setup, and SETTINGS later: name, workspace, projects folder.
struct SetupSheet: View {
    let store: Store
    let draft: SetupDraft
    let firstRun: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: firstRun ? "WELCOME TO CLAUDE BOSS" : "SETTINGS",
                   trailing: firstRun ? String(localized: "FIRST-RUN SETUP") : String(localized: "APPLIES TO SESSIONS STARTED AFTER SAVE"))
            // Scrolls between the pinned title and buttons: at a large TEXT size the form is taller than the sheet.
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    field("YOUR NAME", "what the manager and teams call you", \.name)
                    field("WORKSPACE FOLDER", "Tasks.md, Rules.md and Logs/ live here (any folder; an Obsidian vault works)",
                          \.workspace, pick: true)
                    field("PROJECTS FOLDER", "the manager runs here and looks here for projects", \.projectsDir, pick: true)
                    if firstRun {
                        toggle("RECOMMENDED: add starter tasks, beginning with your first real task, so day one is not an empty board. Then setup guides (email, Slack, Taste folder, /log, ...); the manager walks you through each one: do, skip or change any", \.starter)
                    }
                    toggle("Trust folders automatically (answers Claude Code's \"trust this folder?\" for the manager and every team; off: you answer it in the tile)", \.autoTrust)
                    if !appEdition.isHome {   // one gcloud login per Mac user: it belongs to the work app
                        toggle("Show GCLOUD AUTH (checks your gcloud login every 10 min; for teams that use Google Cloud)", \.gcloud)
                    }
                    if firstRun {
                        Text("YOUR STANDING RULES (OPTIONAL)").font(Theme.mono(10, .heavy)).padding(.top, 6)
                        Text("One per line, e.g. \"Never touch ~/Documents/Private\". Added to Rules.md; edit later with EDIT RULES.")
                            .font(Theme.mono(10)).foregroundStyle(Theme.mute)
                        TextEditor(text: Binding(get: { draft.rules }, set: { draft.rules = $0 }))
                            .font(Theme.mono(11)).scrollContentBackground(.hidden).padding(4).boxed().frame(height: 80)
                    } else {
                        toggle("Auto-recover stuck teams (nudges a team stuck 10+ min on an open task, restarts it from its log if the nudge gets no answer, tells the manager; applies when you press SAVE, no restart)", \.autoRecover)
                        field("APPROVE ALL MINUTES", "a tile's APPROVE ALL switches itself off after this long (1–1440)",
                              \.approveAllMinutes)
                        field("HIDE SKILLS IN BOSS", "global skills Boss sessions do not load (names, space separated); your normal Claude keeps them. Boss's own skills are boss:plan, ...",
                              \.hiddenSkills)
                        Text("Standing rules: EDIT RULES in the manager column. A test instance (BOSS_VAULT) ignores the workspace.")
                            .font(Theme.mono(10)).foregroundStyle(Theme.mute).padding(.top, 6)
                        HStack(spacing: 8) {
                            BlockButton(title: "ADD STARTER TASKS") { addStarter() }.frame(width: 150)
                            Text(draft.starterNote ?? String(localized: "adds the starter tasks missing from your task list; existing lines stay as they are"))
                                .font(Theme.mono(10)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(14)
            }
            // Outside the scroll view: SAVE's refusal shows next to SAVE, not at the bottom of a scrolled-away form.
            if let p = draft.problem {
                Text(p).font(Theme.mono(11, .bold)).foregroundStyle(Theme.accent).padding(.horizontal, 14).padding(.vertical, 6)
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                Text(store.files.configFile.path).font(Theme.mono(9)).foregroundStyle(Theme.mute).lineLimit(1)
                Spacer()
                if !firstRun {
                    BlockButton(title: "CANCEL") { store.setupDraft = nil }.frame(width: 80)
                }
                BlockButton(title: firstRun ? "START" : "SAVE", filled: true) {
                    draft.problem = store.saveSetup(draft)
                }
                .frame(width: 90).keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .frame(width: 560, height: 580)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        // The first-run sheet cannot be dismissed: nothing works without a config.
        .interactiveDismissDisabled(firstRun)
    }

    private func field(_ title: LocalizedStringKey, _ hint: LocalizedStringKey, _ key: ReferenceWritableKeyPath<SetupDraft, String>,
                       pick: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Theme.mono(10, .heavy)).padding(.top, 6)
            Text(hint).font(Theme.mono(10)).foregroundStyle(Theme.mute)
            HStack(spacing: 6) {
                TextField("", text: Binding(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 }))
                    .textFieldStyle(.plain).font(Theme.mono(11)).padding(5).boxed()
                if pick {
                    BlockButton(title: "CHOOSE…") { choose(key) }.frame(width: 70)
                }
            }
        }
    }

    private func toggle(_ label: LocalizedStringKey, _ key: ReferenceWritableKeyPath<SetupDraft, Bool>) -> some View {
        Toggle(isOn: Binding(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })) {
            Text(label).font(Theme.mono(10)).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(BoxToggleStyle()).padding(.top, 6)
    }

    private func addStarter() {
        do {
            let n = try store.addMissingStarterTasks().count
            draft.starterNote = n == 0 ? String(localized: "All starter tasks are already in your task list.")
                : String(localized: "Starter tasks added to Tasks.md: \(n).")
        } catch { draft.starterNote = String(localized: "Could not write Tasks.md: \(error.localizedDescription)") }
    }

    /// Native folder picker; it can also create the folder.
    private func choose(_ key: ReferenceWritableKeyPath<SetupDraft, String>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        let current = expandPath(draft[keyPath: key], home: NSHomeDirectory())
        if current.hasPrefix("/") { panel.directoryURL = URL(fileURLWithPath: current) }
        if panel.runModal() == .OK, let url = panel.url { draft[keyPath: key] = url.path }
    }
}

/// Title bar button next to COLORS.
struct SettingsButton: View {
    let store: Store

    var body: some View {
        Button { store.setupDraft = SetupDraft(store.files.config) } label: {
            Text("SETTINGS").font(Theme.mono(11, .heavy)).padding(.horizontal, 4).frame(height: 16)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
        }
        .buttonStyle(.plain).help("Your name, folders, folder trust, GCLOUD and APPROVE ALL time limit")
        .padding(.trailing, 8)
    }
}
