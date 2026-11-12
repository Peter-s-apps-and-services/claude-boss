import Foundation

/// RELOAD: types these into every live session so skills and plugins installed since
/// it started show up without a restart. Both exist in Claude Code 2.1.316.
public let reloadCommands = ["/reload-skills", "/reload-plugins"]

/// One press of RELOAD. Each session gets the commands only once it is quiet (typing into
/// a busy prompt or an open dialog would corrupt it); one that stays busy past `timeout`
/// is skipped and reported, never typed into.
public struct ReloadRun: Equatable, Sendable {
    public static let timeout: TimeInterval = 120

    public let started: Date
    public let total: Int
    public private(set) var waiting: [String]
    public private(set) var skipped: [String] = []

    public init(sessions: [String], now: Date) {
        precondition(Set(sessions).count == sessions.count, "session names are unique")
        started = now; total = sessions.count; waiting = sessions
    }

    public var finished: Bool { waiting.isEmpty }
    public var reloaded: Int { total - waiting.count - skipped.count }

    /// "RELOAD 2/5" while sessions are pending.
    public var label: String { finished ? "RELOAD" : "RELOAD \(reloaded)/\(total)" }

    /// Returns the sessions to type the commands into now. After the timeout, every
    /// session still not quiet moves to `skipped`.
    public mutating func step(now: Date, isQuiet: (String) -> Bool) -> [String] {
        let ready = waiting.filter(isQuiet)
        waiting.removeAll { ready.contains($0) }
        if now.timeIntervalSince(started) >= Self.timeout {
            skipped += waiting
            waiting = []
        }
        assert(reloaded + waiting.count + skipped.count == total)
        return ready
    }
}
