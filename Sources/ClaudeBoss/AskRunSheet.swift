import AppKit
import SwiftUI
import BossCore

/// Modal over the window: what the manager wants to run and why. The command is shown in
/// full and unmasked; nothing runs without a click on RUN.
struct AskRunSheet: View {
    let store: Store
    let run: PendingRun

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: "\(store.files.paths.managerName) WANTS TO RUN A COMMAND",
                   trailing: run.req.interactive ? String(localized: "OPENS TERMINAL") : String(localized: "RUNS IN BACKGROUND"))
            VStack(alignment: .leading, spacing: 10) {
                (run.req.why.isEmpty ? Text("(no reason given)") : Text(verbatim: run.req.why)).font(Theme.prose(12))
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView([.vertical, .horizontal]) {
                    Text(run.req.cmd).font(Theme.mono(12)).textSelection(.enabled)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 120, maxHeight: .infinity)
                .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                if store.runQueue.count > 1 {
                    Text("\(store.runQueue.count - 1) MORE WAITING").font(Theme.mono(10, .heavy)).foregroundStyle(Theme.mute)
                }
            }.padding(14)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                BlockButton(title: "COPY") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(run.req.cmd, forType: .string)
                }.frame(width: 90)
                Spacer()
                BlockButton(title: "CANCEL") { store.cancelRun(run) }.frame(width: 90)
                    .keyboardShortcut(.cancelAction)
                BlockButton(title: "RUN", filled: true) { store.startRun(run) }.frame(width: 90)
            }.padding(10)
        }
        .frame(width: 560, height: 360)
        .background(Theme.paper)
        .foregroundStyle(Theme.ink)
        .id(run.id)
    }
}
