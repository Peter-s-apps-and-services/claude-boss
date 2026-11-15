import AppKit
import SwiftUI
import BossCore

/// Title bar button next to SETTINGS. UPDATE (green dot blinks while a newer version is on origin) ->
/// Clawd hammering the version while it builds in the background -> RELAUNCH TO vX when ready, or UPDATE FAILED.
/// UPDATE CHECK FAILED when origin could not be checked several times in a row; click shows why.
struct UpdateButton: View {
    let updater: Updater

    var body: some View {
        Button { updater.topBarClick() } label: {
            HStack(spacing: 4) {
                switch updater.phase {
                case _ where updater.installing: Text("INSTALLING…").font(Theme.mono(11, .heavy))
                case .building: HammerClawd(version: "v" + updater.buildingVersion)
                case .ready: Text("RELAUNCH TO v\(updater.readyVersion)").font(Theme.mono(11, .heavy))
                case .failed: Text("UPDATE FAILED").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.warn)
                case .idle where updater.checkFailed && !updater.updateAvailable:
                    Text("UPDATE CHECK FAILED").font(Theme.mono(11, .heavy)).foregroundStyle(Theme.warn)
                case .idle:
                    Text("UPDATE").font(Theme.mono(11, .heavy))
                    if updater.updateAvailable { BlinkDot() }
                }
            }
            .topBarLabel(active: updater.phase == .ready, fill: Theme.activeGreen)
        }
        .buttonStyle(.plain).help(updater.tooltip)
        .padding(.trailing, 8)
    }
}

/// 1 Hz on/off blink (like a red tile); a steady dot under Reduce Motion or while hidden.
/// Not a 30 fps soft pulse: every TimelineView frame re-evaluates the window's SwiftUI graph,
/// and with 16 terminals that pulse cost 50-70% of a core for one 7-pt dot (M3 soak).
struct BlinkDot: View {
    var body: some View {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !WindowVisibility.shared.visible {
            dot(on: true)
        } else {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                dot(on: Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0)
            }
        }
    }

    private func dot(on: Bool) -> some View {
        Circle().fill(Theme.green).frame(width: 7, height: 7).opacity(on ? 1 : 0.25)
    }
}

struct UpdateSheet: View {
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: updater.log.isEmpty ? "ARE YOU SURE?" : "UPDATE", trailing: "v\(updater.current) · \(updater.sha)")
            VStack(alignment: .leading, spacing: 8) {
                if updater.log.isEmpty {
                    Text("RUNNING   v\(updater.current) · \(updater.sha)").font(Theme.mono(12, .bold))
                    Text(updater.target.isEmpty ? "NO NEWER VERSION FOUND" : "UPDATE TO  \(updater.target)").font(Theme.mono(12, .bold))
                    Text("UPDATE pulls and builds in the background; keep working. When the build is ready, the top bar shows RELAUNCH TO the new version. Nothing is replaced until you confirm, and your sessions resume after the relaunch.")
                        .font(Theme.mono(11)).foregroundStyle(Theme.mute)
                    if !updater.target.isEmpty {
                        Text("WHAT'S NEW").font(Theme.mono(11, .heavy))
                        ScrollView { MarkdownView(text: updater.changelog).padding(6).frame(maxWidth: .infinity, alignment: .leading) }
                            .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                    } else {
                        Text(updater.tooltip).font(Theme.mono(11)).foregroundStyle(Theme.mute)
                        Spacer()
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text(updater.log).font(Theme.mono(11)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                            Color.clear.frame(height: 1).id("end")
                        }
                        .onChange(of: updater.log) { proxy.scrollTo("end") }
                    }
                    .overlay(Rectangle().stroke(Theme.border, lineWidth: Theme.line))
                }
            }.padding(14).frame(maxHeight: .infinity)
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 8) {
                Spacer()
                BlockButton(title: updater.log.isEmpty ? "CANCEL" : "CLOSE") { updater.sheetOpen = false }.frame(width: 90)
                    .keyboardShortcut(.cancelAction)
                if updater.running {
                    BlockButton(title: updater.installing ? "INSTALLING…" : "BUILDING…", filled: true) {}.frame(width: 130).disabled(true)
                } else if updater.phase == .ready {
                    BlockButton(title: "RELAUNCH", filled: true) { updater.sheetOpen = false; updater.confirmRelaunch() }.frame(width: 130)
                } else if (updater.log.isEmpty || updater.phase == .failed) && updater.hasRepo {
                    BlockButton(title: updater.phase == .failed && !updater.log.isEmpty ? "RETRY" : "UPDATE", filled: true) { updater.sheetOpen = false; updater.apply() }.frame(width: 130)
                }
            }.padding(10)
        }
        .frame(width: 600, height: 460)
        .background(Theme.paper).foregroundStyle(Theme.ink)
    }
}

/// Title bar MAIL indicator for the email-watch job: ● green ok, amber failed/overdue,
/// grey not loaded, plus a live countdown to the next run. Click opens run.log (read only).
struct MailButton: View {
    let status: MailStatus

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Button {
                if let dir = mailWatchDir(home: NSHomeDirectory(), edition: appEdition, isTest: ProcessInfo.processInfo.environment["BOSS_VAULT"] != nil) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: dir + "/run.log"))
                }
            } label: {
                HStack(spacing: 4) {
                    Circle().fill(color(status.dot(now: ctx.date))).frame(width: 7, height: 7)
                    Text("MAIL").font(Theme.mono(11, .heavy))
                    let c = status.countdown(now: ctx.date)
                    if !c.isEmpty { Text(c).font(Theme.mono(11)).monospacedDigit() }
                }
                .padding(.horizontal, 4).frame(height: 16)
                .overlay(Rectangle().strokeBorder(Theme.border, lineWidth: 2))
            }
            .buttonStyle(.plain).help(status.tooltip(now: ctx.date))
        }
        .padding(.trailing, 8)
    }

    private func color(_ d: MailDot) -> Color {
        switch d { case .green: Theme.green; case .amber: Theme.warn; case .grey: Theme.mute }
    }
}
