import SwiftUI
import BossCore

/// TREND tab: estimated spend per day (30 / 90 days) or per hour (7 days), filtered by team,
/// project and model, with limit resets marked. Closed days come from store.history, today
/// from the live ledger. Spend is API list prices, not Claude Code's SPEND.
struct TrendView: View {
    let store: Store

    private struct Bar: Identifiable {
        let id: String, when: String, tokens: Int, cost: Double, help: String, shaded: Bool
    }
    private struct Marker: Identifiable {
        let id: Double, dashed: Bool, help: String
    }
    private struct Chart {
        var bars: [Bar] = [], markers: [Marker] = []
        var total = 0.0, peak = 0.0
        var start = Date(), end = Date()
        var teams: [String] = [], projects: [String] = [], models: [String] = []
    }

    private static let ranges: [(days: Int, label: String)] = [(30, "30D"), (90, "90D"), (0, "7D HOURLY")]
    private var cal: Calendar { .current }
    private var hourly: Bool { store.trendDays == 0 }

    var body: some View {
        let c = chart()
        VStack(alignment: .leading, spacing: 6) {
            rangeBar
            HStack(spacing: 4) {
                filter(String(localized: "TEAM"), Binding(get: { store.trendTeam }, set: { store.trendTeam = $0 }), c.teams)
                filter(String(localized: "PROJECT"), Binding(get: { store.trendProject }, set: { store.trendProject = $0 }), c.projects)
                filter(String(localized: "MODEL"), Binding(get: { store.trendModel }, set: { store.trendModel = $0 }), c.models)
            }
            Text(String(localized: "≈ \(usd(c.total, digits: 0)) est.")).font(Theme.mono(11, .bold))
            Text(String(localized: "Estimate from API list prices; SPEND above is Claude Code's own number."))
                .font(Theme.mono(9)).foregroundStyle(Theme.mute).fixedSize(horizontal: false, vertical: true)
            Text(usd(c.peak, digits: c.peak < 10 ? 2 : 0)).font(Theme.mono(9)).foregroundStyle(Theme.mute)
            plot(c).frame(height: 90).padding(Theme.line).boxed(Theme.rule)
            HStack {
                Text(verbatim: c.bars.first?.when ?? "")
                Spacer()
                Text(verbatim: c.bars.last?.when ?? "")
            }
            .font(Theme.mono(9)).foregroundStyle(Theme.mute)
            Text(hourly ? String(localized: "| 5h reset · shaded: 5h windows (recorded only)")
                        : String(localized: "| weekly reset"))
                .font(Theme.mono(9)).foregroundStyle(Theme.mute)
        }
    }

    private var rangeBar: some View {
        HStack(spacing: 0) {
            ForEach(Self.ranges.indices, id: \.self) { i in
                let r = Self.ranges[i]
                let on = store.trendDays == r.days
                Button { store.trendDays = r.days } label: {
                    Text(LocalizedStringKey(r.label)).font(Theme.mono(10, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .foregroundStyle(on ? Theme.paper : Theme.ink)
                        .background(on ? Theme.ink : Theme.paper)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .overlay(alignment: .trailing) {
                    if i < Self.ranges.count - 1 { Rectangle().fill(Theme.border).frame(width: Theme.line) }
                }
            }
        }
        .boxed(Theme.border)
    }

    /// "TEAM all" until a value is picked; the menu lists every value found in the range.
    private func filter(_ title: String, _ value: Binding<String?>, _ values: [String]) -> some View {
        let current = value.wrappedValue
        let all = String(localized: "all")
        return Menu {
            Button(current == nil ? "✓ " + all : all) { value.wrappedValue = nil }
            ForEach(values, id: \.self) { v in
                Button(v == current ? "✓ " + v : v) { value.wrappedValue = v }
            }
        } label: {
            Text(verbatim: title + " " + (current ?? all)).font(Theme.mono(10, .bold)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, minHeight: 20).padding(.horizontal, 4).contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .boxed(Theme.border)
        .accessibilityLabel(title.lowercased())
        .accessibilityValue(current ?? all)
    }

    private func plot(_ c: Chart) -> some View {
        GeometryReader { g in
            let thin = g.size.width / CGFloat(max(c.bars.count, 1)) < 4
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(c.bars) { b in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Rectangle().fill(Theme.ink)
                            .frame(height: c.peak > 0 && b.cost > 0 ? max(1, g.size.height * CGFloat(b.cost / c.peak)) : 0)
                            .padding(.horizontal, thin ? 0 : 0.5)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(b.shaded ? Theme.rule : Color.clear)
                    .contentShape(Rectangle())
                    .help(b.help)
                    .accessibilityElement()
                    .accessibilityLabel(b.when)
                    .accessibilityValue(b.help)
                }
            }
            .overlay { markerLayer(c, g.size) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "spend trend, \(hourly ? 7 : store.trendDays) days, about \(usd(c.total, digits: 0)) estimated"))
    }

    /// A recorded reset. 7 pt wide so the hover finds it.
    private func markerLayer(_ c: Chart, _ size: CGSize) -> some View {
        let span = c.end.timeIntervalSince(c.start)
        let s = c.start.timeIntervalSince1970
        return ZStack(alignment: .topLeading) {
            ForEach(c.markers) { m in
                Path { p in p.move(to: CGPoint(x: 3.5, y: 0)); p.addLine(to: CGPoint(x: 3.5, y: size.height)) }
                    .stroke(Theme.mute, style: StrokeStyle(lineWidth: 1, dash: m.dashed ? [2, 2] : []))
                    .frame(width: 7, height: size.height)
                    .contentShape(Rectangle())
                    .help(m.help)
                    .accessibilityElement()
                    .accessibilityLabel(m.help)
                    .position(x: size.width * CGFloat((m.id - s) / span), y: size.height / 2)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func chart() -> Chart {
        let days = hourly ? 7 : store.trendDays
        let today = cal.startOfDay(for: Date())
        var c = Chart()
        c.start = cal.date(byAdding: .day, value: 1 - days, to: today)!
        c.end = cal.date(byAdding: .day, value: 1, to: today)!
        let first = historyDay(c.start, cal)
        // Live rows for today only: after midnight the ledger holds yesterday until its next scan,
        // while history may already have absorbed it.
        let todayKey = historyDay(today, cal)
        let rows = (store.history.rows + store.usage.hourly.rows.filter { $0.day == todayKey }).filter { $0.day >= first }
        // Worktrees fold into their repo, as on the PROJECT tab.
        let roots = store.repoRoots
        let rootOf = Dictionary(uniqueKeysWithValues: Set(rows.map(\.dir)).map { ($0, roots.root($0)) })
        let labels = projectLabels(rootOf.values)
        func project(_ dir: String) -> String { labels[rootOf[dir] ?? dir] ?? dir }
        c.teams = Set(rows.map(\.team)).sorted()
        c.projects = Set(labels.values).sorted()
        c.models = Set(rows.map { shortModel($0.model) }).sorted()
        let team = store.trendTeam, proj = store.trendProject, model = store.trendModel
        let buckets = trendBuckets(rows, hourly: hourly) { r in
            (team == nil || r.team == team) && (proj == nil || project(r.dir) == proj)
                && (model == nil || shortModel(r.model) == model)
        }
        let windows = hourly ? fiveHourWindows() : []
        for i in 0..<days {
            let day = cal.date(byAdding: .day, value: i, to: c.start)!
            let key = historyDay(day, cal)
            for h in hourly ? Array(0..<24) : [-1] {
                let date = h < 0 ? day : cal.date(bySettingHour: h, minute: 0, second: 0, of: day)!
                let k = h < 0 ? key : key + " " + String(format: "%02d", h)
                let v = buckets[k] ?? (tokens: 0, cost: 0)
                var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
                if h >= 0 { style = style.hour() }
                let when = date.formatted(style)
                let help = String(localized: "\(when) · \(usd(v.cost)) · \(compactTokens(v.tokens)) tokens")
                let mid = date.timeIntervalSince1970 + 1800
                let w = windows.firstIndex { mid >= $0.start && mid < $0.start + 5 * 3600 }
                c.bars.append(Bar(id: k, when: when, tokens: v.tokens, cost: v.cost, help: help, shaded: w.map { $0 % 2 == 0 } ?? false))
                c.total += v.cost
                c.peak = max(c.peak, v.cost)
            }
        }
        // Markers inside the range only: the live resets are usually in the future.
        let s = c.start.timeIntervalSince1970, e = c.end.timeIntervalSince1970
        var marks: [Marker] = []
        func add(_ t: Double, dashed: Bool, _ help: String) {
            guard t >= s, t < e, !marks.contains(where: { abs($0.id - t) < 60 }) else { return }
            marks.append(Marker(id: t, dashed: dashed, help: help))
        }
        if hourly {
            for w in windows {
                let t = w.start + 5 * 3600
                add(t, dashed: false, String(localized: "5h reset \(time(t))"))
            }
        } else {
            var weekly = store.history.resetsWeekly
            if let latest = store.weekly?.resetsAt {
                weekly += pastWeeklyResets(latest: latest, from: c.start).map(\.timeIntervalSince1970)
            }
            for t in weekly.sorted() { add(t, dashed: false, String(localized: "weekly reset \(time(t))")) }
        }
        c.markers = marks
        return c
    }

    /// Recorded 5h windows (reset - 5h, plus the live one), oldest first; the same reset seen twice counts once.
    /// Not rebuilt from transcripts: claude.ai usage shares the limit, and a rebuild was an hour off.
    private func fiveHourWindows() -> [(start: Double, observed: Bool)] {
        var resets = store.history.resets5h
        if let r = store.fiveHour?.resetsAt { resets.append(r.timeIntervalSince1970) }
        var out: [(start: Double, observed: Bool)] = []
        for r in resets.sorted() where out.last.map({ r - 5 * 3600 - $0.start >= 60 }) ?? true {
            out.append((start: r - 5 * 3600, observed: true))
        }
        return out
    }

    private func time(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}
