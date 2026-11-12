import SwiftUI
import BossCore

struct LeaderboardView: View {
    let store: Store

    private var limitsNote: String? { BossCore.limitsNote(store.preflight?.auth) }

    var body: some View {
        VStack(spacing: 0) {
            Header(title: "LEADERBOARD", trailing: String(localized: "today"))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        stat(String(localized: "TOKENS"), compactTokens(store.usage.total.counted))
                        Spacer()
                        stat(String(localized: "SPEND"), usd(store.totalCost))
                    }
                    // Q32: API key, cloud provider and Enterprise logins report no plan limits.
                    if let note = limitsNote {
                        Text(note).font(Theme.mono(11)).fixedSize(horizontal: false, vertical: true)
                    } else {
                        TimelineView(.periodic(from: .now, by: 15)) { ctx in   // ponytail: 15 s is plenty for a 10-min timeout
                            VStack(spacing: 16) {
                                LimitBar(title: String(localized: "5H LIMIT"), window: store.fiveHour, now: ctx.date)
                                LimitBar(title: String(localized: "WEEKLY LIMIT"), window: store.weekly, now: ctx.date)
                            }
                        }
                    }
                    finishLine
                    breakdown
                }
                .padding(12)
                .themedScroller()
            }
            Controls(store: store)
        }
    }

    /// Q31: "FINISH 5/7 done, waiting on a, b" until the next day starts. Ticks every 15 s for the timeout.
    @ViewBuilder private var finishLine: some View {
        if let f = store.finishProgress {
            // finishSentAt is not observed: checked on every tick.
            TimelineView(.periodic(from: .now, by: 15)) { ctx in   // ponytail: 15 s is plenty for a 10-min timeout
                let alive = Set(store.teams.filter(\.isAlive).map(\.spec.sessionID))
                if f.sentAt == store.finishSentAt, let line = f.line(now: ctx.date, alive: alive) {
                    Text(line).font(Theme.mono(11, .bold)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
        }
    }

    /// (label, tokens, cost, hover). Models have no cost: SPEND comes per session, not per model.
    /// PROJECT hover lists the worktree folders folded into the repo's row.
    private var rows: [(String, Int, Double?, String?)] {
        switch store.usageGroup {
        case .team:
            let cost = store.costByName
            return store.usage.byTeam.map { ($0.key, $0.value.counted, cost[$0.key], nil) }
        case .model:
            return store.usage.byModel.map { ($0.key, $0.value.counted, nil, nil) }
        case .project:
            let roots = store.repoRoots
            return projectRows(byDir: store.usage.byDir, cost: store.costByDir, root: roots.root).map {
                ($0.label, $0.tokens, $0.cost,
                 $0.folded.isEmpty ? nil : "Includes worktrees:\n" + $0.folded.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n"))
            }
        case .trend:
            return []
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.mono(10, .bold)).tracking(1.5)
            Text(value).font(Theme.mono(26, .heavy))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.lowercased())
        .accessibilityValue(value)
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(UsageGroup.allCases, id: \.self) { g in
                    Button { store.usageGroup = g } label: {
                        Text(LocalizedStringKey(g.rawValue)).font(Theme.mono(11, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 26)
                            .foregroundStyle(store.usageGroup == g ? Theme.paper : Theme.ink)
                            .background(store.usageGroup == g ? Theme.ink : Theme.paper)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("usage by \(g.rawValue.lowercased())")
                    .accessibilityAddTraits(store.usageGroup == g ? .isSelected : [])
                    .overlay(alignment: .trailing) {
                        if g != UsageGroup.allCases.last { Rectangle().fill(Theme.border).frame(width: Theme.line) }
                    }
                }
            }
            .boxed(Theme.border)
            .padding(.bottom, 4)
            if store.usageGroup == .trend { TrendView(store: store) }
            else if rows.isEmpty { Text("—").font(Theme.mono(11)).foregroundStyle(Theme.mute) }
            ForEach(rows.sorted { $0.1 > $1.1 }, id: \.0) { row in
                HStack {
                    Text(row.0).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    // Never truncated: the name gives way instead.
                    Text(compactTokens(row.1) + (row.2.map { " · " + usd($0) } ?? ""))
                        .fontWeight(.bold).fixedSize()
                }
                .font(Theme.mono(11)).padding(.vertical, 3)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.rule).frame(height: 1) }
                .help(row.3 ?? "")
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct LimitBar: View {
    let title: String
    let window: RateWindow?
    let now: Date

    var body: some View {
        let used = min(max(window?.used ?? 0, 0), 100)
        // Inverted, not red, near the wall: red is reserved for "needs you".
        let hot = used >= 90
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).tracking(1.5)
                Spacer()
                Text(window == nil ? "—" : Int(used).formatted(.percent))
            }
            .font(Theme.mono(10, .bold))
            GeometryReader { g in
                Rectangle().fill(Theme.ink).frame(width: g.size.width * used / 100)
            }
            .frame(height: hot ? 22 : 16).boxed(Theme.border)
            HStack {
                Text("resets in")
                Spacer()
                Text(window?.resetsAt.map { countdown(from: now, to: $0) } ?? String(localized: "waiting for data")).fontWeight(.bold)
            }
            .font(Theme.mono(11))
        }
        // One element: "5h limit, 42% used, resets in 2h10m" rather than five fragments.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.lowercased())
        .accessibilityValue(window == nil ? String(localized: "no data yet")
            : String(localized: "\(Int(used).formatted(.percent)) used, resets in \(window?.resetsAt.map { countdown(from: now, to: $0) } ?? String(localized: "unknown"))"))
    }
}

struct Controls: View {
    let store: Store

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 0) {
                cell(String(localized: "START")) { store.start() }
                Rectangle().fill(Theme.border).frame(width: Theme.line)
                cell(String(localized: "FINISH")) { store.finish() }
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 0) {
                cell(String(localized: "RESTART")) { store.restart() }
                Rectangle().fill(Theme.border).frame(width: Theme.line)
                cell(String(localized: "AFK") + (store.afk ? " ●" : " ○"), filled: store.afk, label: String(localized: "AFK"),
                     value: store.afk ? String(localized: "on") : String(localized: "off")) { store.toggleAFK() }
            }
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            // REMOTE is manager only; "…" while waiting for its turn to end before relaunching.
            HStack(spacing: 0) {
                cell(String(localized: "REMOTE") + " " + (store.remotePending ? "…" : store.remote ? "●" : "○"),
                     filled: store.remote, label: String(localized: "Remote"),
                     value: store.remotePending ? String(localized: "switching") : store.remote ? String(localized: "on") : String(localized: "off")) { store.toggleRemote() }
                Rectangle().fill(Theme.border).frame(width: Theme.line)
                // Skills + plugins in every live session. "RELOAD 2/5" while some are busy.
                cell(store.reload?.label ?? "RELOAD", filled: store.reload != nil) { store.startReload() }
            }
            // IMPORT resumes an existing session in the next free tile. GCLOUD AUTH only when turned on in SETTINGS and gcloud
            // is installed; dot: ● credentials valid, ○ expired, blank while unchecked.
            Rectangle().fill(Theme.border).frame(height: Theme.line)
            HStack(spacing: 0) {
                cell(String(localized: "IMPORT")) { ImportModel.shared.show(claudeHome: store.files.claudeHome) }
                if store.gcloudPath != nil {
                    Rectangle().fill(Theme.border).frame(width: Theme.line)
                    cell(gcloudButtonLabel(busy: store.gcloudBusy, ok: store.gcloudOK), filled: store.gcloudBusy != nil,
                         label: store.gcloudBusy == nil ? String(localized: "gcloud auth") : String(localized: "Cancel gcloud auth"),
                         value: store.gcloudBusy ?? store.gcloudOK.map { $0 ? String(localized: "credentials valid") : String(localized: "credentials expired") } ?? "") {
                        if store.gcloudBusy == nil { store.startGcloudAuth() } else { store.cancelGcloudAuth() }
                    }
                }
            }
        }
        .frame(height: 224)
    }

    /// `label` / `value` replace the ●/○ glyphs for VoiceOver; nil reads the title.
    private func cell(_ title: String, filled: Bool = false, label: String? = nil, value: String = "",
                      _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Theme.mono(14, .heavy)).tracking(2).lineLimit(1).minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(filled ? Theme.paper : Theme.ink)
                .background(filled ? Theme.ink : Theme.paper)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityValue(value)
    }
}
