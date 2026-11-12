import Foundation

/// AFK, REMOTE and day-closed as state the manager looks at (`boss state`) when it needs
/// the user, instead of the app pushing messages that trigger whole skill runs.
/// The flag keys match state.json, which email-watch reads too: keep them.
public struct BossState: Codable, Equatable, Sendable {
    public var afk = false
    public var remote = false
    public var dayClosed = false
    /// ISO 8601 time each flag took its current value; nil when not seen changing yet.
    public var afkSince: String?
    public var remoteSince: String?
    public var dayClosedSince: String?

    public init() {}

    /// Takes the current flags; a since moves only when its flag actually changed.
    public mutating func update(afk: Bool, remote: Bool, dayClosed: Bool, now: Date) {
        let t = ISO8601DateFormatter().string(from: now)
        if afk != self.afk { self.afk = afk; afkSince = t }
        if remote != self.remote { self.remote = remote; remoteSince = t }
        if dayClosed != self.dayClosed { self.dayClosed = dayClosed; dayClosedSince = t }
    }
}
