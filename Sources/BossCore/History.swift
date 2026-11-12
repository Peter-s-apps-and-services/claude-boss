import Foundation

// Daily spend history: usage-history.json in Boss's support folder. Closed days come only from
// transcripts and never change once written; today is the live ledger, never persisted.

/// One bucket: local day x hour x team x project dir x model. hour -1 = the whole day
/// (rows older than `hourlyDays` are rolled up so a year stays well under a few MB).
public struct HistoryRow: Equatable, Sendable {
    public var day: String, hour: Int, team: String, dir: String, model: String
    public var tokens: TokenCount
    public init(day: String, hour: Int, team: String, dir: String, model: String, tokens: TokenCount) {
        self.day = day; self.hour = hour; self.team = team; self.dir = dir; self.model = model; self.tokens = tokens
    }
    public var cost: Double { estimatedCost(model: model, tokens) }
}

extension HistoryRow: Codable {
    // A flat array per row: keys repeated on every row would triple the file.
    public init(from d: Decoder) throws {
        var c = try d.unkeyedContainer()
        day = try c.decode(String.self); hour = try c.decode(Int.self)
        team = try c.decode(String.self); dir = try c.decode(String.self); model = try c.decode(String.self)
        tokens = TokenCount()
        tokens.input = try c.decode(Int.self); tokens.cacheWrite = try c.decode(Int.self)
        tokens.cacheRead = try c.decode(Int.self); tokens.output = try c.decode(Int.self)
        tokens.cacheWrite1h = try c.decode(Int.self)
    }
    public func encode(to e: Encoder) throws {
        var c = e.unkeyedContainer()
        try c.encode(day); try c.encode(hour); try c.encode(team); try c.encode(dir); try c.encode(model)
        try c.encode(tokens.input); try c.encode(tokens.cacheWrite); try c.encode(tokens.cacheRead); try c.encode(tokens.output)
        try c.encode(tokens.cacheWrite1h)
    }
}

/// "2026-11-05" in `cal`'s time zone: zero-padded so it sorts.
public func historyDay(_ d: Date, _ cal: Calendar) -> String {
    let c = cal.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

/// Sums records into hourly rows. The caller dedupes on message id (see UsageLedger.add).
public struct HistoryRollup: Sendable {
    struct Key: Hashable { let day: String, hour: Int, team: String, dir: String, model: String }
    public let calendar: Calendar
    private var buckets: [Key: TokenCount] = [:]
    public init(calendar: Calendar) { self.calendar = calendar }

    public mutating func add(_ r: UsageRecord, team: String, dir: String) {
        let k = Key(day: historyDay(r.timestamp, calendar), hour: calendar.component(.hour, from: r.timestamp),
                    team: team, dir: dir, model: r.model)
        buckets[k, default: TokenCount()] += r.tokens
        // Advisor calls bill at the advisor's model (named in the transcript), so they go to its row.
        for (model, a) in r.advisor {
            buckets[Key(day: k.day, hour: k.hour, team: team, dir: dir, model: model), default: TokenCount()] += a
        }
    }

    public var rows: [HistoryRow] {
        buckets.map { HistoryRow(day: $0.key.day, hour: $0.key.hour, team: $0.key.team, dir: $0.key.dir,
                                 model: $0.key.model, tokens: $0.value) }
    }
}

public struct UsageHistory: Codable, Equatable, Sendable {
    public static let version = 1
    /// Hourly rows are kept this many days, then rolled up into one row per day.
    public static let hourlyDays = 14
    public var version = UsageHistory.version
    /// Last closed day already absorbed; later scans only add days after it.
    public var filledThrough: String?
    public var rows: [HistoryRow] = []
    /// Observed `resets_at` from the statusline, epoch seconds, ascending.
    public var resets5h: [Double] = []
    public var resetsWeekly: [Double] = []
    public init() {}

    /// Adds closed days after `filledThrough` up to and including `yesterday`, then rolls up
    /// hourly rows older than `hourlyDays` before `today`. Rows for any other day are ignored,
    /// so a day once written never changes and a rescan can never double count.
    public mutating func absorb(_ new: [HistoryRow], yesterday: String, today: Date, calendar cal: Calendar) {
        precondition(yesterday < historyDay(today, cal))
        let from = filledThrough ?? ""
        rows += new.filter { $0.day > from && $0.day <= yesterday }
        filledThrough = max(from, yesterday)
        let cutoff = historyDay(cal.date(byAdding: .day, value: -Self.hourlyDays, to: today)!, cal)
        rollUp(before: cutoff)
    }

    private mutating func rollUp(before cutoff: String) {
        var daily: [HistoryRollup.Key: TokenCount] = [:]
        var keep: [HistoryRow] = []
        for r in rows {
            if r.day < cutoff {
                daily[.init(day: r.day, hour: -1, team: r.team, dir: r.dir, model: r.model), default: TokenCount()] += r.tokens
            } else { keep.append(r) }
        }
        rows = daily.map { HistoryRow(day: $0.key.day, hour: -1, team: $0.key.team, dir: $0.key.dir, model: $0.key.model, tokens: $0.value) }
            .sorted { ($0.day, $0.team, $0.dir, $0.model) < ($1.day, $1.team, $1.dir, $1.model) } + keep
    }

    /// Records an observed reset time once (statusline reports the same one many times).
    public static func record(_ reset: Date, in list: inout [Double]) {
        let t = reset.timeIntervalSince1970.rounded()
        guard !list.contains(where: { abs($0 - t) < 60 }) else { return }   // resets_at jitters by a second
        list.append(t); list.sort()
    }

    /// Missing file: empty. Unreadable or from a newer app: moved aside to `<name>.bad-<epoch>`
    /// and empty, so it is never saved over (past days cannot be rebuilt once transcripts age out).
    public static func load(_ url: URL, now: Date = Date()) -> UsageHistory {
        guard FileManager.default.fileExists(atPath: url.path) else { return UsageHistory() }
        if let data = try? Data(contentsOf: url), let h = try? JSONDecoder().decode(UsageHistory.self, from: data),
           h.version <= version { return h }
        let aside = url.appendingPathExtension("bad-\(Int(now.timeIntervalSince1970))")
        do { try FileManager.default.moveItem(at: url, to: aside) } catch { Log.error("cannot move aside \(url.path): \(error)") }
        Log.error("usage history unreadable, moved to \(aside.lastPathComponent)")
        return UsageHistory()
    }

    public func save(_ url: URL) throws {
        precondition(version == Self.version)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// Reads every session transcript under `projects` that changed at or after `since` (nil: all).
/// Team = the session's `agentName` line (Boss launches with --name since 2026-11-01); sessions
/// without one (older ones, and sessions not launched by Boss) count under `unknownTeam`. (5h windows are not rebuilt from these timestamps: claude.ai
/// usage shares the limit but is not in transcripts, and a rebuild was an hour off the live reset.) Subagent transcripts take their parent's team and dir. Message ids
/// are deduped across all files: a resumed session repeats earlier messages.
/// Team label for sessions with no name (see scanTranscriptHistory).
public let unknownTeam = "unknown"

public func scanTranscriptHistory(projects: URL, since: Date?, calendar: Calendar) -> [HistoryRow] {
    let fm = FileManager.default
    var rollup = HistoryRollup(calendar: calendar)
    var seen: Set<String> = []
    func modified(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
    for folder in (try? fm.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
        let sessions = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "jsonl" }
        for parent in sessions {
            let subDir = parent.deletingPathExtension().appendingPathComponent("subagents", isDirectory: true)
            let subs = ((try? fm.contentsOfDirectory(at: subDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
                .filter { $0.pathExtension == "jsonl" }
            let files = [parent] + subs
            if let since, !files.contains(where: { modified($0) >= since }) { continue }
            var meta = SessionMeta()
            var records: [UsageRecord] = []
            for f in files { readTranscript(f, meta: &meta, readMeta: f == parent, into: &records) }
            for r in records {
                guard seen.insert(r.messageID).inserted else { continue }
                rollup.add(r, team: meta.team ?? unknownTeam, dir: meta.dir ?? "")
            }
        }
    }
    return rollup.rows
}

struct SessionMeta { var team: String?; var dir: String? }

private struct MetaLine: Decodable { let type: String?; let agentName: String?; let cwd: String? }

private func readTranscript(_ url: URL, meta: inout SessionMeta, readMeta: Bool, into records: inout [UsageRecord]) {
    guard let h = try? FileHandle(forReadingFrom: url) else { return }
    defer { try? h.close() }
    var offset: UInt64 = 0
    do {
        try readLines(h, offset: &offset) { data in
            let line = Substring(decoding: data, as: UTF8.self)
            if let r = parseUsageLine(line) { records.append(r); return }
            guard readMeta, line.contains("\"agentName\"") || (meta.dir == nil && line.contains("\"cwd\"")),
                  let m = try? JSONDecoder().decode(MetaLine.self, from: data) else { return }
            if m.type == "agent-name", let n = m.agentName, !n.isEmpty { meta.team = n }   // last name wins (renames)
            if meta.dir == nil, let c = m.cwd { meta.dir = c }
        }
    } catch { Log.error("history read failed for \(url.lastPathComponent): \(error)") }
}

/// Weekly resets in [from, latest], derived from the current one: the reset moment is fixed weekly.
public func pastWeeklyResets(latest: Date, from: Date) -> [Date] {
    var out: [Date] = []
    var t = latest
    while t >= from { out.append(t); t = t.addingTimeInterval(-7 * 86400) }
    return out.reversed()
}

/// Spend per bucket key (day, or "day hour" when hourly) for the rows `keep` accepts.
public func trendBuckets(_ rows: [HistoryRow], hourly: Bool, keep: (HistoryRow) -> Bool) -> [String: (tokens: Int, cost: Double)] {
    var out: [String: (tokens: Int, cost: Double)] = [:]
    for r in rows where keep(r) {
        let k = hourly ? r.day + " " + String(format: "%02d", max(r.hour, 0)) : r.day
        let old = out[k] ?? (0, 0)
        out[k] = (old.tokens + r.tokens.counted, old.cost + r.cost)
    }
    return out
}

/// USD per million tokens: (input, cache write, cache read, output). Source: Anthropic API list prices
/// in the claude-api skill's model table, cached 2026-10-06; cache write = 1.25x input (5 min TTL), 2x for 1 h.
/// Goes stale: update here when prices change. Unknown models fall back to their family, then to Opus.
private let prices: [(prefix: String, rate: (Double, Double, Double, Double))] = [
    ("fable", (10, 12.5, 0.25, 50)),
    ("opus 5.5", (4, 5, 0.20, 20)),
    ("opus 5", (5, 6.25, 0.50, 25)),
    ("opus 4", (5, 6.25, 0.50, 25)),
    ("sonnet 5", (2, 2.5, 0.20, 10)),
    ("sonnet 4", (3, 3.75, 0.30, 15)),
    ("haiku 5", (0.10, 0.125, 0.01, 0.50)),
    ("haiku 4", (1, 1.25, 0.10, 5)),
    ("opus", (4, 5, 0.20, 20)), ("sonnet", (2, 2.5, 0.20, 10)), ("haiku", (0.10, 0.125, 0.01, 0.50)),
]

/// Estimated API-price spend for `t` on `model` (raw id or short name).
public func estimatedCost(model: String, _ t: TokenCount) -> Double {
    let m = shortModel(model)
    let p = prices.first { m.hasPrefix($0.prefix) }?.rate ?? prices[1].rate
    let write = Double(t.cacheWrite - t.cacheWrite1h) * p.1 + Double(t.cacheWrite1h) * p.0 * 2
    return (Double(t.input) * p.0 + write + Double(t.cacheRead) * p.2 + Double(t.output) * p.3) / 1_000_000
}
