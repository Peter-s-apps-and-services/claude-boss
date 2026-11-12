import Foundation

public struct TokenCount: Equatable, Sendable {
    public var input = 0, cacheWrite = 0, cacheRead = 0, output = 0
    /// The part of `cacheWrite` with a 1 h TTL (billed 2x input instead of 1.25x). Cost only.
    public var cacheWrite1h = 0
    public init() {}

    /// Cache reads are excluded on purpose: they are ~10% price and dominate raw
    /// counts (often 10x everything else), which would make the leaderboard useless.
    public var counted: Int { input + cacheWrite + output }

    public static func += (l: inout TokenCount, r: TokenCount) {
        l.input += r.input; l.cacheWrite += r.cacheWrite
        l.cacheRead += r.cacheRead; l.output += r.output; l.cacheWrite1h += r.cacheWrite1h
    }
}

public struct UsageRecord: Equatable, Sendable {
    public let messageID: String
    public let model: String
    public let timestamp: Date
    public let tokens: TokenCount
    /// Advisor-tool calls inside this message (not in `tokens`), keyed by the advisor's model.
    public var advisor: [String: TokenCount] = [:]
}

private struct Line: Decodable {
    struct Usage: Decodable {
        let input_tokens: Int?
        let cache_creation_input_tokens: Int?
        let cache_read_input_tokens: Int?
        let output_tokens: Int?
        let cache_creation: CacheCreation?
        let iterations: [Iteration]?
    }
    struct CacheCreation: Decodable { let ephemeral_1h_input_tokens: Int? }
    struct Iteration: Decodable { let type: String?; let model: String?; let input_tokens: Int?; let output_tokens: Int?; let cache_read_input_tokens: Int? }
    struct Message: Decodable { let id: String?; let model: String?; let usage: Usage? }
    let type: String?
    let timestamp: String?
    let message: Message?
}

nonisolated(unsafe) private let isoFormatter: ISO8601DateFormatter = {
    // Built once: formatters are expensive and transcripts have thousands of lines.
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

/// Reads one transcript JSONL line. Returns nil for anything that is not an assistant
/// message with usage (user turns, tool results, summaries, malformed lines).
public func parseUsageLine(_ line: Substring) -> UsageRecord? {
    guard line.contains("\"usage\"") else { return nil }   // cheap pre-filter before JSON decode
    guard let parsed = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) else { return nil }
    guard parsed.type == "assistant" else { return nil }
    guard let msg = parsed.message, let id = msg.id, let usage = msg.usage else { return nil }
    guard let model = msg.model, model != "<synthetic>" else { return nil }
    guard let ts = parsed.timestamp, let date = isoFormatter.date(from: ts) else { return nil }
    var t = TokenCount()
    t.input = usage.input_tokens ?? 0
    t.cacheWrite = usage.cache_creation_input_tokens ?? 0
    t.cacheRead = usage.cache_read_input_tokens ?? 0
    t.output = usage.output_tokens ?? 0
    t.cacheWrite1h = min(usage.cache_creation?.ephemeral_1h_input_tokens ?? 0, t.cacheWrite)
    assert(t.input >= 0 && t.output >= 0)
    var advisor: [String: TokenCount] = [:]
    for it in usage.iterations ?? [] where it.type == "advisor_message" {
        var a = advisor[it.model ?? model] ?? TokenCount()
        a.input += it.input_tokens ?? 0; a.cacheRead += it.cache_read_input_tokens ?? 0; a.output += it.output_tokens ?? 0
        advisor[it.model ?? model] = a
    }
    return UsageRecord(messageID: id, model: model, timestamp: date, tokens: t, advisor: advisor)
}

/// Today's token totals per model, per team and per project folder.
public struct UsageLedger: Sendable {
    public private(set) var byModel: [String: TokenCount] = [:]
    public private(set) var byTeam: [String: TokenCount] = [:]
    /// Keyed by the session's dir as recorded at launch; see `projectLabels`.
    public private(set) var byDir: [String: TokenCount] = [:]
    public private(set) var total = TokenCount()
    /// Today's hourly rows for the TREND tab (never persisted: closed days come from transcripts).
    public private(set) var hourly: HistoryRollup
    private var seen: Set<String> = []
    public let dayStart: Date

    public init(dayStart: Date, calendar: Calendar = .current) {
        self.dayStart = dayStart
        hourly = HistoryRollup(calendar: calendar)
    }

    /// Adds a record once. Claude Code writes one line per content block, and every
    /// line of a message repeats the same usage, so we dedupe on message id.
    @discardableResult
    public mutating func add(_ r: UsageRecord, team: String, dir: String) -> Bool {
        precondition(!team.isEmpty, "usage must be attributed to a team")
        guard r.timestamp >= dayStart else { return false }
        guard seen.insert(r.messageID).inserted else { return false }
        byModel[shortModel(r.model), default: TokenCount()] += r.tokens
        byTeam[team, default: TokenCount()] += r.tokens
        byDir[dir, default: TokenCount()] += r.tokens
        hourly.add(r, team: team, dir: dir)
        total += r.tokens
        assert(total.counted >= byTeam[team]!.counted)
        return true
    }
}

/// What the leaderboard breakdown groups by. Raw values are the tab labels.
public enum UsageGroup: String, CaseIterable, Sendable {
    case team = "TEAM", project = "PROJECT", model = "MODEL", trend = "TREND"
}

/// Display name per project dir: the folder name, or "parent/folder" when two
/// different dirs share a folder name, or the full path if even that collides.
public func projectLabels(_ dirs: some Sequence<String>) -> [String: String] {
    let dirs = Set(dirs)
    func tail(_ dir: String, _ n: Int) -> String {
        let parts = dir.split(separator: "/")
        return parts.isEmpty ? "unknown" : parts.suffix(n).joined(separator: "/")
    }
    func label(_ dir: String) -> String {
        for n in 1...2 {
            let mine = tail(dir, n)
            if !dirs.contains(where: { $0 != dir && tail($0, n) == mine }) { return mine }
        }
        return tail(dir, 1) == "unknown" ? "unknown" : dir
    }
    return Dictionary(uniqueKeysWithValues: dirs.map { ($0, label($0)) })
}

/// PROJECT rows: tokens and cost per label, biggest first. Each dir first maps to its repo via
/// `root` (worktrees fold into their main checkout); dirs sharing a root or a label (only unknown
/// ones) merge into one row; cost stays nil when no dir has one. `folded`: the other dirs merged in.
public func projectRows(byDir: [String: TokenCount], cost: [String: Double],
                        root: (String) -> String = { $0 }) -> [(label: String, tokens: Int, cost: Double?, folded: [String])] {
    let roots = Dictionary(uniqueKeysWithValues: byDir.keys.map { ($0, root($0)) })
    let labels = projectLabels(roots.values)
    var merged: [String: (tokens: Int, cost: Double?, folded: [String])] = [:]
    for (dir, t) in byDir {
        let r = roots[dir]!
        let label = labels[r]!
        let old = merged[label] ?? (0, nil, [])
        merged[label] = (old.tokens + t.counted, cost[dir].map { $0 + (old.cost ?? 0) } ?? old.cost,
                         dir == r ? old.folded : old.folded + [dir])
    }
    return merged.map { ($0.key, $0.value.tokens, $0.value.cost, $0.value.folded.sorted()) }.sorted { $0.tokens > $1.tokens }
}

/// "claude-opus-5-5" -> "opus 5.5". Keeps the UI narrow.
public func shortModel(_ model: String) -> String {
    var s = model.hasPrefix("claude-") ? String(model.dropFirst(7)) : model
    if let r = s.range(of: #"-\d{8}$"#, options: .regularExpression) { s.removeSubrange(r) }
    let parts = s.split(separator: "-")
    guard parts.count >= 2 else { return s }
    let name = parts[0]
    let version = parts.dropFirst().joined(separator: ".")
    return "\(name) \(version)"
}

/// Claude Code stores transcripts under ~/.claude/projects/<cwd with every
/// non-alphanumeric character replaced by "-">/<session>.jsonl.
/// Claude keys it by the real path (/tmp/x is stored as -private-tmp-x): resolve symlinks
/// first, or a resume looks for no transcript, relaunches with --session-id, and claude refuses
/// with "Session ID is already in use". A folder that does not exist is mapped as given.
public func transcriptDirName(for cwd: String) -> String {
    precondition(cwd.hasPrefix("/"), "cwd must be absolute")
    let real = realpath(cwd, nil).map { p in defer { free(p) }; return String(cString: p) } ?? cwd
    let mapped = real.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) && $0.isASCII ? Character($0) : "-" }
    return String(mapped)
}

/// A session's transcript: `<claudeHome>/projects/<cwd folder>/<id>.jsonl`, else the same file in
/// any other project folder (Claude Code shortens very long cwd folder names). nil for an id that
/// is not a UUID or when no file exists yet.
public func transcriptFile(claudeHome: URL, cwd: String, sessionID: String) -> URL? {
    guard isValidSessionID(sessionID) else { return nil }
    let fm = FileManager.default
    let projects = claudeHome.appendingPathComponent("projects", isDirectory: true)
    let name = sessionID + ".jsonl"
    let own = projects.appendingPathComponent(transcriptDirName(for: cwd)).appendingPathComponent(name)
    if fm.fileExists(atPath: own.path) { return own }
    let dirs = (try? fm.contentsOfDirectory(atPath: projects.path)) ?? []
    return dirs.sorted().lazy.map { projects.appendingPathComponent($0).appendingPathComponent(name) }
        .first { fm.fileExists(atPath: $0.path) }
}
