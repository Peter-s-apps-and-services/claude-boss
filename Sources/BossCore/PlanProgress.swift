import Foundation

/// A team's `## Plan` checklist, read from its log. Teams tick items as they go and may add
/// more, so done/total can go backwards.
public struct PlanProgress: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public let text: String
        public let done: Bool
        /// `- [-]`: dropped. Counts as done for the tile, not as ticked for the release gate.
        public var dropped = false
    }
    public let items: [Item]
    public var done: Int { items.filter(\.done).count }
    public var total: Int { items.count }
    /// The first unticked item; nil when everything is ticked.
    public var currentStep: String? { items.first { !$0.done }?.text }
}

/// The last Plan section in `log` (a log gains one per day or per re-plan; the newest wins).
/// Its heading is `## Plan`, optionally with a parenthesised note: `## Plan (v2)`; not `### Plan` or `## Plan notes`.
/// Items are `- [ ]` (open) and `- [x]`/`- [X]`/`- [-]` (done or dropped) lines, also with `*`, `+`, `1.` or `1)`
/// as the marker; quoted (`> `) lines are not items and a quoted heading ends the section; any other mark
/// (`[?]`, `[/]`) except a letter or digit (`- [1] ref`, not an item) is open, so the release gate never passes an unticked review, indented or not,
/// until the next heading. Nil when there is no section or it has no items: no plan, no bar.
public func parsePlan(_ log: String) -> PlanProgress? {
    guard let items = planSections(log, heading: #"^##\s+Plan\s*(\([^)]*\))?\s*$"#).last?.filter(isStep).map(\.item), !items.isEmpty
    else { return nil }
    return PlanProgress(items: items)
}

/// A mark that is a letter or digit other than x (`- [1] ref`) is not a plan step on the tile;
/// the gate still counts it as open (fail closed).
func isStep(_ e: (mark: Character, item: PlanProgress.Item)) -> Bool {
    !(e.mark.isLetter || e.mark.isNumber) || "xX".contains(e.mark)
}

/// The checklist under each heading matching `heading`, in order, with each item's raw mark.
/// `quoted`: also read `> ` headings, and the quoted items under them (the gate's lookalike scan; a quoted
/// list inside a real plan, like an Obsidian callout, stays out). Else quoted lines are never headings or items.
func planSections(_ log: String, heading: String, quoted: Bool = false) -> [[(mark: Character, item: PlanProgress.Item)]] {
    var sections: [[(mark: Character, item: PlanProgress.Item)]] = []
    var inPlan = false, inFence = false, quotedSection = false
    for raw in log.split(whereSeparator: \.isNewline) {
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Code fences hold examples and shell comments, never headings or plan items.
        if line.hasPrefix("```") || line.hasPrefix("~~~") { inFence.toggle(); continue }
        if inFence { continue }
        if line.hasPrefix(">") {
            line = line.replacingOccurrences(of: #"^(>\s*)+"#, with: "", options: .regularExpression)
            let isHeading = line.range(of: #"^#{1,6}\s"#, options: .regularExpression) != nil
            if !quoted {   // "> ## x" still ends a section, so its quoted items never join the plan above
                if isHeading { inPlan = false }
                continue
            }
            if isHeading { quotedSection = true } else if !quotedSection { continue }
        } else if line.range(of: #"^#{1,6}\s"#, options: .regularExpression) != nil {
            quotedSection = false
        }
        if line.range(of: #"^#{1,6}\s"#, options: .regularExpression) != nil {   // "#tag" or "#123" is not a heading
            inPlan = line.range(of: heading, options: [.regularExpression, .caseInsensitive]) != nil
            if inPlan { sections.append([]) }
            continue
        }
        // "- [ ]", "* [ ]", "+ [ ]", "1. [ ]", "1) [ ]": Obsidian shows them all as tasks.
        guard inPlan, let m = line.range(of: #"^([-*+]|\d+[.)]) \[\X\]"#, options: .regularExpression) else { continue }
        let mark = line[line.index(m.upperBound, offsetBy: -2)]
        let text = line[m.upperBound...].trimmingCharacters(in: .whitespaces)
        sections[sections.count - 1].append((mark, .init(text: text, done: "xX-".contains(mark), dropped: mark == "-")))
    }
    return sections
}

/// The boss-release gate (`boss plan-check`): OK only when the last plan has a review item and
/// every one is ticked `[x]` (`[-]`, dropped, is not a review). A review item names independent
/// review, code-review, fresh review, fresh agent or fresh reviewer; the boss-release step is not one.
public func planCheck(_ log: String, path: String) -> (ok: Bool, message: String) {
    let keys = ["independent review", "code-review", "fresh review", "fresh agent", "fresh reviewer"]
    guard let plan = parsePlan(log) else { return (false, "REFUSE: no ## Plan found in \(path)") }
    // Fail closed: a newer checklist under a lookalike heading ("### Plan", "## Plan: B") that the tile
    // ignores must not let an older ticked plan pass.
    // Also a re-plan ("## Revised plan", "## Updated Plan (v2)", "## Day 2 plan") and quoted "> ## Plan"; not "## Test plan".
    // ponytail: fixed adjective list; widen it when a team re-plans under another word.
    guard let newest = planSections(log, heading: #"^#{1,6}\s+(Plan\b|(.*\s)?(revised|updated|new|final|amended|corrected|current|day\s+\d+)\s+plan\b)"#, quoted: true).last(where: { !$0.isEmpty }),
          newest.filter(isStep).map(\.item) == plan.items
    else { return (false, "REFUSE: the newest plan checklist in \(path) is not under a \"## Plan\" heading; retitle it \"## Plan\"") }
    let reviews = newest.filter { entry in
        let item = entry.item
        let t = item.text.lowercased()
        return !t.contains("boss-release") && keys.contains { t.contains($0) }
    }
    if reviews.isEmpty { return (false, "REFUSE: no review item in the last Plan of \(path)") }
    let open = reviews.filter { !$0.item.done || $0.item.dropped }
    if open.isEmpty { return (true, "OK: review step ticked") }
    return (false, "REFUSE: review not ticked in \(path):" + open.map { "\n  - [\($0.mark)] \($0.item.text)" }.joined())
}

extension PlanProgress {
    /// "3/8", for the tile title.
    public var count: String { "\(done)/\(total)" }
}

/// The line under a tile's title: the current step replaces the path while a plan runs.
/// No plan: the path line as before. Red tiles say who they wait on.
public func planStepLine(_ plan: PlanProgress?, red: Bool, user: String, path: String) -> String {
    guard let plan else { return path }
    if red { return "■ waiting on \(user)" + (plan.currentStep.map { " · " + $0 } ?? "") }   // red wins
    guard let step = plan.currentStep else { return "✓ plan done · " + path }
    // Plan steps are usually numbered already ("3. store"); number the ones that are not.
    let n = plan.items.firstIndex { !$0.done }! + 1
    return "▸ " + (step.first?.isNumber == true ? step : "\(n). \(step)")
}

/// What the app remembers about a team's plan between scans: the items it first saw, so later ones
/// get a "new" tag, and the latest growth, for a "+N" tag and a ghost tick where the fill was.
/// ponytail: kept in memory only, so an app restart makes the current plan the new baseline; persist if that bites.
public struct PlanHistory: Equatable, Sendable {
    public struct Growth: Equatable, Sendable {
        /// Items added by the growth(s) inside the window.
        public var added: Int
        /// The fill (done/total) before the first growth in the window; nil if the plan was not seen just before.
        public var ghost: Double?
        /// The latest growth.
        public var at: Date
    }
    public var base: Set<String>
    /// Every item key seen since the baseline: growth is an item not seen before, so a deleted
    /// item put back is not "+1" again.
    public var seen: Set<String>
    /// The growth still showing (+N, ghost tick); nil once `window` has passed.
    public var growth: Growth?
    /// How long +N and the ghost tick stay up after the latest growth.
    public static let window: TimeInterval = 600

    public init(base: Set<String>) { self.base = base; seen = base }
    public func isNew(_ text: String) -> Bool { !base.contains(planItemKey(text)) }
}

/// Items match by text with whitespace collapsed and a leading step number dropped, so a reflowed or
/// renumbered item is not "new" (the tick is not part of the text).
func planItemKey(_ text: String) -> String {
    let t = text.replacingOccurrences(of: #"^\s*\d+[.)]\s+"#, with: "", options: .regularExpression)
    return t.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// Moves `history` from the plan seen last scan (`old`) to this scan's (`new`). First sight, or a
/// re-plan that shares no item with the baseline, starts over with `new` as the baseline.
public func advancePlanHistory(_ history: PlanHistory?, old: PlanProgress?, new: PlanProgress, now: Date) -> PlanHistory {
    let texts = Set(new.items.map { planItemKey($0.text) })
    guard var h = history, !h.base.isDisjoint(with: texts) else { return PlanHistory(base: texts) }
    if let g = h.growth, now.timeIntervalSince(g.at) >= PlanHistory.window { h.growth = nil }
    let added = texts.subtracting(h.seen).count
    if added > 0 {
        let ghost = h.growth.map(\.ghost) ?? old.map { Double($0.done) / Double(max($0.total, 1)) }
        h.growth = .init(added: (h.growth?.added ?? 0) + added, ghost: ghost, at: now)
        h.seen.formUnion(texts)
    }
    return h
}

/// One scan for every tile: advance each named tile's history from `old` plans to `new` ones. A plan
/// missing for one scan (iCloud placeholder, half-written log) keeps its history; names gone drop theirs.
public func advancePlanHistories(_ history: [String: PlanHistory], old: [String: PlanProgress], new: [String: PlanProgress],
                                 names: [String], now: Date) -> [String: PlanHistory] {
    names.reduce(into: [:]) { out, name in
        out[name] = new[name].map { advancePlanHistory(history[name], old: old[name], new: $0, now: now) } ?? history[name]
    }
}
