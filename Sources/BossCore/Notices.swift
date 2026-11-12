import Foundation

/// Title-bar messages ("! RELOAD skipped …"). Each one can be dismissed; info and
/// warnings fade after `fade`, errors stay until dismissed. A new message of the same
/// kind replaces the old one; the last `historyLimit` stay readable behind a counter.
public struct Notices: Sendable {
    public enum Level: Sendable { case info, warning, error }

    public struct Notice: Identifiable, Equatable, Sendable {
        public let id: Int
        public let level: Level
        /// Messages with the same kind replace each other.
        public let kind: String
        public let text: String
        public let date: Date
    }

    public static let fade: TimeInterval = 60
    public static let historyLimit = 20

    /// Shown, oldest first; the title bar shows the newest.
    public private(set) var active: [Notice] = []
    /// Newest first.
    public private(set) var history: [Notice] = []
    private var nextID = 0

    public init() {}

    /// The kind of a message: its text up to the first ":" ("RELOAD skipped (…)"), so
    /// repeats of one message replace each other without callers naming kinds.
    public static func kind(of text: String) -> String {
        String(text.prefix { $0 != ":" })
    }

    public mutating func post(_ text: String, level: Level = .error, now: Date) {
        precondition(!text.isEmpty)
        // A retry loop re-posting the same failure every tick must not flood the history.
        if active.contains(where: { $0.text == text && $0.level == level }) { return }
        let n = Notice(id: nextID, level: level, kind: Self.kind(of: text), text: text, date: now)
        nextID += 1
        active.removeAll { $0.kind == n.kind }
        active.append(n)
        history.insert(n, at: 0)
        if history.count > Self.historyLimit { history.removeLast(history.count - Self.historyLimit) }
        assert(active.filter { $0.kind == n.kind }.count == 1)
    }

    public mutating func dismiss(_ id: Int) { active.removeAll { $0.id == id } }

    /// Drops every active message whose kind starts with `prefix` (a recovered error).
    public mutating func clear(prefix: String) {
        precondition(!prefix.isEmpty)
        active.removeAll { $0.kind.hasPrefix(prefix) }
    }

    /// Fades info and warnings older than `fade`. Returns whether anything changed.
    @discardableResult
    public mutating func expire(now: Date) -> Bool {
        let before = active.count
        active.removeAll { $0.level != .error && now.timeIntervalSince($0.date) >= Self.fade }
        return active.count != before
    }

    public var current: Notice? { active.last }
}
