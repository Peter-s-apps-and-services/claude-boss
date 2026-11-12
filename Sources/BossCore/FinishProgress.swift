import Foundation

/// Q31: FINISH progress the app can see. Teams answer the manager "LOGGED" via SendMessage,
/// which the app never sees, so a team counts as done when it stops (Stop hook) after its
/// FINISH prompt was submitted, or when its process is gone. A Stop before that submit is the
/// tail of the previous turn. After `finishTeamTimeout` the rest count as timed out, so the
/// display settles instead of waiting forever (display only: DAY CLOSED still closes the day).
public let finishTeamTimeout: TimeInterval = 10 * 60

public struct FinishProgress: Equatable {
    public enum Phase: Equatable { case sent, received, done }

    public let sentAt: Date
    /// sessionID -> team name, for the teams that were alive when FINISH was sent.
    public let names: [String: String]
    public private(set) var phase: [String: Phase]

    public init(sentAt: Date, teams: [(sessionID: String, name: String)]) {
        self.sentAt = sentAt
        names = Dictionary(teams.map { ($0.sessionID, $0.name) }, uniquingKeysWith: { a, _ in a })
        phase = names.mapValues { _ in .sent }
    }

    /// A team's hook event. Returns true when it changed anything.
    @discardableResult
    public mutating func event(sessionID: String, name: String, prompt: String?) -> Bool {
        guard let now = phase[sessionID], now != .done else { return false }
        if name == "UserPromptSubmit", prompt?.contains("[BOSS] FINISH DAY") == true { phase[sessionID] = .received; return true }
        if name == "Stop", now == .received { phase[sessionID] = .done; return true }
        return false
    }

    public struct Summary: Equatable {
        public var done: Int
        public var total: Int
        public var waiting: [String]
        public var timedOut: [String]
    }

    /// `alive`: sessionIDs whose process still runs; the others count as done.
    public func summary(now: Date, alive: Set<String>) -> Summary {
        let late = now.timeIntervalSince(sentAt) >= finishTeamTimeout
        var s = Summary(done: 0, total: phase.count, waiting: [], timedOut: [])
        for (id, p) in phase {
            if p == .done || !alive.contains(id) { s.done += 1 }
            else if late { s.timedOut.append(names[id] ?? id) }
            else { s.waiting.append(names[id] ?? id) }
        }
        s.waiting.sort(); s.timedOut.sort()
        assert(s.done + s.waiting.count + s.timedOut.count == s.total)
        return s
    }

    /// "FINISH 5/7 done, waiting on a, b"; nil when no team was running.
    public func line(now: Date, alive: Set<String>) -> String? {
        let s = summary(now: now, alive: alive)
        guard s.total > 0 else { return nil }
        var text = "FINISH \(s.done)/\(s.total) done"
        if !s.waiting.isEmpty { text += ", waiting on " + s.waiting.joined(separator: ", ") }
        if !s.timedOut.isEmpty { text += ", timed out: " + s.timedOut.joined(separator: ", ") }
        return text
    }
}
