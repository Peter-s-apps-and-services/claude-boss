import Foundation

/// AFK is state, not a stream. Claude Code queues text typed into a busy session and
/// merges queued lines into one prompt, so typing ON then OFF into a busy session sent
/// "/give-it-your-best … AFK ON … AFK OFF" as one skill call. Instead each session keeps
/// at most one pending state, sent only while it is quiet: a toggle replaces what is
/// pending, and toggling back before delivery sends nothing.
public struct AfkDelivery: Sendable {
    /// After this long undelivered, the caller notes it once; the state stays pending.
    public static let timeout: TimeInterval = 120
    /// Minimum gap between two AFK sends to one session, so a hook that is slow to
    /// report "working" cannot let a second message land in the same prompt.
    public static let gap: TimeInterval = 5

    /// Last state each session was told; absent means unknown (a restored session), so any toggle is sent.
    public private(set) var told: [String: Bool] = [:]
    /// State still to send, with when it became pending.
    public private(set) var pending: [String: (on: Bool, since: Date)] = [:]
    private var lastSent: [String: Date] = [:]
    private var noted: Set<String> = []

    public init() {}

    /// AFK toggled: every session should end up knowing `on`.
    public mutating func set(_ on: Bool, sessions: [String], now: Date) {
        for name in sessions { want(name, on, now: now) }
    }

    /// A new or relaunched process for `name` knows nothing of AFK.
    public mutating func fresh(_ name: String, afk: Bool, now: Date) {
        told[name] = false; pending[name] = nil; lastSent[name] = nil; noted.remove(name)   // starts not-AFK
        want(name, afk, now: now)
    }

    /// Session gone for good: forget it.
    public mutating func forget(_ name: String) {
        told[name] = nil; pending[name] = nil; lastSent[name] = nil; noted.remove(name)
    }

    private mutating func want(_ name: String, _ on: Bool, now: Date) {
        noted.remove(name)
        if told[name] == on { pending[name] = nil; return }   // toggled back: send nothing
        // Keep the original wait time when only the direction flips, so the timeout still means "busy that long".
        pending[name] = (on, pending[name]?.since ?? now)
    }

    /// Returns the (session, state) pairs to send now, marking them told.
    public mutating func step(now: Date, isQuiet: (String) -> Bool) -> [(name: String, on: Bool)] {
        var out: [(name: String, on: Bool)] = []
        for name in pending.keys.sorted() {
            guard let p = pending[name], isQuiet(name) else { continue }
            if let last = lastSent[name], now.timeIntervalSince(last) < Self.gap { continue }
            out.append((name, p.on))
            told[name] = p.on; lastSent[name] = now; pending[name] = nil; noted.remove(name)
        }
        assert(out.allSatisfy { pending[$0.name] == nil })
        return out
    }

    /// Sessions pending past the timeout and not yet reported; each is reported once per wait.
    public mutating func overdue(now: Date) -> [String] {
        let late = pending.filter { now.timeIntervalSince($0.value.since) >= Self.timeout && !noted.contains($0.key) }
            .keys.sorted()
        noted.formUnion(late)
        return late
    }
}
