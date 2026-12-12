import Foundation

/// NEEDS YOU: what kind of thing a card asks of the user.
public enum NeedKind: String, CaseIterable, Sendable {
    case decide = "DECIDE", review = "REVIEW", mail = "MAIL", blocked = "BLOCKED"
}

/// One card in NEEDS YOU: everything one task wants from the user (pins, review docs, its [?] line),
/// or one pin with no task. A [?] task waiting only on someone else is a card with no kind.
public struct NeedCard: Equatable, Identifiable, Sendable {
    /// "t:<task ref>" or "q:<pin id>".
    public let id: String
    public let task: TaskItem?
    public let title: String
    public let team: String?
    public var asks: [OpenQuestion] = []
    /// Open review lines (the REVIEW chip count of the task).
    public var docs = 0
    /// The task is [?] on the user (or on nobody named).
    public var blocked = false
    /// The task is [?] on someone else: who.
    public var waitingOn: String?

    /// One kind per card, its strongest need: MAIL, then DECIDE, then BLOCKED, then REVIEW.
    /// nil = nothing on the user (WAITING ON OTHERS).
    public var kind: NeedKind? {
        if asks.contains(where: { isMailPin($0) }) { return .mail }
        if !asks.isEmpty { return .decide }
        if blocked { return .blocked }
        if docs > 0 { return .review }
        return nil
    }
    public var onUser: Bool { kind != nil }
}

/// Email-watch pins start with "[mail <n>]".
public func isMailPin(_ q: OpenQuestion) -> Bool { q.question.hasPrefix("[mail ") }

/// Groups pins, review lines and [?] tasks into cards. `docs` is the task's open review count.
/// `grouped: false` keeps every pin its own card (the task card then holds only docs and [?]).
/// Order: cards with pins (oldest pin first), then BLOCKED, then REVIEW, then waiting on others,
/// the last three in Tasks.md order.
public func needCards(tasks: [TaskItem], asks: [OpenQuestion], docs: (TaskItem) -> Int, user: String, grouped: Bool = true) -> [NeedCard] {
    var cards: [String: NeedCard] = [:]
    var firstPin: [String: Int] = [:]
    func taskCard(_ t: TaskItem) -> NeedCard {
        cards["t:" + t.ref] ?? NeedCard(id: "t:" + t.ref, task: t, title: t.title, team: t.team)
    }
    for (i, q) in asks.enumerated() {
        let t = tasks.first { q.isLinked(to: $0) }
        var c: NeedCard
        if grouped, let t { c = taskCard(t) } else {
            let first = q.question.split(whereSeparator: \.isNewline).first.map(String.init) ?? q.question
            c = NeedCard(id: "q:" + q.id, task: t, title: first, team: q.team ?? t?.team)
        }
        c.asks.append(q)
        cards[c.id] = c
        if firstPin[c.id] == nil { firstPin[c.id] = i }
    }
    // Review lines live in the team's log, so a team's count is the same for each of its tasks:
    // one task per team carries them, the one most likely open (waiting, running, todo, done, cancelled).
    let pref: [TaskStatus: Int] = [.waiting: 0, .running: 1, .todo: 2, .done: 3, .cancelled: 4]
    var docOwner: [String: TaskItem] = [:]
    for t in tasks where docs(t) > 0 {
        guard let team = t.team else { continue }
        if let o = docOwner[team], pref[o.status, default: 5] <= pref[t.status, default: 5] { continue }
        docOwner[team] = t
    }
    for t in tasks {
        let n = t.team.map { docOwner[$0]?.id == t.id } ?? true ? docs(t) : 0
        let waiting = t.status == .waiting
        guard n > 0 || waiting else { continue }
        var c = taskCard(t)
        c.docs = n
        if waiting {
            if let who = t.waiting?.who, who.lowercased() != user.lowercased() { c.waitingOn = who } else { c.blocked = true }
        }
        cards[c.id] = c
    }
    let line = Dictionary(tasks.map { ("t:" + $0.ref, $0.id) }, uniquingKeysWith: { a, _ in a })
    func rank(_ c: NeedCard) -> (Int, Int) {
        if let p = firstPin[c.id] { return (0, p) }
        let l = line[c.id] ?? Int.max
        switch c.kind {
        case .blocked: return (1, l)
        case .review: return (2, l)
        default: return (3, l)
        }
    }
    return cards.values.sorted { rank($0) < rank($1) }
}

/// Cards on the user per kind; ALL is their sum.
public func needCounts(_ cards: [NeedCard]) -> [NeedKind: Int] {
    var out: [NeedKind: Int] = [:]
    for c in cards { if let k = c.kind { out[k, default: 0] += 1 } }
    return out
}

/// L on a NEEDS YOU card: it sits in LATER until `until` (the next 09:00), or sooner when
/// something new lands on it: a new pin, more review lines, or its task turning [?] on the user.
/// Less (a pin answered, a doc ticked) is not news and keeps it asleep.
public struct Snooze: Codable, Equatable, Sendable {
    public var until: Date
    public var pins: [String]
    public var docs: Int
    public var blocked: Bool
    public init(_ card: NeedCard, until: Date) {
        self.until = until; pins = card.asks.map(\.id); docs = card.docs; blocked = card.blocked
    }
}

/// When a card snoozed at `now` wakes: 09:00 today if that is still ahead, else 09:00 tomorrow.
public func nextWake(after now: Date, hour: Int = 9, calendar: Calendar = .current) -> Date {
    let today = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
    return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
}

/// True while the card stays in LATER.
public func isAsleep(_ card: NeedCard, _ s: Snooze, now: Date) -> Bool {
    now < s.until && card.asks.allSatisfy { s.pins.contains($0.id) } && card.docs <= s.docs && (s.blocked || !card.blocked)
}

/// Snoozes to keep, each lowered to what its card holds now: before their 09:00, not woken by news,
/// and the card still on the user. Lowering makes what comes back after an answer or a tick news again
/// (a doc ticked then a new one added; a [?] answered then asked again). Call only once review counts
/// have loaded, or a card that only has documents looks gone.
public func liveSnoozes(_ snoozes: [String: Snooze], cards: [NeedCard], now: Date) -> [String: Snooze] {
    var out: [String: Snooze] = [:]
    for (id, s) in snoozes {
        guard let c = cards.first(where: { $0.id == id }), c.onUser, isAsleep(c, s, now: now) else { continue }
        var low = s
        low.pins = s.pins.filter { p in c.asks.contains { $0.id == p } }
        low.docs = min(s.docs, c.docs)
        low.blocked = s.blocked && c.blocked
        out[id] = low
    }
    return out
}

/// The card's question in one line: what a NEEDS YOU card shows as its headline (the task title
/// stays in the popup). MAIL: sender and subject, without "[mail n]" or the link. A pin: its first
/// line. BLOCKED: what the [?] waits on. REVIEW: the first review note (`reviewNote`). Else the title.
public func needHeadline(_ c: NeedCard, reviewNote: String? = nil, user: String = "Alex") -> String {
    var s: String
    if let m = c.asks.first(where: isMailPin) {
        s = m.question.replacingOccurrences(of: #"^\[mail [^\]]*\]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\(https?://[^)]*\)\s*$"#, with: "", options: .regularExpression)
    } else if let q = c.asks.first {
        s = String(q.question.split(whereSeparator: \.isNewline).first ?? "")
    } else if c.blocked, let w = c.task?.waiting, !w.what.isEmpty {
        s = w.what
    } else if let who = c.waitingOn {
        s = c.task?.waiting.map { $0.what.isEmpty ? "Waiting on \(who)" : "Waiting on \(who): \($0.what)" } ?? "Waiting on \(who)"
    } else if c.docs > 0, let n = reviewNote, !n.isEmpty {
        s = n.replacingOccurrences(of: "(needs \(user))", with: "", options: .caseInsensitive)
    } else {
        s = c.title
    }
    // A local path reads as noise in one line: "(page: /Users/…/index.html)" goes, other paths keep their last part.
    s = s.replacingOccurrences(of: #"\s*\(page: [^)]*\)"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?:~|/Users)/[^\s)]*/([^/\s)]+)"#, with: "$1", options: .regularExpression)
    s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return s.isEmpty ? c.title : needCut(s, 150)
}

/// Up to `max` characters: through the first "?" or sentence end that fits, else cut at a word with "…".
public func needCut(_ s: String, _ max: Int) -> String {
    guard s.count > max else { return s }
    let head = String(s.prefix(max))
    if let q = head.firstIndex(of: "?"), head.distance(from: head.startIndex, to: q) > 20 { return String(head[...q]) }
    if let d = head.range(of: ". "), head.distance(from: head.startIndex, to: d.lowerBound) > 20 { return String(head[..<d.upperBound]).trimmingCharacters(in: .whitespaces) }
    let cut = head.dropLast()
    let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
    return word + "…"
}

/// The NEEDS YOU window's queue lanes, in screen order. The first four are "now": the count on the
/// manager column's button. LATER holds snoozed cards, ON HOLD the [?] tasks the user parked himself.
public enum NeedLane: String, CaseIterable, Sendable {
    case answerNow = "ANSWER NOW", mail = "MAIL", asksYou = "ASKS YOU", toRead = "TO READ"
    case later = "LATER", onHold = "ON HOLD", others = "WAITING ON OTHERS"
    public var isNow: Bool { [.answerNow, .mail, .asksYou, .toRead].contains(self) }
}

/// A BLOCKED card whose [?] says the user parked it ("on hold", "talking to X", "decide later",
/// "reading ... first"): it waits on him, but not now.
public func isHold(_ c: NeedCard) -> Bool {
    guard c.kind == .blocked, let what = c.task?.waiting?.what, !what.isEmpty else { return false }
    return what.range(of: #"\bon hold\b|\bholding\b|talking to|decide later|reading .*first|finish reading|via dev-deploy"#,
                      options: [.regularExpression, .caseInsensitive]) != nil
}

public func needLane(_ c: NeedCard, snoozed: Bool) -> NeedLane {
    guard let k = c.kind else { return .others }
    if snoozed { return .later }
    switch k {
    case .decide: return .answerNow
    case .mail: return .mail
    case .blocked: return isHold(c) ? .onHold : .asksYou
    case .review: return .toRead
    }
}

/// Cards per lane, each lane in needCards order; empty lanes are left out.
/// `skipped` (S in the window) go to the end of their lane, in the order they were skipped.
public func needLanes(_ cards: [NeedCard], snoozed: (NeedCard) -> Bool, skipped: [String] = []) -> [(lane: NeedLane, cards: [NeedCard])] {
    let by = Dictionary(grouping: cards) { needLane($0, snoozed: snoozed($0)) }
    return NeedLane.allCases.compactMap { l in
        guard let cs = by[l], !cs.isEmpty else { return nil }
        let rest = cs.filter { !skipped.contains($0.id) }
        let back = skipped.compactMap { id in cs.first { $0.id == id } }
        return (l, rest + back)
    }
}

/// The number on the NEEDS YOU button: cards in the "now" lanes.
public func needsNowCount(_ cards: [NeedCard], snoozed: (NeedCard) -> Bool) -> Int {
    cards.filter { needLane($0, snoozed: snoozed($0)).isNow }.count
}

/// NEEDS YOU filter chips: the chip a card sits under. Its team; a card with none is the manager's own
/// pin ("MGR"), or an email pin ("MAIL").
public func needTeamKey(_ c: NeedCard) -> String {
    if let t = c.team, !t.isEmpty { return t }
    return c.kind == .mail ? "MAIL" : "MGR"
}

/// One chip per team with a card, in card order; MAIL and MGR come last.
public func needTeamChips(_ cards: [NeedCard]) -> [String] {
    var seen = Set<String>(), teams: [String] = []
    for c in cards where seen.insert(needTeamKey(c)).inserted { teams.append(needTeamKey(c)) }
    return teams.filter { $0 != "MAIL" && $0 != "MGR" } + ["MAIL", "MGR"].filter(seen.contains)
}

/// Search over what a card shows: its title, team, headline, every question with its note, follow-up and
/// options, and the [?] line. Every word must appear, case ignored (as in SAVED).
public func needMatches(_ c: NeedCard, query: String, headline: String = "") -> Bool {
    var parts = [c.title, needTeamKey(c), headline, c.task?.waiting?.what ?? "", c.waitingOn ?? ""]
    for q in c.asks { parts += [q.question, q.note ?? "", q.asked ?? ""] + q.options }
    let hay = parts.joined(separator: "\n").lowercased()
    return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { hay.contains($0) }
}

/// A chosen team with no card left falls back to ALL (nil), so the window never sits on an empty chip.
public func liveNeedTeam(_ team: String?, in cards: [NeedCard]) -> String? {
    guard let team, cards.contains(where: { needTeamKey($0) == team }) else { return nil }
    return team
}

/// The NEEDS YOU window's cards under the search and the team chip (nil: ALL).
public func filterNeeds(_ cards: [NeedCard], query: String, team: String?, headline: (NeedCard) -> String = { _ in "" }) -> [NeedCard] {
    let q = query.trimmingCharacters(in: .whitespaces)
    let team = liveNeedTeam(team, in: cards)
    return cards.filter { c in
        (team == nil || needTeamKey(c) == team) && (q.isEmpty || needMatches(c, query: q, headline: headline(c)))
    }
}
