import Foundation

/// One past Claude Code session, as shown in the import sheet.
public struct PastSession: Equatable, Sendable, Identifiable {
    public let id: String
    public let dir: String
    /// The session's /rename title, else Claude Code's own AI title, else the first prompt.
    public let title: String
    public let lastActivity: Date
}

private struct HeadLine: Decodable {
    struct Message: Decodable { let content: JSONValue? }
    let type: String?
    let cwd: String?
    let customTitle: String?
    let aiTitle: String?
    let message: Message?
    let isMeta: Bool?
}

/// Session ids are UUIDs. Checked before an id ever becomes part of a file path.
public func isValidSessionID(_ id: String) -> Bool {
    UUID(uuidString: id) != nil && id.count == 36
}

/// Builds a PastSession from the first part of a transcript. Returns nil when the head
/// holds no cwd (nothing to resume in) or no real prompt (an empty session).
public func parsePastSession(head: String, id: String, modified: Date) -> PastSession? {
    precondition(isValidSessionID(id))
    var cwd: String?, custom: String?, ai: String?, prompt: String?
    for line in head.split(separator: "\n") {
        // The head is cut at a byte limit: its last line may be partial and fail to decode.
        guard let l = try? JSONDecoder().decode(HeadLine.self, from: Data(line.utf8)) else { continue }
        if cwd == nil, let c = l.cwd, c.hasPrefix("/") { cwd = c }
        if let t = l.customTitle, !t.isEmpty { custom = t }   // last rename wins
        if ai == nil, let t = l.aiTitle, !t.isEmpty { ai = t }
        guard prompt == nil, l.type == "user", l.isMeta != true else { continue }
        // Typed prompts are plain strings; tool results are arrays. Tags are command echoes.
        if case .string(let s)? = l.message?.content, !s.hasPrefix("<") { prompt = s }
    }
    guard let cwd, let title = custom ?? ai ?? prompt else { return nil }
    let oneLine = title.split(whereSeparator: \.isNewline).joined(separator: " ")
    let out = PastSession(id: id, dir: cwd, title: String(oneLine.prefix(200)), lastActivity: modified)
    assert(!out.title.isEmpty)
    return out
}

/// Recent sessions under `<claudeHome>/projects`, newest first. Read-only: opens each
/// transcript only to read its head. Subagent transcripts live one level deeper and are skipped.
public func recentSessions(claudeHome: URL, limit: Int = 60) -> [PastSession] {
    precondition(limit > 0)
    let fm = FileManager.default
    let projects = claudeHome.appendingPathComponent("projects", isDirectory: true)
    let dirs: [String]
    do { dirs = try fm.contentsOfDirectory(atPath: projects.path) } catch {
        Log.error("cannot list \(projects.path): \(error)")
        return []
    }
    var files: [(url: URL, id: String, modified: Date)] = []
    for d in dirs {
        let dir = projects.appendingPathComponent(d, isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { continue }   // a stray file
        for n in names where n.hasSuffix(".jsonl") {
            let id = String(n.dropLast(6))
            guard isValidSessionID(id) else { continue }
            let url = dir.appendingPathComponent(n)
            let date = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            files.append((url, id, date))
        }
    }
    files.sort { $0.modified > $1.modified }
    // ponytail: parses up to 3x limit heads to fill `limit` after empty sessions are dropped.
    let out = files.prefix(limit * 3).compactMap { f in
        readHead(f.url).flatMap { parsePastSession(head: $0, id: f.id, modified: f.modified) }
    }.prefix(limit)
    assert(out.count <= limit)
    return Array(out)
}

/// Finds one session by id, whatever project folder it is in.
public func findSession(id: String, claudeHome: URL) -> PastSession? {
    guard isValidSessionID(id) else { return nil }
    let projects = claudeHome.appendingPathComponent("projects", isDirectory: true)
    guard let dirs = try? FileManager.default.contentsOfDirectory(atPath: projects.path) else { return nil }
    for d in dirs {
        let url = projects.appendingPathComponent(d).appendingPathComponent(id + ".jsonl")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { continue }
        let date = attrs[.modificationDate] as? Date ?? .distantPast
        guard let head = readHead(url) else { return nil }
        let found = parsePastSession(head: head, id: id, modified: date)
        assert(found == nil || found!.id == id)
        return found
    }
    return nil
}

/// The first 512 KB: transcripts reach 80 MB, and the title, cwd and first prompt are near the top.
private func readHead(_ url: URL) -> String? {
    precondition(url.pathExtension == "jsonl", "only transcripts are read")
    do {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let data = try h.read(upToCount: 512 * 1024) ?? Data()
        return String(decoding: data, as: UTF8.self)
    } catch {
        Log.error("cannot read \(url.lastPathComponent): \(error)")
        return nil
    }
}

/// A valid team name from free text: "Boss Viewers!" -> "boss-viewers". Empty if nothing usable.
public func suggestTeamName(_ text: String, manager: String = defaultManagerName) -> String {
    let mapped = text.lowercased().map { c -> Character in
        (c.isASCII && (c.isLetter || c.isNumber)) ? c : "-"
    }
    let collapsed = String(mapped).split(separator: "-").joined(separator: "-")
    var name = String(collapsed.prefix(24))
    while name.hasSuffix("-") { name.removeLast() }
    if name == manager { name = manager + "-2" }   // reserved for the general manager
    assert(name.isEmpty || isValidTeamName(name, manager: manager))
    return name
}

/// The import list filtered as the user types: case-insensitive substring of the title or the
/// folder name. A blank query keeps everything.
public func filterSessions(_ sessions: [PastSession], query: String) -> [PastSession] {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { return sessions }
    let out = sessions.filter { s in
        if s.title.range(of: q, options: .caseInsensitive) != nil { return true }
        let folder = URL(fileURLWithPath: s.dir).lastPathComponent
        return folder.range(of: q, options: .caseInsensitive) != nil
    }
    assert(out.count <= sessions.count)
    return out
}

/// Default team name for an imported session: its title as a team name, else its folder's,
/// else "imported"; then -2, -3… until it collides with no live tile. `taken` holds full
/// session names (test prefix included). Returned without the prefix, which import adds,
/// and short enough that prefix + name still fits the 24-char limit.
public func importTeamName(title: String, folder: String, taken: Set<String>, _ p: BossPaths) -> String {
    let budget = 24 - p.teamPrefix.count
    precondition(budget > 4)
    var base = suggestTeamName(title, manager: p.managerName)
    if base.isEmpty { base = suggestTeamName(folder, manager: p.managerName) }
    if base.isEmpty { base = "imported" }
    // At most maxTeams live tiles, so one of maxTeams + 2 candidates is always free.
    for n in 1...(maxTeams + 2) {
        let suffix = n == 1 ? "" : "-\(n)"
        var stem = String(base.prefix(budget - suffix.count))
        while stem.hasSuffix("-") { stem.removeLast() }
        let name = stem + suffix
        let full = teamSessionName(name, p)
        guard isValidTeamName(full, manager: p.managerName) else { continue }
        guard !taken.contains(full) else { continue }
        assert(full.count <= 24)
        return name
    }
    assertionFailure("no free team name for '\(base)' among \(taken.count) taken")
    return base
}

/// Written to in the last 2 minutes: probably still open in another terminal (cmux).
/// Resuming it here too would fork its transcript, so the UI asks and the CLI wants --force.
public func mayBeOpenElsewhere(_ s: PastSession, now: Date = Date()) -> Bool {
    now.timeIntervalSince(s.lastActivity) < 120
}

/// The first prompt of an imported session. It repeats the full team rules, because a
/// resumed session with a long history tends to ignore --append-system-prompt and would
/// otherwise ask the user plain questions without NEEDS-HUMAN, so its tile never turns red.
public func importBrief(name: String, task: String, _ p: BossPaths) -> String {
    precondition(!name.isEmpty && !task.isEmpty)
    let brief = "[BOSS] IMPORTED: this session is now team \"\(name)\" inside Claude Boss. " +
        "From now on follow these rules, they replace how you worked before: " +
        teamPrompt(name: name, task: task, p) +
        "\nStart by messaging \(p.managerName) your plan in one line, then carry on."
    // One line: if the trust prompt eats it, the app types it into the terminal, where a
    // newline would press Enter mid-brief.
    let oneLine = brief.split(whereSeparator: \.isNewline).joined(separator: " ")
    assert(oneLine.contains(needsHumanMarker) && !oneLine.contains("\n"))
    return oneLine
}

/// Body of POST /api/import (`boss import`).
public struct ImportRequest: Codable, Sendable {
    public let id: String
    public let name: String
    public let task: String?
    public let force: Bool?
    public init(id: String, name: String, task: String?, force: Bool?) { self.id = id; self.name = name; self.task = task; self.force = force }
}
