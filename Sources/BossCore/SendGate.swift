import Foundation

/// RESUME / ANSWER feedback: a send stays pending ("Sent to mgr…") until the manager
/// answers or `window` passes, and the same message cannot go twice meanwhile.
/// "Answers" = a PostToolUse/Stop after a UserPromptSubmit that came after the send:
/// the submit is our own line arriving, so a busy manager's ongoing turn does not count.
/// ponytail: any submit counts as ours; two quick sends to a busy mgr may clear each other early.
public struct SendGate: Sendable {
    public static let window: TimeInterval = 120
    public enum Status: Equatable, Sendable { case none, sent, queued }

    struct Entry: Sendable { let message: String; let at: Date; let busy: Bool; var submitted: Bool }
    var entries: [String: Entry] = [:]

    public init() {}

    /// False (nothing to type) when the same message for `key` is still pending.
    public mutating func send(_ key: String, message: String, busy: Bool, at now: Date) -> Bool {
        if let e = entries[key], e.message == message, now.timeIntervalSince(e.at) < Self.window { return false }
        entries[key] = Entry(message: message, at: now, busy: busy, submitted: false)
        return true
    }

    /// The send did not happen after all (manager dead): drop it so the button comes back.
    public mutating func cancel(_ key: String) { entries[key] = nil }

    public mutating func promptSubmitted(at now: Date) {
        for k in entries.keys where entries[k]!.at <= now { entries[k]!.submitted = true }
    }

    public mutating func managerActed(at now: Date) {
        entries = entries.filter { !$0.value.submitted || $0.value.at > now }
    }

    /// Drops expired entries; true when something changed (the view should redraw).
    public mutating func prune(_ now: Date) -> Bool {
        let before = entries.count
        entries = entries.filter { now.timeIntervalSince($0.value.at) < Self.window }
        return entries.count != before
    }

    public func status(_ key: String, now: Date) -> Status {
        guard let e = entries[key], now.timeIntervalSince(e.at) < Self.window else { return .none }
        return e.busy && !e.submitted ? .queued : .sent
    }
}
