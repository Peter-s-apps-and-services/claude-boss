import AppKit
import SwiftUI
import BossCore

/// Menu bar commands, so every day action and every terminal is reachable without a mouse.
/// Shortcuts are Cmd+Shift or Cmd+Option combos: plain Ctrl/Option keys belong to the
/// terminals, and Cmd+=/-/0 are the TEXT size (main.swift's key monitor).
struct BossCommands: Commands {
    var body: some Commands {
        CommandMenu("Day") {
            Button("Start") { BossApp.store.start() }.keyboardShortcut("s", modifiers: [.command, .shift])
            // A chord is easy to hit by habit, so these two ask first; the buttons do not.
            Button("Finish…") {
                if confirm(String(localized: "Finish the day?"), button: String(localized: "Finish")) { BossApp.store.finish() }
            }.keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Restart…") {
                if confirm(String(localized: "Restart the manager?"), button: String(localized: "Restart")) { BossApp.store.restart() }
            }.keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button("Saved Answers") { BossApp.store.openSaved() }.keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            Button("Toggle AFK") { BossApp.store.toggleAFK() }.keyboardShortcut("a", modifiers: [.command, .shift])
            Button("Toggle Remote") { BossApp.store.toggleRemote() }.keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Reload Skills and Plugins") { BossApp.store.startReload() }.keyboardShortcut("l", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                let store = BossApp.store
                store.setupDraft = SetupDraft(store.files.config)
            }
            .keyboardShortcut(",", modifiers: .command)
            Button("Update…") { BossApp.store.updater.open() }.keyboardShortcut("u", modifiers: [.command, .shift])
        }
        CommandMenu("Terminals") {
            Button("Manager") { focusTerminal(BossApp.store.manager) }.keyboardShortcut("0", modifiers: [.command, .option])
            ForEach(1...9, id: \.self) { i in
                Button("Team \(i)") {
                    let teams = BossApp.store.teams
                    focusTerminal(i <= teams.count ? teams[i - 1] : nil)
                }
                .keyboardShortcut(KeyEquivalent(Character(String(i))), modifiers: .command)
            }
            Divider()
            Button("Next Terminal") { cycleTerminal(forward: true) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Previous Terminal") { cycleTerminal(forward: false) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("Return to Matrix") { BossApp.store.focused = nil }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
        }
    }
}

/// A modal yes/no: true only for the default button (Return), never for Cancel (Esc).
@MainActor private func confirm(_ question: String, button: String) -> Bool {
    precondition(!question.isEmpty && !button.isEmpty)
    let alert = NSAlert()
    alert.messageText = question
    alert.addButton(withTitle: button)
    alert.addButton(withTitle: String(localized: "Cancel"))
    return alert.runModal() == .alertFirstButtonReturn
}

/// Manager first, then tiles in matrix order.
@MainActor private var terminals: [Session] {
    ([BossApp.store.manager] + BossApp.store.teams).compactMap { $0 }
}

@MainActor private func cycleTerminal(forward: Bool) {
    let all = terminals
    guard !all.isEmpty else { return }
    let responder = NSApp.keyWindow?.firstResponder
    let current = all.firstIndex { $0.terminal === responder }
    focusTerminal(all[cycledIndex(from: current, count: all.count, forward: forward)])
}

/// Gives a terminal the keyboard. While a tile is expanded only that tile is on screen, so
/// another team's tile is expanded in its place; the terminal joins the window on the next pass.
@MainActor private func focusTerminal(_ s: Session?) {
    guard let s else { NSSound.beep(); return }
    let store = BossApp.store
    if store.focused != nil, !s.isManager, store.focused !== s { store.focused = s }
    DispatchQueue.main.async {
        guard let window = s.terminal.window else { return }
        window.makeFirstResponder(s.terminal)
    }
}
