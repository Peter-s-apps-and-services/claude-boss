import Foundation

/// state.json's layout version. Bump it when a field changes meaning (not when one is added:
/// added fields are optional on read). A file with a higher number came from a newer app.
public let stateSchema = 1

/// What survives a quit or crash: which session lived where.
public struct SavedState: Codable, Equatable, Sendable {
    public var manager: LaunchSpec?
    public var teams: [LaunchSpec] = []
    public var approveAll: [String] = []
    public var afk = false
    /// REMOTE: the manager runs with Remote Control. Re-applied on every manager launch,
    /// so after a relaunch the button and the real session agree.
    public var remote = false
    /// Set by FINISH. The next launch starts a fresh day instead of resuming.
    public var dayClosed = false
    /// When each flag took its current value (`boss state`).
    public var afkSince: String?
    public var remoteSince: String?
    public var dayClosedSince: String?
    /// Every session launched today (including closed ones), so today's usage
    /// totals survive closing a team or restarting the app.
    public var today: [LaunchSpec] = []
    public var todayDate = ""
    /// Last known cost per session id today, so SPEND survives closing a team or a relaunch.
    public var costs: [String: Double] = [:]
    /// Open NEEDS-HUMAN questions per session id: a resumed session sends no Stop hook,
    /// so without this a relaunch turns a waiting tile IDLE and the question is lost.
    public var questions: [String: String] = [:]
    /// `boss ask` questions still open, and the next id to hand out.
    public var asks: [OpenQuestion] = []
    public var nextAsk = 1
    /// Alex's replies to the last answered pins, by question id, for `boss ask --followup`.
    public var askReplies: [String: String] = [:]
    /// The AWAKE button (KeepAwake.swift): kept across relaunch and UPDATE.
    public var awake = AwakeSetting()
    /// `boss answer` answers saved in the Q&A tab until dismissed, and the next id to hand out.
    public var answers: [SavedAnswer] = []
    public var nextAnswer = 1
    /// Session dir -> main worktree (`RepoRoots.known`), kept across days so a removed
    /// worktree's usage still groups under its repo.
    public var repoRoots: [String: String] = [:]
    /// AUTO-RECOVER and one-shot lines (isOneShot) the manager had not got yet (queued or carried, not typed): typed into the
    /// resumed same-day manager after a quit or UPDATE. A new day, a closed day or safe mode drops them.
    public var carried: [String] = []
    /// One-shot lines (REVIEW COMMENT) queued for a team tile at quit, per session id: typed into the resumed team.
    public var teamCarried: [String: [String]] = [:]
    /// Email-watch queue.jsonl lines already pinned (the app pins them itself); nil = not yet on this build.
    public var queuePinned: Int?
    /// NEEDS YOU cards in LATER (L), by card id.
    public var snoozed: [String: Snooze] = [:]
    /// Top-level keys this version does not know (a newer app wrote them): written back
    /// unchanged, so running an older app for a day does not erase them.
    public var extra: [String: JSONValue] = [:]
    /// Read only: the file's schema, and how many entries were unreadable and skipped.
    public private(set) var fileSchema = stateSchema
    public private(set) var skipped = 0

    public init() {}

    static let keys: Set<String> = ["manager", "teams", "approveAll", "afk", "remote", "dayClosed",
                                    "afkSince", "remoteSince", "dayClosedSince", "today", "todayDate",
                                    "costs", "questions", "asks", "nextAsk", "askReplies", "answers", "nextAnswer", "awake", "repoRoots", "carried", "teamCarried", "queuePinned", "snoozed", "schema"]

    /// Field by field, element by element: one bad entry (an unknown role, a relative dir,
    /// a wrong type) drops that entry, never the file. Unreadable means "fresh day", which
    /// relaunches a manager that starts spawning teams. Only a non-object fails.
    public init(from decoder: Decoder) throws {
        let o = try [String: JSONValue](from: decoder)
        var skipped = 0
        func field<T: Decodable>(_ k: String) -> T? {
            guard let v = o[k], v != .null else { return nil }
            do { return try v.decoded(T.self) } catch { skipped += 1; return nil }
        }
        func specs(_ k: String) -> [LaunchSpec] {
            guard case .array(let a)? = o[k] else { if o[k] != nil { skipped += 1 }; return [] }
            return a.compactMap { v in
                guard let s = try? v.decoded(LaunchSpec.self), s.isRestorable else { skipped += 1; return nil }
                return s
            }
        }
        if let m = o["manager"], m != .null {
            if let s = try? m.decoded(LaunchSpec.self), s.isRestorable { manager = s } else { skipped += 1 }
        }
        teams = specs("teams")
        today = specs("today")
        approveAll = field("approveAll") ?? []
        afk = field("afk") ?? false
        remote = field("remote") ?? false
        dayClosed = field("dayClosed") ?? false
        afkSince = field("afkSince")
        remoteSince = field("remoteSince")
        dayClosedSince = field("dayClosedSince")
        todayDate = field("todayDate") ?? ""
        costs = field("costs") ?? [:]
        questions = field("questions") ?? [:]
        if case .array(let a)? = o["asks"] {
            asks = a.compactMap { v in
                guard let q = try? v.decoded(OpenQuestion.self) else { skipped += 1; return nil }
                return q
            }
        } else if o["asks"] != nil { skipped += 1 }
        nextAsk = field("nextAsk") ?? 1
        askReplies = field("askReplies") ?? [:]
        awake = field("awake") ?? AwakeSetting()
        if case .array(let a)? = o["answers"] {
            answers = a.compactMap { v in
                guard let x = try? v.decoded(SavedAnswer.self) else { skipped += 1; return nil }
                return x
            }
        } else if o["answers"] != nil { skipped += 1 }
        nextAnswer = field("nextAnswer") ?? 1
        repoRoots = field("repoRoots") ?? [:]
        carried = field("carried") ?? []
        teamCarried = field("teamCarried") ?? [:]
        queuePinned = field("queuePinned")
        // Entry by entry: one bad snooze drops only itself.
        if case .object(let m)? = o["snoozed"] {
            for (k, v) in m {
                if let s = try? v.decoded(Snooze.self) { snoozed[k] = s } else { skipped += 1 }
            }
        } else if let v = o["snoozed"], v != .null { skipped += 1 }
        fileSchema = field("schema") ?? 0   // files before 0.9.x carry no number
        extra = o.filter { !Self.keys.contains($0.key) }
        self.skipped = skipped
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        for (k, v) in extra { try c.encode(v, forKey: AnyKey(k)) }
        try c.encodeIfPresent(manager, forKey: AnyKey("manager"))
        try c.encode(teams, forKey: AnyKey("teams"))
        try c.encode(approveAll, forKey: AnyKey("approveAll"))
        try c.encode(afk, forKey: AnyKey("afk"))
        try c.encode(remote, forKey: AnyKey("remote"))
        try c.encode(dayClosed, forKey: AnyKey("dayClosed"))
        try c.encodeIfPresent(afkSince, forKey: AnyKey("afkSince"))
        try c.encodeIfPresent(remoteSince, forKey: AnyKey("remoteSince"))
        try c.encodeIfPresent(dayClosedSince, forKey: AnyKey("dayClosedSince"))
        try c.encode(today, forKey: AnyKey("today"))
        try c.encode(todayDate, forKey: AnyKey("todayDate"))
        try c.encode(costs, forKey: AnyKey("costs"))
        try c.encode(questions, forKey: AnyKey("questions"))
        try c.encode(asks, forKey: AnyKey("asks"))
        try c.encode(nextAsk, forKey: AnyKey("nextAsk"))
        try c.encode(askReplies, forKey: AnyKey("askReplies"))
        try c.encode(awake, forKey: AnyKey("awake"))
        try c.encode(answers, forKey: AnyKey("answers"))
        try c.encode(nextAnswer, forKey: AnyKey("nextAnswer"))
        try c.encode(repoRoots, forKey: AnyKey("repoRoots"))
        try c.encode(carried, forKey: AnyKey("carried"))
        try c.encode(teamCarried, forKey: AnyKey("teamCarried"))
        try c.encodeIfPresent(queuePinned, forKey: AnyKey("queuePinned"))
        if !snoozed.isEmpty { try c.encode(snoozed, forKey: AnyKey("snoozed")) }
        try c.encode(stateSchema, forKey: AnyKey("schema"))
    }

    /// True when the saved state would relaunch sessions (what safe mode skips).
    public var hasSessionsToResume: Bool { !dayClosed && (manager != nil || !teams.isEmpty) }
}

/// A coding key for any string: keys we do not know yet.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension JSONValue {
    /// Re-reads this tree as `T` (for fields read one at a time).
    func decoded<T: Decodable>(_ type: T.Type) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(self))
    }
}

/// Copies `url` next to itself as `<name>.<tag>-<time>.bak`; returns the copy, nil when that failed.
@discardableResult
public func backupFile(_ url: URL, tag: String, now: Date = Date(), move: Bool = false) -> URL? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyyMMdd-HHmmss"
    let bak = url.deletingLastPathComponent()
        .appendingPathComponent("\(url.lastPathComponent).\(tag)-\(f.string(from: now)).bak")
    let fm = FileManager.default
    try? fm.removeItem(at: bak)   // same second, same tag: the newer copy wins
    do {
        if move { try fm.moveItem(at: url, to: bak) } else { try fm.copyItem(at: url, to: bak) }
        return bak
    } catch { return nil }
}

/// state.json on disk. Loading never loses the file: anything it cannot fully read is kept
/// as a .bak first, and the notice says where.
public struct StateFile: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    /// The saved state, plus a title-bar notice when the file was not read as is.
    public func load(now: Date = Date()) -> (state: SavedState, notice: String?) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return (SavedState(), nil) }
        let data: Data
        do { data = try Data(contentsOf: url) } catch {
            // Moved aside (a rename needs no read permission): the next save must not replace it.
            let bak = backupFile(url, tag: "unreadable", now: now, move: true)
            return (SavedState(), "State: could not read \(url.lastPathComponent) (\(error.localizedDescription)). Started a fresh day; " +
                    (bak.map { "the file was moved to \($0.lastPathComponent)" } ?? "the file was left as is"))
        }
        let s: SavedState
        do { s = try JSONDecoder().decode(SavedState.self, from: data) } catch {
            // Moved, not copied: the next save writes a fresh file, the broken one stays readable.
            let bak = backupFile(url, tag: "corrupt", now: now, move: true)
            return (SavedState(), "State: \(url.lastPathComponent) was unreadable and was " +
                    (bak.map { "moved to \($0.lastPathComponent)" } ?? "left as is") + ". Started a fresh day")
        }
        var why: [String] = []
        if s.fileSchema > stateSchema { why.append("it was written by a newer Claude Boss") }
        if s.skipped > 0 { why.append("\(s.skipped) saved entr\(s.skipped == 1 ? "y was" : "ies were") unreadable and skipped") }
        guard !why.isEmpty else { return (s, nil) }
        let bak = backupFile(url, tag: s.fileSchema > stateSchema ? "v\(s.fileSchema)" : "partial", now: now)
        return (s, "State: " + why.joined(separator: "; ") + ". " +
                (bak.map { "The original is kept as \($0.lastPathComponent)" } ?? "Could not keep a copy"))
    }

    /// Atomic: a crash mid-write leaves the old file. Throws so the caller can show it.
    public func save(_ s: SavedState) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(s).write(to: url, options: .atomic)
    }
}

/// Safe mode: a launch that never got going (crash loop, hang, force quit) leaves this
/// marker, so the next launch can offer to start without resuming the saved sessions.
public struct LaunchMarker: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    /// Records that a launch is starting. True when the previous one never finished starting.
    public func begin() -> Bool {
        let unfinished = FileManager.default.fileExists(atPath: url.path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return unfinished
    }

    /// The launch got going (ran a while, or quit cleanly).
    public func finish() { try? FileManager.default.removeItem(at: url) }
}

public enum SafeModeChoice: Equatable, Sendable { case resume, safe, ask }

/// `forced`: Option held at launch or BOSS_SAFE_MODE=1. Asks only when the last launch did
/// not finish starting and there is something to resume; nothing to resume means nothing to skip.
public func safeModeChoice(forced: Bool, previousUnfinished: Bool, hasSessions: Bool) -> SafeModeChoice {
    guard hasSessions else { return .resume }
    if forced { return .safe }
    return previousUnfinished ? .ask : .resume
}
